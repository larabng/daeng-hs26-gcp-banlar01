-- Prüfung 0: Das Staging ist nicht leer.
-- Schützt davor, dass eine leere Version leere Marts erzeugt und alle Summentests trotzdem bestehen (0 = 0).
select count(*) as zeilen
from {{ ref('stg_datenausschnitt') }}
having count(*) = 0
