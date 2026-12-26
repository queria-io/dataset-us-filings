-- 総資産 = 負債 + 純資産 + 一時的な資本。3 つが書かれている決算期の 95% 以上で 1% 以内に合う（2026-12 時点で 96.6%）。
-- 合わない決算期の多くは、償還可能な株式や持分を標準の要素で書いていないもの。
-- 対応表を変えて合う割合が大きく下がったら、要素の取り違えを疑う
select sum(compared_rows) as checked, sum(mismatched_rows) as off
from {{ ref('company_financial_check_summary') }}
where check_name = 'balance_sheet'
having sum(mismatched_rows) > sum(compared_rows) * 0.05
