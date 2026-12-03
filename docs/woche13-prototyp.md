# Woche 13: Mini-Prototyp Empfehlung Aushilfen

Stand: 03.12.2026

**Frage:** Wie viele Aushilfen braucht es am Wochenende am Abend?

**Umsetzung:** Table Function `pizzeria_automation.empfehlung_aushilfen(stichtag DATE)` (SQL: [`sql/06_empfehlung.sql`](../sql/06_empfehlung.sql)). Sie liest nur aus `pizzeria_marts`. Das Dataset `pizzeria_automation` (europe-west6) enthält nur diese Funktion. Die erste Fassung als View vom selben Tag wurde durch die Funktion ersetzt und gelöscht. `pizzeria_dwh` und `pizzeria_marts` wurden nicht verändert.

```sql
SELECT * FROM pizzeria_automation.empfehlung_aushilfen(CURRENT_DATE('Europe/Zurich'));
SELECT * FROM pizzeria_automation.empfehlung_aushilfen(DATE '2026-10-28');
```

## Regeln

| Schritt | Regel |
|---|---|
| Daten | nur Tage bis und mit Stichtag |
| Stundenfenster | 18:00 bis 21:00, also die Stunden 18, 19 und 20 |
| Bestellungen | angenommene Bestellungen (Status `angenommen`), Summe über alle Kanäle |
| Pro Tag | stärkste Stunde im Fenster, bei Gleichstand die frühere |
| Pro Wochentag | Mittel, tiefster und höchster Wert der stärksten Stunden, Anzahl Tage |
| Aushilfen | obere Spanne (= höchster Wert) ≤ 24 → 0, 25 bis 36 → 1, über 36 → 2 |
| Status `keine Daten` | keine Tage mit diesem Wochentag bis zum Stichtag (heute der Freitag) |
| Status `keine Empfehlung` | Der letzte Tag mit Daten liegt mehr als 7 Tage vor dem Stichtag. |
| Status `Empfehlung` | sonst. Nur dann ist `aushilfen_empfohlen` gefüllt. |

Die Funktion liefert immer drei Zeilen: Fr, Sa und So. Massgebend für die 7 Tage ist der letzte Geschäftstag im Mart (`MAX(dim_datum.datum)`), nicht die Spalte `daten_version`. Diese ist überall 2026-12-02 und würde auch alte, neu geladene Daten als frisch ausweisen.

## Warum es keine Freitage gibt

- **Bestand:** Der Datenausschnitt enthält 12 Tage: 6 Samstage (19.09. bis 24.10.2026) und 6 Sonntage (20.09. bis 25.10.2026), aber keinen Freitag. Das war schon in Woche 10 belegt (`docs/woche10/korrekturen-woche9.md`, `docs/woche10/eignungsrisiko-verbesserungen.md`). `pizzeria_marts` hat dieselben 12 Tage.
- **Ursprung:** Die Lücke entsteht nicht in der Pipeline. Die Rohdatei `datenausschnitt_v1.csv` hat 288 Datenzeilen, und alle 288 kommen im Staging an (Prüfung 0, `docs/woche11/end-to-end-beispiel.md`). Die Freitage fehlen also schon in der gelieferten Datei.
- **Offen:** Warum der Ausschnitt nur Wochenenden enthält, ist im Repo nicht dokumentiert.

## Warum wir keine Daten ergänzen

- **Keine Quelle:** Für Freitage gibt es keine Daten. Ergänzen hiesse, Werte zu erfinden oder Samstage als Freitage zu kopieren. Damit würde die Annahme „der Freitag läuft wie der Samstag“ (`docs/woche10/workshop.md`, vermutet) in den Daten verschwinden, statt offen dazustehen.
- **Schein-Genauigkeit:** Eine Empfehlung auf ergänzten Daten sähe genauso belastbar aus wie eine gemessene. Die Zeile `Fr | keine Daten | keine Freitage im Datenausschnitt, nach Erfahrung planen` sagt dagegen deutlich, dass der Freitag nach Erfahrung geplant werden muss.
- **Geprüfte Grundlage:** `pizzeria_dwh` und `pizzeria_marts` bleiben unverändert, so wie sie geladen und geprüft wurden.
- **Wenn Freitage kommen:** Liefert ein neuer Ausschnitt Freitage, rechnet die Funktion sie ohne Änderung mit.

