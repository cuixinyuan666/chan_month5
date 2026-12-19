#!/usr/bin/env python3
"""导出东财（东方财富）爬取指标到 a_Data/crawler/<code>/eastmoney_series.csv
与 eastmoney_events.csv。

数据源（pachong 库）：
- em_comment     千股千评：综合分/排名/关注度/机构参与度/主力成本/主力净流入
- em_valuation   估值：PE(TTM)/PB/PS(TTM)/PEG/总市值
- em_diag_prob   诊断：次日/5日上涨概率
- em_participation 参与意愿
- em_popularity  人气排名/关注指数
- em_diag_text   诊断文本（纯文本，进十字读数，不画图）
- q_pledge       质押比例（周频）
- q_financial    财务：EPS/ROE/营收同比/净利同比/毛利率/资产负债率/BPS
- q_consensus    一致预期：EPS预期/综合评级/机构数
- q_holder_num   股东户数：户数/户数变化率/户均持股（户均流通股）
- q_block_trade  大宗交易（事件 + 成交价价格标记）
- q_earn_forecast 业绩预告（同日多口径去重，只留归母净利润口径）
- q_holder_change 股东增减持
- q_unlock       解禁（free_date 含未来行，作预告标记保留）
- q_dividend     分红除权（实施取 ex_date，预披露等取 notice_date+1）
- q_announce     公告
- q_research     研报（事件 + 目标价价格标记）
- q_limit_pool   涨跌停池（zt 涨停 / zb 炸板）
- q_concept      概念标签（单日快照，进十字读数，不画图）
两融/龙虎榜已接入不重复；
TV/筹码非东财不接。

eastmoney_series.csv 长表：effective_date,source_date,field,value,extra
一行 = 某次快照/报告里一个字段的值；空值不写行（APP 断线不填充）。
同 effective_date+field 多行只保留最后一行。
eastmoney_events.csv：effective_date,event_date,category,direction,name,price,extra
category/direction 在此写死（L 看涨/S 看跌/U 其他），APP 不再猜。

防未来（硬规则，effective_date 导出写死）：
- em_* 快照 / 一致预期 / 概念：crawl_date（snapshot_date）+ 1 自然日；
- 大宗 / 质押 / 涨跌停池：trade_date + 1；
- 业绩预告 / 增减持 / 财务 / 股东户数：notice_date（公布日）+ 1 保守
  （股东户数严禁用 end_date 提前，报告期截止日当时不可知）；
- 研报：publish_date + 1；公告：notice_date（= display 次日）再 + 1 保守；
- 解禁：free_date 当日（解禁日程提前公开，未来行保留作预告标记，
  APP 步进未到该根不画不读）；分红实施 ex_date 当日、预披露 notice_date+1。
APP 对齐取 >= effective_date 的第一根 K，步进/十字未到不显示、不读数。
"""
import argparse
import csv
import os
import sqlite3
import sys
from datetime import date, timedelta
from pathlib import Path

REPO = Path(__file__).resolve().parents[2]
# 跨平台默认库路径：环境变量优先，其次云端克隆位置；Windows 本机用 --db 指定
DEFAULT_DB = Path(os.environ.get("PACHONG_DB") or Path.home() / "workspace/projects/pachong/full.db")

SERIES_COLS = ["effective_date", "source_date", "field", "value", "extra"]
EVENT_COLS = ["effective_date", "event_date", "category", "direction",
              "name", "price", "extra"]


def plus1(d):
    return (date.fromisoformat(d) + timedelta(days=1)).isoformat()


def num(v):
    if v is None:
        return None
    try:
        return float(v)
    except (TypeError, ValueError):
        return None


