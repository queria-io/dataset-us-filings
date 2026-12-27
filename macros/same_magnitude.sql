{# 2 つの株数の違いが 5 倍より小さいか。どちらかが無いか 0 なら NULL #}
{% macro same_magnitude(a, b) -%}
({{ a }} / nullif({{ b }}, 0) > 0.2 and {{ a }} / nullif({{ b }}, 0) < 5)
{%- endmacro %}
