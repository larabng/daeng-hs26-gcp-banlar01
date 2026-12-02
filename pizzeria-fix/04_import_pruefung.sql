-- 04_import_pruefung.sql
-- Prozedur import_pruefung(): prueft die Landezone, BEVOR etwas ins Staging oder Star Schema geht.
-- Fuenf Signale (Volume, Completeness, Schema, Eindeutigkeit, Distribution) plus Freshness.
-- Ergebnisse in pruefergebnisse (gleiche Spalten wie 05_pruefungen.sql), nr I1, I2a, ...
-- Ergebnis PASS / FAIL / WARN. Die Abschlusspruefung am Ende zaehlt nur FAIL und bricht dann mit
-- ERROR ab; damit scheitert der BigQuery-Job, der Workflow-Schritt und der Workflow (Alarm).
-- Gelesen werden nur landing_datenausschnitt, stg_datenausschnitt, fakt_bestellung_stunde,
-- dim_stunde und dim_kanal. Geschrieben wird nur pruefergebnisse.
-- Schwellen und Begruendung: siehe README.md (Tabelle der Pruefungen).
-- Ist eine Bedingung NULL, ergibt das FAIL (IF(NULL, ...) nimmt den Sonst-Zweig).
-- Dataset: pizzeria_dwh. Fuer den Test pizzeria_dwh durch pizzeria_dwh_test ersetzen.

CREATE OR REPLACE PROCEDURE pizzeria_dwh.import_pruefung()
BEGIN
DECLARE lauf_zeit TIMESTAMP DEFAULT CURRENT_TIMESTAMP();

CREATE TABLE IF NOT EXISTS pizzeria_dwh.pruefergebnisse (
  pruef_zeit TIMESTAMP,
  nr         STRING,
  pruefung   STRING,
  ergebnis   STRING,   -- PASS / FAIL / WARN
  detail     STRING
)
OPTIONS (description = 'Ergebnisse von 05_pruefungen.sql und 04_import_pruefung.sql, eine Zeile pro Pruefung und Lauf');