def collect_series(con, code):
    """返回 {(effective_date, field): (source_date, value, extra)}。"""
    out = {}

    def put(source, eff, field, value, extra=""):
        if not source or not eff or value is None:
            return
        out[(eff, field)] = (source, value, extra)

    def snap(crawl, field, value, extra=""):
        # 快照类：effective = crawl_date + 1
        if crawl:
            put(crawl, plus1(crawl), field, value, extra)

    for r in con.execute(
            "SELECT crawl_date, emc_total_score, emc_rank, emc_focus,"
            " emc_org_participate, emc_prime_cost, emc_prime_cost_20d,"
            " emc_prime_cost_60d, emc_prime_inflow FROM em_comment"
            " WHERE code=? ORDER BY crawl_date", (code,)):
        crawl = r[0]
        snap(crawl, "emc_score", num(r[1]))
        snap(crawl, "emc_rank", num(r[2]))
        snap(crawl, "emc_focus", num(r[3]))
        org = num(r[4])
        snap(crawl, "emc_org", None if org is None else org * 100.0)
        extra = ""
        if r[6] is not None and r[7] is not None:
            extra = f"20日{r[6]:.2f}/60日{r[7]:.2f}"
        snap(crawl, "prime_cost", num(r[5]), extra)
        inflow = num(r[8])
        # 主力净流入元 -> 万元（与百度资金净额同单位口径）
        snap(crawl, "emc_prime_inflow",
             None if inflow is None else inflow / 10000.0)

    for r in con.execute(
            "SELECT crawl_date, emv_pe_ttm, emv_pb_mrq, emv_ps_ttm, emv_peg,"
            " emv_total_market_cap FROM em_valuation WHERE code=?"
            " ORDER BY crawl_date", (code,)):
        crawl = r[0]
        snap(crawl, "pe_ttm", num(r[1]))
        snap(crawl, "pb", num(r[2]))
        snap(crawl, "ps_ttm", num(r[3]))
        snap(crawl, "peg", num(r[4]))
        cap = num(r[5])
        snap(crawl, "total_mkt_cap", None if cap is None else cap / 1e8)

    for crawl, p1, p5 in con.execute(
            "SELECT crawl_date, emt_rise_1_prob, emt_rise_5_prob"
            " FROM em_diag_prob WHERE code=? ORDER BY crawl_date", (code,)):
        snap(crawl, "rise1_prob", num(p1))
        snap(crawl, "rise5_prob", num(p5))

    for crawl, wish in con.execute(
            "SELECT crawl_date, emp_wish FROM em_participation"
            " WHERE code=? ORDER BY crawl_date", (code,)):
        snap(crawl, "participation", num(wish))

    for crawl, rank, total, focus_idx in con.execute(
            "SELECT crawl_date, emp_market_rank, emp_market_num,"
            " emp_focus_index FROM em_popularity WHERE code=?"
            " ORDER BY crawl_date", (code,)):
        snap(crawl, "popularity_rank", num(rank),
             "" if total is None else str(int(total)))
        snap(crawl, "focus_index", num(focus_idx))

    # 质押：trade_date + 1
    for trade, ratio in con.execute(
            "SELECT trade_date, ratio FROM q_pledge WHERE code=?"
            " ORDER BY trade_date", (code,)):
        if trade:
            put(trade, plus1(trade), "pledge_ratio", num(ratio))

    # 财务：notice_date + 1；过滤 notice 异常行（1900 占位 / 公布早于报告期）
    for r in con.execute(
            "SELECT notice_date, report_date, eps, roe, rev_yoy, np_yoy,"
            " gross_margin, debt_ratio, bps FROM q_financial WHERE code=?"
            " ORDER BY notice_date, report_date", (code,)):
        notice, report = r[0], r[1]
        if not notice or notice < "1990-01-01":
            continue
        if report and notice < report:
            continue
        eff = plus1(notice)
        put(notice, eff, "fin_eps", num(r[2]))
        put(notice, eff, "fin_roe", num(r[3]))
        put(notice, eff, "fin_rev_yoy", num(r[4]))
        put(notice, eff, "fin_np_yoy", num(r[5]))
        put(notice, eff, "fin_gross_margin", num(r[6]))
        put(notice, eff, "fin_debt_ratio", num(r[7]))
        put(notice, eff, "fin_bps", num(r[8]))

    # 一致预期：snapshot_date + 1
    for snap_date, org_num, rating, year1, eps1 in con.execute(
            "SELECT snapshot_date, org_num, compre_rating, year1, eps1"
            " FROM q_consensus WHERE code=? ORDER BY snapshot_date", (code,)):
        snap(snap_date, "consensus_eps", num(eps1),
             "" if year1 is None else str(int(year1)))
        snap(snap_date, "consensus_rating", num(rating))
        snap(snap_date, "consensus_org_num", num(org_num))

    # 股东户数：notice_date（公告日）+ 1，严禁用 end_date（报告期）
    for notice, end, hnum, hratio, avg in con.execute(
            "SELECT notice_date, end_date, holder_num, holder_ratio, avg_hold"
            " FROM q_holder_num WHERE code=?"
            " ORDER BY notice_date, end_date", (code,)):
        if not notice:
            continue
        eff = plus1(notice)
        put(notice, eff, "holder_num", num(hnum), end or "")
        put(notice, eff, "holder_ratio", num(hratio))
        put(notice, eff, "avg_hold", num(avg))

    return out