## Ergebnisse vom 03.12.2026

**Stichtag `CURRENT_DATE()` = 2026-12-03**

| wochentag | tage | mittel | tief | hoch | nach Regel | empfohlen | status | grund |
|---|---:|---:|---:|---:|---:|---:|---|---|
| Fr | 0 | – | – | – | – | – | keine Daten | keine Freitage im Datenausschnitt, nach Erfahrung planen |
| Sa | 6 | 22.7 | 18 | 27 | 1 | – | keine Empfehlung | letzte Daten vom 2026-10-25, 39 Tage vor dem Stichtag (mehr als 7) |
| So | 6 | 20.7 | 18 | 24 | 0 | – | keine Empfehlung | letzte Daten vom 2026-10-25, 39 Tage vor dem Stichtag (mehr als 7) |

**Stichtag `DATE '2026-10-28'`**

| wochentag | tage | mittel | tief | hoch | nach Regel | empfohlen | status | grund |
|---|---:|---:|---:|---:|---:|---:|---|---|
| Fr | 0 | – | – | – | – | – | keine Daten | keine Freitage im Datenausschnitt, nach Erfahrung planen |
| Sa | 6 | 22.7 | 18 | 27 | 1 | **1** | Empfehlung | – |
| So | 6 | 20.7 | 18 | 24 | 0 | **0** | Empfehlung | – |

Am 28.10. sind die letzten Daten 3 Tage alt. Die Funktion empfiehlt dann 1 Aushilfe am Samstag und keine am Sonntag. Am 03.12. sind dieselben Daten 39 Tage alt, und es gibt keine Empfehlung.

## Stärkste Stunde pro Samstag und Sonntag

| datum | wt | stärkste Stunde | Bestellungen | Höchstwert des Wochentags | Event | Wetter |
|---|---|---:|---:|---|---|---|
| 19.09. | Sa | 19 | 18 | | | sonnig, 24 °C |
| 26.09. | Sa | 19 | 21 | | | Regen, 14 °C |
| **03.10.** | **Sa** | **19** | **23** | | **Dorffest** | bewölkt, 17 °C |
| 10.10. | Sa | 19 | 24 | | | bewölkt, 12 °C |
| 17.10. | Sa | 19 | 23 | | | sonnig, 16 °C |
| 24.10. | Sa | 19 | 27 | ja | | Regen, 9 °C |
| 20.09. | So | 19 | 21 | | | bewölkt, 21 °C |
| 27.09. | So | 19 | 24 | ja | | Regen, 13 °C |
| 04.10. | So | 19 | 20 | | | sonnig, 19 °C |
| 11.10. | So | 19 | 22 | | | Regen, 11 °C |
| 18.10. | So | 20 | 18 | | Fussball-Final (TV) | bewölkt, 14 °C |
| 25.10. | So | 19 | 19 | | | bewölkt, 10 °C |

**War der Höchstwert 27 am Dorffest?** Nein. Die 27 stammt vom Samstag, 24.10. (Regen, 9 °C). Am Dorffest, 03.10., waren es 23, zusammen mit dem 17.10. der dritthöchste Samstag. Am Sonntag mit dem Fussball-Final (18.10.) gab es mit 18 den tiefsten Sonntagswert, und die stärkste Stunde lag ausnahmsweise um 20 Uhr.

Abfrage dazu (gleiche Logik wie die Funktion, ohne Stichtag):

