# Lektion 2, übertragen auf die Pizzeria: Nachweis

Projekt `daeng-banlar01-x4q9`, Region `europe-west6`, ausgeführt am 02./03.12.2026. Zeiten in UTC, Schweizer Zeit = UTC + 1 h.
Vorlage: `docs/LEKTION-2.md`, `transform/SPEC.md`, `pipeline/workflow.yaml`, `pipeline/alert-policy.yaml`.
Neu im Repo: `transform-pizzeria/` (dbt), `pipeline-pizzeria/` (Workflow, Alarm, README mit Rollback), dieser Nachweis.

## Was jetzt läuft (Abschnitt 8)

Am Montag um 06:00 startet der Zeitplan den Workflow `pizzeria-elt`. Er lädt den Datenausschnitt, lässt ihn prüfen und
baut das Star Schema neu, wenn der Scan besteht. Scheitert etwas, kommt eine E-Mail.

| Im Projekt | Zustand |
|---|---|
| Zeitplan `pizzeria-pruefungen-montag` | Mo 06:00 Europe/Zurich → Workflow `pizzeria-elt`, kein Argument, als `pruefungen-sa`. Nächster Lauf Mo 07.12.2026 06:00 |
| Zeitplan `ingest-pizzeria-schedule` | **pausiert** (nicht gelöscht) |
| Workflow `pizzeria-elt` (Rev. `000002-17d`) | `ingest-pizzeria` → Scan `pizzeria-raw-quality` → `check_gate` → `transform-pizzeria`, als `workflow-sa`, alle Aufrufe geloggt |
| Cloud-Run-Job `transform-pizzeria` | `dbt build`: 6 Modelle, 28 Tests, aus der neuesten Version in `pizzeria_raw` |
| `pizzeria_staging.stg_datenausschnitt` | neueste Version, typisiert, 288 Zeilen |
| `pizzeria_marts` | `dim_datum`, `dim_stunde`, `dim_kanal`, `dim_bestellstatus`, `fakt_bestellung_stunde` (432), bei jedem Lauf ersetzt |
| `pizzeria_raw.datenausschnitt` | zwei Versionen: `20261112` (v1) und `20261202` (v2), je 288 Zeilen |
| Alarmrichtlinie „Pizzeria Workflow fehlgeschlagen“ | Workflows `pizzeria-elt`, `pizzeria-pipeline`, `pizzeria-pruefungen`; Jobs `ingest-pizzeria`, `transform-pizzeria` |
| Unverändert (Rollback) | `pizzeria-pipeline` (000001-65e), `pizzeria-pruefungen` (000001-87d), `pizzeria_dwh`, `pizzeria_dwh_test` (Prüfsummen gleich) |

**Wer was darf, neu seit Lektion 1**

| Identität | Rolle | Wo |
|---|---|---|
| `transform-sa` | BigQuery Job User | Projekt |
| `transform-sa` | BigQuery Data Editor | **nur** `pizzeria_staging`, `pizzeria_marts` (Tutorial: Projekt) |
| `transform-sa` | BigQuery Data Viewer | **nur** `pizzeria_raw` |
| `workflow-sa` | Cloud Run Invoker | Jobs `ingest-pizzeria`, `transform-pizzeria` |
| `workflow-sa` | Cloud Run Viewer, Logs Writer | Projekt |
| `workflow-sa` | Dataplex DataScan Editor | Scan `pizzeria-raw-quality` |
| `pruefungen-sa` | Workflows Invoker | Projekt (bestand schon, keine neue Rolle) |

Neu angelegt: Datasets `pizzeria_staging`, `pizzeria_marts`; Service-Accounts `transform-sa`, `workflow-sa`; Job `transform-pizzeria`;
Workflow `pizzeria-elt`; Objekt `pizzeria/datenausschnitt_v2.csv` (Kopie von v1). Geändert: Zeitplan `pizzeria-pruefungen-montag`
(Ziel), `ingest-pizzeria-schedule` (pausiert), Alarmrichtlinie.

## Schritt 1: zweite Version

`pizzeria/datenausschnitt_v1.csv` serverseitig nach `pizzeria/datenausschnitt_v2.csv` kopiert (22:20 UTC, gleiche MD5).
`ingest-pizzeria` einmal mit `--update-env-vars DATEI=gs://…/pizzeria/datenausschnitt_v2.csv` (Execution `ingest-pizzeria-smvqm`), Job-Definition unverändert.
**Version von v2: `20261202`.**

