# Pizzeria-Pipeline mit Importprüfung (pizzeria-fix)

Projekt `daeng-banlar01-x4q9`, Region und BigQuery-Location `europe-west6`.
Datasets: `pizzeria_dwh` (Prod) und `pizzeria_dwh_test` (Test). Umgestellt am 02.12.2026.

## 1. Problem vorher

| Was | Vorher |
|---|---|
| Import | Lokales Skript `03_elt.sql`: `LOAD DATA OVERWRITE` der CSV **direkt ins Staging** (`stg_datenausschnitt`, alle Spalten STRING), danach im selben Skript zwei `MERGE` ins Star Schema. Keine Prüfung dazwischen. |
| Prüfung | Erst montags 06:00 durch den Workflow `pizzeria-pruefungen` (`CALL <dataset>.pruefungen()`). |
| Was die Prüfung sieht | Nur Fakt gegen Staging. Eine fehlerhafte Quelldatei steht in beiden, also passen beide zusammen, und die Prüfung meldet PASS. Doppelte, fehlende oder unplausible Zeilen und falsche Formate in der Datei bleiben unentdeckt. |
| Nicht atomar | Das Staging war schon überschrieben, wenn danach der MERGE scheiterte. Dann passten Staging und Star Schema nicht mehr zueinander. |
| Doppelte Zeile | Je nach Fall wurde sie still doppelt eingefügt (neuer Schlüssel), oder der MERGE brach ab („must match at most one source row“), nachdem das Staging schon überschrieben war. |
| Alarm | Die Alarmrichtlinie war nur an `pizzeria-pruefungen` gebunden. |

## 2. Neuer Ablauf

Workflow **`pizzeria-pipeline`** (`pipeline.yaml`), Service-Account `pruefungen-sa`, Zeitplan `pizzeria-pruefungen-montag` (Mo 06:00 Europe/Zurich, `{"dataset":"pizzeria_dwh"}`):

```
laden  ──►  import_pruefung  ──►  uebernehmen  ──►  pruefungen
CSV → landing_datenausschnitt   I1…I6 auf der    Landezone → Staging,   0…Z2 wie bisher
(LOAD DATA OVERWRITE)           Landezone        MERGE ins Star Schema   (Fakt vs. Staging)
                                FAIL ⇒ Abbruch   (eine Transaktion)
```

| Datei | Inhalt |
|---|---|
| `00_landing.sql` | Tabelle `<ds>.landing_datenausschnitt` (Landezone und Quarantäne, alle Spalten STRING) |
| `01_load.sql` | `LOAD DATA OVERWRITE` in die Landezone (der Workflow setzt Dataset und Datei ein) |
| `02_profil.sql` | Profil des Stagings, Grundlage für die Schwellen |
| `03_elt.sql` | Transformation (MERGE in `dim_datum` und `fakt_bestellung_stunde`), unverändert übernommen |
| `04_import_pruefung.sql` | Prozedur `<ds>.import_pruefung()`: Prüfungen I1–I6, Ergebnisse in `<ds>.pruefergebnisse`, bei FAIL Abbruch mit `ERROR` |
| `06_uebernehmen.sql` | Prozedur `<ds>.uebernehmen()`: in **einer Transaktion** zuerst `DELETE … WHERE TRUE` im Staging, dann INSERT aus der Landezone, dann die MERGE aus `03_elt.sql`. Bei einem Fehler `ROLLBACK`. |
| `pipeline.yaml` | Workflow `pizzeria-pipeline` |
| `alarm.json` | Alarmrichtlinie „Pizzeria Workflow fehlgeschlagen“ (beide Workflows, mit Dokumentation) |
| `ist/` | Stand vorher: `01_load.sql` + `03_elt.sql` (aus dem Jobverlauf rekonstruiert, zusammen inhaltsgleich mit `sql/pizzeria_star_schema/03_elt.sql`), `05_pruefungen.sql` (= `sql/pizzeria_star_schema/05_pruefungen.sql`), Workflow `pizzeria-pruefungen` Revision `000001-87d`, alte Alarmrichtlinie |
| `testnachweis/` | Protokolle aller Testläufe und des Prod-Laufs, Skripte zum Wiederholen |

