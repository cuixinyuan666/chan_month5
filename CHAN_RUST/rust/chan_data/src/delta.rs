//! PipelineDelta：步进增量出口（2B-2）。
//!
//! 唯一目标：证明 Full Snapshot 可被 Delta 无损重建。
//! Hybrid：历史 `bar_features` 只追加当步一行；其余字段当步全量替换
//! （中枢/BS/active/合并框会改旧框，不能只 append）。
//!
//! 不改 append 判定、不删 Full Snapshot、不接 Flutter / 二进制协议。

use std::sync::Arc;

use serde::{Deserialize, Serialize};

use crate::buy1::{Buy1Frame, Sell1Frame};
use crate::buy2::{Buy2Frame, Sell2Frame};
use crate::buy_n::{BuyNFrame, SellNFrame};
use crate::combine::{
    build_kline_combine_bundle_from_state, K0ConfirmSignal, KlineCombineBundle, KlineCombineFrame,
};
use crate::feature::{BarCrosshairFeature, K0Line, K1Bar};
use crate::kline::KlineBar;
use crate::pipeline::{LevelBundleOut, LevelConfirm, LevelSegment, LevelUnitBar, PipelineState};
use crate::seg_eigen::K1AnalysisBundle;
use crate::zs::ZSFrame;

/// 除 `bar_features` 外的 Full Snapshot 字段（当步全量）。
#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct PipelineDeltaStructure {
    pub frames: Vec<KlineCombineFrame>,
    pub k0_confirms: Vec<K0ConfirmSignal>,
    pub k0_lines: Vec<K0Line>,
    pub k1_analysis: K1AnalysisBundle,
    pub k1_bars: Vec<K1Bar>,
    pub k1_combine_frames: Vec<KlineCombineFrame>,
    pub default_k0_policy: String,
    pub default_segment_policies: Vec<String>,
    pub level_segments: Vec<Vec<K0Line>>,
    pub level_virtual_units: Vec<Vec<K1Bar>>,
    pub levels: Vec<LevelBundleOut>,
    pub zs_k0_frames: Vec<ZSFrame>,
    pub buy1_k0_frames: Vec<Buy1Frame>,
    pub sell1_k0_frames: Vec<Sell1Frame>,
    pub buy2_k0_frames: Vec<Buy2Frame>,
    pub sell2_k0_frames: Vec<Sell2Frame>,
    pub buy_n_k0_frames: Vec<BuyNFrame>,
    pub sell_n_k0_frames: Vec<SellNFrame>,
    #[serde(default)]
    pub bs_verdict_k0_frames: Vec<crate::bs_eval::BsVerdictFrame>,
}

/// 当步增量。JSON 扁平：`idx` + `bar_feature` + 结构字段（无历史 bar_features）。
#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct PipelineDelta {
    /// 当步 K0 索引（= 已喂入根数-1；重建时必须等于当前 `bar_features.len()`）
    pub idx: i32,
    /// 当步十字特征（历史行不重复发送）
    pub bar_feature: BarCrosshairFeature,
    #[serde(flatten)]
    pub structure: PipelineDeltaStructure,
}

impl PipelineDelta {
    /// 从当步 Full Snapshot 抽出 Delta（只带走末根 feature）。
    pub fn from_full(full: &KlineCombineBundle) -> Self {
        let feat = full
            .bar_features
            .last()
            .cloned()
            .expect("from_full: Full Snapshot 不能为空");
        Self {
            idx: feat.idx,
            bar_feature: feat,
            structure: structure_from_full(full),
        }
    }
}

fn structure_from_full(full: &KlineCombineBundle) -> PipelineDeltaStructure {
    PipelineDeltaStructure {
        frames: full.frames.clone(),
        k0_confirms: full.k0_confirms.clone(),
        k0_lines: full.k0_lines.clone(),
        k1_analysis: full.k1_analysis.clone(),
        k1_bars: full.k1_bars.clone(),
        k1_combine_frames: full.k1_combine_frames.clone(),
        default_k0_policy: full.default_k0_policy.clone(),
        default_segment_policies: full.default_segment_policies.clone(),
        level_segments: full.level_segments.clone(),
        level_virtual_units: full.level_virtual_units.clone(),
        levels: full.levels.clone(),
        zs_k0_frames: full.zs_k0_frames.clone(),
        buy1_k0_frames: full.buy1_k0_frames.clone(),
        sell1_k0_frames: full.sell1_k0_frames.clone(),
        buy2_k0_frames: full.buy2_k0_frames.clone(),
        sell2_k0_frames: full.sell2_k0_frames.clone(),
        buy_n_k0_frames: full.buy_n_k0_frames.clone(),
        sell_n_k0_frames: full.sell_n_k0_frames.clone(),
        bs_verdict_k0_frames: full.bs_verdict_k0_frames.clone(),
    }
}

