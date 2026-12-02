SPEZIFIKATION

Ziel: Ein dbt-Projekt, das als Cloud-Run-Job läuft und aus der Rohschicht pizzeria_raw das Star Schema der Pizzeria Da Luigi baut, mit derselben Logik und Granularität wie heute in pizzeria_dwh (Vorlage: pizzeria-fix/03_elt.sql, sql/pizzeria_star_schema/02_dimensionen.sql, pizzeria-fix/ist/05_pruefungen.sql, pizzeria-fix/04_import_pruefung.sql). Das Projekt ist Lehrmaterial: Studierende mit wenig Erfahrung lesen die SQL-Modelle. Deshalb wenige Modelle, sprechende Namen, deutsche Kommentare im SQL, die sagen warum, nicht was. Keine dbt-Packages, keine Makros ausser den zwei unten.

Dateien unter transform-pizzeria/: dbt_project.yml, profiles.yml, Dockerfile, requirements.txt (dbt-core und dbt-bigquery, beide >=1.9,<2), README.md (was läuft, welche Datasets entstehen, wie man es lokal startet, Grenzen), macros/latest_version.sql, macros/generate_schema_name.sql, models/sources.yml, models/staging/stg_datenausschnitt.sql, models/marts/dim_datum.sql, dim_stunde.sql, dim_kanal.sql, dim_bestellstatus.sql, fakt_bestellung_stunde.sql, models/schema.yml, tests/*.sql.

Profil: method oauth, also Application Default Credentials, kein Schlüssel. project aus der Umgebungsvariable DBT_PROJECT. location europe-west6. Standard-Dataset pizzeria_staging. Ein target prod. profiles.yml liegt im Projektordner, der Job startet mit --profiles-dir .

Datasets: genau pizzeria_staging und pizzeria_marts. Dafür generate_schema_name überschreiben, sodass ein custom schema wörtlich verwendet wird. Die Datasets legt ein Mensch vor dem ersten Lauf an (bq mk), weil transform-sa nur auf diesen zwei Datasets schreiben darf und kein Dataset im Projekt anlegen kann. dbt findet sie dann vor und legt nichts an.

Neueste Version: Das Staging-Modell liest genau eine Version aus pizzeria_raw.datenausschnitt, die neueste. Das Makro latest_version() ermittelt zur Compile-Zeit per run_query die maximale _PARTITIONDATE und gibt sie als Datumsliteral zurück (DATE 'YYYY-MM-DD'). Das Staging-Modell filtert mit _PARTITIONDATE = diesem Literal, damit BigQuery nur diese eine Partition liest (Partition Pruning funktioniert mit Literalen, nicht mit Unterabfragen). Das Makro schreibt die gewählte Version ins dbt-Log. Gibt es keine Partition (zum Beispiel, weil alle nach 90 Tagen verfallen sind), bricht es mit der Meldung "keine Partition in pizzeria_raw.datenausschnitt" ab. Beim Parsen (execute = false) gibt es einen Platzhalter zurück und fragt nichts ab.

Staging (materialized table, Dataset pizzeria_staging):
- stg_datenausschnitt: eine Zeile pro Zeile der neuesten Version, typisiert: datum (DATE), wochentag (STRING, wie geliefert), stunde_id (INT64, aus "HH:00"), quelle_kanal (STRING), kanal_id (INT64, Zuordnung wie in 03_elt.sql: 'Kasse (vor Ort + Telefon)' -> 9, 'App' -> 10, sonst NULL), bestellungen_angenommen, bestellungen_abgelehnt_app, pizzen (INT64), wetter_prognose_do, wetter_ist, event (STRING, leer -> NULL), temperatur_ist_c (FLOAT64, eine Messung), daten_version (DATE, = _PARTITIONDATE), _datei, _geladen_um. Leere Felder werden mit NULLIF(TRIM(x), '') zu NULL, wie in 03_elt.sql. CAST ohne SAFE: ein Wert, der durch die Qualitätsschranke gekommen ist, muss sich umwandeln lassen; tut er es nicht, soll der Lauf laut scheitern.

Marts (materialized table, Dataset pizzeria_marts, full refresh bei jedem Lauf, kein incremental). Spalten und Logik wie in pizzeria_dwh, dazu daten_version in dim_datum und fakt_bestellung_stunde:
- dim_datum: eine Zeile pro Datum aus stg_datenausschnitt. datum_id (JJJJMMTT), datum, wochentag (berechnet, So..Sa), ist_wochenende, kalenderwoche (ISO), monat, jahr, wetter_prognose_do, wetter_ist, temperatur_ist_c (INT64), event_name, ist_eventtag, daten_version. Wetter und Event mit ANY_VALUE pro Datum wie in 03_elt.sql.
- dim_stunde: feste Zeilen 11 bis 22 wie in 02_dimensionen.sql (stunde_von, stunde_bis, tageszeit, ist_spitzenstunde 19 und 20, im_betrachtungsfenster 17 bis 22).
- dim_kanal: die sechs festen Zeilen aus 02_dimensionen.sql (1, 2, 3, 4, 9, 10).
- dim_bestellstatus: die fünf festen Zeilen aus 02_dimensionen.sql (mit Umlauten, UTF-8).
- fakt_bestellung_stunde: Grain Datum x Stunde x Kanal x Bestellstatus. Pro Zeile von stg_datenausschnitt eine Zeile mit status_id 1 (anzahl_bestellungen = bestellungen_angenommen, anzahl_pizzen = pizzen), und nur wenn bestellungen_abgelehnt_app nicht NULL ist, zusätzlich eine Zeile mit status_id 5 (anzahl_bestellungen = bestellungen_abgelehnt_app, anzahl_pizzen NULL). summe_durchlaufzeit_min NULL (INT64). daten_version. Kommentar im SQL: Der Mart bildet genau eine Version ab, die neueste, und wird bei jedem Lauf ersetzt; über zwei Versionen würden dieselben Bestellungen doppelt gezählt.

sources.yml: Quelle pizzeria_raw mit der Tabelle datenausschnitt, eine Beschreibung in einem Satz.

Tests. Jeder Test mit einem Kommentar, was er schützt und welcher Prüfung er entspricht.
In schema.yml (nur eingebaute): unique und not_null auf dim_datum.datum_id, dim_stunde.stunde_id, dim_kanal.kanal_id, dim_bestellstatus.status_id; not_null auf stg_datenausschnitt.datum, stunde_id, kanal_id (ein unbekannter Kanal ergäbe sonst still eine Zeile ohne Kanal); not_null auf den vier Schlüsselspalten der Faktentabelle; relationships von fakt_bestellung_stunde.datum_id, stunde_id, kanal_id, status_id zu den vier Dimensionen (= Prüfung 3).
Singular tests unter tests/, jede Datei liefert die fehlerhaften Zeilen und besteht, wenn sie keine liefert:
- p0_staging_nicht_leer (Prüfung 0)
- p1a_summe_angenommen (Fakt status 1 = Staging)
- p1b_summe_pizzen (Fakt status 1 = Staging)
- p2_fakt_schluessel_eindeutig (datum_id, stunde_id, kanal_id, status_id)
- p6a_faktenzeilen (Fakt = Staging-Zeilen + Staging-Zeilen mit Absage)
- p6b_summe_app_absagen (Fakt kanal 10, status 5 = Staging)
- z1_tageswerte_eindeutig (Wetter, Temperatur, Event, Wochentag pro Datum eindeutig)
- z2_wochentag_wie_berechnet (Wochentag der Datei = berechneter Wochentag in dim_datum)
- i5c_pizzen_mindestens_bestellungen (pizzen >= bestellungen_angenommen, aus der Importprüfung)
I2c (jeder Tag der Fakten ist in der neuen Datei) entfällt: die Marts werden bei jedem Lauf vollständig aus der neuesten Version neu gebaut, ein Tag, der in der Datei fehlt, fehlt darum auch in den Fakten und kann nicht als Altlast stehen bleiben. Im README begründen.

Dockerfile: python:3.12-slim, requirements installieren, Projekt kopieren, CMD dbt build --profiles-dir . --target prod. dbt build führt Modelle und Tests in Abhängigkeitsreihenfolge aus. Schlägt ein Test fehl, bricht dbt ab und der Job endet mit Exit-Code ungleich null. Das ist Absicht, darauf baut der Alarm.

Nicht tun: keine Packages (kein dbt_utils), kein incremental, keine Views, keine Typumwandlung in pizzeria_raw, keine Schlüsseldatei für den Service-Account, nichts in pizzeria_dwh oder pizzeria_dwh_test lesen oder schreiben.
