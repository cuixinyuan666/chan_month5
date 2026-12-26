//! Kn 递归流水线：K0(原始K) → 结构level0(K0连线) → level1(K1连线) → …，穷尽到无法再生成新层。
//! 方案B：结构层从 0 起编（0=K0连线）；中枢/BS 帧上 level=structure+1（显示中枢号，避 zs_k0 撞号）。
//!
//! 三层语义（勿混为一谈）：
//! 1. **判定内核同构**（全层）：`CombineEngine` 包含合并 + 三元素分型（首两单元不做包含，见种子框例外）；
//! 2. **成段机制同构**（全层）：锚定配对 + 有效性校验 + 冻结去重；
//! 3. **首段业务策略同构**（全层）：种子合并框（group0）+ UNKNOWN 开口虚线（D2·S-b）+ A→B 首段 + B→C 第二段（虚实见 `first_fx_state`）。
//!
//! 每层递归：输入单元包含合并 → 三元素分型确认（冻结不回写）→ 锚定配对 → Kn → 喂上层。
//! 全层同构约束：**必须等 K(n-1) 单元永久冻结后才能参与 Kn**（禁止行进中下层提前确认上层）。
//! 进行中单元仍可只读探测上层合并态，但仅用于十字线/展示快照，不触发 `on_confirm`。

use std::collections::{HashMap, HashSet, VecDeque};
use std::fs;
use std::io::{Read, Write};
use std::path::Path;
use std::sync::Arc;

use flate2::read::GzDecoder;
use flate2::write::GzEncoder;
use flate2::Compression;
use serde::{Deserialize, Serialize};

use crate::combine::{K0ConfirmSignal, KlineCombineFrame};
use crate::engine::{
    seed_leave_dir, CombineEngine, FxEvent, FxKind, MergeUnit, PreFirstMergeMode, TruncGuard,
};
use crate::feature::{
    build_bar_crosshair_feature, fractal_peak_dist_at, BarBs1Hit, BarCrosshairFeature, BarZsHit,
};
use crate::kline::KlineBar;
use crate::zs::{ZSConfig, ZSFrame, ZSIncEngine};


/// 流水线选项
#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct PipelineOptions {
    /// 有效性校验开关：顶极值 > 底极值（最低限度；关闭则任意异向分型即配对）
    pub validity_check: bool,
    /// 层数安全上限（穷尽通常远达不到）
    pub max_levels: usize,
    /// 截断监察开关（默认开启）：上行阶段暴力反转单元（最高价>=左框高 且 最低价<上个底分型低）
    /// 不被包含吸收，左框当场顶分型确认；下降截断镜像；全层同构
    pub truncation_check: bool,
    /// 原生缠论中枢（ZS）配置
    pub zs_config: ZSConfig,
    /// 层级早生成动态单元（默认开启）：
    /// 每层首个单元在父层首个单元确认当根以动态态出现；
    /// 关闭时回到经典口径（必须等引擎自己攒够输入）。
    pub early_dynamic_unit: bool,
    /// 首分型前首框包含吸收口径（默认高高）：true=高高（high/low 都取最大），
    /// false=低低（都取最小）。全层同构，K0/K1/…/Kn 同一套。
    pub pre_first_high_high: bool,
}

impl Default for PipelineOptions {
    fn default() -> Self {
        Self {
            validity_check: true,
            max_levels: 16,
            truncation_check: true,
            zs_config: ZSConfig::default(),
            early_dynamic_unit: true,
            pre_first_high_high: true,
        }
    }
}

/// N 段分型确认（冻结历史，写入后不回改）
#[derive(Debug, Clone, Serialize, Deserialize, PartialEq)]
pub struct LevelConfirm {
    /// 确认当步 1 分钟 K 索引
    pub x: i32,
    pub fx: String,
    /// 顶=-1，底=1
    pub value: i32,
    /// 分型中组 1 分钟 K 区间
    pub fractal_x1: i32,
    pub fractal_x2: i32,
    pub fractal_high: f64,
    pub fractal_low: f64,
    /// 分型极点 1 分钟 K（TOP=最高价首K，BOTTOM=最低价首K）
    pub pole_x: i32,
    /// 触发确认的下层单元序号
    pub trigger_uid: i64,
    /// 是否被用作段端点（同向丢弃 / 校验失败 = false；当下冻结不回写）
    pub used: bool,
    /// 截断确认：暴力反转单元触发（非常规三元素路径；上升截断=TOP，下降截断=BOTTOM）
    #[serde(default)]
    pub truncated: bool,
}

/// N 段（锚定配对产物；端点=分型极点 1 分钟 K）
#[derive(Debug, Clone, Serialize, Deserialize, PartialEq)]
pub struct LevelSegment {
    pub idx: i64,
    /// 向上=1，向下=-1
    pub dir: i32,
    pub begin_confirm_x: i32,
    pub end_confirm_x: i32,
    pub begin_pole_x: i32,
    pub end_pole_x: i32,
    /// 段区间 [begin_pole_x, end_pole_x] 的 OHLCV（冻结时算好，as-of 重绘零计算）
    #[serde(default)]
    pub open: f64,
    #[serde(default)]
    pub high: f64,
    #[serde(default)]
    pub low: f64,
    #[serde(default)]
    pub close: f64,
    #[serde(default)]
    pub volume: f64,
    pub begin_fractal_x1: i32,
    pub begin_fractal_x2: i32,
    pub end_fractal_x1: i32,
    pub end_fractal_x2: i32,
    /// 起止分型组高低（合并框口径，映射 K1Line 价格用）
    #[serde(default)]
    pub begin_fractal_high: f64,
    #[serde(default)]
    pub begin_fractal_low: f64,
    #[serde(default)]
    pub end_fractal_high: f64,
    #[serde(default)]
    pub end_fractal_low: f64,
    /// 已废弃：无 bootstrap 引导段，固定 false（JSON 兼容）
    #[serde(default)]
    pub is_bootstrap: bool,
    /// 已废弃：首段改为种子框 A→B，固定 false（JSON 兼容）
    #[serde(default)]
    pub is_promoted_default: bool,
}

/// N 段 K 线（x 锚定 1 分钟 K；OHLC=区间开收+极值，volume=区间和）
#[derive(Debug, Clone, Serialize, Deserialize, PartialEq)]
pub struct LevelUnitBar {
    pub idx: i64,
    pub dir: i32,
    pub x1: i32,
    pub x2: i32,
    pub open: f64,
    pub high: f64,
    pub low: f64,
    pub close: f64,
    pub volume: f64,
    /// 段冻结当步 1 分钟 K
    pub confirm_x: i32,
}

/// 每根 K0 × 每层 Kn 的十字线快照（逐K当下冻结，ML/tooltip 同源）
#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
pub struct LevelSnap {
    /// 结构层号（0 起）：0=K0连线/笔，1=K1连线/线段，…（与数组下标一致）
    pub level: i32,
    /// 当步所属该层单元序号（进行中或刚冻结）；
    /// 首确认前=Some(0)（预锚动态单元）；关闭 early_dynamic_unit 时为 None。
    pub unit_idx: Option<i64>,
    pub unit_dir: i32,
    /// 当步 Kn 的 K0 区间（进行中段 x2=当步K；查表重绘用）
    #[serde(default)]
    pub unit_x1: i32,
    #[serde(default)]
    pub unit_x2: i32,
    pub unit_open: f64,
    pub unit_high: f64,
    pub unit_low: f64,
    pub unit_close: f64,
    pub unit_volume: f64,
    /// 该 Kn 在 Kn合并框内序号（0 起）
    pub merge_inner_seq: i32,
    /// 所在合并框已含 Kn 根数（逐K当下）
    pub merge_count: i32,
    pub combine_high: f64,
    pub combine_low: f64,
    pub combine_fx: String,
    /// 当步所在 Kn合并框 K0 起点（as-of 查表重绘用；-1=无）
    #[serde(default = "neg_one")]
    pub combine_x1: i32,
    /// 当步所在 Kn 合并框序号（0 起；-1=未成框）
    pub merge_box_seq: i32,
    // ---- 种子框（首 Kn 合并框）快照：逐K当下冻结，供 Flutter 渲染与 ML/tooltip 同源 ----
    /// 种子框是否确定态（首个真实分型确认后冻结）
    pub seed_confirmed: bool,
    /// 种子框序号（=0；-1=无种子框）
    pub seed_box_seq: i32,
    /// 种子框区间 [x1,x2]
    pub seed_box_x1: i32,
    pub seed_box_x2: i32,
    /// 种子框极值（high/low）
    #[serde(with = "json_float")]
    pub seed_box_high: f64,
    #[serde(with = "json_float")]
    pub seed_box_low: f64,
    /// 种子框分型方向（首个真实分型反向推断；UNKNOWN=未定）
    pub seed_fx: String,
    /// 画线端点：A=种子极值, B=首个分型, C=次分型；-1=未就绪
    pub draw_a_x: i32,
    pub draw_b_x: i32,
    pub draw_c_x: i32,
    /// 首个 Kn 分型状态：JUDGE=判断(线虚) / CONFIRM=确认(A→B实,B→C虚) / UNKNOWN=未就绪
    pub first_fx_state: String,
    /// 离开种子方向（全层同构）：0=不画开口虚线；
    /// +1/-1=首分型前末组 hn,ln 相对种子 sit1/sit2；含/重叠为 0
    #[serde(default)]
    pub seed_leave_dir: i32,
}

/// serde_json maps non-finite floats to null, which cannot be deserialized into f64.
/// LevelSnap uses NaN only as the absent seed-box marker; keep that marker losslessly.
mod json_float {
    use serde::de::{Error, Visitor};
    use serde::{Deserializer, Serializer};
    use std::fmt;

    pub fn serialize<S>(value: &f64, serializer: S) -> Result<S::Ok, S::Error>
    where
        S: Serializer,
    {
        if value.is_finite() {
            serializer.serialize_f64(*value)
        } else if value.is_nan() {
            serializer.serialize_str("NaN")
        } else if value.is_sign_positive() {
            serializer.serialize_str("Infinity")
        } else {
            serializer.serialize_str("-Infinity")
        }
    }

    pub fn deserialize<'de, D>(deserializer: D) -> Result<f64, D::Error>
    where
        D: Deserializer<'de>,
    {
        struct FloatVisitor;

        impl<'de> Visitor<'de> for FloatVisitor {
            type Value = f64;

            fn expecting(&self, f: &mut fmt::Formatter<'_>) -> fmt::Result {
                f.write_str("a number or a non-finite float marker")
            }

            fn visit_f64<E>(self, value: f64) -> Result<Self::Value, E> {
                Ok(value)
            }

            fn visit_i64<E>(self, value: i64) -> Result<Self::Value, E> {
                Ok(value as f64)
            }

            fn visit_u64<E>(self, value: u64) -> Result<Self::Value, E> {
                Ok(value as f64)
            }

            fn visit_str<E>(self, value: &str) -> Result<Self::Value, E>
            where
                E: Error,
            {
                match value {
                    "NaN" => Ok(f64::NAN),
                    "Infinity" => Ok(f64::INFINITY),
                    "-Infinity" => Ok(f64::NEG_INFINITY),
                    _ => Err(E::custom(format!("unknown float marker {value}"))),
                }
            }
        }

        deserializer.deserialize_any(FloatVisitor)
    }
}

fn neg_one() -> i32 {
    -1
}

impl LevelSnap {
    fn empty(level: i32) -> Self {
        Self {
            level,
            unit_idx: None,
            unit_dir: 0,
            unit_x1: -1,
            unit_x2: -1,
            unit_open: 0.0,
            unit_high: 0.0,
            unit_low: 0.0,
            unit_close: 0.0,
            unit_volume: 0.0,
            merge_inner_seq: 0,
            merge_count: 1,
            combine_high: 0.0,
            combine_low: 0.0,
            combine_fx: "UNKNOWN".to_string(),
            combine_x1: -1,
            merge_box_seq: -1,
            seed_confirmed: false,
            seed_box_seq: -1,
            seed_box_x1: -1,
            seed_box_x2: -1,
            seed_box_high: f64::NAN,
            seed_box_low: f64::NAN,
            seed_fx: "UNKNOWN".to_string(),
            draw_a_x: -1,
            draw_b_x: -1,
            draw_c_x: -1,
            first_fx_state: "UNKNOWN".to_string(),
            seed_leave_dir: 0,
        }
    }
}

/// 每层全量输出
#[derive(Debug, Clone, Serialize, Deserialize, PartialEq)]
pub struct LevelBundleOut {
    pub level: i32,
    pub confirms: Vec<LevelConfirm>,
    pub segments: Vec<LevelSegment>,
    pub unit_bars: Vec<LevelUnitBar>,
    /// 本层输入单元（K(n-1)；n=1 时为 K0）的包含合并线框
    pub combine_frames: Vec<KlineCombineFrame>,
    /// 本层中枢框（全层同构；种子=≥3 连续互叠）
    #[serde(default)]
    pub zs_frames: Vec<ZSFrame>,
    /// 本层一买（当前枢在上个枢下方触发；与中枢同层同号）
    #[serde(default)]
    pub buy1_frames: Vec<crate::buy1::Buy1Frame>,
    /// 本层一卖（一买镜像：当前枢在上个枢上方；与中枢同层同号）
    #[serde(default)]
    pub sell1_frames: Vec<crate::buy1::Sell1Frame>,
    /// 本层二买（与一类同框；等高/更高低；与中枢同层同号）
    #[serde(default)]
    pub buy2_frames: Vec<crate::buy2::Buy2Frame>,
    /// 本层二卖（二买镜像；与中枢同层同号）
    #[serde(default)]
    pub sell2_frames: Vec<crate::buy2::Sell2Frame>,
    /// 本层三类+买（链升类；与中枢同层同号）
    #[serde(default)]
    pub buy_n_frames: Vec<crate::buy_n::BuyNFrame>,
    /// 本层三类+卖（买镜像）
    #[serde(default)]
    pub sell_n_frames: Vec<crate::buy_n::SellNFrame>,
    /// 本层 BSP 在线评判（独立于原 BSP 帧；Pending/Correct/Wrong）
    #[serde(default)]
    pub bs_verdict_frames: Vec<crate::bs_eval::BsVerdictFrame>,
    /// 首 N 段方向：0 未定
    pub first_dir: i32,
    pub first_dir_x: i32,
    /// 末步进行中 N 段K线（锚点极点 → 末K；尚未冻结）。
    /// 首确认前为预锚动态单元（idx=0，只读投影，不进 unit_bars）；
    /// 关闭 early_dynamic_unit 时首确认前为 None。
    #[serde(default)]
    pub active_unit: Option<LevelUnitBar>,
    /// 首段策略：seed=种子框未确认 / retained=已有锚点成段（JSON 兼容，不再有 trial 三态）
    #[serde(default = "default_policy_seed")]
    pub segment_policy: String,
    /// 已废弃：种子框由 snapshot.seed_box 展示，恒为 None（JSON 兼容）
    #[serde(default)]
    pub pending_unit: Option<LevelUnitBar>,
}

/// 兼容默认：种子框未确认
fn default_policy_seed() -> String {
    "seed".to_string()
}

/// K线合并逐步快照（兼容 merge_* / combine_* 字段）
#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct BarCombineSnap {
    pub inner_seq: i32,
    pub count: i32,
    pub high: f64,
    pub low: f64,
    pub fx: String,
    /// 当步所在 K0 合并框序号（0 起；-1=未成框）
    pub group_seq: i32,
}

/// K1连线逐K兼容行
#[derive(Debug, Clone, Copy, Default, Serialize, Deserialize)]
pub struct BarSegRow {
    pub building_dir: i32,
    pub first_dir: i32,
    pub confirm: i32,
}

/// 流水线结果
/// `bar_*` 用 Arc 共享：snapshot 不再全量 clone；append 在唯一引用时 `make_mut` 只 push。
#[derive(Debug, Clone)]
pub struct PipelineResult {
    pub levels: Vec<LevelBundleOut>,
    /// 每根K × 每层快照
    pub bar_level_snaps: Arc<Vec<Vec<LevelSnap>>>,
    /// 每根K的K线合并快照
    pub bar_k_snaps: Arc<Vec<BarCombineSnap>>,
    /// 每根K的2段兼容行（building/first/confirm）
    pub bar_seg_rows: Arc<Vec<BarSegRow>>,
    /// 每根K：中枢盖住 + 一类BS discovery（逐K当下冻结）
    pub bar_struct_hits: Arc<Vec<(Vec<BarZsHit>, Vec<BarBs1Hit>)>>,
}

/// 分型极点 1 分钟 K：TOP 取 high 极大首K，BOTTOM 取 low 极小首K
fn fx_pole_x(bars: &[KlineBar], x1: i32, x2: i32, fx: FxKind) -> i32 {
    let a = x1.max(0) as usize;
    let b = (x2.max(0) as usize).min(bars.len().saturating_sub(1));
    if bars.is_empty() || a > b {
        return x1.max(0);
    }
    match fx {
        FxKind::Top => {
            let mut peak = f64::NEG_INFINITY;
            for j in a..=b {
                peak = peak.max(bars[j].high);
            }
            for j in a..=b {
                if (bars[j].high - peak).abs() < 1e-12 {
                    return j as i32;
                }
            }
            a as i32
        }
        FxKind::Bottom => {
            let mut trough = f64::INFINITY;
            for j in a..=b {
                trough = trough.min(bars[j].low);
            }
            for j in a..=b {
                if (bars[j].low - trough).abs() < 1e-12 {
                    return j as i32;
                }
            }
            a as i32
        }
        FxKind::Unknown => a as i32,
    }
}

/// Kn 段开盘价（全层同构）：上升取起点底分型最低价，下降取起点顶分型最高价
/// （与连线 begin_price 同口径；禁止用极点 K 的 open/low 冒充）
fn kn_segment_open(dir: i32, begin_fx_high: f64, begin_fx_low: f64) -> f64 {
    if dir > 0 {
        begin_fx_low
    } else {
        begin_fx_high
    }
}

/// 段身 H/L/C/V：从起点极点**下一根**到终点（不含极点 K，避免顶分型那根的低价污染下降段等）
fn range_body_hlcv(bars: &[KlineBar], begin_pole: i32, end_x: i32) -> (f64, f64, f64, f64) {
    if bars.is_empty() {
        return (f64::NEG_INFINITY, f64::INFINITY, 0.0, 0.0);
    }
    let start = (begin_pole.max(0) as usize).saturating_add(1);
    let end = (end_x.max(0) as usize).min(bars.len() - 1);
    if start > end || start >= bars.len() {
        return (f64::NEG_INFINITY, f64::INFINITY, 0.0, 0.0);
    }
    let mut hi = f64::NEG_INFINITY;
    let mut lo = f64::INFINITY;
    let mut vol = 0.0;
    for x in start..=end {
        hi = hi.max(bars[x].high);
        lo = lo.min(bars[x].low);
        vol += bars[x].volume;
    }
    (hi, lo, bars[end].close, vol)
}

/// Kn 进行中动态单元 OHLCV（全层同构 · 2026-12-26 A1 用户确认）：
/// 无上下影线 + 与前一根共享同侧极值：
/// - dir > 0（底后上行）：open=low=起点极点价（若与前一根不共享则贴齐 prev.low），high=close=max(open, 段身最高)；
/// - dir < 0（顶后下行）：open=high=起点极点价（若与前一根不共享则贴齐 prev.high），low=close=min(open, 段身最低)。
fn kn_unit_ohlcv(
    bars: &[KlineBar],
    dir: i32,
    begin_pole: i32,
    end_x: i32,
    begin_fx_high: f64,
    begin_fx_low: f64,
    prev: Option<&LevelUnitBar>,
) -> (f64, f64, f64, f64, f64) {
    let mut open = kn_segment_open(dir, begin_fx_high, begin_fx_low);
    if let Some(p) = prev {
        const EPS: f64 = 1e-9;
        if (p.high - open).abs() > EPS && (p.low - open).abs() > EPS {
            open = if dir >= 0 { p.low } else { p.high };
        }
    }
    let begin_i = (begin_pole.max(0) as usize).min(bars.len().saturating_sub(1));
    let (bh, bl, _body_close, body_vol) = range_body_hlcv(bars, begin_pole, end_x);
    let begin_vol = bars.get(begin_i).map(|b| b.volume).unwrap_or(0.0);
    if !bh.is_finite() {
        // 尚无段身（仍停在极点当根）：OHLC 退化为开盘价（无影线）
        return (open, open, open, open, begin_vol);
    }
    let (high, low, close) = if dir >= 0 {
        let hi = bh.max(open);
        (hi, open, hi)
    } else {
        let lo = bl.min(open);
        (open, lo, lo)
    };
    (open, high, low, close, begin_vol + body_vol)
}

/// Kn 相邻已确认单元同侧极值衔接（全层同构 · 2026-12-26 方案 A 用户确认）：
/// 保留 00b71d8b（不产出零跨度单元）；若新段与上一单元既不共享 high 也不共享 low，
/// 保持终点 close 不变，只贴齐起点 open 到上一单元同侧极值：
/// - close > prev.high：只能贴 prev.low（共享 low）；
/// - close < prev.low：只能贴 prev.high（共享 high）；
/// - close 落在 [prev.low, prev.high] 内：保持原 dir（向上贴 prev.low，向下贴 prev.high）。
/// 返回 (dir, open, high, low, close, snapped)。
fn kn_align_same_side_open(
    prev: &LevelUnitBar,
    dir: i32,
    open: f64,
    close: f64,
) -> (i32, f64, f64, f64, f64, bool) {
    const EPS: f64 = 1e-9;
    let high = open.max(close);
    let low = open.min(close);
    if (prev.high - high).abs() <= EPS || (prev.low - low).abs() <= EPS {
        return (dir, open, high, low, close, false);
    }
    let new_open = if close > prev.high + EPS {
        prev.low
    } else if close < prev.low - EPS {
        prev.high
    } else if dir >= 0 {
        prev.low
    } else {
        prev.high
    };
    let new_high = new_open.max(close);
    let new_low = new_open.min(close);
    let new_dir = if close > new_open {
        1
    } else if close < new_open {
        -1
    } else if dir >= 0 {
        1
    } else {
        -1
    };
    (new_dir, new_open, new_high, new_low, close, true)
}

/// Kn 已确认单元 OHLCV（全层同构 · 2026-12-25 路线 A 用户确认）：
/// 开盘 = 起点极点价、收盘 = 终点极点价、高/低 = 起终点价包络（max/min），不扫区间真实极值。
/// 相邻两段共享同一极点价 → 相邻 K 线必有一端（H 或 L）相等。
/// 仅用于已确认段（Action::First / Pair 与 snapshot 的刚冻结段）；idx≥1 的进行中动态尾段
/// （active_unit_now）仍走 [kn_unit_ohlcv]；Kn>0 的首根 idx=0（含预锚动态首根与首框合成
/// [head_composite]）按 2026-12-25 无影线包络口径：高/低仍取框内真实极值，开/收取两端真实极值。
fn kn_confirmed_unit_ohlcv(
    bars: &[KlineBar],
    dir: i32,
    begin_pole: i32,
    end_x: i32,
    begin_fx_high: f64,
    begin_fx_low: f64,
    end_fx_high: f64,
    end_fx_low: f64,
) -> (f64, f64, f64, f64, f64) {
    let open = kn_segment_open(dir, begin_fx_high, begin_fx_low);
    let close = if dir > 0 { end_fx_high } else { end_fx_low };
    let high = open.max(close);
    let low = open.min(close);
    let begin_i = (begin_pole.max(0) as usize).min(bars.len().saturating_sub(1));
    let (bh, _bl, _body_close, body_vol) = range_body_hlcv(bars, begin_pole, end_x);
    let begin_vol = bars.get(begin_i).map(|b| b.volume).unwrap_or(0.0);
    let volume = if bh.is_finite() {
        begin_vol + body_vol
    } else {
        begin_vol
    };
    (open, high, low, close, volume)
}

/// 预锚动态单元 OHLCV（全层同构 · 2026-12-25 首根 idx=0 无影线包络口径）：
/// 区间 [begin_pole, end_x] 内 high 取最高 high，low 取最低 low（真实极值，不套高高/低低框沿）；
/// 开/收取两端真实极值：dir>0 → open=low、close=high；dir<0 镜像 → 无上下影线。
/// 确认后由 on_confirm(First) 的 kn_unit_ohlcv 接管。
fn pre_anchor_unit_ohlcv(
    bars: &[KlineBar],
    dir: i32,
    begin_pole: i32,
    end_x: i32,
    begin_fx_high: f64,
    begin_fx_low: f64,
) -> (f64, f64, f64, f64, f64) {
    let fallback = kn_segment_open(dir, begin_fx_high, begin_fx_low);
    let start = (begin_pole.max(0) as usize).min(bars.len().saturating_sub(1));
    let end = (end_x.max(0) as usize).min(bars.len().saturating_sub(1));
    if bars.is_empty() || start > end {
        return (fallback, fallback, fallback, fallback, 0.0);
    }
    let mut hi = f64::NEG_INFINITY;
    let mut lo = f64::INFINITY;
    let mut vol = 0.0;
    for b in &bars[start..=end] {
        hi = hi.max(b.high);
        lo = lo.min(b.low);
        vol += b.volume;
    }
    if !hi.is_finite() || !lo.is_finite() {
        return (fallback, fallback, fallback, fallback, vol);
    }
    let (open, close) = if dir > 0 { (lo, hi) } else { (hi, lo) };
    (open, hi, lo, close, vol)
}

