# Lektion 1, übertragen auf die Pizzeria: Nachweis

Projekt `daeng-banlar01-x4q9`, Region `europe-west6`, ausgeführt am 02.12.2026 (Zeiten UTC, wenn nicht anders angegeben).
Vorlage: `docs/LEKTION-1.md`. GTFS ist durch den Datenausschnitt der Pizzeria ersetzt (`gs://daeng-banlar01-x4q9-raw/pizzeria/datenausschnitt_v1.csv`).
Code: `ingest-pizzeria/` (Spezifikation `SPEC.md`), Regeln: `checks/pizzeria_raw_quality.yaml`.

## Was jetzt läuft (Abschnitt 9)

| Im Projekt | Zustand |
|---|---|
| Cloud-Run-Job `ingest-pizzeria` | startet am Montag um 05:30 Europe/Zurich von selbst (vor `pizzeria-pipeline` um 06:00) |
| Bucket `daeng-banlar01-x4q9-raw` | hält pro Version die unveränderte CSV unter `raw/pizzeria/version=<YYYYMMDD>/datenausschnitt.csv` |
| Dataset `pizzeria_raw` | eine Tabelle `datenausschnitt`, eine Partition pro Version, alle Spalten STRING plus `_datei`, `_geladen_um`. Partitionen verfallen nach 90 Tagen (20261112 → 10.02.2027). |
| Scan `pizzeria-raw-quality` | läuft, wenn man ihn startet. Ergebnis in `checks.pizzeria_raw_quality` und im Tab Data Quality |
| Zeitplan `ingest-pizzeria-schedule` | `30 5 * * 1`, Europe/Zurich, ENABLED, nächste Ausführung Mo 07.12.2026 05:30 |
| Unverändert | `pizzeria-pipeline` (000001-65e), `pizzeria-pruefungen` (000001-87d), `pizzeria-pruefungen-montag`, `pizzeria_dwh`, `pizzeria_dwh_test` (Prüfsummen gleich wie vor Lektion 1) |

**Wer was darf**

| Identität | Rolle | Wo |
|---|---|---|
| `ingest-sa` | BigQuery Data Editor | **nur Dataset `pizzeria_raw`** (Abweichung vom Tutorial: dort auf dem Projekt) |
| `ingest-sa` | BigQuery Job User | Projekt |
| `ingest-sa` | Storage Object Admin | Bucket `daeng-banlar01-x4q9-raw` |
| `scheduler-sa` | Cloud Run Invoker | Job `ingest-pizzeria` |
| Compute-Standardkonto | Cloud Run Builder | Projekt (hatte schon vorher `roles/editor`, nicht verändert) |

Neu angelegt: Datasets `pizzeria_raw` und `checks`, Service-Accounts `ingest-sa` und `scheduler-sa`, Artifact Registry `cloud-run-source-deploy`, Bucket `run-sources-daeng-banlar01-x4q9-europe-west6` (von gcloud für den Quellcode), Job, Zeitplan, Scan.

## Abweichungen vom Tutorial

| Tutorial | Hier | Grund |
|---|---|---|
| 5 Schritte (Zip holen, Version, Original, 8 Dateien streamen, laden) | 4 Schritte | eine Datei, liegt schon im Bucket, kein Download |
| Version aus dem Dateinamen | Änderungsdatum des Objekts (`20261112`) | Dateiname ohne Datum |
| Load-Job pro Datei | ein Query-Job über eine temporäre externe Tabelle | `_datei` und `_geladen_um` in einem atomaren Schritt |
| Lineage: Bucket → Tabelle | Lineage: `…:quelle` (temporäre externe Tabelle) → Tabelle | Folge des Query-Jobs. Die Herkunft steht in jeder Zeile in `_datei`. |
| Data Editor auf dem Projekt, Job legt Dataset an | Data Editor nur auf `pizzeria_raw`, Dataset mit `bq mk` | Least Privilege: der Job kann `pizzeria_dwh` nicht verändern |
| 2 GiB, 30 Min. | 1 GiB, 10 Min. | 16 KB Datei |
| Zeitplan Mo + Do 11:00 | Mo 05:30 | vor der Pipeline um 06:00 |
| `gcloud beta services identity create` | nicht nötig | Scan liess sich ohne anlegen (Dataplex war schon aktiv); `beta` ist lokal nicht installiert |

## Logzeilen

