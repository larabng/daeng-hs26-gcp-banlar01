-- 01_load.sql
-- Laedt die CSV unveraendert in die Landezone (nicht mehr direkt ins Staging).
-- Der Workflow pizzeria-pipeline fuehrt genau diese Anweisung aus und setzt Dataset und Datei ein
-- (Argumente dataset und datei, Standard fuer datei: die Datei unten).
-- Alte Fassung (direkt ins Staging): ist/01_load.sql.
--
-- Alle Spalten STRING, Trennzeichen ;, Kopfzeile ueberspringen. Die Datei ist UTF-8 mit BOM;
-- der BOM steht vor der Kopfzeile und faellt mit skip_leading_rows = 1 weg.
-- Die Spaltenliste ist Pflicht: ohne sie erkennt BigQuery die Typen selbst und ersetzt das STRING-Schema.
LOAD DATA OVERWRITE pizzeria_dwh.landing_datenausschnitt (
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
