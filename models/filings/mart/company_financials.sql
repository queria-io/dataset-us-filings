{# 会社×決算期で 1 行の財務。訂正を除く年次報告書（10-K・20-F・40-F）のうち、同じ決算期で最後に受け付けた書類の値。
   訂正後の値と、各時点で公表済みだった値は company_financial_history にある #}

select * exclude (shard, disclosed_at, superseded_at, is_amendment)
from {{ ref('company_financial_history') }}
where not is_amendment
qualify row_number() over (partition by cik, period_end order by disclosed_at desc, accession_number desc) = 1
order by cik, period_end
