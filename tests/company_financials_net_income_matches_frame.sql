-- 米国基準・米ドルの決算期の純利益は、SEC が暦の年（frame CY）に当てはめた同じ書類・同じ期間の
-- NetIncomeLoss と 99% 以上で一致する。期間の選び方（基準日・300〜400 日）を誤ると一致が減る。
-- frame の値は最後にその期間を書いた書類のものなので、書類が同じものだけを比べる
with framed as (
    select cik, accession_number, period_start, period_end, value
    from {{ ref('company_facts') }}
    where taxonomy = 'us-gaap' and tag = 'NetIncomeLoss' and unit = 'USD' and frame similar to 'CY[0-9]{4}'
),

compared as (
    select f.net_income = x.value as same
    from {{ ref('company_financials') }} as f
    join framed as x on f.cik = x.cik and f.accession_number = x.accession_number and f.period_end = x.period_end and f.period_start = x.period_start
    where f.accounting_standard = 'us-gaap' and f.currency = 'USD'
)

select count(*) as checked, count(*) filter (where not same) as different
from compared
having count(*) filter (where not same) > count(*) * 0.01