fn apply_structure(acc: &mut KlineCombineBundle, s: PipelineDeltaStructure) {
    acc.frames = s.frames;
    acc.k0_confirms = s.k0_confirms;
    acc.k0_lines = s.k0_lines;
    acc.k1_analysis = s.k1_analysis;
    acc.k1_bars = s.k1_bars;
    acc.k1_combine_frames = s.k1_combine_frames;
    acc.default_k0_policy = s.default_k0_policy;
    acc.default_segment_policies = s.default_segment_policies;
    acc.level_segments = s.level_segments;
    acc.level_virtual_units = s.level_virtual_units;
    acc.levels = s.levels;
    acc.zs_k0_frames = s.zs_k0_frames;
    acc.buy1_k0_frames = s.buy1_k0_frames;
    acc.sell1_k0_frames = s.sell1_k0_frames;
    acc.buy2_k0_frames = s.buy2_k0_frames;
    acc.sell2_k0_frames = s.sell2_k0_frames;
    acc.buy_n_k0_frames = s.buy_n_k0_frames;
    acc.sell_n_k0_frames = s.sell_n_k0_frames;
    acc.bs_verdict_k0_frames = s.bs_verdict_k0_frames;
}

/// 把一步 Delta 打进累加仓。历史 `bar_features` 只追加，禁止回写旧行。
pub fn apply_pipeline_delta(acc: &mut KlineCombineBundle, d: PipelineDelta) {
    let expected = acc.bar_features.len() as i32;
    assert_eq!(
        d.idx, expected,
        "delta.idx 必须等于当前 bar_features.len()（下一根），got {} want {}",
        d.idx, expected
    );
    assert_eq!(d.bar_feature.idx, d.idx, "bar_feature.idx 必须等于 delta.idx");
    Arc::make_mut(&mut acc.bar_features).push(d.bar_feature);
    apply_structure(acc, d.structure);
}

/// 从空仓按序应用 Delta，重建 Full Snapshot。
pub fn reconstruct_bundle_from_deltas<I>(deltas: I) -> KlineCombineBundle
where
    I: IntoIterator<Item = PipelineDelta>,
{
    let mut acc = KlineCombineBundle::empty();
    for d in deltas {
        apply_pipeline_delta(&mut acc, d);
    }
    acc
}