| Partition | Zeilen |
|---|---|
| 20261112 | 288 |
| 20261202 | 288 |

## Schritt 2 und 3: Transformation

dbt-Projekt aus `transform-pizzeria/SPEC.md`. Lokal geprüft: `dbt parse` (dbt 1.12.8), `dbt compile` (wählt `2026-12-02`), alle
34 kompilierten Dateien per Dry-Run gültig. Job `transform-pizzeria-s4bhx`:
`Neueste Version in pizzeria_raw.datenausschnitt: 2026-12-02` … `Done. PASS=34 WARN=0 ERROR=0 SKIP=0 TOTAL=34`.

| Test | entspricht |
|---|---|
| `p0_staging_nicht_leer` | Prüfung 0 |
| `p1a_summe_angenommen`, `p1b_summe_pizzen` | 1a, 1b |
| `p2_fakt_schluessel_eindeutig` | 2 |
| 4 × `relationships` auf die Dimensionen | 3 |
| `p6a_faktenzeilen`, `p6b_summe_app_absagen` | 6a, 6b |
| `z1_tageswerte_eindeutig`, `z2_wochentag_wie_berechnet` | Z1, Z2 |
| `i5c_pizzen_mindestens_bestellungen` | I5c (Importprüfung) |
| unique/not_null auf den Schlüsseln, not_null auf `stg.kanal_id` | Grain, unbekannter Kanal |

I2c entfällt, weil die Marts bei jedem Lauf vollständig aus einer Version entstehen (Begründung in `transform-pizzeria/README.md`).

## Schritt 4: Vergleich mit pizzeria_dwh

| Quelle | Zeilen | angenommen | abgelehnt | Bestellungen | Pizzen | Absagen | Tage |
|---|---|---|---|---|---|---|---|
| `pizzeria_marts.fakt_bestellung_stunde` | 432 | 288 | 144 | 1294 | 2718 | 9 | 12 |
| `pizzeria_dwh.fakt_bestellung_stunde` | 432 | 288 | 144 | 1294 | 2718 | 9 | 12 |

Zeilenweise (`EXCEPT DISTINCT` in beide Richtungen): 0 Unterschiede in den Fakten und in allen vier Dimensionen.

**Handrechnung Sa 19.09.2026, 19 Uhr, App** (Präsentation: 4 Bestellungen, 9 Pizzen, 3 Absagen):

| Schicht | Version | Bestellungen | Pizzen | Absagen |
|---|---|---|---|---|
| raw | 20261112 | 4 | 9 | 3 |
| raw | 20261202 | 4 | 9 | 3 |
| staging | 20261202 | 4 | 9 | 3 |
| marts (Fakt × 4 Dimensionen) | 20261202 | 4 | 9 | 3 |

raw hat die Zeile in beiden Versionen, Staging und Marts nur in der neuesten: das Makro `latest_version()` wählt eine Version.

## Schritt 5: Workflow-Tests

| Test | Was | Start (UTC) | Execution | Ergebnis | Marts |
|---|---|---|---|---|---|
| (a) | ohne Argument | 22:44:10 | `63024da4…` | **SUCCEEDED**, `passed: true`, Ingest `xrdjr`, Transform `l84ct`, 3 min 26 s | unverändert (fakt `8718358883434117112`) |
| (b) | `test/datenausschnitt_doppelt.csv` per `gcloud run jobs execute … --update-env-vars DATEI=gs://…` in Partition `20261202` (289 Zeilen), dann Workflow ohne Argument | 22:49:04 | `e58f1eba…` | **FAILED in `check_gate`** um 22:51:49 (23:51:49 CH): „Qualitätsschranke geschlossen … nicht bestandene Regeln: schluessel-unique-per-version, tag-24-zeilen-pro-version“. `transform-pizzeria` nicht gestartet (2 Executions vorher und nachher) | unverändert |
| (c) | v2 per `gcloud run jobs execute … DATEI=gs://…/pizzeria/datenausschnitt_v2.csv` zurück, Workflow ohne Argument | 22:56:55 | `04030846…` | **SUCCEEDED**, `passed: true`, Transform `gsrz7` | unverändert |

