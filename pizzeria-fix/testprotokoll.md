# Testprotokoll pizzeria-pipeline

Datum: 02.12.2026, Zeiten in Europe/Zurich. Projekt `daeng-banlar01-x4q9`.
Workflow `pizzeria-pipeline` Revision `000001-65e`. Protokolle der einzelnen Läufe: `testnachweis/lauf_<nr>.txt`.

## Ausgangsstand (vor allen Läufen)

| Dataset | Tabelle | Zeilen | Prüfsumme (`BIT_XOR(FARM_FINGERPRINT(TO_JSON_STRING(t)))`) |
|---|---|---|---|
| pizzeria_dwh (Prod) | fakt_bestellung_stunde | 432 | 770431044262388904 |
| pizzeria_dwh (Prod) | stg_datenausschnitt | 288 | -2866223820452786722 |
| pizzeria_dwh (Prod) | dim_datum | 12 | 4924310663659963680 |
| pizzeria_dwh (Prod) | pruefergebnisse | 27 | -4652878881142334549 |
| pizzeria_dwh_test | fakt / stg / dim_datum | 432 / 288 / 12 | wie Prod |

Test und Prod waren vor dem Test identisch, weil beide aus derselben CSV gebaut sind.

## Testläufe in pizzeria_dwh_test

Prüfsumme Fakten in **allen** Läufen, in Test und Prod: 432 Zeilen, `770431044262388904` (unverändert).

| Lauf | Zeit | Datei (`test/…`) | Execution | Workflow | Importprüfung: FAIL / WARN (nr: Detail) | Fakten Test | Prüfsumme Test / Prod |
|---|---|---|---|---|---|---|---|
| 0 | 22:06 | datenausschnitt_gut.csv | 1177052b-5c34-47d2-8cfb-3b4446cb9fc8 | **FAILED** | Abbruch vor dem Ergebnis: Fehler im Code, nicht in der Datei (siehe unten) | 432 | unverändert / unverändert |
| 1 | 22:08 | datenausschnitt_gut.csv | 2b35bf0c-ce1f-4a0b-8bc4-64c3a34fa442 | SUCCEEDED | I6 WARN: neuestes Datum 2026-10-25, 38 Tage alt (Grenze 7) | 432 | unverändert / unverändert |
| 2 | 22:09 | datenausschnitt_gut.csv (2. Mal) | 8eead194-90a8-4f14-9de1-d557d5e54d54 | SUCCEEDED | I6 WARN wie Lauf 1 | 432 | unverändert / unverändert, keine Verdoppelung |
| 3 | 22:10 | datenausschnitt_doppelt.csv | 84e5ac36-1d0f-4f68-9f23-add47cb830be | **FAILED** | I1 FAIL: Ist 289 Zeilen an 12 Tagen, Soll 288, erster: 2026-10-03 mit 25 Zeilen · I4 FAIL: 1 doppelter Schlüssel, 2026-10-03 13:00 Kasse (vor Ort + Telefon) (2x) · I6 WARN | 432 | unverändert / unverändert |
| 4 | 22:10 | datenausschnitt_stunde_fehlt.csv | 9ffd2c97-e63e-473a-b9ba-d9ce36e2a528 | **FAILED** | I1 FAIL: Ist 287 Zeilen, Soll 288, erster: 2026-10-10 mit 23 Zeilen · I2b FAIL: 1 Kombination fehlt, 2026-10-10 14:00 Kasse (vor Ort + Telefon) · I6 WARN | 432 | unverändert / unverändert |
| 5 | 22:11 | datenausschnitt_pizzen_abc.csv | d6b8bd83-70fc-472a-96b1-f8bc35d91981 | **FAILED** | I3 FAIL: 1 Wert nicht umwandelbar, pizzen = "abc" (datum 2026-10-17, stunde 15:00, Kasse (vor Ort + Telefon)) · I6 WARN | 432 | unverändert / unverändert |
| 6 | 22:11 | datenausschnitt_gut.csv | f611e06f-6aea-4dfe-b6b7-2fac1ff0a4f0 | SUCCEEDED | I6 WARN wie Lauf 1 | 432 | unverändert / unverändert, Landezone wieder 288 |

