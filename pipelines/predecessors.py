"""持株会社への移行などで番号 (CIK) が変わった会社と、前の会社の組を決める。

新しい会社は、前の会社の登録を引き継いだことを 8-K12B などで届け出る。ティッカーは新しい会社に移るが、それまでの
年次報告書は前の会社の番号に残るので、新しい会社が自分の年次報告書を出すまで、財務の値も時価総額も空になる。
移行のころの四半期報告書や登録届出書は両社の連名で、同じ受付番号の書類が両方の一覧にある。これで前の会社を決める。

書き出すもの: data/predecessors.parquet
"""

import logging
from pathlib import Path

import duckdb

logger = logging.getLogger("pipelines")

# 発行会社が続けて出す報告と、株式や社債の登録届出書。大株主の報告は他社との連名があり、合併の登録届出書 (S-4・F-4) は
# 合併の相手との連名なので使わない
JOINT_FORMS = "^(10-[KQ]|20-F|40-F|6-K|8-K|S-3.*|F-3.*|S-8|POS ?AM|POSASR)(/A)?$"


def build(data: Path) -> None:
    """data/predecessors.parquet を書く。自分の年次報告書がまだ無い会社だけで、連名の相手が 1 社に決まる組"""
    con = duckdb.connect()
    con.execute(f"""
        copy (
            with reporting as (
                select distinct f.cik
                from '{data}/filings.parquet' as f
                semi join (
                    select distinct accn from '{data}/facts/*.parquet' where taxonomy in ('us-gaap', 'ifrs-full')
                ) as x on x.accn = f.accessionNumber
                where f.form in ('10-K', '20-F', '40-F')
            ),

            successor as (
                select distinct f.cik
                from '{data}/filings.parquet' as f
                join '{data}/companies.parquet' as c on c.cik = f.cik
                where f.form like '8-K12%' and len(c.tickers) > 0
                    and f.cik not in (select cik from reporting)
            ),

            joint as (
                select n.cik, any_value(o.cik) as predecessor_cik
                from '{data}/filings.parquet' as n
                join '{data}/filings.parquet' as o on o.accessionNumber = n.accessionNumber and o.cik <> n.cik
                where n.cik in (select cik from successor) and o.cik in (select cik from reporting)
                    and regexp_matches(o.form, '{JOINT_FORMS}')
                group by n.cik
                having count(distinct o.cik) = 1
            )

            select j.*
            from joint as j
            join '{data}/companies.parquet' as c on c.cik = j.predecessor_cik
            -- 前の会社にティッカーが残っていれば、前の会社の行がそのまま使える
            where len(c.tickers) = 0
            order by j.cik
        ) to '{data}/predecessors.parquet' (format parquet)
    """)
    pairs = con.execute(f"from '{data}/predecessors.parquet'").fetchall()
    logger.info(f"predecessors: {len(pairs)} pairs {pairs}")
