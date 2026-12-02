-- Prüfung 1b: Summe der Pizzen in den Fakten (status 1) = Summe im Staging.
-- Schützt die zweite Kennzahl der Fakten wie 1a die erste.
with fakt as (
    select coalesce(sum(anzahl_pizzen), 0) as summe
    from {{ ref('fakt_bestellung_stunde') }} where status_id = 1
), stg as (
    select coalesce(sum(pizzen), 0) as summe
    from {{ ref('stg_datenausschnitt') }}
)
select fakt.summe as fakt, stg.summe as staging
from fakt cross join stg
where fakt.summe != stg.summe