FORECAST_DIR = {
    "预增": "L", "略增": "L", "扭亏": "L", "减亏": "L", "续盈": "L",
    "预减": "S", "略减": "S", "首亏": "S", "续亏": "S", "增亏": "S",
}


def collect_events(con, code):
    rows = []

    def add(eff, event, category, direction, name, price="", extra=""):
        if not eff or not event:
            return
        rows.append([eff, event, category, direction, name,
                     "" if price is None else price, extra])

    # 大宗交易：trade_date + 1，成交价作价格标记
    for trade, price, premium, amount in con.execute(
            "SELECT trade_date, price, premium, amount FROM q_block_trade"
            " WHERE code=? ORDER BY trade_date, price", (code,)):
        if not trade:
            continue
        prem = num(premium)
        direction = "U" if not prem else ("L" if prem > 0 else "S")
        parts = []
        if prem is not None:
            parts.append(f"溢价{prem * 100:.2f}%")
        amt = num(amount)
        if amt is not None:
            parts.append(f"额{amt / 10000.0:.0f}万")
        add(plus1(trade), trade, "block_trade", direction,
            " ".join(parts) or "大宗交易", num(price))

    # 业绩预告：notice_date + 1；同日多口径去重留归母净利润
    forecast = {}
    for notice, ptype, finance, lo, hi in con.execute(
            "SELECT notice_date, predict_type, finance, amt_low, amt_high"
            " FROM q_earn_forecast WHERE code=?"
            " ORDER BY notice_date", (code,)):
        if not notice:
            continue
        pref = 0 if (finance or "").startswith("归属于") else (
            1 if finance == "净利润" else 2)
        cur = forecast.get(notice)
        if cur is None or pref < cur[0]:
            forecast[notice] = (pref, ptype, lo, hi)
    for notice in sorted(forecast):
        _, ptype, lo, hi = forecast[notice]
        name = ptype or "业绩预告"
        if lo is not None and hi is not None:
            name += f" 归母{lo / 1e8:.2f}~{hi / 1e8:.2f}亿"
        add(plus1(notice), notice, "earn_forecast",
            FORECAST_DIR.get(ptype or "", "U"), name)

    # 增减持：notice_date + 1
    for notice, holder, direction, rate in con.execute(
            "SELECT notice_date, holder, direction, change_rate"
            " FROM q_holder_change WHERE code=?"
            " ORDER BY notice_date, holder", (code,)):
        if not notice:
            continue
        d = "L" if direction == "增持" else ("S" if direction == "减持" else "U")
        name = f"{direction or ''} {holder or ''}".strip()
        r = num(rate)
        if r is not None:
            name += f" {abs(r):.2f}%"
        add(plus1(notice), notice, "holder_change", d, name)

    # 解禁：free_date 当日（含未来行作预告标记）
    for free, ftype, ratio in con.execute(
            "SELECT free_date, free_type, free_ratio FROM q_unlock"
            " WHERE code=? ORDER BY free_date", (code,)):
        if not free:
            continue
        name = ftype or "解禁"
        r = num(ratio)
        if r is not None:
            name += f" 占比{r * 100:.2f}%"
        add(free, free, "unlock", "U", name)

    # 分红：实施分配 ex_date 当日；预披露等 notice_date + 1；取消/否决不画
    for notice, ex, bonus, bonus_ratio, it_ratio, progress in con.execute(
            "SELECT notice_date, ex_date, pretax_bonus, bonus_ratio,"
            " it_ratio, progress FROM q_dividend WHERE code=?"
            " ORDER BY notice_date", (code,)):
        if progress in ("取消分配", "股东大会否决"):
            continue
        parts = [progress or "分红"]
        if bonus:
            parts.append(f"10派{bonus:g}")
        if bonus_ratio:
            parts.append(f"10送{bonus_ratio:g}")
        if it_ratio:
            parts.append(f"10转{it_ratio:g}")
        name = " ".join(parts)
        if progress == "实施分配" and ex:
            add(ex, ex, "dividend", "U", name)
        elif notice:
            add(plus1(notice), notice, "dividend", "U", name)

    # 公告：notice_date（= display 次日）再 + 1 保守；art_code 去重
    seen = set()
    for art, notice, column, title in con.execute(
            "SELECT art_code, notice_date, column_name, title"
            " FROM q_announce WHERE code=? ORDER BY notice_date, art_code",
            (code,)):
        if not notice or (art and art in seen):
            continue
        seen.add(art)
        name = (title or column or "公告")[:36]
        add(plus1(notice), notice, "announce", "U", name,
            extra=column or "")

    # 研报：publish_date + 1；目标价作价格标记
    for publish, org, rating, aim, title in con.execute(
            "SELECT publish_date, org, rating, aim_price, title"
            " FROM q_research WHERE code=? ORDER BY publish_date, org",
            (code,)):
        if not publish:
            continue
        d = "L" if rating in ("买入", "增持") else (
            "S" if rating in ("减持", "卖出") else "U")
        name = f"{rating or '研报'} {org or ''}".strip()
        add(plus1(publish), publish, "research", d, name, num(aim),
            extra=(title or "")[:36])

    # 涨跌停池：trade_date + 1（zt 涨停 / zb 炸板 / dt 跌停）
    for trade, pool, boards, chg in con.execute(
            "SELECT trade_date, pool_type, boards, chg FROM q_limit_pool"
            " WHERE code=? ORDER BY trade_date", (code,)):
        if not trade:
            continue
        if pool == "zt":
            d, name = "L", "涨停" + (f"{int(boards)}连板" if boards else "")
        elif pool == "dt":
            d, name = "S", "跌停"
        else:
            d, name = "U", "炸板"
        c = num(chg)
        if c is not None:
            name += f" {c:.2f}%"
        add(plus1(trade), trade, "limit_pool", d, name)

    # 概念标签：snapshot_date + 1，纯文本进十字（不画图）
    concepts = {}
    for snap_date, board, rank in con.execute(
            "SELECT snapshot_date, board_name, board_rank FROM q_concept"
            " WHERE code=? ORDER BY snapshot_date, board_rank", (code,)):
        if snap_date and board:
            concepts.setdefault(snap_date, []).append(board)
    for snap_date in sorted(concepts):
        add(plus1(snap_date), snap_date, "concept", "U",
            "、".join(concepts[snap_date]))

    # 诊断文本：crawl_date + 1，纯文本进十字（不画图）
    for crawl, comment, explain in con.execute(
            "SELECT crawl_date, emt_comment_txt, emt_words_explain"
            " FROM em_diag_text WHERE code=? ORDER BY crawl_date", (code,)):
        if not crawl:
            continue
        text = " ".join(t for t in [comment, explain] if t)
        if text:
            add(plus1(crawl), crawl, "diag_text", "U", text)

    rows.sort(key=lambda r: (r[0], r[2], r[4]))
    return rows


def export(db: Path, code: str, out_root: Path):
    con = sqlite3.connect(f"file:{db}?mode=ro", uri=True)
    series = collect_series(con, code)
    events = collect_events(con, code)
    con.close()
    out_dir = out_root / code
    out_dir.mkdir(parents=True, exist_ok=True)
    series_path = out_dir / "eastmoney_series.csv"
    with series_path.open("w", newline="", encoding="utf-8") as f:
        w = csv.writer(f, lineterminator="\n")
        w.writerow(SERIES_COLS)
        for (eff, field), (source, value, extra) in sorted(series.items()):
            w.writerow([eff, source, field, value, extra])
    events_path = out_dir / "eastmoney_events.csv"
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