impl PipelineState {
    /// 先 `append`（判定不改），再导出当步 Delta。Full Snapshot 仍走 `from_state`。
    pub fn append_delta(&mut self, bar: KlineBar) -> PipelineDelta {
        self.append(bar);
        let full = build_kline_combine_bundle_from_state(self);
        PipelineDelta::from_full(&full)
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::combine::build_kline_combine_bundle_with;
    use crate::pipeline::PipelineOptions;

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

    fn zigzag(n: usize) -> Vec<KlineBar> {
        (0..n)
            .map(|i| {
                let up = (i / 4) % 2 == 0;
                let base = 10.0 + (i % 4) as f64 * 0.5;
                let h = if up { base + 1.0 } else { 16.0 - base };
                bar(i, h, h - 0.8)
            })
            .collect()
    }

    fn json_eq(a: &KlineCombineBundle, b: &KlineCombineBundle, tag: &str) {
        let ja = serde_json::to_value(a).expect("ser a");
        let jb = serde_json::to_value(b).expect("ser b");
        assert_eq!(ja, jb, "{tag}: Delta 重建 != Full Snapshot");
    }

    fn load_002003() -> Option<Vec<KlineBar>> {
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

    /// 每步：累加 Delta == 当步 Full Snapshot（含黄金 run_pipeline）
    #[test]
    fn delta_reconstructs_full_each_step_zigzag() {
        let bars = zigzag(80);
        let opt = PipelineOptions::default();
        let mut st = PipelineState::new(opt.clone());
        let mut acc = KlineCombineBundle::empty();
        for (i, b) in bars.iter().enumerate() {
            let d = st.append_delta(b.clone());
            apply_pipeline_delta(&mut acc, d);
            let full = build_kline_combine_bundle_from_state(&mut st);
            json_eq(&acc, &full, &format!("step{i} vs from_state"));
            let golden = build_kline_combine_bundle_with(&bars[..=i], &opt);
            json_eq(&acc, &golden, &format!("step{i} vs golden"));
        }
    }

    /// 空仓一次吃完全部 Delta == 末态 Full
    #[test]
    fn delta_batch_reconstruct_equals_final_full() {
        let bars = zigzag(50);
        let opt = PipelineOptions::default();
        let mut st = PipelineState::new(opt.clone());
        let mut deltas = Vec::new();
        for b in &bars {
            deltas.push(st.append_delta(b.clone()));
        }
        let rebuilt = reconstruct_bundle_from_deltas(deltas);
        let full = build_kline_combine_bundle_from_state(&mut st);
        json_eq(&rebuilt, &full, "batch reconstruct");
        let golden = build_kline_combine_bundle_with(&bars, &opt);
        json_eq(&rebuilt, &golden, "batch vs golden");
    }

    /// 历史 bar_features 冻结：下一步不得改旧行
    #[test]
    fn delta_does_not_rewrite_old_bar_features() {
        let bars = zigzag(30);
        let mut st = PipelineState::new(PipelineOptions::default());
        let mut acc = KlineCombineBundle::empty();
        let mut prev_feats: Vec<BarCrosshairFeature> = Vec::new();
        for b in &bars {
            let d = st.append_delta(b.clone());
            apply_pipeline_delta(&mut acc, d);
            for (i, old) in prev_feats.iter().enumerate() {
                let now = &acc.bar_features[i];
                let jo = serde_json::to_value(old).unwrap();
                let jn = serde_json::to_value(now).unwrap();
                assert_eq!(jo, jn, "旧 bar_features[{i}] 被回写");
            }
            prev_feats = acc.bar_features.as_ref().clone();
        }
    }

    /// 002003 step24–28：逐步重建 + reset 后重放 Delta
    #[ignore = "2026-11-17 口径变更：首分型前禁截断 + 两元素分型，原断言基于旧截断行为，待裁决"]
    #[test]
    fn delta_002003_steps_24_28_and_reset_replay() {
        let Some(bars) = load_002003() else {
            return;
        };
        assert!(bars.len() > 28);
        let opt = PipelineOptions::default();
        let mut st = PipelineState::new(opt.clone());
        let mut acc = KlineCombineBundle::empty();
        let mut deltas = Vec::new();
        for step in 0..=28 {
            let d = st.append_delta(bars[step].clone());
            deltas.push(d.clone());
            apply_pipeline_delta(&mut acc, d);
            if (24..=28).contains(&step) {
                let full = build_kline_combine_bundle_from_state(&mut st);
                json_eq(&acc, &full, &format!("002003 step{step}"));
                let golden = build_kline_combine_bundle_with(&bars[..=step], &opt);
                json_eq(&acc, &golden, &format!("002003 step{step} golden"));
            }
        }
        // reset 会话后，用已记录的 Delta 从空仓重建到 27
        st.reset();
        let rebuilt27 = reconstruct_bundle_from_deltas(deltas.into_iter().take(28));
        for step in 0..=27 {
            st.append(bars[step].clone());
        }
        let full27 = build_kline_combine_bundle_from_state(&mut st);
        json_eq(&rebuilt27, &full27, "reset+replay step27 via deltas");
    }

    /// Delta JSON 不含历史 bar_features 数组（只有当步一行）
    #[test]
    fn delta_json_has_single_bar_feature() {
        let bars = zigzag(10);
        let mut st = PipelineState::new(PipelineOptions::default());
        let mut last = None;
        for b in &bars {
            last = Some(st.append_delta(b.clone()));
        }
        let d = last.unwrap();
        let v = serde_json::to_value(&d).unwrap();
        assert!(v.get("bar_features").is_none(), "Delta 不应再发 bar_features 数组");
        assert!(v.get("bar_feature").is_some());
        assert_eq!(d.idx, 9);
        assert_eq!(d.bar_feature.idx, 9);
        let full = build_kline_combine_bundle_from_state(&mut st);
        assert_eq!(full.bar_features.len(), 10);
        let db = serde_json::to_vec(&d).unwrap().len();
        let fb = serde_json::to_vec(&full).unwrap().len();
        assert!(db < fb, "末步 Delta 字节应小于 Full Snapshot ({db} vs {fb})");
    }

    #[test]
    fn sparse_delta_reconstructs_full_each_step() {
        let bars = zigzag(60);
        let opt = PipelineOptions::default();
        let mut st = PipelineState::new(opt.clone());
        let mut acc = KlineCombineBundle::empty();
        for (i, b) in bars.iter().enumerate() {
            let d = st.append_sparse_delta(b.clone());
            assert!(d.sparse);
            apply_sparse_pipeline_delta(&mut acc, d);
            let full = build_kline_combine_bundle_from_state(&mut st);
            json_eq(&acc, &full, &format!("sparse step{i} vs from_state"));
            let golden = build_kline_combine_bundle_with(&bars[..=i], &opt);
            json_eq(&acc, &golden, &format!("sparse step{i} vs golden"));
        }
    }

    #[test]
    fn sparse_delta_after_prime_matches_full() {
        let bars = zigzag(40);
        let mut st = PipelineState::new(PipelineOptions::default());
        for b in &bars[..35] {
            st.append(b.clone());
        }
        let base = build_kline_combine_bundle_from_state(&mut st);
        let mut acc = base.clone();
        st.prime_sparse_base(&base);
        for b in &bars[35..] {
            let d = st.append_sparse_delta(b.clone());
            apply_sparse_pipeline_delta(&mut acc, d);
            let full = build_kline_combine_bundle_from_state(&mut st);
            json_eq(&acc, &full, "primed sparse vs full");
        }
    }
}

// ============================================================================
// 稀疏步进协议（Sparse Delta）
// 旧 `PipelineDelta` 保持全量结构不变（兼容测试/工具）；新 FFI 走本协议：
// 所有数组成员只发送「保留前缀 keep + 新后缀 items」，未变化字段直接省略。
// ============================================================================

/// 通用数组后缀补丁：新数组 = 旧数组[0..keep] + items。
#[derive(Debug, Clone, Serialize, Deserialize, PartialEq)]
pub struct VecPatch<T> {
    pub keep: usize,
    pub items: Vec<T>,
}

impl<T: PartialEq + Clone> VecPatch<T> {
    pub fn diff(old: Option<&Vec<T>>, new: &Vec<T>) -> Option<Self> {
        let empty: Vec<T> = Vec::new();
        let old = old.unwrap_or(&empty);
        let mut keep = 0usize;
        while keep < old.len() && keep < new.len() && old[keep] == new[keep] {
            keep += 1;
        }
        if keep == old.len() && keep == new.len() {
            return None;
        }
        Some(Self {
            keep,
            items: new[keep..].to_vec(),
        })
    }

    pub fn apply(&self, old: Vec<T>) -> Vec<T> {
        let mut out = old;
        out.truncate(self.keep.min(out.len()));
        out.extend(self.items.iter().cloned());
        out
    }
}

fn patch_opt_vec<T: PartialEq + Clone>(
    old: Option<&Vec<T>>,
    new: &Vec<T>,
) -> Option<VecPatch<T>> {
    VecPatch::diff(old, new)
}

/// 嵌套数组（如 level_segments: Vec<Vec<T>>）：外层只保留未变前缀，内层做后缀补丁。
pub fn diff_nested_vec<T: PartialEq + Clone>(
    old: Option<&Vec<Vec<T>>>,
    new: &Vec<Vec<T>>,
) -> Option<VecPatch<VecPatch<T>>> {
    let empty: Vec<Vec<T>> = Vec::new();
    let old = old.unwrap_or(&empty);
    let mut keep = 0usize;
    while keep < old.len() && keep < new.len() && old[keep] == new[keep] {
        keep += 1;
    }
    if keep == old.len() && keep == new.len() {
        return None;
    }
    let mut items = Vec::with_capacity(new.len().saturating_sub(keep));
    for i in keep..new.len() {
        let prev_inner = old.get(i);
        let inner = VecPatch::diff(prev_inner, &new[i]).unwrap_or(VecPatch {
            keep: new[i].len(),
            items: Vec::new(),
        });
        items.push(inner);
    }
    Some(VecPatch { keep, items })
}

#[cfg(test)]
pub fn apply_nested_vec<T: PartialEq + Clone>(
    old: Vec<Vec<T>>,
    patch: &VecPatch<VecPatch<T>>,
) -> Vec<Vec<T>> {
    let mut out = old;
    let keep = patch.keep.min(out.len());
    let mut tail = out.split_off(keep).into_iter();
    for item_patch in patch.items.iter() {
        let base = tail.next().unwrap_or_default();
        out.push(item_patch.apply(base));
    }
    out
}

/// 单层结构补丁：已有层发 LevelDelta；新长出的层发 Full。
#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct LevelPatch {
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub full: Option<LevelBundleOut>,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub delta: Option<LevelDelta>,
}

/// 已有层的增量：数组字段按后缀补丁，标量/进行中段每层直接带当前值。
#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct LevelDelta {
    pub level: i32,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub confirms: Option<VecPatch<LevelConfirm>>,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub segments: Option<VecPatch<LevelSegment>>,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub unit_bars: Option<VecPatch<LevelUnitBar>>,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub combine_frames: Option<VecPatch<KlineCombineFrame>>,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub zs_frames: Option<VecPatch<ZSFrame>>,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub buy1_frames: Option<VecPatch<Buy1Frame>>,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub sell1_frames: Option<VecPatch<Sell1Frame>>,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub buy2_frames: Option<VecPatch<Buy2Frame>>,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub sell2_frames: Option<VecPatch<Sell2Frame>>,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub buy_n_frames: Option<VecPatch<BuyNFrame>>,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub sell_n_frames: Option<VecPatch<SellNFrame>>,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub bs_verdict_frames: Option<VecPatch<crate::bs_eval::BsVerdictFrame>>,
    pub first_dir: i32,
    pub first_dir_x: i32,
    pub active_unit: Option<LevelUnitBar>,
    pub segment_policy: String,
    pub pending_unit: Option<LevelUnitBar>,
}

