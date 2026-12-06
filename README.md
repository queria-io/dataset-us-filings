# 米国企業の開示データ

米国証券取引委員会（SEC）の [EDGAR](https://www.sec.gov/search-filings) に提出された、米国の上場会社などの財務データと提出書類の一覧を、SQL で集計できるテーブルにしたデータセットです。SEC が毎晩作り直す一括ファイル（companyfacts.zip・submissions.zip）から作ります。

| テーブル | 内容 |
| --- | --- |
| `main.companies` | 会社の一覧。1 行が 1 社。CIK・会社名・業種（SIC）・ティッカー・取引所・決算日 |
| `main.filings` | 提出書類の一覧。1 行が 1 社の 1 書類。様式（10-K・10-Q・8-K など）・提出日・受付日時・EDGAR のページの URL |
| `main.company_facts` | 財務の値。1 行が 1 社の 1 科目・1 単位・1 期間の、1 書類での値 |
| `main.concepts` | 科目の一覧。1 行が 1 科目。英語のラベルと説明 |
| `main.source_file` | 取得したファイルの一覧 |

## 出典と利用条件

- 出典: U.S. Securities and Exchange Commission, EDGAR
- SEC のサイトの情報は公開情報で、複製・再配布できます（[Website Dissemination](https://www.sec.gov/privacy.htm#dissemination)）
- Queria が加工したもので、SEC が内容を保証・承認するものではありません
- 「SEC」「EDGAR」は SEC の登録商標です。このデータセットでは出典を示すためにだけ使っています
- 値は変えず、一括ファイルに書かれたままを収録しています

## 使い方

Apple（CIK 0000320193）の 10-K の売上高の推移:

```sql
SELECT period_start, period_end, value, filed_date, url
FROM us_filings.main.company_facts
WHERE cik = '0000320193'
  AND taxonomy = 'us-gaap'
  AND tag = 'RevenueFromContractWithCustomerExcludingAssessedTax'
  AND form = '10-K'
  AND frame IS NOT NULL
  AND date_diff('day', period_start, period_end) > 300
ORDER BY period_end;
```

ティッカーから CIK を引く:

```sql
SELECT cik, name, tickers, exchanges
FROM us_filings.main.companies
WHERE list_contains(tickers, 'MSFT');
```

ある時点で公表済みだった値だけを使う（受付日時で絞る）:

```sql
SELECT v.period_end, v.value, f.accepted_at
FROM us_filings.main.company_facts AS v
JOIN us_filings.main.filings AS f USING (cik, accession_number)
WHERE v.cik = '0000320193' AND v.tag = 'NetIncomeLoss'
  AND f.accepted_at <= TIMESTAMPTZ '2024-06-30 00:00:00+00'
ORDER BY f.accepted_at;
```

## 収録範囲の注意

- 財務の値は、XBRL で提出された 2009 年以降の書類のうち、タクソノミの標準の要素（us-gaap・ifrs-full・dei など）だけです。会社独自の要素は入っていません
- 同じ期間の値が、その期の書類と翌年以降の書類（前期の比較の値・訂正）など複数の書類に出てきます。期間ごとに 1 つにするときは、`frame` の付いた値を使うか、書類の受付日時で選んでください
- `fiscal_year`・`fiscal_period` は値の期間ではなく、値を書いた書類の会計年度と期です
- 会社の一覧は XBRL の値がある会社だけです。個人の提出者は入っていません
- 提出書類の一覧は companies の会社の書類だけです
- 毎日更新します。前日の提出分は、SEC が一括ファイルを作り直した後（米国東部時間の午前 3 時ごろ）に入ります
