-- 会社の一覧は companyfacts にある会社から作る。submissions に会社の JSON が無い会社だけが落ちる。
-- 落ちる会社が増えたら取り込みの誤りを疑う（2026-12 時点で 20,641 社のうち 70 社）
select count(*) as companies
from {{ ref('companies') }}
having count(*) < 20000
