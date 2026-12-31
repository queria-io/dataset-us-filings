"""年次報告書の表紙から、株式の種類ごとの株数・ティッカーと、ティッカーの証券 1 口が表す株数を読む。

EDGAR が書類ごとに作る表紙のページ (R1.htm) を使う。companyfacts は種類の区別がある値を持たないので、
種類が複数ある会社の株数と、米国預託証券 (ADS) かどうかは表紙からしか分からない。
預託証券 1 口が表す株数が表紙に無い会社は、同じ書類の本文の「each ADS represents five ...」から、本文にも無ければ
預託証券の登録 (F-6) から読む。

書類は後から変わらないので、最新の年次報告書のうち公開中のバージョン (FDL_WORKING) にあるものは行を写し、
新しい書類だけを取る。
読み方を変えたとき (main への push) と手動の実行では、全部を取り直す。
"""

import html
import logging
import os
import re
import threading
import time
from concurrent.futures import ThreadPoolExecutor
from fractions import Fraction
from pathlib import Path

import duckdb
import pyarrow as pa
import pyarrow.parquet as pq
from shared.fetch import fetch

logger = logging.getLogger("pipelines")

SCALES = {"thousands": 10**3, "millions": 10**6, "billions": 10**9, "trillions": 10**12}
UNITS = {
    word: n
    for n, word in enumerate(
        "one two three four five six seven eight nine ten eleven twelve thirteen fourteen fifteen sixteen "
        "seventeen eighteen nineteen".split(),
        start=1,
    )
} | dict(zip("twenty thirty forty fifty sixty seventy eighty ninety".split(), range(20, 100, 10), strict=True))
PARTS = {
    "half": 2, "third": 3, "quarter": 4, "fourth": 4, "fifth": 5, "sixth": 6, "eighth": 8, "ninth": 9, "tenth": 10,
    "fifteenth": 15, "twentieth": 20, "twenty-fifth": 25, "fiftieth": 50, "hundredth": 100, "thousandth": 1000,
}  # fmt: skip
_WORD = "|".join(sorted([*UNITS, "hundred", "thousand"], key=len, reverse=True))
_WORDS = rf"(?:{_WORD})(?:(?: and |[ -])(?:{_WORD})\b)*"
_PART = "|".join(sorted(PARTS, key=len, reverse=True))
_DIGITS = r"\d[\d,]*(?:\.\d+)?"
# 1 口が表す株数の書き方: 1/10、one-half of one、five-ninths、0.2、10,000、ten、ten thousand (10,000)
_AMOUNT = (
    rf"(?:an? )?(?:(?P<up>\d+) ?/ ?(?P<down>[\d,]+)"
    rf"|(?P<top>{_WORD}|\d+)[ -]?(?P<part>{_PART})s?\b"
    rf"|(?P<digits>{_DIGITS})"
    rf"|(?P<word>{_WORDS})(?: ?\( ?(?P<paren>{_DIGITS}) ?\))?)"
)
# 表紙の証券の名前は、語の間の空白が落ちていることがある (「representstwo Class A ordinary shares」)
_REPRESENTS = re.compile(
    rf"(?:(?P<per>\d+|{_WORDS}) (?:of which|(?:american )?deposi\w+ (?:shares|receipts)|adss) )?"
    r"(?:represent(?:s|ing|ed ?by|ative of|)|(?:is|are) equivalent to)"
    r"(?: the right(?: to(?: receive)?)?| an? (?:ownership |beneficial )?interests? in| ownership of)*\s*"
    rf"{_AMOUNT}(?P<rest>.{{0,90}})"
)
_DEPOSITARY = re.compile(r"deposi?t[ao]ry(?! units)|\bADSs?\b|\bADRs?\b", re.IGNORECASE)


def _number(text: str) -> Fraction:
    """数字か英語の数 (two thousand four hundred)"""
    if re.fullmatch(_DIGITS, text):
        return Fraction(text.replace(",", ""))
    total = current = 0
    for word in re.findall(_WORD, text):
        if word == "thousand":
            total, current = total + (current or 1) * 1000, 0
        elif word == "hundred":
            current = (current or 1) * 100
        else:
            current += UNITS[word]
    return Fraction(total + current)


