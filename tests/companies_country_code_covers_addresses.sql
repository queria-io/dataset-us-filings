{{ config(severity='warn') }}
-- 対応表に無い EDGAR の国コードが現れたら知らせる。XX は EDGAR の「不明」
select c.cik, c.business_address_edgar_code
from {{ ref('stg_companies') }} as c
left join {{ ref('edgar_country_codes') }} as e on c.business_address_edgar_code = e.edgar_code
where c.business_address_edgar_code is not null and c.business_address_edgar_code <> 'XX' and e.country_code is null
