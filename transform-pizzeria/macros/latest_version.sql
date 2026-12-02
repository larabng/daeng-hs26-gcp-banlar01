{#
  Neueste Version in pizzeria_raw.datenausschnitt als Datumsliteral, z. B. DATE '2026-12-02'.

  Warum ein Literal und keine Unterabfrage: BigQuery kann nur bei einem festen Wert entscheiden,
  welche Partition es lesen muss. Mit einer Unterabfrage läse es alle Versionen.

  Warum nur eine Version: Jede Version ist ein vollständiger Datenausschnitt. Über zwei Versionen
  stünden dieselben Bestellungen doppelt in den Fakten.
#}
{% macro latest_version() %}
  {# Beim Parsen gibt es noch keine Verbindung zu BigQuery; ein Platzhalter genügt. #}
  {% if not execute %}
    {{ return("DATE '1970-01-01'") }}
  {% endif %}

  {% set sql %}
    SELECT CAST(MAX(_PARTITIONDATE) AS STRING) AS version
    FROM {{ source('pizzeria_raw', 'datenausschnitt') }}
  {% endset %}
  {% set version = run_query(sql).columns[0].values()[0] %}

  {# Ohne Partition (z. B. alle nach 90 Tagen verfallen) gäbe es leere Marts ohne jede Meldung. #}
  {% if version is none %}
    {{ exceptions.raise_compiler_error("keine Partition in pizzeria_raw.datenausschnitt") }}
  {% endif %}

  {{ log("Neueste Version in pizzeria_raw.datenausschnitt: " ~ version, info=True) }}
  {{ return("DATE '" ~ version ~ "'") }}
{% endmacro %}
