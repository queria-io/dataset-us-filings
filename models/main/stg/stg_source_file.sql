{# 取得したファイルの記録を型付けする。name（companyfacts・submissions）で各テーブルの行と結び付ける #}

select
    name,
    url,
    sha256,
    bytes,
    media_type,
    cast(retrieved_at as timestamptz) as retrieved_at,
    etag,
    last_modified
from {{ ref('raw_source_file') }}
