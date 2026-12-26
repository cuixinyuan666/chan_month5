#!/usr/bin/env python3
"""导出百度支撑/压力/止损价位到 a_Data/crawler/<code>/baidu_levels.csv。

防未来（硬规则）：effective_date = crawl_date + 1 自然日。
APP 对齐时取 >= effective_date 的第一根 K 线起画，因此线段最早
出现在爬取日的下一个交易日，绝不回画到爬取日及以前的 K 线。
不用交易日历推算生效日，避免节假日表过期把生效日算早。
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


def export(db: Path, code: str, out_root: Path) -> Path:
    con = sqlite3.connect(f"file:{db}?mode=ro", uri=True)
    rows = con.execute(
        "SELECT crawl_date, cycle, support_level, resistance_level,"
        " stop_loss_bull, stop_loss_bear FROM support_resistance"
        " WHERE code=? AND status='ok' ORDER BY crawl_date, cycle",
        (code,),
    ).fetchall()
    con.close()
    # 同一 crawl_date 的 short/long 合并为一行；止损长短相同，取非空。
    by_crawl: dict[str, dict] = {}
    for crawl, cycle, sup, res, bull, bear in rows:
        if not crawl:
            continue
        r = by_crawl.setdefault(crawl, {})
        if cycle in ("short", "long"):
            r[f"{cycle}_support"] = sup or ""
            r[f"{cycle}_resistance"] = res or ""
        if bull:
            r["stop_loss_bull"] = bull
        if bear:
            r["stop_loss_bear"] = bear
    out = out_root / code / "baidu_levels.csv"
    out.parent.mkdir(parents=True, exist_ok=True)
    cols = ["effective_date", "crawl_date", "short_support", "short_resistance",
            "long_support", "long_resistance", "stop_loss_bull", "stop_loss_bear"]
    with out.open("w", newline="", encoding="utf-8") as f:
        w = csv.writer(f, lineterminator="\n")
        w.writerow(cols)
        for crawl in sorted(by_crawl):
            eff = date.fromisoformat(crawl) + timedelta(days=1)
            r = by_crawl[crawl]
            w.writerow([eff.isoformat(), crawl] + [r.get(c, "") for c in cols[2:]])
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
