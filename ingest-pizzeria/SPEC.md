SPEZIFIKATION

Ziel: Ein Cloud-Run-Job liest den Datenausschnitt der Pizzeria Da Luigi (eine CSV im Bucket des Projekts), legt ihn unverändert in die Landing Zone des Buckets und lädt ihn roh nach BigQuery in genau eine Tabelle, pizzeria_raw.datenausschnitt, eine Partition pro Version. Der Job ist Lehrmaterial: Studierende mit wenig Erfahrung lesen ihn. Deshalb ein einziges main.py, kurze Funktionen, deutsche Kommentare, die sagen warum, nicht was. Vorlage ist ingest/ (GTFS). Was dort für die Zip gilt, gilt hier für die eine CSV.

Dateien: ingest-pizzeria/main.py, ingest-pizzeria/requirements.txt (nur google-cloud-bigquery und google-cloud-storage, jeweils auf die aktuelle Major-Version festgelegt: google-cloud-bigquery>=3,<4, google-cloud-storage>=3,<4), ingest-pizzeria/Dockerfile (python:3.12-slim, requirements installieren, main.py kopieren, CMD python main.py), ingest-pizzeria/README.md (zehn Zeilen: was der Job tut, welche Dateien, welche Umgebungsvariablen).

Konfiguration über Umgebungsvariablen mit Standardwerten: DATEI (Standard gs://<projekt-id>-raw/pizzeria/datenausschnitt_v1.csv, Projekt-ID aus dem BigQuery-Client), BUCKET (Standard <projekt-id>-raw, Ziel der Landing Zone), DATASET (Standard pizzeria_raw), TABELLE (Standard datenausschnitt), LOCATION (Standard europe-west6).

Ablauf, vier Schritte, in dieser Reihenfolge und als solche im Code erkennbar:
1. Datei finden: die Metadaten des Objekts DATEI lesen (Grösse, Änderungsdatum, Generation). Kein Download der ganzen Datei, die Quelle liegt schon im Bucket. Fehlt das Objekt, bricht der Job mit der Meldung von Cloud Storage ab.
2. Version bestimmen: das Änderungsdatum des Objekts (updated, UTC) als YYYYMMDD, Beispiel 2026-11-12T13:51:40Z -> 20261112. Die Datei hat keinen Versionsnamen wie die GTFS-Zip. Das Änderungsdatum ändert sich genau dann, wenn jemand eine neue Fassung hochlädt.
3. Original ablegen: das Objekt serverseitig und unverändert nach gs://BUCKET/raw/pizzeria/version=<version>/datenausschnitt.csv kopieren, und zwar genau die Generation aus Schritt 1 (nicht eine inzwischen ersetzte). Das ist die Landing Zone, was ankam bleibt erhalten. Kein Umweg über den Job: die Bytes verlassen Cloud Storage nicht.
4. Nach BigQuery laden, in genau eine Tabelle: DATASET.TABELLE (Standard pizzeria_raw.datenausschnitt). Das Dataset legt nicht der Job an, sondern ein Mensch vor dem ersten Lauf (bq mk --location=europe-west6 pizzeria_raw), weil ingest-sa nur auf diesem Dataset schreiben darf. Fehlt es, bricht der Job ab. Die Tabelle anlegen falls nötig: Ingestion-Time-Partitionierung nach Tag, Partitionen verfallen nach 90 Tagen (gezählt ab dem Datum der Version), Schema explizit, nicht autodetect: alle Spalten STRING, Spaltennamen aus der Kopfzeile (dafür nur den Anfang des Objekts lesen; BOM entfernen, Anführungszeichen entfernen, unzulässige Zeichen durch _ ersetzen), danach zwei zusätzliche Spalten:
   - _datei STRING: die Quelle DATEI (gs://.../pizzeria/datenausschnitt_v1.csv), damit jede Zeile sagt, woher sie kam.
   - _geladen_um TIMESTAMP: Zeitpunkt des Laufs (UTC), für alle Zeilen eines Laufs derselbe.
   Geladen wird mit einem einzigen Query-Job, damit das Laden atomar ist: Die Quelle DATEI ist darin eine temporäre externe Tabelle (table_definitions im Job, CSV, Kopfzeile überspringen, Trennzeichen Semikolon, Anführungszeichen doppelt, UTF-8, alle Spalten STRING mit den Namen aus der Kopfzeile). Abfrage: SELECT *, _FILE_NAME AS _datei, CURRENT_TIMESTAMP() AS _geladen_um. Ziel ist die Partition TABELLE$<version> (Partition-Decorator), Schreibmodus WRITE_TRUNCATE, damit ein zweiter Lauf derselben Version genau diese Partition ersetzt und sonst nichts. ALLOW_FIELD_ADDITION, damit eine neue Spalte in einer künftigen Fassung dazukommt statt den Lauf zu brechen.
   Die externe Tabelle zeigt auf die Quelle und nicht auf die Kopie aus Schritt 3, weil _FILE_NAME die Quelle nennen soll. BigQuery liest dabei immer die aktuelle Generation. Damit Kopie und Tabelle sicher dieselbe Fassung enthalten, liest der Job nach dem Laden die Generation der Quelle nochmals und bricht mit Fehler ab, wenn sie sich seit Schritt 1 geändert hat.

Logging auf stdout, eine Zeile pro Ereignis, genau diese Form (wie in ingest/, Zip durch Datei ersetzt):
- "Quelle <DATEI>, Version <version>, Datei <n> KB"
- nach Schritt 3: "gs://<bucket>/<pfad>  <n> KB"
- nach Schritt 4: "<tabelle>$<version>  <zeilen> Zeilen"
- am Ende: "Fertig: Version <version> in <projekt>.<dataset>"
KB statt MB, weil die Datei rund 16 KB gross ist und "0.0 MB" nichts sagt. Fehler nicht abfangen, der Job soll bei einem Fehler mit Exit-Code ungleich null enden, das ist in Lektion 2 die Grundlage für den Alarm.

Nicht tun: kein Load-Job mit nachträglichem UPDATE (nicht atomar), kein autodetect, keine Typumwandlung, keine Prüfung des Inhalts (die macht der Dataplex-Scan und in der Pipeline import_pruefung()), keine Wiederholungen, keine zusätzlichen Bibliotheken, keine Klassen, kein argparse. Nichts an pizzeria_dwh, pizzeria_dwh_test oder an der Datei unter pizzeria/ ändern.
