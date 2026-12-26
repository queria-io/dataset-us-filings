{# 会社の情報を型付けし、列名を付け替える。空の文字は NULL にする #}

select
    cik,
    name,
    nullif(entityType, '') as entity_type,
    nullif(sic, '') as sic,
    nullif(sicDescription, '') as sic_description,
    tickers,
    exchanges,
    nullif(ein, '') as ein,
    nullif(lei, '') as lei,
    nullif(category, '') as category,
    nullif(fiscalYearEnd, '') as fiscal_year_end,
    nullif(stateOfIncorporation, '') as state_of_incorporation,
    nullif(stateOfIncorporationDescription, '') as state_of_incorporation_description,
    nullif(phone, '') as phone,
    nullif(website, '') as website,
    nullif(investorWebsite, '') as investor_website,
    businessCountry as business_address_edgar_code
from {{ ref('raw_companies') }}