INSERT INTO pizzeria_dwh.pruefergebnisse (pruef_zeit, nr, pruefung, ergebnis, detail)
WITH
-- Rohwerte, getrimmt, leer = NULL
roh AS (
  SELECT
    NULLIF(TRIM(datum), '')                      AS datum_txt,
    NULLIF(TRIM(stunde), '')                     AS stunde_txt,
    NULLIF(TRIM(quelle_kanal), '')               AS kanal_txt,
    NULLIF(TRIM(bestellungen_angenommen), '')    AS angenommen_txt,
    NULLIF(TRIM(bestellungen_abgelehnt_app), '') AS abgelehnt_txt,
    NULLIF(TRIM(pizzen), '')                     AS pizzen_txt,
    NULLIF(TRIM(temperatur_ist_c), '')           AS temperatur_txt
  FROM pizzeria_dwh.landing_datenausschnitt
),
-- Typisiert mit SAFE: ein Wert, der sich nicht umwandeln laesst, wird NULL
typ AS (
  SELECT
    *,
    SAFE.PARSE_DATE('%Y-%m-%d', datum_txt)                                   AS datum_d,
    IF(REGEXP_CONTAINS(stunde_txt, r'^\d{1,2}:00$'),
       SAFE_CAST(SPLIT(stunde_txt, ':')[OFFSET(0)] AS INT64), NULL)          AS stunde_h,
    SAFE_CAST(angenommen_txt AS INT64)                                       AS angenommen,
    SAFE_CAST(abgelehnt_txt AS INT64)                                        AS abgelehnt,
    SAFE_CAST(pizzen_txt AS INT64)                                           AS pizzen,
    SAFE_CAST(temperatur_txt AS INT64)                                       AS temperatur
  FROM roh
),
-- Gleiche Zuordnung wie das CASE in 03_elt.sql (dim_kanal enthaelt die CSV-Texte nicht)
kanal_map AS (
  SELECT * FROM UNNEST([
    STRUCT<kanal_txt STRING, kanal_id INT64>
    ('Kasse (vor Ort + Telefon)', 9),
    ('App',                       10)
  ])
),
-- I1 Volume
pro_tag AS (
  SELECT datum_txt, COUNT(*) AS n FROM roh GROUP BY datum_txt
),
volume AS (
  SELECT
    COALESCE(SUM(n), 0)                                                       AS zeilen,
    COUNT(*)                                                                  AS tage,
    COUNTIF(n <> 24)                                                          AS tage_falsch,
    ARRAY_AGG(IF(n <> 24, FORMAT('%s mit %d Zeilen', IFNULL(datum_txt, '(leer)'), n), NULL)
              IGNORE NULLS ORDER BY datum_txt LIMIT 1)[SAFE_OFFSET(0)]        AS erster_falsch,
    (SELECT COUNT(DISTINCT NULLIF(TRIM(datum), '')) FROM pizzeria_dwh.stg_datenausschnitt) AS stg_tage
  FROM pro_tag
),
-- I2a Completeness: Pflichtfelder
leer AS (
  SELECT
    COUNTIF(datum_txt IS NULL OR stunde_txt IS NULL OR kanal_txt IS NULL)     AS schluessel_leer,
    COUNTIF(angenommen_txt IS NULL OR pizzen_txt IS NULL)                     AS kennzahl_leer,
    ARRAY_AGG(IF(datum_txt IS NULL OR stunde_txt IS NULL OR kanal_txt IS NULL
                 OR angenommen_txt IS NULL OR pizzen_txt IS NULL,
                 FORMAT('datum=%s stunde=%s kanal=%s', IFNULL(datum_txt, '(leer)'),
                        IFNULL(stunde_txt, '(leer)'), IFNULL(kanal_txt, '(leer)')), NULL)
              IGNORE NULLS LIMIT 1)[SAFE_OFFSET(0)]                           AS erstes
  FROM roh
),
-- I2b Completeness: jede Kombination Tag x Stunde (dim_stunde) x Kanal vorhanden
soll AS (
  SELECT t.datum_d, h.stunde_id, k.kanal_txt
  FROM (SELECT DISTINCT datum_d FROM typ WHERE datum_d IS NOT NULL) t
  CROSS JOIN pizzeria_dwh.dim_stunde h
  CROSS JOIN kanal_map k
),
fehlend AS (
  SELECT
    COUNT(*) AS n,
    ARRAY_AGG(FORMAT('%t %02d:00 %s', s.datum_d, s.stunde_id, s.kanal_txt)
              ORDER BY s.datum_d, s.stunde_id, s.kanal_txt LIMIT 1)[SAFE_OFFSET(0)] AS erste
  FROM soll s
  LEFT JOIN (SELECT DISTINCT datum_d, stunde_h, kanal_txt FROM typ) i
    ON i.datum_d = s.datum_d AND i.stunde_h = s.stunde_id AND i.kanal_txt = s.kanal_txt
  WHERE i.datum_d IS NULL
),
-- I2c Completeness: jeder Tag aus den Fakten kommt in der neuen Datei vor
fakt_tage AS (
  SELECT
    COUNT(*) AS n,
    ARRAY_AGG(FORMAT('%t', f.datum) ORDER BY f.datum LIMIT 1)[SAFE_OFFSET(0)] AS erstes
  FROM (SELECT DISTINCT PARSE_DATE('%Y%m%d', CAST(datum_id AS STRING)) AS datum
        FROM pizzeria_dwh.fakt_bestellung_stunde) f
  WHERE f.datum NOT IN (SELECT datum_d FROM typ WHERE datum_d IS NOT NULL)
),
-- I3 Schema: nicht leere Werte, die sich nicht umwandeln lassen
schema_fehler AS (
  SELECT
    COUNT(*) AS n,
    ARRAY_AGG(FORMAT('%s = "%s" (datum %s, stunde %s, %s)', u.spalte, u.wert,
                     IFNULL(datum_txt, '(leer)'), IFNULL(stunde_txt, '(leer)'), IFNULL(kanal_txt, '(leer)'))
              ORDER BY datum_txt, stunde_txt, u.spalte LIMIT 1)[SAFE_OFFSET(0)] AS erster
  FROM typ,
  UNNEST([
    STRUCT<spalte STRING, wert STRING, fehler BOOL>
    ('datum',                      datum_txt,      datum_txt      IS NOT NULL AND datum_d    IS NULL),
    ('stunde',                     stunde_txt,     stunde_txt     IS NOT NULL AND stunde_h   IS NULL),
    ('bestellungen_angenommen',    angenommen_txt, angenommen_txt IS NOT NULL AND angenommen IS NULL),
    ('bestellungen_abgelehnt_app', abgelehnt_txt,  abgelehnt_txt  IS NOT NULL AND abgelehnt  IS NULL),
    ('pizzen',                     pizzen_txt,     pizzen_txt     IS NOT NULL AND pizzen     IS NULL),
    ('temperatur_ist_c',           temperatur_txt, temperatur_txt IS NOT NULL AND temperatur IS NULL)
  ]) AS u
  WHERE u.fehler
),
-- I4 Eindeutigkeit
doppelt AS (
  SELECT
    COUNT(*) AS n,
    ARRAY_AGG(FORMAT('%s %s %s (%dx)', IFNULL(datum_txt, '(leer)'), IFNULL(stunde_txt, '(leer)'),
                     IFNULL(kanal_txt, '(leer)'), anzahl)
              ORDER BY datum_txt, stunde_txt, kanal_txt LIMIT 1)[SAFE_OFFSET(0)] AS erstes
  FROM (
    SELECT datum_txt, stunde_txt, kanal_txt, COUNT(*) AS anzahl
    FROM roh
    GROUP BY 1, 2, 3
    HAVING COUNT(*) > 1
  )
),
-- I5 Distribution
verteilung AS (
  SELECT
    COUNTIF(typ.angenommen < 0 OR typ.abgelehnt < 0 OR typ.pizzen < 0)       AS negativ,
    ARRAY_AGG(IF(typ.angenommen < 0 OR typ.abgelehnt < 0 OR typ.pizzen < 0,
                 FORMAT('%s %s %s: angenommen %t, abgelehnt %t, pizzen %t', typ.datum_txt, typ.stunde_txt,
                        typ.kanal_txt, typ.angenommen, typ.abgelehnt, typ.pizzen), NULL)
              IGNORE NULLS LIMIT 1)[SAFE_OFFSET(0)]                           AS erstes_negativ,
    COUNTIF(typ.stunde_h IS NOT NULL AND h.stunde_id IS NULL)                 AS stunde_unbekannt,
    COUNTIF(typ.kanal_txt IS NOT NULL AND k.kanal_id IS NULL)                 AS kanal_unbekannt,
    ARRAY_AGG(IF(typ.stunde_h IS NOT NULL AND h.stunde_id IS NULL, CONCAT('stunde "', typ.stunde_txt, '"'),
              IF(typ.kanal_txt IS NOT NULL AND k.kanal_id IS NULL, CONCAT('quelle_kanal "', typ.kanal_txt, '"'), NULL))
              IGNORE NULLS LIMIT 1)[SAFE_OFFSET(0)]                           AS erstes_unbekannt,
    COUNTIF(typ.pizzen < typ.angenommen)                                      AS pizzen_zu_klein,
    ARRAY_AGG(IF(typ.pizzen < typ.angenommen,
                 FORMAT('%s %s %s: %d Pizzen bei %d Bestellungen', typ.datum_txt, typ.stunde_txt,
                        typ.kanal_txt, typ.pizzen, typ.angenommen), NULL)
              IGNORE NULLS LIMIT 1)[SAFE_OFFSET(0)]                           AS erstes_pizzen
  FROM typ
  LEFT JOIN pizzeria_dwh.dim_stunde h ON h.stunde_id = typ.stunde_h
  LEFT JOIN (SELECT m.kanal_txt AS k_txt, d.kanal_id
             FROM kanal_map m JOIN pizzeria_dwh.dim_kanal d ON d.kanal_id = m.kanal_id) k
    ON k.k_txt = typ.kanal_txt
),
-- I6 Freshness
frische AS (
  SELECT
    MAX(datum_d)                                                              AS neuestes,
    DATE_DIFF(CURRENT_DATE('Europe/Zurich'), MAX(datum_d), DAY)               AS alter_tage
  FROM typ
)
SELECT lauf_zeit, nr, pruefung, ergebnis, detail FROM (
  SELECT 'I1' AS nr, 'Volume: 24 Zeilen pro Tag, mindestens so viele Tage wie das Staging' AS pruefung,
         IF(tage_falsch = 0 AND zeilen > 0 AND tage >= stg_tage, 'PASS', 'FAIL') AS ergebnis,
         FORMAT('Ist %d Zeilen an %d Tagen, Soll %d Zeilen (24 x %d Tage) und mindestens %d Tage (Staging); %d Tage ohne 24 Zeilen%s',
                zeilen, tage, 24 * tage, tage, stg_tage, tage_falsch,
                IF(erster_falsch IS NULL, '', CONCAT(', erster: ', erster_falsch))) AS detail
  FROM volume
  UNION ALL
  SELECT 'I2a', 'Completeness: datum, stunde, quelle_kanal, bestellungen_angenommen, pizzen nicht leer',
         IF(schluessel_leer + kennzahl_leer = 0, 'PASS', 'FAIL'),
         FORMAT('%d Zeilen mit leerem Schluessel, %d mit leerer Kennzahl%s', schluessel_leer, kennzahl_leer,
                IF(erstes IS NULL, '', CONCAT(', erste: ', erstes)))
  FROM leer
  UNION ALL
  SELECT 'I2b', 'Completeness: jede Kombination Tag x Stunde 11-22 x Kanal vorhanden',
         IF(n = 0, 'PASS', 'FAIL'),
         FORMAT('%d Kombinationen fehlen%s', n, IF(erste IS NULL, '', CONCAT(', erste: ', erste)))
  FROM fehlend
  UNION ALL
  SELECT 'I2c', 'Completeness: jeder Tag aus fakt_bestellung_stunde ist in der Datei',
         IF(n = 0, 'PASS', 'FAIL'),
         FORMAT('%d Tage der Fakten fehlen in der Datei%s', n, IF(erstes IS NULL, '', CONCAT(', erstes: ', erstes)))
  FROM fakt_tage
  UNION ALL
  SELECT 'I3', 'Schema: datum (SAFE.PARSE_DATE), stunde HH:00, Zahlenfelder (SAFE_CAST) umwandelbar',
         IF(n = 0, 'PASS', 'FAIL'),
         FORMAT('%d Werte nicht umwandelbar%s', n, IF(erster IS NULL, '', CONCAT(', erster: ', erster)))
  FROM schema_fehler
  UNION ALL
  SELECT 'I4', 'Eindeutigkeit: (datum, stunde, quelle_kanal) einmalig',
         IF(n = 0, 'PASS', 'FAIL'),
         FORMAT('%d doppelte Schluessel%s', n, IF(erstes IS NULL, '', CONCAT(', erster: ', erstes)))
  FROM doppelt
  UNION ALL
  SELECT 'I5a', 'Distribution: Bestellungen, Absagen und Pizzen >= 0',
         IF(negativ = 0, 'PASS', 'FAIL'),
         FORMAT('%d Zeilen mit negativen Werten%s', negativ,
                IF(erstes_negativ IS NULL, '', CONCAT(', erste: ', erstes_negativ)))
  FROM verteilung
  UNION ALL
  SELECT 'I5b', 'Distribution: stunde in dim_stunde, quelle_kanal bekannt und in dim_kanal',
         IF(stunde_unbekannt + kanal_unbekannt = 0, 'PASS', 'FAIL'),
         FORMAT('%d unbekannte Stunden, %d unbekannte Kanaele%s', stunde_unbekannt, kanal_unbekannt,
                IF(erstes_unbekannt IS NULL, '', CONCAT(', erster: ', erstes_unbekannt)))
  FROM verteilung
  UNION ALL
  SELECT 'I5c', 'Distribution: pizzen >= bestellungen_angenommen',
         IF(pizzen_zu_klein = 0, 'PASS', 'FAIL'),
         FORMAT('%d Zeilen mit weniger Pizzen als Bestellungen%s', pizzen_zu_klein,
                IF(erstes_pizzen IS NULL, '', CONCAT(', erste: ', erstes_pizzen)))
  FROM verteilung
  UNION ALL
  SELECT 'I6', 'Freshness: neuestes Datum hoechstens 7 Tage alt (nur WARN)',
         IF(alter_tage <= 7, 'PASS', 'WARN'),
         IF(neuestes IS NULL, 'kein gueltiges Datum in der Datei',
            FORMAT('neuestes Datum %t, %d Tage alt (Grenze 7)', neuestes, alter_tage))
  FROM frische
);

