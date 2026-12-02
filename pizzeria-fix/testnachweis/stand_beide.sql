SELECT ds, tabelle, zeilen, pruefsumme FROM (
  SELECT 'prod' AS ds, 'fakt' AS tabelle, COUNT(*) AS zeilen, BIT_XOR(FARM_FINGERPRINT(TO_JSON_STRING(t))) AS pruefsumme FROM pizzeria_dwh.fakt_bestellung_stunde t
  UNION ALL SELECT 'prod', 'stg', COUNT(*), BIT_XOR(FARM_FINGERPRINT(TO_JSON_STRING(t))) FROM pizzeria_dwh.stg_datenausschnitt t
  UNION ALL SELECT 'prod', 'dim_datum', COUNT(*), BIT_XOR(FARM_FINGERPRINT(TO_JSON_STRING(t))) FROM pizzeria_dwh.dim_datum t
  UNION ALL SELECT 'prod', 'pruefergebnisse', COUNT(*), BIT_XOR(FARM_FINGERPRINT(TO_JSON_STRING(t))) FROM pizzeria_dwh.pruefergebnisse t
  UNION ALL SELECT 'test', 'fakt', COUNT(*), BIT_XOR(FARM_FINGERPRINT(TO_JSON_STRING(t))) FROM pizzeria_dwh_test.fakt_bestellung_stunde t
  UNION ALL SELECT 'test', 'stg', COUNT(*), BIT_XOR(FARM_FINGERPRINT(TO_JSON_STRING(t))) FROM pizzeria_dwh_test.stg_datenausschnitt t
  UNION ALL SELECT 'test', 'dim_datum', COUNT(*), BIT_XOR(FARM_FINGERPRINT(TO_JSON_STRING(t))) FROM pizzeria_dwh_test.dim_datum t
  UNION ALL SELECT 'test', 'landing', COUNT(*), BIT_XOR(FARM_FINGERPRINT(TO_JSON_STRING(t))) FROM pizzeria_dwh_test.landing_datenausschnitt t
) ORDER BY ds, tabelle
