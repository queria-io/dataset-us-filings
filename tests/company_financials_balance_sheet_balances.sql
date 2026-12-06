-- 総資産 = 負債 + 純資産。両方が書かれている決算期の 90% 以上で 1% 以内に合う（2026-12 時点で 91.6%）。
-- 合わない決算期の多くは、会社が Liabilities の要素を負債の一部（長期の負債だけなど）に付けているもの。
-- 対応表を変えて合う割合が大きく下がったら、要素の取り違えを疑う
select
    count(*) as checked,
    count(*) filter (where abs(total_assets - total_liabilities - net_assets) > abs(total_assets) * 0.01) as off
from {{ ref('company_financials') }}
where total_assets is not null and total_liabilities is not null and net_assets is not null
having count(*) filter (where abs(total_assets - total_liabilities - net_assets) > abs(total_assets) * 0.01) > count(*) * 0.1
