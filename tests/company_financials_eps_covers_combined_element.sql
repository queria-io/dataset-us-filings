-- 基本と希薄化後の 1 株当たり純利益を 1 つの要素にまとめて書いた書類でも、basic_eps が空にならない
select f.cik, f.accession_number, x.tag, x.value
from {{ ref('company_financials') }} as f
join {{ ref('company_facts') }} as x
    on x.cik = f.cik and x.accession_number = f.accession_number and x.period_end = f.period_end
where f.basic_eps is null
    and x.taxonomy = f.accounting_standard
    and x.tag in ('EarningsPerShareBasicAndDiluted', 'BasicAndDilutedEarningsLossPerShare')
    and x.unit = f.currency || '/shares'
    and date_diff('day', x.period_start, x.period_end) between 300 and 400
