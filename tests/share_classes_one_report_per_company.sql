-- 最新の年次報告書だけを載せるので、1 社の書類は 1 件
select cik
from {{ ref('share_classes') }}
group by cik
having count(distinct accession_number) > 1
