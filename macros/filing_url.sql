{# EDGAR の提出書類のページ（Filing Index）の URL。
   https://www.sec.gov/Archives/edgar/data/<CIK の数字>/<受付番号の - を除いたもの>/<受付番号>-index.htm #}
{% macro filing_url(cik, accession_number) -%}
'https://www.sec.gov/Archives/edgar/data/' || cast(cast({{ cik }} as bigint) as varchar)
    || '/' || replace({{ accession_number }}, '-', '') || '/' || {{ accession_number }} || '-index.htm'
{%- endmacro %}
