#!/usr/bin/env python3
"""导出百度爬取全部指标到 a_Data/crawler/<code>/baidu_series.csv 与
baidu_events.csv（百度价位 support_resistance 已有 baidu_levels.csv，
不在此重复）。

数据源（pachong 库，均为百度快照表）：
- scores        综合/技术/资金/市场/财务五维评分（0-100）
- analysis2     综合/行情/收益/财务/估值/风险评分、打败占比、目标价
                均/高/低（+机构数 extra）、Beta、相关性、90日/5年波动率
- fund_flow     超大/大/中/小/主力净额（万元）
- fund_extra    主力排名（名次/总数，extra=总数）、主力占流通市值%
- industry_fund 申万一/二级行业主力净额、二级 3/5/10/20 日净额（亿元）
- vote          看涨率/周看涨率（%）
- sentiment     舆情好/中/差占比（%）、舆情排名、新闻数
- shareholders  股东户数（万户）、前十大股东占比、前十大流通占比、
                流通股本/总股本（导出为占比%，extra=原文）
- tech_events   技术事件（classic/candlestick/indicator/oscillator ×
                L 看涨/S 看跌/U 其他），一行一事件 -> baidu_events.csv

baidu_series.csv 长表：effective_date,crawl_date,field,value,extra
一行 = 某次爬取快照里一个字段的值；空值不写行（APP 断线不填充）。
同 effective_date+field 多行只保留最后爬取的一行。

防未来（硬规则）：快照 effective_date = crawl_date + 1 自然日；
技术事件 effective_date = event_time + 1 自然日（事件可知日+1，
不回画事件当日）。均在导出时写死。APP 对齐时取 >= effective_date
的第一根 K，步进/十字未到不显示、不读数。与百度价位/两融/龙虎榜
同一口径：不用交易日历推生效日，节假日只会更晚生效。
"""
import argparse
import csv
import os
import re
import sqlite3
import sys
from datetime import date, timedelta
from pathlib import Path

REPO = Path(__file__).resolve().parents[2]
# 跨平台默认库路径：环境变量优先，其次云端克隆位置；Windows 本机用 --db 指定
DEFAULT_DB = Path(os.environ.get("PACHONG_DB") or Path.home() / "workspace/projects/pachong/full.db")

SERIES_COLS = ["effective_date", "crawl_date", "field", "value", "extra"]
EVENT_COLS = ["effective_date", "event_date", "category", "direction",
              "name", "close_price"]


def num(v):
    """宽松转 float：'35%'->35、'9.64万'->9.64、'--'/None->None。"""
    if v is None:
        return None
    if isinstance(v, (int, float)):
        return float(v)
    s = str(v).strip().rstrip("%").replace(",", "")
    if not s or s in ("--", "-", "暂无"):
        return None
    mult = 1.0
    if s.endswith("万"):
        s = s[:-1]
    elif s.endswith("亿"):
        s, mult = s[:-1], 10000.0  # 统一到万
    try:
        return float(s) * mult
    except ValueError:
        return None


def beat_pct(v):
    """'超过26%的股票' -> 26。"""
    if not v:
        return None
    m = re.search(r"(\d+(?:\.\d+)?)\s*%", str(v))
    return float(m.group(1)) if m else None


