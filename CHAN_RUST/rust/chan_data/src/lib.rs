//! a_Data 离线分笔 → K 线聚合 → Kn 递归流水线（K0=原始K，K1=K0连线(笔)，K2=K1连线(线段)，…穷尽；旧称「n段」）。
//! 模块分工：engine=包含合并+分型唯一内核；pipeline=N 段递归；
//! combine/feature/seg_eigen=旧字段兼容映射；segment_first=全层首段策略。

mod bs_eval;
mod buy1;
mod buy2;
mod buy_n;
mod chip;
mod combine;
mod delta;
mod engine;
mod error;
mod feature;
mod float_shares;
mod kline;
mod ml_predict;
mod offline;
mod pipeline;
mod seg_eigen;
mod segment_first;
mod tick;
mod tdx;
mod tdx_daily;
mod zs;

pub use bs_eval::{
    collect_bs_events, judge_bsp, judge_frames, judge_level, parse_bsp_class, BsEvent, BsSide,
    BsVerdictFrame, BsVerdictState,
};
pub use buy1::{
    find_buy1, find_buy1_with_active, find_sell1, find_sell1_with_active, zs_above_prev,
    zs_below_prev, Buy1Frame, Sell1Frame,
};
pub use buy2::{
    find_buy2, find_buy2_with_active, find_sell2, find_sell2_with_active, Buy2Frame, Sell2Frame,
};
pub use buy_n::{
    find_buy_n, find_buy_n_with_active, find_sell_n, find_sell_n_with_active, BuyNFrame, SellNFrame,
};
pub use chip::{
    chip_peaks, chip_profile, enrich_bars_with_chip_tick_bins, ChipProfile, ChipTickBins,
};
pub use combine::{
    build_k1_combine_frames, build_k1_combine_frames_with, build_kline_combine_bundle,
    build_kline_combine_bundle_from_pipeline, build_kline_combine_bundle_from_snapshot,
    build_kline_combine_bundle_from_state,
    build_kline_combine_bundle_with, build_kline_combine_frames, K0ConfirmSignal,
    KlineCombineBundle, KlineCombineFrame,
};
pub use delta::{
    apply_pipeline_delta, reconstruct_bundle_from_deltas, PipelineDelta, PipelineDeltaStructure,
};
pub use engine::{
    seed_contain_trunc_up_leg, seed_is_leave, seed_leave_dir, seed_nonleave_may_trunc,
    seed_second_contains_first, CombineEngine, FxEvent, FxKind, MergeDir, MergeUnit, MergedGroup,
    ProbeState, TruncGuard, TruncReplayState,
};
pub use error::{ChanDataError, Result};
pub use float_shares::{
    load_float_shares, fetch_float_shares_live, build_float_shares_data,
    read_float_shares_cache, write_float_shares_cache, FloatSharePoint, FloatSharesData,
};
pub use feature::{
    build_bar_crosshair_feature, build_k1_bar_views, enrich_fractal_peak_dist,
    fractal_extreme_bar_idx, fractal_peak_dist_at, weekday_from_bar, BarBs1Hit,
    BarCrosshairFeature, BarZsHit, K0Line, K1Bar, K1BarView,
};
pub use kline::{KlineBar, KlinePeriod};
pub use ml_predict::{predict_dense as ml_predict_dense, MISSING as ML_MISSING};
pub use offline::{
    default_data_root, list_stock_codes, load_klines, load_klines_with_source, load_test_ohlc_csv,
    read_test_default_data, resolve_data_root, save_test_minute, save_test_ohlc, save_test_ohlc_csv,
    test_default_data_path, test_minute_csv_path, test_ohlc_csv_path, write_test_default_data,
    LoadKlinesOut, TestDefaultData,
    TickSource,
    load_klines_with_options, QuoteMode, QuoteOptions, // MARKET_PATCH_20261208
};
pub use pipeline::{
    run_pipeline, LevelBundleOut, LevelConfirm, LevelSegment, LevelSnap, LevelUnitBar,
    PipelineOptions, PipelineResult, PipelineState,
};
pub use segment_first::{aggregate_unit_range, pole_x_in_range};
pub use seg_eigen::{
    BarSubSnapshot, EigenFrame, FirstSegDirSignal, K1AnalysisBundle, K1ConfirmSignal, K1Line,
};
pub use tdx::{load_protocol_ticks, tick_cache_path, write_tick_cache, TickFetcher};
pub use tdx_daily::{
    is_a_share, market_of_code as tdx_market_of_code, DailyBar, NativeBar, SecurityInfo, TdxSession,
    BARS_PAGE, LIST_PAGE,
};
pub use tick::{TickQuality, TickRow};
pub use zs::{
    build_zs_for_levels, find_zs, find_zs_with_confirmed, level_zs_frames, zs_frames_from_list,
    zs_to_frames, ZS, ZSConfig, ZSFrame, ZSCombineMode, ZSIncEngine,
};
