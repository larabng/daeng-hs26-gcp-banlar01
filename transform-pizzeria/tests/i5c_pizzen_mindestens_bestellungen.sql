-- I5c aus der Importprüfung: pizzen >= bestellungen_angenommen.
-- Schützt die Plausibilität: jede angenommene Bestellung enthält mindestens eine Pizza.
-- Das Profil vom 02.12.2026 bestätigt die Regel für alle 288 Zeilen. Der Scan prüft sie nicht,
-- darum hier.
select datum, stunde_id, quelle_kanal, bestellungen_angenommen, pizzen
from {{ ref('stg_datenausschnitt') }}
where pizzen < bestellungen_angenommen
