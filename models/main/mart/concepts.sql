{# 科目の一覧。1 行が 1 科目。ラベルと説明は会社ごとに少し違うことがあるので、最も多くの会社が使うものにする。
   同数のときは文字の順で決める（mode は同数のとき結果が定まらない） #}

with labels as (
    select taxonomy, tag, label, description, count(*) as n
    from {{ ref('stg_concepts') }}
    group by all
)

select
    l.taxonomy,
    l.tag,
    arg_max(l.label, (l.n, l.label)) as label,
    arg_max(l.description, (l.n, l.description)) as description,
    c.company_count
from labels as l
join (
    select taxonomy, tag, count(distinct cik) as company_count
    from {{ ref('stg_concepts') }}
    group by all
) as c using (taxonomy, tag)
group by l.taxonomy, l.tag, c.company_count
order by l.taxonomy, l.tag