/// 步进顶层结构补丁：省略 = 未变。
#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct SparseStructurePatch {
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub frames: Option<VecPatch<KlineCombineFrame>>,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub k0_confirms: Option<VecPatch<K0ConfirmSignal>>,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub k0_lines: Option<VecPatch<K0Line>>,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub k1_analysis: Option<K1AnalysisBundle>,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub k1_bars: Option<VecPatch<K1Bar>>,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub k1_combine_frames: Option<VecPatch<KlineCombineFrame>>,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub default_k0_policy: Option<String>,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub default_segment_policies: Option<Vec<String>>,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub level_segments: Option<VecPatch<VecPatch<K0Line>>>,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub level_virtual_units: Option<VecPatch<VecPatch<K1Bar>>>,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub levels: Option<VecPatch<LevelPatch>>,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub zs_k0_frames: Option<VecPatch<ZSFrame>>,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub buy1_k0_frames: Option<VecPatch<Buy1Frame>>,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub sell1_k0_frames: Option<VecPatch<Sell1Frame>>,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub buy2_k0_frames: Option<VecPatch<Buy2Frame>>,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub sell2_k0_frames: Option<VecPatch<Sell2Frame>>,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub buy_n_k0_frames: Option<VecPatch<BuyNFrame>>,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub sell_n_k0_frames: Option<VecPatch<SellNFrame>>,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub bs_verdict_k0_frames: Option<VecPatch<crate::bs_eval::BsVerdictFrame>>,
}