def _plain(text: str) -> str:
    return re.sub(r"\s+", " ", re.sub(r"[“”\"\u200b]", "", text.lower()))


def _represented(m: re.Match) -> float | None:
    """1 口が表す株数。株ではなく、複数の株を束ねた単位 (unit・CPO など) を表すときは None"""
    if re.match(r"[\w\s,.()-]{0,60}?\b(units?|cpos?|certificates?|participation)\b", m["rest"]):
        return None
    if m["up"]:
        shares = Fraction(int(m["up"]), int(m["down"].replace(",", "")))
    elif m["part"]:
        shares = _number(m["top"]) / PARTS[m["part"]]
    else:
        shares = _number(m["digits"] or m["paren"] or m["word"])
    return float(shares / _number(m["per"] or "1")) or None


def is_depositary(title: str | None) -> bool:
    """証券の名前が、米国預託証券 (ADS・ADR) か"""
    return bool(title and _DEPOSITARY.search(title))


def stated_shares(title: str | None) -> float | None:
    """預託証券の名前に書いてある、1 口が表す株数"""
    m = _REPRESENTS.search(_plain(title)) if title and is_depositary(title) else None
    return _represented(m) if m else None


# 本文の「each ADS represents two ...」。前か間に預託証券の名前があり、後に株の名前が続くものだけを読む
_ADS = r"(?:\b(?:ads|adr|gds)s?\b|deposi?t[ao]ry (?:share|receipt)s?)"
_EACH = re.compile(
    rf"(?:(?:\b(?:each|every|{_WORDS})|(?<![\d,.])\d{{1,4}}(?![\d,.]))\b[^.;%]{{0,40}}?{_ADS}[^.;%]{{0,40}}?"
    rf"|{_ADS}[^;%]{{0,130}}?\b(?:each|every one)(?: of (?:which|them))?,? ?(?:currently )?)"
    + _REPRESENTS.pattern
)
# 割合 (18.3%) と、株数の合計 (5,313.8 million) は 1 口の株数ではない
_SHARE = re.compile(r"^(?! ?(?:%|percent|per cent|million|billion))[^.;%]{0,80}?\b(?:shares?|stock|units?|cpos?|certificates?)\b")
# 「5,313,816,033 common shares, represented by 1,062,763,201 ADSs」
_COUNTS = re.compile(
    r"(\d[\d,]{6,}) [^.;\d]{0,60}?shares,? (?:were |which were )?represented by (\d[\d,]{5,}) (?:ads|adr|american dep)"
)


def depositary_shares_in(document: str) -> tuple[bool, float | None]:
    """書類の本文に書いてある、預託証券 1 口が表す株数。書いてあったかと、株数 (株でない単位なら None)。

    表紙にある最初の記述を使う。後の章には、過去の比率や種類株の話が混ざる
    """
    text = _plain(_text(re.sub(r"<(script|style)\b.*?</\1>", " ", document, flags=re.DOTALL | re.IGNORECASE)))
    # 「比率を 1 口 1 株から 1 口 32,500 株に変えた」は、変えた後の比率だけを読む
    text = re.sub(rf"\bfrom (?:one|each|1)\b[^.;]{{0,30}}{_ADS}[^.;]{{0,120}}? to (?=(?:one|each|1)\b)", " ", text)
    for m in _EACH.finditer(text):
        if _SHARE.match(m["rest"]):
            return True, _represented(m)
    counts = _COUNTS.search(text)
    if counts:
        shares, receipts = (int(n.replace(",", "")) for n in counts.groups())
        if shares % receipts == 0 or receipts % shares == 0 or abs(shares / receipts - round(shares / receipts)) < 0.001:
            return True, float(round(shares / receipts)) or None
    return False, None


def _text(cell: str) -> str:
    return re.sub(r"\s+", " ", html.unescape(re.sub(r"<[^>]+>", " ", cell))).strip()


def _scale(header: str) -> int:
    """見出しの「shares in Millions」を倍率にする"""
    m = re.search(r"shares\s+in\s+(\w+)", header, re.IGNORECASE)
    return SCALES.get(m[1].lower(), 1) if m else 1


