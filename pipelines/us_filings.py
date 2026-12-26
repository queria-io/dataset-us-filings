"""SEC EDGAR の一括ファイルを取得し、Parquet にする。

- companyfacts.zip: 会社ごとの XBRL の値（Financial Statement の科目と dei）。1 社 1 JSON
- submissions.zip: 会社ごとの情報と提出書類の一覧。1 社 1 JSON（古い書類は続きのファイル）

どちらも SEC が毎晩作り直す。毎回まるごと取り直して表を作り直す。
SEC の公正アクセスの決まりに従い、User-Agent に連絡先を入れる（環境変数 SEC_USER_AGENT で変えられる）。

書き出すもの（data/ の下）:
- facts/<n>.parquet: 値 1 件 1 行
- concepts/<n>.parquet: 科目ごとのラベルと説明（会社ごと。重複は dbt で除く）
- companies.parquet: companyfacts にある会社の情報
- filings.parquet: その会社の提出書類
- source_file.parquet: 取得したファイルの記録
"""

import json
import logging
import os
import zipfile
from concurrent.futures import ProcessPoolExecutor
from pathlib import Path

import pyarrow as pa
import pyarrow.parquet as pq
from shared.fetch import fetch_file

logger = logging.getLogger("pipelines")

BASE = "https://www.sec.gov/Archives/edgar/daily-index"
FILES = {
    "companyfacts": f"{BASE}/xbrl/companyfacts.zip",
    "submissions": f"{BASE}/bulkdata/submissions.zip",
}
# SEC は User-Agent に名前と連絡先のメールを求め、無いと 403 を返す
# https://www.sec.gov/search-filings/edgar-search-assistance/accessing-edgar-data
USER_AGENT = "Queria usuda.yudai@flo8s.com"
# 1 つのファイルに入れる会社の数。大きな会社は 1 社で数十万行になる
CHUNK = 100

FACT_SCHEMA = pa.schema(
    [
        ("cik", pa.string()),
        ("taxonomy", pa.string()),
        ("tag", pa.string()),
        ("unit", pa.string()),
        ("start", pa.string()),
        ("end", pa.string()),
        ("val", pa.float64()),
        ("accn", pa.string()),
        ("fy", pa.int64()),
        ("fp", pa.string()),
        ("form", pa.string()),
        ("filed", pa.string()),
        ("frame", pa.string()),
    ]
)
CONCEPT_SCHEMA = pa.schema(
    [
        ("cik", pa.string()),
        ("taxonomy", pa.string()),
        ("tag", pa.string()),
        ("label", pa.string()),
        ("description", pa.string()),
    ]
)
SOURCE_FILE_SCHEMA = pa.schema(
    [(k, pa.string()) for k in ("name", "url", "sha256")]
    + [("bytes", pa.int64())]
    + [(k, pa.string()) for k in ("media_type", "retrieved_at", "etag", "last_modified")]
)
COMPANY_KEYS = [
    "cik",
    "name",
    "entityType",
    "sic",
    "sicDescription",
    "ein",
    "lei",
    "category",
    "fiscalYearEnd",
    "stateOfIncorporation",
    "stateOfIncorporationDescription",
    "phone",
    "website",
    "investorWebsite",
    "businessCountry",
]
COMPANY_SCHEMA = pa.schema(
    [(k, pa.string()) for k in COMPANY_KEYS]
    + [("tickers", pa.list_(pa.string())), ("exchanges", pa.list_(pa.string()))]
)
FILING_KEYS = [
    "accessionNumber",
    "filingDate",
    "reportDate",
    "acceptanceDateTime",
    "act",
    "form",
    "fileNumber",
    "filmNumber",
    "items",
    "core_type",
    "size",
    "isXBRL",
    "isInlineXBRL",
    "primaryDocument",
    "primaryDocDescription",
]
FILING_SCHEMA = pa.schema([("cik", pa.string())] + [(k, pa.string()) for k in FILING_KEYS])


def user_agent() -> str:
    return os.environ.get("SEC_USER_AGENT") or USER_AGENT


def fetch(data: Path) -> dict[str, Path]:
    """一括ファイルを取得し、取得の記録を data/source_file.parquet に書く"""
    data.mkdir(parents=True, exist_ok=True)
    paths = {name: data / f"{name}.zip" for name in FILES}
    rows = [{**fetch_file(url, paths[name], user_agent=user_agent()), "name": name} for name, url in FILES.items()]
    for row in rows:
        logger.info(f"us_filings: {row['name']}.zip {row['bytes']:,} bytes")
    pq.write_table(pa.Table.from_pylist(rows, schema=SOURCE_FILE_SCHEMA), data / "source_file.parquet")
    return paths


def cik10(cik) -> str:
    return str(cik).zfill(10)


FACT_KEYS = ["start", "end", "val", "accn", "fy", "fp", "form", "filed", "frame"]


def fact_columns(docs: list[dict]) -> dict[str, list]:
    """会社の JSON を、値 1 件 1 行の列ごとのリストにする。行の dict は大きいので作らない"""
    columns = {name: [] for name in FACT_SCHEMA.names}
    for d in docs:
        cik = cik10(d["cik"])
        for taxonomy, tags in (d.get("facts") or {}).items():
            for tag, concept in tags.items():
                for unit, values in concept.get("units", {}).items():
                    # 同じ値が同じ書類の分としてすべての項目まで同じまま 2 回入っている会社がある。1 件にする
                    values = list({tuple(v.get(key) for key in FACT_KEYS): v for v in values}.values())
                    n = len(values)
                    columns["cik"] += [cik] * n
                    columns["taxonomy"] += [taxonomy] * n
                    columns["tag"] += [tag] * n
                    columns["unit"] += [unit] * n
                    for key in FACT_KEYS:
                        columns[key] += [v.get(key) for v in values]
                    # 2^53 を超える整数も入るので、float にしてから渡す
                    columns["val"][-n:] = [None if x is None else float(x) for x in columns["val"][-n:]]
    return columns


