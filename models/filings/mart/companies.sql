{# 会社の一覧。1 行が 1 社。XBRL の値（companyfacts）がある会社だけ #}

select
    c.* exclude (business_address_edgar_code),
    -- EDGAR の州・国のコードを ISO 3166-1 にする。米国の州は US
    e.country_code as business_address_country_code,
    p.predecessor_cik,
    'https://www.sec.gov/edgar/browse/?CIK=' || c.cik as source_url,
    s.sha256 as source_sha256
from {{ ref('stg_companies') }} as c
cross join (select sha256 from {{ ref('stg_source_file') }} where name = 'submissions') as s
left join {{ ref('stg_predecessors') }} as p on p.cik = c.cik
left join {{ ref('edgar_country_codes') }} as e on c.business_address_edgar_code = e.edgar_code
order by c.cik
