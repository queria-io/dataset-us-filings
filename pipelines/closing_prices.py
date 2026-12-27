"""SEC の受渡しの未了 (fails-to-deliver) のファイルから、証券ごとの終値を読む。

SEC は半月ごとに、期日に受渡しが済まなかった証券の一覧を公開する。1 行に 1 証券 1 受渡日で、
前の日の終値 (PRICE) が付いている。受渡しがすべて済んだ日の行は無いので、日によって値段の無い証券がある。

年次報告書の決算期末の値段に使うので、最近 2 年強の分を毎回まるごと取り直す。
書き出すもの: data/closing_prices.parquet
"""

import datetime
import io
import logging
import zipfile
from pathlib import Path

import pyarrow as pa
import pyarrow.parquet as pq
from shared.fetch import fetch

logger = logging.getLogger("pipelines")

BASE = "https://www.sec.gov/files/data/fails-deliver-data"
# 2 年以内の決算期末と、その前の数日
MONTHS = 26

SCHEMA = pa.schema(
    [(name, pa.string()) for name in ("settlement_date", "cusip", "symbol", "description", "price", "source_url")]
)


def months(today: datetime.date, count: int) -> list[str]:
    """today の月までの count か月 (YYYYMM)"""
    last = today.year * 12 + today.month - 1
    return [f"{m // 12}{m % 12 + 1:02d}" for m in range(last - count + 1, last + 1)]


def parse(text: str, url: str) -> list[dict]:
    """1 行目は見出し。末尾の件数の行は区切りが無いので除く"""
    rows = [line.split("|") for line in text.splitlines()[1:]]
    return [
        {
            "settlement_date": r[0],
            "cusip": r[1],
            "symbol": r[2],
            # 証券の名前に区切りの文字が入っていても、値段は最後の列
            "description": "|".join(r[4:-1]).strip(),
            "price": r[-1].strip(),
            "source_url": url,
        }
        for r in rows
        if len(r) >= 6
    ]


def build(data: Path, user_agent: str) -> None:
    tables = []
    for name in [f"{month}{half}" for month in months(datetime.date.today(), MONTHS) for half in "ab"]:
        url = f"{BASE}/cnsfails{name}.zip"
        body = fetch(url, user_agent=user_agent, not_found_ok=True)
        if body is None:
            # 新しい半月分は、公開されるまで 1 か月ほど無い
            logger.info(f"closing_prices: {name} はまだ無い")
            continue
        with zipfile.ZipFile(io.BytesIO(body)) as z:
            text = z.read(z.namelist()[0]).decode("latin-1")
        tables.append(pa.Table.from_pylist(parse(text, url), schema=SCHEMA))
    prices = pa.concat_tables(tables)
    pq.write_table(prices, data / "closing_prices.parquet", compression="zstd")
    logger.info(f"closing_prices: {len(tables)} files, {prices.num_rows:,} rows")
