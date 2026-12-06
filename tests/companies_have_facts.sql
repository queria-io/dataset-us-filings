-- 会社の一覧は companyfacts で値のある会社から作る（2026-12 時点で 18,148 社）。
-- 大きく減ったら取り込みの誤りを疑う
select count(*) as companies
from {{ ref('companies') }}
having count(*) < 17000