/// 首分型前「按真实最高/最低谁先出现」定方向（同根兜底阳线 dir=1）。
fn pre_first_extreme_order_dir(bars: &[KlineBar], x1: i32, x2: i32) -> i32 {
    if bars.is_empty() || x2 < x1 {
        return 1;
    }
    let a = (x1.max(0) as usize).min(bars.len() - 1);
    let b = (x2.max(0) as usize).min(bars.len() - 1);
    if a > b {
        return 1;
    }
    let mut hi = f64::NEG_INFINITY;
    let mut lo = f64::INFINITY;
    for bar in &bars[a..=b] {
        hi = hi.max(bar.high);
        lo = lo.min(bar.low);
    }
    let mut first_hi = None;
    let mut first_lo = None;
    for (i, bar) in bars[a..=b].iter().enumerate() {
        if first_hi.is_none() && (bar.high - hi).abs() < 1e-9 {
            first_hi = Some(i);
        }
        if first_lo.is_none() && (bar.low - lo).abs() < 1e-9 {
            first_lo = Some(i);
        }
    }
    match (first_hi, first_lo) {
        (Some(h), Some(l)) if h < l => -1,
        _ => 1,
    }
}

fn make_unit_bar(
    bars: &[KlineBar],
    idx: i64,
    dir: i32,
    x1: i32,
    x2: i32,
    confirm_x: i32,
    begin_fx_high: f64,
    begin_fx_low: f64,
    end_fx_high: f64,
    end_fx_low: f64,
) -> LevelUnitBar {
    let (open, high, low, close, volume) = kn_confirmed_unit_ohlcv(
        bars,
        dir,
        x1,
        x2,
        begin_fx_high,
        begin_fx_low,
        end_fx_high,
        end_fx_low,
    );
    LevelUnitBar {
        idx,
        dir,
        x1,
        x2,
        open,
        high,
        low,
        close,
        volume,
        confirm_x,
    }
}

/// 最近已用端点分型（锚定配对基准）
#[derive(Debug, Clone, Serialize, Deserialize)]
struct Anchor {
    fx: FxKind,
    confirm_x: i32,
    pole_x: i32,
    fx1: i32,
    fx2: i32,
    high: f64,
    low: f64,
    /// 下一根单元的时间起点（默认 = pole_x；首框多于 1 个单元时 = 首框右端，2026-11-28）。
    /// 连线端点仍用 pole_x（分型真实极值所在根），只有单元的时间/段身起点用它。
    unit_x1: i32,
}

/// 进行中单元区间极值缓存（anchor 极点 → 当步K，增量吸收）
#[derive(Debug, Clone, Serialize, Deserialize)]
struct ProvCache {
    x1: usize,
    last_x: usize,
    high: f64,
    low: f64,
    volume: f64,
}

/// 单层状态（产出 N 段；输入单元为 N-1 段K线，N=1 时输入 1 分钟 K）
#[derive(Clone, Serialize, Deserialize)]
struct LevelState {
    level: i32,
    validity_check: bool,
    /// 截断监察开关
    truncation_check: bool,
    /// 层级早生成动态单元开关（从 PipelineOptions 拷入）
    early_dynamic_unit: bool,
    /// 本层首个永久输入单元的方向（0=未知；结构层>=1 由 propagate 记录）
    first_input_dir: i32,
    engine: CombineEngine,
    /// 种子框首段状态：0=未, 1=A→B已发射, 2=B→C已发射
    seed_phase: u8,
    /// 种子框方向（首个真实分型反向推断）
    seed_fx: FxKind,
    /// 画线端点 A/B/C 的 1 分钟 K 索引（-1=未就绪）
    seed_a_x: i32,
    seed_b_x: i32,
    seed_c_x: i32,
    seed_confirmed: bool,
    confirms: Vec<LevelConfirm>,
    /// 冻结去重 key=(中组首单元uid, 是否顶)：组吸收扩展只改末端，首单元唯一标识组；
    /// 同组分型方向不可翻转（Up组只升不可能转BOTTOM），故一组至多冻结一次
    frozen: HashSet<(i64, bool)>,
    anchor: Option<Anchor>,
    segments: Vec<LevelSegment>,
    unit_bars: Vec<LevelUnitBar>,
    first_dir: i32,
    first_dir_x: i32,
    building_dir: i32,
    prov: Option<ProvCache>,
    /// 当步确认柱值（快照用；同步多确认保留最后）
    confirm_val_this_bar: i32,
    /// 当步刚冻结种子框首段 A→B，快照优先展示该段
    freshly_first_seg: bool,
    /// 最近一次底分型确认中组最低价（含同向丢弃/校验失败的；上升截断破坏参照价）
    last_bottom_low: Option<f64>,
    /// 最近一次顶分型确认中组最高价（含同向丢弃/校验失败的；下降截断破坏参照价）
    last_top_high: Option<f64>,
    /// 原生缠论中枢（ZS）配置（从 opt 拷贝；增量引擎初始化用）
    zs_config: ZSConfig,
    /// 增量中枢引擎（逐段 feed，对齐动态 Kn 的 CombineEngine 模式）
    zs_inc: ZSIncEngine,
    /// 一类买点 x 冻结：seg_idx → 首次 discovery x（不随 active 右端漂移）
    frozen_buy1_x: HashMap<i64, i32>,
    /// 一类卖点 x 冻结
    frozen_sell1_x: HashMap<i64, i32>,
    /// 二类买/卖 x 冻结
    frozen_buy2_x: HashMap<i64, i32>,
    frozen_sell2_x: HashMap<i64, i32>,
    /// 本层 BSP verdict 终态冻结（跨步；不回写 BSP）
    verdict_store: HashMap<String, crate::bs_eval::BsVerdictFrame>,
    /// 本层已喂入的永久输入单元（首框合成取开/收用；2026-11-28）
    inputs: Vec<LevelUnitBar>,
    /// 在线命中缓存：已冻结段的中枢流（与 segments 同步）
    #[serde(skip)]
    hit_stream: Option<crate::zs::ZsStream>,
    /// 在线命中缓存：冻结段 + 当步 active 伪段连续缓冲
    #[serde(skip)]
    hit_segs: Vec<LevelSegment>,
    /// hit_segs 中已冻结段个数（其后可选 1 个 active 伪段）
    #[serde(skip)]
    hit_buf_confirmed: usize,
}

/// 有效性校验：顶极值 > 底极值（最低限度，可配置关闭）
fn validity_ok(anchor: &Anchor, fx: FxKind, ev_high: f64, ev_low: f64) -> bool {
    match (anchor.fx, fx) {
        (FxKind::Bottom, FxKind::Top) => ev_high > anchor.low,
        (FxKind::Top, FxKind::Bottom) => ev_low < anchor.high,
        _ => false,
    }
}

impl LevelState {
    fn new(level: i32, opt: &PipelineOptions) -> Self {
        let mut engine = CombineEngine::new();
        engine.pre_first_mode = if opt.pre_first_high_high {
            PreFirstMergeMode::HighHigh
        } else {
            PreFirstMergeMode::LowLow
        };
        // 2026-12-17 用户明确：分型对比统一基于合并框边界（高高/低低并框后的框沿），
        // 全程不使用真包络；经典档与层级早生成档同一比较口径。
        Self {
            level,
            validity_check: opt.validity_check,
            truncation_check: opt.truncation_check,
            early_dynamic_unit: opt.early_dynamic_unit,
            first_input_dir: 0,
            zs_config: opt.zs_config,
            zs_inc: ZSIncEngine::new(level, opt.zs_config),
            engine,
            seed_phase: 0,
            seed_fx: FxKind::Unknown,
            seed_a_x: -1,
            seed_b_x: -1,
            seed_c_x: -1,
            seed_confirmed: false,
            confirms: Vec::new(),
            frozen: HashSet::new(),
            anchor: None,
            segments: Vec::new(),
            unit_bars: Vec::new(),
            first_dir: 0,
            first_dir_x: -1,
            building_dir: 0,
            prov: None,
            confirm_val_this_bar: 0,
            freshly_first_seg: false,
            last_bottom_low: None,
            last_top_high: None,
            frozen_buy1_x: HashMap::new(),
            frozen_sell1_x: HashMap::new(),
            frozen_buy2_x: HashMap::new(),
            frozen_sell2_x: HashMap::new(),
            verdict_store: HashMap::new(),
            inputs: Vec::new(),
            hit_stream: None,
            hit_segs: Vec::new(),
            hit_buf_confirmed: 0,
        }
    }

    /// 本层合并框 idx=0 合成一根（2026-11-28/2026-12-26 用户确认 · 全层同构）：
    /// - 价位（高/低/量/无影线开收）始终扫描完整 [price_x1..price_x2]（即 [hx1..hx2]）；
    /// - 时间跨度由 [span_x1..span_x2] 指定（未盖章动态态为 [hx1..hx2]；已盖章且 tpole > hx1 时右沿调节到 tpole）。
    fn head_composite(
        &self,
        bars: &[KlineBar],
        hx1: i32,
        hx2: i32,
        dir: i32,
        confirm_x: i32,
    ) -> Option<LevelUnitBar> {
        self.head_composite_with_span(bars, hx1, hx2, hx1, hx2, dir, confirm_x)
    }

    fn head_composite_with_span(
        &self,
        bars: &[KlineBar],
        price_x1: i32,
        price_x2: i32,
        span_x1: i32,
        span_x2: i32,
        dir: i32,
        confirm_x: i32,
    ) -> Option<LevelUnitBar> {
        if bars.is_empty() {
            return None;
        }
        let a = (price_x1.max(0) as usize).min(bars.len() - 1);
        let b = (price_x2.max(0) as usize).min(bars.len() - 1);
        if a > b {
            return None;
        }
        let mut hi = f64::NEG_INFINITY;
        let mut lo = f64::INFINITY;
        let mut vol = 0.0;
        for x in &bars[a..=b] {
            hi = hi.max(x.high);
            lo = lo.min(x.low);
            vol += x.volume;
        }
        if !hi.is_finite() || !lo.is_finite() {
            return None;
        }
        let (open, close) = if dir > 0 { (lo, hi) } else { (hi, lo) };
        Some(LevelUnitBar {
            idx: 0,
            dir,
            x1: span_x1,
            x2: span_x2,
            open,
            high: hi,
            low: lo,
            close,
            volume: vol,
            confirm_x,
        })
    }

    /// 预锚动态单元：本层尚无锚点/确认段时，首个自然段的演化中形态。
    /// `bar_x` = 当步 K0 序号（禁止用 `bars.len()-1`，run_pipeline 传入的是全量切片）。
    /// `pending_input` = 下层尚未永久喂入的进行中动态单元（只读探测出生门槛，不写 unit_bars / anchor / engine）。
    fn pre_anchor_unit(
        &self,
        bars: &[KlineBar],
        bar_x: i32,
        pending_input: Option<&MergeUnit>,
    ) -> Option<LevelUnitBar> {
        if !self.early_dynamic_unit || self.anchor.is_some() || !self.segments.is_empty() {
            return None;
        }
        let g0 = self.engine.groups().first()?;
        // 出生门槛（2026-12-26 用户确认 · 全层同构）：
        // 计入下层进行中动态单元 pending_input（如 300418 K0 idx=13：K1 确认 1 根 + 动态 1 根 = 2）。
        let effective_count = g0.unit_count + if pending_input.is_some() { 1 } else { 0 };
        if effective_count <= 1 && g0.fx == FxKind::Unknown {
            return None;
        }
        let end_x = bar_x.min(bars.len().checked_sub(1)? as i32);
        if end_x < 0 {
            return None;
        }
        let span_end = match pending_input {
            Some(p) => p.x2.max(g0.x2).min(end_x),
            None => g0.x2,
        };
        // 方向：结构层>=1 用首个输入单元方向；结构层 0 用种子离开方向/首根K兜底。
        // 注意 engine.rs 首组 dir 固定写 MergeDir::Up 占位，不能当方向用。
        let dir = if self.first_input_dir != 0 {
            if self.first_input_dir > 0 { 1 } else { -1 }
        } else {
            let leave = self
                .engine
                .groups()
                .last()
                .map(|last| seed_leave_dir(g0.high, g0.low, last.high, last.low))
                .unwrap_or(0);
            if leave != 0 {
                leave
            } else {
                let b = &bars[g0.x1.clamp(0, end_x) as usize];
                if b.close >= b.open { 1 } else { -1 }
            }
        };
        // 合并框 idx=0 多于 1 个单元（含下层动态单元）、未盖章：上一层单元 idx=0 = 首框合成，动态。
        // 2026-12-25 首根 idx=0 无影线口径：首分型前方向按真实最高/最低谁先出现定（同根兜底阳线）。
        if self.early_dynamic_unit && g0.fx == FxKind::Unknown && effective_count > 1 {
            let dir = pre_first_extreme_order_dir(bars, g0.x1, span_end);
            return self.head_composite(bars, g0.x1, span_end, dir, end_x);
        }
        let seed_fx = if dir > 0 { FxKind::Bottom } else { FxKind::Top };
        let begin_pole = fx_pole_x(bars, g0.x1, g0.x2, seed_fx);
        if begin_pole < 0 || begin_pole > end_x {
            return None;
        }
        let (open, high, low, close, volume) = pre_anchor_unit_ohlcv(
            bars,
            dir,
            g0.x1,
            end_x,
            bars[begin_pole.max(0) as usize].high,
            bars[begin_pole.max(0) as usize].low,
        );
        Some(LevelUnitBar {
            idx: 0,
            dir,
            x1: begin_pole,
            x2: end_x,
            open,
            high,
            low,
            close,
            volume,
            confirm_x: end_x,
        })
    }

    /// 进行中单元（与 export 同口径），供中枢/BS 当下计算。
    fn active_unit_now(&self, bars: &[KlineBar], bar_x: i32) -> Option<LevelUnitBar> {
        match (&self.anchor, &self.prov) {
            (Some(a), Some(c)) if c.last_x < bars.len() => {
                let dir = if a.fx == FxKind::Bottom { 1 } else { -1 };
                let (open, high, low, close, volume) = kn_unit_ohlcv(
                    bars,
                    dir,
                    a.unit_x1,
                    c.last_x as i32,
                    a.high,
                    a.low,
                    self.unit_bars.last(),
                );
                Some(LevelUnitBar {
                    idx: self.segments.len() as i64,
                    dir,
                    x1: c.x1 as i32,
                    x2: c.last_x as i32,
                    open,
                    high,
                    low,
                    close,
                    volume,
                    confirm_x: c.last_x as i32,
                })
            }
            _ => self.pre_anchor_unit(bars, bar_x, None),
        }
    }

    /// 当步中枢/一类BS 命中 + 更新 x 冻结表（逐K当下，禁止未来回写旧 x）。
    fn collect_struct_hits(
        &mut self,
        bars: &[KlineBar],
        bar_x: i32,
    ) -> (Vec<BarZsHit>, Vec<BarBs1Hit>) {
        let active_unit = self.active_unit_now(bars, bar_x);
        let n_confirmed = self.segments.len();
        let display_zs_level = self.level + 1;
        let active_idx = active_unit.as_ref().map(|u| u.idx);

        // 冻结段 + 当步 active 的连续缓冲：只追加新冻段、替换尾部 active，不整表 clone。
        if self.hit_buf_confirmed > n_confirmed {
            self.hit_segs.clear();
            self.hit_buf_confirmed = 0;
        }
        if self.hit_segs.len() > self.hit_buf_confirmed {
            self.hit_segs.truncate(self.hit_buf_confirmed);
        }
        if self.hit_buf_confirmed < n_confirmed {
            self.hit_segs
                .extend_from_slice(&self.segments[self.hit_buf_confirmed..]);
            self.hit_buf_confirmed = n_confirmed;
        }
        if let Some(u) = active_unit.as_ref() {
            self.hit_segs.push(crate::zs::unit_to_segment(u));
        }

        // 已确认段中枢流与 segments 同步（通常一次同步；新增多段/恢复后自动重建）。
        let stream_wrong_len = self
            .hit_stream
            .as_ref()
            .map(|s| s.len() != n_confirmed)
            .unwrap_or(true);
        if stream_wrong_len {
            if let Some(st) = self.hit_stream.as_mut() {
                st.sync(&self.segments);
                if st.len() != n_confirmed {
                    st.rebuild(&self.segments);
                }
            } else {
                let mut st = crate::zs::ZsStream::new(display_zs_level, self.zs_config);
                st.rebuild(&self.segments);
                self.hit_stream = Some(st);
            }
        }
        let stream_tick = self
            .hit_stream
            .as_ref()
            .map(|s| s.tick())
            .unwrap_or(0.01);
        let mut tick = stream_tick;
        if let Some(u) = active_unit.as_ref() {
            let d = (u.high - u.low).abs();
            if d > 1e-12 && d < tick {
                tick = d;
            }
        }
        // active 使全表最小 tick 变小：退回全量路径（极少数小振幅数据），保证同构。
        if (tick - stream_tick).abs() > 1e-15 {
            return self.collect_struct_hits_full(bars, bar_x, active_unit.as_ref(), display_zs_level);
        }

        let (tail, base) = {
            let zlist = self
                .hit_stream
                .as_ref()
                .map(|s| s.zs_list())
                .unwrap_or(&[]);
            crate::zs::display_tail_with_active(
                zlist,
                &self.hit_segs,
                n_confirmed,
                display_zs_level,
                &self.zs_config,
                tick,
            )
        };

        let mut buy1 =
            crate::buy1::find_buy1_tail(&tail, &self.hit_segs, display_zs_level, active_idx);
        let mut sell1 =
            crate::buy1::find_sell1_tail(&tail, &self.hit_segs, display_zs_level, active_idx);
        let mut buy2 =
            crate::buy2::find_buy2_tail(&tail, &self.hit_segs, display_zs_level, active_idx);
        let mut sell2 =
            crate::buy2::find_sell2_tail(&tail, &self.hit_segs, display_zs_level, active_idx);
        for f in &mut buy1 {
            f.x = *self.frozen_buy1_x.entry(f.seg_idx).or_insert(f.x);
        }
        for f in &mut sell1 {
            f.x = *self.frozen_sell1_x.entry(f.seg_idx).or_insert(f.x);
        }
        for f in &mut buy2 {
            f.x = *self.frozen_buy2_x.entry(f.seg_idx).or_insert(f.x);
        }
        for f in &mut sell2 {
            f.x = *self.frozen_sell2_x.entry(f.seg_idx).or_insert(f.x);
        }

        let mut zs_hits = Vec::new();
        if let Some(z) = tail.last() {
            if let (Some(&first_mi), Some(&last_mi)) =
                (z.member_segs.first(), z.member_segs.last())
            {
                if let (Some(first), Some(last)) =
                    (self.hit_segs.get(first_mi), self.hit_segs.get(last_mi))
                {
                    let x1 = first.begin_pole_x.min(last.begin_pole_x);
                    let x2 = first.end_pole_x.max(last.end_pole_x);
                    if x1 <= bar_x && bar_x <= x2 {
                        zs_hits.push(BarZsHit {
                            kn: display_zs_level,
                            seq: (base + tail.len() - 1) as i32,
                            high: z.zg,
                            low: z.zd,
                            is_sure: z.is_sure,
                        });
                    }
                }
            }
        }
        let mut bs1_hits = Vec::new();
        for f in &buy1 {
            if f.x == bar_x {
                bs1_hits.push(BarBs1Hit {
                    kn: display_zs_level,
                    side: "B".to_string(),
                    label: f.label.clone(),
                    x: f.x,
                    price: f.price,
                });
            }
        }
        for f in &sell1 {
            if f.x == bar_x {
                bs1_hits.push(BarBs1Hit {
                    kn: display_zs_level,
                    side: "S".to_string(),
                    label: f.label.clone(),
                    x: f.x,
                    price: f.price,
                });
            }
        }
        (zs_hits, bs1_hits)
    }

    /// 全量兜底路径（tick 变化等极少数情况），与旧实现同构。
    fn collect_struct_hits_full(
        &mut self,
        _bars: &[KlineBar],
        bar_x: i32,
        active_unit: Option<&LevelUnitBar>,
        display_zs_level: i32,
    ) -> (Vec<BarZsHit>, Vec<BarBs1Hit>) {
        let n_confirmed = self.segments.len();
        let segs_for_zs =
            crate::zs::segments_with_optional_active(&self.segments, active_unit);
        let zs_list = crate::zs::find_zs_with_confirmed(
            &segs_for_zs,
            display_zs_level,
            &self.zs_config,
            n_confirmed,
        );
        let active_idx = active_unit.map(|u| u.idx);
        let zs_frames =
            crate::zs::zs_frames_from_list(&zs_list, &segs_for_zs, display_zs_level);
        let mut buy1 = crate::buy1::find_buy1_with_active(
            &zs_list,
            &segs_for_zs,
            display_zs_level,
            active_idx,
        );
        let mut sell1 = crate::buy1::find_sell1_with_active(
            &zs_list,
            &segs_for_zs,
            display_zs_level,
            active_idx,
        );
        let mut buy2 = crate::buy2::find_buy2_with_active(
            &zs_list,
            &segs_for_zs,
            display_zs_level,
            active_idx,
        );
        let mut sell2 = crate::buy2::find_sell2_with_active(
            &zs_list,
            &segs_for_zs,
            display_zs_level,
            active_idx,
        );
        for f in &mut buy1 {
            f.x = *self.frozen_buy1_x.entry(f.seg_idx).or_insert(f.x);
        }
        for f in &mut sell1 {
            f.x = *self.frozen_sell1_x.entry(f.seg_idx).or_insert(f.x);
        }
        for f in &mut buy2 {
            f.x = *self.frozen_buy2_x.entry(f.seg_idx).or_insert(f.x);
        }
        for f in &mut sell2 {
            f.x = *self.frozen_sell2_x.entry(f.seg_idx).or_insert(f.x);
        }

        let mut zs_hits = Vec::new();
        for f in &zs_frames {
            if f.x1 <= bar_x && bar_x <= f.x2 {
                zs_hits.push(BarZsHit {
                    kn: f.level,
                    seq: f.seq,
                    high: f.high,
                    low: f.low,
                    is_sure: f.is_sure,
                });
            }
        }
        let mut bs1_hits = Vec::new();
        for f in &buy1 {
            if f.x == bar_x {
                bs1_hits.push(BarBs1Hit {
                    kn: f.level,
                    side: "B".to_string(),
                    label: f.label.clone(),
                    x: f.x,
                    price: f.price,
                });
            }
        }
        for f in &sell1 {
            if f.x == bar_x {
                bs1_hits.push(BarBs1Hit {
                    kn: f.level,
                    side: "S".to_string(),
                    label: f.label.clone(),
                    x: f.x,
                    price: f.price,
                });
            }
        }
        (zs_hits, bs1_hits)
    }

    fn begin_bar(&mut self) {
        self.confirm_val_this_bar = 0;
        self.freshly_first_seg = false;
    }

    /// 当步截断监察参数（Q4口径：按锚点方向分工，首确认前不监控）。
    /// 末组已被探测先行冻结分型时沿用该方向：永久喂入只作物理断开+去重重放，
    /// 禁止锚点翻向后对同一组镜像误触发（同组分型方向不可翻转）。
    fn trunc_guard(&self) -> Option<TruncGuard> {
        if !self.truncation_check {
            return None;
        }
        if let Some(last) = self.engine.last_group() {
            if self.frozen.contains(&(last.first_uid, true)) {
                return self
                    .last_bottom_low
                    .map(|p| TruncGuard { up_leg: true, ref_price: p });
            }
            if self.frozen.contains(&(last.first_uid, false)) {
                return self
                    .last_top_high
                    .map(|p| TruncGuard { up_leg: false, ref_price: p });
            }
        }
        match self.anchor.as_ref()?.fx {
            // 上行阶段（锚点=底分型）：监察上升截断，参照上个底分型中组最低价
            FxKind::Bottom => self
                .last_bottom_low
                .map(|p| TruncGuard { up_leg: true, ref_price: p }),
            // 下行阶段（锚点=顶分型）：监察下降截断，参照上个顶分型中组最高价
            FxKind::Top => self
                .last_top_high
                .map(|p| TruncGuard { up_leg: false, ref_price: p }),
            FxKind::Unknown => None,
        }
    }

    fn set_anchor(&mut self, fx: FxKind, ev_x1: i32, ev_x2: i32, high: f64, low: f64, pole_x: i32, confirm_x: i32) {
        self.anchor = Some(Anchor {
            fx,
            confirm_x,
            pole_x,
            fx1: ev_x1,
            fx2: ev_x2,
            high,
            low,
            unit_x1: pole_x,
        });
        // 锚点变化 → 进行中单元起点变化，缓存重建
        self.prov = None;
    }