Quarantäne in raw nach (b): Partition `20261202` mit 289 Zeilen, doppelt `2026-10-03 13:00 Kasse (vor Ort + Telefon)`, `_datei = …/test/datenausschnitt_doppelt.csv`.
Nach (c): `20261202` 288 Zeilen, 288 eindeutige Schlüssel, `_datei = …/pizzeria/datenausschnitt_v2.csv`, Prüfsumme wieder gleich v1.

**Abweichung vom Auftrag:** Das Workflow-Argument `datei` gibt es nicht. `workflow-sa` hat nur Cloud Run Invoker, und die enthält
`run.jobs.runWithOverrides` nicht; die Rolle dafür ist bewusst nicht vergeben. Die fehlerhafte und die korrigierte Datei hat darum
ein Mensch mit `gcloud run jobs execute --update-env-vars` geladen; Workflow, Scan, Schranke und Alarm laufen wie im Betrieb.
`DATEI` braucht die volle URI (`gs://…`), weil `ingest-pizzeria` unverändert bleibt.

## Schritt 6: Zeitplan

| Zeitplan | Zustand | Zeit | Ziel | Identität |
|---|---|---|---|---|
| `pizzeria-pruefungen-montag` | ENABLED | `0 6 * * 1` Europe/Zurich | `pizzeria-elt`, Body `{}` | `pruefungen-sa` |
| `ingest-pizzeria-schedule` | PAUSED | `30 5 * * 1` | `ingest-pizzeria:run` | `scheduler-sa` |

Einmal von Hand ausgelöst (23:01:38): Execution `f2a628f6…` SUCCEEDED, Argument `null`. Identität `pruefungen-sa`, weil er
Workflows Invoker schon hat (keine neue Rolle) und `workflow-sa` sonst jeden Workflow starten könnte. Rollback-Befehle: `pipeline-pizzeria/README.md`.

## Schritt 7: Alarm

Richtlinie „Pizzeria Workflow fehlgeschlagen“, zwei Bedingungen (ODER):
- Workflow fehlgeschlagen: `workflow_id` in `pizzeria-elt`, `pizzeria-pipeline`, `pizzeria-pruefungen`
- Cloud-Run-Job fehlgeschlagen: `job_name` in `ingest-pizzeria`, `transform-pizzeria` (`completed_task_attempt_count`, `result = failed`)

Dokumentation: Owner Daniele (Daten), fachliche Eskalation Darren, Reaktion: Execution öffnen → Ergebnis des Scans in
`checks.pizzeria_raw_quality` lesen → Quarantäne in `pizzeria_raw` prüfen → korrigierte Datei derselben Version laden und
`pizzeria-elt` starten. Vorher-Stand in `pipeline-pizzeria/alarm_vorher.json`.

**Vorfall aus Test (b):** geöffnet 22:55:37 UTC (23:55:37 CH), Ressource `workflow_id: pizzeria-elt`, Zustand OPEN, von selbst
geschlossen 23:00:40 (Ereignis, kein Zustand; `notificationPrompts: OPENED`, also eine E-Mail beim Öffnen).
Nachweis über `GET monitoring.googleapis.com/v3/projects/…/alerts`. Die Alarm-E-Mail zu diesem Vorfall ist angekommen (bestätigt am 03.12.2026).

## Selbst prüfen (aus LEKTION-2.md, sinngemäss)

