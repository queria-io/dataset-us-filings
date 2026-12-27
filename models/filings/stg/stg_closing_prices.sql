{# 証券ごとの終値。ファイルの値段は受渡日の前の取引日の終値なので、値段の日付を 1 つ前の受渡日にする。
   値段の無い行（"."）は除く。同じティッカーを、時期によって違う証券（証券番号 CUSIP）が使っていることがあるので、証券ごとに持つ #}

with settlement_dates as (
    select
        settlement_date,
        lag(settlement_date) over (order by settlement_date) as price_date
    from (select distinct settlement_date from {{ ref('raw_closing_prices') }})
)

select
    p.symbol,
    p.cusip,
    strptime(d.price_date, '%Y%m%d')::date as price_date,
    max(try_cast(p.price as double)) as price_usd,
    max(p.source_url) as source_url
from {{ ref('raw_closing_prices') }} as p
join settlement_dates as d on d.settlement_date = p.settlement_date
where try_cast(p.price as double) > 0 and d.price_date is not null
group by p.symbol, p.cusip, d.price_date
