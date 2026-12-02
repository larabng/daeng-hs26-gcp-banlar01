-- Zusatzprüfung Z1: Wetter, Temperatur, Event und Wochentag sind pro Datum eindeutig.
-- Schützt dim_datum: dort steht pro Tag ein Wert (ANY_VALUE). Widersprüchliche Werte in der Datei
-- würden sonst still zu einem zufälligen Wert.
select datum
from {{ ref('stg_datenausschnitt') }}
group by datum
having count(distinct ifnull(wetter_prognose_do, '~')) > 1
    or count(distinct ifnull(wetter_ist, '~')) > 1
    or count(distinct ifnull(cast(temperatur_ist_c as string), '~')) > 1
    or count(distinct ifnull(event, '~')) > 1
    or count(distinct ifnull(wochentag, '~')) > 1
