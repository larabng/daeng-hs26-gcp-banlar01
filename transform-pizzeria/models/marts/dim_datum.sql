-- dim_datum: eine Zeile pro Tag der neuesten Version.
-- Wetter und Event gelten pro Tag und nicht pro Stunde; sie stehen darum hier und nicht in den Fakten (BCNF).
-- Logik wie in 03_elt.sql, nur ohne MERGE: der Mart wird bei jedem Lauf vollständig ersetzt.

with tage as (
    select
        datum,
        any_value(wetter_prognose_do)                as wetter_prognose_do,
        any_value(wetter_ist)                        as wetter_ist,
        cast(any_value(temperatur_ist_c) as int64)   as temperatur_ist_c,
        any_value(event)                             as event_name,
        any_value(daten_version)                     as daten_version
    from {{ ref('stg_datenausschnitt') }}
    group by datum
)

select
    cast(format_date('%Y%m%d', datum) as int64)                                              as datum_id,
    datum,
    -- Berechnet und nicht aus der Datei übernommen; der Test z2 vergleicht beides.
    ['So', 'Mo', 'Di', 'Mi', 'Do', 'Fr', 'Sa'][offset(extract(dayofweek from datum) - 1)]   as wochentag,
    extract(dayofweek from datum) in (1, 7)                                                  as ist_wochenende,
    extract(isoweek from datum)                                                              as kalenderwoche,
    extract(month from datum)                                                                as monat,
    extract(year from datum)                                                                 as jahr,
    wetter_prognose_do,
    wetter_ist,
    temperatur_ist_c,
    event_name,
    event_name is not null                                                                   as ist_eventtag,
    daten_version
from tage
