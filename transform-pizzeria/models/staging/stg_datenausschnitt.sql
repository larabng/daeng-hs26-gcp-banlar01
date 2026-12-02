-- Staging: die neueste Version des Datenausschnitts, aufgeräumt und typisiert. Gerechnet wird hier nichts.
-- Nur eine Version, weil jede Version ein vollständiger Ausschnitt ist; zwei Versionen ergäben doppelte Bestellungen.
-- CAST ohne SAFE: was die Qualitätsschranke (Scan pizzeria-raw-quality) passiert hat, muss sich umwandeln lassen.
-- Lässt es sich trotzdem nicht umwandeln, soll der Lauf laut scheitern statt still NULL zu schreiben.

with roh as (
    select *, _PARTITIONDATE as daten_version
    from {{ source('pizzeria_raw', 'datenausschnitt') }}
    -- Literal statt Unterabfrage, damit BigQuery nur diese eine Partition liest.
    where _PARTITIONDATE = {{ latest_version() }}
)

select
    parse_date('%Y-%m-%d', trim(datum))                                as datum,
    nullif(trim(wochentag), '')                                        as wochentag,
    -- "19:00" -> 19, der Schlüssel von dim_stunde
    cast(split(trim(stunde), ':')[offset(0)] as int64)                 as stunde_id,
    trim(quelle_kanal)                                                 as quelle_kanal,
    -- Dieselbe Zuordnung wie in 03_elt.sql. Die Datei trennt Kasse und App nicht weiter auf,
    -- darum die Sammelkanäle 9 und 10. Ein unbekannter Kanal wird NULL und fällt im Test not_null auf.
    case trim(quelle_kanal)
        when 'Kasse (vor Ort + Telefon)' then 9
        when 'App'                       then 10
    end                                                                as kanal_id,
    cast(nullif(trim(bestellungen_angenommen), '') as int64)           as bestellungen_angenommen,
    -- Bei der Kasse leer = unbekannt, nicht null Absagen. Darum NULL und keine 0.
    cast(nullif(trim(bestellungen_abgelehnt_app), '') as int64)        as bestellungen_abgelehnt_app,
    cast(nullif(trim(pizzen), '') as int64)                            as pizzen,
    nullif(trim(wetter_prognose_do), '')                               as wetter_prognose_do,
    nullif(trim(wetter_ist), '')                                       as wetter_ist,
    -- Eine Messung, darum FLOAT64; dim_datum rundet wie bisher auf ganze Grad.
    cast(nullif(trim(temperatur_ist_c), '') as float64)                as temperatur_ist_c,
    nullif(trim(event), '')                                            as event,
    daten_version,
    _datei,
    _geladen_um
from roh
