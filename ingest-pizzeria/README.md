# ingest-pizzeria: Datenausschnitt der Pizzeria laden

Cloud-Run-Job `ingest-pizzeria`: liest `pizzeria/datenausschnitt_v1.csv` im Bucket, legt sie unverändert unter
`gs://BUCKET/raw/pizzeria/version=<version>/datenausschnitt.csv` ab und lädt sie mit einem Query-Job in die Partition
`datenausschnitt$<version>` von `pizzeria_raw.datenausschnitt` (alle Spalten STRING, dazu `_datei` und `_geladen_um`).
Die Version ist das Änderungsdatum der Quelle (YYYYMMDD).

Dateien: `main.py` (der Job, vier Schritte), `requirements.txt`, `Dockerfile`, `SPEC.md` (Spezifikation).

Umgebungsvariablen (alle optional):
- `DATEI`: Quelle, Standard `gs://<projekt-id>-raw/pizzeria/datenausschnitt_v1.csv`
- `BUCKET`: Ziel der Landing Zone, Standard `<projekt-id>-raw`
- `DATASET` / `TABELLE` / `LOCATION`: Standard `pizzeria_raw`, `datenausschnitt`, `europe-west6`

## Least Privilege

`ingest-sa` hat genau drei Rollen: BigQuery Data Editor **nur auf dem Dataset `pizzeria_raw`** (nicht auf dem Projekt,
damit der Job weder `pizzeria_dwh` noch `pizzeria_dwh_test` verändern kann), BigQuery Job User auf dem Projekt
(Jobs gibt es nur auf Projektebene) und Storage Object Admin nur auf dem Bucket `<projekt-id>-raw`.
Darum legt der Job das Dataset nicht selbst an: `bq mk --location=europe-west6 pizzeria_raw` vor dem ersten Lauf.

## Grenzen

- Eine Partition verfällt 90 Tage nach dem Datum ihrer Version, nicht nach dem Ladetag:
  `20261112` → 10.02.2027. Danach fehlt sie in BigQuery, die Kopie im Bucket unter `raw/pizzeria/version=20261112/`
  bleibt und lässt sich jederzeit neu laden.
- Der Job prüft den Inhalt nicht. Das tun der Dataplex-Scan `pizzeria-raw-quality` und in der Pipeline `import_pruefung()`.
- Wird die Quelle während eines Laufs ersetzt, bricht der Job ab (Generation geändert). Ein neuer Lauf lädt dann die neue Fassung.