**Argumente des Workflows:** `dataset` ist Pflicht und darf nur `pizzeria_dwh` oder `pizzeria_dwh_test` sein. `datei` ist optional. Standard ist `gs://daeng-banlar01-x4q9-raw/pizzeria/datenausschnitt_v1.csv`. Andere Dateien sind nur unter `gs://daeng-banlar01-x4q9-raw/test/*.csv` erlaubt, und nur zusammen mit `pizzeria_dwh_test`.

**Wiederholbarkeit:** Das Staging wird ersetzt, `dim_datum` und die Fakten laufen per MERGE auf ihren Schlüssel. Ein zweiter Lauf mit derselben Datei ändert nichts (Prüfsumme gleich, siehe Testprotokoll). Fakten zu Tagen, die in einer späteren Datei fehlen, würden stehen bleiben. I2c verhindert eine solche Datei.

**Schutz in `uebernehmen()`:** Die Prozedur läuft nur, wenn die letzte Importprüfung jünger ist als der letzte Ladevorgang in die Landezone und kein FAIL hat. Ein `CALL` von Hand an der Prüfung vorbei wird abgewiesen.

**Rechte:** Neu ist nur `roles/storage.objectViewer` für `pruefungen-sa` auf `gs://daeng-banlar01-x4q9-raw`. Schon vorhanden waren `bigquery.jobUser` und `workflows.invoker` im Projekt sowie `WRITER` auf beiden Datasets.

## 3. Alle Prüfungen

### Importprüfung `import_pruefung()` (neu, vor der Transformation, auf der Landezone)

Grundlage der Schwellen ist das Profil vom 02.12.2026 (`02_profil.sql`): 288 Zeilen = 12 Tage (nur Sa/So, 19.09.–25.10.2026) × 12 Stunden (11:00–22:00) × 2 Kanäle. Es gab keine Duplikate, keine leeren Schlüssel und keine nicht umwandelbaren Werte. `bestellungen_abgelehnt_app` ist bei der Kasse immer leer und bei der App immer gefüllt. Die Werte liegen bei angenommen 1–17, abgelehnt 0–5, pizzen 1–37, und pizzen ≥ angenommen gilt in 288 von 288 Zeilen.