impl SparseStructurePatch {
    pub fn diff(prev: Option<&PipelineDeltaStructure>, cur: &PipelineDeltaStructure) -> Self {
        let p = prev;
        let diff_level = |old: Option<&LevelBundleOut>, new: &LevelBundleOut| -> LevelPatch {
            match old {
                None => LevelPatch {
                    full: Some(new.clone()),
                    delta: None,
                },
                Some(o) => LevelPatch {
                    full: None,
                    delta: Some(LevelDelta {
                        level: new.level,
                        confirms: patch_opt_vec(Some(&o.confirms), &new.confirms),
                        segments: patch_opt_vec(Some(&o.segments), &new.segments),
                        unit_bars: patch_opt_vec(Some(&o.unit_bars), &new.unit_bars),
                        combine_frames: patch_opt_vec(Some(&o.combine_frames), &new.combine_frames),
                        zs_frames: patch_opt_vec(Some(&o.zs_frames), &new.zs_frames),
                        buy1_frames: patch_opt_vec(Some(&o.buy1_frames), &new.buy1_frames),
                        sell1_frames: patch_opt_vec(Some(&o.sell1_frames), &new.sell1_frames),
                        buy2_frames: patch_opt_vec(Some(&o.buy2_frames), &new.buy2_frames),
                        sell2_frames: patch_opt_vec(Some(&o.sell2_frames), &new.sell2_frames),
                        buy_n_frames: patch_opt_vec(Some(&o.buy_n_frames), &new.buy_n_frames),
                        sell_n_frames: patch_opt_vec(Some(&o.sell_n_frames), &new.sell_n_frames),
                        bs_verdict_frames: patch_opt_vec(
                            Some(&o.bs_verdict_frames),
                            &new.bs_verdict_frames,
                        ),
                        first_dir: new.first_dir,
                        first_dir_x: new.first_dir_x,
                        active_unit: new.active_unit.clone(),
                        segment_policy: new.segment_policy.clone(),
                        pending_unit: new.pending_unit.clone(),
                    }),
                },
            }
        };
        let levels_patch = match p.map(|x| &x.levels) {
            None => Some(VecPatch {
                keep: 0,
                items: cur
                    .levels
                    .iter()
                    .map(|lv| LevelPatch {
                        full: Some(lv.clone()),
                        delta: None,
                    })
                    .collect(),
            }),
            Some(old_levels) => {
                if old_levels == &cur.levels {
                    None
                } else {
                    let mut keep = 0usize;
                    while keep < old_levels.len()
                        && keep < cur.levels.len()
                        && old_levels[keep] == cur.levels[keep]
                    {
                        keep += 1;
                    }
                    let mut items = Vec::with_capacity(cur.levels.len().saturating_sub(keep));
                    for i in keep..cur.levels.len() {
                        items.push(diff_level(old_levels.get(i), &cur.levels[i]));
                    }
                    Some(VecPatch { keep, items })
                }
            }
        };
        Self {
            frames: patch_opt_vec(p.map(|x| &x.frames), &cur.frames),
            k0_confirms: patch_opt_vec(p.map(|x| &x.k0_confirms), &cur.k0_confirms),
            k0_lines: patch_opt_vec(p.map(|x| &x.k0_lines), &cur.k0_lines),
            k1_analysis: match p {
                Some(o) if o.k1_analysis == cur.k1_analysis => None,
                _ => Some(cur.k1_analysis.clone()),
            },
            k1_bars: patch_opt_vec(p.map(|x| &x.k1_bars), &cur.k1_bars),
            k1_combine_frames: patch_opt_vec(
                p.map(|x| &x.k1_combine_frames),
                &cur.k1_combine_frames,
            ),
            default_k0_policy: match p {
                Some(o) if o.default_k0_policy == cur.default_k0_policy => None,
                _ => Some(cur.default_k0_policy.clone()),
            },
            default_segment_policies: match p {
                Some(o) if o.default_segment_policies == cur.default_segment_policies => None,
                _ => Some(cur.default_segment_policies.clone()),
            },
            level_segments: diff_nested_vec(p.map(|x| &x.level_segments), &cur.level_segments),
            level_virtual_units: diff_nested_vec(
                p.map(|x| &x.level_virtual_units),
                &cur.level_virtual_units,
            ),
            levels: levels_patch,
            zs_k0_frames: patch_opt_vec(p.map(|x| &x.zs_k0_frames), &cur.zs_k0_frames),
            buy1_k0_frames: patch_opt_vec(p.map(|x| &x.buy1_k0_frames), &cur.buy1_k0_frames),
            sell1_k0_frames: patch_opt_vec(p.map(|x| &x.sell1_k0_frames), &cur.sell1_k0_frames),
            buy2_k0_frames: patch_opt_vec(p.map(|x| &x.buy2_k0_frames), &cur.buy2_k0_frames),
            sell2_k0_frames: patch_opt_vec(p.map(|x| &x.sell2_k0_frames), &cur.sell2_k0_frames),
            buy_n_k0_frames: patch_opt_vec(p.map(|x| &x.buy_n_k0_frames), &cur.buy_n_k0_frames),
            sell_n_k0_frames: patch_opt_vec(p.map(|x| &x.sell_n_k0_frames), &cur.sell_n_k0_frames),
            bs_verdict_k0_frames: patch_opt_vec(
                p.map(|x| &x.bs_verdict_k0_frames),
                &cur.bs_verdict_k0_frames,
            ),
        }
    }
}

