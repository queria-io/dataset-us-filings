-- 1 行が 1 社
select cik from {{ ref('companies') }} group by cik having count(*) > 1
