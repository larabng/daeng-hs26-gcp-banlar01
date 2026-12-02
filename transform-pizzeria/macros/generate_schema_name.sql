{#
  Standardmässig hängt dbt ein eigenes Schema an das Ziel-Dataset an (pizzeria_staging_pizzeria_marts).
  Wir wollen genau die Datasets pizzeria_staging und pizzeria_marts, weil Workflow, Rollen und
  Abfragen sie unter diesem Namen ansprechen.
#}
{% macro generate_schema_name(custom_schema_name, node) -%}
  {%- if custom_schema_name is none -%}
    {{ target.schema }}
  {%- else -%}
    {{ custom_schema_name | trim }}
  {%- endif -%}
{%- endmacro %}