| nr | Signal (Woche 11) | Regel | Schwelle | Begründung |
|---|---|---|---|---|
| I1 | Volume | Jeder Tag hat genau 24 Zeilen, und die Datei hat mindestens so viele Tage wie das aktuelle Staging | 24 Zeilen/Tag (12 h × 2 Kanäle), Tage ≥ Tage im Staging (heute 12), mindestens 1 Zeile | Keine feste Zeilenzahl. Die Datei darf um ganze Tage wachsen. Eine fehlende oder doppelte Zeile ändert die Tageszahl, eine abgeschnittene Datei oder ein Teilexport fällt unter das Staging. Im Detail stehen Ist und Soll. |
| I2a | Completeness | `datum`, `stunde`, `quelle_kanal`, `bestellungen_angenommen`, `pizzen` nicht leer | 0 Zeilen | Leere Schlüssel lassen sich nicht zuordnen. Die zwei Kennzahlen waren im Profil nie leer, und ohne sie wäre I5c nicht prüfbar. `bestellungen_abgelehnt_app` darf leer sein (Kasse = unbekannt, so im Fachmodell). |
| I2b | Completeness | Jede Kombination Tag (aus der Datei) × Stunde aus `dim_stunde` (11–22) × Kanal ist vorhanden | 0 fehlende | Der Grain der Fakten verlangt eine Zeile pro Tag, Stunde und Kanal. Im Detail steht die erste fehlende Kombination. |
| I2c | Completeness | Jeder Tag in `fakt_bestellung_stunde` kommt in der neuen Datei vor | 0 fehlende Tage | Die Datei ist ein Gesamtauszug. Ein fehlender Tag hiesse, dass das Staging Daten verliert, während die Fakten sie behalten, und die Prüfungen nach der Transformation würden auseinanderlaufen. Im Detail steht das erste fehlende Datum. |
| I3 | Schema | `SAFE.PARSE_DATE('%Y-%m-%d')` für `datum`, `stunde` im Format `H:00`/`HH:00`, `SAFE_CAST(… AS INT64)` für angenommen, abgelehnt, pizzen, temperatur | 0 Fehlschläge (leere Felder zählen nicht) | Die Transformation nutzt `CAST` ohne SAFE und würde mitten im MERGE abbrechen. Im Detail stehen Spalte, Wert, Datum, Stunde und Kanal. |
| I4 | Eindeutigkeit | (datum, stunde, quelle_kanal) einmalig | 0 Duplikate | Duplikate verdoppeln Fakten oder lassen den MERGE abbrechen. |
| I5a | Distribution | angenommen, abgelehnt, pizzen ≥ 0 | 0 Zeilen | Mengen können nicht negativ sein. Im Profil ist das Minimum 0. |
| I5b | Distribution | `stunde` in `dim_stunde`. `quelle_kanal` in der Zuordnung aus `03_elt.sql` (`Kasse (vor Ort + Telefon)` → 9, `App` → 10), und die ID existiert in `dim_kanal` | 0 unbekannte | Ein unbekannter Wert ergäbe einen verwaisten Fremdschlüssel bzw. `kanal_id` NULL. `dim_kanal` enthält die CSV-Texte nicht, darum wird zweistufig geprüft. |
| I5c | Distribution | pizzen ≥ bestellungen_angenommen | 0 Zeilen | Jede angenommene Bestellung hat mindestens eine Pizza. Das Profil bestätigt die Regel für alle 288 Zeilen. |
| I6 | Freshness | Datum der neuesten Zeile protokollieren | > 7 Tage alt ⇒ **WARN** (kein FAIL) | Die Datei ist ein fester Datenausschnitt (neuestes Datum 25.10.2026), der nicht nachgeliefert wird. Ein FAIL würde jeden Lauf blockieren und den Alarm entwerten. WARN macht das Alter sichtbar, ohne die Pipeline zu stoppen. Mit Live-Daten wird I6 zu FAIL hochgestuft. |

Abschlussprüfung: Hat der Lauf mindestens ein FAIL (oder keine Ergebniszeile), endet die Prozedur mit `ERROR`. Die Meldung enthält alle FAIL mit Detail und die `pruef_zeit`. WARN zählt nicht.

### Prüfungen `pruefungen()` (unverändert, nach der Transformation, Fakt gegen Staging)

| nr | Signal | Regel | Schwelle |
|---|---|---|---|
| 0 | Volume | Staging nicht leer | > 0 Zeilen |
| 1a | Konsistenz | Summe angenommene Bestellungen Fakt = Staging | gleich |
| 1b | Konsistenz | Summe Pizzen Fakt = Staging | gleich |
| 2 | Eindeutigkeit | Keine doppelten Schlüssel (datum, stunde, kanal, status) in den Fakten | 0 |
| 3 | Referenzielle Integrität | Keine verwaisten Fremdschlüssel | 0 |
| 6a | Volume | Faktenzeilen = Staging-Zeilen + Staging-Zeilen mit Absage | gleich (heute 432 = 288 + 144) |
| 6b | Konsistenz | Summe App-Absagen Fakt = Staging | gleich |
| Z1 | Konsistenz | Wetter, Temperatur, Event und Wochentag pro Datum eindeutig | 0 |
| Z2 | Konsistenz | Wochentag aus der CSV = berechneter Wochentag in `dim_datum` | 0 |

