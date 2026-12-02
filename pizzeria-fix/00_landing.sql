-- 00_landing.sql
-- Legt die Landezone an. Sie ist zugleich Quarantaene: Eine Datei, die die Importpruefung nicht
-- besteht, bleibt hier liegen (bis zum naechsten Laden) und erreicht Staging und Star Schema nicht.
-- CREATE TABLE IF NOT EXISTS: ein zweiter Lauf aendert nichts.
-- Dataset: pizzeria_dwh. Fuer den Test pizzeria_dwh durch pizzeria_dwh_test ersetzen.

CREATE TABLE IF NOT EXISTS pizzeria_dwh.landing_datenausschnitt (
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
OPTIONS (description = 'Landezone/Quarantaene: CSV unveraendert, alle Spalten STRING. Wird von pizzeria-pipeline per LOAD DATA OVERWRITE gefuellt und von import_pruefung() geprueft.');
