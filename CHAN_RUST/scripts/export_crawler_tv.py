#!/usr/bin/env python3
"""导出 TradingView 技术评级快照到 a_Data/crawler/<code>/tv_rating.csv。

数据源：pachong 库 q_tv_rating（code, snapshot_date, recommend 综合,
ma 均线, osc 振荡器, rec_15m/rec_1h/rec_4h/rec_1w/rec_1m 多周期综合,
rsi, macd, close, chg）。RSI/MACD 与 APP 原生指标重复，不导出。

防未来（硬规则）：快照是抓取当日盘后/盘中状态，effective_date =
snapshot_date + 1 自然日（导出时写死）。APP 对齐时取 >= effective_date
的第一根 K 线起画，因此 T 日快照最早出现在 T 的下一个交易日，
绝不回画到 snapshot_date 当日及以前。与百度/东财同一口径：
不用交易日历推算生效日，避免节假日表过期把生效日算早；
自然日 +1 后对齐首根 K，节假日只会更晚生效，不会提前。
注意 snapshot_date 本身可能滞后一天（抓取时源站未更新），
+1 口径仍然保守，不会提前。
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

COLS = [
    "effective_date", "snapshot_date", "recommend", "ma", "osc",
    "rec_15m", "rec_1h", "rec_4h", "rec_1w", "rec_1m",
]


def export(db: Path, code: str, out_root: Path) -> Path:
    con = sqlite3.connect(f"file:{db}?mode=ro", uri=True)
    rows = con.execute(
        "SELECT snapshot_date, recommend, ma, osc,"
        " rec_15m, rec_1h, rec_4h, rec_1w, rec_1m"
        " FROM q_tv_rating WHERE code=? ORDER BY snapshot_date",
        (code,),
    ).fetchall()
    con.close()
    out = out_root / code / "tv_rating.csv"
    out.parent.mkdir(parents=True, exist_ok=True)
    with out.open("w", newline="", encoding="utf-8") as f:
        w = csv.writer(f, lineterminator="\n")
        w.writerow(COLS)
        for snap, *vals in rows:
            if not snap:
                continue
            eff = date.fromisoformat(snap) + timedelta(days=1)
            w.writerow([
                eff.isoformat(),
                snap,
                *["" if v is None else v for v in vals],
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
