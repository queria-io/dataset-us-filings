{# 最新の年次報告書の決算期末の時価総額。株式の種類ごとの時価総額 (share_classes) の合計。
   値段か株数の分からない種類が 1 つでもある会社は、合計が小さく出るので行を作らない。

   表紙の株数の桁を誤った書類がある（千株の単位を付け違える、数字が 1 つ落ちる）。同じ書類の純利益 ÷ 1 株当たり純利益で
   株数を確かめ、表紙と 5 倍以上違うときは、その株数に合う貸借対照表の株数を使う。それも無ければ行を作らない。
   1 株当たり純利益のほうが誤っている書類もあるので、表紙が貸借対照表の株数に合えば表紙を使う。
   種類が複数ある会社は、1 株当たり純利益が一部の種類だけのものであることが多いので、表紙のほうが多くてもそのまま使う #}

with total as (
    select
        cik,
        accession_number,
        period_end,
        min(price_date) as price_date,
        cast(count(*) as bigint) as class_count,
        cast(sum(shares_outstanding) as double) as cover_shares,
        sum(market_cap_usd) as market_cap_usd,
        any_value(source_url) as source_url
    from {{ ref('share_classes') }}
    group by cik, accession_number, period_end
    having bool_and(market_cap_usd is not null)
),

checked as (
    select
        t.*,
        f.total_issued_shares as balance_sheet_shares,
        abs(f.net_income / nullif(f.basic_eps, 0)) as earnings_shares
    from total as t
    left join {{ ref('company_financials') }} as f on f.cik = t.cik and f.accession_number = t.accession_number
),

chosen as (
    select
        *,
        case
            when coalesce({{ same_magnitude('cover_shares', 'earnings_shares') }}, true) then cover_shares
            when class_count > 1 and cover_shares > earnings_shares then cover_shares
            when {{ same_magnitude('balance_sheet_shares', 'earnings_shares') }} then balance_sheet_shares
            when {{ same_magnitude('cover_shares', 'balance_sheet_shares') }} then cover_shares
        end as shares_outstanding
    from checked
)

select
    m.cik,
    n.name,
    n.tickers,
    m.accession_number,
    m.period_end,
    m.price_date,
    m.class_count,
    m.shares_outstanding,
    m.market_cap_usd * m.shares_outstanding / m.cover_shares as market_cap_usd,
    m.source_url
from chosen as m
-- 番号が変わった会社は、前の番号の書類に今の会社の名前とティッカーを付ける
left join {{ ref('companies') }} as s on s.predecessor_cik = m.cik
join {{ ref('companies') }} as n on n.cik = coalesce(s.cik, m.cik)
where m.shares_outstanding is not null
order by m.cik
