-- Prüfung 1a: Summe der angenommenen Bestellungen in den Fakten (status 1) = Summe im Staging.
-- Schützt davor, dass beim Aufteilen in Faktenzeilen Bestellungen verloren gehen oder doppelt gezählt werden.
-- COALESCE, weil NULL = NULL sonst nicht als gleich gilt.
with fakt as (
    select coalesce(sum(anzahl_bestellungen), 0) as summe
    from {{ ref('fakt_bestellung_stunde') }} where status_id = 1
), stg as (
    select coalesce(sum(bestellungen_angenommen), 0) as summe
    from {{ ref('stg_datenausschnitt') }}
)
select fakt.summe as fakt, stg.summe as staging
from fakt cross join stg
where fakt.summe != stg.summe
