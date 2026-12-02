-- 02_profil.sql
-- Profil des Stagings (nur lesen). Grundlage fuer die Schwellen in 04_import_pruefung.sql.
-- Ersetze pizzeria_dwh durch das gewuenschte Dataset.

-- A) Kennzahlen pro Spalte: Zeilen, Tage, leere Werte, nicht umwandelbare Werte, Wertebereiche
SELECT
  COUNT(*)                                                                         AS zeilen,
  COUNT(DISTINCT datum)                                                            AS tage,
  MIN(datum)                                                                       AS datum_min,
  MAX(datum)                                                                       AS datum_max,
  COUNT(DISTINCT stunde)                                                           AS stunden,
  COUNT(DISTINCT quelle_kanal)                                                     AS kanaele,
  COUNTIF(NULLIF(TRIM(datum), '') IS NULL)                                         AS datum_leer,
  COUNTIF(NULLIF(TRIM(stunde), '') IS NULL)                                        AS stunde_leer,
  COUNTIF(NULLIF(TRIM(quelle_kanal), '') IS NULL)                                  AS kanal_leer,
  COUNTIF(NULLIF(TRIM(datum), '') IS NOT NULL AND SAFE.PARSE_DATE('%Y-%m-%d', TRIM(datum)) IS NULL) AS datum_ungueltig,
  COUNTIF(NOT REGEXP_CONTAINS(TRIM(stunde), r'^\d{1,2}:00$'))                      AS stunde_ungueltig,
  COUNTIF(NULLIF(TRIM(bestellungen_angenommen), '') IS NULL)                       AS angenommen_leer,
  COUNTIF(NULLIF(TRIM(bestellungen_angenommen), '') IS NOT NULL AND SAFE_CAST(TRIM(bestellungen_angenommen) AS INT64) IS NULL) AS angenommen_ungueltig,
  MIN(SAFE_CAST(TRIM(bestellungen_angenommen) AS INT64))                           AS angenommen_min,
  MAX(SAFE_CAST(TRIM(bestellungen_angenommen) AS INT64))                           AS angenommen_max,
  COUNTIF(NULLIF(TRIM(bestellungen_abgelehnt_app), '') IS NULL)                    AS abgelehnt_leer,
  COUNTIF(NULLIF(TRIM(bestellungen_abgelehnt_app), '') IS NOT NULL AND SAFE_CAST(TRIM(bestellungen_abgelehnt_app) AS INT64) IS NULL) AS abgelehnt_ungueltig,
  MIN(SAFE_CAST(TRIM(bestellungen_abgelehnt_app) AS INT64))                        AS abgelehnt_min,
  MAX(SAFE_CAST(TRIM(bestellungen_abgelehnt_app) AS INT64))                        AS abgelehnt_max,
  COUNTIF(NULLIF(TRIM(pizzen), '') IS NULL)                                        AS pizzen_leer,
  COUNTIF(NULLIF(TRIM(pizzen), '') IS NOT NULL AND SAFE_CAST(TRIM(pizzen) AS INT64) IS NULL) AS pizzen_ungueltig,
  MIN(SAFE_CAST(TRIM(pizzen) AS INT64))                                            AS pizzen_min,
  MAX(SAFE_CAST(TRIM(pizzen) AS INT64))                                            AS pizzen_max,
  COUNTIF(SAFE_CAST(TRIM(pizzen) AS INT64) < SAFE_CAST(TRIM(bestellungen_angenommen) AS INT64)) AS pizzen_lt_bestellungen,
  COUNTIF(NULLIF(TRIM(temperatur_ist_c), '') IS NOT NULL AND SAFE_CAST(TRIM(temperatur_ist_c) AS INT64) IS NULL) AS temperatur_ungueltig,
  MIN(SAFE_CAST(TRIM(temperatur_ist_c) AS INT64))                                  AS temperatur_min,
  MAX(SAFE_CAST(TRIM(temperatur_ist_c) AS INT64))                                  AS temperatur_max
FROM pizzeria_dwh.stg_datenausschnitt;

-- B) Werte von stunde und quelle_kanal mit Haeufigkeit, dazu leere Felder pro Kanal
SELECT 'stunde' AS spalte, stunde AS wert, COUNT(*) AS zeilen,
       COUNTIF(NULLIF(TRIM(bestellungen_abgelehnt_app), '') IS NULL) AS abgelehnt_leer
FROM pizzeria_dwh.stg_datenausschnitt GROUP BY stunde
UNION ALL
SELECT 'quelle_kanal', quelle_kanal, COUNT(*),
       COUNTIF(NULLIF(TRIM(bestellungen_abgelehnt_app), '') IS NULL)
FROM pizzeria_dwh.stg_datenausschnitt GROUP BY quelle_kanal
UNION ALL
SELECT 'datum', CONCAT(datum, ' ', ANY_VALUE(wochentag)), COUNT(*),
       COUNTIF(NULLIF(TRIM(bestellungen_abgelehnt_app), '') IS NULL)
FROM pizzeria_dwh.stg_datenausschnitt GROUP BY datum
ORDER BY spalte, wert;

-- C) Duplikate auf (datum, stunde, quelle_kanal) und fehlende Kombinationen
SELECT
  (SELECT COUNT(*) FROM (
     SELECT datum, stunde, quelle_kanal FROM pizzeria_dwh.stg_datenausschnitt
     GROUP BY 1, 2, 3 HAVING COUNT(*) > 1))                                      AS doppelte_schluessel,
  (SELECT COUNT(*) FROM
     (SELECT DISTINCT datum FROM pizzeria_dwh.stg_datenausschnitt)
     CROSS JOIN (SELECT DISTINCT stunde FROM pizzeria_dwh.stg_datenausschnitt)
     CROSS JOIN (SELECT DISTINCT quelle_kanal FROM pizzeria_dwh.stg_datenausschnitt)) AS erwartete_kombinationen,
  (SELECT COUNT(DISTINCT FORMAT('%s|%s|%s', datum, stunde, quelle_kanal))
     FROM pizzeria_dwh.stg_datenausschnitt)                                      AS vorhandene_kombinationen,
  (SELECT STRING_AGG(DISTINCT CAST(abstand AS STRING)) FROM (
     SELECT DATE_DIFF(d, LAG(d) OVER (ORDER BY d), DAY) AS abstand
     FROM (SELECT DISTINCT SAFE.PARSE_DATE('%Y-%m-%d', TRIM(datum)) AS d
           FROM pizzeria_dwh.stg_datenausschnitt)))                              AS tagesabstaende;

-- D) Leere Kennzahlen: in welchen Kanaelen/Stunden?
SELECT quelle_kanal,
       COUNTIF(NULLIF(TRIM(bestellungen_angenommen), '') IS NULL) AS angenommen_leer,
       COUNTIF(NULLIF(TRIM(pizzen), '') IS NULL)                  AS pizzen_leer,
       COUNTIF(NULLIF(TRIM(bestellungen_abgelehnt_app), '') IS NULL) AS abgelehnt_leer,
       MIN(SAFE_CAST(pizzen AS INT64) - SAFE_CAST(bestellungen_angenommen AS INT64)) AS min_pizzen_minus_best,
       MAX(SAFE_CAST(pizzen AS INT64) / NULLIF(SAFE_CAST(bestellungen_angenommen AS INT64), 0)) AS max_pizzen_pro_best
FROM pizzeria_dwh.stg_datenausschnitt GROUP BY quelle_kanal;
