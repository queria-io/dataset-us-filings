{# 最新の年次報告書の、株式の種類ごとの株数と、決算期末の終値で計算した時価総額。

   終値は受渡しの未了があった日にしか無いので、期末の 1 か月前から提出日の 1 か月後までで、期末に最も近い日の値段を使う（同じ近さなら前の日）。
   表紙の株数は提出日のころの数なので、値段も提出日のころにそのティッカーを使っていた証券（CUSIP）のものだけを使う。株式の併合、
   預託証券の比率の変更、ティッカーの引き継ぎがあると CUSIP が替わり、前の証券の値段は株数と合わない。
   値段の無い種類（売買の少ない議決権の多い株など）は、同じ会社の種類のうち株数の最も多い種類の値段で数える。
   1 株の重みが違う種類は、seeds/share_class_conversions.csv の株数で換算する。
   表紙に株数が無い書類は、同じ書類の貸借対照表の株数、それも無ければ純利益 ÷ 1 株当たり純利益を株数とする #}

with classes as (
    select
        s.* replace (
            coalesce(
                s.shares_outstanding,
                cast(n.total_issued_shares as bigint),
                cast(round(n.net_income / nullif(n.basic_eps, 0)) as bigint)
            ) as shares_outstanding,
            -- 表紙のティッカーに書き誤りや取引所の名前の混ざった書類があり、値段がどの日にも無い。会社の主なティッカーを使う
            if(
                s.price_symbol in (select symbol from {{ ref('stg_closing_prices') }}),
                s.price_symbol,
                if(s.price_symbol is null, null, replace(c.tickers[1], '-', ''))
            ) as price_symbol
        ),
        case
            when s.shares_outstanding is not null then 'cover'
            when n.total_issued_shares is not null then 'balance_sheet'
            when n.net_income / nullif(n.basic_eps, 0) > 0 then 'earnings_per_share'
        end as shares_source,
        f.report_date as period_end,
        f.filing_date
    from {{ ref('stg_share_classes') }} as s
    join {{ ref('stg_filings') }} as f on f.cik = s.cik and f.accession_number = s.accession_number
    join {{ ref('companies') }} as c on c.cik = s.cik
    left join {{ ref('company_financials') }} as n on n.cik = s.cik and n.accession_number = s.accession_number
),

-- 提出日以降で最初に値段のある証券。提出日の後に値段が無ければ、最後に値段のあった証券
security as (
    select distinct on (c.price_symbol, c.filing_date) c.price_symbol, c.filing_date, p.cusip
    from (select distinct price_symbol, filing_date from classes) as c
    join {{ ref('stg_closing_prices') }} as p on p.symbol = c.price_symbol
    order by
        c.price_symbol, c.filing_date,
        p.price_date < c.filing_date,
        abs(date_diff('day', c.filing_date, p.price_date)),
        p.cusip
),

own_price as (
    select c.*, p.price_date, p.price_usd, p.source_url as price_source_url
    from classes as c
    left join security as i on i.price_symbol = c.price_symbol and i.filing_date = c.filing_date
    left join {{ ref('stg_closing_prices') }} as p
        on p.symbol = c.price_symbol
        and p.cusip = i.cusip
        and p.price_date between c.period_end - interval 1 month and c.filing_date + interval 1 month
    qualify row_number() over (
        partition by c.cik, c.accession_number, c.class_name
        order by abs(date_diff('day', c.period_end, p.price_date)), p.price_date
    ) = 1
),

main_price as (
    select *
    from own_price
    where price_usd is not null
    qualify row_number() over (
        partition by cik, accession_number order by shares_outstanding desc, class_name
    ) = 1
),

priced as (
    select
        o.cik, o.accession_number, o.period_end, o.class_name, o.shares_outstanding, o.shares_source,
        if(o.price_usd is null and m.cik is not null, m.price_symbol, o.price_symbol) as price_symbol,
        if(o.price_usd is null and m.cik is not null, coalesce(v.underlying_shares, m.underlying_shares), o.underlying_shares)
            as underlying_shares,
        coalesce(o.price_date, m.price_date) as price_date,
        coalesce(o.price_usd, m.price_usd) as price_usd,
        coalesce(o.price_source_url, m.price_source_url) as price_source_url
    from own_price as o
    left join main_price as m using (cik, accession_number)
    left join {{ ref('share_class_conversions') }} as v on v.symbol = o.price_symbol and v.price_symbol = m.price_symbol
)

select
    cik,
    accession_number,
    period_end,
    class_name,
    shares_outstanding,
    shares_source,
    price_symbol,
    underlying_shares,
    price_date,
    price_usd,
    price_usd / underlying_shares * shares_outstanding as market_cap_usd,
    'https://www.sec.gov/Archives/edgar/data/' || cast(cik as bigint) || '/'
    || replace(accession_number, '-', '') || '/R1.htm' as source_url,
    price_source_url
from priced
order by cik, accession_number, class_name
