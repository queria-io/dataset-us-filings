-- 親子で共同提出した書類で、値がその会社のもの（company_facts の同じ cik の値）でない行を返す
select h.cik, h.name, h.accession_number, h.total_assets
from {{ ref('company_financial_history') }} as h
where h.total_assets is not null
  and not exists (
      select 1 from {{ ref('company_facts') }} as f
      where f.cik = h.cik
        and f.accession_number = h.accession_number
        and f.tag = 'Assets'
        and f.period_end = h.period_end
        and f.value = h.total_assets
  )
