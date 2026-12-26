{{ config(materialized='ephemeral') }}
{# company_financials の値と、それと合うはずの値を、1 決算期 × 1 検算に 1 行で並べる。合った行も残す。
   どちらかの値が無い決算期は行を作らない（比べた件数に数えない） #}

select *
from (
    -- 総資産 = 負債 + 純資産 + 一時的な資本（償還可能な株式など、負債にも純資産にも入らないもの）。
    -- 差は総資産の 1% まで認める
    select
        cik,
        period_end,
        'balance_sheet' as check_name,
        'total_assets' as column_name,
        total_assets as value,
        total_liabilities + net_assets + coalesce(temporary_equity, 0) as expected_value,
        abs(value - expected_value) <= abs(value) * 0.01 as is_matched
    from {{ ref('company_financials') }}

    union all

    -- 売上総利益 = 売上高 - 売上原価。差は売上高の 1% まで認める
    select
        cik,
        period_end,
        'gross_profit',
        'gross_profit',
        gross_profit as value,
        revenue - cost_of_sales as expected_value,
        abs(value - expected_value) <= abs(revenue) * 0.01
    from {{ ref('company_financials') }}
)
where value is not null
  and expected_value is not null
