"""SEC EDGAR のデータパイプライン。

1. us_filings: companyfacts.zip と submissions.zip を取得し、Parquet にする
2. dbt: dbt ビルド
"""

import logging
from pathlib import Path

from dbt.cli.main import dbtRunner

from pipelines import us_filings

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


def main():
    fetch()
    logger.info("dbt build")
    dbt_build()


if __name__ == "__main__":
    main()