    /// 处理一次分型确认（冻结去重）；返回新冻结的 N 段K线（喂上层）
    fn on_confirm(
        &mut self,
        ev: &FxEvent,
        bar_x: i32,
        trigger_uid: i64,
        bars: &[KlineBar],
        _trigger_ub: Option<LevelUnitBar>,

    ) -> Vec<LevelUnitBar> {
        let fx = ev.fx;
        let (ev_x1, ev_x2, ev_high, ev_low) = (ev.x1, ev.x2, ev.high, ev.low);
        if fx == FxKind::Unknown {
            return Vec::new();
        }
        let key = (ev.first_uid, fx == FxKind::Top);
        if !self.frozen.insert(key) {
            return Vec::new();
        }
        // 截断破坏参照价（Q2口径）：最近一次顶/底分型确认中组极值（含未用作端点的），当步冻结
        match fx {
            FxKind::Bottom => self.last_bottom_low = Some(ev_low),
            FxKind::Top => self.last_top_high = Some(ev_high),
            FxKind::Unknown => {}
        }
        let value = fx.confirm_value();
        let pole_x = fx_pole_x(bars, ev_x1, ev_x2, fx);
        if self.first_dir == 0 {
            // 首 N 段方向 = 首确认分型结束的段方向（TOP 结束上段=1）
            self.first_dir = -value;
            self.first_dir_x = bar_x;
        }
        self.building_dir = value;
        self.confirm_val_this_bar = value;

        let mut used = false;
        let mut outs = Vec::new();

        enum Action {
            First,
            Drop,
            Pair,
        }
        let action = match &self.anchor {
            None => Action::First,
            Some(a) if a.fx == fx => Action::Drop, // 同向分型：丢弃，锚点不回写
            Some(a) => {
                if self.validity_check && !validity_ok(a, fx, ev_high, ev_low) {
                    Action::Drop // 校验失败：不用作端点
                } else {
                    Action::Pair
                }
            }
        };

        // 首分型前二元素章盖在本层合并框 idx=0 上（2026-11-27 用户确认 · 全层同构）：
        // 起点与终点会同落在这一只框内（同根 → 四价相同；反向极值在后 → 左右颠倒），
        // 不确认连线 idx=0、不产出单元、不往上传；该分型只作起点锚，等下一枚反向分型正常配对。
        let first_on_head = matches!(action, Action::First)
            && self.early_dynamic_unit
            && self
                .engine
                .groups()
                .first()
                .map(|g0| g0.first_uid == ev.first_uid)
                .unwrap_or(false);

        match action {
            Action::First if first_on_head => {
                used = true;
                let seed_fx = if fx == FxKind::Top {
                    FxKind::Bottom
                } else {
                    FxKind::Top
                };
                self.seed_phase = 1;
                self.seed_fx = seed_fx;
                self.seed_a_x = pole_x;
                self.seed_b_x = pole_x;
                self.seed_confirmed = true;
                let (hx1, hx2, hcount, first_uid) = {
                    let g0 = &self.engine.groups()[0];
                    (g0.x1, g0.x2, g0.unit_count, g0.first_uid)
                };
                let dir = if fx == FxKind::Top { 1 } else { -1 };
                let tpole = fx_pole_x(bars, hx1, hx2, fx);
                // 2026-12-26 用户确认（真正全层同构）：
                // 按父层 Kn 单元本身判定首构建线起点是否落在首合并框第一根父层单元 u0 上
                // （不再用 K0 下标 `tpole == hx1`：K1→K2+ 首根 K1 跨多根 K0，如 300418 K1 idx=0 为 [0..12]）。
                // - K0→K1（self.level == 0 / self.inputs 为空）：退化为 tpole == hx1；
                // - K1→K2+：取 g0.first_uid 对应的输入单元 u0（交界并列取第一个），判 u0.x1 <= tpole <= u0.x2。
                let pole_in_first_unit = if self.level == 0 || self.inputs.is_empty() {
                    tpole == hx1
                } else {
                    match self.inputs.iter().find(|u| u.idx == first_uid) {
                        Some(u0) => tpole >= u0.x1 && tpole <= u0.x2,
                        None => tpole == hx1,
                    }
                };
                let head = if hcount > 1 && !pole_in_first_unit {
                    self.head_composite_with_span(bars, hx1, hx2, hx1, tpole, dir, bar_x)
                } else {
                    None
                };
                if let Some(ub0) = head {
                    let (thi, tlo) = (ub0.high, ub0.low);
                    self.segments.push(LevelSegment {
                        idx: 0,
                        dir,
                        begin_confirm_x: bar_x,
                        end_confirm_x: bar_x,
                        begin_pole_x: hx1,
                        end_pole_x: tpole,
                        open: ub0.open,
                        high: ub0.high,
                        low: ub0.low,
                        close: ub0.close,
                        volume: ub0.volume,
                        begin_fractal_x1: hx1,
                        begin_fractal_x2: hx2,
                        end_fractal_x1: ev_x1,
                        end_fractal_x2: ev_x2,
                        begin_fractal_high: thi,
                        begin_fractal_low: tlo,
                        end_fractal_high: thi,
                        end_fractal_low: tlo,
                        is_bootstrap: false,
                        is_promoted_default: false,
                    });
                    let seg_idx = self.segments.len() - 1;
                    self.zs_inc.on_new_seg(&self.segments, seg_idx);
                    self.unit_bars.push(ub0.clone());
                    outs.push(ub0);
                    // anchor.unit_x1 默认即 tpole（不再覆写为 hx2）
                    self.set_anchor(fx, ev_x1, ev_x2, thi, tlo, tpole, bar_x);
                } else {
                    self.set_anchor(fx, ev_x1, ev_x2, ev_high, ev_low, tpole, bar_x);
                }
            }
            Action::First => {
                used = true;
                // 种子框首段 A→B：A=首合并组(种子框)极值首K，B=首个真实分型极点
                // 口径 A：种子方向=首分型反向；group0 永不吸收第二根
                let g0 = &self.engine.groups()[0];
                let seed_fx = if fx == FxKind::Top {
                    FxKind::Bottom
                } else {
                    FxKind::Top
                };
                let begin_pole = fx_pole_x(bars, g0.x1, g0.x2, seed_fx);
                let dir = if fx == FxKind::Top { 1 } else { -1 };
                let (o, h, l, c, v) = kn_confirmed_unit_ohlcv(
                    bars, dir, begin_pole, pole_x, g0.high, g0.low, ev_high, ev_low,
                );
                self.segments.push(LevelSegment {
                    idx: 0,
                    dir,
                    begin_confirm_x: bar_x,
                    end_confirm_x: bar_x,
                    begin_pole_x: begin_pole,
                    end_pole_x: pole_x,
                    open: o,
                    high: h,
                    low: l,
                    close: c,
                    volume: v,
                    begin_fractal_x1: g0.x1,
                    begin_fractal_x2: g0.x2,
                    end_fractal_x1: ev_x1,
                    end_fractal_x2: ev_x2,
                    begin_fractal_high: g0.high,
                    begin_fractal_low: g0.low,
                    end_fractal_high: ev_high,
                    end_fractal_low: ev_low,
                    is_bootstrap: false,
                    is_promoted_default: false,
                });
                // 增量中枢：新段永久冻结后 feed
                let seg_idx = self.segments.len() - 1;
                self.zs_inc.on_new_seg(&self.segments, seg_idx);
                self.seed_phase = 1;
                self.seed_fx = seed_fx;
                self.seed_a_x = begin_pole;
                self.seed_b_x = pole_x;
                self.seed_confirmed = true;
                self.freshly_first_seg = true;
                let ub = make_unit_bar(
                    bars, 0, dir, begin_pole, pole_x, bar_x, g0.high, g0.low, ev_high, ev_low,
                );
                self.unit_bars.push(ub.clone());
                outs.push(ub);
                self.set_anchor(fx, ev_x1, ev_x2, ev_high, ev_low, pole_x, bar_x);
            }
            Action::Drop => {}
            Action::Pair => {
                used = true;
                let a = self.anchor.clone().expect("Pair 必有锚点");
                // 2026-12-26 方案 1 用户确认（全层同构 · 替代 00b71d8b 跳过段逻辑）：
                // 反向确认极点落在上一单元右沿（pole_x <= a.unit_x1）时，不再跳过该段
                // （否则会吞掉上一层该条连线，导致下一根 K 线跨越两条连线，如 000735 K2 idx=1）。
                // 连线端点 end_pole_x 仍保留真实 pole_x；单元 K 线右端 unit_x2 依次延到
                // 分型框右沿 ev_x2 / 确认步 bar_x（兜底 a.unit_x1 + 1），保证非零跨度且 1:1 成段。
                let unit_x2 = if pole_x > a.unit_x1 {
                    pole_x
                } else if ev_x2 > a.unit_x1 {
                    ev_x2
                } else {
                    bar_x.max(a.unit_x1 + 1)
                };
                let idx = self.segments.len() as i64;
                let raw_dir = if a.fx == FxKind::Bottom { 1 } else { -1 };
                // 开盘=锚点分型极值；包络无影线；若与上一已确认单元不共享同侧极值则贴齐起点价
                let (raw_o, raw_h, raw_l, raw_c, v) = kn_confirmed_unit_ohlcv(
                    bars, raw_dir, a.unit_x1, unit_x2, a.high, a.low, ev_high, ev_low,
                );
                let (dir, o, h, l, c, snapped) = if let Some(prev) = self.unit_bars.last() {
                    kn_align_same_side_open(prev, raw_dir, raw_o, raw_c)
                } else {
                    (raw_dir, raw_o, raw_h, raw_l, raw_c, false)
                };
                let (begin_fx_high, begin_fx_low) = if snapped {
                    if dir >= 0 {
                        (a.high.max(o), o)
                    } else {
                        (o, a.low.min(o))
                    }
                } else {
                    (a.high, a.low)
                };
                self.segments.push(LevelSegment {
                    idx,
                    dir,
                    begin_confirm_x: a.confirm_x,
                    end_confirm_x: bar_x,
                    begin_pole_x: a.pole_x,
                    end_pole_x: pole_x,
                    open: o,
                    high: h,
                    low: l,
                    close: c,
                    volume: v,
                    begin_fractal_x1: a.fx1,
                    begin_fractal_x2: a.fx2,
                    end_fractal_x1: ev_x1,
                    end_fractal_x2: ev_x2,
                    begin_fractal_high: begin_fx_high,
                    begin_fractal_low: begin_fx_low,
                    end_fractal_high: ev_high,
                    end_fractal_low: ev_low,
                    is_bootstrap: false,
                    is_promoted_default: false,
                });
                // 增量中枢：新段永久冻结后 feed
                let seg_idx = self.segments.len() - 1;
                self.zs_inc.on_new_seg(&self.segments, seg_idx);
                let ub = LevelUnitBar {
                    idx,
                    dir,
                    x1: a.unit_x1,
                    x2: unit_x2,
                    open: o,
                    high: h,
                    low: l,
                    close: c,
                    volume: v,
                    confirm_x: bar_x,
                };
                self.unit_bars.push(ub.clone());
                outs.push(ub);
                // 种子框次分型：首个配对即 B→C 的 C 点
                if self.seed_phase == 1 {
                    self.seed_c_x = pole_x;
                    self.seed_phase = 2;
                }
                self.set_anchor(fx, ev_x1, ev_x2, ev_high, ev_low, pole_x, bar_x);
                if unit_x2 != pole_x {
                    if let Some(anchor) = self.anchor.as_mut() {
                        anchor.unit_x1 = unit_x2;
                    }
                }
            }
        }

        self.confirms.push(LevelConfirm {
            x: bar_x,
            fx: fx.as_str().to_string(),
            value,
            fractal_x1: ev_x1,
            fractal_x2: ev_x2,
            fractal_high: ev_high,
            fractal_low: ev_low,
            pole_x,
            trigger_uid,
            used,
            truncated: ev.truncated,
        });
        outs
    }

    /// 进行中 N 段单元（anchor 极点 → 当步K；段身极值不含起点极点 K）
    fn provisional_unit(&mut self, bars: &[KlineBar], bar_i: usize) -> Option<(MergeUnit, f64, f64, f64)> {
        let (pole_x, fx, fx_high, fx_low) = {
            let a = self.anchor.as_ref()?;
            (a.unit_x1, a.fx, a.high, a.low)
        };
        let x1 = pole_x.max(0) as usize;
        if x1 >= bars.len() || bar_i >= bars.len() || bar_i < x1 {
            return None;
        }
        let dir = if fx == FxKind::Bottom { 1 } else { -1 };
        let open = kn_segment_open(dir, fx_high, fx_low);
        let need_rebuild = match &self.prov {
            Some(c) => c.x1 != x1 || c.last_x > bar_i,
            None => true,
        };
        if need_rebuild {
            // 段身从极点下一根起算；尚无段身时高低退化为开盘价
            let (bh, bl, _, body_vol) = range_body_hlcv(bars, x1 as i32, bar_i as i32);
            let begin_vol = bars[x1].volume;
            let (high, low, vol) = if bh.is_finite() {
                (bh.max(open), bl.min(open), begin_vol + body_vol)
            } else {
                (open, open, begin_vol)
            };
            self.prov = Some(ProvCache {
                x1,
                last_x: bar_i,
                high,
                low,
                volume: vol,
            });
        } else if let Some(c) = &mut self.prov {
            for x in (c.last_x + 1)..=bar_i {
                c.high = c.high.max(bars[x].high).max(open);
                c.low = c.low.min(bars[x].low).min(open);
                c.volume += bars[x].volume;
            }
            c.last_x = bar_i;
        }
        let c = self.prov.as_ref().expect("prov 已构建");
        // 2026-12-26 A1：进行中动态单元无上下影线且与上一单元共享同侧极值。
        let mut eff_open = open;
        if let Some(prev) = self.unit_bars.last() {
            const EPS: f64 = 1e-9;
            if (prev.high - eff_open).abs() > EPS && (prev.low - eff_open).abs() > EPS {
                eff_open = if dir >= 0 { prev.low } else { prev.high };
            }
        }
        let (eff_high, eff_low, eff_close) = if dir >= 0 {
            let hi = c.high.max(eff_open);
            (hi, eff_open, hi)
        } else {
            let lo = c.low.min(eff_open);
            (eff_open, lo, lo)
        };
        // uid 对齐"下一个将喂入上层的单元序号"，保证上层 uid 连续
        let unit = MergeUnit {
            uid: self.unit_bars.len() as i64,
            x1: x1 as i32,
            x2: bar_i as i32,
            high: eff_high,
            low: eff_low,
        };
        Some((unit, eff_open, eff_close, c.volume))
    }

    /// 当步十字线快照（active 单元：首段冻结步优先刚冻结段，否则进行中段）
    /// `pending_input`：下层尚未永久喂入的进行中单元（只读探测 JUDGE / 动态种子框；不触发 on_confirm）
    fn snapshot(
        &self,
        bars: &[KlineBar],
        bar_x: i32,
        upper: Option<&CombineEngine>,
        prov: Option<&(MergeUnit, f64, f64, f64)>,
        pending_input: Option<&MergeUnit>,
    ) -> LevelSnap {
        // 种子框首段 A→B 冻结当步：展示刚冻结段而非同步新起进行中段
        if self.freshly_first_seg {
            if let Some(seg) = self.segments.first() {
                let ub = make_unit_bar(
                    bars,
                    seg.idx,
                    seg.dir,
                    seg.begin_pole_x,
                    seg.end_pole_x,
                    seg.end_confirm_x,
                    seg.begin_fractal_high,
                    seg.begin_fractal_low,
                    seg.end_fractal_high,
                    seg.end_fractal_low,
                );
                let merge = upper.and_then(|e| e.snapshot_for(seg.idx));
                let mut snap = LevelSnap::empty(self.level);
                snap.unit_idx = Some(seg.idx);
                snap.unit_dir = seg.dir;
                snap.unit_x1 = ub.x1;
                snap.unit_x2 = ub.x2;
                snap.unit_open = ub.open;
                snap.unit_high = ub.high;
                snap.unit_low = ub.low;
                snap.unit_close = ub.close;
                snap.unit_volume = ub.volume;
                match merge {
                    Some(m) => {
                        snap.merge_inner_seq = m.inner_seq;
                        snap.merge_count = m.group_count;
                        snap.combine_high = m.group_high;
                        snap.combine_low = m.group_low;
                        snap.combine_fx = m.group_fx.as_str().to_string();
                        snap.combine_x1 = m.group_x1;
                    }
                    None => {
                        snap.combine_high = ub.high;
                        snap.combine_low = ub.low;
                        snap.combine_x1 = ub.x1;
                    }
                }
                self.fill_seed_snap(&mut snap, bars, pending_input);
                return snap;
            }
        }
        // 种子框动态展示：尚无锚点、首段未确认前
        if self.anchor.is_none() {
            let mut snap = LevelSnap::empty(self.level);
            // 预锚动态单元：该层首个自然段的演化中形态（不进 unit_bars）
            if let Some(ub) = self.pre_anchor_unit(bars, bar_x, pending_input) {
                snap.unit_idx = Some(ub.idx);
                snap.unit_dir = ub.dir;
                snap.unit_x1 = ub.x1;
                snap.unit_x2 = ub.x2;
                snap.unit_open = ub.open;
                snap.unit_high = ub.high;
                snap.unit_low = ub.low;
                snap.unit_close = ub.close;
                snap.unit_volume = ub.volume;
                snap.merge_inner_seq = 0;
                snap.merge_count = 1;
                snap.combine_high = ub.high;
                snap.combine_low = ub.low;
                snap.combine_x1 = ub.x1;
                snap.merge_box_seq = -1;
            }
            self.fill_seed_snap(&mut snap, bars, pending_input);
            return snap;
        }
        if let (Some(a), Some((unit, open, close, volume))) = (&self.anchor, prov) {
            let dir = if a.fx == FxKind::Bottom { 1 } else { -1 };
            let mut snap = LevelSnap::empty(self.level);
            snap.unit_idx = Some(unit.uid);
            snap.unit_dir = dir;
            snap.unit_x1 = unit.x1;
            snap.unit_x2 = unit.x2;
            snap.unit_open = *open;
            snap.unit_high = unit.high;
            snap.unit_low = unit.low;
            snap.unit_close = *close;
            snap.unit_volume = *volume;
            match upper {
                Some(e) => {
                    // 进行中单元只读探测合并态；截断只对已确认下层永久 feed 生效（all_confirm）
                    let ps = e.probe_guarded(unit, None);
                    snap.merge_inner_seq = ps.inner_seq;
                    snap.merge_count = ps.group_count;
                    snap.combine_high = ps.group_high;
                    snap.combine_low = ps.group_low;
                    snap.combine_fx = ps.group_fx.as_str().to_string();
                    snap.combine_x1 = ps.group_x1;
                    snap.merge_box_seq = ps.group_seq;
                }
                None => {
                    snap.combine_high = unit.high;
                    snap.combine_low = unit.low;
                    snap.combine_x1 = unit.x1;
                }
            }
            self.fill_seed_snap(&mut snap, bars, pending_input);
            return snap;
        }
        let mut snap = LevelSnap::empty(self.level);
        self.fill_seed_snap(&mut snap, bars, pending_input);
        snap
    }

    /// 填充种子框快照（口径 A，全层同构）：确认前可随 pending 动态刷新；JUDGE/CONFIRM 填 A/B/C；
    /// UNKNOWN 且已有 group1 时写 `seed_leave_dir`（开口虚线方向，各层同一套）。
    fn fill_seed_snap(
        &self,
        snap: &mut LevelSnap,
        bars: &[KlineBar],
        pending_input: Option<&MergeUnit>,
    ) {
        // ---- 已确认：几何冻结，端点取缓存；次分型未入库时可 probe 填 C ----
        if self.seed_confirmed {
            if let Some(g0) = self.engine.groups().first() {
                snap.seed_box_seq = 0;
                snap.seed_box_x1 = g0.x1;
                snap.seed_box_x2 = g0.x2;
                snap.seed_box_high = g0.high;
                snap.seed_box_low = g0.low;
            } else {
                snap.seed_box_seq = -1;
            }
            snap.seed_confirmed = true;
            snap.seed_fx = match self.seed_fx {
                FxKind::Top => "TOP".to_string(),
                FxKind::Bottom => "BOTTOM".to_string(),
                FxKind::Unknown => "UNKNOWN".to_string(),
            };
            snap.draw_a_x = self.seed_a_x;
            snap.draw_b_x = self.seed_b_x;
            snap.draw_c_x = self.seed_c_x;
            snap.first_fx_state = "CONFIRM".to_string();
            // 确认后不再画 UNKNOWN 开口；leave_dir 清零（全层同构）
            snap.seed_leave_dir = 0;
            // 次分型尚在判断：probe 下层进行中单元，补 C（不改冻结 A/B）
            if snap.draw_c_x < 0 {
                if let Some(c_x) = self.probe_draw_c(bars, pending_input) {
                    snap.draw_c_x = c_x;
                }
            }
            return;
        }

        snap.seed_confirmed = false;
        snap.first_fx_state = "UNKNOWN".to_string();
        snap.draw_a_x = -1;
        snap.draw_b_x = -1;
        snap.draw_c_x = -1;
        snap.seed_fx = "UNKNOWN".to_string();
        snap.seed_leave_dir = 0;

        if let Some(g0) = self.engine.groups().first() {
            snap.seed_box_seq = 0;
            snap.seed_box_x1 = g0.x1;
            snap.seed_box_x2 = g0.x2;
            snap.seed_box_high = g0.high;
            snap.seed_box_low = g0.low;

            // D2：对照「动态末组」hn,ln 写 leave_dir（全层同构）
            // 动态末组=引擎已有末组；若有下层进行中 pending，则 probe 吸收/成新组后的末组高低
            // （与展示轨动态Kn合并同口径；确认后本函数早退 leave=0，优先级：确认>动态/判断）
            let gs = self.engine.groups();
            if gs.len() >= 2 {
                let gn = gs.last().expect("len>=2");
                let (hn, ln) = match pending_input {
                    Some(u) => {
                        let ps = self.engine.probe(u);
                        (ps.group_high, ps.group_low)
                    }
                    None => (gn.high, gn.low),
                };
                snap.seed_leave_dir = seed_leave_dir(g0.high, g0.low, hn, ln);
            } else if gs.len() == 1 {
                // 仅种子组：下层进行中即动态第二组（尚未永久 feed）
                if let Some(u) = pending_input {
                    snap.seed_leave_dir =
                        seed_leave_dir(g0.high, g0.low, u.high, u.low);
                }
            }

            // JUDGE：只读探测第三单元，中组(group1)分型≠0 且尚未 on_confirm
            if let Some(ev) = self.probe_first_fx(pending_input) {
                let seed_fx = if ev.fx == FxKind::Top {
                    FxKind::Bottom
                } else {
                    FxKind::Top
                };
                snap.seed_fx = match seed_fx {
                    FxKind::Top => "TOP".to_string(),
                    FxKind::Bottom => "BOTTOM".to_string(),
                    FxKind::Unknown => "UNKNOWN".to_string(),
                };
                snap.draw_a_x = fx_pole_x(bars, g0.x1, g0.x2, seed_fx);
                snap.draw_b_x = fx_pole_x(bars, ev.x1, ev.x2, ev.fx);
                snap.first_fx_state = "JUDGE".to_string();
                // JUDGE 让位 ABC 虚线；开口 leave_dir 保留供排查，绘制侧看 first_fx_state
                return;
            }

            // 引擎已有三组且中组已标分型（同 bar 确认前的兜底；通常 on_confirm 已跑）
            if gs.len() >= 3 && gs[1].fx != FxKind::Unknown && self.seed_phase == 0 {
                let mid = &gs[1];
                let seed_fx = if mid.fx == FxKind::Top {
                    FxKind::Bottom
                } else {
                    FxKind::Top
                };
                snap.seed_fx = match seed_fx {
                    FxKind::Top => "TOP".to_string(),
                    FxKind::Bottom => "BOTTOM".to_string(),
                    FxKind::Unknown => "UNKNOWN".to_string(),
                };
                snap.draw_a_x = fx_pole_x(bars, g0.x1, g0.x2, seed_fx);
                snap.draw_b_x = fx_pole_x(bars, mid.x1, mid.x2, mid.fx);
                snap.first_fx_state = "JUDGE".to_string();
            }
            return;
        }

        // 引擎空：下层进行中首单元 → 动态种子框预览（口径 A）；尚无 group1 → leave_dir=0
        if let Some(u) = pending_input {
            snap.seed_box_seq = 0;
            snap.seed_box_x1 = u.x1;
            snap.seed_box_x2 = u.x2;
            snap.seed_box_high = u.high;
            snap.seed_box_low = u.low;
        } else {
            snap.seed_box_seq = -1;
            snap.seed_box_x1 = -1;
            snap.seed_box_x2 = -1;
            snap.seed_box_high = f64::NAN;
            snap.seed_box_low = f64::NAN;
        }
    }

    /// 只读探测首个真实分型（种子未确认时；不写引擎）。
    /// 含：groups==1 时动态 Kn 非 leave 截断 → JUDGE（确认仍只走 feed/on_confirm）。
    fn probe_first_fx(&self, pending_input: Option<&MergeUnit>) -> Option<FxEvent> {
        let u = pending_input?;
        if self.engine.groups().is_empty() {
            return None;
        }
        let ps = self.engine.probe_guarded(u, None);
        let ev = ps.fx_event?;
        if ev.fx == FxKind::Unknown {
            None
        } else {
            Some(ev)
        }
    }

    /// 首段已确认、次分型未入库：probe 下层进行中单元取 C 极点
    fn probe_draw_c(&self, bars: &[KlineBar], pending_input: Option<&MergeUnit>) -> Option<i32> {
        let u = pending_input?;
        if self.seed_phase != 1 {
            return None;
        }
        let a = self.anchor.as_ref()?;
        let ps = self.engine.probe_guarded(u, None);
        let ev = ps.fx_event?;
        if ev.fx == FxKind::Unknown || ev.fx == a.fx {
            return None;
        }
        if self.validity_check && !validity_ok(a, ev.fx, ev.high, ev.low) {
            return None;
        }
        Some(fx_pole_x(bars, ev.x1, ev.x2, ev.fx))
    }

