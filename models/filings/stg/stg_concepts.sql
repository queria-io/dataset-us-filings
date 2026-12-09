{# 科目のラベルと説明。会社ごとの行のまま #}

select
    cik,
    taxonomy,
    tag,
    nullif(label, '') as label,
    nullif(description, '') as description
from {{ ref('raw_concepts') }}
