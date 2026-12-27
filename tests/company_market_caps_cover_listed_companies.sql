-- 株価か表紙の形が変わって読めなくなると、値の入る会社が大きく減る。種類を読めた会社の 7 割以上に時価総額があること
select
    count(distinct s.cik) as companies,
    count(distinct m.cik) as with_market_cap
from {{ ref('share_classes') }} as s
left join {{ ref('company_market_caps') }} as m on m.cik = s.cik
where s.shares_outstanding is not null
having count(distinct m.cik) < 0.7 * count(distinct s.cik)
