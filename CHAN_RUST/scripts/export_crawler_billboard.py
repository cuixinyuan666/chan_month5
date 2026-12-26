#!/usr/bin/env python3
"""导出龙虎榜事件到 a_Data/crawler/<code>/billboard.csv。

数据源：pachong 库 q_billboard（code, trade_date, change_type, reason,
buy_amt, sell_amt, net_amt, deal_amt, net_ratio, close, chg, turnover,
explain, raw）。一行 = 一次上榜事件，同日可多行（不同上榜原因）。

分类（导出时写死 category 列，APP 不再猜 reason）：
含「跌幅」→跌幅偏离，含「振幅」→振幅，含「换手」→换手率，
含「涨幅」→涨幅偏离，其余→其他。顺序不可换：「涨跌幅」同时含
「跌幅/涨幅」子串，按跌幅偏离归类。

防未来（硬规则）：龙虎榜 T 日盘后公布，只能 T+1 及之后显示/读数。
effective_date = trade_date + 1 自然日（导出时写死）。APP 对齐时取
>= effective_date 的第一根 K 线落标记，因此事件最早出现在 T 的下一个
交易日，绝不回画到 trade_date 当日及以前。与百度价位/两融同一口径：
不用交易日历推算生效日，避免节假日表过期把生效日算早；自然日 +1
后对齐首根 K，节假日只会更晚生效，不会提前。

reason 含逗号（如「连续三个交易日内，涨幅偏离值…」），csv.writer
自动加引号，APP 解析须处理引号字段。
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

COLS = ["effective_date", "trade_date", "category", "reason",
        "buy_amt", "sell_amt", "net_amt", "chg"]


def classify(reason: str) -> str:
    r = reason or ""
    if "跌幅" in r:
        return "跌幅偏离"
    if "振幅" in r:
        return "振幅"
    if "换手" in r:
        return "换手率"
    if "涨幅" in r:
        return "涨幅偏离"
    return "其他"


def export(db: Path, code: str, out_root: Path) -> Path:
    con = sqlite3.connect(f"file:{db}?mode=ro", uri=True)
    rows = con.execute(
        "SELECT trade_date, reason, buy_amt, sell_amt, net_amt, chg"
        " FROM q_billboard WHERE code=? ORDER BY trade_date, change_type",
        (code,),
    ).fetchall()
    con.close()
    out = out_root / code / "billboard.csv"
    out.parent.mkdir(parents=True, exist_ok=True)
    with out.open("w", newline="", encoding="utf-8") as f:
        w = csv.writer(f, lineterminator="\n")
        w.writerow(COLS)
        for trade, reason, buy, sell, net, chg in rows:
            if not trade:
                continue
            eff = date.fromisoformat(trade) + timedelta(days=1)
            w.writerow([
                eff.isoformat(),
                trade,
                classify(reason or ""),
                reason or "",
                "" if buy is None else buy,
                "" if sell is None else sell,
                "" if net is None else net,
                "" if chg is None else chg,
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
