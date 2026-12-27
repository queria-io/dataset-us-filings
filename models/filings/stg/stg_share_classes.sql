{# 株式の種類ごとの株数。種類を読めなかった書類は、株数が空の 1 行 #}

select
    cik,
    accession_number,
    class_name,
    cast(shares_outstanding as bigint) as shares_outstanding,
    price_symbol,
    underlying_shares
from {{ ref('raw_share_classes') }}
