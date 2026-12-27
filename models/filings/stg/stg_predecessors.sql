{# 番号の変わった会社と、前の会社の組 #}

select cik, predecessor_cik
from {{ ref('raw_predecessors') }}
