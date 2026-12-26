-- 会計年度が無い行と、期末の年と 1 年を超えて違う行を返す
select cik, name, period_end, fiscal_year, accession_number
from {{ ref('company_financial_history') }}
where fiscal_year is null or abs(fiscal_year - year(period_end)) > 1