def concept_rows(d: dict) -> list[dict]:
    cik = cik10(d["cik"])
    return [
        {"cik": cik, "taxonomy": taxonomy, "tag": tag, **concept}
        for taxonomy, tags in (d.get("facts") or {}).items()
        for tag, concept in tags.items()
    ]


def table(rows: list[dict], schema: pa.Schema) -> pa.Table:
    return pa.Table.from_pylist(rows, schema=schema)


def convert_chunk(args: tuple[str, list[str], str, int]) -> tuple[list[str], int]:
    """companyfacts の会社 names を facts と concepts の Parquet に書く。値のある会社の CIK と行数を返す"""
    zip_path, names, out, n = args
    with zipfile.ZipFile(zip_path) as z:
        docs = [json.loads(z.read(name)) for name in names]
    docs = [d for d in docs if d.get("cik") is not None]
    facts = pa.Table.from_pydict(fact_columns(docs), schema=FACT_SCHEMA)
    concepts = table([row for d in docs for row in concept_rows(d)], CONCEPT_SCHEMA)
    pq.write_table(facts, f"{out}/facts/{n:04d}.parquet", compression="zstd")
    pq.write_table(concepts, f"{out}/concepts/{n:04d}.parquet", compression="zstd")
    # 値が 1 件も無い会社（facts が空の JSON）は会社の一覧にも入れない
    return [cik10(d["cik"]) for d in docs if d.get("facts")], facts.num_rows


def convert_facts(zip_path: Path, data: Path, workers: int) -> set[str]:
    for sub in ("facts", "concepts"):
        (data / sub).mkdir(parents=True, exist_ok=True)
        for old in (data / sub).glob("*.parquet"):
            old.unlink()
    with zipfile.ZipFile(zip_path) as z:
        names = sorted(i.filename for i in z.infolist() if i.filename.endswith(".json"))
    chunks = [(str(zip_path), names[i : i + CHUNK], str(data), i // CHUNK) for i in range(0, len(names), CHUNK)]
    with ProcessPoolExecutor(workers) as pool:
        results = list(pool.map(convert_chunk, chunks))
    logger.info(f"us_filings: facts {sum(n for _, n in results):,} rows, {len(names):,} companies")
    return {cik for ciks, _ in results for cik in ciks}


def as_text(v) -> str | None:
    return None if v is None or v == "" else str(v)


def business_country(d: dict) -> str | None:
    """主な事業所の住所の、EDGAR の州・国のコード。国外の住所は countryCode か stateOrCountry のどちらかに入っている"""
    address = (d.get("addresses") or {}).get("business") or {}
    return as_text(address.get("countryCode")) or as_text(address.get("stateOrCountry"))


def company_row(d: dict) -> dict:
    return {
        **{k: as_text(d.get(k)) for k in COMPANY_KEYS},
        "businessCountry": business_country(d),
        "cik": cik10(d["cik"]),
        "tickers": d.get("tickers") or [],
        "exchanges": [e or "" for e in d.get("exchanges") or []],
    }


def filing_columns(cik: str, pages: list[dict]) -> dict[str, list]:
    """submissions の列ごとの配列（recent と続きのファイル）を、書類 1 件 1 行の列にする"""
    columns = {name: [] for name in FILING_SCHEMA.names}
    for page in pages:
        n = len(page.get("accessionNumber", []))
        columns["cik"] += [cik] * n
        for key in FILING_KEYS:
            columns[key] += [as_text(v) for v in page.get(key) or [None] * n]
    return columns


def submission_pages(z: zipfile.ZipFile, names: set[str], d: dict) -> list[dict]:
    rest = [p["name"] for p in d["filings"].get("files", []) if p["name"] in names]
    return [d["filings"]["recent"], *(json.loads(z.read(name)) for name in rest)]


def convert_submissions(zip_path: Path, data: Path, ciks: set[str]) -> None:
    """会社は 1 つの Parquet に、提出書類は CHUNK 社ずつ行グループにして書く"""
    companies = []
    total = 0
    with zipfile.ZipFile(zip_path) as z, pq.ParquetWriter(data / "filings.parquet", FILING_SCHEMA, compression="zstd") as writer:
        names = set(z.namelist())
        targets = [cik for cik in sorted(ciks) if f"CIK{cik}.json" in names]
        for i in range(0, len(targets), CHUNK * 5):
            columns = {name: [] for name in FILING_SCHEMA.names}
            for cik in targets[i : i + CHUNK * 5]:
                d = json.loads(z.read(f"CIK{cik}.json"))
                companies.append(company_row(d))
                for key, values in filing_columns(cik, submission_pages(z, names, d)).items():
                    columns[key] += values
            batch = pa.Table.from_pydict(columns, schema=FILING_SCHEMA)
            writer.write_table(batch)
            total += batch.num_rows
    pq.write_table(table(companies, COMPANY_SCHEMA), data / "companies.parquet", compression="zstd")
    logger.info(f"us_filings: companies {len(companies):,}, filings {total:,}")


def build(data: Path, paths: dict[str, Path], workers: int = os.cpu_count() or 1) -> None:
    ciks = convert_facts(paths["companyfacts"], data, workers)
    convert_submissions(paths["submissions"], data, ciks)