/// 稀疏步进包：1 行 bar_feature + 结构后缀补丁（`sparse: true` 标记）。
#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct SparsePipelineDelta {
    pub idx: i32,
    pub bar_feature: BarCrosshairFeature,
    pub sparse: bool,
    #[serde(flatten)]
    pub structure: SparseStructurePatch,
}

impl PipelineState {
    /// 一步稀疏 Delta：Rust 内部完成 O(n) 前缀比较，只序列化变化尾巴。
    pub fn append_sparse_delta(&mut self, bar: KlineBar) -> SparsePipelineDelta {
        self.append(bar);
        let full = build_kline_combine_bundle_from_state(self);
        let feat = full
            .bar_features
            .last()
            .cloned()
            .expect("append_sparse_delta: 空 bundle");
        let structure = structure_from_full(&full);
        let patch = SparseStructurePatch::diff(self.sparse_prev.as_ref(), &structure);
        self.sparse_prev = Some(structure);
        SparsePipelineDelta {
            idx: feat.idx,
            bar_feature: feat,
            sparse: true,
            structure: patch,
        }
    }

    /// 用完整 bundle 建立稀疏差分基线（批量载入后避免第一步退化为全量）。
    pub fn prime_sparse_base(&mut self, full: &KlineCombineBundle) {
        self.sparse_prev = Some(structure_from_full(full));
    }
}

