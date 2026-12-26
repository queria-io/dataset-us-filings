-- 年次報告書に載っている値と一致しない行を返す。1 行が 1 つの公表値。
-- 売上高の要素を複数書いている書類で、売上高の一部だけの要素を拾うとここで止まる。
-- 足すときは、書類で値を確かめてから行を足す
with published (cik, period_end, column_name, expected) as (
    values
    ('0000080424', date '2014-06-30', 'revenue', 83062000000),
    ('0000029915', date '2014-12-31', 'revenue', 58167000000),
    ('0000040704', date '2024-05-26', 'revenue', 19857200000)
)

select p.*, f.revenue as actual
from published as p
left join {{ ref('company_financials') }} as f using (cik, period_end)
where f.revenue is distinct from p.expected
