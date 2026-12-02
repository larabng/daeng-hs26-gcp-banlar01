# pipeline-pizzeria: Workflow pizzeria-elt, Zeitplan, Alarm

| Datei | Inhalt |
|---|---|
| `workflow.yaml` | Workflow `pizzeria-elt` (Vorlage `pipeline/workflow.yaml`): `run_ingest` → `run_quality_scan` → `wait_for_scan` → `check_gate` → `run_transform` |
| `alarm.json` | Alarmrichtlinie „Pizzeria Workflow fehlgeschlagen“ (Stand nach Lektion 2) |
| `alarm_vorher.json` | dieselbe Richtlinie vor Lektion 2 (für den Rollback) |

**Ablauf.** Zeitplan `pizzeria-pruefungen-montag` (Mo 06:00 Europe/Zurich, Identität `pruefungen-sa`, kein Argument) startet
`pizzeria-elt` (läuft als `workflow-sa`): Job `ingest-pizzeria` lädt die CSV in `pizzeria_raw.datenausschnitt$<version>`,
Scan `pizzeria-raw-quality` prüft die **ganze** Tabelle, `check_gate` lässt nur bei `passed = true` weiter, dann baut
`transform-pizzeria` (dbt) Staging und Marts neu. Schliesst die Schranke, endet der Workflow mit FAILED
(„Qualitätsschranke geschlossen … nicht bestandene Regeln: […]“) und die Marts behalten den letzten geprüften Stand.

**Rollen von `workflow-sa` (genau die aus Lektion 2):** Cloud Run Invoker auf `ingest-pizzeria` und `transform-pizzeria`,
Cloud Run Viewer und Logs Writer auf dem Projekt, Dataplex DataScan Editor nur auf dem Scan `pizzeria-raw-quality`.

**Kein Argument `datei`.** Ein Override der Umgebungsvariable `DATEI` beim Start eines Jobs braucht die Berechtigung
`run.jobs.runWithOverrides`. Cloud Run Invoker enthält sie nicht (nur `run.jobs.run`). Die Rolle dafür
(Cloud Run Jobs Executor With Overrides) ist **bewusst nicht** vergeben: Der Workflow soll nur die Standarddatei laden
können, nicht eine beliebige Datei im Bucket. Eine andere Datei lädt ein Mensch mit Owner-Rechten von Hand:
`gcloud run jobs execute ingest-pizzeria --region europe-west6 --wait --update-env-vars DATEI=gs://<projekt>-raw/<pfad>.csv`.

## Abgelehnte Lieferung: Quarantäne in raw (Fallback A)

Die Version ist das **Änderungsdatum** der Datei. Eine fehlerhafte Datei landet in ihrer Partition in `pizzeria_raw`
und **bleibt dort**. Weil der Scan die ganze Tabelle prüft, schliesst die Schranke bei **jedem** weiteren Lauf, bis eine
korrigierte Datei **derselben Version** die Partition ersetzt. Das ist gewollt: Die Marts behalten den letzten geprüften
Stand, und niemand übersieht die Lieferung, weil jeder Lauf erneut Alarm schlägt.
Wiederherstellen: korrigierte Datei derselben Version laden (Befehl oben), dann `pizzeria-elt` ohne Argument starten.
Achtung: eine **heute** hochgeladene Korrektur hat das Datum von heute, also eine neue Version. Sie ersetzt die fehlerhafte
Partition nicht; dann muss die Korrektur die Partition der fehlerhaften Version treffen (gleiches Änderungsdatum) oder ein
Mensch entscheidet, die fehlerhafte Partition in raw zu ersetzen.

## Zeitplan: warum `pruefungen-sa`

`pruefungen-sa` hat schon `roles/workflows.invoker` auf dem Projekt und startete den Zeitplan bereits vorher. Es braucht keine
neue Rolle, und der Rollback ist nur das Ziel-URI. `workflow-sa` bekommt diese Rolle absichtlich nicht: Workflows Invoker
gibt es nur auf dem Projekt, `workflow-sa` könnte damit jeden Workflow starten, auch sich selbst.
`ingest-pizzeria-schedule` ist **pausiert** (nicht gelöscht), weil der Ingest jetzt im Workflow läuft.

## Rollback

```bash
# Zeitplan zurück auf die alte Pipeline (Stand nach dem 02.12., mit Importprüfung)
gcloud scheduler jobs update http pizzeria-pruefungen-montag --location=europe-west6 \
  --uri=https://workflowexecutions.googleapis.com/v1/projects/daeng-banlar01-x4q9/locations/europe-west6/workflows/pizzeria-pipeline/executions \
  --message-body='{"argument": "{\"dataset\": \"pizzeria_dwh\"}"}'

# Zeitplan von Lektion 1 wieder aktivieren (nur wenn ingest-pizzeria wieder allein laufen soll)
gcloud scheduler jobs resume ingest-pizzeria-schedule --location=europe-west6

# Alarmrichtlinie auf den Stand vor Lektion 2
gcloud monitoring policies update projects/daeng-banlar01-x4q9/alertPolicies/5452976714559600049 \
  --policy-from-file=pipeline-pizzeria/alarm_vorher.json
```

`pizzeria-pipeline`, `pizzeria-pruefungen`, `pizzeria_dwh` und `pizzeria_dwh_test` sind unverändert und bleiben als Rollback stehen.
Seit der Umstellung aktualisiert der Zeitplan `pizzeria_dwh` nicht mehr; nach einem Rollback tut er es wieder.
