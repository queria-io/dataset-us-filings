{# company_financials の値のうち、検算が合わなかったものを 1 行 1 件で並べる。値は会社が XBRL に書いたまま直さない #}

select
    f.cik,
    f.name,
    f.tickers,
    f.fiscal_year,
    f.period_end,
    f.accounting_standard,
    f.currency,
    c.check_name,
    c.column_name,
    c.value,
    c.expected_value,
    c.value - c.expected_value as difference,
    round((c.value - c.expected_value) / nullif(abs(c.expected_value), 0), 4) as relative_difference,
    f.accession_number,
    f.source_url
from {{ ref('int_company_financial_comparisons') }} as c
join {{ ref('company_financials') }} as f using (cik, period_end)
where not c.is_matched
order by f.cik, f.period_end, c.check_name
