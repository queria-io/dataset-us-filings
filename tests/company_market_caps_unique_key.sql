-- 1 行が 1 社
select cik from {{ ref('company_market_caps') }} group by all having count(*) > 1