    fn export(&mut self, bars: &[KlineBar]) -> LevelBundleOut {
        // 末步进行中单元：prov 缓存（快照阶段已推进到末K）
        let active_unit =
            self.active_unit_now(bars, bars.len().saturating_sub(1) as i32);
        // 展示轨：冻段 + 进行中 active_unit 喂 find_zs（动态离开不定型，禁未来）
        let n_confirmed = self.segments.len();
        let segs_for_zs =
            crate::zs::segments_with_optional_active(&self.segments, active_unit.as_ref());
        // 帧上 level=显示中枢号(structure+1)，避免与 zs_k0(level=0) 撞号
        let display_zs_level = self.level + 1;
        // 离开才定型：禁「无 active 时强制末枢 is_sure」末态补丁
        let zs_list = crate::zs::find_zs_with_confirmed(
            &segs_for_zs,
            display_zs_level,
            &self.zs_config,
            n_confirmed,
        );
        let active_idx = active_unit.as_ref().map(|u| u.idx);
        let mut buy1_frames = crate::buy1::find_buy1_with_active(
            &zs_list,
            &segs_for_zs,
            display_zs_level,
            active_idx,
        );
        let mut sell1_frames = crate::buy1::find_sell1_with_active(
            &zs_list,
            &segs_for_zs,
            display_zs_level,
            active_idx,
        );
        let mut buy2_frames = crate::buy2::find_buy2_with_active(
            &zs_list,
            &segs_for_zs,
            display_zs_level,
            active_idx,
        );
        let mut sell2_frames = crate::buy2::find_sell2_with_active(
            &zs_list,
            &segs_for_zs,
            display_zs_level,
            active_idx,
        );
        // 会话内钉死 discovery x（与逐步 collect_struct_hits 同表）
        for f in &mut buy1_frames {
            f.x = *self.frozen_buy1_x.entry(f.seg_idx).or_insert(f.x);
        }
        for f in &mut sell1_frames {
            f.x = *self.frozen_sell1_x.entry(f.seg_idx).or_insert(f.x);
        }
        for f in &mut buy2_frames {
            f.x = *self.frozen_buy2_x.entry(f.seg_idx).or_insert(f.x);
        }
        for f in &mut sell2_frames {
            f.x = *self.frozen_sell2_x.entry(f.seg_idx).or_insert(f.x);
        }
        let buy_n_frames = crate::buy_n::find_buy_n_with_active(
            &zs_list,
            &segs_for_zs,
            display_zs_level,
            active_idx,
        );
        let sell_n_frames = crate::buy_n::find_sell_n_with_active(
            &zs_list,
            &segs_for_zs,
            display_zs_level,
            active_idx,
        );
        // 在线 verdict：不改 BSP；asof=已喂入末根；与 K0 同一 judge_frames
        let asof = bars.last().map(|b| b.idx).unwrap_or(-1);
        let bs_verdict_frames = crate::bs_eval::judge_frames(
            asof,
            &zs_list,
            &segs_for_zs,
            &buy1_frames,
            &sell1_frames,
            &buy2_frames,
            &sell2_frames,
            &buy_n_frames,
            &sell_n_frames,
            &mut self.verdict_store,
            active_idx,
        );
        LevelBundleOut {
            level: self.level,
            confirms: self.confirms.clone(),
            segments: self.segments.clone(),
            unit_bars: self.unit_bars.clone(),
            combine_frames: frames_from_engine(&self.engine, bars),
            zs_frames: crate::zs::zs_frames_from_list(&zs_list, &segs_for_zs, display_zs_level),
            buy1_frames,
            sell1_frames,
            buy2_frames,
            sell2_frames,
            buy_n_frames,
            sell_n_frames,
            bs_verdict_frames,
            first_dir: self.first_dir,
            first_dir_x: self.first_dir_x,
            active_unit,
            segment_policy: if self.seed_confirmed {
                "retained".to_string()
            } else {
                "seed".to_string()
            },
            pending_unit: None,
        }
    }
}

/// 合并引擎组 → 合并线框（x 锚定 1 分钟 K）
pub fn frames_from_engine(engine: &CombineEngine, bars: &[KlineBar]) -> Vec<KlineCombineFrame> {
    engine
        .groups()
        .iter()
        .map(|g| KlineCombineFrame {
            x1: g.x1,
            x2: g.x2,
            t1: bars
                .get(g.x1.max(0) as usize)
                .map(|b| b.time_text.clone())
                .unwrap_or_default(),
            t2: bars
                .get(g.x2.max(0) as usize)
                .map(|b| b.time_text.clone())
                .unwrap_or_default(),
            high: g.high,
            low: g.low,
            fx: g.fx.as_str().to_string(),
            count: g.unit_count,
            end_at_left_half: false,
            start_at_right_half: false,
        })
        .collect()
}

/// 永久单元逐层传播：feed → 确认 → 配对产段 → 段K线继续向上（层不足即创建，穷尽 N 段）
fn propagate(
    levels: &mut Vec<LevelState>,
    start_li: usize,
    units: Vec<LevelUnitBar>,
    bar_x: i32,
    bars: &[KlineBar],
    opt: &PipelineOptions,
) {
    let mut queue: VecDeque<(usize, LevelUnitBar)> =
        units.into_iter().map(|u| (start_li, u)).collect();
    while let Some((li, ub)) = queue.pop_front() {
        if li >= opt.max_levels {
            continue;
        }
        // 方案B：结构层号=数组下标（0=K0连线），创建时用 li 而非 li+1
        if li == levels.len() {
            levels.push(LevelState::new(li as i32, opt));
        }
        let mu = MergeUnit {
            uid: ub.idx,
            x1: ub.x1,
            x2: ub.x2,
            high: ub.high,
            low: ub.low,
        };
        levels[li].inputs.push(ub.clone());
        // 本层首个永久输入方向（结构层>=1 的预锚单元方向依据；K0 原始单元 dir=0 不记录）
        if levels[li].engine.groups().is_empty() && ub.dir != 0 {
            levels[li].first_input_dir = ub.dir;
        }
        // 截断监察随喂随判：命中则左框当场分型确认 + 单元强制断开成新组
        let guard = levels[li].trunc_guard();
        if let Some(ev) = levels[li].engine.feed_guarded(&mu, guard.as_ref()) {
            let outs = levels[li].on_confirm(&ev, bar_x, mu.uid, bars, Some(ub));
            for o in outs {
                queue.push_back((li + 1, o));
            }
        }
    }
}

/// 动态单元给上一层合并框 idx=0 盖二元素章即冻结（2026-11-28 用户确认 · 全层同构 · 截断开启口径）：
/// 第 li 层进行中单元（只读探测，不写入引擎）若让第 li+1 层合并框 idx=0 成立顶/底分型，
/// 当步按该分型走 on_confirm(First)——首框多于 1 个单元时上一层单元 idx=0 冻结并继续上传；
/// 之后真实单元喂入时同一分型经 frozen 去重不再重复确认。用户确认：截断开启时该章不会被撤回。
fn dynamic_head_stamp_pass(
    levels: &mut Vec<LevelState>,
    bars: &[KlineBar],
    bar_i: usize,
    opt: &PipelineOptions,
) {
    // 只在截断开启时生效：用户确认的「章不会被撤回」以截断开启为前提（2026-11-28）。
    // 截断关闭时包含吸收可能把后续高点并进动态单元，章有被撤回的可能，故保持「只认已冻结下层单元」。
    if !opt.early_dynamic_unit || !opt.truncation_check {
        return;
    }
    let bar_x = bar_i as i32;
    let mut li = 0;
    while li + 1 < levels.len() {
        let prov = levels[li].provisional_unit(bars, bar_i).map(|(u, _, _, _)| u);
        if let Some(u) = prov {
            let up = &levels[li + 1];
            // 只在上一层只有合并框 idx=0（右组尚未形成）时：动态单元与首框做两元素比较
            // （与引擎 try_pair_fx_before_first 同口径；包含/交叉不判）。引擎种子模式的只读探测不出分型，故此处直接比。
            let ev = if up.anchor.is_none() && up.segments.is_empty() && up.engine.groups().len() == 1 {
                let g0 = &up.engine.groups()[0];
                let fx = if g0.high > u.high && g0.low > u.low {
                    FxKind::Top
                } else if g0.high < u.high && g0.low < u.low {
                    FxKind::Bottom
                } else {
                    FxKind::Unknown
                };
                if fx == FxKind::Unknown {
                    None
                } else {
                    Some(FxEvent {
                        fx,
                        x1: g0.x1,
                        x2: g0.x2,
                        high: g0.high,
                        low: g0.low,
                        first_uid: g0.first_uid,
                        last_uid: g0.last_uid,
                        truncated: false,
                    })
                }
            } else {
                None
            };
            if let Some(ev) = ev {
                let outs = levels[li + 1].on_confirm(&ev, bar_x, u.uid, bars, None);
                if !outs.is_empty() {
                    propagate(levels, li + 2, outs, bar_x, bars, opt);
                }
            }
        }
        li += 1;
    }
}

/// 原生分钟K → 段（每根一段；与 combine::kline_bars_to_segments 同构，避循环依赖）
fn k0_segment_at(bars: &[KlineBar], i: usize) -> LevelSegment {
    let b = &bars[i];
    let dir = if i == 0 {
        1
    } else {
        let p = &bars[i - 1];
        let mid = (b.high + b.low) / 2.0;
        let p_mid = (p.high + p.low) / 2.0;
        if mid >= p_mid { 1 } else { -1 }
    };
    let x = b.idx;
    LevelSegment {
        idx: i as i64,
        dir,
        begin_confirm_x: x,
        end_confirm_x: x,
        begin_pole_x: x,
        end_pole_x: x,
        open: b.open,
        high: b.high,
        low: b.low,
        close: b.close,
        volume: b.volume,
        begin_fractal_x1: x,
        begin_fractal_x2: x,
        end_fractal_x1: x,
        end_fractal_x2: x,
        begin_fractal_high: b.high,
        begin_fractal_low: b.low,
        end_fractal_high: b.high,
        end_fractal_low: b.low,
        is_bootstrap: false,
        is_promoted_default: false,
    }
}

fn k0_bars_to_segments(bars: &[KlineBar]) -> Vec<LevelSegment> {
    (0..bars.len()).map(|i| k0_segment_at(bars, i)).collect()
}

/// K0 在线缓存：逐根段表 + 增量中枢流；重启/恢复后首次 append 自动整段重建。
#[derive(Clone, Default)]
struct K0OnlineCache {
    segs: Vec<LevelSegment>,
    zs: Option<crate::zs::ZsStream>,
    seg_zone: HashMap<i64, usize>,
    seg_known: Vec<i32>,
    seg_known_sorted: bool,
    zs_generation: u64,
}

impl K0OnlineCache {
    fn rebuild_maps(&mut self) {
        self.seg_zone.clear();
        self.seg_known.clear();
        let Some(st) = self.zs.as_ref() else {
            self.seg_known_sorted = true;
            return;
        };
        for (zi, zs) in st.zs_list().iter().enumerate() {
            for &mi in &zs.member_segs {
                if let Some(seg) = self.segs.get(mi) {
                    self.seg_zone.entry(seg.idx).or_insert(zi);
                }
            }
        }
        self.seg_known = self
            .segs
            .iter()
            .map(|s| s.end_confirm_x.max(s.end_pole_x))
            .collect();
        self.seg_known_sorted = self.seg_known.windows(2).all(|w| w[0] <= w[1]);
        self.zs_generation = st.generation();
    }

    fn sync(&mut self, bars: &[KlineBar], zs_cfg: &ZSConfig) {
        if self.segs.len() > bars.len() {
            self.segs.clear();
            self.zs = None;
            self.seg_zone.clear();
            self.seg_known.clear();
            self.zs_generation = 0;
        }
        if self.segs.len() < bars.len() {
            let old_segs_len = self.segs.len();
            for i in old_segs_len..bars.len() {
                self.segs.push(k0_segment_at(bars, i));
            }
            if self.zs.is_none() {
                self.zs = Some(crate::zs::ZsStream::from_segs(&self.segs, 0, *zs_cfg));
            } else if let Some(st) = self.zs.as_mut() {
                st.sync(&self.segs);
            }
            let gen = self.zs.as_ref().map(|s| s.generation()).unwrap_or(0);
            if self.seg_known.len() != old_segs_len || gen != self.zs_generation {
                self.rebuild_maps();
            } else {
                let zi = self
                    .zs
                    .as_ref()
                    .map(|s| s.zs_list().len().saturating_sub(1))
                    .unwrap_or(0);
                for i in old_segs_len..self.segs.len() {
                    let seg = &self.segs[i];
                    self.seg_known
                        .push(seg.end_confirm_x.max(seg.end_pole_x));
                    self.seg_zone.insert(seg.idx, zi);
                }
                self.seg_known_sorted = self.seg_known.windows(2).all(|w| w[0] <= w[1]);
            }
        }
    }
}

/// 在线 K0：末中枢增量中枢流 + 六路尾帧，只更新当步命中与 verdict 仓。
/// 完整 K0 帧表延迟到 snapshot/cache 时一次导出，语义与全量路径一致。
fn collect_k0_struct_hits_fast(
    bars: &[KlineBar],
    bar_x: i32,
    zs_cfg: &ZSConfig,
    frozen_buy1_x: &mut HashMap<i64, i32>,
    frozen_sell1_x: &mut HashMap<i64, i32>,
    verdict_store: &mut HashMap<String, crate::bs_eval::BsVerdictFrame>,
    cache: &mut K0OnlineCache,
) -> (Vec<BarZsHit>, Vec<BarBs1Hit>) {
    if bars.is_empty() || bar_x < 0 {
        return (Vec::new(), Vec::new());
    }
    cache.sync(bars, zs_cfg);
    let segs = &cache.segs;
    let Some(zs_stream) = cache.zs.as_ref() else {
        return (Vec::new(), Vec::new());
    };
    let zs_list = zs_stream.zs_list();
    if zs_list.is_empty() {
        return (Vec::new(), Vec::new());
    }
    let asof = bars.last().map(|b| b.idx).unwrap_or(-1);
    let mut buy1 = crate::buy1::find_buy1_tail(zs_list, segs, 0, None);
    let mut sell1 = crate::buy1::find_sell1_tail(zs_list, segs, 0, None);
    let buy2 = crate::buy2::find_buy2_tail(zs_list, segs, 0, None);
    let sell2 = crate::buy2::find_sell2_tail(zs_list, segs, 0, None);
    let buy_n = crate::buy_n::find_buy_n_tail(zs_list, segs, 0, None);
    let sell_n = crate::buy_n::find_sell_n_tail(zs_list, segs, 0, None);
    crate::bs_eval::judge_k0_frames_update_tail_cached(
        asof, zs_list, segs, &buy1, &sell1, &buy2, &sell2, &buy_n, &sell_n,
        verdict_store, None, &cache.seg_zone, &cache.seg_known, cache.seg_known_sorted,
    );

    let mut zs_hits = Vec::new();
    let zi = zs_list.len() - 1;
    let z = &zs_list[zi];
    if let (Some(&first_mi), Some(&last_mi)) = (z.member_segs.first(), z.member_segs.last()) {
        if let (Some(first), Some(last)) = (segs.get(first_mi), segs.get(last_mi)) {
            let x1 = first.begin_pole_x.min(last.begin_pole_x);
            let x2 = first.end_pole_x.max(last.end_pole_x);
            if x1 <= bar_x && bar_x <= x2 {
                zs_hits.push(BarZsHit {
                    kn: 0,
                    seq: zi as i32,
                    high: z.zg,
                    low: z.zd,
                    is_sure: z.is_sure,
                });
            }
        }
    }

    let mut bs1_hits = Vec::new();
    for f in &mut buy1 {
        let fx = *frozen_buy1_x.entry(f.seg_idx).or_insert(f.x);
        f.x = fx;
        if fx == bar_x {
            bs1_hits.push(BarBs1Hit {
                kn: 0,
                side: "B".to_string(),
                label: f.label.clone(),
                x: fx,
                price: f.price,
            });
        }
    }
    for f in &mut sell1 {
        let fx = *frozen_sell1_x.entry(f.seg_idx).or_insert(f.x);
        f.x = fx;
        if fx == bar_x {
            bs1_hits.push(BarBs1Hit {
                kn: 0,
                side: "S".to_string(),
                label: f.label.clone(),
                x: fx,
                price: f.price,
            });
        }
    }
    (zs_hits, bs1_hits)
}

/// 全量 K0 帧表（不重判 verdict；从既有 store 导出稳定排序结果）。
fn compute_k0_full_frames_no_judge(
    bars: &[KlineBar],
    zs_cfg: &ZSConfig,
    store: &HashMap<String, crate::bs_eval::BsVerdictFrame>,
) -> K0ZsBsFrames {
    if bars.is_empty() {
        return K0ZsBsFrames::default();
    }
    let segs = k0_bars_to_segments(bars);
    let zs_list = crate::zs::find_zs(&segs, 0, zs_cfg);
    K0ZsBsFrames {
        zs: crate::zs::zs_frames_from_list(&zs_list, &segs, 0),
        buy1: crate::buy1::find_buy1(&zs_list, &segs, 0),
        sell1: crate::buy1::find_sell1(&zs_list, &segs, 0),
        buy2: crate::buy2::find_buy2(&zs_list, &segs, 0),
        sell2: crate::buy2::find_sell2(&zs_list, &segs, 0),
        buy_n: crate::buy_n::find_buy_n(&zs_list, &segs, 0),
        sell_n: crate::buy_n::find_sell_n(&zs_list, &segs, 0),
        bs_verdict: crate::bs_eval::sorted_verdict_frames(store),
    }
}

/// K0 中枢/BS 帧（未钉 discovery x；与黄金 `build_k0_zs_and_bs1` 同构，供 bundle 复用）
#[derive(Clone, Default, Serialize, Deserialize)]
pub(crate) struct K0ZsBsFrames {
    pub zs: Vec<ZSFrame>,
    pub buy1: Vec<crate::buy1::Buy1Frame>,
    pub sell1: Vec<crate::buy1::Sell1Frame>,
    pub buy2: Vec<crate::buy2::Buy2Frame>,
    pub sell2: Vec<crate::buy2::Sell2Frame>,
    pub buy_n: Vec<crate::buy_n::BuyNFrame>,
    pub sell_n: Vec<crate::buy_n::SellNFrame>,
    pub bs_verdict: Vec<crate::bs_eval::BsVerdictFrame>,
}

/// 原生分钟 K 上算 K0 中枢+六路 BS（判定函数本身不改；只统一出口）
pub(crate) fn compute_k0_zs_bs(bars: &[KlineBar], zs_cfg: &ZSConfig) -> K0ZsBsFrames {
    let mut store = HashMap::new();
    compute_k0_zs_bs_with_store(bars, zs_cfg, &mut store)
}

/// K0 中枢/BS + 在线 verdict（store 跨步冻结终态；不改 BSP）
pub(crate) fn compute_k0_zs_bs_with_store(
    bars: &[KlineBar],
    zs_cfg: &ZSConfig,
    store: &mut HashMap<String, crate::bs_eval::BsVerdictFrame>,
) -> K0ZsBsFrames {
    if bars.is_empty() {
        return K0ZsBsFrames::default();
    }
    let segs = k0_bars_to_segments(bars);
    let zs_list = crate::zs::find_zs(&segs, 0, zs_cfg);
    let buy1 = crate::buy1::find_buy1(&zs_list, &segs, 0);
    let sell1 = crate::buy1::find_sell1(&zs_list, &segs, 0);
    let buy2 = crate::buy2::find_buy2(&zs_list, &segs, 0);
    let sell2 = crate::buy2::find_sell2(&zs_list, &segs, 0);
    let buy_n = crate::buy_n::find_buy_n(&zs_list, &segs, 0);
    let sell_n = crate::buy_n::find_sell_n(&zs_list, &segs, 0);
    let asof = bars.last().map(|b| b.idx).unwrap_or(-1);
    let bs_verdict = crate::bs_eval::judge_frames(
        asof, &zs_list, &segs, &buy1, &sell1, &buy2, &sell2, &buy_n, &sell_n, store, None,
    );
    K0ZsBsFrames {
        zs: crate::zs::zs_frames_from_list(&zs_list, &segs, 0),
        buy1,
        sell1,
        buy2,
        sell2,
        buy_n,
        sell_n,
        bs_verdict,
    }
}

/// 在线 K0：只推进跨步 verdict 仓，不排序/克隆完整 verdict 帧表。
/// 完整 `bs_verdict` 由 `PipelineState::ensure_k0_verdict_frames` 在快照/缓存时一次导出。
fn compute_k0_online_frames(
    bars: &[KlineBar],
    zs_cfg: &ZSConfig,
    store: &mut HashMap<String, crate::bs_eval::BsVerdictFrame>,
) -> K0ZsBsFrames {
    if bars.is_empty() {
        return K0ZsBsFrames::default();
    }
    let segs = k0_bars_to_segments(bars);
    let zs_list = crate::zs::find_zs(&segs, 0, zs_cfg);
    let buy1 = crate::buy1::find_buy1(&zs_list, &segs, 0);
    let sell1 = crate::buy1::find_sell1(&zs_list, &segs, 0);
    let buy2 = crate::buy2::find_buy2(&zs_list, &segs, 0);
    let sell2 = crate::buy2::find_sell2(&zs_list, &segs, 0);
    let buy_n = crate::buy_n::find_buy_n(&zs_list, &segs, 0);
    let sell_n = crate::buy_n::find_sell_n(&zs_list, &segs, 0);
    let asof = bars.last().map(|b| b.idx).unwrap_or(-1);
    crate::bs_eval::judge_k0_frames_update_tail(
        asof, &zs_list, &segs, &buy1, &sell1, &buy2, &sell2, &buy_n, &sell_n, store, None,
    );
    K0ZsBsFrames {
        zs: crate::zs::zs_frames_from_list(&zs_list, &segs, 0),
        buy1,
        sell1,
        buy2,
        sell2,
        buy_n,
        sell_n,
        bs_verdict: Vec::new(),
    }
}

/// K0 原生中枢/一类BS 当步命中（kn=0）；discovery x 钉死，与结构层同构写入 bar_features
/// 顺带产出未钉 x 的 K0 帧，供 bundle 复用，避免再跑一遍 find_zs/BS。
fn collect_k0_struct_hits(
    bars: &[KlineBar],
    bar_x: i32,
    zs_cfg: &ZSConfig,
    frozen_buy1_x: &mut HashMap<i64, i32>,
    frozen_sell1_x: &mut HashMap<i64, i32>,
    verdict_store: &mut HashMap<String, crate::bs_eval::BsVerdictFrame>,
) -> (Vec<BarZsHit>, Vec<BarBs1Hit>, K0ZsBsFrames) {
    if bars.is_empty() || bar_x < 0 {
        return (Vec::new(), Vec::new(), K0ZsBsFrames::default());
    }
    let end = (bar_x as usize).min(bars.len() - 1);
    let prefix = &bars[..=end];
    let frames = compute_k0_online_frames(prefix, zs_cfg, verdict_store);
    let mut buy1 = frames.buy1.clone();
    let mut sell1 = frames.sell1.clone();
    for f in &mut buy1 {
        f.x = *frozen_buy1_x.entry(f.seg_idx).or_insert(f.x);
    }
    for f in &mut sell1 {
        f.x = *frozen_sell1_x.entry(f.seg_idx).or_insert(f.x);
    }
    let mut zs_hits = Vec::new();
    for f in &frames.zs {
        if f.x1 <= bar_x && bar_x <= f.x2 {
            zs_hits.push(BarZsHit {
                kn: 0,
                seq: f.seq,
                high: f.high,
                low: f.low,
                is_sure: f.is_sure,
            });
        }
    }
    let mut bs1_hits = Vec::new();
    for f in &buy1 {
        if f.x == bar_x {
            bs1_hits.push(BarBs1Hit {
                kn: 0,
                side: "B".to_string(),
                label: f.label.clone(),
                x: f.x,
                price: f.price,
            });
        }
    }
    for f in &sell1 {
        if f.x == bar_x {
            bs1_hits.push(BarBs1Hit {
                kn: 0,
                side: "S".to_string(),
                label: f.label.clone(),
                x: f.x,
                price: f.price,
            });
        }
    }
    (zs_hits, bs1_hits, frames)
}