_ITEMS = {
    "dei_EntityCentralIndexKey": "cik",
    "dei_Security12bTitle": "title",
    "dei_TradingSymbol": "symbol",
    "dei_EntityCommonStockSharesOutstanding": "shares",
}


def parse_cover(page: str, cik: str) -> list[dict]:
    """表紙の、株数かティッカーのある区画ごとに 1 件。区画は株式の種類 (1 種類だけの会社は区画に分かれない)。

    親子で共同提出した書類には、ほかの会社の区画がある。CIK の違う会社の名前が付く区画は除く
    """
    table = page.split('<div style="display: none;">')[0]
    rows = re.findall(r"<tr[^>]*>.*?</tr>", table, re.DOTALL)
    scale = _scale(_text(rows[0])) if rows else 1
    sections: list[dict] = [{"member": None}]
    for row in rows:
        kind = re.match(r'<tr class="(\w+)', row)
        cells = re.findall(r"<t[dh][^>]*>(.*?)</t[dh]>", row, re.DOTALL)
        if kind and kind[1] == "rh":
            sections.append({"member": _text(cells[0]) if cells else None})
            continue
        name = re.search(r"defref_([\w-]+)", row)
        key = _ITEMS.get(name[1]) if name else None
        value = next((v for v in map(_text, cells[1:]) if v), None) if key else None
        if value is not None:
            sections[-1].setdefault(key, value)
    others = {s["member"] for s in sections if s["member"] and s.get("cik", cik).zfill(10) != cik}
    return [
        {
            "member": s["member"],
            "title": s.get("title"),
            "symbol": s.get("symbol"),
            "shares": _shares(s.get("shares"), scale),
        }
        for s in sections
        if (s.get("shares") or s.get("symbol"))
        and not others & {part.strip() for part in (s["member"] or "").split("|")}
        and s.get("cik", cik).zfill(10) == cik
    ]


def _shares(value: str | None, scale: int) -> float | None:
    number = re.sub(r"[^\d.]", "", value or "")
    return round(float(number) * scale) if number.strip(".") else None


# 普通株の株数に数えないもの。特別議決権株は配当を受けない議決権だけの株式。株とワラントを束ねた単位
# (units, each consisting of ...) は除き、信託と合資会社の持分 (units) は普通株と同じに扱う
_NOT_COMMON = re.compile(
    r"warrant|treasury|special voting|fully diluted|\brights?\b|\bnotes?\b|debenture|\bbonds?\b"
    r"|\bunits?\b.*(?:consist|compris|contain|redeemable|one share|one class)",
    re.IGNORECASE,
)
_PREFERRED = re.compile(r"prefer", re.IGNORECASE)
_FIXED_DIVIDEND = re.compile(r"%|\bseries\b|cumulative|perpetual|\binterest in\b", re.IGNORECASE)
# 「preferred」の手前で切れた名前の優先株 (「1/4,000th interest in a share of Series K Noncumulative」)
_CUT_PREFERRED = re.compile(r"cumulative|\binterest in an? share\b", re.IGNORECASE)
# 名前が普通株で始まれば、「(including preferred stock purchase rights)」のような付属の権利が続いても普通株
_COMMON = re.compile(r"^\W*(?:class \w+ )?(?:shares of )?(?:class \w+ )?(?:common|ordinary)\b", re.IGNORECASE)
_CLASS = re.compile(r"class|series|common|ordinary|stock|share", re.IGNORECASE)


def normalize_symbol(symbol: str | None) -> str | None:
    """ティッカーの種類の区切り (BRK.B・BRK-B・BRK B) を除く。受け渡しのファイルは区切りなしで書く"""
    letters = re.sub(r"[^A-Z0-9]", "", (symbol or "").upper())
    return None if letters in ("", "NONE", "NA") else letters


def _is_common(section: dict) -> bool:
    title = section["title"]
    if is_depositary(title) or _COMMON.search(title or ""):
        return True
    return not _NOT_COMMON.search(f"{section['member'] or ''} {title or ''}")


def _is_preferred(section: dict) -> bool:
    title = section["title"]
    return not _COMMON.search(title or "") and bool(_PREFERRED.search(f"{section['member'] or ''} {title or ''}"))


