#!/usr/bin/env python3
"""导出融资融券日频数据到 a_Data/crawler/<code>/margin.csv。

数据源：pachong 库 q_margin（code, trade_date, rzye 融资余额,
rzmre 融资买入额, rzche 融资偿还额, rzjme 融资净买入额,
rqyl 融券余量, rqye 融券余额, rzrqye 两融余额,
rzyezb 融资余额占流通市值比%）。

防未来（硬规则）：T 日两融数据 T+1 上午才公布，effective_date =
trade_date + 1 自然日（导出时写死）。APP 对齐时取 >= effective_date
的第一根 K 线起画，因此 T 日数据最早出现在 T 的下一个交易日，
绝不回画到 trade_date 当日及以前。与百度价位同一口径：
不用交易日历推算生效日，避免节假日表过期把生效日算早；
自然日 +1 后对齐首根 K，节假日只会更晚生效，不会提前。
"""
import argparse
import os
import csv
import sqlite3
import sys
from datetime import date, timedelta
from pathlib import Path

REPO = Path(__file__).resolve().parents[2]
# 跨平台默认库路径：环境变量优先，其次云端克隆位置；Windows 本机用 --db 指定
DEFAULT_DB = Path(os.environ.get("PACHONG_DB") or Path.home() / "workspace/projects/pachong/full.db")

COLS = ["effective_date", "trade_date", "rzjme", "rzyezb", "rqye", "rzye"]


def export(db: Path, code: str, out_root: Path) -> Path:
    con = sqlite3.connect(f"file:{db}?mode=ro", uri=True)
    rows = con.execute(
        "SELECT trade_date, rzjme, rzyezb, rqye, rzye FROM q_margin"
        " WHERE code=? ORDER BY trade_date",
        (code,),
    ).fetchall()
    con.close()
    out = out_root / code / "margin.csv"
    out.parent.mkdir(parents=True, exist_ok=True)
    with out.open("w", newline="", encoding="utf-8") as f:
        w = csv.writer(f, lineterminator="\n")
        w.writerow(COLS)
        for trade, rzjme, rzyezb, rqye, rzye in rows:
            if not trade:
                continue
            eff = date.fromisoformat(trade) + timedelta(days=1)
            w.writerow([
                eff.isoformat(),
                trade,
                "" if rzjme is None else rzjme,
                "" if rzyezb is None else rzyezb,
                "" if rqye is None else rqye,
                "" if rzye is None else rzye,
            ])
    return out


if __name__ == "__main__":
    ap = argparse.ArgumentParser()
    ap.add_argument("--code", default="002269")
    ap.add_argument("--db", type=Path, default=DEFAULT_DB)
    ap.add_argument("--out-root", type=Path, default=REPO / "a_Data/crawler")
    a = ap.parse_args()
    if not a.db.exists():
        sys.exit(f"pachong db not found: {a.db}")
    print(export(a.db, a.code, a.out_root))