def collect_series(con, code):
    """返回 {(effective_date, field): (crawl_date, value, extra)}。"""
    out = {}

    def put(crawl, field, value, extra=""):
        if not crawl or value is None:
            return
        eff = (date.fromisoformat(crawl) + timedelta(days=1)).isoformat()
        out[(eff, field)] = (crawl, value, extra)

    for crawl, syn, tech, cap, mkt, fin in con.execute(
            "SELECT crawl_date, synthesis, technology, capital, market,"
            " finance FROM scores WHERE code=? ORDER BY crawl_date", (code,)):
        put(crawl, "score_synthesis", num(syn))
        put(crawl, "score_technology", num(tech))
        put(crawl, "score_capital", num(cap))
        put(crawl, "score_market", num(mkt))
        put(crawl, "score_finance", num(fin))

    for r in con.execute(
            "SELECT crawl_date, synthesis_score, price_score, income_score,"
            " finance_score, valuation_score, risk_score, beat_pct,"
            " target_avg, target_max, target_min, organ_num, beta, corr,"
            " vol_90d, vol_5y FROM analysis2 WHERE code=?"
            " ORDER BY crawl_date", (code,)):
        crawl = r[0]
        put(crawl, "analysis_synthesis", num(r[1]))
        put(crawl, "analysis_price", num(r[2]))
        put(crawl, "analysis_income", num(r[3]))
        put(crawl, "analysis_finance", num(r[4]))
        put(crawl, "analysis_valuation", num(r[5]))
        put(crawl, "analysis_risk", num(r[6]))
        put(crawl, "analysis_beat_pct", beat_pct(r[7]))
        organ = "" if r[11] is None else str(int(r[11]))
        put(crawl, "target_avg", num(r[8]), organ)
        put(crawl, "target_max", num(r[9]), organ)
        put(crawl, "target_min", num(r[10]), organ)
        put(crawl, "beta", num(r[12]))
        put(crawl, "corr", num(r[13]))
        put(crawl, "vol_90d", num(r[14]))
        put(crawl, "vol_5y", num(r[15]))

    for crawl, sup, large, med, little, main in con.execute(
            "SELECT crawl_date, super_net, large_net, medium_net,"
            " little_net, main_net FROM fund_flow WHERE code=?"
            " ORDER BY crawl_date", (code,)):
        put(crawl, "fund_super_net", num(sup))
        put(crawl, "fund_large_net", num(large))
        put(crawl, "fund_medium_net", num(med))
        put(crawl, "fund_little_net", num(little))
        put(crawl, "fund_main_net", num(main))

    for crawl, rank, pct in con.execute(
            "SELECT crawl_date, main_rank, float_mv_pct FROM fund_extra"
            " WHERE code=? ORDER BY crawl_date", (code,)):
        if rank and "/" in str(rank):
            a, b = str(rank).split("/", 1)
            put(crawl, "fund_main_rank", num(a), b.strip())
        put(crawl, "fund_float_pct", num(pct))

    for crawl, level, main, n3, n5, n10, n20 in con.execute(
            "SELECT crawl_date, level, main_net, net_3d, net_5d, net_10d,"
            " net_20d FROM industry_fund WHERE code=?"
            " ORDER BY crawl_date, level", (code,)):
        if level == "申万一级":
            put(crawl, "industry_l1_main_net", num(main))
        elif level == "申万二级":
            put(crawl, "industry_l2_main_net", num(main))
            put(crawl, "industry_l2_net_3d", num(n3))
            put(crawl, "industry_l2_net_5d", num(n5))
            put(crawl, "industry_l2_net_10d", num(n10))
            put(crawl, "industry_l2_net_20d", num(n20))

    for crawl, up_rate, week_rate in con.execute(
            "SELECT crawl_date, vote_up_rate, week_rate FROM vote"
            " WHERE code=? ORDER BY crawl_date", (code,)):
        put(crawl, "vote_up_rate", num(up_rate))
        put(crawl, "vote_week_rate", num(week_rate))

    for crawl, rank, good, neutral, bad, news in con.execute(
            "SELECT crawl_date, rank, good_pct, neutral_pct, bad_pct,"
            " news_count FROM sentiment WHERE code=? ORDER BY crawl_date",
            (code,)):
        put(crawl, "sentiment_good_pct", num(good))
        put(crawl, "sentiment_neutral_pct", num(neutral))
        put(crawl, "sentiment_bad_pct", num(bad))
        put(crawl, "sentiment_rank", num(rank))
        put(crawl, "sentiment_news_count", num(news))

    holder_fields = {
        "股东户数": "holder_count",
        "前十大股东占比": "top10_holder_pct",
        "前十大流通股东占比": "top10_float_pct",
    }
    for crawl, name, value in con.execute(
            "SELECT crawl_date, holder_name, value FROM shareholders"
            " WHERE code=? AND row_type='summary' ORDER BY crawl_date",
            (code,)):
        if name in holder_fields:
            put(crawl, holder_fields[name], num(value))
        elif name == "流通股本/总股本" and value and "/" in str(value):
            a, b = str(value).split("/", 1)
            fa, fb = num(a), num(b)
            if fa is not None and fb:
                put(crawl, "float_share_ratio", fa / fb * 100.0, str(value))

    return out


def collect_events(con, code):
    rows = []
    for event_time, category, direction, name, close in con.execute(
            "SELECT event_time, event_category, opportunity_type,"
            " event_name, close_price FROM tech_events WHERE code=?"
            " ORDER BY event_time, event_category, event_name", (code,)):
        if not event_time:
            continue
        eff = (date.fromisoformat(event_time) + timedelta(days=1)).isoformat()
        rows.append([eff, event_time, category or "", direction or "",
                     name or "", "" if close is None else close])
    return rows


def export(db: Path, code: str, out_root: Path):
    con = sqlite3.connect(f"file:{db}?mode=ro", uri=True)
    series = collect_series(con, code)
    events = collect_events(con, code)
    con.close()
    out_dir = out_root / code
    out_dir.mkdir(parents=True, exist_ok=True)
    series_path = out_dir / "baidu_series.csv"
    with series_path.open("w", newline="", encoding="utf-8") as f:
        w = csv.writer(f, lineterminator="\n")
        w.writerow(SERIES_COLS)
        for (eff, field), (crawl, value, extra) in sorted(series.items()):
            w.writerow([eff, crawl, field, value, extra])
    events_path = out_dir / "baidu_events.csv"
    with events_path.open("w", newline="", encoding="utf-8") as f:
        w = csv.writer(f, lineterminator="\n")
        w.writerow(EVENT_COLS)
        w.writerows(events)
    return series_path, events_path, len(series), len(events)


if __name__ == "__main__":
    ap = argparse.ArgumentParser()
    ap.add_argument("--code", default="002269")
    ap.add_argument("--db", type=Path, default=DEFAULT_DB)
    ap.add_argument("--out-root", type=Path, default=REPO / "a_Data/crawler")
    a = ap.parse_args()
    if not a.db.exists():
        sys.exit(f"pachong db not found: {a.db}")
    sp, ep, ns, ne = export(a.db, a.code, a.out_root)
    print(f"{sp} rows={ns}")
    print(f"{ep} rows={ne}")
