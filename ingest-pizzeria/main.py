"""Ingest-Job: legt den Datenausschnitt der Pizzeria roh in die Landing Zone und nach BigQuery.

Die vier Schritte stehen in main(). Die Spezifikation steht in SPEC.md.
"""

import csv
import os
import re
import sys

from google.cloud import bigquery, storage

DATASET = os.environ.get("DATASET", "pizzeria_raw")
TABELLE = os.environ.get("TABELLE", "datenausschnitt")
LOCATION = os.environ.get("LOCATION", "europe-west6")

# Die Frist zählt ab dem Datum der Partition (der Version), nicht ab dem Ladetag.
PARTITION_EXPIRATION_MS = 90 * 24 * 60 * 60 * 1000
KB = 1_000
# Die Kopfzeile ist kurz. 4 KB reichen, ohne die ganze Datei zu lesen.
KOPF_BYTES = 4096


def log(message):
    # flush, damit die Zeile sofort in Cloud Logging erscheint und nicht erst beim Beenden.
    print(message, flush=True)


def find_file(gcs, uri):
    # Nur Metadaten: die Quelle liegt schon im Bucket, ein Download wäre ein unnötiger Umweg.
    bucket_name, path = uri.removeprefix("gs://").split("/", 1)
    blob = gcs.bucket(bucket_name).get_blob(path)
    if blob is None:
        sys.exit(f"Quelle nicht gefunden: {uri}")
    return blob


def determine_version(blob):
    # Die Datei trägt kein Datum im Namen. Das Änderungsdatum ändert sich genau dann,
    # wenn jemand eine neue Fassung hochlädt, und dient darum als Version.
    return blob.updated.strftime("%Y%m%d")


def upload_original(gcs, blob, bucket_name, version):
    # Landing Zone: was ankam, bleibt erhalten. Serverseitige Kopie genau der gelesenen Generation,
    # damit nicht eine inzwischen ersetzte Fassung unter dieser Version landet.
    path = f"raw/pizzeria/version={version}/datenausschnitt.csv"
    target = gcs.bucket(bucket_name)
    blob.bucket.copy_blob(blob, target, path, source_generation=blob.generation)
    log(f"gs://{bucket_name}/{path}  {blob.size / KB:.1f} KB")


def column_names(blob):
    # Der Blob aus get_blob() trägt seine Generation; heruntergeladen wird genau diese Fassung.
    kopf = blob.download_as_bytes(start=0, end=KOPF_BYTES - 1)
    # utf-8-sig entfernt das BOM, das sonst im ersten Spaltennamen landet.
    header = kopf.decode("utf-8-sig", errors="replace").splitlines()[0]
    # csv.reader entfernt die Anführungszeichen; BigQuery erlaubt in Spaltennamen nur Buchstaben, Ziffern und _.
    return [re.sub(r"[^A-Za-z0-9_]", "_", col.strip()) for col in next(csv.reader([header], delimiter=";"))]


def ensure_table(bq, columns):
    # Das Dataset legt ein Mensch an (bq mk). ingest-sa darf nur in diesem Dataset schreiben,
    # nicht im Projekt Datasets anlegen. Fehlt es, bricht get_dataset mit NotFound ab.
    bq.get_dataset(f"{bq.project}.{DATASET}")
    # Alles STRING: die Rohschicht hält fest, was kam; Typen setzen erst die Transformationen.
    schema = [bigquery.SchemaField(column, "STRING") for column in columns]
    # Herkunft und Zeitpunkt pro Zeile, damit man später sieht, aus welcher Datei und welchem Lauf sie stammt.
    schema += [bigquery.SchemaField("_datei", "STRING"), bigquery.SchemaField("_geladen_um", "TIMESTAMP")]
    table = bigquery.Table(f"{bq.project}.{DATASET}.{TABELLE}", schema=schema)
    table.time_partitioning = bigquery.TimePartitioning(
        type_=bigquery.TimePartitioningType.DAY,
        expiration_ms=PARTITION_EXPIRATION_MS,
    )
    # Einmal anlegen, damit der Query-Job nie in eine Partition einer fehlenden Tabelle schreiben muss.
    bq.create_table(table, exists_ok=True)


def load_bigquery(bq, uri, columns, version):
    # Die Quelle als temporäre externe Tabelle: BigQuery liest die CSV direkt aus dem Bucket.
    quelle = bigquery.ExternalConfig("CSV")
    quelle.source_uris = [uri]
    quelle.schema = [bigquery.SchemaField(column, "STRING") for column in columns]
    quelle.options.skip_leading_rows = 1
    quelle.options.field_delimiter = ";"
    quelle.options.quote_character = '"'
    quelle.options.encoding = "UTF-8"

    job_config = bigquery.QueryJobConfig(
        table_definitions={"quelle": quelle},
        destination=f"{bq.project}.{DATASET}.{TABELLE}${version}",
        # Ersetzt nur die Partition dieser Version, ein zweiter Lauf erzeugt also keine Duplikate.
        write_disposition=bigquery.WriteDisposition.WRITE_TRUNCATE,
        # Eine neue Spalte in einer künftigen Fassung kommt dazu, statt den Lauf abzubrechen.
        schema_update_options=[bigquery.SchemaUpdateOption.ALLOW_FIELD_ADDITION],
    )
    # Ein einziger Job: Lesen, Herkunft anfügen und Schreiben gelingen ganz oder gar nicht.
    sql = "SELECT *, _FILE_NAME AS _datei, CURRENT_TIMESTAMP() AS _geladen_um FROM quelle"
    job = bq.query(sql, job_config=job_config, location=LOCATION)
    rows = job.result().total_rows
    log(f"{TABELLE}${version}  {rows} Zeilen")


def check_unchanged(blob):
    # Die externe Tabelle liest immer die aktuelle Fassung. Wurde die Quelle seit Schritt 1 ersetzt,
    # passen Kopie und Tabelle nicht zusammen. Dann lieber scheitern als still Verschiedenes ablegen.
    aktuell = blob.bucket.get_blob(blob.name)
    if aktuell is None or aktuell.generation != blob.generation:
        sys.exit(f"Quelle gs://{blob.bucket.name}/{blob.name} wurde während des Laufs ersetzt, bitte neu starten")


def main():
    bq = bigquery.Client()
    gcs = storage.Client(project=bq.project)
    uri = os.environ.get("DATEI", f"gs://{bq.project}-raw/pizzeria/datenausschnitt_v1.csv")
    bucket_name = os.environ.get("BUCKET", f"{bq.project}-raw")

    # Schritt 1: Datei finden
    blob = find_file(gcs, uri)

    # Schritt 2: Version bestimmen
    version = determine_version(blob)
    log(f"Quelle {uri}, Version {version}, Datei {blob.size / KB:.1f} KB")

    # Schritt 3: Original ablegen
    upload_original(gcs, blob, bucket_name, version)

    # Schritt 4: Nach BigQuery laden
    columns = column_names(blob)
    ensure_table(bq, columns)
    load_bigquery(bq, uri, columns, version)
    check_unchanged(blob)

    # Kein except: ein Fehler soll den Job mit Exit-Code ungleich null beenden.
    log(f"Fertig: Version {version} in {bq.project}.{DATASET}")


if __name__ == "__main__":
    main()
