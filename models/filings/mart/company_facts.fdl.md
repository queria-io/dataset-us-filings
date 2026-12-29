---
$schema: https://fdl.queria.io/schemas/table/v1.json
table: filings.company_facts
title:
  ja: 財務の値（XBRL）
  en: Financial facts (XBRL)
description:
  ja: |-
    companies の会社が 10-K・10-Q などの XBRL に書いた財務の値です。1 行が 1 社の 1 科目・1 単位・1 期間の、1 書類での値です。

    - 科目は US GAAP（us-gaap）、IFRS（ifrs-full）、表紙の情報（dei）などのタクソノミの標準の要素だけです。会社独自の要素は入っていません
    - 同じ期間の値が、その期の書類と翌年の書類（前期の比較の値）など、複数の書類に出てきます。accession_number で区別します
    - fiscal_year と fiscal_period は、値の期間ではなく、その値を書いた書類の会計年度と期です

    そのほかの注意は、このテーブルのガイドにあります。
  en: |-
    The financial values that the companies in companies wrote in XBRL in Forms 10-K, 10-Q, and others. One row is the value of one company for one concept, one unit, and one period, in one filing.

    - The concepts are only the standard elements of taxonomies such as US GAAP (us-gaap), IFRS (ifrs-full), and cover page information (dei). Company-specific elements are not included
    - The same period's value appears in several filings, such as the filing for that period and the next year's filing (as a prior-period comparison value). Use accession_number to tell them apart
    - fiscal_year and fiscal_period are the fiscal year and period of the filing that reported the value, not the period of the value itself

    Other notes are in the guide for this table.
sources: [companyfacts]
columns:
  - name: cik
    title: CIK
    description:
      ja: companies と結合します
      en: Joins with companies
  - name: taxonomy
    title:
      ja: タクソノミ
      en: Taxonomy
    description:
      ja: us-gaap、ifrs-full、dei、srt など
      en: us-gaap, ifrs-full, dei, srt, etc.
    dimension: categorical
  - name: tag
    title:
      ja: 科目
      en: Account item
    description:
      ja: タクソノミの要素名（Revenues、NetIncomeLoss など）。ラベルは concepts にあります
      en: Taxonomy element name (Revenues, NetIncomeLoss, etc.). Labels are in concepts
  - name: unit
    title:
      ja: 単位
      en: Unit
    description:
      ja: USD、shares、USD/shares、pure など
      en: USD, shares, USD/shares, pure, etc.
    dimension: categorical
  - name: period_start
    title:
      ja: 期間の始め
      en: Start of period
    description:
      ja: 時点の値では NULL
      en: NULL for point-in-time values
  - name: period_end
    title:
      ja: 期間の終わり
      en: End of period
  - name: value
    title:
      ja: 値
      en: Value
  - name: accession_number
    title:
      ja: 受付番号
      en: Acceptance number
    description:
      ja: 値を書いた書類。filings と cik・accession_number で結合します
      en: Document in which the value was written. Joins to filings on cik and accession_number
  - name: fiscal_year
    title:
      ja: 書類の会計年度
      en: Fiscal year of the document
  - name: fiscal_period
    title:
      ja: 書類の期
      en: Period of the document
    description:
      ja: FY（通期）、Q1〜Q3 など
      en: FY (full year), Q1-Q3, etc.
    dimension: categorical
  - name: form
    title:
      ja: 様式
      en: Style
    description:
      ja: 値を書いた書類の様式（10-K、10-Q など）
      en: Form type of the document in which the value was written (10-K, 10-Q, etc.)
    dimension: categorical
  - name: filed_date
    title:
      ja: 提出日
      en: Submission date
  - name: frame
    title:
      ja: 暦の期間
      en: Calendar period
    description:
      ja: CY2024（暦年の期間の値）、CY2024Q1（四半期）、CY2024Q4I（時点の値）など
      en: CY2024 (value for a calendar year period), CY2024Q1 (quarter), CY2024Q4I (value at a point in time), etc.
  - name: source_url
    title:
      ja: EDGAR の書類のページ
      en: EDGAR filing page
  - name: source_sha256
    title:
      ja: 元のファイルの SHA-256
      en: SHA-256 of the source file
    description:
      ja: source_files の sha256
      en: sha256 in source_files
---
# 財務の値（XBRL）

companies の会社が 10-K・10-Q などの XBRL に書いた財務の値です。1 行が 1 社の 1 科目・1 単位・1 期間の、1 書類での値です。

- 科目は US GAAP（us-gaap）、IFRS（ifrs-full）、表紙の情報（dei）などのタクソノミの標準の要素だけです。会社独自の要素は入っていません
- 同じ期間の値が、その期の書類と翌年の書類（前期の比較の値）など、複数の書類に出てきます。accession_number で区別します
- 損益など期間の値は period_start と period_end、残高など時点の値は period_end だけを持ちます
- fiscal_year と fiscal_period は、値の期間ではなく、その値を書いた書類の会計年度と期です
- frame は、SEC が暦の期間（CY2024、CY2024Q1、CY2024Q4I など）に当てはめた値にだけ付きます。同じ frame の値は会社ごとに 1 つで、会社をまたいで比べるのに使えます
- source_url は値を書いた書類の EDGAR のページです