def _is_part_of(a: dict, b: dict) -> bool:
    parts = lambda s: {p.strip() for p in (s["member"] or "").split("|")} - {""}
    return bool(parts(a)) and parts(a) <= parts(b)


def _without_overlap(sections: list[dict]) -> list[dict]:
    """種類の区別の無い欄 (提出した会社の合計) と、種類や子会社の欄の両方に株数があるとき、片方だけを残す"""
    whole = [s for s in sections if not s["member"]]
    parts = [s for s in sections if s["member"]]
    if whole and parts and all(map(_is_preferred, parts)):
        # 優先株が売買の中心の会社 (ブラジルに多い)。区別の無い欄は普通株の株数
        return sections
    if whole and parts:
        # 合計より多い種類があれば、合計の欄は別の種類の株数か仮の数
        larger = any(_CLASS.search(s["member"]) and s["shares"] > whole[0]["shares"] for s in parts)
        return parts if larger else whole
    # 種類ごとの欄のほかに、名前の付いた合計の欄があれば除く
    total = sum(s["shares"] for s in sections)
    return [s for s in sections if len(sections) < 3 or s["shares"] * 2 != total]


def _is_only_preferred(section: dict) -> bool:
    """配当の決まった優先株 (回号や利率がある)。普通株の値段にならない。

    ブラジルの優先株のように、回号も利率もなく、普通株と並んで売買される株は除かない
    """
    name = f"{section['member'] or ''} {section['title'] or ''}"
    if _COMMON.search(section["title"] or ""):
        return False
    return bool(_CUT_PREFERRED.search(name) or (_is_preferred(section) and _FIXED_DIVIDEND.search(name)))


def share_classes(sections: list[dict], tickers: list[str], has_depositary: bool = False) -> list[dict]:
    """株数のある株式の種類と、その 1 株の値段を決めるティッカー (price_symbol) と、ティッカーの証券の名前 (price_title)。

    ティッカーの無い種類 (上場していない議決権の多い株など) は、会社の主なティッカーの値段で数える
    """
    known = [symbol for symbol in map(normalize_symbol, tickers) if symbol]
    listed = [
        {**s, "symbol": normalize_symbol(s["symbol"])}
        for s in sections
        if normalize_symbol(s["symbol"]) in known and _is_common(s) and not _is_only_preferred(s)
    ]
    if not listed and known:
        # 提出の後にティッカーを変えた会社は、決算期末のころに使っていた表紙のティッカーで値段を引く。今のティッカーを
        # 当時は別の証券が使っていたことがある。ティッカーが書いていない表紙は、今のティッカーの証券とみなす
        common = [s for s in sections if s["title"] and _is_common(s) and not _is_only_preferred(s)]
        listed = [{**s, "symbol": normalize_symbol(s["symbol"]) or known[0]} for s in common]
    # 同じティッカーが普通株と預託証券の両方に書いてあるときは、米国で売買されるのは預託証券
    listed.sort(key=lambda s: (known.index(s["symbol"]) if s["symbol"] in known else 0, not is_depositary(s["title"])))
    if not listed and known and not any(s["title"] for s in sections):
        # 証券の名前が 1 つも無い表紙 (店頭で売買される会社など)。5 文字のティッカーは、普通株が F、預託証券が Y、
        # 優先株が M・N・O・P で終わる
        known = [t for t in known if not re.fullmatch(r"\w{4}[MNOP]", t)]
        if not known:
            return []
        own = next((t for t in known if len(t) == 5 and t.endswith("F")), None)
        title = None if own or not (has_depositary or re.fullmatch(r"\w{4}Y", known[0])) else "American Depositary Shares"
        listed = [{"member": None, "title": title, "symbol": own or known[0], "shares": None}]
    if not listed:
        return []
    main = listed[0]
    by_symbol = {s["symbol"]: s for s in reversed(listed)}

    counted = [s for s in sections if s["shares"] and _is_common(s)]
    if not _is_preferred(main):
        counted = [s for s in counted if not _is_preferred(s)]
    # 預託証券の欄の株数は、預託証券の数のことも、元の株の合計のこともある。元の株の欄があればそちらを使う
    counted = [s for s in counted if not is_depositary(f"{s['member'] or ''} {s['title'] or ''}")] or counted
    counted = _without_overlap(counted)

    def price(section: dict) -> dict:
        own = by_symbol.get(normalize_symbol(section["symbol"]))
        same = next((s for s in listed if _is_part_of(section, s)), None)
        return own or same or main

    # 表紙に株数が無い書類も、ティッカーは残す (株数は同じ書類の財務の値で補う)
    return [
        {
            "member": s["member"],
            "shares": s["shares"],
            "price_symbol": price(s)["symbol"],
            "price_title": price(s)["title"],
        }
        for s in counted or [{**main, "member": None, "shares": None}]
    ]


