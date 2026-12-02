-- dim_stunde: feste Zeilen 11 bis 22 Uhr, wie in 02_dimensionen.sql.
-- Fest und nicht aus den Daten abgeleitet, damit auch eine Stunde ohne Bestellung ein Ziel für den Fremdschlüssel hat.

select
    h                              as stunde_id,
    time(h, 0, 0)                  as stunde_von,
    time(h + 1, 0, 0)              as stunde_bis,
    case
        when h between 11 and 14 then 'Mittag'
        when h between 15 and 16 then 'Nachmittag'
        when h between 17 and 22 then 'Abend'
    end                            as tageszeit,
    h in (19, 20)                  as ist_spitzenstunde,
    h between 17 and 22            as im_betrachtungsfenster
from unnest(generate_array(11, 22)) as h