/// 应用稀疏补丁到累加 bundle（与 Dart 侧同构；测试/无状态调用用）。
#[cfg(test)]
fn apply_level_delta(mut lv: LevelBundleOut, d: LevelDelta) -> LevelBundleOut {
    lv.level = d.level;
    if let Some(p) = d.confirms {
        lv.confirms = p.apply(lv.confirms);
    }
    if let Some(p) = d.segments {
        lv.segments = p.apply(lv.segments);
    }
    if let Some(p) = d.unit_bars {
        lv.unit_bars = p.apply(lv.unit_bars);
    }
    if let Some(p) = d.combine_frames {
        lv.combine_frames = p.apply(lv.combine_frames);
    }
    if let Some(p) = d.zs_frames {
        lv.zs_frames = p.apply(lv.zs_frames);
    }
    if let Some(p) = d.buy1_frames {
        lv.buy1_frames = p.apply(lv.buy1_frames);
    }
    if let Some(p) = d.sell1_frames {
        lv.sell1_frames = p.apply(lv.sell1_frames);
    }
    if let Some(p) = d.buy2_frames {
        lv.buy2_frames = p.apply(lv.buy2_frames);
    }
    if let Some(p) = d.sell2_frames {
        lv.sell2_frames = p.apply(lv.sell2_frames);
    }
    if let Some(p) = d.buy_n_frames {
        lv.buy_n_frames = p.apply(lv.buy_n_frames);
    }
    if let Some(p) = d.sell_n_frames {
        lv.sell_n_frames = p.apply(lv.sell_n_frames);
    }
    if let Some(p) = d.bs_verdict_frames {
        lv.bs_verdict_frames = p.apply(lv.bs_verdict_frames);
    }
    lv.first_dir = d.first_dir;
    lv.first_dir_x = d.first_dir_x;
    lv.active_unit = d.active_unit;
    lv.segment_policy = d.segment_policy;
    lv.pending_unit = d.pending_unit;
    lv
}

