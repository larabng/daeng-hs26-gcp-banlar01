-- Woche 13, Mini-Prototyp: Empfehlung Aushilfen fuer das Wochenende
--
-- Legt nur die Table Function pizzeria_automation.empfehlung_aushilfen(stichtag DATE)
-- an. Sie liest nur aus pizzeria_marts. pizzeria_dwh und pizzeria_marts werden nicht
-- veraendert.
--
-- Anlegen:
--   bq query --use_legacy_sql=false --location=europe-west6 < sql/06_empfehlung.sql
-- Aufrufen:
--   SELECT * FROM pizzeria_automation.empfehlung_aushilfen(CURRENT_DATE('Europe/Zurich'));
--   SELECT * FROM pizzeria_automation.empfehlung_aushilfen(DATE '2026-10-28');
--
-- Regeln
--   Daten           nur Tage bis und mit Stichtag.
--   Stundenfenster  18:00 bis 21:00, also die Stunden 18, 19 und 20 (dim_stunde).
--   Bestellungen    angenommene Bestellungen (dim_bestellstatus.status = 'angenommen'),
--                   Summe ueber alle Kanaele.
--   Pro Tag         die staerkste Stunde im Fenster, bei Gleichstand die fruehere.
--   Pro Wochentag   Mittel, tiefster und hoechster Wert dieser staerksten Stunden
--                   und Anzahl Tage, fuer Fr, Sa und So. Der Datenausschnitt enthaelt
--                   nur Sa und So. Kaemen Freitage dazu, wuerden sie ohne Aenderung
--                   mitgerechnet.
--   Aushilfen       obere Spanne (= hoechster Wert) <= 24 -> 0, 25 bis 36 -> 1,
--                   ueber 36 -> 2.
--   Status          'keine Daten'       keine Tage mit diesem Wochentag bis zum Stichtag.
--                                       Freitag: Der Datenausschnitt enthaelt keine
--                                       Freitage, die Zeile bleibt trotzdem stehen.
--                   'keine Empfehlung'  der letzte Tag mit Daten liegt mehr als 7 Tage
--                                       vor dem Stichtag.
--                   'Empfehlung'        sonst.
--
-- Die Funktion liefert immer genau drei Zeilen: Fr, Sa, So.

CREATE OR REPLACE TABLE FUNCTION pizzeria_automation.empfehlung_aushilfen(stichtag DATE)
OPTIONS (
  description = 'Woche 13 Prototyp: Aushilfen fuer Fr/Sa/So aus der staerksten Stunde 18-21 Uhr bis zum Stichtag, Quelle pizzeria_marts. Siehe sql/06_empfehlung.sql'
)
AS (
  WITH
  wochentage AS (
    -- DAYOFWEEK: 1 = Sonntag ... 6 = Freitag, 7 = Samstag
    SELECT * FROM UNNEST([
      STRUCT(1 AS reihenfolge, 6 AS wochentag_nr, 'Fr' AS wochentag,
             'keine Freitage im Datenausschnitt, nach Erfahrung planen' AS grund_ohne_daten),
      (2, 7, 'Sa', 'keine Samstage im Datenausschnitt bis zum Stichtag'),
      (3, 1, 'So', 'keine Sonntage im Datenausschnitt bis zum Stichtag')
    ])
  ),

  bestellungen_pro_stunde AS (
    -- angenommene Bestellungen pro Tag und Stunde im Fenster 18 bis 21 Uhr
    SELECT
      d.datum,
      EXTRACT(DAYOFWEEK FROM d.datum) AS wochentag_nr,
      f.stunde_id,
      SUM(f.anzahl_bestellungen) AS bestellungen
    FROM pizzeria_marts.fakt_bestellung_stunde AS f
    JOIN pizzeria_marts.dim_datum         AS d USING (datum_id)
    JOIN pizzeria_marts.dim_stunde        AS s USING (stunde_id)
    JOIN pizzeria_marts.dim_bestellstatus AS b USING (status_id)
    WHERE b.status = 'angenommen'
      AND s.stunde_von >= TIME '18:00:00'
      AND s.stunde_bis <= TIME '21:00:00'
      AND d.datum <= stichtag
    GROUP BY d.datum, wochentag_nr, f.stunde_id
  ),

  staerkste_stunde AS (
    -- pro Tag die staerkste Stunde
    SELECT *
    FROM bestellungen_pro_stunde
    QUALIFY ROW_NUMBER() OVER (PARTITION BY datum ORDER BY bestellungen DESC, stunde_id) = 1
  ),

  pro_wochentag AS (
    SELECT
      wochentag_nr,
      COUNT(*)                    AS anzahl_tage,
      ROUND(AVG(bestellungen), 1) AS mittel,
      MIN(bestellungen)           AS tiefster_wert,
      MAX(bestellungen)           AS hoechster_wert,
      STRING_AGG(FORMAT('%t %d Uhr: %d', datum, stunde_id, bestellungen), ' | ' ORDER BY datum)
                                  AS staerkste_stunden
    FROM staerkste_stunde
    GROUP BY wochentag_nr
  ),

  aktualitaet AS (
    -- letzter Tag mit Daten bis zum Stichtag, ueber alle Wochentage
    SELECT
      MAX(d.datum) AS letzte_daten,
      DATE_DIFF(stichtag, MAX(d.datum), DAY) AS alter_tage
    FROM pizzeria_marts.fakt_bestellung_stunde AS f
    JOIN pizzeria_marts.dim_datum AS d USING (datum_id)
    WHERE d.datum <= stichtag
  ),

  bewertet AS (
    SELECT
      w.reihenfolge,
      w.wochentag,
      COALESCE(p.anzahl_tage, 0) AS anzahl_tage,
      p.mittel,
      p.tiefster_wert,
      p.hoechster_wert,
      CASE
        WHEN p.hoechster_wert IS NULL THEN NULL
        WHEN p.hoechster_wert <= 24 THEN 0
        WHEN p.hoechster_wert <= 36 THEN 1
        ELSE 2
      END AS aushilfen_nach_regel,
      CASE
        WHEN p.anzahl_tage IS NULL THEN 'keine Daten'
        WHEN a.alter_tage IS NULL OR a.alter_tage > 7 THEN 'keine Empfehlung'
        ELSE 'Empfehlung'
      END AS status,
      CASE
        WHEN p.anzahl_tage IS NULL THEN w.grund_ohne_daten
        WHEN a.alter_tage IS NULL OR a.alter_tage > 7
          THEN FORMAT('letzte Daten vom %t, %d Tage vor dem Stichtag (mehr als 7)',
                      a.letzte_daten, a.alter_tage)
      END AS grund,
      a.letzte_daten,
      a.alter_tage,
      p.staerkste_stunden
    FROM wochentage AS w
    LEFT JOIN pro_wochentag AS p USING (wochentag_nr)
    CROSS JOIN aktualitaet AS a
  )

  SELECT
    stichtag,
    wochentag,
    anzahl_tage,
    mittel,
    tiefster_wert,
    hoechster_wert,
    aushilfen_nach_regel,
    IF(status = 'Empfehlung', aushilfen_nach_regel, NULL) AS aushilfen_empfohlen,
    status,
    grund,
    letzte_daten,
    alter_tage,
    staerkste_stunden
  FROM bewertet
  ORDER BY reihenfolge
);
