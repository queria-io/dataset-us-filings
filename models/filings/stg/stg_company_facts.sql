{# XBRL の値を型付けし、列名を付け替える #}

select
    cik,
    taxonomy,
    tag,
    unit,
    cast("start" as date) as period_start,
    cast("end" as date) as period_end,
    val as value,
    accn as accession_number,
    cast(fy as integer) as fiscal_year,
    nullif(fp, '') as fiscal_period,
    nullif(form, '') as form,
    cast(filed as date) as filed_date,
    nullif(frame, '') as frame
from {{ ref('raw_company_facts') }}