Execution `ingest-pizzeria-lzv5s` (von Hand, `<zhaw-konto>`, 21:59):
```
Quelle gs://daeng-banlar01-x4q9-raw/pizzeria/datenausschnitt_v1.csv, Version 20261112, Datei 16.5 KB
gs://daeng-banlar01-x4q9-raw/raw/pizzeria/version=20261112/datenausschnitt.csv  16.5 KB
datenausschnitt$20261112  288 Zeilen
Fertig: Version 20261112 in daeng-banlar01-x4q9.pizzeria_raw
```
Execution `ingest-pizzeria-cd8hm` (Zeitplan, `scheduler-sa`, 22:01): dieselben vier Zeilen.

Davor scheiterte `ingest-pizzeria-24lp4` (21:56) an einem Fehler im Code: `download_as_bytes()` kennt kein Argument `generation`. Entfernt (der Blob trägt seine Generation selbst), neu deployt.

## Partitionen vor und nach dem zweiten Lauf

| Zeitpunkt | Partition | Zeilen | `_geladen_um` |
|---|---|---|---|
| nach Lauf 1 (`lzv5s`) | 20261112 | 288 | 21:59:00 UTC |
| nach Lauf 2 (`cd8hm`, Zeitplan) | 20261112 | 288 | 22:01:52 UTC |

Eine Partition, gleiche Zeilenzahl, neuer Zeitstempel: der zweite Lauf hat die Partition ersetzt, nicht angehängt (WRITE_TRUNCATE auf `datenausschnitt$20261112`).
Kopie im Bucket und Quelle haben dieselbe MD5 (`IETUZaBR5oBMrNFYDlDxng==`).

## Scan `pizzeria-raw-quality`

Job `8cba2bb7-03d2-4de7-bb16-6149b60e08d1`, 22:09:50, SUCCEEDED, bestanden, Score 100, 288 Zeilen.

| Regel | Was sie prüft, in einem Satz | Ergebnis |
|---|---|---|
| `datum-not-null` | Jede Zeile hat ein Datum, sonst lässt sie sich keinem Tag zuordnen (I2a). | 288/288 |
| `stunde-not-null` | Jede Zeile hat eine Stunde, sie ist Teil des Schlüssels (I2a). | 288/288 |
| `quelle-kanal-not-null` | Jede Zeile hat einen Kanal, sonst fehlt die Abbildung auf `dim_kanal` (I2a). | 288/288 |
| `schluessel-unique-per-version` | (datum, stunde, quelle_kanal) kommt pro Version höchstens einmal vor; pro Version, weil derselbe Schlüssel in jeder neuen Version wieder vorkommt (I4). | bestanden (0 Duplikate) |
| `mengen-umwandelbar-und-nicht-negativ` | Angenommene, abgelehnte Bestellungen und Pizzen sind, wenn gefüllt, ganze Zahlen ≥ 0; „abc“ fällt durch (I3, I5a). | 288/288 |
| `temperatur-umwandelbar` | Die Temperatur ist, wenn gefüllt, eine ganze Zahl; negativ ist erlaubt (I3). | 288/288 |
| `quelle-kanal-bekannt` | Nur „Kasse (vor Ort + Telefon)“ und „App“, die zwei Werte, die `03_elt.sql` abbildet (I5b). | 288/288 |
| `stunde-11-bis-22` | Nur 11:00 bis 22:00, genau die Stunden von `dim_stunde` (I5b). | 288/288 |
| `tag-24-zeilen-pro-version` | Jeder Tag hat pro Version genau 24 Zeilen (12 Stunden × 2 Kanäle); pro Version, weil zwei Versionen desselben Tages sonst 48 ergäben (I1). | bestanden (0 Tage falsch) |

Beim ersten Anlegen lehnte Dataplex `ignoreNull` bei `rowConditionExpectation` ab; die Regel `temperatur-umwandelbar` prüft leere Werte darum in der Bedingung (`IS NULL OR …`). Inhaltlich gleich, keine Daten geändert.

## Selbst prüfen (aus LEKTION-1.md, sinngemäss)