## 4. Fallback und Quarantäne

* Bei FAIL in `import_pruefung` laufen `uebernehmen` und `pruefungen` nicht. **Staging und Star Schema behalten den letzten geprüften Stand.**
* Die abgelehnte Datei bleibt unverändert in `<ds>.landing_datenausschnitt` (Quarantäne), bis die nächste Datei geladen wird.
* Scheitert `uebernehmen` mitten in der Transaktion, wird alles zurückgerollt (Meldung „uebernehmen fehlgeschlagen und zurueckgerollt: …“).
* Nach der Korrektur die korrigierte Datei an denselben Ort legen und `pizzeria-pipeline` starten (oder auf den Montag warten).

## 5. Owner und Reaktionsweg

Alarmrichtlinie **„Pizzeria Workflow fehlgeschlagen“** (`alarm.json`). Sie löst aus, wenn `pizzeria-pipeline` oder `pizzeria-pruefungen` mit FAILED endet, und schickt eine E-Mail an den bestehenden Kanal. Läufe, die kurz hintereinander scheitern, fasst Monitoring zu einem Vorfall zusammen (Fenster 5 Minuten).

* **Owner:** Daniele (Daten). **Fachliche Eskalation:** Darren.
* Reaktion:
  1. Execution öffnen: Console → Workflows → `pizzeria-pipeline` → Executions → fehlgeschlagene Execution. Die Meldung nennt den Schritt, die Prüfungen mit FAIL samt Detail und die `pruef_zeit`.
  2. `pruefergebnisse` für die `pruef_zeit` lesen:
     `SELECT nr, pruefung, ergebnis, detail FROM pizzeria_dwh.pruefergebnisse WHERE pruef_zeit = TIMESTAMP '<pruef_zeit>' ORDER BY nr`
  3. Landezone (Quarantäne) prüfen: `pizzeria_dwh.landing_datenausschnitt`.
* Bis zur Korrektur gilt der letzte geprüfte Stand im Star Schema.

## 6. Rollback

Die Umstellung hat keine Daten im Star Schema verändert. Die Prüfsummen von Fakten, Staging und `dim_datum` in Prod sind vor und nach dem ersten Lauf gleich. Zurück auf den alten Stand:

1. **Zeitplan** zurück auf den alten Workflow (das ist der eigentliche Rollback):
   ```
   gcloud scheduler jobs update http pizzeria-pruefungen-montag --project=daeng-banlar01-x4q9 --location=europe-west6 \
     --uri=https://workflowexecutions.googleapis.com/v1/projects/daeng-banlar01-x4q9/locations/europe-west6/workflows/pizzeria-pruefungen/executions
   ```
2. **Workflow `pizzeria-pruefungen`** wurde nicht verändert (Revision `000001-87d`). Quelle zur Sicherheit in `ist/pizzeria-pruefungen_000001-87d.yaml`. Workflows kennt kein „zurück auf Revision X“, ein Rollback hiesse, diese Datei neu zu deployen.
3. **Alarmrichtlinie** (optional; die neue Fassung umfasst den alten Workflow weiterhin):
   `gcloud monitoring policies update projects/daeng-banlar01-x4q9/alertPolicies/5452976714559600049 --policy-from-file=pizzeria-fix/ist/alarm_ist.json`
   Hinweis: Beim ersten Export der alten Richtlinie gingen in der Windows-Konsole drei Sonderzeichen des Dokumentationstexts verloren. Sie sind in `ist/alarm_ist.json` sinngemäss rekonstruiert (Ö, ü, →). Filter und Kanal sind original.
4. **Bucket-Recht** (optional): `gcloud storage buckets remove-iam-policy-binding gs://daeng-banlar01-x4q9-raw --member=serviceAccount:<workflow-sa-email> --role=roles/storage.objectViewer`
   (`<workflow-sa-email>` = E-Mail-Adresse des Service-Accounts `pruefungen-sa` im Projekt.)
