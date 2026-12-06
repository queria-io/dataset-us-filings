-- 1 行が 1 科目
select taxonomy, tag from {{ ref('concepts') }} group by all having count(*) > 1
