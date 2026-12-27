"""SEC EDGAR のデータパイプライン。

1. us_filings: companyfacts.zip と submissions.zip を取得し、Parquet にする
2. predecessors: 番号の変わった会社の、前の番号を決める
3. cover_pages: 年次報告書の表紙から、株式の種類ごとの株数を読む
4. closing_prices: 受渡しの未了 (fails-to-deliver) のファイルから、終値を読む
5. dbt: dbt ビルド
"""

import logging
from pathlib import Path

from dbt.cli.main import dbtRunner

from pipelines import closing_prices, cover_pages, predecessors, us_filings

logging.basicConfig(level=logging.INFO, format="%(message)s")
logger = logging.getLogger("pipelines")

DATA = Path("data")


def dbt_build():
    dbt = dbtRunner()
    for command in (["deps"], ["build"], ["docs", "generate"]):
        result = dbt.invoke(command)
        if not result.success:
            raise SystemExit(f"dbt {' '.join(command)} failed")


def fetch():
    us_filings.build(DATA, us_filings.fetch(DATA))
    predecessors.build(DATA)
    cover_pages.build(DATA, us_filings.user_agent())
    closing_prices.build(DATA, us_filings.user_agent())


def main():
    fetch()
    logger.info("dbt build")
    dbt_build()


if __name__ == "__main__":
    main()
