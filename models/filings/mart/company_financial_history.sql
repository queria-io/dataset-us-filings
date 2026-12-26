{# 年次報告書（10-K・20-F・40-F と訂正）の財務の値を、1 書類 1 行で、SEC が受け付けた時刻とともに残す。
   ある時刻に公表済みだった値は、disclosed_at がその時刻以前の行のうち最後の行。手元の時系列と
   ASOF JOIN でつなぐと、その時点では知り得なかった値（後の訂正）を混ぜずに済む。

   値は、その書類が XBRL に書いた、書類の基準日（report_date）に終わる期間の値。期間の値は 300〜400 日の
   期間のものだけを使う（四半期の値を混ぜない）。前期の値（ROE・ROA・増収率の計算に使う）は、同じ書類の
   330〜400 日前に終わる期間の値。科目は seeds/financial_items.csv の、書類の会計基準（IFRS の要素が
   1 つでもあれば ifrs-full、無ければ us-gaap）の要素のうち priority の小さいもの（売上高だけは revenue_ranked の順）。
   金額は書類で最も多く使われている通貨の値だけを使う。
   親子で共同提出した書類は、提出者ごとに 1 行ずつ filings にある。値はどの会社のものかが company_facts の cik で
   決まるので、書類の番号だけでなく cik も合わせて引く（子会社の行に親会社の値を入れない）。
   売上高・総資産・純利益のどれも無い書類（10-K/A で役員報酬などだけを直したものなど）は含めない #}

{% set instants = ['total_assets', 'current_assets', 'total_liabilities', 'current_liabilities', 'net_assets',
                   'owners_equity', 'temporary_equity', 'cash_and_equivalents', 'total_issued_shares'] %}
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
        a.cik,
        a.accession_number,
        i.item,
        i.priority,
        f.taxonomy,
        f.tag,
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
        cik,
        accession_number,
        if(bool_or(taxonomy = 'ifrs-full'), 'ifrs-full', 'us-gaap') as accounting_standard
    from facts
    group by cik, accession_number
),

currencies as (
    -- 数が同じ通貨があるときは USD、次に通貨コードの順で決める（mode は同数のとき結果が定まらない）
    select cik, accession_number, arg_max(unit, (n, unit = 'USD', unit)) as currency
    from (
        select cik, accession_number, unit, count(*) as n
        from facts
        where unit similar to '[A-Z]{3}'
        group by cik, accession_number, unit
    )
    group by cik, accession_number
),

-- 書類の会計基準・通貨の値のうち、期間の長さが合うもの
selected as (
    select f.*
    from facts as f
    join standards as s using (cik, accession_number)
    join currencies as c using (cik, accession_number)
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
),

by_priority as (
    select
        cik,
        accession_number,
        item,
        period,
        min(priority) as priority,
        arg_min(value, (priority, abs(coalesce(days, 0) - 365))) as value,
        arg_min(period_start, (priority, abs(coalesce(days, 0) - 365))) as period_start,
        max(fiscal_year) as fiscal_year
    from selected
    where item <> 'revenue'
    group by cik, accession_number, item, period
),

-- 売上高は、Revenues などの要素を売上高の一部（その他の収入、1 事業の売上高、0 など）に付ける会社があるので、
-- priority だけでは決めない。売上高の要素が 1 書類に複数あるときは、次の順で選ぶ。
--   1. 売上高 - 売上原価 = 売上総利益 が成り立つ要素（売上高の 1% まで認める）
--   2. いちばん大きい要素の半分以上ある要素。物品税などを含む売上高は、比べる相手にしない
--   3. priority の小さい要素
revenue_values as (
    select
        cik,
        accession_number,
        period,
        priority,
        any_value(tag) = 'RevenueFromContractWithCustomerIncludingAssessedTax' as is_tax_included,
        arg_min(value, abs(days - 365)) as value,
        arg_min(period_start, abs(days - 365)) as period_start,
        max(fiscal_year) as fiscal_year
    from selected
    where item = 'revenue'
    group by cik, accession_number, period, priority
),

revenue_ranked as (
    select
        r.*,
        coalesce(abs(r.value - c.value - g.value) <= abs(r.value) * 0.01, false) as is_matched,
        coalesce(
            r.value < 0.5 * max(r.value) filter (where not r.is_tax_included) over (
                partition by r.cik, r.accession_number, r.period
            ),
            false
        ) as is_part
    from revenue_values as r
    left join by_priority as c
        on r.cik = c.cik and r.accession_number = c.accession_number and r.period = c.period and c.item = 'cost_of_sales'
    left join by_priority as g
        on r.cik = g.cik and r.accession_number = g.accession_number and r.period = g.period and g.item = 'gross_profit'
),

current_revenue as (
    select cik, accession_number, arg_min(priority, (not is_matched, is_part, priority)) as priority
    from revenue_ranked
    where period = 'current'
    group by cik, accession_number
),

-- 前期の売上高は、増収率が同じ要素どうしの比になるよう、当期と同じ要素の値を先に使う
picked as (
    select * from by_priority

    union all by name

    select
        r.cik,
        r.accession_number,
        'revenue' as item,
        r.period,
        arg_min(r.value, (r.priority is distinct from c.priority, not r.is_matched, r.is_part, r.priority)) as value,
        arg_min(r.period_start, (r.priority is distinct from c.priority, not r.is_matched, r.is_part, r.priority)) as period_start,
        max(r.fiscal_year) as fiscal_year
    from revenue_ranked as r
    left join current_revenue as c using (cik, accession_number)
    group by r.cik, r.accession_number, r.period
),

wide as (
    select
        cik,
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
    group by cik, accession_number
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
    join standards as s using (cik, accession_number)
)

select
    -- CIK から引くときに読むファイル (CIK の下 3 桁ごとに分けて書く。dbt_project.yml)
    right(a.cik, 3) as shard,
    a.cik,
    c.name,
    c.tickers,
    -- 会社が書いた会計年度には、日付の通し番号や年の打ち間違い、NULL がある。期末の年と 1 年を超えて違うときと
    -- NULL のときは、期末から決める。1 月と 2 月初めに終わる決算期は前の年とする（書いてある書類の多数に合わせる）
    case
        when abs(w.fiscal_year - year(a.report_date)) <= 1 then w.fiscal_year
        else year(a.report_date - 35)
    end::integer as fiscal_year,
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
join completed as w using (cik, accession_number)
join standards as s using (cik, accession_number)
join currencies as cur using (cik, accession_number)
join {{ ref('companies') }} as c using (cik)
where coalesce(w.revenue, w.total_assets, w.net_income) is not null
order by a.cik, a.report_date, a.accepted_at