5. Landezone, `import_pruefung()`, `uebernehmen()` und der Workflow `pizzeria-pipeline` stören den alten Ablauf nicht und können stehen bleiben. Nichts davon wird gelöscht.
6. Danach müsste der Import wieder von Hand mit `ist/01_load.sql` und `ist/03_elt.sql` laufen.

## 7. Tests wiederholen

Testdateien liegen dauerhaft unter `gs://daeng-banlar01-x4q9-raw/test/`:
`datenausschnitt_gut.csv` (= Original), `datenausschnitt_doppelt.csv` (Zeile 2026-10-03 13:00 Kasse doppelt), `datenausschnitt_stunde_fehlt.csv` (2026-10-10 14:00 Kasse entfernt), `datenausschnitt_pizzen_abc.csv` (2026-10-17 15:00 Kasse, pizzen = `abc`). Am Bucket hängt kein Trigger.

Einzelner Lauf:
```
gcloud workflows run pizzeria-pipeline --project=daeng-banlar01-x4q9 --location=europe-west6 \
  --data='{"dataset":"pizzeria_dwh_test","datei":"gs://daeng-banlar01-x4q9-raw/test/datenausschnitt_doppelt.csv"}'
```

Mit Nachweis (Status, Importprüfung, Prüfsummen von Test und Prod, Dry-Run vor jeder Abfrage):
```
bash pizzeria-fix/testnachweis/lauf.sh <lauf-nr> <dateiname unter test/>
```
Das Skript schreibt sein Protokoll als `lauf_<nr>.txt` in seinen eigenen Ordner. Bestehende Protokolle mit derselben Nummer werden überschrieben, darum neue Nummern verwenden.
In Git Bash unter Windows braucht `gcloud` vorher
`export CLOUDSDK_PYTHON="$LOCALAPPDATA/Google/Cloud SDK/google-cloud-sdk/platform/bundledpython/python.exe"`.

Erwartung: gut ⇒ SUCCEEDED, I6 WARN, Fakten 432 mit gleicher Prüfsumme. doppelt ⇒ FAILED (I1, I4). Stunde fehlt ⇒ FAILED (I1, I2b). abc ⇒ FAILED (I3). Danach einmal „gut“ laufen lassen, damit die Landezone im Test wieder sauber ist.

Neue Prozeduren vor dem Anlegen prüfen: Der Dry-Run von `CREATE PROCEDURE` prüft nur die Syntax. Spaltennamen und Typen prüft erst ein Dry-Run des Inhalts (siehe Lauf 0 im Testprotokoll).

## 8. Für die Präsentation

Vorher lud ein lokales Skript die CSV ungeprüft direkt ins Staging und schrieb sie sofort ins Star Schema. Geprüft wurde erst am Montag, und dann nur, ob Fakt und Staging zueinander passen. Das tun sie aber auch dann, wenn beide aus einer fehlerhaften Datei stammen. Eine doppelte, fehlende oder unlesbare Zeile wäre also unbemerkt in die Auswertungen gelangt. Jetzt landet die Datei zuerst in einer Landezone, die zugleich Quarantäne ist. Dort prüft `import_pruefung()` die Signale aus Woche 11: Volume, Completeness, Schema, Eindeutigkeit, Distribution und Freshness. Die Schwellen sind aus dem Profil der echten Daten abgeleitet. Erst wenn nichts FAIL ist, übernimmt `uebernehmen()` die Datei in einer einzigen Transaktion ins Staging und ins Star Schema. Danach laufen die bisherigen Prüfungen als zweite Kontrolle. Scheitert eine Prüfung, bleibt das Star Schema auf dem letzten geprüften Stand. Die E-Mail an den Owner nennt Prüfung, Zeile und Wert. Alle drei Fehlertests (doppelte Zeile, fehlende Stunde, „abc“ statt Zahl) wurden erkannt, ohne dass sich eine einzige Faktenzeile änderte.