/// 持久流水线状态（Phase 1）：跨步复用 LevelState/CombineEngine，逐根 `append`。
/// 算法与 `run_pipeline` 同构；`run_pipeline` 保留为黄金参考路径（不改其原实现）。
/// Phase 1 不优化 collect_*/ZS/BS：每步仍按当前前缀重算命中，只消除「每步从头重建引擎」。
#[derive(Clone, Serialize, Deserialize)]
pub struct PipelineState {
    opt: PipelineOptions,
    /// 已喂入 K0（collect/snapshot 需要全前缀）
    bars: Vec<KlineBar>,
    levels: Vec<LevelState>,
    bar_level_snaps: Arc<Vec<Vec<LevelSnap>>>,
    bar_k_snaps: Arc<Vec<BarCombineSnap>>,
    bar_seg_rows: Arc<Vec<BarSegRow>>,
    bar_struct_hits: Arc<Vec<(Vec<BarZsHit>, Vec<BarBs1Hit>)>>,
    /// 十字特征增量仓：只追加当步，历史行冻结不重建
    bar_features: Arc<Vec<BarCrosshairFeature>>,
    /// 当步 K0 中枢/BS 帧（collect_k0 已算；bundle 复用，不再重跑）
    k0_zs_bs: K0ZsBsFrames,
    /// K0 一类 BS discovery x 冻结（与结构层同语义）
    k0_frozen_buy1_x: HashMap<i64, i32>,
    k0_frozen_sell1_x: HashMap<i64, i32>,
    /// K0 BSP verdict 终态冻结
    k0_verdict_store: HashMap<String, crate::bs_eval::BsVerdictFrame>,
    /// K0 `bs_verdict` 表待从 store 排序导出（批量/逐根热路径不每步重排）
    #[serde(skip)]
    k0_verdict_dirty: bool,
    /// 在线 K0 增量缓存（段表 + 中枢流；恢复后首次 append 自动重建）
    #[serde(skip)]
    k0_online: K0OnlineCache,
    /// 稀疏 Delta 上一步结构基线（仅 FFI 步进使用；不落盘）
    #[serde(skip)]
    pub(crate) sparse_prev: Option<crate::delta::PipelineDeltaStructure>,
}

/// Persistent state format. Bump when a structural rule, cached state layout, or
/// option interpretation changes so older logical results can never be restored.
pub const PIPELINE_STATE_CACHE_VERSION: u32 = 8;

#[derive(Serialize, Deserialize)]
struct PipelineStateCacheEnvelope {
    version: u32,
    data_key: String,
    options_signature: String,
    state: PipelineState,
}

#[derive(Serialize)]
struct PipelineStateCacheEnvelopeRef<'a> {
    version: u32,
    data_key: &'a str,
    options_signature: String,
    state: &'a PipelineState,
}

impl PipelineState {
    /// 空状态，尚未喂入任何 K
    pub fn new(opt: PipelineOptions) -> Self {
        Self {
            levels: vec![LevelState::new(0, &opt)],
            opt,
            bars: Vec::new(),
            bar_level_snaps: Arc::new(Vec::new()),
            bar_k_snaps: Arc::new(Vec::new()),
            bar_seg_rows: Arc::new(Vec::new()),
            bar_struct_hits: Arc::new(Vec::new()),
            bar_features: Arc::new(Vec::new()),
            k0_zs_bs: K0ZsBsFrames::default(),
            k0_frozen_buy1_x: HashMap::new(),
            k0_frozen_sell1_x: HashMap::new(),
            k0_verdict_store: HashMap::new(),
            k0_verdict_dirty: false,
            k0_online: K0OnlineCache::default(),
            sparse_prev: None,
        }
    }

    /// 已喂入根数
    pub fn len(&self) -> usize {
        self.bars.len()
    }

    pub fn is_empty(&self) -> bool {
        self.bars.is_empty()
    }

    /// 流水线选项（只读）
    pub fn options(&self) -> &PipelineOptions {
        &self.opt
    }

    /// 已喂入 K0 前缀（只读）
    pub fn bars(&self) -> &[KlineBar] {
        &self.bars
    }

    fn options_signature(&self) -> Result<String, String> {
        serde_json::to_string(&self.opt).map_err(|e| format!("选项签名失败: {e}"))
    }

    /// Save this exact as-of prefix to an app-owned compressed cache file.
    pub fn save_cache_file(&mut self, path: &Path, data_key: &str) -> Result<(), String> {
        if data_key.is_empty() {
            return Err("pipeline cache data_key 不能为空".into());
        }
        self.ensure_k0_verdict_frames();
        if self.bar_level_snaps.len() != self.bars.len()
            || self.bar_k_snaps.len() != self.bars.len()
            || self.bar_seg_rows.len() != self.bars.len()
            || self.bar_struct_hits.len() != self.bars.len()
        {
            return Err("pipeline cache 状态长度不一致".into());
        }
        let envelope = PipelineStateCacheEnvelopeRef {
            version: PIPELINE_STATE_CACHE_VERSION,
            data_key,
            options_signature: self.options_signature()?,
            state: self,
        };
        let json = serde_json::to_vec(&envelope)
            .map_err(|e| format!("pipeline cache JSON 编码失败: {e}"))?;
        let mut encoder = GzEncoder::new(Vec::new(), Compression::fast());
        encoder
            .write_all(&json)
            .map_err(|e| format!("pipeline cache 压缩失败: {e}"))?;
        let bytes = encoder
            .finish()
            .map_err(|e| format!("pipeline cache 压缩结束失败: {e}"))?;
        if let Some(parent) = path.parent() {
            fs::create_dir_all(parent)
                .map_err(|e| format!("pipeline cache 目录创建失败: {e}"))?;
        }
        let nonce = std::time::SystemTime::now()
            .duration_since(std::time::UNIX_EPOCH)
            .unwrap_or_default()
            .as_nanos();
        let tmp = path.with_extension(format!(
            "tmp-{}-{}-{nonce}",
            std::process::id(),
            self.len()
        ));
        fs::write(&tmp, bytes)
            .map_err(|e| format!("pipeline cache 临时文件写入失败: {e}"))?;
        fs::rename(&tmp, path).map_err(|e| {
            let _ = fs::remove_file(&tmp);
            format!("pipeline cache 文件替换失败: {e}")
        })?;
        Ok(())
    }

    /// Load only when format version, full dataset identity, and all options match.
    pub fn load_cache_file(
        path: &Path,
        data_key: &str,
        opt: &PipelineOptions,
    ) -> Result<Option<Self>, String> {
        if data_key.is_empty() || !path.is_file() {
            return Ok(None);
        }
        let file = fs::File::open(path).map_err(|e| format!("pipeline cache 打开失败: {e}"))?;
        let mut decoder = GzDecoder::new(file);
        let mut json = Vec::new();
        decoder
            .read_to_end(&mut json)
            .map_err(|e| format!("pipeline cache 解压失败: {e}"))?;
        let envelope: PipelineStateCacheEnvelope = serde_json::from_slice(&json)
            .map_err(|e| format!("pipeline cache JSON 解析失败: {e}"))?;
        let expected_options = serde_json::to_string(opt)
            .map_err(|e| format!("pipeline cache 选项签名失败: {e}"))?;
        if envelope.version != PIPELINE_STATE_CACHE_VERSION
            || envelope.data_key != data_key
            || envelope.options_signature != expected_options
        {
            return Ok(None);
        }
        let state = envelope.state;
        if state.options_signature()? != expected_options
            || state.bar_level_snaps.len() != state.bars.len()
            || state.bar_k_snaps.len() != state.bars.len()
            || state.bar_seg_rows.len() != state.bars.len()
            || state.bar_struct_hits.len() != state.bars.len()
        {
            return Ok(None);
        }
        Ok(Some(state))
    }

    /// 清空已喂入 K，保留选项（reset + replay 用）
    pub fn reset(&mut self) {
        let opt = self.opt.clone();
        *self = Self::new(opt);
    }

    /// 逐根追加一根 K：复用已有 LevelState，只推进当步（无未来函数）
    pub fn append(&mut self, bar: KlineBar) {
        self.bars.push(bar);
        let i = self.bars.len() - 1;
        let bar_x = i as i32;
        // 下面与 run_pipeline 单步同构（Phase 1 故意双份，双路径测试互证）
        for lv in self.levels.iter_mut() {
            lv.begin_bar();
        }

        let ku = {
            let bar = &self.bars[i];
            LevelUnitBar {
                idx: i as i64,
                dir: 0,
                x1: bar_x,
                x2: bar_x,
                open: bar.open,
                high: bar.high,
                low: bar.low,
                close: bar.close,
                volume: bar.volume,
                confirm_x: bar_x,
            }
        };
        // 不同字段拆借：levels 可变 + bars/opt 只读（与 run_pipeline 单步同构）
        propagate(
            &mut self.levels,
            0,
            vec![ku],
            bar_x,
            &self.bars,
            &self.opt,
        );
        dynamic_head_stamp_pass(&mut self.levels, &self.bars, i, &self.opt);

        let bar = &self.bars[i];
        let ksnap = self.levels[0]
            .engine
            .snapshot_for(i as i64)
            .map(|m| BarCombineSnap {
                inner_seq: m.inner_seq,
                count: m.group_count,
                high: m.group_high,
                low: m.group_low,
                fx: m.group_fx.as_str().to_string(),
                group_seq: m.group_seq,
            })
            .unwrap_or(BarCombineSnap {
                inner_seq: 0,
                count: 1,
                high: bar.high,
                low: bar.low,
                fx: "UNKNOWN".to_string(),
                group_seq: -1,
            });
        Arc::make_mut(&mut self.bar_k_snaps).push(ksnap);

        let mut provs: Vec<Option<(MergeUnit, f64, f64, f64)>> =
            Vec::with_capacity(self.levels.len());
        for lv in self.levels.iter_mut() {
            provs.push(lv.provisional_unit(&self.bars, i));
        }
        let mut snaps = Vec::with_capacity(self.levels.len());
        for li in 0..self.levels.len() {
            let upper = if li + 1 < self.levels.len() {
                Some(&self.levels[li + 1].engine)
            } else {
                None
            };
            let pending_input = if li == 0 {
                None
            } else {
                provs[li - 1].as_ref().map(|(u, _, _, _)| u)
            };
            snaps.push(self.levels[li].snapshot(
                &self.bars,
                i as i32,
                upper,
                provs[li].as_ref(),
                pending_input,
            ));
        }
        Arc::make_mut(&mut self.bar_level_snaps).push(snaps);

        let mut zs_hits = Vec::new();
        let mut bs1_hits = Vec::new();
        let (z0, b0) = collect_k0_struct_hits_fast(
            &self.bars,
            bar_x,
            &self.opt.zs_config,
            &mut self.k0_frozen_buy1_x,
            &mut self.k0_frozen_sell1_x,
            &mut self.k0_verdict_store,
            &mut self.k0_online,
        );
        self.k0_verdict_dirty = true;
        zs_hits.extend(z0);
        bs1_hits.extend(b0);
        for lv in self.levels.iter_mut() {
            let (z, b) = lv.collect_struct_hits(&self.bars, bar_x);
            zs_hits.extend(z);
            bs1_hits.extend(b);
        }
        Arc::make_mut(&mut self.bar_struct_hits).push((zs_hits, bs1_hits));

        let row = self
            .levels
            .get(1)
            .map(|l| BarSegRow {
                building_dir: l.building_dir,
                first_dir: l.first_dir,
                confirm: l.confirm_val_this_bar,
            })
            .unwrap_or_default();
        Arc::make_mut(&mut self.bar_seg_rows).push(row);
    }

    /// 非消费快照：会话仍存活，供 FFI 每步返回 bundle（Phase 1.5）
    /// `bar_*` 只 Arc 共享，不再全历史 clone。
    pub fn snapshot(&mut self) -> PipelineResult {
        self.ensure_k0_verdict_frames();
        self.ensure_bar_features();
        PipelineResult {
            levels: self.export_levels(),
            bar_level_snaps: Arc::clone(&self.bar_level_snaps),
            bar_k_snaps: Arc::clone(&self.bar_k_snaps),
            bar_seg_rows: Arc::clone(&self.bar_seg_rows),
            bar_struct_hits: Arc::clone(&self.bar_struct_hits),
        }
    }

    /// 全层 export（ZS/BS 帧给 JSON；判定函数本身不改）
    pub(crate) fn export_levels(&mut self) -> Vec<LevelBundleOut> {
        let bars = &self.bars;
        self.levels.iter_mut().map(|l| l.export(bars)).collect()
    }

    /// 十字特征增量：只为尚未建仓的新 K 追加一行（历史冻结）。
    pub(crate) fn ensure_bar_features(&mut self) {
        let n = self.bars.len();
        if self.bar_features.len() >= n {
            return;
        }
        let k0_confirms: Vec<K0ConfirmSignal> = self
            .levels
            .first()
            .map(|l| {
                l.confirms
                    .iter()
                    .map(|c| K0ConfirmSignal {
                        x: c.x,
                        fx: c.fx.clone(),
                        value: c.value,
                        fractal_x1: c.fractal_x1,
                        fractal_x2: c.fractal_x2,
                        truncated: c.truncated,
                    })
                    .collect()
            })
            .unwrap_or_default();
        let start = self.bar_features.len();
        let mut added = Vec::with_capacity(n - start);
        for i in start..n {
            let (zs, bs) = self
                .bar_struct_hits
                .get(i)
                .map(|(z, b)| (z.as_slice(), b.as_slice()))
                .unwrap_or((&[], &[]));
            let mut feat = build_bar_crosshair_feature(
                &self.bars[i],
                &self.bar_k_snaps[i],
                &self.bar_level_snaps[i],
                zs,
                bs,
            );
            feat.fractal_peak_dist = fractal_peak_dist_at(&self.bars, &k0_confirms, i);
            added.push(feat);
        }
        Arc::make_mut(&mut self.bar_features).extend(added);
    }

    pub(crate) fn bar_features_arc(&self) -> Arc<Vec<BarCrosshairFeature>> {
        Arc::clone(&self.bar_features)
    }

    pub fn ensure_k0_verdict_frames(&mut self) {
        if !self.k0_verdict_dirty {
            return;
        }
        self.k0_zs_bs = compute_k0_full_frames_no_judge(
            &self.bars,
            &self.opt.zs_config,
            &self.k0_verdict_store,
        );
        self.k0_verdict_dirty = false;
    }

    /// 保证 K0 完整帧可用后克隆（供 bundle 组装）。
    pub(crate) fn k0_zs_bs_clone(&self) -> K0ZsBsFrames {
        self.k0_zs_bs.clone()
    }

    /// 消费状态，导出与 `run_pipeline` 同构的 PipelineResult
    pub fn into_result(mut self) -> PipelineResult {
        self.snapshot()
    }
}

