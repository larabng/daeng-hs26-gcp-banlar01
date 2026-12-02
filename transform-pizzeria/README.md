# transform-pizzeria: Star Schema mit dbt

Cloud-Run-Job `transform-pizzeria` (läuft als `transform-sa`): `dbt build` baut aus der **neuesten** Partition von
`pizzeria_raw.datenausschnitt` das Staging `pizzeria_staging.stg_datenausschnitt` und die Marts
`pizzeria_marts.dim_datum`, `dim_stunde`, `dim_kanal`, `dim_bestellstatus`, `fakt_bestellung_stunde`
(Logik und Grain wie `pizzeria_dwh`, bei jedem Lauf vollständig ersetzt), danach 28 Tests.
Die Prüfungen 0, 1a, 1b, 2, 3, 6a, 6b, Z1, Z2 aus `05_pruefungen.sql` und I5c aus der Importprüfung sind dbt-Tests.

Dateien: `SPEC.md` (Spezifikation), `dbt_project.yml`, `profiles.yml`, `macros/`, `models/`, `tests/`, `Dockerfile`, `requirements.txt`.

Lokal starten (Application Default Credentials, Datasets `pizzeria_staging` und `pizzeria_marts` müssen existieren):
`DBT_PROJECT=daeng-banlar01-x4q9 dbt build --profiles-dir . --target prod`

## Warum I2c hier entfällt

I2c (jeder Tag der Fakten steht in der neuen Datei) schützte `pizzeria_dwh`, weil der MERGE dort **anhäuft**: Fehlte ein Tag
in einer neuen Datei, blieben seine alten Fakten stehen und passten nicht mehr zum Staging. Hier werden die Marts bei jedem
Lauf **vollständig** aus genau einer Version neu gebaut. Ein Tag, der in der Datei fehlt, fehlt darum auch in den Fakten;
alte Zeilen können nicht stehen bleiben. Ob eine Datei zu wenige Tage hat, ist eine Frage an die Rohdaten (Volumen) und
gehört in den Scan bzw. in einen künftigen Vergleich zwischen Versionen.

## Grenzen

- Die Tests laufen nach dem Bau. Scheitert ein Test auf den Marts, sind die Marts schon ersetzt und der Job endet mit Fehler
  (Alarm). Die eigentliche Schranke davor ist der Scan `pizzeria-raw-quality` im Workflow `pizzeria-elt`.
- `latest_version()` bricht ab, wenn `pizzeria_raw.datenausschnitt` keine Partition hat (Ablauf nach 90 Tagen).
- `transform-sa` darf nur `pizzeria_staging` und `pizzeria_marts` schreiben und `pizzeria_raw` lesen; dbt legt deshalb keine
  Datasets an, sie werden mit `bq mk` angelegt.
