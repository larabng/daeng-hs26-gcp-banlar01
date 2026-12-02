-- 01_load.sql (Ist-Zustand)
-- Rekonstruiert aus dem BigQuery-Jobverlauf: Job bqjob_r72e4c380f8f84823_000001a1d00cb008_1
-- (Projekt daeng-banlar01-x4q9, Location europe-west6, letzter erfolgreicher Lauf auf pizzeria_dwh).
-- Im Original stehen Laden und MERGE in EINEM Skript 03_elt.sql; hier aufgeteilt.

-- (1) Extract/Load: alle Spalten STRING, Trennzeichen ;, Kopfzeile ueberspringen.
-- Die Datei ist UTF-8 mit BOM. Der BOM steht vor der Kopfzeile und faellt mit skip_leading_rows = 1 weg.
-- Die Spaltenliste ist Pflicht: ohne sie erkennt BigQuery die Typen selbst (datum DATE, Zahlen INT64)
-- und ersetzt das STRING-Schema aus 01_ddl.sql.
-- Leere Felder kommen als NULL oder leerer String an; die Transformation behandelt beides mit NULLIF(TRIM(x), '').
LOAD DATA OVERWRITE pizzeria_dwh.stg_datenausschnitt (
  datum                      STRING,
  wochentag                  STRING,
  stunde                     STRING,
  quelle_kanal               STRING,
  bestellungen_angenommen    STRING,
  bestellungen_abgelehnt_app STRING,
  pizzen                     STRING,
  wetter_prognose_do         STRING,
  wetter_ist                 STRING,
  temperatur_ist_c           STRING,
  event                      STRING
)
FROM FILES (
  format            = 'CSV',
  uris              = ['gs://daeng-banlar01-x4q9-raw/pizzeria/datenausschnitt_v1.csv'],
  field_delimiter   = ';',
  skip_leading_rows = 1,
  encoding          = 'UTF8'
);
