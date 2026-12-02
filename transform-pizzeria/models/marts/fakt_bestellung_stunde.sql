-- fakt_bestellung_stunde: eine Zeile pro Datum x Stunde x Kanal x Bestellstatus, wie in 03_elt.sql.
-- Der Mart bildet genau eine Version ab, die neueste, und wird bei jedem Lauf ganz ersetzt.
-- Über zwei Versionen stünden dieselben Bestellungen doppelt darin. Wer Versionen über die Zeit
-- vergleichen will, baut daraus eine Snapshot-Tabelle; das ist hier nicht Teil der Lektion.

with stg as (
    select
        cast(format_date('%Y%m%d', datum) as int64) as datum_id,
        stunde_id,
        kanal_id,
        bestellungen_angenommen,
        bestellungen_abgelehnt_app,
        pizzen,
        daten_version
    from {{ ref('stg_datenausschnitt') }}
)

-- Jede Zeile der Datei ergibt eine Zeile "angenommen".
select
    datum_id, stunde_id, kanal_id,
    1                          as status_id,
    bestellungen_angenommen    as anzahl_bestellungen,
    pizzen                     as anzahl_pizzen,
    cast(null as int64)        as summe_durchlaufzeit_min,
    daten_version
from stg

union all

-- Nur wo die Datei Absagen nennt (heute nur die App), zusätzlich eine Zeile "abgelehnt, ohne Angabe".
-- Leer bei der Kasse heisst unbekannt: dafür entsteht keine Zeile, statt einer erfundenen 0.
select
    datum_id, stunde_id, kanal_id,
    5                          as status_id,
    bestellungen_abgelehnt_app as anzahl_bestellungen,
    cast(null as int64)        as anzahl_pizzen,
    cast(null as int64)        as summe_durchlaufzeit_min,
    daten_version
from stg
where bestellungen_abgelehnt_app is not null
