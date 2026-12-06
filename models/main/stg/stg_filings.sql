{# 提出書類の一覧を型付けし、列名を付け替える。acceptanceDateTime は UTC（末尾 Z）で、
   EDGAR の書類ページの Accepted（米国東部時間）と同じ時刻を指す。
   submissions には全く同じ行が 2 回入っていることがある（2026-12 時点で 9 件）ので 1 行にする #}

select distinct
    cik,
    accessionNumber as accession_number,
    form,
    cast(filingDate as date) as filing_date,
    cast(nullif(reportDate, '') as date) as report_date,
    cast(acceptanceDateTime as timestamptz) as accepted_at,
    nullif(act, '') as act,
    nullif(fileNumber, '') as file_number,
    nullif(filmNumber, '') as film_number,
    nullif(items, '') as items,
    nullif(core_type, '') as core_type,
    cast(size as bigint) as size,
    isXBRL = '1' as is_xbrl,
    isInlineXBRL = '1' as is_inline_xbrl,
    nullif(primaryDocument, '') as primary_document,
    nullif(primaryDocDescription, '') as primary_doc_description
from {{ ref('raw_filings') }}