| Schritt | Punkt | Ergebnis |
|---|---|---|
| 1 | Version der Quelle bekannt | `20261112` (Änderungsdatum 2026-11-12T13:51:40Z) |
| 2 | Schritte des Jobs mit Funktion | 4 Schritte: `find_file`, `determine_version`, `upload_original`, `column_names`/`ensure_table`/`load_bigquery`/`check_unchanged` |
| 2 | `WRITE_TRUNCATE` mit Kommentar | in `load_bigquery`: „Ersetzt nur die Partition dieser Version“ |
| 3 | `ingest-sa` existiert, Rollen | ja; Projekt: `bigquery.jobUser`; Dataset `pizzeria_raw`: WRITER; Bucket: genau eine Zeile `roles/storage.objectAdmin` |
| 3 | Compute-Standardkonto | `roles/run.builder` (plus vorbestehend `roles/editor`) |
| 4 | Image in `cloud-run-source-deploy` | `ingest-pizzeria` |
| 4 | Job in der Liste | `ingest-pizzeria`, `ingest-sa`, 1 CPU, 1 GiB, 600 s, 0 Wiederholungen |
| 4 | zweiter Bucket | `run-sources-daeng-banlar01-x4q9-europe-west6` |
| 5 | grünes Häkchen, Logzeilen | `lzv5s` erfolgreich, erste Zeile `Quelle`, letzte `Fertig: Version` |
| 5 | „Ausgeführt von“ | `<zhaw-konto>` |
| 6 | Datei im Bucket | 1 Datei, 16469 Bytes, MD5 gleich Quelle |
| 6 | eine Partition mit Datum der Version | `20261112`, 288 Zeilen |
| 6 | Lineage | vorhanden, Quelle ist die temporäre externe Tabelle (siehe Abweichungen) |
| 7a | Zeitplan aktiviert, nächste Ausführung | ENABLED, Mo 07.12.2026 05:30 Europe/Zurich |
| 7a | Execution von `scheduler-sa` | `cd8hm`, Ersteller `scheduler-sa@…` |
| 7b | gleiche Zeilenzahl, eine Partition | ja, 288, eine Partition |
| 8 | Regeln bestanden, `checks.pizzeria_raw_quality` | 9 Regeln, `rule_passed` neunmal `true` |
| 8 | Projekt-ID in der Regeldatei | `daeng-banlar01-x4q9` (die Datei ist neu, `trips_quality.yaml` unverändert) |

## Notizen für Lektion 2

1. **Zwei Wege zur selben Datei.** `pizzeria-pipeline` lädt die CSV weiterhin selbst (`LOAD DATA` in `landing_datenausschnitt`). Ab Lektion 2 sollte die Pipeline aus `pizzeria_raw.datenausschnitt` lesen statt aus der CSV: der Schritt `laden` wird zu `INSERT … SELECT * EXCEPT(_datei, _geladen_um) FROM pizzeria_raw.datenausschnitt WHERE _PARTITIONDATE = <version>` oder `import_pruefung()` prüft direkt die Partition. Dann gibt es eine einzige Stelle, die die Quelle liest.
2. **Reihenfolge im Workflow** (statt zweier Zeitpläne, 05:30 und 06:00, die sich nur durch die Uhrzeit absichern):
   `ingest-pizzeria` (Connector `googleapis.run.v2.projects.locations.jobs.run`, wartet bis fertig) → Scan `pizzeria-raw-quality` (`googleapis.dataplex.v1.projects.locations.dataScans.run`, dann Job abfragen, bis `state` fertig ist; bei `dataQualityResult.passed = false` mit `raise` abbrechen) → `import_pruefung` → `uebernehmen` → `pruefungen`. Danach `ingest-pizzeria-schedule` pausieren und `pizzeria-pruefungen-montag` als einzigen Zeitplan behalten.
3. **Rollen für den Workflow** (`pruefungen-sa`), dann nötig: `roles/run.invoker` nur auf dem Job `ingest-pizzeria` (bzw. `run.jobs.run`), `roles/dataplex.dataScanEditor` oder eine engere Rolle zum Starten des Scans, Lesen auf `pizzeria_raw`. Erst festlegen, wenn der Workflow steht.
4. **Scan vs. Importprüfung.** Die Regeln überschneiden sich bewusst (I1–I5). Der Scan prüft die Rohschicht über alle Versionen und schreibt eine Historie; `import_pruefung()` ist die Schranke vor der Transformation. In Lektion 2 entscheiden, ob I1–I5 in der Pipeline bleiben oder der Scan die Schranke wird; I2c (Tage der Fakten) und I5c (pizzen ≥ bestellungen) gibt es nur in der Importprüfung.
5. **Lineage.** Wer den Bucket im Lineage-Graph sehen will, müsste wieder einen Load-Job verwenden (mit `UPDATE` danach, nicht atomar). Entscheidung dokumentieren.
6. **Partitionsablauf.** Lädt bis 10.02.2027 niemand eine neue Fassung hoch, verschwindet die einzige Partition, obwohl der Montagslauf weiter läuft (er ersetzt dieselbe Partition mit demselben Datum). Die Pipeline braucht dann eine klare Meldung „keine Partition“.
7. **Compute-Standardkonto** hat `roles/editor`. Mit Lara klären, ob das entfernt werden kann (nur `run.builder` nötig).