| Schritt | Punkt | Ergebnis |
|---|---|---|
| 1 | zwei Ordner `raw/pizzeria/version=…` | `version=20261112`, `version=20261202` |
| 1 | neue Partition, alte unverändert | `20261202` dazu, `20261112` 288 Zeilen wie vorher |
| 2 | Dateiliste vollständig | `dbt_project.yml`, `profiles.yml`, `Dockerfile`, `requirements.txt`, `README.md`, 2 Makros, `sources.yml`, `schema.yml`, 1 Staging-, 5 Mart-Modelle, 9 Tests |
| 2 | Staging filtert auf eine Version | `_PARTITIONDATE = DATE '2026-12-02'` (Literal aus `latest_version()`) |
| 2 | Fakten wie 03_elt.sql | status 1 pro Zeile, status 5 nur bei Absage |
| 3 | `transform-sa` Rollen | Job User (Projekt), Data Editor (2 Datasets), Data Viewer (raw) |
| 3 | Execution grün, `ERROR=0` | `s4bhx`, PASS=34 |
| 3 | Datasets angelegt | `pizzeria_staging`, `pizzeria_marts` (mit `bq mk`, nicht vom Job) |
| 4 | Version im Mart ist die neueste | `daten_version = 2026-12-02`, obwohl v1 zuletzt (in (a)) geladen wurde |
| 4 | Tabellen und Zeilen | 1 Staging (288), 5 Marts (12, 12, 6, 5, 432) |
| 5 | Workflow-Execution erfolgreich | (a), (c) und Zeitplan-Lauf SUCCEEDED |
| 5 | „Ausgeführt von“ `workflow-sa` | `ingest-pizzeria-xrdjr/qxzl7/fs5n9`, `transform-pizzeria-l84ct/gsrz7/bbl75` |
| 6 | Zeitplan zeigt auf den Workflow | `…/workflows/pizzeria-elt/executions`, nächster Lauf Mo 06:00 |
| 7 | Vorfall in Monitoring, E-Mail | geöffnet 22:55:37 UTC (23:55:37 CH), `pizzeria-elt`; Alarm-E-Mail angekommen (bestätigt am 03.12.2026) |

## Unterschied zur alten pizzeria-pipeline

| | `pizzeria-pipeline` (Stand 02.12.) | `pizzeria-elt` (Lektion 2) |
|---|---|---|
| Laden | `LOAD DATA` in `landing_datenausschnitt` (überschreibt) | Job `ingest-pizzeria`: Kopie im Bucket pro Version, Partition pro Version in `pizzeria_raw` |
| Schranke | `import_pruefung()` (SQL, I1–I6) auf der Landezone | Dataplex-Scan auf `pizzeria_raw`, `check_gate` |
| Transformation | `uebernehmen()`: MERGE, häuft an | dbt, Marts bei jedem Lauf voll neu aus einer Version |
| Prüfung danach | `pruefungen()` (0–Z2) | dbt-Tests (0–Z2, I5c, Schlüssel) |
| Ziel | `pizzeria_dwh` | `pizzeria_staging`, `pizzeria_marts` |
| Historie | eine Landezone | alle Versionen 90 Tage in raw, Originale im Bucket |

**Warum die alte Pipeline als Rollback stehen bleibt:** Sie ist getestet (Testprotokoll vom 02.12.), `pizzeria_dwh` ist identisch
mit den Marts, und der Rückweg ist ein einziger Befehl (Ziel-URI des Zeitplans). Bis `pizzeria-elt` einige Montage
ohne Eingriff gelaufen ist, kostet das Stehenlassen nichts.

## Entscheidung: Scan als Schranke statt Importprüfung

Der Scan ist die Schranke, weil er (1) die Rohschicht prüft, bevor irgendetwas gebaut wird, (2) jedes Ergebnis mit Regelname in
`checks.pizzeria_raw_quality` historisiert, (3) im Katalog bei der Tabelle steht und (4) dieselben Signale wie I1–I5 abdeckt.
Was der Scan nicht prüft, steht jetzt als dbt-Test: I5c (pizzen ≥ bestellungen). I2c ist mit vollem Neubau überflüssig.
I6 (Freshness) prüft heute niemand mehr; es war nur ein WARN, weil der Datenausschnitt fest ist. Kommt eine laufende Quelle,
gehört eine Freshness-Regel in den Scan.

## Für die Präsentation

Bisher lud ein Skript die CSV ungeprüft ins Staging und schrieb sie sofort ins Star Schema. Jetzt läuft jeden Montag ein
Workflow: Der Ingest legt jede Lieferung unverändert und versioniert ab, ein Dataplex-Scan prüft die Rohdaten mit neun Regeln,
und nur wenn alle bestehen, baut dbt das Star Schema neu und prüft es mit 28 Tests. Das Ergebnis stimmt Zeile für Zeile mit
dem bisherigen Data Warehouse überein (432 Faktenzeilen, 1294 Bestellungen, 2718 Pizzen). Im Test haben wir eine Datei
mit einer doppelten Zeile eingespielt: Die Schranke hat geschlossen, die Auswertung blieb auf dem letzten geprüften Stand,
und nach vier Minuten war der Alarm offen. Nach dem Laden der korrigierten Datei lief alles wieder durch. Die alte Pipeline
steht als Rückweg bereit.
