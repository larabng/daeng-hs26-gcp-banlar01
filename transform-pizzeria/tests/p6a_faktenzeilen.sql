-- Prüfung 6a: Faktenzeilen = Staging-Zeilen + Staging-Zeilen mit Absage.
-- Schützt die Regel "pro Zeile eine Zeile angenommen, nur bei einer Absage zusätzlich eine Zeile abgelehnt".
-- Eine Absage-Zeile für leere Kassenfelder (erfundene 0) fiele hier auf.
with fakt as (
    select count(*) as zeilen from {{ ref('fakt_bestellung_stunde') }}
), stg as (
    select count(*) as zeilen, countif(bestellungen_abgelehnt_app is not null) as mit_absage
    from {{ ref('stg_datenausschnitt') }}
)
select fakt.zeilen as fakt, stg.zeilen + stg.mit_absage as erwartet
from fakt cross join stg
where fakt.zeilen != stg.zeilen + stg.mit_absage