/// 全量入口：对已喂入 K 线前缀跑穷尽 N 段流水线（内部单遍逐K，无未来函数）
/// Phase 1 黄金参考路径：保持原实现，供双路径一致性测试对照 `PipelineState::append`。
pub fn run_pipeline(bars: &[KlineBar], opt: &PipelineOptions) -> PipelineResult {
    // 方案B：首层结构号 0（K0连线）；原 level N → N-1
    let mut levels: Vec<LevelState> = vec![LevelState::new(0, opt)];
    let mut bar_level_snaps: Vec<Vec<LevelSnap>> = Vec::with_capacity(bars.len());
    let mut bar_k_snaps: Vec<BarCombineSnap> = Vec::with_capacity(bars.len());
    let mut bar_seg_rows: Vec<BarSegRow> = Vec::with_capacity(bars.len());
    let mut bar_struct_hits: Vec<(Vec<BarZsHit>, Vec<BarBs1Hit>)> =
        Vec::with_capacity(bars.len());
    // K0 一类 BS discovery x 冻结（与结构层同语义）
    let mut k0_frozen_buy1_x: HashMap<i64, i32> = HashMap::new();
    let mut k0_frozen_sell1_x: HashMap<i64, i32> = HashMap::new();
    let mut k0_verdict_store: HashMap<String, crate::bs_eval::BsVerdictFrame> = HashMap::new();

    for (i, bar) in bars.iter().enumerate() {
        let bar_x = i as i32;
        for lv in levels.iter_mut() {
            lv.begin_bar();
        }

        // 1) 永久流：当前K → 结构 level0 引擎 → 级联向上
        let ku = LevelUnitBar {
            idx: i as i64,
            dir: 0,
            x1: bar_x,
            x2: bar_x,
            open: bar.open,
            high: bar.high,
            low: bar.low,
            close: bar.close,
            volume: bar.volume,
            confirm_x: bar_x,
        };
        propagate(&mut levels, 0, vec![ku], bar_x, bars, opt);
        dynamic_head_stamp_pass(&mut levels, bars, i, opt);

        // 2) 快照（逐K当下冻结）
        // 进行中单元只读探测仅发生在 snapshot 内（展示用），不在此提前 on_confirm。
        // K线合并快照：当步K必在结构 level0 引擎末组
        let ksnap = levels[0]
            .engine
            .snapshot_for(i as i64)
            .map(|m| BarCombineSnap {
                inner_seq: m.inner_seq,
                count: m.group_count,
                high: m.group_high,
                low: m.group_low,
                fx: m.group_fx.as_str().to_string(),
                group_seq: m.group_seq,
            })
            .unwrap_or(BarCombineSnap {
                inner_seq: 0,
                count: 1,
                high: bar.high,
                low: bar.low,
                fx: "UNKNOWN".to_string(),
                group_seq: -1,
            });
        bar_k_snaps.push(ksnap);

        // 各层进行中单元先行更新（含最顶层）
        let mut provs: Vec<Option<(MergeUnit, f64, f64, f64)>> = Vec::with_capacity(levels.len());
        for lv in levels.iter_mut() {
            provs.push(lv.provisional_unit(bars, i));
        }
        let mut snaps = Vec::with_capacity(levels.len());
        for li in 0..levels.len() {
            let upper = if li + 1 < levels.len() {
                Some(&levels[li + 1].engine)
            } else {
                None
            };
            // 下层进行中单元 → 本层只读探测（JUDGE / 动态种子框）；L1 输入为逐K永久喂入，无 pending
            let pending_input = if li == 0 {
                None
            } else {
                provs[li - 1].as_ref().map(|(u, _, _, _)| u)
            };
            snaps.push(levels[li].snapshot(bars, bar_x, upper, provs[li].as_ref(), pending_input));
        }
        bar_level_snaps.push(snaps);

        // 中枢/一类BS：K0 原生 + 各结构层；当步命中 + discovery x 冻结
        let mut zs_hits = Vec::new();
        let mut bs1_hits = Vec::new();
        let (z0, b0, _) = collect_k0_struct_hits(
            bars,
            bar_x,
            &opt.zs_config,
            &mut k0_frozen_buy1_x,
            &mut k0_frozen_sell1_x,
            &mut k0_verdict_store,
        );
        zs_hits.extend(z0);
        bs1_hits.extend(b0);
        for lv in levels.iter_mut() {
            let (z, b) = lv.collect_struct_hits(bars, bar_x);
            zs_hits.extend(z);
            bs1_hits.extend(b);
        }
        bar_struct_hits.push((zs_hits, bs1_hits));

        // K1连线兼容行
        let row = levels
            .get(1)
            .map(|l| BarSegRow {
                building_dir: l.building_dir,
                first_dir: l.first_dir,
                confirm: l.confirm_val_this_bar,
            })
            .unwrap_or_default();
        bar_seg_rows.push(row);
    }

    PipelineResult {
        levels: levels.into_iter().map(|mut l| l.export(bars)).collect(),
        bar_level_snaps: Arc::new(bar_level_snaps),
        bar_k_snaps: Arc::new(bar_k_snaps),
        bar_seg_rows: Arc::new(bar_seg_rows),
        bar_struct_hits: Arc::new(bar_struct_hits),
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::engine::{CombineEngine, MergeUnit};


    /// 默认数据 test4（a_Data/test/sets/minute/4.csv）的 4 根 1 分钟 K。
    fn test4_bars() -> Vec<KlineBar> {
        let ohlc = [
            (10.12, 10.12, 9.85, 9.85),
            (9.37, 9.55, 9.37, 9.55),
            (9.31, 9.31, 9.25, 9.25),
            (9.69, 9.69, 9.65, 9.65),
        ];
        ohlc.iter()
            .enumerate()
            .map(|(i, &(o, h, l, c))| KlineBar {
                idx: i as i32,
                time_ms: i as i64 * 60_000,
                time_text: format!("2026/07/10 09:{:02}", 30 + i),
                open: o,
                high: h,
                low: l,
                close: c,
                volume: 1.0,
                amount: 0.0,
                metrics: serde_json::Map::new(),
            })
            .collect()
    }

    #[test]
    fn persistent_state_cache_restores_only_matching_prefix_and_options() {
        let bars = test4_bars();
        let opt = PipelineOptions::default();
        let mut original = PipelineState::new(opt.clone());
        for bar in &bars[..2] {
            original.append(bar.clone());
        }
        let temp = tempfile::tempdir().expect("temp cache directory");
        let path = temp.path().join("prefix.json.gz");
        original
            .save_cache_file(&path, "dataset-test")
            .expect("save prefix state");

        let mut restored = PipelineState::load_cache_file(&path, "dataset-test", &opt)
            .expect("read prefix state")
            .expect("matching cache hit");
        assert_eq!(restored.len(), 2, "cache must end at the saved prefix");
        assert_eq!(restored.bars().last().map(|b| b.idx), Some(1));
        assert!(PipelineState::load_cache_file(&path, "other-dataset", &opt)
            .expect("mismatched key is a miss")
            .is_none());
        let changed_opt = PipelineOptions {
            truncation_check: false,
            ..opt.clone()
        };
        assert!(PipelineState::load_cache_file(&path, "dataset-test", &changed_opt)
            .expect("mismatched options are a miss")
            .is_none());

        for bar in &bars[2..] {
            restored.append(bar.clone());
        }
        let expected = crate::combine::build_kline_combine_bundle_with(&bars, &opt);
        let actual = crate::combine::build_kline_combine_bundle_from_state(&mut restored);
        assert_eq!(
            serde_json::to_value(actual).expect("serialize resumed bundle"),
            serde_json::to_value(expected).expect("serialize full bundle"),
            "restored pipeline plus future-free suffix must equal full-prefix calculation",
        );
    }

    fn ohlc(u: &LevelUnitBar) -> (i32, i32, f64, f64, f64, f64) {
        (u.x1, u.x2, u.open, u.high, u.low, u.close)
    }

    /// 002003 2025-09-29 前 6 根（K0 合并框 idx=0 = K0 idx 0..1，含 2 根）。
    fn head2_bars() -> Vec<KlineBar> {
        let ohlc = [
            (10.0, 10.0, 9.97, 9.97),
            (9.98, 10.0, 9.97, 9.97),
            (9.97, 9.98, 9.95, 9.95),
            (9.96, 9.96, 9.94, 9.94),
            (9.94, 9.95, 9.93, 9.95),
            (9.95, 9.97, 9.95, 9.97),
        ];
        ohlc.iter()
            .enumerate()
            .map(|(i, &(o, h, l, c))| KlineBar {
                idx: i as i32,
                time_ms: i as i64 * 60_000,
                time_text: format!("2025/09/29 09:{:02}", 30 + i),
                open: o,
                high: h,
                low: l,
                close: c,
                volume: 1.0,
                amount: 0.0,
                metrics: serde_json::Map::new(),
            })
            .collect()
    }

    /// 2026-11-28 动态单元盖章即冻结：数据套 5（6 根）K0 idx=3 时 K1 单元 idx=2（动态）
    /// 给 K1 合并框 idx=0 盖顶章 → K2 单元 idx=0 冻结（K0 idx 0..2 合成），K2 单元 idx=1 动态。
    #[test]
    fn dynamic_unit_stamps_head_and_freezes() {
        let ohlc = [
            (10.20, 10.20, 9.80, 9.80),
            (9.60, 9.60, 9.40, 9.40),
            (9.50, 9.90, 9.45, 9.85),
            (9.85, 9.85, 9.20, 9.25),
            (9.25, 9.70, 9.10, 9.65),
            (9.65, 9.75, 9.55, 9.70),
        ];
        let bars: Vec<KlineBar> = ohlc
            .iter()
            .enumerate()
            .map(|(i, &(o, h, l, c))| KlineBar {
                idx: i as i32,
                time_ms: i as i64 * 60_000,
                time_text: format!("2026/07/10 09:{:02}", 30 + i),
                open: o,
                high: h,
                low: l,
                close: c,
                volume: 1.0,
                amount: 0.0,
                metrics: serde_json::Map::new(),
            })
            .collect();
        let opt = PipelineOptions::default();
        let p3 = run_pipeline(&bars[..4], &opt);
        assert!(p3.levels.len() >= 2);
        let l1 = &p3.levels[1];
        // 2026-12-26 用户确认：tpole == hx1 == 0（首框高点 10.20 位于首根 K），
        // 二元素盖章后取消首框合成，直接用首构建线生成 K2 idx=0（动态，起点 0）。
        assert_eq!(l1.unit_bars.len(), 0, "tpole==hx1 取消首框合成，不冻结 idx=0");
        let a = l1.active_unit.as_ref().expect("K2 单元 idx=0 直接走首构建线");
        assert_eq!((a.idx, a.x1), (0, 0));
        // 逐根追加与整段重算一致
        let mut st = PipelineState::new(opt.clone());
        for n in 1..=bars.len() {
            st.append(bars[n - 1].clone());
            let x = st.snapshot();
            let y = run_pipeline(&bars[..n], &opt);
            assert_eq!(x.levels.len(), y.levels.len(), "step {n}");
            for (p, q) in x.levels.iter().zip(&y.levels) {
                assert_eq!(p.unit_bars.len(), q.unit_bars.len(), "step {n}");
                assert_eq!(p.active_unit.as_ref().map(ohlc_of), q.active_unit.as_ref().map(ohlc_of), "step {n}");
            }
        }
        // 关闭档：dynamic_head_stamp_pass 入口直接返回（early_dynamic_unit=false），经典口径不变。
    }

    fn ohlc_of(u: &LevelUnitBar) -> (i32, i32, f64, f64, f64, f64) {
        (u.x1, u.x2, u.open, u.high, u.low, u.close)
    }

    /// 2026-11-28：合并框 idx=0 多于 1 个单元——盖章前 K1 单元 idx=0 = 首框合成（动态）；
    /// 盖章当根转确认，K1 单元 idx=1 从首框右端起；下一枚反向分型正常配对。
    #[test]
    fn head_multi_unit_composite_then_pairs_from_right_end() {
        let bars = head2_bars();
        let opt = PipelineOptions::default();
        let p2 = run_pipeline(&bars[..2], &opt);
        assert!(p2.levels[0].segments.is_empty());
        let a = p2.levels[0].active_unit.as_ref().expect("K1 单元 idx=0 动态");
        assert_eq!(a.idx, 0);
        assert_eq!(ohlc(a), (0, 1, 9.97, 10.0, 9.97, 10.0));

        let p3 = run_pipeline(&bars[..3], &opt);
        let l0 = &p3.levels[0];
        // 2026-12-26 用户确认：head2_bars 高点 10.0 在首根 K（tpole == hx1 == 0），
        // 二元素盖章后取消首框合成，直接用首构建线生成 K1 idx=0（起点 0）。
        assert_eq!(l0.segments.len(), 0, "tpole==hx1 取消首框合成");
        assert_eq!(l0.unit_bars.len(), 0);
        let a = l0.active_unit.as_ref().expect("K1 单元 idx=0 直接走首构建线");
        assert_eq!((a.idx, a.x1, a.x2), (0, 0, 2));
        assert_eq!(a.open, 10.0, "开 = 首框内真实最高");

        let p6 = run_pipeline(&bars, &opt);
        let l0 = &p6.levels[0];
        assert_eq!(l0.segments.len(), 1);
        assert_eq!(
            (l0.segments[0].begin_pole_x, l0.segments[0].end_pole_x),
            (0, 4),
            "连线 idx=0 直接由首构建线 0→4 生成"
        );
        assert_eq!((l0.unit_bars[0].x1, l0.unit_bars[0].x2), (0, 4));
        assert_eq!(l0.unit_bars[0].open, 10.0);
        assert_eq!(l0.unit_bars[0].low, 9.93);
        let a = l0.active_unit.as_ref().expect("K1 单元 idx=1 动态");
        assert_eq!((a.idx, a.x1), (1, 4));
    }

    /// 2026-11-27 用户确认：K0 idx=0 时 K1 单元 idx=0 不出生（K0 合并框 idx=0 只有 1 根、未盖章）。
    #[test]
    fn test4_k0_idx0_k1_not_born() {
        let bars = test4_bars();
        let pr = run_pipeline(&bars[..1], &PipelineOptions::default());
        let l0 = &pr.levels[0];
        assert!(l0.unit_bars.is_empty());
        assert!(l0.active_unit.is_none(), "K1 单元 idx=0 不应出生");
        assert!(l0.zs_frames.is_empty(), "K1 中枢 idx=0 不应出现");
    }

    /// K0 idx=1：K0 合并框 idx=0 盖二元素顶章 → K0 连线 idx=0 不确认；
    /// K1 单元 idx=0 = K0 idx 0..1，10.12/10.12/9.37/9.37（A1 无影线），动态；K2 不出生。
    #[test]
    fn test4_k0_idx1_no_zero_line_k1_dynamic() {
        let bars = test4_bars();
        let pr = run_pipeline(&bars[..2], &PipelineOptions::default());
        let l0 = &pr.levels[0];
        assert!(l0.segments.is_empty(), "K0 连线 idx=0 不应确认");
        assert!(l0.unit_bars.is_empty(), "不得产出已确认 K1 单元");
        let a = l0.active_unit.as_ref().expect("K1 单元 idx=0 动态");
        assert_eq!(a.idx, 0);
        assert_eq!(ohlc(a), (0, 1, 10.12, 10.12, 9.37, 9.37));
        assert!(pr.levels.len() <= 1 || pr.levels[1].active_unit.is_none(), "K2 不应出生");
        for lv in pr.levels.iter().skip(1) {
            assert!(lv.zs_frames.is_empty(), "K2 中枢 idx=0 不应出现");
        }
    }

    /// K0 idx=3：K0 连线 idx=0 = K0 idx 0→2 确认；K1 单元 idx=0 确认、idx=1 动态。
    #[test]
    fn test4_k0_idx3_first_line_pairs_normally() {
        let bars = test4_bars();
        let pr = run_pipeline(&bars, &PipelineOptions::default());
        let l0 = &pr.levels[0];
        assert_eq!(l0.segments.len(), 1);
        let s = &l0.segments[0];
        assert_eq!((s.begin_pole_x, s.end_pole_x), (0, 2));
        assert_eq!(l0.unit_bars.len(), 1);
        assert_eq!(ohlc(&l0.unit_bars[0]), (0, 2, 10.12, 10.12, 9.25, 9.25));
        let a = l0.active_unit.as_ref().expect("K1 单元 idx=1 动态");
        assert_eq!(a.idx, 1);
        assert_eq!(ohlc(a), (2, 3, 9.25, 9.69, 9.25, 9.69));
    }

    /// 逐根追加与整段重算一致（双路径），test4 每一步。
    #[test]
    fn test4_append_matches_run_pipeline() {
        let bars = test4_bars();
        let opt = PipelineOptions::default();
        let mut st = PipelineState::new(opt.clone());
        for n in 1..=bars.len() {
            st.append(bars[n - 1].clone());
            let a = st.snapshot();
            let b = run_pipeline(&bars[..n], &opt);
            assert_eq!(a.levels.len(), b.levels.len(), "step {n} 层数");
            for (x, y) in a.levels.iter().zip(&b.levels) {
                assert_eq!(x.segments.len(), y.segments.len(), "step {n}");
                assert_eq!(x.unit_bars.len(), y.unit_bars.len(), "step {n}");
                assert_eq!(
                    x.active_unit.as_ref().map(ohlc),
                    y.active_unit.as_ref().map(ohlc),
                    "step {n}"
                );
            }
        }
    }

    fn bar(i: usize, h: f64, l: f64) -> KlineBar {
        KlineBar {
            idx: i as i32,
            time_ms: i as i64 * 60_000,
            time_text: format!("2024/01/01 09:{i:02}"),
            open: l,
            high: h,
            low: l,
            close: h,
            volume: 1.0,
            amount: 1.0,
            metrics: serde_json::Map::new(),
        }
    }

    /// 之字形行情：应产出 Level1 确认与段
    fn zigzag(n: usize) -> Vec<KlineBar> {
        (0..n)
            .map(|i| {
                let base = 10.0 + ((i / 3) % 2) as f64 * 2.0 + (i % 3) as f64 * 0.7;
                let h = if (i / 3) % 2 == 0 { base + 1.0 } else { 14.0 - base + 10.0 };
                bar(i, h, h - 0.8)
            })
            .collect()
    }

    #[test]
    fn pipeline_produces_level1_confirms() {
        let bars = vec![
            bar(0, 10.0, 9.0),
            bar(1, 9.0, 8.0),
            bar(2, 10.5, 9.5),
            bar(3, 9.5, 8.5),
            bar(4, 8.0, 7.0),
        ];
        let pr = run_pipeline(&bars, &PipelineOptions::default());
        assert_eq!(pr.bar_level_snaps.len(), bars.len());
        assert!(!pr.levels.is_empty());
        assert!(!pr.levels[0].confirms.is_empty(), "应有K0连线层分型确认");
    }

    #[test]
    fn anchored_pairing_keeps_chain_seamless() {
        // 同向分型丢弃后，下一段起点仍是最近已用端点 → 链条无缝
        let bars = zigzag(60);
        let pr = run_pipeline(&bars, &PipelineOptions::default());
        let segs = &pr.levels[0].segments;
        for w in segs.windows(2) {
            assert_eq!(
                w[0].end_pole_x, w[1].begin_pole_x,
                "相邻段端点应无缝衔接"
            );
            assert_eq!(w[0].end_confirm_x, w[1].begin_confirm_x);
        }
    }

    /// 路线 A（2026-12-25）：Kn 已确认单元取起终点极点包络，不扫区间真实极值；
    /// 相邻两段共享同一极点价（上段 close == 下段 open）。
    #[test]
    fn confirmed_unit_ohlcv_uses_pole_envelope_and_shares_poles() {
        let mut bars = vec![
            bar(0, 11.0, 8.0),
            bar(1, 15.0, 7.0), // 区间内真实极值远高于/低于端点，不得污染已确认段
            bar(2, 14.5, 12.0),
        ];
        bars[0].low = 9.0;

        // 上升段：底 9.0 → 顶 14.0，高/低只取起终点包络（不是区间真实极值 15 / 7）
        let up = kn_confirmed_unit_ohlcv(&bars, 1, 0, 2, 10.0, 9.0, 14.0, 12.0);
        assert_eq!((up.0, up.1, up.2, up.3), (9.0, 14.0, 9.0, 14.0));
        // 下降段：顶 14.0 → 底 12.0，开盘取起点顶分型最高价
        let down = kn_confirmed_unit_ohlcv(&bars, -1, 2, 2, 14.0, 12.0, 13.0, 12.0);
        assert_eq!((down.0, down.1, down.2, down.3), (14.0, 14.0, 12.0, 12.0));
        assert_eq!(up.3, down.0, "相邻两段共享极点价");
    }

    /// 2026-12-25：Kn>0 首根 idx=0（首框合成 / 预锚动态）统一无影线包络口径。
    #[test]
    fn idx0_no_wick_envelope_head_composite_and_pre_anchor() {
        let mut bars = vec![
            bar(0, 11.0, 8.0),
            bar(1, 15.0, 9.0),
            bar(2, 12.0, 10.0),
        ];
        // 首/尾原始 K 的开收不在极值上：新口径不得沿用它们（否则会带影线）
        bars[0].open = 10.0;
        bars[0].close = 9.5;
        bars[2].close = 11.0;
        let ls = LevelState::new(0, &PipelineOptions::default());
        let up = ls.head_composite(&bars, 0, 2, 1, 2).unwrap();
        assert_eq!(
            (up.open, up.high, up.low, up.close),
            (8.0, 15.0, 8.0, 15.0),
            "首框合成 up 应为无影线包络"
        );
        let dn = ls.head_composite(&bars, 0, 2, -1, 2).unwrap();
        assert_eq!(
            (dn.open, dn.high, dn.low, dn.close),
            (15.0, 15.0, 8.0, 8.0),
            "首框合成 down 镜像"
        );
        let pre_up = pre_anchor_unit_ohlcv(&bars, 1, 0, 2, 11.0, 8.0);
        assert_eq!(
            (pre_up.0, pre_up.1, pre_up.2, pre_up.3),
            (8.0, 15.0, 8.0, 15.0),
            "预锚动态 idx=0 up 无影线"
        );
        let pre_dn = pre_anchor_unit_ohlcv(&bars, -1, 0, 2, 11.0, 8.0);
        assert_eq!(
            (pre_dn.0, pre_dn.1, pre_dn.2, pre_dn.3),
            (15.0, 15.0, 8.0, 8.0),
            "预锚动态 idx=0 down 镜像"
        );
        // 出现先后定方向：先低后高 → 阳；先高后低 → 阴；同根兜底阳
        assert_eq!(pre_first_extreme_order_dir(&bars, 0, 2), 1);
        let mut high_first = bars.clone();
        high_first[0] = bar(0, 15.0, 10.0);
        high_first[1] = bar(1, 11.0, 8.0);
        high_first[2] = bar(2, 12.0, 9.0);
        assert_eq!(pre_first_extreme_order_dir(&high_first, 0, 2), -1);
        let same_bar = vec![bar(0, 15.0, 8.0)];
        assert_eq!(pre_first_extreme_order_dir(&same_bar, 0, 0), 1);
    }

    /// 路线 A：全层已确认段满足「起终点包络」，相邻确认单元至少共享一端（high 或 low 相等）。
    #[test]
    fn confirmed_units_share_pole_price_across_levels() {
        let bars = zigzag(300);
        let pr = run_pipeline(&bars, &PipelineOptions::default());
        let mut checked = 0usize;
        for level in &pr.levels {
            for seg in &level.segments {
                let expected_open =
                    kn_segment_open(seg.dir, seg.begin_fractal_high, seg.begin_fractal_low);
                let expected_close = if seg.dir > 0 {
                    seg.end_fractal_high
                } else {
                    seg.end_fractal_low
                };
                assert!(
                    (seg.open - expected_open).abs() < 1e-9,
                    "K{} seg{} open 应为起点极点价: {:?}",
                    level.level,
                    seg.idx,
                    seg
                );
                assert!(
                    (seg.close - expected_close).abs() < 1e-9,
                    "K{} seg{} close 应为终点极点价: {:?}",
                    level.level,
                    seg.idx,
                    seg
                );
                assert!(
                    (seg.high - expected_open.max(expected_close)).abs() < 1e-9,
                    "K{} seg{} high 应为包络上沿: {:?}",
                    level.level,
                    seg.idx,
                    seg
                );
                assert!(
                    (seg.low - expected_open.min(expected_close)).abs() < 1e-9,
                    "K{} seg{} low 应为包络下沿: {:?}",
                    level.level,
                    seg.idx,
                    seg
                );
                checked += 1;
            }
            for w in level.unit_bars.windows(2) {
                let share = (w[0].high - w[1].high).abs() < 1e-9
                    || (w[0].low - w[1].low).abs() < 1e-9;
                assert!(
                    share,
                    "K{} 相邻单元未共享端点: {:?} -> {:?}",
                    level.level,
                    w[0],
                    w[1]
                );
            }
        }
        assert!(checked >= 4, "应至少检查 4 段已确认单元（实际 {checked}）");
    }

    /// 2026-12-26 方案 A + A1：
    /// 1) 保留 00b71d8b（不产出零跨度单元），相邻已确认单元不共享 H/L 时起点贴齐前一根同侧极值；
    /// 2) 进行中动态尾段（kn_unit_ohlcv）统一无上下影线包络并与前一根共享同侧极值。
    #[test]
    fn same_side_link_alignment_and_a1_no_wick_dynamic_tail() {
        let ub = |idx: i64, dir: i32, o: f64, h: f64, l: f64, c: f64| LevelUnitBar {
            idx,
            dir,
            x1: 0,
            x2: 1,
            open: o,
            high: h,
            low: l,
            close: c,
            volume: 1.0,
            confirm_x: 2,
        };
        // 000735 日线 K2 idx0→idx1 同向上行：idx1 低端贴齐 idx0.low 10.28，且保持无影线
        let prev = ub(0, 1, 10.28, 13.75, 10.28, 13.75);
        let (d, o, h, l, c, snapped) = kn_align_same_side_open(&prev, 1, 10.41, 12.46);
        assert!(snapped);
        assert_eq!((d, o, h, l, c), (1, 10.28, 12.46, 10.28, 12.46));
        // sz300085 越界场景：close=14.42 > prev.high=13.98 → 只能贴齐 prev.low=13.10
        let prev2 = ub(186, -1, 13.98, 13.98, 13.10, 13.10);
        let (d2, o2, h2, l2, c2, snapped2) = kn_align_same_side_open(&prev2, -1, 15.50, 14.42);
        assert!(snapped2);
        assert_eq!((d2, o2, h2, l2, c2), (1, 13.10, 14.42, 13.10, 14.42));
        // 已共享则原样返回
        let (_, _, _, _, _, snapped3) = kn_align_same_side_open(&prev, -1, 13.75, 11.00);
        assert!(!snapped3);

        // A1 进行中动态尾段：无上下影线 + 与前一根共享同侧极值
        let mut bars = vec![bar(0, 11.0, 10.28), bar(1, 12.8, 9.5), bar(2, 12.0, 11.2)];
        bars[2].close = 11.5;
        let up = kn_unit_ohlcv(&bars, 1, 0, 2, 11.49, 10.41, Some(&prev));
        assert_eq!((up.0, up.1, up.2, up.3), (10.28, 12.8, 10.28, 12.8));
        let dn = kn_unit_ohlcv(&bars, -1, 0, 2, 13.75, 13.20, Some(&prev));
        assert_eq!((dn.0, dn.1, dn.2, dn.3), (13.75, 13.75, 9.5, 9.5));
    }

    /// 000735 日线真实样本（前 60 根）：全层所有已确认单元与进行中动态尾段均满足
    /// 无零跨度 + 无上下影线 + 相邻单元至少共享一端（high 或 low）。
    #[test]
    fn real_000735_all_kn_units_no_wick_and_share_extreme() {
        let path = "D:/2/chan_month5/a_Data/.kline_cache/v2/000735/1d__src-protocol__mode-native__ft-0__fb-0__full.csv";
        let Ok(text) = std::fs::read_to_string(path) else {
            return;
        };
        let mut bars = Vec::new();
        for (line_no, raw) in text.lines().enumerate() {
            let line = raw.trim();
            if line.is_empty() || (line_no == 0 && line.to_ascii_lowercase().starts_with("time")) {
                continue;
            }
            let cols: Vec<&str> = line.split(',').map(|s| s.trim()).collect();
            if cols.len() < 5 {
                continue;
            }
            bars.push(KlineBar {
                idx: bars.len() as i32,
                time_ms: bars.len() as i64 * 86_400_000,
                time_text: cols[0].to_string(),
                open: cols[1].parse().unwrap(),
                high: cols[2].parse().unwrap(),
                low: cols[3].parse().unwrap(),
                close: cols[4].parse().unwrap(),
                volume: cols.get(5).and_then(|s| s.parse().ok()).unwrap_or(0.0),
                amount: 0.0,
                metrics: serde_json::Map::new(),
            });
            if bars.len() >= 120 {
                break;
            }
        }
        let pr = run_pipeline(&bars, &PipelineOptions::default());
        const EPS: f64 = 1e-9;
        let assert_no_wick = |tag: &str, u: &LevelUnitBar| {
            let bull = (u.open - u.low).abs() <= EPS && (u.close - u.high).abs() <= EPS;
            let bear = (u.open - u.high).abs() <= EPS && (u.close - u.low).abs() <= EPS;
            assert!(bull || bear, "{tag} 存在影线: {u:?}");
        };
        for level in &pr.levels {
            for u in &level.unit_bars {
                assert!(u.x2 > u.x1, "K{} 零跨度单元: {u:?}", level.level + 1);
                assert_no_wick(&format!("K{} idx{}", level.level + 1, u.idx), u);
            }
            for w in level.unit_bars.windows(2) {
                let share = (w[0].high - w[1].high).abs() <= EPS
                    || (w[0].low - w[1].low).abs() <= EPS;
                assert!(
                    share,
                    "K{} 相邻单元未共享极值: {:?} -> {:?}",
                    level.level + 1,
                    w[0],
                    w[1]
                );
            }
            if let Some(active) = &level.active_unit {
                assert_no_wick(&format!("K{} active", level.level + 1), active);
                if let Some(last) = level.unit_bars.last() {
                    let share = (last.high - active.high).abs() <= EPS
                        || (last.low - active.low).abs() <= EPS;
                    assert!(
                        share,
                        "K{} 末已确认与动态尾段未共享极值: {:?} -> {:?}",
                        level.level + 1,
                        last,
                        active
                    );
                }
            }
        }
        // 000735 K2（2026-12-26 tpole 调节口径）：首框 0..17 极点在 9（tpole > hx1），
        // idx=0 [0..9] (10.28→13.75)、idx=1 [9..17] (13.75→10.41)、idx=2 [17..21] (10.41→12.46)。
        let k2 = &pr.levels[1].unit_bars;
        assert_eq!((k2[0].x1, k2[0].x2), (0, 9));
        assert!((k2[0].low - 10.28).abs() <= EPS && (k2[0].high - 13.75).abs() <= EPS);
        assert_eq!((k2[1].x1, k2[1].x2, k2[1].dir), (9, 17, -1));
        assert!((k2[1].high - 13.75).abs() <= EPS && (k2[1].low - 10.41).abs() <= EPS);
        assert_eq!((k2[2].x1, k2[2].x2, k2[2].dir), (17, 21, 1));
        assert!((k2[2].low - 10.41).abs() <= EPS && (k2[2].high - 12.46).abs() <= EPS);
    }

    /// 300418 日线真实样本（2026-12-26 用户确认）：
    /// - idx=13：出生门槛计入 K1 动态单元，K2 十字快照已有 idx=0 [0..13] (24.36/85.00/24.36/85.00)；
    /// - idx=27：K2 idx=0 确认且时间右沿缩回 tpole=12（H/L 仍扫 [0..26]），idx=1 从 12 起笔 [12..27] (85.00→60.80)。
    #[test]
    fn real_300418_idx13_birth_and_idx27_tpole_adjust() {
        let path = "D:/2/chan_month5/a_Data/.kline_cache/v2/300418/1d__src-protocol__mode-native__ft-0__fb-0__full.csv";
        let Ok(text) = std::fs::read_to_string(path) else {
            return;
        };
        let mut bars = Vec::new();
        for (line_no, raw) in text.lines().enumerate() {
            let line = raw.trim();
            if line.is_empty() || (line_no == 0 && line.to_ascii_lowercase().starts_with("time")) {
                continue;
            }
            let cols: Vec<&str> = line.split(',').map(|s| s.trim()).collect();
            if cols.len() < 5 {
                continue;
            }
            bars.push(KlineBar {
                idx: bars.len() as i32,
                time_ms: bars.len() as i64 * 86_400_000,
                time_text: cols[0].to_string(),
                open: cols[1].parse().unwrap(),
                high: cols[2].parse().unwrap(),
                low: cols[3].parse().unwrap(),
                close: cols[4].parse().unwrap(),
                volume: cols.get(5).and_then(|s| s.parse().ok()).unwrap_or(0.0),
                amount: 0.0,
                metrics: serde_json::Map::new(),
            });
            if bars.len() >= 32 {
                break;
            }
        }
        const EPS: f64 = 1e-9;
        let opt = PipelineOptions::default();

        let p13 = run_pipeline(&bars[..14], &opt);
        let s13 = &p13.bar_level_snaps[13][1];
        assert_eq!(s13.unit_idx, Some(0));
        assert_eq!((s13.unit_x1, s13.unit_x2), (0, 13));
        assert!((s13.unit_low - 24.36).abs() <= EPS && (s13.unit_high - 85.0).abs() <= EPS);
        assert!((s13.unit_open - 24.36).abs() <= EPS && (s13.unit_close - 85.0).abs() <= EPS);

        let p27 = run_pipeline(&bars[..28], &opt);
        let k2 = &p27.levels[1];
        // 2026-12-26 真正全层同构：K1 idx=0 为 [0..12] 承载 TOP 极点 85.00（K0 idx=12），
        // 即首构建线起点位于父层首根单元 u0 上 → 取消 K2 首框合成，直接用首构建线生成 K2 idx=0 [12..27]。
        assert_eq!(k2.unit_bars.len(), 0);
        let a0 = k2.active_unit.as_ref().expect("K2 idx=0 应直接走 K1 首构建线");
        assert_eq!((a0.idx, a0.x1, a0.x2, a0.dir), (0, 12, 27, -1));
        assert!((a0.open - 85.0).abs() <= EPS && (a0.high - 85.0).abs() <= EPS);
        assert!((a0.low - 60.80).abs() <= EPS && (a0.close - 60.80).abs() <= EPS);
    }

    #[test]
    fn snapshots_frozen_per_bar_no_future() {
        // 前缀重放：任意前缀的 LevelSnap 与全量逐字段一致（逐K当下冻结，无未来函数）
        let bars = zigzag(40);
        let full = run_pipeline(&bars, &PipelineOptions::default());
        for cut in [10usize, 20, 30] {
            let part = run_pipeline(&bars[..cut], &PipelineOptions::default());
            for i in 0..cut {
                let a = &full.bar_level_snaps[i];
                let b = &part.bar_level_snaps[i];
                let common = a.len().min(b.len());
                for li in 0..common {
                    assert_eq!(
                        a[li], b[li],
                        "bar {i} level {li} LevelSnap 前缀重放不一致"
                    );
                }
            }
        }
    }

    #[test]
    fn validity_check_rejects_inverted_pair() {
        // 顶极值低于底极值：开启校验时不成段
        let bars = vec![
            bar(0, 20.0, 19.0),
            bar(1, 18.0, 17.0), // 底分型中组(高低都低于两侧)
            bar(2, 19.0, 18.5),
            bar(3, 16.0, 15.0), // 直落
            bar(4, 16.5, 15.5), // 顶分型中组候选(极值 16.5 < 底极值 17.0)
            bar(5, 14.0, 13.0),
        ];
        let with_check = run_pipeline(
            &bars,
            &PipelineOptions {
                validity_check: true,
                ..PipelineOptions::default()
            },
        );
        let without_check = run_pipeline(
            &bars,
            &PipelineOptions {
                validity_check: false,
                ..PipelineOptions::default()
            },
        );
        let pair_count = |pr: &PipelineResult| pr.levels[0].segments.len();
        assert!(pair_count(&with_check) <= pair_count(&without_check));
    }

    #[test]
    fn levels_exhaust_until_no_more() {
        let bars = zigzag(300);
        let pr = run_pipeline(&bars, &PipelineOptions::default());
        // 层数有限且最高层无产出段（穷尽）
        assert!(pr.levels.len() < 16);
        if let Some(top) = pr.levels.last() {
            // 最高层要么无段（穷尽终止），要么是刚建仍在积累
            assert!(top.segments.len() <= 1 || pr.levels.len() == 16);
        }
    }

    /// 以 test 数据结构为例：底分型(低8)确认后第4根 K(11/7.5) 命中上升截断 →
    /// 左框K2(10.5/9.5)=顶分型中组当步确认，上升段终点=左框峰值K2（非截断K）
    #[ignore = "2026-11-17 口径变更：首分型前禁截断 + 两元素分型，原断言基于旧截断行为，待用户裁决"]
    #[test]
    fn up_truncation_confirms_top_at_fourth_bar() {
        let bars = vec![
            bar(0, 10.0, 9.0),
            bar(1, 9.0, 8.0),   // 底分型中组（最低点8）
            bar(2, 10.5, 9.5),  // 底分型确认元素=左框
            bar(3, 11.0, 7.5),  // 第4根：高>=10.5 且 低<8 → 上升截断
            bar(4, 10.2, 9.2),
        ];
        let pr = run_pipeline(&bars, &PipelineOptions::default());
        let l1 = &pr.levels[0];
        let trunc: Vec<_> = l1.confirms.iter().filter(|c| c.truncated).collect();
        assert_eq!(trunc.len(), 1, "应有且仅有一次截断确认: {:?}", l1.confirms);
        let t = trunc[0];
        assert_eq!(t.fx, "TOP");
        assert_eq!(t.x, 3); // 确认落在第4根当步
        assert_eq!((t.fractal_x1, t.fractal_x2), (2, 2)); // 中组=左框K2
        assert!((t.fractal_high - 10.5).abs() < 1e-9); // 左框高低未被截断K改写
        assert!((t.fractal_low - 9.5).abs() < 1e-9);
        assert_eq!(t.pole_x, 2);
        assert!(t.used, "截断顶分型应用作段端点");
        // 上升段：底分型极点K1 → 左框峰值K2（终点不落在截断K3上）
        let up_seg = l1
            .segments
            .iter()
            .find(|s| s.dir == 1)
            .expect("应有上升段");
        assert_eq!(up_seg.begin_pole_x, 1);
        assert_eq!(up_seg.end_pole_x, 2);
        // 截断K独立成组：合并框链中 K3 起新框（监控范围>=第四根）
        assert!(l1
            .combine_frames
            .iter()
            .any(|f| f.x1 == 3), "截断K应强制断开成新组: {:?}", l1.combine_frames);
    }

    /// 开关关闭 → 旧行为：暴力反转K被吸收，无截断确认（对照排查用）
    #[test]
    fn truncation_off_keeps_legacy_absorb() {
        let bars = vec![
            bar(0, 10.0, 9.0),
            bar(1, 9.0, 8.0),
            bar(2, 10.5, 9.5),
            bar(3, 11.0, 7.5),
            bar(4, 10.2, 9.2),
        ];
        let pr = run_pipeline(
            &bars,
            &PipelineOptions {
                truncation_check: false,
                ..PipelineOptions::default()
            },
        );
        let l1 = &pr.levels[0];
        assert!(l1.confirms.iter().all(|c| !c.truncated));
        // K3 被吸收进左框（框高改写为11），不另起新框
        assert!(l1.combine_frames.iter().all(|f| f.x1 != 3));
    }

    /// 下降截断镜像：顶分型(高11)确认后，第4根低<=左框低 且 高>11 → 底分型截断确认
    #[ignore = "2026-11-17 口径变更：首分型前禁截断 + 两元素分型，原断言基于旧截断行为，待用户裁决"]
    #[test]
    fn down_truncation_mirror_confirms_bottom() {
        let bars = vec![
            bar(0, 10.0, 9.0),
            bar(1, 11.0, 10.5), // 顶分型中组（最高点11）
            bar(2, 9.5, 8.5),   // 顶分型确认元素=左框
            bar(3, 11.5, 8.0),  // 第4根：低<=8.5 且 高>11 → 下降截断
            bar(4, 9.8, 9.0),
        ];
        let pr = run_pipeline(&bars, &PipelineOptions::default());
        let l1 = &pr.levels[0];
        let trunc: Vec<_> = l1.confirms.iter().filter(|c| c.truncated).collect();
        assert_eq!(trunc.len(), 1, "应有且仅有一次截断确认: {:?}", l1.confirms);
        let t = trunc[0];
        assert_eq!(t.fx, "BOTTOM");
        assert_eq!(t.x, 3);
        assert_eq!((t.fractal_x1, t.fractal_x2), (2, 2));
        assert!((t.fractal_high - 9.5).abs() < 1e-9);
        assert!((t.fractal_low - 8.5).abs() < 1e-9);
        // 下降段：顶分型极点K1 → 左框谷值K2
        let down_seg = l1
            .segments
            .iter()
            .find(|s| s.dir == -1)
            .expect("应有下降段");
        assert_eq!(down_seg.begin_pole_x, 1);
        assert_eq!(down_seg.end_pole_x, 2);
    }

    /// 含截断行情的前缀重放一致性：逐K当下冻结、无未来函数（LevelSnap 逐字段相等）
    #[test]
    fn truncation_snapshots_frozen_no_future() {
        let mut bars = vec![
            bar(0, 10.0, 9.0),
            bar(1, 9.0, 8.0),
            bar(2, 10.5, 9.5),
            bar(3, 11.0, 7.5), // 上升截断
        ];
        bars.extend(zigzag(36).into_iter().skip(4));
        let bars: Vec<KlineBar> = bars
            .into_iter()
            .enumerate()
            .map(|(i, mut b)| {
                b.idx = i as i32;
                b
            })
            .collect();
        let full = run_pipeline(&bars, &PipelineOptions::default());
        for cut in [4usize, 5, 10, 20, 30] {
            let part = run_pipeline(&bars[..cut], &PipelineOptions::default());
            for i in 0..cut {
                let a = &full.bar_level_snaps[i];
                let b = &part.bar_level_snaps[i];
                let common = a.len().min(b.len());
                for li in 0..common {
                    assert_eq!(a[li], b[li], "bar {i} level {li} 截断前缀重放不一致");
                }
            }
            // 确认历史前缀也一致（冻结不回写）
            let fc = &full.levels[0].confirms;
            let pc = &part.levels[0].confirms;
            for (j, c) in pc.iter().enumerate() {
                assert_eq!(c.x, fc[j].x);
                assert_eq!(c.fx, fc[j].fx);
                assert_eq!(c.truncated, fc[j].truncated);
            }
        }
    }

    #[test]
    fn all_levels_have_segment_policy() {
        let bars = zigzag(80);
        let pr = run_pipeline(&bars, &PipelineOptions::default());
        for lv in &pr.levels {
            assert!(
                lv.segment_policy == "seed"
                    || lv.segment_policy == "retained"
                    || lv.segment_policy == "pending", // 旧 JSON 兼容值
                "level {} policy={}",
                lv.level,
                lv.segment_policy
            );
        }
    }

    /// 首分型成立之前不做截断（2026-11-17 用户口径）
    ///
    /// 旧行为：第二框严格包含种子 → 当场冻结左框 TOP/BOTTOM、第二框抬价断开，
    /// 两根数据就能产出「截断确认 + 首段」。新口径：只按普通建组，包含形态由
    /// 两元素判不出分型 → 两组都 UNKNOWN、不成段。
    #[test]
    fn seed_contain_no_trunc_before_first_fractal_pipeline() {
        let bars = vec![bar(0, 10.0, 9.0), bar(1, 12.0, 8.5)];
        let pr = run_pipeline(&bars, &PipelineOptions::default());
        let l1 = &pr.levels[0];
        assert!(
            l1.confirms.iter().all(|c| !c.truncated),
            "首分型前不应出现截断确认"
        );
        assert!(l1.segments.is_empty(), "两根不足以成段");

        let bars_up = vec![bar(0, 10.0, 9.0), bar(1, 10.5, 7.0)];
        let pr_up = run_pipeline(&bars_up, &PipelineOptions::default());
        assert!(pr_up.levels[0].segments.is_empty());
        assert!(pr_up.levels[0].confirms.iter().all(|c| !c.truncated));
    }

    /// 两元素分型（首分型前）：两根「双低」就能判顶分型并产出首确认
    #[test]
    fn pair_fx_before_first_fractal_pipeline() {
        let bars = vec![bar(0, 11.0, 10.0), bar(1, 9.0, 8.0)];
        let pr = run_pipeline(&bars, &PipelineOptions::default());
        let l1 = &pr.levels[0];
        let first = l1.confirms.first().expect("两根双低应判出首分型");
        assert_eq!(first.fx, "TOP");
        assert!(!first.truncated, "这是两元素分型，不是截断");
    }

    /// 全层同构：UNKNOWN 时 leave_dir 对照末组 hn,ln（非仅 group1）
    #[ignore = "2026-11-17 口径变更：首分型前禁截断 + 两元素分型，原断言基于旧截断行为，待用户裁决"]
    #[test]
    fn seed_leave_dir_d2_before_first_fx_isomorphic() {
        // group0 后下行离开 → leave_dir=-1；尚未第三组 → 仍 UNKNOWN
        let bars = vec![
            bar(0, 10.0, 9.0), // 种子
            bar(1, 8.5, 7.5), // group1 Down sit2
        ];
        let pr = run_pipeline(&bars, &PipelineOptions::default());
        assert!(!pr.bar_level_snaps.is_empty());
        let s0 = &pr.bar_level_snaps[0][0];
        assert_eq!(s0.first_fx_state, "UNKNOWN");
        assert_eq!(s0.seed_leave_dir, 0, "仅 group0 不画开口");
        assert_eq!(s0.seed_box_seq, 0);

        let s1 = &pr.bar_level_snaps[1][0];
        assert_eq!(s1.first_fx_state, "UNKNOWN");
        assert_eq!(s1.seed_leave_dir, -1, "离开种子 Down sit2");
        assert_eq!(s1.seed_box_x1, 0);
        assert_eq!(s1.seed_box_x2, 0);

        // 第一框含第二框 → leave_dir=0
        let bars_in = vec![bar(0, 10.0, 8.0), bar(1, 9.5, 8.5)];
        let pr_in = run_pipeline(&bars_in, &PipelineOptions::default());
        let s_in = &pr_in.bar_level_snaps[1][0];
        assert_eq!(s_in.seed_leave_dir, 0, "第一含第二不画第一条虚线");

        // 语义：对照末组 hn（与仅对照 g1 区分）：末组 sit2 而「假想 g1 sit1」时取末组
        assert_eq!(
            crate::engine::seed_leave_dir(10.0, 9.0, 11.0, 10.0),
            1,
            "假想 g1 sit1"
        );
        assert_eq!(
            crate::engine::seed_leave_dir(10.0, 9.0, 8.5, 7.5),
            -1,
            "末组 sit2 → leave_dir 应以末组为准"
        );

        // 长序列：凡 UNKNOWN 且 leave_dir≠0 的层，口径一致（|dir|==1）
        let long = zigzag(100);
        let pr2 = run_pipeline(&long, &PipelineOptions::default());
        for (bi, snaps) in pr2.bar_level_snaps.iter().enumerate() {
            for (li, s) in snaps.iter().enumerate() {
                if s.first_fx_state == "UNKNOWN" && s.seed_leave_dir != 0 {
                    assert!(
                        s.seed_leave_dir == 1 || s.seed_leave_dir == -1,
                        "bar{bi} L{li} leave_dir={}",
                        s.seed_leave_dir
                    );
                    assert_eq!(s.seed_box_seq, 0);
                    assert!(!s.seed_confirmed);
                }
                if s.seed_confirmed {
                    assert_eq!(s.seed_leave_dir, 0, "确认后 leave_dir 清零 bar{bi} L{li}");
                }
            }
        }
    }

    /// 口径 A：首两单元不做包含 → 两组各 1；首分型确认后种子框冻结 + A→B 入库
    #[test]
    fn seed_box_first_seg_confirm_and_endpoints() {
        // 构造：K0 三根形成 group0/1/2，中组出分型 → Action::First
        let bars = vec![
            bar(0, 10.0, 9.0),  // group0 种子
            bar(1, 8.5, 7.5),  // group1（不与种子合并）
            bar(2, 11.0, 10.0), // group2 → mid(group1) 底分型（低点更低）
            bar(3, 12.0, 11.0),
            bar(4, 9.0, 8.0),
            bar(5, 13.0, 12.0),
            bar(6, 8.0, 7.0),
            bar(7, 14.0, 13.0),
            bar(8, 7.5, 6.5),
            bar(9, 15.0, 14.0),
        ];
        let pr = run_pipeline(&bars, &PipelineOptions::default());
        let l1 = &pr.levels[0];
        assert!(
            !l1.segments.is_empty(),
            "首分型确认应产出 A→B 首段"
        );
        let seg0 = &l1.segments[0];
        assert!(!seg0.is_promoted_default);
        assert!(!seg0.is_bootstrap);
        // 末态快照：种子已确认，A/B 就绪
        let last = pr.bar_level_snaps.last().expect("有快照");
        let s0 = &last[0];
        assert!(s0.seed_confirmed, "确认后种子框确定态");
        assert_eq!(s0.first_fx_state, "CONFIRM");
        assert!(s0.draw_a_x >= 0, "A=种子极值");
        assert!(s0.draw_b_x >= 0, "B=首分型极值");
        assert_eq!(s0.seed_box_seq, 0);
        // 引擎首两单元独立
        assert!(
            l1.combine_frames.len() >= 2,
            "至少两组（种子+次元素）"
        );
        if l1.combine_frames.len() >= 2 {
            assert_eq!(l1.combine_frames[0].count, 1, "种子框单元素");
        }
    }

    /// seed_skip_first：两单元强制两组
    #[ignore = "2026-11-17 口径变更：首分型前禁截断 + 两元素分型，原断言基于旧截断行为，待用户裁决"]
    #[test]
    fn seed_skip_first_two_units_two_groups() {
        let mut eng = CombineEngine::new();
        assert!(eng.seed_skip_first);
        let u0 = MergeUnit {
            uid: 0,
            x1: 0,
            x2: 0,
            high: 10.0,
            low: 9.0,
        };
        let u1 = MergeUnit {
            uid: 1,
            x1: 1,
            x2: 1,
            high: 9.5,
            low: 8.5, // 本可被包含，但种子模式跳过
        };
        assert!(eng.feed(&u0).is_none());
        assert!(eng.feed(&u1).is_none());
        assert_eq!(eng.groups().len(), 2);
        assert_eq!(eng.groups()[0].unit_count, 1);
        assert_eq!(eng.groups()[1].unit_count, 1);
    }

    /// 全层同构：Kn 确认的 trigger 必须是已永久冻结的 K(n-1) 单元
    /// （禁止用行进中下层探测提前确认）。
    fn assert_upper_confirms_use_frozen_lower(pr: &PipelineResult) {
        for li in 1..pr.levels.len() {
            let lower = &pr.levels[li - 1];
            let upper = &pr.levels[li];
            for c in &upper.confirms {
                let u = lower
                    .unit_bars
                    .iter()
                    .find(|u| u.idx == c.trigger_uid)
                    .unwrap_or_else(|| {
                        panic!(
                            "K{} 确认 x={} trigger_uid={} 在 K{} 冻结单元中不存在（疑似行进中探测）",
                            upper.level, c.x, c.trigger_uid, lower.level
                        )
                    });
                assert!(
                    u.confirm_x <= c.x,
                    "K{} 确认 x={} 早于触发单元 K{}#{} 的冻结步 confirm_x={}（禁止未确认下层参与上层）",
                    upper.level,
                    c.x,
                    lower.level,
                    u.idx,
                    u.confirm_x
                );
            }
        }
    }

    #[test]
    fn upper_confirm_requires_frozen_lower_unit_zigzag() {
        let bars = zigzag(120);
        let pr = run_pipeline(
            &bars,
            &PipelineOptions {
                truncation_check: false,
                ..PipelineOptions::default()
            },
        );
        if pr.levels.len() >= 2 {
            assert_upper_confirms_use_frozen_lower(&pr);
        }
    }

    /// 实盘样本：旧方案A 会在 K1 未冻结时提前确认 K2（如 10:37 用进行中 K1#93）。
    #[test]
    fn upper_confirm_requires_frozen_lower_unit_688687() {
        let data_root = std::path::Path::new(env!("CARGO_MANIFEST_DIR")).join("../../../a_Data");
        if !data_root.join("688687").exists() {
            eprintln!("skip: a_Data/688687 不存在");
            return;
        }
        let root = crate::resolve_data_root(Some(data_root.to_str().unwrap()));
        let bars = crate::load_klines(
            &root,
            "688687",
            "2024/01/01 09:30:00",
            "2024/01/30 15:00:00",
            crate::KlinePeriod::M1,
        )
        .expect("load 688687");
        let pr = run_pipeline(
            &bars,
            &PipelineOptions {
                truncation_check: false,
                ..PipelineOptions::default()
            },
        );
        assert!(pr.levels.len() >= 2);
        // 旧行为对照锚点：K2 顶曾在 x=307、trigger=未冻结的 K1#93
        if let Some(c) = pr.levels[1].confirms.iter().find(|c| c.pole_x == 303) {
            if let Some(u) = pr.levels[0].unit_bars.iter().find(|u| u.idx == c.trigger_uid) {
                assert!(
                    u.confirm_x <= c.x,
                    "回归锚点：K2 顶 pole=303 确认 x={} 不得早于触发 K1#{} 冻结 confirm_x={}",
                    c.x,
                    u.idx,
                    u.confirm_x
                );
            }
        }
        assert_upper_confirms_use_frozen_lower(&pr);
    }

    /// Kn 开盘价：上升取起点底分型最低价，下降取起点顶分型最高价；
    /// 故意污染 bars[].open，防止回归到「用极点 K 的 open/low」。
    #[test]
    fn kn_open_uses_begin_fractal_extreme_not_bar_open() {
        let mut bars = zigzag(80);
        for b in &mut bars {
            b.open = 1.23; // 与分型高低无关
        }
        let pr = run_pipeline(&bars, &PipelineOptions::default());
        // 首框合成段（2026-11-28 用户确认）：开盘 = 首框内第一个输入单元的开，不是起点分型极值。
        // 识别：idx=0 且起止分型框相同（分型就盖在合并框 idx=0 上）。
        let is_head = |s: &LevelSegment| {
            s.idx == 0
                && s.begin_fractal_x1 == s.end_fractal_x1
                && s.begin_fractal_x2 == s.end_fractal_x2
        };
        for lv in &pr.levels {
            for s in &lv.segments {
                if is_head(s) {
                    continue;
                }
                let expect = if s.dir > 0 {
                    s.begin_fractal_low
                } else {
                    s.begin_fractal_high
                };
                assert!(
                    (s.open - expect).abs() < 1e-9,
                    "K{} seg#{} open={} 应为起点分型极值 {}（dir={}）",
                    lv.level,
                    s.idx,
                    s.open,
                    expect,
                    s.dir
                );
            }
            for u in &lv.unit_bars {
                let seg = lv
                    .segments
                    .iter()
                    .find(|s| s.idx == u.idx)
                    .expect("unit_bar 应对齐已冻结段");
                if is_head(seg) {
                    continue;
                }
                let expect = if seg.dir > 0 {
                    seg.begin_fractal_low
                } else {
                    seg.begin_fractal_high
                };
                assert!(
                    (u.open - expect).abs() < 1e-9,
                    "K{} unit#{} open={} 应为起点分型极值 {}",
                    lv.level,
                    u.idx,
                    u.open,
                    expect
                );
            }
            if let Some(u) = &lv.active_unit {
                let expect = if u.dir > 0 {
                    lv.confirms
                        .iter()
                        .rev()
                        .find(|c| c.used && c.fx == "BOTTOM")
                        .map(|c| c.fractal_low)
                } else {
                    lv.confirms
                        .iter()
                        .rev()
                        .find(|c| c.used && c.fx == "TOP")
                        .map(|c| c.fractal_high)
                };
                if let Some(e) = expect {
                    assert!(
                        (u.open - e).abs() < 1e-9,
                        "K{} active#{} open={} 应为锚点分型极值 {}",
                        lv.level,
                        u.idx,
                        u.open,
                        e
                    );
                }
            }
        }
    }

    /// 回归（2026-11-28 按新口径改为规则断言，不再钉死旧结构的 idx/价位）：
    /// 002003 进行中 K1 单元的段身从起点极点的**下一根**起算——高/低/收只取段身并与开盘合成，
    /// 极点 K 自己的高低不得污染（原用例：11:08 极点 K 低价 11.84 不得进入 low）。
    #[test]
    fn kn_body_excludes_begin_pole_bar_002003() {
        let data_root = std::path::Path::new(env!("CARGO_MANIFEST_DIR")).join("../../../a_Data");
        if !data_root.join("002003").exists() {
            eprintln!("skip: a_Data/002003 不存在");
            return;
        }
        let root = crate::resolve_data_root(Some(data_root.to_str().unwrap()));
        let bars = crate::load_klines(
            &root,
            "002003",
            "2004/07/19 10:47:00",
            "2004/07/19 11:11:00",
            crate::KlinePeriod::M1,
        )
        .expect("load 002003");
        let pr = run_pipeline(&bars, &PipelineOptions::default());
        let l0 = &pr.levels[0];
        let u = l0.active_unit.as_ref().expect("应有进行中 K1");
        let last_seg = l0.segments.last().expect("应已有确认段");
        let last_ub = l0.unit_bars.last().expect("应已有冻结单元");
        assert_eq!(u.idx, last_ub.idx + 1, "进行中单元 idx = 末冻结单元 + 1");
        assert_eq!(u.x1, last_ub.x2, "进行中单元起点 = 末冻结单元终点");
        assert_eq!(u.x2, (bars.len() - 1) as i32);
        let head = last_seg.idx == 0
            && last_seg.begin_fractal_x1 == last_seg.end_fractal_x1
            && last_seg.begin_fractal_x2 == last_seg.end_fractal_x2;
        if !head {
            let open = if u.dir < 0 { last_seg.end_fractal_high } else { last_seg.end_fractal_low };
            assert!((u.open - open).abs() < 1e-9, "开盘 = 起点分型极值 open={} 期望 {}", u.open, open);
        }
        let x1 = u.x1 as usize;
        let x2 = u.x2 as usize;
        let (mut hi, mut lo) = (u.open, u.open);
        for b in &bars[x1 + 1..=x2] {
            hi = hi.max(b.high);
            lo = lo.min(b.low);
        }
        assert!((u.high - hi).abs() < 1e-9, "高 = 段身最高与开盘取大 high={} 期望 {}", u.high, hi);
        assert!((u.low - lo).abs() < 1e-9, "低 = 段身最低与开盘取小 low={} 期望 {}", u.low, lo);
        assert!((u.close - bars[x2].close).abs() < 1e-9, "收 = 末根收盘");
        if x2 > x1 && bars[x1].low < lo - 1e-9 {
            assert!(u.low > bars[x1].low, "极点 K 低价 {} 不得污染", bars[x1].low);
        }
        let snap = &pr.bar_level_snaps.last().unwrap()[0];
        assert!((snap.unit_open - u.open).abs() < 1e-9);
        assert!((snap.unit_low - u.low).abs() < 1e-9);
        assert!((snap.unit_close - u.close).abs() < 1e-9);
    }

    /// 回归：002003 动态末组 leave 与展示轨 sit1 对齐（K0=19）
    #[ignore = "2026-11-17 口径变更：首分型前包含先合并 + 两元素分型，002003 展示轨断言待裁决"]
    #[test]
    fn seed_leave_dynamic_pending_aligns_display_002003() {
        use crate::combine::{build_k1_combine_frames_with, build_kline_combine_bundle_with};
        use crate::engine::seed_leave_dir;
        let data_root =
            std::path::Path::new(env!("CARGO_MANIFEST_DIR")).join("../../../a_Data");
        if !data_root.join("002003").exists() {
            eprintln!("skip: a_Data/002003 不存在");
            return;
        }
        let root = crate::resolve_data_root(Some(data_root.to_str().unwrap()));
        let bars = crate::load_klines(
            &root,
            "002003",
            "2004/07/19 10:47:00",
            "2004/07/20 13:09:00",
            crate::KlinePeriod::M1,
        )
        .expect("load 002003");
        let as_of = 19usize;
        let prefix = &bars[..=as_of];
        let opt = PipelineOptions::default();
        let pr = run_pipeline(prefix, &opt);
        let bundle = build_kline_combine_bundle_with(prefix, &opt);
        let vu = bundle.level_virtual_units.first().cloned().unwrap_or_default();
        let disp = build_k1_combine_frames_with(prefix, &vu, true, true);
        assert!(disp.len() >= 2);
        let d0 = &disp[0];
        let dn = disp.last().unwrap();
        let disp_leave = seed_leave_dir(d0.high, d0.low, dn.high, dn.low);
        assert_eq!(disp_leave, 1, "展示轨 K1合并@19 应 sit1");
        assert!(pr.bar_level_snaps[as_of].len() > 1);
        let snap = &pr.bar_level_snaps[as_of][1];
        assert_eq!(snap.first_fx_state, "UNKNOWN");
        assert_eq!(
            snap.seed_leave_dir, 1,
            "动态末组 probe 后 leave 应与展示轨对齐"
        );
    }

    // ========== 预锚动态单元（层级早生成，默认开）==========

    /// 结构层 0：bar 0 起即有预锚动态单元 idx=0；首确认当根由冻结段 idx=0 接管，
    /// 同根结构层 1 出现预锚动态单元 idx=0；转正不重复 push。
    #[ignore = "2026-11-17 口径变更：首分型前禁截断 + 两元素分型，原断言基于旧截断行为，待用户裁决"]
    #[test]
    fn pre_anchor_unit_from_bar0_and_first_confirm_handoff() {
        let bars = vec![
            bar(0, 10.0, 9.0),
            bar(1, 9.0, 8.0),  // 底分型中组
            bar(2, 10.5, 9.5), // 底分型确认当根
            bar(3, 9.5, 8.5),
        ];
        let pr = run_pipeline(&bars, &PipelineOptions::default());

        // bar 0：只有结构层 0；预锚动态单元 idx=0，区间 [0,0]
        assert_eq!(pr.bar_level_snaps[0].len(), 1);
        let s0 = &pr.bar_level_snaps[0][0];
        assert_eq!(s0.unit_idx, Some(0), "bar0 应有预锚动态单元");
        assert_eq!((s0.unit_x1, s0.unit_x2), (0, 0));
        assert_eq!(s0.unit_dir, 1, "仅一组时首根阳线兜底为向上首段");
        assert!(!s0.seed_confirmed);
        // 单根区间 [0,0]：high=最高 high，low=最低 low。
        assert_eq!(s0.unit_open, 9.0);
        assert_eq!(s0.unit_high, 10.0);
        assert_eq!(s0.unit_low, 9.0);
        assert_eq!(s0.unit_close, 10.0);
        assert_eq!(s0.unit_volume, 1.0);

        // bar 1（首确认前）：仍是同一预锚单元 idx=0，末端跟到当根；
        // 第二组向下离开种子 → 方向翻为 -1（动态期允许随结构修正）
        let s1 = &pr.bar_level_snaps[1][0];
        assert_eq!(s1.unit_idx, Some(0));
        assert_eq!(s1.unit_x2, 1);
        assert_eq!(s1.unit_dir, -1);
        // 预锚末形态与首确认段起点/方向同口径（A 点=种子极点）
        assert_eq!(s1.unit_x1, pr.levels[0].segments[0].begin_pole_x);
        assert_eq!(s1.unit_dir, pr.levels[0].segments[0].dir);
        // 真实高低：区间 [0,1] → high=max(10,9)=10，low=min(9,8)=8。
        assert_eq!(s1.unit_open, 10.0);
        assert_eq!(s1.unit_high, 10.0);
        assert_eq!(s1.unit_low, 8.0);
        assert_eq!(s1.unit_close, 9.0);
        assert_eq!(s1.unit_volume, 2.0);

        // 首确认当根 bar 2：结构层 0 冻结段 idx=0；结构层 1 同根出现预锚 idx=0
        let s2 = &pr.bar_level_snaps[2];
        assert!(s2.len() >= 2, "首确认当根应创建结构层 1");
        assert_eq!(pr.levels[0].segments[0].idx, 0);
        assert_eq!(pr.levels[0].unit_bars[0].confirm_x, 2);
        assert_eq!(s2[1].unit_idx, Some(0), "K2 预锚动态单元应在首确认同根出现");
        assert_eq!(s2[1].unit_dir, -1);
        // 全层同构的真实高低：level1 的 g0 为首个 level0 单元 [0,1]，begin_pole=0，end_x=2。
        assert_eq!(s2[1].unit_open, 10.0);
        assert_eq!(s2[1].unit_high, 10.5);
        assert_eq!(s2[1].unit_low, 8.0);
        assert_eq!(s2[1].unit_close, 10.5);
        assert_eq!(s2[1].unit_volume, 3.0);

        // 确认段沿用段身口径：low=min(body low, open)=min(8,10)=8。
        assert_eq!(pr.levels[0].unit_bars[0].low, 8.0);
        assert_eq!(pr.levels[0].segments[0].low, 8.0);

        // 转正无重复：unit_bars 中 idx=0 只出现一次；末根进行中单元编号=已冻结段数
        assert_eq!(
            pr.levels[0].unit_bars.iter().filter(|u| u.idx == 0).count(),
            1,
            "预锚单元转正不得重复 push idx=0"
        );
        assert_eq!(
            pr.levels[0].active_unit.as_ref().map(|u| u.idx),
            Some(pr.levels[0].segments.len() as i64)
        );
        for (i, seg) in pr.levels[0].segments.iter().enumerate() {
            assert_eq!(seg.idx, i as i64, "段编号应从 0 连续");
        }
    }

    /// 开关关闭：完全回到经典口径（首确认前无动态单元，无预锚层）。
    #[ignore = "2026-11-17 口径变更：首分型前禁截断 + 两元素分型，原断言基于旧截断行为，待用户裁决"]
    #[test]
    fn early_dynamic_unit_off_restores_classic() {
        let bars = vec![
            bar(0, 10.0, 9.0),
            bar(1, 9.0, 8.0),
            bar(2, 10.5, 9.5),
            bar(3, 9.5, 8.5),
        ];
        let off = run_pipeline(
            &bars,
            &PipelineOptions {
                early_dynamic_unit: false,
                ..PipelineOptions::default()
            },
        );
        // bar 0 / 首确认前：无任何动态单元
        assert_eq!(off.bar_level_snaps[0][0].unit_idx, None);
        assert_eq!(off.bar_level_snaps[1][0].unit_idx, None);
        // 首确认当根：结构层 0 为刚冻结段；结构层 1 无预锚单元
        let s2 = &off.bar_level_snaps[2];
        assert_eq!(s2[0].unit_idx, Some(0));
        assert_eq!(s2[1].unit_idx, None, "关闭后结构层 1 不得出现预锚单元");

        // 开关只影响动态展示，不写永久结构：段/单元与开启时一致
        let on = run_pipeline(&bars, &PipelineOptions::default());
        assert_eq!(on.levels[0].segments.len(), off.levels[0].segments.len());
        assert_eq!(on.levels[0].unit_bars.len(), off.levels[0].unit_bars.len());
        for (a, b) in on.levels[0].segments.iter().zip(&off.levels[0].segments) {
            assert_eq!(a.idx, b.idx);
            assert_eq!(a.dir, b.dir);
            assert_eq!((a.begin_pole_x, a.end_pole_x), (b.begin_pole_x, b.end_pole_x));
        }
        // 开关只影响动态展示：确认单元的 OHLCV 也必须逐项一致
        for (a, b) in on.levels[0].unit_bars.iter().zip(&off.levels[0].unit_bars) {
            assert_eq!(
                (a.open, a.high, a.low, a.close, a.volume),
                (b.open, b.high, b.low, b.close, b.volume)
            );
        }
    }

    /// 递归：结构层 1 首个确认当根，结构层 1 冻结段 idx=0，结构层 2 出现预锚 idx=0。
    ///
    /// 2026-11-17 用户口径「首分型前禁用截断 + 两元素分型」落地后，本用例暂不成立：
    /// zigzag 120/240/600 下结构层 1 首确认消失（两元素覆盖不了包含形态）。
    /// 用户已知悉并接受该代价，故先 ignore；若后续要恢复 L1 递归，需另设兜底口径。
    #[ignore = "2026-11-17 首分型前禁截断导致 L1 首确认消失（用户已接受，待定兜底口径）"]
    #[test]
    fn pre_anchor_unit_recurses_to_next_level_on_first_confirm() {
        let bars = zigzag(120);
        let opt = PipelineOptions::default();
        let full = run_pipeline(&bars, &opt);
        assert!(full.levels.len() >= 2, "zigzag120 应至少建到结构层 1");
        let l1 = &full.levels[1];
        let first = l1.confirms.first().expect("结构层 1 应有首个确认");
        assert_eq!(l1.segments[0].idx, 0);
        assert_eq!(
            l1.unit_bars.first().map(|u| u.confirm_x),
            Some(first.x),
            "结构层 1 首个冻结单元应等于首个确认 x"
        );
        assert_eq!(
            l1.unit_bars.iter().filter(|u| u.idx == 0).count(),
            1,
            "结构层 1 转正也不得重复 push idx=0"
        );

        // 确认前一根：预锚形态应与首确认段的起点/方向同口径（A 点=同一种子极点）
        let cx = first.x as usize;
        let before = run_pipeline(&bars[..cx], &opt);
        if before.levels.len() >= 2 {
            let act = before.levels[1]
                .active_unit
                .as_ref()
                .expect("结构层1首确认前应有预锚单元");
            assert_eq!(act.idx, 0);
            assert_eq!(act.x1, l1.segments[0].begin_pole_x);
            assert_eq!(act.dir, l1.segments[0].dir);
            // 真实高低：区间 [x1,x2] 内 high=max(high)，low=min(low)。
            let ax1 = act.x1.max(0) as usize;
            let ax2 = act.x2.max(0) as usize;
            let mut hi = f64::NEG_INFINITY;
            let mut lo = f64::INFINITY;
            for b in &bars[ax1..=ax2] {
                hi = hi.max(b.high);
                lo = lo.min(b.low);
            }
            assert_eq!(act.high, hi);
            assert_eq!(act.low, lo);
            assert_eq!(act.close, bars[ax2].close);
            // 无未来：全量 run 在同一 bar 的快照与前缀 run 的 active 单元一致
            let snap_before = &full.bar_level_snaps[cx - 1];
            if snap_before.len() >= 2 {
                assert_eq!(snap_before[1].unit_x2, act.x2);
                assert_eq!(snap_before[1].unit_high, act.high);
                assert_eq!(snap_before[1].unit_low, act.low);
                assert_eq!(snap_before[1].unit_close, act.close);
            }
        }

        // 确认当根前缀：结构层 2 出现预锚动态单元 idx=0
        let part = run_pipeline(&bars[..=cx], &opt);
        let snaps = part.bar_level_snaps.last().expect("snaps");
        assert!(
            snaps.len() >= 3,
            "结构层1首确认当根应创建结构层2，实际层数={}",
            snaps.len()
        );
        assert_eq!(
            snaps[2].unit_idx,
            Some(0),
            "K3 预锚动态单元应在结构层1首确认同根出现"
        );
    }

    // ========== Phase 1：双路径一致性（run_pipeline 黄金 vs PipelineState.append）==========

    fn load_002003_m1_window() -> Option<Vec<KlineBar>> {
        let data_root =
            std::path::Path::new(env!("CARGO_MANIFEST_DIR")).join("../../../a_Data");
        if !data_root.join("002003").exists() {
            eprintln!("skip: a_Data/002003 不存在");
            return None;
        }
        let root = crate::resolve_data_root(Some(data_root.to_str().unwrap()));
        Some(
            crate::load_klines(
                &root,
                "002003",
                "2004/07/19 10:47:00",
                "2004/07/20 13:09:00",
                crate::KlinePeriod::M1,
            )
            .expect("load 002003"),
        )
    }

    fn run_via_append(bars: &[KlineBar], opt: &PipelineOptions) -> PipelineResult {
        let mut st = PipelineState::new(opt.clone());
        for b in bars {
            st.append(b.clone());
        }
        st.into_result()
    }

    fn assert_f64_eq(a: f64, b: f64, ctx: &str) {
        if a.is_nan() && b.is_nan() {
            return;
        }
        assert!(
            (a - b).abs() <= 1e-12,
            "{ctx}: {a} != {b}"
        );
    }

    /// 比较双路径：K0/K1/Kn · segments · confirms · ZS · Buy1/2/N · Sell1/2/N · mark_x(=frame.x)
    /// · bar_features 输入（k_snaps/level_snaps/struct_hits）· struct_hits
    fn assert_pipeline_dual_eq(a: &PipelineResult, b: &PipelineResult, tag: &str) {
        assert_eq!(a.levels.len(), b.levels.len(), "{tag}: levels.len");
        assert_eq!(
            a.bar_level_snaps.len(),
            b.bar_level_snaps.len(),
            "{tag}: bar_level_snaps.len"
        );
        assert_eq!(a.bar_k_snaps.len(), b.bar_k_snaps.len(), "{tag}: bar_k_snaps.len");
        assert_eq!(
            a.bar_struct_hits.len(),
            b.bar_struct_hits.len(),
            "{tag}: bar_struct_hits.len"
        );
        assert_eq!(
            a.bar_seg_rows.len(),
            b.bar_seg_rows.len(),
            "{tag}: bar_seg_rows.len"
        );

        // levels：序列化比对（含 ZS/BS/active/mark_x）
        let ja = serde_json::to_value(&a.levels).expect("ser a.levels");
        let jb = serde_json::to_value(&b.levels).expect("ser b.levels");
        assert_eq!(ja, jb, "{tag}: levels JSON 不一致（segments/confirms/ZS/BS/active）");

        for i in 0..a.bar_level_snaps.len() {
            assert_eq!(
                a.bar_level_snaps[i], b.bar_level_snaps[i],
                "{tag}: bar_level_snaps[{i}]"
            );
        }
        for i in 0..a.bar_k_snaps.len() {
            let (x, y) = (&a.bar_k_snaps[i], &b.bar_k_snaps[i]);
            assert_eq!(x.inner_seq, y.inner_seq, "{tag}: k_snap[{i}].inner_seq");
            assert_eq!(x.count, y.count, "{tag}: k_snap[{i}].count");
            assert_eq!(x.fx, y.fx, "{tag}: k_snap[{i}].fx");
            assert_eq!(x.group_seq, y.group_seq, "{tag}: k_snap[{i}].group_seq");
            assert_f64_eq(x.high, y.high, &format!("{tag}: k_snap[{i}].high"));
            assert_f64_eq(x.low, y.low, &format!("{tag}: k_snap[{i}].low"));
        }
        for i in 0..a.bar_seg_rows.len() {
            assert_eq!(
                a.bar_seg_rows[i].building_dir, b.bar_seg_rows[i].building_dir,
                "{tag}: seg_row[{i}].building_dir"
            );
            assert_eq!(
                a.bar_seg_rows[i].first_dir, b.bar_seg_rows[i].first_dir,
                "{tag}: seg_row[{i}].first_dir"
            );
            assert_eq!(
                a.bar_seg_rows[i].confirm, b.bar_seg_rows[i].confirm,
                "{tag}: seg_row[{i}].confirm"
            );
        }
        for i in 0..a.bar_struct_hits.len() {
            let (az, ab) = &a.bar_struct_hits[i];
            let (bz, bb) = &b.bar_struct_hits[i];
            assert_eq!(az.len(), bz.len(), "{tag}: struct_hits[{i}].zs.len");
            assert_eq!(ab.len(), bb.len(), "{tag}: struct_hits[{i}].bs1.len");
            for (j, (u, v)) in az.iter().zip(bz.iter()).enumerate() {
                assert_eq!(u.kn, v.kn, "{tag}: zs_hit[{i}][{j}].kn");
                assert_eq!(u.seq, v.seq, "{tag}: zs_hit[{i}][{j}].seq");
                assert_eq!(u.is_sure, v.is_sure, "{tag}: zs_hit[{i}][{j}].is_sure");
                assert_f64_eq(u.high, v.high, &format!("{tag}: zs_hit[{i}][{j}].high"));
                assert_f64_eq(u.low, v.low, &format!("{tag}: zs_hit[{i}][{j}].low"));
            }
            for (j, (u, v)) in ab.iter().zip(bb.iter()).enumerate() {
                assert_eq!(u.kn, v.kn, "{tag}: bs1_hit[{i}][{j}].kn");
                assert_eq!(u.side, v.side, "{tag}: bs1_hit[{i}][{j}].side");
                assert_eq!(u.label, v.label, "{tag}: bs1_hit[{i}][{j}].label");
                assert_eq!(u.x, v.x, "{tag}: bs1_hit[{i}][{j}].x discovery/mark");
                assert_f64_eq(u.price, v.price, &format!("{tag}: bs1_hit[{i}][{j}].price"));
            }
        }
    }

    /// ① 全量：run_pipeline(all) == append 逐根
    #[test]
    fn dual_path_final_eq_zigzag() {
        let bars = zigzag(80);
        let opt = PipelineOptions::default();
        let a = run_pipeline(&bars, &opt);
        let b = run_via_append(&bars, &opt);
        assert_pipeline_dual_eq(&a, &b, "zigzag80_final");
        assert!(!a.levels.is_empty());
        // K0/K1/Kn：至少有结构层 0
        assert_eq!(a.levels[0].level, 0);
    }

    /// ② 每一步历史一致 + ③ 无未来泄漏（前缀重放）
    #[test]
    fn dual_path_each_step_and_no_future_zigzag() {
        let bars = zigzag(40);
        let opt = PipelineOptions::default();
        // 持久链：连续 append，每步与黄金前缀对照
        let mut st = PipelineState::new(opt.clone());
        for cut in 1..=bars.len() {
            st.append(bars[cut - 1].clone());
            let a = run_pipeline(&bars[..cut], &opt);
            // 同前缀再跑一条 append 链，验证与持久链最终同构（into_result 消费前用旁路）
            let b = run_via_append(&bars[..cut], &opt);
            assert_pipeline_dual_eq(&a, &b, &format!("zigzag_step_{}", cut - 1));
            assert_eq!(st.len(), cut, "持久状态根数");
        }
        // 持久链最终 == 黄金全量
        let final_a = run_pipeline(&bars, &opt);
        let final_b = st.into_result();
        assert_pipeline_dual_eq(&final_a, &final_b, "zigzag40_persistent_final");

        // 无未来：全量前缀 snaps 与当步冻结一致
        for earlier in [10usize, 20, 30] {
            let part = run_pipeline(&bars[..earlier], &opt);
            let part_b = run_via_append(&bars[..earlier], &opt);
            for i in 0..earlier {
                let common = final_a.bar_level_snaps[i]
                    .len()
                    .min(part.bar_level_snaps[i].len());
                for li in 0..common {
                    assert_eq!(
                        final_a.bar_level_snaps[i][li], part.bar_level_snaps[i][li],
                        "未来泄漏 A bar {i} lv {li}"
                    );
                    assert_eq!(
                        part.bar_level_snaps[i][li], part_b.bar_level_snaps[i][li],
                        "未来泄漏 B bar {i} lv {li}"
                    );
                }
            }
        }
    }

    /// 002003：step 24..28 双路径 + active 动态案
    #[test]
    fn dual_path_002003_steps_24_28_and_active() {
        let Some(bars) = load_002003_m1_window() else {
            return;
        };
        assert!(bars.len() > 28, "002003 window too short");
        let opt = PipelineOptions::default();

        for step in [24usize, 25, 26, 27, 28] {
            let prefix = &bars[..=step];
            let a = run_pipeline(prefix, &opt);
            let b = run_via_append(prefix, &opt);
            assert_pipeline_dual_eq(&a, &b, &format!("002003_step{step}"));

            // bar_features 输入同源：用 combine 映射核对末根特征关键字段
            let feat_a = crate::combine::build_kline_combine_bundle_with(prefix, &opt);
            // Path B 的 pipeline 结果应能驱动相同 levels/BS；bundle 仍走黄金 run_pipeline，
            // 这里用 append 结果的 levels 与 bundle.levels 再比一次
            let jb = serde_json::to_value(&b.levels).unwrap();
            let jbundle = serde_json::to_value(&feat_a.levels).unwrap();
            assert_eq!(jb, jbundle, "step{step}: append levels == bundle.levels");
            assert_eq!(
                feat_a.bar_features.len(),
                prefix.len(),
                "step{step}: bar_features len"
            );
        }

        // active dynamic case：step27 active 延伸（对齐既有 sell1 验收）
        let a27 = run_pipeline(&bars[..=27], &opt);
        let b27 = run_via_append(&bars[..=27], &opt);
        let la = a27.levels.iter().find(|l| l.level == 0).expect("K0连线层");
        let lb = b27.levels.iter().find(|l| l.level == 0).expect("K0连线层");
        let act_a = la.active_unit.as_ref().expect("step27 active A");
        let act_b = lb.active_unit.as_ref().expect("step27 active B");
        assert_eq!(act_a.idx, act_b.idx, "active.idx");
        assert_eq!(act_a.x1, act_b.x1, "active.x1");
        assert_eq!(act_a.x2, act_b.x2, "active.x2");
        assert!(act_a.x2 > act_a.x1, "active 动态延伸");

        // ④ History 不丢动态 x：step24 发现的 sell1 discovery x 在后续步仍在 levels 中
        let a24 = run_pipeline(&bars[..=24], &opt);
        let sell24: Vec<_> = a24.levels[0]
            .sell1_frames
            .iter()
            .map(|f| (f.seg_idx, f.label.clone(), f.x))
            .collect();
        assert!(!sell24.is_empty(), "step24 应有 sell1 discovery");
        for step in [25usize, 26, 27, 28] {
            let a = run_pipeline(&bars[..=step], &opt);
            let b = run_via_append(&bars[..=step], &opt);
            for (seg, label, x) in &sell24 {
                assert!(
                    a.levels[0]
                        .sell1_frames
                        .iter()
                        .any(|f| f.seg_idx == *seg && f.label == *label && f.x == *x),
                    "step{step} 黄金路径丢失 discovery sell ({seg},{label},x={x})"
                );
                assert!(
                    b.levels[0]
                        .sell1_frames
                        .iter()
                        .any(|f| f.seg_idx == *seg && f.label == *label && f.x == *x),
                    "step{step} append 路径丢失 discovery sell ({seg},{label},x={x})"
                );
            }
        }
    }

    /// 002003：idx=189 那条 45→162 长笔的双路径对拍（2026-12-01 诊断，见
    /// `docs/bug_k0_line_jump_idx189_2026-12-01.md` 第 3 节）。
    ///
    /// 只做诊断取证，不改任何内核逻辑：把关键步的「整段重放」与「逐根 append」
    /// 整体对拍（levels JSON 全字段），并把 K0 结构层里端点落在 45..162 附近的
    /// 那条段单独打出来，确认两条路径下它的端点/确认位完全一致。
    #[test]
    fn dual_path_002003_step189() {
        let Some(bars) = load_002003_m1_window() else {
            return;
        };
        assert!(bars.len() > 189, "002003 window too short: {}", bars.len());
        let opt = PipelineOptions::default();

        // ① 关键步整体对拍：报告区间两端、截断触发点、出现点
        for step in [44usize, 45, 134, 161, 162, 188, 189] {
            let prefix = &bars[..=step];
            let a = run_pipeline(prefix, &opt);
            let b = run_via_append(prefix, &opt);
            assert_pipeline_dual_eq(&a, &b, &format!("002003_step{step}"));
        }

        // ② K0 结构层里落在 45..162 附近的那条：两条路径逐字段对照
        let a = run_pipeline(&bars[..=189], &opt);
        let b = run_via_append(&bars[..=189], &opt);
        for r in [&a, &b] {
            let k0 = r.levels.iter().find(|l| l.level == 0).expect("K0层");
            let long: Vec<_> = k0
                .segments
                .iter()
                .filter(|s| s.begin_pole_x >= 40 && s.begin_pole_x <= 50)
                .collect();
            for s in &long {
                eprintln!(
                    "seg idx={} dir={} pole={}..{} confirm={}..{}",
                    s.idx, s.dir, s.begin_pole_x, s.end_pole_x,
                    s.begin_confirm_x, s.end_confirm_x
                );
            }
        }
        let la = a.levels.iter().find(|l| l.level == 0).expect("K0层 A");
        let lb = b.levels.iter().find(|l| l.level == 0).expect("K0层 B");
        for (sa, sb) in la.segments.iter().zip(lb.segments.iter()) {
            assert_eq!(sa.idx, sb.idx, "K0 seg idx");
            assert_eq!(sa.begin_pole_x, sb.begin_pole_x, "seg{} begin_pole_x", sa.idx);
            assert_eq!(sa.end_pole_x, sb.end_pole_x, "seg{} end_pole_x", sa.idx);
            assert_eq!(
                sa.begin_confirm_x, sb.begin_confirm_x,
                "seg{} begin_confirm_x", sa.idx
            );
            assert_eq!(
                sa.end_confirm_x, sb.end_confirm_x,
                "seg{} end_confirm_x", sa.idx
            );
        }
    }


    /// ⑨ 性能真实下降：逐K「每步全量 run_pipeline」 vs 一次 PipelineState.append 链
    #[test]
    fn dual_path_perf_append_faster_than_prefix_rerun() {
        let bars = zigzag(200);
        let opt = PipelineOptions::default();

        let t0 = std::time::Instant::now();
        for i in 0..bars.len() {
            let _ = run_pipeline(&bars[..=i], &opt);
        }
        let naive = t0.elapsed();

        let t1 = std::time::Instant::now();
        let mut st = PipelineState::new(opt.clone());
        for b in &bars {
            st.append(b.clone());
        }
        let _ = st.into_result();
        let incr = t1.elapsed();

        eprintln!(
            "perf Phase1: naive_prefix_rerun={:?} append_chain={:?} speedup={:.2}x",
            naive,
            incr,
            naive.as_secs_f64() / incr.as_secs_f64().max(1e-9)
        );
        assert!(
            incr < naive,
            "append 链应快于每步前缀重跑: incr={incr:?} naive={naive:?}"
        );
        // 至少 2x，避免噪声误报；200K 通常远高于此
        assert!(
            naive.as_secs_f64() > incr.as_secs_f64() * 2.0,
            "期望显著加速(>=2x): naive={naive:?} incr={incr:?}"
        );
    }
}