SCHEMA = pa.schema(
    [(name, pa.string()) for name in ("cik", "accession_number", "class_name")]
    + [("shares_outstanding", pa.float64()), ("price_symbol", pa.string()), ("underlying_shares", pa.float64())]
)
# SEC の上限は 1 秒に 10 件
INTERVAL_SEC = 0.13
WORKERS = 6


class _Pace:
    """リクエストの間隔を空ける"""

    def __init__(self, interval: float) -> None:
        self.interval, self.next, self.lock = interval, 0.0, threading.Lock()

    def wait(self) -> None:
        with self.lock:
            now = time.monotonic()
            at = max(now, self.next)
            self.next = at + self.interval
        time.sleep(at - now)


def latest_reports(data: Path) -> list[dict]:
    """ティッカーのある会社ごとに、財務の値がある最新の年次報告書 (訂正を除く) と、預託証券の登録 (F-6)"""
    con = duckdb.connect()
    return (
        con.execute(f"""
            with annual as (
                select distinct f.cik, f.accessionNumber, f.form, f.reportDate, f.acceptanceDateTime, f.primaryDocument
                from '{data}/filings.parquet' as f
                semi join (
                    select distinct accn from '{data}/facts/*.parquet' where taxonomy in ('us-gaap', 'ifrs-full')
                ) as x on x.accn = f.accessionNumber
                where f.form in ('10-K', '20-F', '40-F') and f.reportDate <> ''
            ),

            registration as (
                select
                    cik,
                    'https://www.sec.gov/Archives/edgar/data/' || cik::bigint || '/' || replace(accessionNumber, '-', '')
                    || '/' || primaryDocument as url
                from '{data}/filings.parquet'
                where form like 'F-6%' and primaryDocument <> ''
                qualify row_number() over (partition by cik order by filingDate desc, accessionNumber desc) = 1
            )

            select
                a.cik, a.accessionNumber as accession_number, a.form, a.primaryDocument as primary_document,
                c.tickers,
                g.url is not null as has_depositary, g.url as registration_url
            from annual as a
            -- 番号が変わった会社は、前の番号の書類を今のティッカーで読む
            left join '{data}/predecessors.parquet' as p on p.predecessor_cik = a.cik
            join '{data}/companies.parquet' as c on c.cik = coalesce(p.cik, a.cik)
            left join registration as g on g.cik = a.cik
            where len(c.tickers) > 0
            qualify row_number() over (
                    partition by a.cik order by a.reportDate desc, a.acceptanceDateTime desc, a.accessionNumber desc
                ) = 1
                and a.reportDate::date > max(a.reportDate::date) over () - interval 2 year
        """)
        .to_arrow_table()
        .to_pylist()
    )


