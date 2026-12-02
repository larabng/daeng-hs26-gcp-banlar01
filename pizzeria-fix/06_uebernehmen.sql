-- 06_uebernehmen.sql
-- Prozedur uebernehmen(): Landezone ins Staging uebernehmen (ersetzen), dann 03_elt.sql (MERGE in
-- dim_datum und fakt_bestellung_stunde). Alles in EINER Transaktion: scheitert ein Schritt, wird
-- alles zurueckgerollt, und Staging und Star Schema behalten den letzten geprueften Stand.
-- Staging leeren mit DELETE ... WHERE TRUE (TRUNCATE ist in einer Transaktion nicht erlaubt).
-- Wiederholbar: Staging wird ersetzt, dim_datum und Fakten per MERGE auf ihren Schluessel.
-- Ein zweiter Lauf mit derselben Datei aendert nichts.
--
-- Schutz: uebernehmen() laeuft nur, wenn die letzte Importpruefung juenger ist als der letzte
-- Ladevorgang in die Landezone und kein FAIL hat. Ein CALL von Hand ohne Pruefung wird abgewiesen.
-- Dataset: pizzeria_dwh. Fuer den Test pizzeria_dwh durch pizzeria_dwh_test ersetzen.

CREATE OR REPLACE PROCEDURE pizzeria_dwh.uebernehmen()
BEGIN
DECLARE landing_zeit TIMESTAMP DEFAULT (
  SELECT TIMESTAMP_MILLIS(last_modified_time)
  FROM pizzeria_dwh.__TABLES__
  WHERE table_id = 'landing_datenausschnitt'
);
DECLARE pruef_zeit_import TIMESTAMP DEFAULT (
  SELECT MAX(pruef_zeit) FROM pizzeria_dwh.pruefergebnisse WHERE STARTS_WITH(nr, 'I')
);

IF pruef_zeit_import IS NULL OR landing_zeit IS NULL OR pruef_zeit_import < landing_zeit THEN
  RAISE USING MESSAGE = FORMAT(
    'uebernehmen abgebrochen: Landezone (geaendert %t) ist nicht durch eine spaetere Importpruefung gedeckt (letzte %t). Zuerst CALL pizzeria_dwh.import_pruefung().',
    landing_zeit, pruef_zeit_import);
END IF;

IF EXISTS (
  SELECT 1 FROM pizzeria_dwh.pruefergebnisse
  WHERE pruef_zeit = pruef_zeit_import AND STARTS_WITH(nr, 'I') AND ergebnis = 'FAIL'
) THEN
  RAISE USING MESSAGE = FORMAT(
    'uebernehmen abgebrochen: die letzte Importpruefung (%t) hat FAIL. Landezone bleibt in Quarantaene.',
    pruef_zeit_import);
END IF;

