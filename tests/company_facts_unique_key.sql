-- 1 行が 1 社の 1 科目・1 単位・1 期間の、1 書類での値。瞬間の値（残高など）は period_start が NULL
select cik, taxonomy, tag, unit, period_start, period_end, accession_number
from {{ ref('company_facts') }}
group by all
having count(*) > 1
