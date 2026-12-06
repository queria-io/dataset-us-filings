{# 科目の一覧。1 行が 1 科目。ラベルと説明は会社ごとに少し違うことがあるので、最も多くの会社が使うものにする #}

select
    taxonomy,
    tag,
    mode(label order by cik) as label,
    mode(description order by cik) as description,
    count(distinct cik) as company_count
from {{ ref('stg_concepts') }}
group by taxonomy, tag
order by taxonomy, tag
