{# 年次報告書（10-K・20-F・40-F と訂正）の財務の値を、1 書類 1 行で、SEC が受け付けた時刻とともに残す。
   ある時刻に公表済みだった値は、disclosed_at がその時刻以前の行のうち最後の行。手元の時系列と
   ASOF JOIN でつなぐと、その時点では知り得なかった値（後の訂正）を混ぜずに済む。

   値は、その書類が XBRL に書いた、書類の基準日（report_date）に終わる期間の値。期間の値は 300〜400 日の
   期間のものだけを使う（四半期の値を混ぜない）。前期の値（ROE・ROA・増収率の計算に使う）は、同じ書類の
   330〜400 日前に終わる期間の値。科目は seeds/financial_items.csv の、書類の会計基準（IFRS の要素が
   1 つでもあれば ifrs-full、無ければ us-gaap）の要素のうち priority の小さいもの。
   金額は書類で最も多く使われている通貨の値だけを使う。
   売上高・総資産・純利益のどれも無い書類（10-K/A で役員報酬などだけを直したものなど）は含めない #}

{% set instants = ['total_assets', 'current_assets', 'total_liabilities', 'current_liabilities', 'net_assets',
                   'owners_equity', 'cash_and_equivalents', 'total_issued_shares'] %}
{% set durations = ['revenue', 'cost_of_sales', 'gross_profit', 'sga_expenses', 'operating_income',
                    'profit_before_tax', 'net_income', 'operating_cash_flow', 'investing_cash_flow',
                    'financing_cash_flow', 'capital_expenditure', 'depreciation',
                    'research_and_development_expenses', 'basic_eps', 'dividend_per_share'] %}
{# 親会社の持分を補うときに読むだけで、列にはしない #}
{% set helpers = ['non_controlling_interests'] %}
{% set priors = ['revenue', 'total_assets', 'net_assets', 'owners_equity'] + helpers %}

with annual as (
    select cik, accession_number, form, report_date, accepted_at, source_url
    from {{ ref('filings') }}
    where form in ('10-K', '10-K/A', '20-F', '20-F/A', '40-F', '40-F/A')
      and report_date is not null
),

facts as (
    select
        a.accession_number,
        i.item,
        i.priority,
        f.taxonomy,
        f.unit,
        f.value,
        f.fiscal_year,
        f.period_start,
        f.period_end,
        case
            when f.period_end = a.report_date then 'current'
            when f.period_end between a.report_date - 400 and a.report_date - 330 then 'prior'
        end as period,
        date_diff('day', f.period_start, f.period_end) as days
    from {{ ref('company_facts') }} as f
    join annual as a using (cik, accession_number)
    join {{ ref('financial_items') }} as i on f.taxonomy = i.taxonomy and f.tag = i.tag
),

standards as (
    select
        accession_number,
        if(bool_or(taxonomy = 'ifrs-full'), 'ifrs-full', 'us-gaap') as accounting_standard
    from facts
    group by accession_number
),

currencies as (
    -- 数が同じ通貨があるときは USD、次に通貨コードの順で決める（mode は同数のとき結果が定まらない）
    select accession_number, arg_max(unit, (n, unit = 'USD', unit)) as currency
    from (
        select accession_number, unit, count(*) as n
        from facts
        where unit similar to '[A-Z]{3}'
        group by accession_number, unit
    )
    group by accession_number
),

picked as (
    select
        f.accession_number,
        f.item,
        f.period,
        arg_min(f.value, (f.priority, abs(coalesce(f.days, 0) - 365))) as value,
        arg_min(f.period_start, (f.priority, abs(coalesce(f.days, 0) - 365))) as period_start,
        max(f.fiscal_year) as fiscal_year
    from facts as f
    join standards as s using (accession_number)
    join currencies as c using (accession_number)
    where f.period is not null
      and f.taxonomy = s.accounting_standard
      and case
          when f.item in ({{ "'" ~ (instants + helpers) | join("', '") ~ "'" }}) then f.period_start is null
          else f.days between 300 and 400
      end
      and case
          when f.item = 'total_issued_shares' then f.unit = 'shares'
          when f.item in ('basic_eps', 'dividend_per_share') then f.unit = c.currency || '/shares'
          else f.unit = c.currency
      end
    group by f.accession_number, f.item, f.period
),

wide as (
    select
        accession_number,
        max(fiscal_year) as fiscal_year,
        min(period_start) filter (where item = 'revenue' and period = 'current') as revenue_period_start,
        min(period_start) filter (where period = 'current') as any_period_start,
        {% for item in instants + durations + helpers %}
        max(value) filter (where item = '{{ item }}' and period = 'current') as {{ item }},
        {% endfor %}
        {% for item in priors %}
        max(value) filter (where item = '{{ item }}' and period = 'prior') as {{ item }}_prior{{ "," if not loop.last }}
        {% endfor %}
    from picked
    group by accession_number
),

-- IFRS では、非支配持分の無い会社の多くが、親会社の持分の要素を使わず資本合計（Equity）だけを書く。
-- 非支配持分の値が無いか 0 の書類は、資本合計を親会社の持分とする
completed as (
    select w.* replace (
        coalesce(w.owners_equity, case
            when s.accounting_standard = 'ifrs-full' and coalesce(w.non_controlling_interests, 0) = 0
                then w.net_assets
        end) as owners_equity,
        coalesce(w.owners_equity_prior, case
            when s.accounting_standard = 'ifrs-full' and coalesce(w.non_controlling_interests_prior, 0) = 0
                then w.net_assets_prior
        end) as owners_equity_prior
    )
    from wide as w
    join standards as s using (accession_number)
)

select
    -- CIK から引くときに読むファイル (CIK の下 3 桁ごとに分けて書く。dbt_project.yml)
    right(a.cik, 3) as shard,
    a.cik,
    c.name,
    c.tickers,
    w.fiscal_year,
    coalesce(w.revenue_period_start, w.any_period_start) as period_start,
    a.report_date as period_end,
    a.accepted_at as disclosed_at,
    lead(a.accepted_at) over (
        partition by a.cik, a.report_date order by a.accepted_at, a.accession_number
    ) as superseded_at,
    a.form like '%/A' as is_amendment,
    a.form,
    s.accounting_standard,
    cur.currency,
    {% for item in instants + durations %}
    w.{{ item }},
    {% endfor %}
    round(w.operating_income / nullif(w.revenue, 0), 4) as operating_margin,
    round(w.net_income / nullif((w.owners_equity + w.owners_equity_prior) / 2, 0), 4) as roe,
    round(w.net_income / nullif((w.total_assets + w.total_assets_prior) / 2, 0), 4) as roa,
    round(w.owners_equity / nullif(w.total_assets, 0), 4) as equity_ratio,
    round(w.revenue / nullif(w.revenue_prior, 0) - 1, 4) as revenue_growth,
    a.accession_number,
    a.source_url
from annual as a
join completed as w using (accession_number)
join standards as s using (accession_number)
join currencies as cur using (accession_number)
join {{ ref('companies') }} as c using (cik)
where coalesce(w.revenue, w.total_assets, w.net_income) is not null
order by a.cik, a.report_date, a.accepted_at
