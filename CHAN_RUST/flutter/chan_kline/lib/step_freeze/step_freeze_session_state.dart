import '../backtest/chip_peak_store.dart';
import '../backtest/divergence_relation_store.dart';
import '../backtest/zhongshu_object_store.dart';
import '../compute/adjacent_ratio_compute.dart';
import '../compute/divergence_freeze_store.dart';
import '../compute/kn_clock_timeline.dart';
import '../compute/fractal_judgment_compute.dart';
import '../compute/line_slope_compute.dart';
import '../compute/math_series_freeze_store.dart';
import '../compute/step_rhythm_compute.dart';
import '../compute/zs_signal_compute.dart';
import '../models/bs_verdict_frame.dart';
import '../models/buy1_frame.dart';
import '../models/buy2_frame.dart';
import '../models/buy_n_frame.dart';
import '../models/sell1_frame.dart';
import '../models/sell2_frame.dart';
import '../models/sell_n_frame.dart';

/// 步进会话冻结仓（与主图 `_rebuildCombine` 合并链同源）。
class StepFreezeSessionState {
  Map<int, List<FractalJudgmentEvent>> judgmentHistoryByKn = {};
  Map<int, List<ZsSignalEvent>> zsJudgmentHistoryByKn = {};
  Map<int, List<ZsSignalEvent>> zsConfirmHistoryByKn = {};
  final ZhongshuObjectStore zsObjectStore = ZhongshuObjectStore();
  final DivergenceRelationStore diverRelationStore = DivergenceRelationStore();

  Map<int, List<Buy1Frame>> buy1HistoryByKn = {};
  Map<int, List<Sell1Frame>> sell1HistoryByKn = {};
  Map<int, List<Buy2Frame>> buy2HistoryByKn = {};
  Map<int, List<Sell2Frame>> sell2HistoryByKn = {};
  Map<int, List<BuyNFrame>> buyNHistoryByKn = {};
  Map<int, List<SellNFrame>> sellNHistoryByKn = {};
  Map<int, List<BsVerdictFrame>> bsVerdictHistoryByKn = {};

  Map<int, List<AdjacentRatioPoint>> adjacentRatioHistoryByKn = {};
  Map<int, List<LineSlopePoint>> lineSlopeHistoryByKn = {};
  Map<int, List<StepRhythmLinePoint>> stepRhythmHistoryByKn = {};
  final Map<int, StepRhythmState> stepRhythmStateByKn = {};

  /// 比值/斜率/节奏冻结缓存版本：口径升级（2026-12-16 统一展示轨+承载单元）
  /// 后旧会话里的历史值（旧口径）不得与新口径值混写，版本不一致就整仓失效重算。
  static const int currentRatioRhythmCacheVersion = 2;
  int ratioRhythmCacheVersion = 0;

  void ensureRatioRhythmCacheVersion() {
    if (ratioRhythmCacheVersion == currentRatioRhythmCacheVersion) return;
    adjacentRatioHistoryByKn.clear();
    lineSlopeHistoryByKn.clear();
    stepRhythmHistoryByKn.clear();
    for (final s in stepRhythmStateByKn.values) {
      s.reset();
    }
    stepRhythmStateByKn.clear();
    ratioRhythmCacheVersion = currentRatioRhythmCacheVersion;
  }

  final MathSeriesFreezeStore mathFreezeStore = MathSeriesFreezeStore();
  final DivergenceFreezeStore diverFreezeStore = DivergenceFreezeStore();
  final ChipPeakFreezeStore chipPeakStore = ChipPeakFreezeStore();

  /// K1+ 采样钟的「当时段划分」时间线（动态段口径，按层分轨）。
  /// 条件求值按 asOf 还原当时**该层**的段边界，不使用最终态结构。
  final KnClockTimeline knClockTimeline = KnClockTimeline();

  /// [knClockTimeline] 各层已吃掉的已确认段数（增量记录的游标，key = 采样父层 level）。
  final Map<int, int> knClockSeenUnits = <int, int>{};

  void clear() {
    judgmentHistoryByKn.clear();
    zsJudgmentHistoryByKn.clear();
    zsConfirmHistoryByKn.clear();
    zsObjectStore.clear();
    diverRelationStore.clear();
    buy1HistoryByKn.clear();
    sell1HistoryByKn.clear();
    buy2HistoryByKn.clear();
    sell2HistoryByKn.clear();
    buyNHistoryByKn.clear();
    sellNHistoryByKn.clear();
    bsVerdictHistoryByKn.clear();
    adjacentRatioHistoryByKn.clear();
    lineSlopeHistoryByKn.clear();
    stepRhythmHistoryByKn.clear();
    for (final s in stepRhythmStateByKn.values) {
      s.reset();
    }
    stepRhythmStateByKn.clear();
    ratioRhythmCacheVersion = 0;
    mathFreezeStore.clear();
    diverFreezeStore.clear();
    chipPeakStore.clear();
knClockTimeline.clear();
    knClockSeenUnits.clear();
  }
}
