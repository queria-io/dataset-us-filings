{# 取得したファイルの一覧。1 行が 1 つのファイル #}

select
    url as source_url,
    'https://www.sec.gov/search-filings/edgar-application-programming-interfaces' as page_url,
    sha256,
    bytes,
    media_type,
    retrieved_at,
    etag,
    last_modified
from {{ ref('stg_source_file') }}
order by source_url
