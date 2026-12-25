# 財務の値（XBRL）

companies の会社が 10-K・10-Q などの XBRL に書いた財務の値です。1 行が 1 社の 1 科目・1 単位・1 期間の、1 書類での値です。

- 科目は US GAAP（us-gaap）、IFRS（ifrs-full）、表紙の情報（dei）などのタクソノミの標準の要素だけです。会社独自の要素は入っていません
- 同じ期間の値が、その期の書類と翌年の書類（前期の比較の値）など、複数の書類に出てきます。accession_number で区別します
- 損益など期間の値は period_start と period_end、残高など時点の値は period_end だけを持ちます
- fiscal_year と fiscal_period は、値の期間ではなく、その値を書いた書類の会計年度と期です
- frame は、SEC が暦の期間（CY2024、CY2024Q1、CY2024Q4I など）に当てはめた値にだけ付きます。同じ frame の値は会社ごとに 1 つで、会社をまたいで比べるのに使えます
- source_url は値を書いた書類の EDGAR のページです