-- Ergebnis dieses Laufs anzeigen
SELECT pruef_zeit, nr, pruefung, ergebnis, detail
FROM pizzeria_dwh.pruefergebnisse
WHERE pruef_zeit = lauf_zeit
ORDER BY nr;

-- Abschlusspruefung: laesst den Job scheitern, wenn dieser Lauf mindestens ein FAIL hat oder keine
-- Zeile geschrieben hat. WARN zaehlt nicht. Die Meldung enthaelt die Details, damit sie in der
-- fehlgeschlagenen Workflow-Execution direkt lesbar ist. Muss die letzte Anweisung bleiben.
SELECT
  CASE
    WHEN COUNT(*) = 0 THEN ERROR('Importpruefung: keine Pruefergebnisse fuer diesen Lauf gefunden')
    WHEN COUNTIF(ergebnis = 'FAIL') > 0 THEN ERROR(FORMAT(
      'Importpruefung: %d Pruefungen FAIL. %s. Datei bleibt in landing_datenausschnitt (Quarantaene), siehe pizzeria_dwh.pruefergebnisse, pruef_zeit %t',
      COUNTIF(ergebnis = 'FAIL'),
      STRING_AGG(IF(ergebnis = 'FAIL', CONCAT(nr, ': ', detail), NULL), ' | ' ORDER BY nr),
      lauf_zeit))
    ELSE 'Importpruefung ohne FAIL'
  END AS abschluss
FROM pizzeria_dwh.pruefergebnisse
WHERE pruef_zeit = lauf_zeit;
END;