def published() -> pa.Table:
    """公開中のバージョンの share_classes。表がまだ無いか、FDL_WORKING が無い (PR のビルド確認) ときは空。

    読み方を変えたら全部を読み直すので、GitHub Actions では定期実行のときだけ公開中の値を使う
    """
    working = os.environ.get("FDL_WORKING")
    if not working or os.environ.get("GITHUB_EVENT_NAME", "schedule") != "schedule":
        return SCHEMA.empty_table()
    # 表が無いとき、同じ名前の Python の関数 (share_classes) を表の代わりに読もうとしないようにする
    con = duckdb.connect(
        config={"custom_user_agent": os.environ.get("QUERIA_USER_AGENT", ""), "python_enable_replacements": False}
    )
    con.execute("INSTALL ducklake; LOAD ducklake; INSTALL httpfs; LOAD httpfs;")
    con.execute(f"ATTACH 'ducklake:{working.replace("'", "''")}' AS previous (READ_ONLY, META_TYPE 'sqlite')")
    try:
        return (
            con.execute(
                f"""select {", ".join(SCHEMA.names)} from (
                    select * replace (if(shares_source = 'cover', shares_outstanding, null) as shares_outstanding)
                    from previous.filings.share_classes
                )"""
            )
            .to_arrow_table()
            .cast(SCHEMA)
        )
    except (duckdb.CatalogException, duckdb.BinderException) as error:
        logger.info(f"  公開中の share_classes が無いので全部を取る: {error}")
        return SCHEMA.empty_table()
    finally:
        con.close()


def read_cover(folder: str, cik: str, get) -> list[dict]:
    """表紙の区画。監査人の情報などが先に来て、表紙が 2 ページ目以降に分かれている書類がある"""
    sections: list[dict] = []
    for n in range(1, 5):
        page = get(f"{folder}/R{n}.htm")
        sections += parse_cover(page, cik) if page else []
        if any(s["shares"] for s in sections):
            break
    whole = [s for s in sections if not s["member"]]
    merged = {key: next((s[key] for s in whole if s[key]), None) for key in ("member", "title", "symbol", "shares")}
    return [merged] * bool(whole) + [s for s in sections if s["member"]]


def read_report(report: dict, get) -> list[dict]:
    """1 つの書類の行。読み取れる種類が無い書類も、次の回に取り直さないよう株数が空の 1 行を返す"""
    folder = (
        f"https://www.sec.gov/Archives/edgar/data/{int(report['cik'])}/{report['accession_number'].replace('-', '')}"
    )
    classes = share_classes(read_cover(folder, report["cik"], get), report["tickers"], report["has_depositary"])

    def in_document(url: str | None) -> tuple[bool, float | None]:
        document = get(url) if url else None
        return depositary_shares_in(document) if document else (False, None)

    def ratio(title: str | None) -> float | None:
        """price_symbol の証券 1 口が表す株数。表紙の証券の名前、書類の本文、預託証券の登録 (F-6) の順に探す"""
        stated = stated_shares(title)
        if stated or not (is_depositary(title) or report["has_depositary"]):
            return stated or 1.0
        found, shares = in_document(f"{folder}/{report['primary_document']}")
        if not found and is_depositary(title):
            found, shares = in_document(report["registration_url"])
        return shares if found or is_depositary(title) else 1.0

    ratios = {title: ratio(title) for title in {c["price_title"] for c in classes}}
    return [
        {
            "cik": report["cik"],
            "accession_number": report["accession_number"],
            "class_name": c["member"] or "",
            "shares_outstanding": c["shares"],
            "price_symbol": c["price_symbol"],
            "underlying_shares": ratios.get(c["price_title"]),
        }
        for c in classes or [{"member": None, "shares": None, "price_symbol": None, "price_title": None}]
    ]


def build(data: Path, user_agent: str) -> None:
    """data/share_classes.parquet を書く"""
    latest = latest_reports(data)
    # 新しい年次報告書を出した会社の、前の書類の行は写さない
    keys = {(r["cik"], r["accession_number"]) for r in latest}
    rows = [row for row in published().to_pylist() if (row["cik"], row["accession_number"]) in keys]
    previous = pa.Table.from_pylist(rows, schema=SCHEMA)
    known = set(previous["accession_number"].to_pylist())
    reports = [r for r in latest if r["accession_number"] not in known]
    pace = _Pace(INTERVAL_SEC)

    def get(url: str) -> str | None:
        pace.wait()
        body = fetch(url, user_agent=user_agent, not_found_ok=True)
        return body.decode("utf-8", errors="replace") if body else None

    with ThreadPoolExecutor(WORKERS) as pool:
        rows = [row for group in pool.map(lambda r: read_report(r, get), reports) for row in group]
    table = pa.concat_tables([previous, pa.Table.from_pylist(rows, schema=SCHEMA)])
    pq.write_table(table, data / "share_classes.parquet", compression="zstd")
    logger.info(f"us_filings: cover pages {len(reports):,} new, share classes {table.num_rows:,}")
