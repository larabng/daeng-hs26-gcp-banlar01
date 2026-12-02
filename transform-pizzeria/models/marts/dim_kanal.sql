-- dim_kanal: feste Zeilen wie in 02_dimensionen.sql.
-- 1 bis 4 sind die Kanäle aus dem Zielbild, 9 und 10 die Sammelkanäle, die der Datenausschnitt heute liefert.

select * from unnest([
    struct<kanal_id int64, kanal string, kanal_gruppe string, plattform string, quellsystem string, source_id string>
    ( 1, 'vor Ort',                  'Kasse', null,        'Kasse',               'SRC-01'),
    ( 2, 'Telefon',                  'Kasse', null,        'Kasse / Strichliste', 'SRC-01'),
    ( 3, 'Just Eat',                 'App',   'Just Eat',  'Partner-Portal',      'SRC-02'),
    ( 4, 'Uber Eats',                'App',   'Uber Eats', 'Partner-Portal',      'SRC-02'),
    ( 9, 'Kasse (nicht aufgeteilt)', 'Kasse', null,        'Kasse',               'Datenausschnitt'),
    (10, 'App (nicht aufgeteilt)',   'App',   null,        'Partner-Portal',      'Datenausschnitt')
])
