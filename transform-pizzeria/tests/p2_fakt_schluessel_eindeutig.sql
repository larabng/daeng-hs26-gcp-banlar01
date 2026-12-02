-- Prüfung 2: (datum_id, stunde_id, kanal_id, status_id) kommt in den Fakten höchstens einmal vor.
-- Schützt den Grain: eine doppelte Zeile verdoppelt jede Summe, die über sie läuft.
select datum_id, stunde_id, kanal_id, status_id, count(*) as anzahl
from {{ ref('fakt_bestellung_stunde') }}
group by datum_id, stunde_id, kanal_id, status_id
having count(*) > 1
