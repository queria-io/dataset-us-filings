{# 提出書類の一覧。1 行が 1 社の 1 書類。共同で提出した書類は、提出者ごとに 1 行ずつある #}

select
    f.*,
    {{ filing_url('f.cik', 'f.accession_number') }} as source_url,
    case when f.primary_document is not null then
        'https://www.sec.gov/Archives/edgar/data/' || cast(cast(f.cik as bigint) as varchar)
        || '/' || replace(f.accession_number, '-', '') || '/' || f.primary_document
    end as document_url,
    s.sha256 as source_sha256
from {{ ref('stg_filings') }} as f
cross join (select sha256 from {{ ref('stg_source_file') }} where name = 'submissions') as s
order by f.cik, f.accepted_at, f.accession_number
