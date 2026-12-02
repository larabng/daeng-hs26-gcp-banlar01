-- Prüfung 6b: Summe der App-Absagen in den Fakten (kanal 10, status 5) = Summe im Staging.
-- Schützt die Kennzahl, um die es in der Fallstudie geht: wie viele Bestellungen die App ablehnt.
with fakt as (
    select coalesce(sum(anzahl_bestellungen), 0) as summe
    from {{ ref('fakt_bestellung_stunde') }} where kanal_id = 10 and status_id = 5
), stg as (
    select coalesce(sum(bestellungen_abgelehnt_app), 0) as summe
    from {{ ref('stg_datenausschnitt') }}
)
select fakt.summe as fakt, stg.summe as staging
from fakt cross join stg
where fakt.summe != stg.summe
