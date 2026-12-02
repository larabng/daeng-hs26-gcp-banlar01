-- Zusatzprüfung Z2: Der Wochentag aus der Datei stimmt mit dem berechneten Wochentag in dim_datum überein.
-- Schützt vor einem verschobenen oder falsch formatierten Datum, das trotzdem als Datum lesbar ist.
select distinct s.datum, s.wochentag as wochentag_datei, d.wochentag as wochentag_berechnet
from {{ ref('stg_datenausschnitt') }} as s
join {{ ref('dim_datum') }} as d on d.datum = s.datum
where s.wochentag != d.wochentag
