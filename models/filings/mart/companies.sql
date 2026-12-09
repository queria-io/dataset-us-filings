{# 会社の一覧。1 行が 1 社。XBRL の値（companyfacts）がある会社だけ #}

select
    c.*,
    'https://www.sec.gov/edgar/browse/?CIK=' || c.cik as source_url,
    s.sha256 as source_sha256
from {{ ref('stg_companies') }} as c
cross join (select sha256 from {{ ref('stg_source_file') }} where name = 'submissions') as s
order by c.cik