**Lauf 0, Ursache und Korrektur:**
- *Ursache:* In `04_import_pruefung.sql`, Teil `verteilung`, hatten die Tabelle `typ` und die Kanal-Zuordnung `k` beide eine Spalte `kanal_txt`. BigQuery brach ab mit „Column name kanal_txt is ambiguous at [import_pruefung:139:25]“. Der Dry-Run von `CREATE PROCEDURE` hatte das nicht erkannt, weil er nur die Syntax prüft.
- *Korrektur:* Alle Spalten in `verteilung` sind jetzt mit Tabellennamen geschrieben (`typ.…`), und die Spalte in `k` heisst `k_txt`. Seitdem wird vor dem Anlegen einer Prozedur auch ihr Inhalt per Dry-Run geprüft. Das betrifft die Importprüfung, beide MERGE und die Schutzabfrage von `uebernehmen`.
- *Auswirkung:* Das Laden funktionierte, Rechte und Workflow waren also in Ordnung. Staging und Fakten blieben unverändert. Monitoring öffnete einen Vorfall (siehe **Alarm** unten).
- Ein eigenes Protokoll von Lauf 0 gibt es nicht (`lauf_1.txt` wurde beim neuen Lauf 1 überschrieben). Die Angaben stammen aus dem Chatverlauf und aus Cloud Monitoring.

**Beobachtungen:**
* Bei jedem FAIL (Läufe 3–5) endete der Workflow in `import_pruefung`. `uebernehmen` und `pruefungen()` liefen nicht (der letzte Lauf von `pruefungen()` blieb 22:09:53). Die Datei lag in der Landezone, mit 289, 287 bzw. 288 Zeilen und je anderer Prüfsumme.
* Die Fehlermeldung der Execution enthält direkt alle FAIL mit Detail und die `pruef_zeit`.
* I5c blieb in Lauf 5 PASS, weil sich `abc` nicht vergleichen lässt. Den Fehler meldet I3.
* `pizzeria_dwh` (Prod) blieb in allen Testläufen unverändert, auch `pruefergebnisse` (27 Zeilen).

**Alarm (korrigiert am 03.12.2026):** Cloud Monitoring zählte 4 FAILED-Executions von `pizzeria-pipeline` (Läufe 0, 3, 4, 5) und öffnete dafür **einen** Vorfall der Richtlinie „Pizzeria Workflow fehlgeschlagen“: offen 22:09:38 bis 22:20:06 CH, ausgelöst durch Lauf 0; die Läufe 3–5 fielen in dasselbe 5-Minuten-Fenster und damit in denselben Vorfall. Der Filter war um 21:59 CH, also vor den Tests, auf `pizzeria-pipeline` erweitert worden. Ob zu diesem Vorfall eine E-Mail zugestellt wurde, ist nicht belegt (Monitoring belegt das Öffnen, nicht die Zustellung). Belegt angekommen ist die Alarm-E-Mail zu Lektion 2, Test (b): Vorfall `pizzeria-elt`, geöffnet 23:55:37 CH (siehe `lektion2/NACHWEIS.md`).

## Erster Lauf in Prod (pizzeria_dwh)

| Zeit | Datei | Execution | Workflow | Importprüfung | pruefungen() | Fakten | Prüfsummen vorher → nachher |
|---|---|---|---|---|---|---|---|
| 22:15 | pizzeria/datenausschnitt_v1.csv (Standard) | aa529fce-69a4-400a-a8e1-b3cf4e190f8f | SUCCEEDED | alle PASS, I6 WARN (38 Tage) | 9 PASS, 0 FAIL | 432 | fakt, stg, dim_datum unverändert. pruefergebnisse 27 → 46 Zeilen (+10 Import, +9 pruefungen) |

Danach wurde der Zeitplan `pizzeria-pruefungen-montag` auf `pizzeria-pipeline` umgestellt (22:16). Die nächste Ausführung ist am Mo 07.12.2026, 06:00.
