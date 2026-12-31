# 米国企業の開示データ

米国証券取引委員会（SEC）の [EDGAR](https://www.sec.gov/search-filings) に提出された、米国の上場会社などの財務データと提出書類の一覧を、SQL で集計できるテーブルにしたデータセットです。SEC が毎晩作り直す一括ファイル（companyfacts.zip・submissions.zip）から作ります。時価総額は、年次報告書の表紙の株数と、SEC の [Fails-to-Deliver Data](https://www.sec.gov/data-research/sec-markets-data/fails-deliver-data) にある終値から計算します。

| テーブル | 内容 |
| --- | --- |
| `filings.companies` | 会社の一覧。1 行が 1 社。CIK・会社名・業種（SIC）・ティッカー・取引所・決算日・主な事業所の国 |
| `filings.filings` | 提出書類の一覧。1 行が 1 社の 1 書類。様式（10-K・10-Q・8-K など）・提出日・受付日時・EDGAR のページの URL |
| `filings.company_facts` | 財務の値。1 行が 1 社の 1 科目・1 単位・1 期間の、1 書類での値 |
| `filings.company_financials` | 年次の財務。1 行が 1 社の 1 決算期。売上高・営業利益・純利益・総資産・キャッシュフロー・ROE など（EDINET の財務と同じ列名） |
| `filings.company_financial_history` | 年次の財務の公表履歴。1 行が 1 社の 1 書類（訂正を含む）。SEC が受け付けた日時 `disclosed_at` つき。CIK の下 3 桁（`shard`）ごとのファイルに分け、CIK の順に並べる |
| `filings.company_financial_checks` | 1 行が 1 件の検算の不一致。`company_financials` の総資産 = 負債 + 純資産 + 一時的な資本、売上総利益 = 売上高 - 売上原価 が合わなかったもの |
| `filings.company_financial_check_summary` | 1 行が 1 検算・1 会計年度・1 会計基準。検算で比べた件数と合わなかった件数 |
| `filings.company_market_caps` | 最新の年次報告書の決算期末の時価総額（概算、米ドル）。1 行が 1 社 |
| `filings.share_classes` | 年次報告書の表紙にある、株式の種類ごとの株数・決算期末の終値・時価総額。1 行が 1 書類の 1 種類 |
| `filings.concepts` | 科目の一覧。1 行が 1 科目。英語のラベルと説明 |
| `filings.source_files` | 取得したファイルの一覧 |

## 出典と利用条件

- 出典: U.S. Securities and Exchange Commission, EDGAR
- SEC のサイトの情報は公開情報で、複製・再配布できます（[Website Dissemination](https://www.sec.gov/privacy.htm#dissemination)）
- Queria が加工したもので、SEC が内容を保証・承認するものではありません
- 「SEC」「EDGAR」は SEC の登録商標です。このデータセットでは出典を示すためにだけ使っています
- 値は変えず、一括ファイルに書かれたままを収録しています

## 使い方

Apple（CIK 0000320193）の 10-K の売上高の推移:

```sql
SELECT period_start, period_end, value, filed_date, source_url
FROM us_filings.filings.company_facts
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
FROM us_filings.filings.companies
WHERE list_contains(tickers, 'MSFT');
```

日次の時系列（ティッカー `ticker` と時刻 `ts` の列を持つ自分の表 `my_features.main.daily`）に、各時点で公表済みだった最新の決算をつなぐ。後の訂正や翌年の値は混ざりません:

```sql
WITH history AS (
  SELECT *, unnest(tickers) AS ticker
  FROM us_filings.filings.company_financial_history
  QUALIFY period_end = max(period_end) OVER (PARTITION BY cik ORDER BY disclosed_at)
)
SELECT d.*, h.period_end, h.revenue, h.operating_income, h.net_income, h.roe, h.disclosed_at
FROM my_features.main.daily AS d
ASOF LEFT JOIN history AS h
  ON d.ticker = h.ticker AND d.ts >= h.disclosed_at;
```

## 収録範囲の注意

- 財務の値は、XBRL で提出された 2009 年以降の書類のうち、タクソノミの標準の要素（us-gaap・ifrs-full・dei など）だけです。会社独自の要素は入っていません
- 同じ期間の値が、その期の書類と翌年以降の書類（前期の比較の値・訂正）など複数の書類に出てきます。期間ごとに 1 つにするときは、`frame` の付いた値を使うか、書類の受付日時で選んでください
- `fiscal_year`・`fiscal_period` は値の期間ではなく、値を書いた書類の会計年度と期です
- `tickers` は今のティッカーです。過去にティッカーが変わった会社を古いティッカーで引くときは、`cik` で結合してください
- 親会社と子会社が共同で提出した書類の数字は、SEC の一括ファイルで付いている会社（多くは親会社）だけに入れています。数字の付いていない子会社は、年次の財務に行がありません
- 年次の財務は標準の要素だけから取るので、会社独自の要素で書いた値は NULL です。値は書類の通貨（`currency`）のままです
- SEC の一括ファイルに、財務の値がまだ入っていない書類があります（表紙の情報だけがあるか、何もありません）。2026 年に提出された IFRS の 20-F は、約半分がこの状態です（2026 年 12 月時点）。この書類の決算期は年次の財務に出てきません。`filings.filings` には入っています
- 時価総額は、決算期末の終値に表紙の株数を掛けた概算です。今の時価総額ではありません。値段か株数の分からない種類の株がある会社は `company_market_caps` に行がありません
- 会社の一覧は XBRL の値がある会社だけです。個人の提出者は入っていません
- 提出書類の一覧は companies の会社の書類だけです
- 毎日更新します。前日の提出分は、SEC が一括ファイルを作り直した後（米国東部時間の午前 3 時ごろ）に入ります

## 数字の検証

`company_financials` の値を、同じ書類の中で合うはずの数字と比べています。合わない値も、直したり消したりせずに会社が書いたまま載せます。

- 総資産 = 負債 + 純資産 + 一時的な資本（償還可能な株式など、米国基準で負債にも純資産にも入れない金額）
- 売上総利益 = 売上高 - 売上原価

合わなかった値は `company_financial_checks` に 1 件 1 行で、比べた件数と合わなかった件数は `company_financial_check_summary` にあります。ビルドのたびに `tests/` の検査が次のことも確かめます。

- 総資産の検算が 95% 以上の決算期で合うこと
- 値が、その会社の数字として SEC の一括ファイルに入っていること
- 純利益が、SEC が暦の年に割り当てた値と 99% 以上で一致すること
- 会計年度が期末の年と 1 年を超えて違わないこと

```sql
SELECT check_name, sum(compared_rows) AS compared,
  round(1 - sum(mismatched_rows) / sum(compared_rows), 4) AS match_rate
FROM us_filings.filings.company_financial_check_summary
GROUP BY check_name;
```

## 値の修正

- 2026-12-31: `share_classes` に、新しい年次報告書を出した会社の前の書類の行が残っていました。定期実行で公開中の行を写すときに、最新でない書類を除いていなかったためです。2026-12-29 の実行で公開したバージョンでは 4 社が 2 件の書類の行を持っていました。最新の書類の行だけを残します

## ライセンス

このリポジトリのコードのライセンスは [MIT](LICENSE.md) です。データには適用されません。データの利用条件は、出典の説明を確認してください。
