-- dim_bestellstatus: feste Zeilen wie in 02_dimensionen.sql.
-- Der Datenausschnitt kennt heute nur 1 (angenommen) und 5 (abgelehnt, ohne Angabe);
-- 2 bis 4 sind die Gründe, die mit der Fertig-Zeit (SP-03) dazukommen sollen.

select * from unnest([
    struct<status_id int64, status string, absagegrund string, grund_kategorie string>
    (1, 'angenommen', null,                null),
    (2, 'abgelehnt',  'Küche ausgelastet', 'Kapazität'),
    (3, 'abgelehnt',  'Teig aus',          'Verfügbarkeit'),
    (4, 'abgelehnt',  'Wartezeit zu lang', 'Kunde verzichtet'),
    (5, 'abgelehnt',  'ohne Angabe',       'unbekannt')
])