BEGIN
  BEGIN TRANSACTION;

  -- (1) Staging ersetzen
  DELETE FROM pizzeria_dwh.stg_datenausschnitt WHERE TRUE;

  INSERT INTO pizzeria_dwh.stg_datenausschnitt (
    datum, wochentag, stunde, quelle_kanal, bestellungen_angenommen, bestellungen_abgelehnt_app,
    pizzen, wetter_prognose_do, wetter_ist, temperatur_ist_c, event)
  SELECT
    datum, wochentag, stunde, quelle_kanal, bestellungen_angenommen, bestellungen_abgelehnt_app,
    pizzen, wetter_prognose_do, wetter_ist, temperatur_ist_c, event
  FROM pizzeria_dwh.landing_datenausschnitt;

  -- (2a) dim_datum: unveraendert aus 03_elt.sql
  MERGE pizzeria_dwh.dim_datum AS t
  USING (
    WITH tage AS (
      SELECT
        PARSE_DATE('%Y-%m-%d', TRIM(datum))                                   AS datum,
        ANY_VALUE(NULLIF(TRIM(wetter_prognose_do), ''))                       AS wetter_prognose_do,
        ANY_VALUE(NULLIF(TRIM(wetter_ist), ''))                               AS wetter_ist,
        ANY_VALUE(CAST(NULLIF(TRIM(temperatur_ist_c), '') AS INT64))          AS temperatur_ist_c,
        ANY_VALUE(NULLIF(TRIM(event), ''))                                    AS event_name
      FROM pizzeria_dwh.stg_datenausschnitt
      GROUP BY 1
    )
    SELECT
      CAST(FORMAT_DATE('%Y%m%d', datum) AS INT64)                             AS datum_id,
      datum,
      ['So', 'Mo', 'Di', 'Mi', 'Do', 'Fr', 'Sa'][OFFSET(EXTRACT(DAYOFWEEK FROM datum) - 1)] AS wochentag,
      EXTRACT(DAYOFWEEK FROM datum) IN (1, 7)                                 AS ist_wochenende,
      EXTRACT(ISOWEEK FROM datum)                                             AS kalenderwoche,
      EXTRACT(MONTH FROM datum)                                               AS monat,
      EXTRACT(YEAR FROM datum)                                                AS jahr,
      wetter_prognose_do,
      wetter_ist,
      temperatur_ist_c,
      event_name,
      event_name IS NOT NULL                                                  AS ist_eventtag
    FROM tage
  ) AS s
  ON t.datum_id = s.datum_id
  WHEN MATCHED THEN UPDATE SET
    datum = s.datum, wochentag = s.wochentag, ist_wochenende = s.ist_wochenende,
    kalenderwoche = s.kalenderwoche, monat = s.monat, jahr = s.jahr,
    wetter_prognose_do = s.wetter_prognose_do, wetter_ist = s.wetter_ist,
    temperatur_ist_c = s.temperatur_ist_c, event_name = s.event_name, ist_eventtag = s.ist_eventtag
  WHEN NOT MATCHED THEN INSERT ROW;

  -- (2b) Faktentabelle: unveraendert aus 03_elt.sql
  MERGE pizzeria_dwh.fakt_bestellung_stunde AS t
  USING (
    WITH roh AS (
      SELECT
        CAST(FORMAT_DATE('%Y%m%d', PARSE_DATE('%Y-%m-%d', TRIM(datum))) AS INT64) AS datum_id,
        CAST(SPLIT(TRIM(stunde), ':')[OFFSET(0)] AS INT64)                         AS stunde_id,
        CASE TRIM(quelle_kanal)
          WHEN 'Kasse (vor Ort + Telefon)' THEN 9
          WHEN 'App'                       THEN 10
        END                                                                         AS kanal_id,
        CAST(NULLIF(TRIM(bestellungen_angenommen), '') AS INT64)                   AS angenommen,
        CAST(NULLIF(TRIM(bestellungen_abgelehnt_app), '') AS INT64)                AS abgelehnt,
        CAST(NULLIF(TRIM(pizzen), '') AS INT64)                                    AS pizzen
      FROM pizzeria_dwh.stg_datenausschnitt
    )
    SELECT datum_id, stunde_id, kanal_id, 1 AS status_id,
           angenommen AS anzahl_bestellungen, pizzen AS anzahl_pizzen
    FROM roh
    UNION ALL
    SELECT datum_id, stunde_id, kanal_id, 5 AS status_id,
           abgelehnt AS anzahl_bestellungen, CAST(NULL AS INT64) AS anzahl_pizzen
    FROM roh
    WHERE abgelehnt IS NOT NULL
  ) AS s
  ON  t.datum_id  = s.datum_id
  AND t.stunde_id = s.stunde_id
  AND t.kanal_id  = s.kanal_id
  AND t.status_id = s.status_id
  WHEN MATCHED THEN UPDATE SET
    anzahl_bestellungen = s.anzahl_bestellungen,
    anzahl_pizzen       = s.anzahl_pizzen
  WHEN NOT MATCHED THEN INSERT
    (datum_id, stunde_id, kanal_id, status_id, anzahl_bestellungen, anzahl_pizzen, summe_durchlaufzeit_min)
  VALUES
    (s.datum_id, s.stunde_id, s.kanal_id, s.status_id, s.anzahl_bestellungen, s.anzahl_pizzen, NULL);

  COMMIT TRANSACTION;

EXCEPTION WHEN ERROR THEN
  ROLLBACK TRANSACTION;
  RAISE USING MESSAGE = FORMAT('uebernehmen fehlgeschlagen und zurueckgerollt: %s', @@error.message);
END;
END;
