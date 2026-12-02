-- Importpruefung des letzten Laufs (alle I-Zeilen) und Zusammenfassung der letzten pruefungen()
WITH imp AS (SELECT MAX(pruef_zeit) AS z FROM pizzeria_dwh_test.pruefergebnisse WHERE STARTS_WITH(nr, 'I')),
     alt AS (SELECT MAX(pruef_zeit) AS z FROM pizzeria_dwh_test.pruefergebnisse WHERE NOT STARTS_WITH(nr, 'I'))
SELECT FORMAT_TIMESTAMP('%H:%M:%S', p.pruef_zeit, 'Europe/Zurich') AS zeit, p.nr, p.ergebnis, SUBSTR(p.detail, 1, 150) AS detail
FROM pizzeria_dwh_test.pruefergebnisse p, imp WHERE p.pruef_zeit = imp.z
UNION ALL
SELECT FORMAT_TIMESTAMP('%H:%M:%S', alt.z, 'Europe/Zurich'), 'pruefungen()', 'Zusammenfassung',
       FORMAT('%d PASS, %d FAIL', COUNTIF(p.ergebnis = 'PASS'), COUNTIF(p.ergebnis = 'FAIL'))
FROM pizzeria_dwh_test.pruefergebnisse p, alt WHERE p.pruef_zeit = alt.z GROUP BY alt.z
ORDER BY nr
