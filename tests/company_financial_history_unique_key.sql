-- 1 行が 1 社の 1 書類
select cik, accession_number from {{ ref('company_financial_history') }} group by all having count(*) > 1