```sql
WITH pro_stunde AS (
  SELECT d.datum, d.wochentag, d.event_name, d.wetter_ist, d.temperatur_ist_c,
         f.stunde_id, SUM(f.anzahl_bestellungen) AS bestellungen
  FROM pizzeria_marts.fakt_bestellung_stunde AS f
  JOIN pizzeria_marts.dim_datum         AS d USING (datum_id)
  JOIN pizzeria_marts.dim_stunde        AS s USING (stunde_id)
  JOIN pizzeria_marts.dim_bestellstatus AS b USING (status_id)
  WHERE b.status = 'angenommen'
    AND s.stunde_von >= TIME '18:00:00' AND s.stunde_bis <= TIME '21:00:00'
    AND EXTRACT(DAYOFWEEK FROM d.datum) IN (7, 1)
  GROUP BY d.datum, d.wochentag, d.event_name, d.wetter_ist, d.temperatur_ist_c, f.stunde_id
),
staerkste AS (
  SELECT * FROM pro_stunde
  QUALIFY ROW_NUMBER() OVER (PARTITION BY datum ORDER BY bestellungen DESC, stunde_id) = 1
)
SELECT datum, wochentag, stunde_id AS staerkste_stunde, bestellungen,
       bestellungen = MAX(bestellungen) OVER (PARTITION BY wochentag) AS hoechstwert_wochentag,
       IF(datum = DATE '2026-10-03', '<< Dorffest', '') AS markierung,
       event_name, wetter_ist, temperatur_ist_c
FROM staerkste
ORDER BY IF(wochentag = 'Sa', 1, 2), datum;
```

## Grenzen

- **Ausreisser:** Die obere Spanne ist der höchste Einzelwert. Am Samstag entscheidet allein der 24.10. über die 1 Aushilfe. Ohne diesen Tag läge der Höchstwert bei 24, also 0 Aushilfen.
- **Wenige Tage:** Pro Wochentag gibt es nur 6 Tage. Ob sie typisch sind, ist offen.
- **Eventtage:** Eventtage werden nicht gesondert behandelt. Das Dorffest fliesst normal ein, bestimmt den Höchstwert hier aber nicht.
- **Absagen:** Abgelehnte Bestellungen zählen nicht. Mit ihnen blieben die Höchstwerte gleich (Sa 27, So 24). Die Kasse erfasst ohnehin keine Absagen, ihre Nachfrage ist nur eine Untergrenze (Woche 10).
- **Kanäle:** Die Kanäle werden summiert. Enthält der Mart später für denselben Tag sowohl aufgeteilte Kanäle (1 bis 4) als auch nicht aufgeteilte (9, 10), wird doppelt gezählt.
- **Zeitzone:** `CURRENT_DATE()` rechnet in UTC. Zwischen Mitternacht und 1 Uhr (Sommerzeit 2 Uhr) Schweizer Zeit liefert es noch den Vortag. Für den Alltag deshalb `CURRENT_DATE('Europe/Zurich')` verwenden.

## Belege

| Schritt | Job-ID | Dry Run (Bytes) |
|---|---|---:|
| Erkundung `dim_datum` | `w13_q1_dim_datum_20261203_101313` | 877 |
| Erkundung Dimensionen | `w13_q2_dims_20261203_101313` | 968 |
| Erkundung `daten_version` | `w13_q4_daten_version_20261203_101313` | 3 552 |
| Erkundung Bestellungen pro Tag und Stunde | `w13_q3_fakt_tag_stunde_20261203_101313` | 14 064 |
| View anlegen (erste Fassung) | `w13_create_view_20261203_101545` | 0 |
| View ausführen (erste Fassung) | `w13_view_run_20261203_101558` | 14 400 |
| Table Function anlegen | `w13_create_tvf_20261203_105741` | 0 |
| View löschen (`DROP VIEW`) | `w13_drop_view_20261203_105754` | – |
| Aufruf mit `CURRENT_DATE()` | `w13_r1_current_date_20261203_105821` | 14 400 |
| Aufruf mit `DATE '2026-10-28'` | `w13_r2_20261028_20261203_105821` | 14 400 |
| Stärkste Stunde pro Tag | `w13_r3_tage_20261203_105821` | 14 677 |

Pro gelesener Tabelle werden mindestens 10 MB abgerechnet. Ein Aufruf der Funktion liest vier Tabellen und kostet damit 40 MB.

**Gegenprobe:** Vor allen Änderungen und nach dem letzten Lauf waren Zeilenzahl und letzte Änderung aller 13 Tabellen in `pizzeria_dwh` und `pizzeria_marts` identisch (`bq show`, nur Metadaten).
