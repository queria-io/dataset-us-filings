-- 1 行が 1 書類の、株式の 1 種類
select cik, accession_number, class_name from {{ ref('share_classes') }} group by all having count(*) > 1
