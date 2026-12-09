{# XBRL の値。1 行が 1 社の 1 科目・1 単位・1 期間の、1 書類での値 #}

select
    f.*,
    {{ filing_url('f.cik', 'f.accession_number') }} as source_url,
    s.sha256 as source_sha256
from {{ ref('stg_company_facts') }} as f
cross join (select sha256 from {{ ref('stg_source_file') }} where name = 'companyfacts') as s
order by f.cik, f.taxonomy, f.tag, f.unit, f.period_end, f.period_start, f.filed_date, f.accession_number