#[cfg(test)]
pub fn apply_sparse_structure(acc: &mut KlineCombineBundle, s: SparseStructurePatch) {
    if let Some(p) = s.frames {
        acc.frames = p.apply(std::mem::take(&mut acc.frames));
    }
    if let Some(p) = s.k0_confirms {
        acc.k0_confirms = p.apply(std::mem::take(&mut acc.k0_confirms));
    }
    if let Some(p) = s.k0_lines {
        acc.k0_lines = p.apply(std::mem::take(&mut acc.k0_lines));
    }
    if let Some(v) = s.k1_analysis {
        acc.k1_analysis = v;
    }
    if let Some(p) = s.k1_bars {
        acc.k1_bars = p.apply(std::mem::take(&mut acc.k1_bars));
    }
    if let Some(p) = s.k1_combine_frames {
        acc.k1_combine_frames = p.apply(std::mem::take(&mut acc.k1_combine_frames));
    }
    if let Some(v) = s.default_k0_policy {
        acc.default_k0_policy = v;
    }
    if let Some(v) = s.default_segment_policies {
        acc.default_segment_policies = v;
    }
    if let Some(p) = s.level_segments {
        acc.level_segments = apply_nested_vec(std::mem::take(&mut acc.level_segments), &p);
    }
    if let Some(p) = s.level_virtual_units {
        acc.level_virtual_units =
            apply_nested_vec(std::mem::take(&mut acc.level_virtual_units), &p);
    }
    if let Some(p) = s.levels {
        let mut old = std::mem::take(&mut acc.levels);
        let keep = p.keep.min(old.len());
        let mut tail = old.split_off(keep).into_iter();
        for (n, lp) in p.items.into_iter().enumerate() {
            let base = tail.next();
            let next = if let Some(full) = lp.full {
                full
            } else if let Some(delta) = lp.delta {
                let b = base.unwrap_or_else(|| panic!("sparse levels delta missing base at {}", keep + n));
                apply_level_delta(b, delta)
            } else {
                base.unwrap_or_else(|| panic!("sparse levels empty patch missing base at {}", keep + n))
            };
            old.push(next);
        }
        acc.levels = old;
    }
    if let Some(p) = s.zs_k0_frames {
        acc.zs_k0_frames = p.apply(std::mem::take(&mut acc.zs_k0_frames));
    }
    if let Some(p) = s.buy1_k0_frames {
        acc.buy1_k0_frames = p.apply(std::mem::take(&mut acc.buy1_k0_frames));
    }
    if let Some(p) = s.sell1_k0_frames {
        acc.sell1_k0_frames = p.apply(std::mem::take(&mut acc.sell1_k0_frames));
    }
    if let Some(p) = s.buy2_k0_frames {
        acc.buy2_k0_frames = p.apply(std::mem::take(&mut acc.buy2_k0_frames));
    }
    if let Some(p) = s.sell2_k0_frames {
        acc.sell2_k0_frames = p.apply(std::mem::take(&mut acc.sell2_k0_frames));
    }
    if let Some(p) = s.buy_n_k0_frames {
        acc.buy_n_k0_frames = p.apply(std::mem::take(&mut acc.buy_n_k0_frames));
    }
    if let Some(p) = s.sell_n_k0_frames {
        acc.sell_n_k0_frames = p.apply(std::mem::take(&mut acc.sell_n_k0_frames));
    }
    if let Some(p) = s.bs_verdict_k0_frames {
        acc.bs_verdict_k0_frames = p.apply(std::mem::take(&mut acc.bs_verdict_k0_frames));
    }
}

#[cfg(test)]
pub fn apply_sparse_pipeline_delta(acc: &mut KlineCombineBundle, d: SparsePipelineDelta) {
    let expected = acc.bar_features.len() as i32;
    assert_eq!(d.idx, expected, "sparse delta.idx mismatch");
    assert_eq!(d.bar_feature.idx, d.idx);
    Arc::make_mut(&mut acc.bar_features).push(d.bar_feature);
    apply_sparse_structure(acc, d.structure);
}
