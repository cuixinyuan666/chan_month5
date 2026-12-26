import 'dart:async';
import 'dart:io' as io;
import 'dart:math' as math;

import 'package:flutter/foundation.dart' show setEquals;
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../chart/tick_dot_geometry.dart';
import 'candle_wick.dart';
import 'chart_sync_controller.dart';
import '../backtest/order_models.dart';
import '../backtest/signal_event.dart';
import '../backtest/strategy_signal_painter.dart';
import '../chart/kline_candle_geometry.dart';
import '../compute/k1_combine_compute.dart';
import '../compute/k1_bar_view_compute.dart';
import '../compute/kline_period_aggregate.dart';
import '../compute/pre_first_fractal_compute.dart';
import '../compute/chart_view_compute.dart';
import '../compute/display_track_compute.dart';
import '../compute/first_fractal_rule.dart';
import '../compute/fractal_judgment_compute.dart';
import '../compute/zs_signal_compute.dart';
import '../compute/class1_bs_compute.dart';
import '../compute/class2_bs_compute.dart';
import '../compute/class_n_bs_compute.dart';
import '../compute/bs_verdict_compute.dart';
import '../compute/kn_volume_series_compute.dart';
import '../compute/adjacent_ratio_compute.dart';
import '../compute/line_slope_compute.dart';
import '../compute/fx_extend_line_compute.dart';
import '../compute/wnmr_segment_compute.dart';
import '../compute/fx_pole_snug_compute.dart';
import '../compute/trend_line_compute.dart';
import '../compute/trend_model_compute.dart';
import '../compute/math_classic_compute.dart';
import '../compute/chenhao_chip_compute.dart';
import '../compute/demark_compute.dart';
import '../compute/divergence_compute.dart';
import '../compute/divergence_freeze_store.dart';
import '../compute/math_series_freeze_store.dart';
import '../compute/step_rhythm_compute.dart';
import '../data/crawler_levels.dart';
import '../data/crawler_margin.dart';
import '../data/crawler_billboard.dart';
import '../data/crawler_baidu.dart';
import '../data/crawler_eastmoney.dart';
import '../data/crawler_tv.dart';
import '../data/crawler_marker_columns.dart';
import '../models/divergence_algo.dart';
import '../models/math_indicator_config.dart';
import '../compute/level_unit_bar_view_compute.dart';
import '../compute/zs_compute.dart';
import '../backtest/chip_peak_store.dart';
import '../compute/chip_profile_compute.dart';
import '../compute/tick_dist_profile_compute.dart';
import '../compute/profile_peak_classify.dart';
import '../history/msg_history.dart';
import '../bridge/chan_bridge.dart';
import '../models/kline_combine_bundle.dart';
import '../models/zs_frame.dart';
import '../models/buy1_frame.dart';
import '../models/sell1_frame.dart';
import '../models/buy2_frame.dart';
import '../models/sell2_frame.dart';
import '../models/buy_n_frame.dart';
import '../models/sell_n_frame.dart';
import '../models/bs_verdict_frame.dart';
import '../models/k0_confirm_signal.dart';
import '../models/bar_crosshair_feature.dart';
import '../models/k0_line.dart';
import '../models/k1_bar.dart';
import '../models/k1_bar_view.dart';
import '../models/kline_bar.dart';
import '../models/chart_indicator.dart';
import '../models/chip_config.dart';
import '../models/tick_dist_config.dart';
import '../models/peak_rank_config.dart';
import '../models/kline_combine_frame.dart';
import '../models/pre_first_fractal_mode.dart';
import '../models/bar_feature_lookup.dart';
import '../models/incremental_lookup.dart';
import '../models/level_models.dart';
import '../models/k1_analysis.dart';
import 'chart_level_line_style.dart';
import 'crosshair_tooltip_panel.dart';
import 'crosshair_tooltip_bridge.dart';
import 'fractal_confirm_paint.dart';
import 'indicator_legend.dart';
import 'indicator_picker_chip.dart';
import 'indicator_picker_overlay.dart';
import 'kline_axis_format.dart';
import 'kline_chip.dart';
import 'kline_viewport.dart';
import 'gesture_wheel.dart';
import '../audio/metal_sfx.dart';
import 'package:chan_kline/theme/app_palette.dart';

/// 按有序 `idx` 二分查找一根 K；找不到返回 null。
/// bars 正常是 0..n-1 连续，但十字/过滤切片后不保证下标等于 idx，所以统一二分。
KlineBar? _barAtIndex(List<KlineBar> bars, int idx) {
  var lo = 0;
  var hi = bars.length - 1;
  while (lo <= hi) {
    final mid = (lo + hi) >> 1;
    final v = bars[mid].idx;
    if (v == idx) return bars[mid];
    if (v < idx) {
      lo = mid + 1;
    } else {
      hi = mid - 1;
    }
  }
  return null;
}

/// 按 x 找包含该 bar 的合并框下标（frames 按 x1 有序；正常 1 只、边界 2 只）。
/// 返回按原列表下标升序的命中集合；用于替代逐框线性扫描。
List<int> _combineFrameHitsAt(List<KlineCombineFrame> frames, int x) {
  if (frames.isEmpty) return const <int>[];
  var lo = 0;
  var hi = frames.length - 1;
  var last = -1;
  while (lo <= hi) {
    final mid = (lo + hi) >> 1;
    if (frames[mid].x1 <= x) {
      last = mid;
      lo = mid + 1;
    } else {
      hi = mid - 1;
    }
  }
  if (last < 0) return const <int>[];
  final hits = <int>[];
  for (var i = last; i >= 0; i--) {
    final f = frames[i];
    if (x >= f.x1 && x <= f.x2) hits.add(i);
    if (f.x1 < x && f.x2 < x) break;
  }
  return hits.reversed.toList(growable: false);
}

/// 由 K0 截止根的 low/high/close 与编号配置，给筹码/笔数峰按 ±档上色，生成延长线标记。
/// label=档号（-1/+2/IN1…），画在延长线左端。
List<({double price, String label, Color color})> _buildChipPeakMarks(
  ChipProfileData profile,
  double low,
  double high,
  double close,
  PeakRankConfig rank,
) {
  if (profile.isEmpty) return const [];
  final rows = classifyProfilePeaks(
    profile: profile,
    low: low,
    high: high,
    close: close,
    rank: rank,
  );
  return [
    for (final r in rows)
      (
        price: r.price,
        label: r.nameSuffix,
        color: ChipProfilePainter.peakRingColor(r.nameSuffix),
      ),
  ];
}

/// 十字线三态：双击循环 off → 全开(含tooltip) → 仅线(关tooltip) → off。
enum CrosshairMode {
  /// 关闭：恢复抓取光标与普通拖拽观感
  off,
  /// 十字线 + 价格标签 + K0/Kn 信息框
  withTooltip,
  /// 十字线 + 价格标签，隐藏信息框
  linesOnly,
}

/// 主/副图指标全屏选择层（仅伸展钮唤起）。
enum _IndicatorPickerPane { none, main, sub }

/// 双指缩放主方向：手势开始时锁定，避免斜向抖动抢轴。
enum _PinchZoomAxis { undecided, horizontal, vertical }

/// 主图同级别连线配色（与 [ChartLevelLineStyle] 同层同色）。
abstract final class ChartLineColors {
  /// K0连线 = 展示层 K0 蓝
  static Color get bi => ChartLevelLineStyle.colorForDisplayKn(0);
  /// K1连线 = 展示层 K1 黄
  static Color get seg => ChartLevelLineStyle.colorForDisplayKn(1);
}

/// K 线图：主图 + 副图（可多指标叠加），支持高度分割拖动。
class KlineChart extends StatefulWidget {
  const KlineChart({
    super.key,
    required this.bars,
    this.chipBars,
    this.period = 'tick',
    required this.combineFrames,
    required this.k0ConfirmSignals,
    required this.barFeatures,
    required this.k0Lines,
    required this.k1BarViews,
    required this.k1CombineFrames,
    required this.k1Analysis,
    required this.mainIndicators,
    required this.subIndicators,
    this.levels = const [],
    this.zsK0Frames = const [],
    this.buy1K0Frames = const [],
    this.sell1K0Frames = const [],
    this.buy2K0Frames = const [],
    this.sell2K0Frames = const [],
    this.buyNK0Frames = const [],
    this.sellNK0Frames = const [],
    this.defaultK0Policy = 'pending',
    this.truncationCheck = true,
    this.earlyDynamicUnit = true,
    this.preFirstFractalMode = PreFirstFractalMode.defaultMode,
    this.showBuildingDash = true,
    this.judgmentHistoryByKn = const {},
    this.zsJudgmentHistoryByKn = const {},
    this.zsConfirmHistoryByKn = const {},
    this.buy1HistoryByKn = const {},
    this.sell1HistoryByKn = const {},
    this.buy2HistoryByKn = const {},
    this.sell2HistoryByKn = const {},
    this.buyNHistoryByKn = const {},
    this.sellNHistoryByKn = const {},
    this.bsVerdictHistoryByKn = const {},
    this.overlayBsVerdictWrong = true,
    this.adjacentRatioHistoryByKn = const {},
    this.stepRhythmHistoryByKn = const {},
    this.lineSlopeHistoryByKn = const {},
    this.onMainIndicatorsChanged,
    this.onSubIndicatorsChanged,
    this.localBaiduOn,
    this.onLocalBaiduChanged,
    this.localMarginOn,
    this.onLocalMarginChanged,
    this.localBillboardOn,
    this.onLocalBillboardChanged,
    this.localBaiduSubOn,
    this.onLocalBaiduSubChanged,
    this.localEastmoneyOn,
    this.onLocalEastmoneyChanged,
    this.localEastmoneySubOn,
    this.onLocalEastmoneySubChanged,
    this.localTvSubOn,
    this.onLocalTvSubChanged,
    this.indicatorsEnabled = true,
    this.autoFollowLatest = false,
    this.isPlaying = false,
    this.onTapStepBack,
    this.onTapPlay,
    this.onTapStepForward,
    this.onLongPressReset,
    this.onLongPressResetStop,
    this.onLongPressReload,
    this.onLongPressPlayStart,
    this.onLongPressPlayStop,
    this.onWheelRestartFirst,
    this.onWheelRunToEnd,
    this.onWheelSettings,
    this.onWheelTogglePlay,
    this.chipConfig = const ChipConfig(),
    this.tickDistConfig = const TickDistConfig(),
    this.mathIndicatorConfig = const MathIndicatorConfig(),
    this.mathFreezeStore,
    this.diverFreezeStore,
    this.chipPeakStore,
    this.chipOnlyMode = false,
    this.baiduLevels = const [],
    this.marginRows = const [],
    this.billboardRows = const [],
    this.baiduSeries = const [],
    this.baiduEvents = const [],
    this.eastmoneySeries = const [],
    this.eastmoneyEvents = const [],
    this.tvRows = const [],
    this.lookupEngine,
    this.sessionAsOfBundle,
    this.sessionAsOfAsync = false,
    this.sessionAsOfRevision = 0,
    this.strategySignals = const [],
    this.strategyFills = const [],
    this.strategyRoundBySignalId = const {},
    this.highlightedStrategyIds = const {},
    this.focusBarIdx,
    this.focusBarEpoch = 0,
    this.onStrategySignalTap,
    this.mobileLayout = false,
    this.tapFlashEnabled = false,
    this.tooltipBridge,
    this.dockTooltipPanel = false,
    this.interactive = true,
    this.ownsKeyboard = true,
    this.sync,
    this.onViewportChanged,
    this.onTickDotTap,
    this.onTickDotDrag,
    this.onTickDotDragEnd,
    this.onCandleGrab,
    this.onCandleDrag,
    this.onCandleDragEnd,
    this.onCandleDraw,
    this.candleDrawAnchorIdx = -1,
    this.showDrawZones = false,
    this.selectedTickIdx = -1,
    this.displayLevel,
    this.viewportKey,
    this.crosshairOwnerKey,
    this.crosshairMatchMode = CrosshairMatchMode.levelIdx,
    this.viewportMinSpan = 1,
    this.forceSubPane = false,
    this.subPanePlaceholder = '副图未启用（点副图左上角指标按钮可勾选）',
    /// 步进当步下标（与主界面 `_stepIdx` 同构）：用于末根 K 影线粗细（未确认 vs 已确认）。
    /// -1 表示未步进或未知，一律按已确认处理。
    this.stepIdx = -1,
    this.stepSerial = 0,
    this.resetViewSerial = 0,
  });

  final List<KlineBar> bars;
  /// 筹码专用 bars：全历史底座（负下标）+ 当前区间；null=与 [bars] 相同。
  /// 只喂筹码直方图/峰线/陈浩副图，不改主图坐标、缠论与笔数分布。
  final List<KlineBar>? chipBars;
  /// 加载周期键（tick=分笔画点；其它画蜡烛）
  final String period;
  final List<KlineCombineFrame> combineFrames;
  final List<K0ConfirmSignal> k0ConfirmSignals;
  final List<BarCrosshairFeature> barFeatures;
  final List<K0Line> k0Lines;
  final List<K1BarView> k1BarViews;
  final List<KlineCombineFrame> k1CombineFrames;
  final K1AnalysisBundle k1Analysis;

  /// N 段流水线全量输出（十字线 as-of 重绘与 tooltip N 段块查表用）
  final List<LevelBundle> levels;
  /// K0中枢（原生分钟K段；Rust zs_k0_frames）
  final List<ZSFrame> zsK0Frames;
  /// K0一买（Rust buy1_k0_frames）
  final List<Buy1Frame> buy1K0Frames;
  /// K0一卖（Rust sell1_k0_frames）
  final List<Sell1Frame> sell1K0Frames;
  /// K0二买（Rust buy2_k0_frames）
  final List<Buy2Frame> buy2K0Frames;
  /// K0二卖（Rust sell2_k0_frames）
  final List<Sell2Frame> sell2K0Frames;
  /// K0三类+买
  final List<BuyNFrame> buyNK0Frames;
  /// K0三类+卖
  final List<SellNFrame> sellNK0Frames;
  final Set<MainChartIndicator> mainIndicators;
  final Set<SubChartIndicator> subIndicators;
  final String defaultK0Policy;
  /// 截断监察：十字线 as-of 本地重算K1合并时与 Rust 同开关
  final bool truncationCheck;
  /// 层级早生成动态单元：十字线 as-of 本地重算 bundle 时与 Rust 同开关
  final bool earlyDynamicUnit;
  /// 首分型前合并框口径（种子框 / 高高 / 低低）：只影响首分型前那段合并框
  /// 的绘制与 tooltip 的 MG/MD，其它结构不受影响。
  final PreFirstFractalMode preFirstFractalMode;
  /// 构建中/未确认元素虚线开关：开=末组合并框虚线 + K0/K1/KN 构建中连线虚线；关=全部实线（不区分构建中）
  final bool showBuildingDash;
  /// 分型判断会话事件日志（main 步进累积；换股才清空）
  final Map<int, List<FractalJudgmentEvent>> judgmentHistoryByKn;
  /// 中枢判断会话历史（与中枢同号）
  final Map<int, List<ZsSignalEvent>> zsJudgmentHistoryByKn;
  /// 中枢确认会话历史（与中枢同号）
  final Map<int, List<ZsSignalEvent>> zsConfirmHistoryByKn;
  /// 一类买会话事件日志（对齐分型判断：成立当步冻结 x）
  final Map<int, List<Buy1Frame>> buy1HistoryByKn;
  /// 一类卖会话事件日志
  final Map<int, List<Sell1Frame>> sell1HistoryByKn;
  /// 二类买会话事件日志
  final Map<int, List<Buy2Frame>> buy2HistoryByKn;
  /// 二类卖会话事件日志
  final Map<int, List<Sell2Frame>> sell2HistoryByKn;
  /// 三类+买会话事件日志
  final Map<int, List<BuyNFrame>> buyNHistoryByKn;
  /// 三类+卖会话事件日志
  final Map<int, List<SellNFrame>> sellNHistoryByKn;
  /// BSP 在线对错会话
  final Map<int, List<BsVerdictFrame>> bsVerdictHistoryByKn;
  /// 错标叠加 X
  final bool overlayBsVerdictWrong;
  /// Kn相邻比例会话历史（显示层 → 点列）
  final Map<int, List<AdjacentRatioPoint>> adjacentRatioHistoryByKn;
  /// Kn步进节奏会话历史
  final Map<int, List<StepRhythmLinePoint>> stepRhythmHistoryByKn;
  /// Kn连线斜率会话历史
  final Map<int, List<LineSlopePoint>> lineSlopeHistoryByKn;
  final ValueChanged<Set<MainChartIndicator>>? onMainIndicatorsChanged;
  final ValueChanged<Set<SubChartIndicator>>? onSubIndicatorsChanged;
  /// 分窗本窗本地开启的百度六项（受控值；不传则用窗内自管状态）。
  /// 父层据此汇总各窗并集，供全局顶栏图例展示「百度」图形+名称（不带数值）。
  final Set<MainChartIndicator>? localBaiduOn;
  /// 本窗百度六项本地开关变更回调（仅分窗由父层传入）。
  final ValueChanged<Set<MainChartIndicator>>? onLocalBaiduChanged;
  /// 分窗本窗本地开启的两融三项（受控值；不传则用窗内自管状态）。
  /// 父层据此汇总各窗并集，供全局顶栏图例展示「两融」图形+名称（不带数值）。
  final Set<SubChartIndicator>? localMarginOn;
  /// 本窗两融三项本地开关变更回调（仅分窗由父层传入）。
  final ValueChanged<Set<SubChartIndicator>>? onLocalMarginChanged;
  /// 分窗本窗本地开启的龙虎榜五项（受控值；不传则用窗内自管状态）。
  /// 父层据此汇总各窗并集，供全局顶栏图例展示「龙虎榜」图形+名称（不带数值）。
  final Set<MainChartIndicator>? localBillboardOn;
  /// 本窗龙虎榜五项本地开关变更回调（仅分窗由父层传入）。
  final ValueChanged<Set<MainChartIndicator>>? onLocalBillboardChanged;
  /// 分窗本窗本地开启的百度副图四十项（受控值；不传则用窗内自管状态）。
  /// 父层据此汇总各窗并集，供全局顶栏图例展示图形+名称（不带数值）。
  final Set<SubChartIndicator>? localBaiduSubOn;
  /// 本窗百度副图本地开关变更回调（仅分窗由父层传入）。
  final ValueChanged<Set<SubChartIndicator>>? onLocalBaiduSubChanged;
  /// 分窗本窗本地开启的东财主图十项（受控值；不传则用窗内自管状态）。
  final Set<MainChartIndicator>? localEastmoneyOn;
  final ValueChanged<Set<MainChartIndicator>>? onLocalEastmoneyChanged;
  /// 分窗本窗本地开启的东财副图二十六项（受控值；不传则用窗内自管状态）。
  final Set<SubChartIndicator>? localEastmoneySubOn;
  final ValueChanged<Set<SubChartIndicator>>? onLocalEastmoneySubChanged;
  /// 分窗本窗本地开启的 TV评级副图八项（受控值；不传则用窗内自管状态）。
  final Set<SubChartIndicator>? localTvSubOn;
  final ValueChanged<Set<SubChartIndicator>>? onLocalTvSubChanged;
  /// 无数据时禁止点主/副图指标入口
  final bool indicatorsEnabled;
  final bool autoFollowLatest;
  /// 是否正在逐K播放（中间区单击立即暂停，不走双击延迟）
  final bool isPlaying;
  /// 步进序号：主界面每步进一次 +1。数据长度变化时据此区分
  /// 「步进」与「换股/换周期/重载」，只有步进才走保持位置口径。
  final int stepSerial;
  /// 恢复布局序号：主界面点「恢复布局」+1，各窗复位视口并恢复旧自动归位逻辑。
  final int resetViewSerial;
  /// 筹码分布配置（总开关/桶宽/峰线等）
  final ChipConfig chipConfig;
  /// 笔数分布配置（主图左侧；仅 K0）
  final TickDistConfig tickDistConfig;
  /// 数学指标参数（均线/通道/MACD/BOLL/RSI/KDJ/Demark）
  final MathIndicatorConfig mathIndicatorConfig;
  /// Math 会话冻结仓（有则主图/副图/十字读仓，禁整表回写）
  final MathSeriesFreezeStore? mathFreezeStore;
  /// 背驰会话冻结仓（本层力度；旧格不改）
  final DivergenceFreezeStore? diverFreezeStore;
  /// K0 筹码峰价序列（主图折线 + 回测同源）
  final ChipPeakFreezeStore? chipPeakStore;
  /// chip 分支：仅显示筹码分布，关闭所有缠论渲染
  final bool chipOnlyMode;
  /// 百度价位爬虫数据（按当前股票代码读 CSV；空=不画）。
  final List<BaiduLevelRow> baiduLevels;
  /// 两融爬虫数据（按当前股票代码读 margin.csv；空=不画）。
  final List<MarginRow> marginRows;
  /// 龙虎榜爬虫事件（按当前股票代码读 billboard.csv；空=不画）。
  final List<BillboardRow> billboardRows;
  /// 百度全部指标系列长表（baidu_series.csv；空=不画）。
  final List<BaiduSeriesRow> baiduSeries;
  /// 百度技术事件（baidu_events.csv；空=不画）。
  final List<BaiduEventRow> baiduEvents;
  /// 东财系列长表（eastmoney_series.csv；空=不画）。
  final List<EastmoneySeriesRow> eastmoneySeries;
  /// 东财事件（eastmoney_events.csv；空=不画）。
  final List<EastmoneyEventRow> eastmoneyEvents;
  /// TV 技术评级快照（tv_rating.csv，来源 TradingView；空=不画）。
  final List<TvRatingRow> tvRows;
  /// 会话增量 Lookup；Painter / 十字 / chip 复用同一份，禁止各画一次 Full build。
  final IncrementalBarFeatureLookup? lookupEngine;
  /// 步进当步仓：十字 asOf 优先取这份（与当时管道仓同构），未命中才回落 Full FFI。
  final KlineCombineBundle? Function(int asOf)? sessionAsOfBundle;
  /// true 时 asOf 由后台 isolate 计算：未就绪返回 null 不回落本地满量同步重算。
  final bool sessionAsOfAsync;
  /// 后台 asOf 结果版本；变化时使十字渲染缓存失效并重取。
  final int sessionAsOfRevision;

  /// 策略买/卖点：有成交才画，位置用成交根；与缠论 1Ba 分开。
  final List<SignalEvent> strategySignals;
  final List<Fill> strategyFills;
  final Map<String, int> strategyRoundBySignalId;
  final Set<String> highlightedStrategyIds;
  /// 报告点交易时把这根 K 滚进视窗
  final int? focusBarIdx;
  final int focusBarEpoch;
  final ValueChanged<SignalEvent>? onStrategySignalTap;
  /// 手机布局：指标 chip 全宽、不预留桌面窗控区
  final bool mobileLayout;
  /// 点击热区闪光是否开启（安卓交互模式，含分窗；与布局无关）。
  final bool tapFlashEnabled;

  /// 十字线 tooltip 桥：向父布局广播「是否显示 + 当前行」，供停靠为左侧子窗口。
  /// 为 null 时 tooltip 仍按原悬浮态绘制（移动端/未停靠）。
  final CrosshairTooltipBridge? tooltipBridge;

  /// 是否将 tooltip 停靠为左侧独立子窗口（由父布局渲染），而非 chart 内部悬浮。
  /// 移动端传 false，保持原悬浮态。
  final bool dockTooltipPanel;

  /// 当前步进到哪一根（`idx`）；与主界面步进一致。-1=不按末根态加粗影线。
  final int stepIdx;

  /// 本窗是否可交互（第二版：分窗里每一格都是 true）。
  ///
  /// 保留该开关是为了「仅筹码」等只读展示场景；层级分窗不再靠它区分主/被动窗，
  /// 每窗都接手势、都有自己的视口与指标面板。
  final bool interactive;

  /// 是否由本窗注册全局键盘监听。
  ///
  /// 分窗时只有一格为 true：`HardwareKeyboard` 是全局的，若每窗都注册，
  /// 按一次方向键会步进 N 次。其余窗仍可用鼠标点左/中/右热区步进。
  final bool ownsKeyboard;

  /// 层级分窗联动控制器；单图模式为 null（行为与分窗功能上线前完全一致）。
  final ChartSyncController? sync;

  /// 视口（缩放/平移/换数据）变化后的回调：画板用它刷新圆点命中与聚焦框。
  final VoidCallback? onViewportChanged;

  /// 分笔（tick）圆点被点击时的回调：画板用它做「点圆点=选中」。
  /// 只在分笔周期生效。
  final void Function(int barIdx)? onTickDotTap;

  /// 分笔圆点被拖动时的回调：dx/dy 为像素位移，参数为被拖圆点下标。
  /// 画板用它改价格（上下）与位置提示。
  final void Function(int barIdx, double dx, double dy)? onTickDotDrag;

  /// 分笔圆点拖动结束（松手）。
  final VoidCallback? onTickDotDragEnd;

  /// K线画板：左键拖动空白处，松手生成一根 K 线。
  ///
  /// [cursorBarIdx] 为光标所在的 K 下标（画板据此把新 K 落在光标处，
  /// 而不是永远排在序列末尾）。
  final void Function(
    double startPrice,
    double currentPrice,
    bool finished,
    int? cursorBarIdx,
  )? onCandleDraw;

  /// K线画板：当前被选中 K 的下标（-1=无选中），是「画新 K」的锚点。
  ///
  /// 只有指针落在该 K 槽位右缘以右的空白处才允许开始绘制；空 board 例外
  /// （否则永远画不出第一根）。闸不过的空白拖动一律归平移/十字线逻辑。
  final int candleDrawAnchorIdx;

  /// K线画板：是否绘制「移动区 / 绘制区」色块（2026-11-17 用户要求）。
  ///
  /// 选中一根 K 后：该 K 的槽位 = 移动区（抓着拖=整根平移），
  /// 槽位右缘到绘图区右边 = 绘制区（按下拖=画新 K）。
  /// 颜色随鼠标所在区域加深，让用户一眼看出当前能干什么。
  final bool showDrawZones;

  /// K线画板：按住了某根 K 线本体（2026-11-16 起不分部位）。
  ///
  /// 这条通道与分笔圆点命中（[onTickDotTap]）完全独立：圆点通道只认识
  /// `close` 价格，抓不到 K 线实体；本通道走 `kline_candle_geometry.dart`，
  /// 与蜡烛绘制同源，故「画在哪就抓得到哪」。
  /// 语义为整根平移：抓实体/影线任意处都是拖动整根 K（形状不变）。
  final void Function(int barIdx)? onCandleGrab;

  /// K线画板：拖动被抓住的 K 线（dy 为像素位移，dx 保留参数当前恒 0）。
  ///
  /// 钳制在画板侧做：被拖 K 的最高/最低不得越过按下时其余可见 K 的
  /// 极值区间，防止价格区间被撑爆、其余 K 被压成一条线。
  final void Function(int barIdx, double dx, double dy)? onCandleDrag;

  /// K线画板：拖动结束（松手）。
  final VoidCallback? onCandleDragEnd;

  /// 当前被选中的分笔圆点下标（-1=无）。画板用它画聚焦标识。
  final int selectedTickIdx;

  /// 本窗只画哪一层：null = 单图集成（现状，按勾选画全部层）；0..9 = 只画该层。
  ///
  /// 注意：`mainIndicators` / `subIndicators` 仍传**全量**勾选集，
  /// 因为指标选择面板要能配置所有层；真正绘制时按本字段过滤
  /// （见 `_drawnMains` / `_drawnSubs`）。
  final int? displayLevel;

  /// 视口在 [sync] 里的键。null = 用 displayLevel（主图分窗口径）。
  ///
  /// K线画板必须传**槽位号**：左上/左下/右下三窗 displayLevel 都是 0，
  /// 按层号取会共用同一视口（缩放互相掐死、K 线间距畸变）。
  final int? viewportKey;

  /// 十字线联动的真实身份键。
  ///
  /// 旧层级窗为 null → 回退 [displayLevel]；K线画板传 slot（0/1/2/3），
  /// 因为它的 5m/15m 窗 displayLevel 都是 0，用层号会被误判成「主窗自己」。
  final int? crosshairOwnerKey;

  /// 十字线联动口径。默认 [CrosshairMatchMode.levelIdx] 保持旧行为；
  /// 画板跨周期传 [CrosshairMatchMode.timeMs]，按 timeMs 对位且不动视口。
  final CrosshairMatchMode crosshairMatchMode;

  /// 本窗视口最少可见槽数。画板设 24，避免只有几根 K 时一根占满整屏。
  final double viewportMinSpan;

  /// 强制保留副图带（分窗时用于对齐几何）。
  ///
  /// 分窗要求各窗主/副比例一致：否则同一价格的横线在不同窗会落在不同像素行。
  /// 勾了与没勾副图指标都要占同样的高度。
  final bool forceSubPane;

  /// [forceSubPane] 为真且该层没有副图指标时的占位文案。
  final String subPanePlaceholder;

  /// 点击左/中/右：后退 / 播放暂停 / 前进
  final VoidCallback? onTapStepBack;
  final VoidCallback? onTapPlay;
  final VoidCallback? onTapStepForward;

  /// 长按左/中/右：左=按住步退（松开停）/ 重新加载 / 右=按住播放（松开暂停）
  final VoidCallback? onLongPressReset;
  final VoidCallback? onLongPressResetStop;
  final VoidCallback? onLongPressReload;
  /// 右边界长按开始/结束：按住持续播放，松开即暂停（原「一次性走完」已迁到顶栏）。
  final VoidCallback? onLongPressPlayStart;
  final VoidCallback? onLongPressPlayStop;
  /// 安卓轮盘一次性动作：退至首根 / 进至末根 / 设置 / 播放暂停。
  final VoidCallback? onWheelRestartFirst;
  final VoidCallback? onWheelRunToEnd;
  final VoidCallback? onWheelSettings;
  final VoidCallback? onWheelTogglePlay;

  @override
  State<KlineChart> createState() => _KlineChartState();
}

class _ChartRenderCache {
  Object? buildingK0Key;
  List<DisplayBuildingLine>? buildingK0Lines;
  final Map<int, ({Object key, List<DisplayBuildingLine> lines})>
      buildingLevelLines =
      <int, ({Object key, List<DisplayBuildingLine> lines})>{};
  final Map<int, ({Object key, Set<int> poles})> stampedPoles =
      <int, ({Object key, Set<int> poles})>{};
  final Map<
      int,
      ({
        Object source,
        Map<(int, int, int), LevelConfirm> index
      })> levelConfirmIndex = <int, ({Object source, Map<(int, int, int), LevelConfirm> index})>{};
  final Map<int, ({Object key, List<LevelSegmentN> segs})> asOfSegments =
      <int, ({Object key, List<LevelSegmentN> segs})>{};
  final Map<int, ({Object key, bool covers})> trackCovers =
      <int, ({Object key, bool covers})>{};
  ({Object key, List<KlineCombineFrame> frames})? effectiveK0;
  ({Object key, List<K1BarView> views})? effectiveK1BarViews;
  ({Object key, List<KlineCombineFrame> frames})? effectiveK1Frames;
}

class _KlineChartState extends State<KlineChart> {
  /// 本窗自己的视口：分窗时按层号从 [ChartSyncController.viewportFor] 取，
  /// 单图模式自持一份。第二版起不再全窗共用一个对象（各窗可独立缩放/平移）。
  late KlineViewport _viewport = _resolveViewport();

  KlineViewport _resolveViewport() {
    final s = widget.sync;
    final key = widget.viewportKey ?? widget.displayLevel;
    final vp = s != null && key != null
        ? s.viewportFor(key)
        : KlineViewport();
    vp.minViewSpan = widget.viewportMinSpan;
    return vp;
  }

  /// 本窗在十字线联动里的身份：画板=slot，旧层级窗=displayLevel。
  /// 三者（视口键、联动键、层号）在画板里必须解耦，否则周期窗互判为主窗。
  int? get _effectiveOwnerKey =>
      widget.crosshairOwnerKey ?? widget.viewportKey ?? widget.displayLevel;

  /// 副图整块是否被「小眼睛」收起（只影响本窗，不落盘）。
  bool _subPaneHidden = false;
  /// 安卓交互模式点击热区反馈：0 左 / 1 中 / 2 右，null=不显示。
  /// 单击一闪（120ms）；长按按住持续；播放中按触发区持续。
  int? _tapFlashZone; // 单击一闪的区
  Timer? _tapFlashTimer;
  int? _holdZone; // 长按按住的区（0/2），松手清除
  int? _playTriggerZone; // 触发播放的区（1 中区单击 / 2 长按右区），播放中持续显示

  // ===== 安卓交互：长按中间区弹出的手势轮盘 =====
  /// 轮盘是否激活（长按中区触发；激活期间禁用双指捏合）。
  bool _wheelActive = false;
  /// 轮盘圆心（手指按下点，本地坐标）。
  Offset _wheelCenter = Offset.zero;
  /// 当前高亮扇区（-1=未选中）。
  int _wheelSelected = -1;
  /// 已从扇区滑出、进入对应操作模式时的动作（null=仍在选扇区）。
  WheelAction? _wheelAction;
  /// 手指是否已离开过中心区（回中心仅清除高亮、允许再次滑出重选，不永久取消）。
  bool _wheelLeftCenter = false;
  /// 回中心判定半径：随当前轮盘半径变化。
  double get _wheelCancelRadius =>
      _wheelRadius * GestureWheel.cancelRadiusFactor;
  /// 轮盘触发时的 plot 几何（供竖向缩放/十字线用）。
  double _wheelPlotTop = 0;
  double _wheelContentBottom = 0;
  /// 上一次 move 的本地坐标（缩放/十字线滑动增量用）。
  Offset? _wheelLastPos;
  /// 轮盘半径（按屏幕宽度自适应，通常为 GestureWheel.defaultRadius）。
  double _wheelRadius = GestureWheel.defaultRadius;
  /// 确认区【内边界】=盘面小圆边缘（1.0R）。手指越过它进入小圆与外圈大圆之间的环带即触发。
  double get _wheelConfirmRadius =>
      _wheelRadius * GestureWheel.confirmRadiusFactor;
  /// 手指当前是否落在确认环带内（小圆 1.0R 与大圆 confirmOuterFactor 之间），用于环带变绿。
  bool _wheelInConfirmZone = false;
  /// 轮盘圆心（全屏 Overlay 坐标；方向判定仍用本地 _wheelCenter）。
  Offset _wheelGlobalCenter = Offset.zero;
  /// 轮盘的全屏 Overlay（避免在单个窗格 / 分窗格内被 Clip 裁掉）。
  OverlayEntry? _wheelOverlay;

  /// 当前该显示反馈的区：长按 > 播放 > 单击一闪。
  int? get _feedbackZone {
    // 轮盘激活期间隐藏播放/暂停等热区反馈（避免与轮盘重叠）。
    if (_wheelActive) return null;
    if (_holdZone != null) return _holdZone;
    if (widget.isPlaying && _playTriggerZone != null) return _playTriggerZone;
    return _tapFlashZone;
  }

  /// 反馈区对应的图标方向：左=步退 ◀ / 右=步进 ▶ / 中=播放▶ 暂停⏸。
  IconData _feedbackIcon(int zone) {
    if (zone == 0) return Icons.keyboard_arrow_left;
    if (zone == 2) return Icons.keyboard_arrow_right;
    return widget.isPlaying ? Icons.pause : Icons.play_arrow;
  }
  /// 双击三态：开十字线 → 关 tooltip → 全关
  CrosshairMode _crosshairMode = CrosshairMode.off;
  double? _crosshairX;
  double? _crosshairY;
  int? _crosshairBarIdx;
  /// 十字线“贴最右端步进”标记：十字线态按→到最右端转步进后，bars 变长，
  /// didUpdateWidget 会重置十字线，故用此标记在重建后把十字线重新吸附到新最右端，
  /// 实现“按住→连续步进”。左移/手动移线即解除（见 _moveCrosshairBy/_updateCrosshairAt）。
  bool _crosshairPinRightmost = false;

  bool get _crosshairEnabled => _crosshairMode != CrosshairMode.off;

  /// 十字信息是否显示。
  /// 停靠态由共享面板统一显示；分窗悬浮态只有开启十字线的主窗显示，
  /// 被动窗只跟十字线，不跟着长出信息窗。
  bool get _crosshairShowTooltip {
    final s = widget.sync;
    if (s != null && s.crosshairOn) {
      if (!widget.dockTooltipPanel) return _iAmCrosshairOwner && s.crosshairTooltip;
      return s.crosshairTooltip;
    }
    return _crosshairMode == CrosshairMode.withTooltip;
  }
  /// tooltip 滚轮下翻（显示 tooltip 时接管滚轮，不缩放）
  final _tooltipScroll = ScrollController();
  int? _tooltipScrollBarIdx;
  final GlobalKey _tooltipKey = GlobalKey();
  /// 分笔刚进图：未做实质操作前全屏太极，操作后恢复圆点。
  bool _tickIdleYinYang = true;
  bool _panning = false;
  Offset? _panStart;
  double _panStartYShift = 0;
  double _panStartViewMin = 0;
  double _panStartViewMax = 0;
  /// 主/副图指标选择层：伸展钮打开全屏列表
  _IndicatorPickerPane _pickerPane = _IndicatorPickerPane.none;
  /// 向右箭头：展示已选指标名 + 变量读数（主/副各一）
  bool _mainIndicatorReadoutExpanded = true;
  bool _subIndicatorReadoutExpanded = true;
  /// 左上角单击灰度关闭的指标（仍在选择集中，再点可打开）
  Set<MainChartIndicator> _mutedMains = {};
  Set<SubChartIndicator> _mutedSubs = {};
  /// 分窗各窗独立的百度六项本地开启集（默认全关；只影响本窗，不写全局勾选集）。
  /// 2026-12-17：百度六项默认关闭后，分窗不能再用「从全局勾选集扣静音」表达开启，
  /// 改为本窗显式本地开启集，各层级窗互不影响。
  Set<MainChartIndicator> _localBaiduOnState = {};
  Set<MainChartIndicator> get _localBaiduOn =>
      widget.localBaiduOn ?? _localBaiduOnState;

  /// 分窗各窗独立的两融三项本地开启集（默认全关；只影响本窗，不写全局勾选集，
  /// 与百度六项同一模型）。
  Set<SubChartIndicator> _localMarginOnState = {};
  Set<SubChartIndicator> get _localMarginOn =>
      widget.localMarginOn ?? _localMarginOnState;

  /// 分窗各窗独立的龙虎榜五项本地开启集（默认全关；只影响本窗，
  /// 不写全局勾选集，与百度六项同一模型）。
  Set<MainChartIndicator> _localBillboardOnState = {};
  Set<MainChartIndicator> get _localBillboardOn =>
      widget.localBillboardOn ?? _localBillboardOnState;

  /// 分窗各窗独立的百度副图四十项本地开启集（默认全关；只影响本窗，
  /// 不写全局勾选集，与百度价位同一模型）。
  Set<SubChartIndicator> _localBaiduSubOnState = {};
  Set<SubChartIndicator> get _localBaiduSubOn =>
      widget.localBaiduSubOn ?? _localBaiduSubOnState;

  /// 分窗各窗独立的东财主图十项本地开启集（默认全关；只影响本窗）。
  Set<MainChartIndicator> _localEastmoneyOnState = {};
  Set<MainChartIndicator> get _localEastmoneyOn =>
      widget.localEastmoneyOn ?? _localEastmoneyOnState;

  /// 分窗各窗独立的东财副图二十六项本地开启集（默认全关；只影响本窗）。
  Set<SubChartIndicator> _localEastmoneySubOnState = {};
  Set<SubChartIndicator> get _localEastmoneySubOn =>
      widget.localEastmoneySubOn ?? _localEastmoneySubOnState;

  /// 分窗各窗独立的 TV评级副图八项本地开启集（默认全关；只影响本窗）。
  Set<SubChartIndicator> _localTvSubOnState = {};
  Set<SubChartIndicator> get _localTvSubOn =>
      widget.localTvSubOn ?? _localTvSubOnState;

  /// 滚轮缩放轴（2026-12-03 用户要求）：默认横向。滚轮时顶边栏出现方向标志，
  /// 点一下切换横/竖。分窗/画板方向按 owner 记在 [ChartSyncController]；
  /// 单图（sync=null）用本地兜底，各窗互不影响。
  bool _localZoomHorizontal = true;
  bool _zoomBadgeVisible = false;
  Timer? _zoomBadgeTimer;

  /// 胶囊方向状态在联动控制器里的归属窗：画板用 slot，层级窗用层号。
  int get _zoomAxisOwner => widget.crosshairOwnerKey ?? widget.displayLevel ?? 0;

  /// 当前窗的缩放方向：true=横向，false=竖向。
  bool get _zoomHorizontal {
    final s = widget.sync;
    return s == null ? _localZoomHorizontal : s.zoomHorizontalFor(_zoomAxisOwner);
  }
  final _mainChipBarKey = GlobalKey();
  final _subChipBarKey = GlobalKey();
  double _mainChipBarHeight = 0;
  double _subChipBarHeight = KlineViewport.subIndicatorChipBand;
  /// 手机双指缩放
  bool _pinchScaling = false;
  double _pinchScaleBaseline = 1.0;
  _PinchZoomAxis _pinchAxis = _PinchZoomAxis.undecided;
  double _pinchAccumDx = 0;
  double _pinchAccumDy = 0;
  static const _pinchAxisLockSlop = 10.0;
  Size _chartSize = Size.zero;
  /// 上次通知外部的视口签名（只在真变化时回调，避免自激重建）。
  String? _lastNotifiedViewportSig;
  /// 画板：正在拖动的分笔圆点下标（null=未在拖）。
  int? _tickDragIdx;
  /// 画板：正在拖动的 K 线部位（null=未在拖）。
  int? _candleDragIdx;
  Offset? _candleDragStart;
  Offset? _tickDragStart;
  int? _candleDrawPointer;
  double? _candleDrawStartPrice;
  double? _candleDrawPrice;
  /// 画板：拖动期间冻结的价格区间（避免区间随被拖 K 变形导致映射漂移）。
  PriceRange? _frozenPriceRange;

  /// 左中右热区：用 Listener 优先吃点击（避免卡顿时被 GestureDetector 拖拽抢走）
  Offset? _zonePointerDown;
  int? _zonePointerId;
  bool _zoneMoved = false;
  static const _zoneTapSlop = 18.0;
  /// 最近一帧主图上下界（供 pointer 热区回调）
  double _zonePlotTop = KlineViewport.padT;
  double _zoneContentBottom = 0;
  PriceRange? _hitPriceRange;
  /// K线画板：最近一次鼠标悬停的 X（画「移动区/绘制区」高亮用）。
  /// 只在 showDrawZones 时更新；离开/无悬停时保持上次值即可。
  double? _hoverZoneX;
  double _hitMainH = 1;

  /// 中间区自管双击：避免左/右连点被系统双击手势吞掉
  static const _doubleTapMs = 280;
  Timer? _middleTapTimer;
  DateTime? _lastMiddleTapAt;
  Offset? _lastMiddleTapPos;

  /// Ctrl 拖线（2026-12-17 用户口径）：十字线开启时按住 Ctrl，
  /// **K 线图数据（asOf 结构、合并框、展示轨、指标）保持不变**（冻在按下 Ctrl 时的 as-of），
  /// 仅十字信息窗口随十字线当前所在根动态读取历史十字信息；
  /// 竖线与横线仍可移动，只有定位时间（竖线吸附的 K）与价格线跟着走。
  bool _crosshairFrozen = false;
  /// 冻结来源是否为轮盘“向后移动”：轮盘冻结独立于键盘 Ctrl，
  /// 指针移动 / 键盘同步都不能把它自动解除，只有切换十字线模式或关闭十字线才解除。
  bool _crosshairWheelFreeze = false;
  /// 冻结那一刻的 as-of（K0 idx），冻结期间图表绘制一律用它而不是当前线所在根。
  int? _frozenAsOf;
  /// 冻结那一刻十字线吸附的 bar 下标：副图 chip 读数与面板读数都锚在它上面。
  int? _frozenBarIdx;
  /// 轮盘「向后移动」松手时留下的冻结起点竖线（bars 下标）。
  /// 只画一根与十字线竖线同样式的竖线；关闭/切换十字线模式或重新选择动作时清除。
  int? _crosshairAnchorBarIdx;
  /// Ctrl+拖动：只移线不平移视口（冻结期间整图不许动）。
  bool _crosshairCtrlDrag = false;

  /// 单图模式自持的主/副比例；分窗模式统一读写 [ChartSyncController.mainFraction]，
  /// 这样任何一窗拖动分割线，所有窗几何一起变（十字横线才能对齐）。
  double _localMainFraction = ChartSyncController.kDefaultMainFraction;

  double get _mainFraction =>
      widget.sync?.mainFraction ?? _localMainFraction;

  set _mainFraction(double v) {
    final s = widget.sync;
    if (s != null) {
      s.setMainFraction(v);
    } else {
      _localMainFraction = v;
    }
  }

  static const _minMainFraction = 0.22;
  static const _maxMainFraction = 0.92;
  bool _splitDragging = false;
  double _splitDragStartY = 0;
  double _splitDragStartFraction = ChartSyncController.kDefaultMainFraction;
  double _chartBodyH = 1;
  static const _subChipBarHeightDefault = KlineViewport.subIndicatorChipBand;

  /// 十字线 as-of 中枢 bundle 缓存（逐K当下 Rust 重算）
  int? _zsAsOfCacheKey;
  KlineCombineBundle? _zsAsOfBundle;
  Object? _zsAsOfDataKey;

  /// 十字线防抖：线立即跟手（只重画十字线层），停稳后再整窗重算底图/连线/信息面板。
  static const int _crosshairSettleMs = 40;
  Timer? _crosshairSettleTimer;
  final ValueNotifier<int> _crosshairRepaint = ValueNotifier<int>(0);
  Object? _tooltipRowsCacheKey;
  List<CrosshairTooltipRow>? _tooltipRowsCache;

  /// 构建中连线 / 线条闸门派生缓存：由 State 持有并传给每次新建的 painter，
  /// 所以纯平移/缩放（painter 重建但数据、asOf、层级未变）仍能命中上一帧结果。
  /// key 用 record：列表按引用、标量按值，数据或口径一变 key 就不同。
  final _ChartRenderCache _renderCache = _ChartRenderCache();

  /// 同帧 asOf 视图：Painter / 十字 / chip 复用，禁止三次 Math 短前缀。
  /// 分窗时改用 [ChartSyncController.asOfCache]：同一 `(asOf, gen)` 10 个窗只算一次。
  final AsOfLookupCache _localAsOfCache = AsOfLookupCache();

  AsOfLookupCache get _asOfCache => widget.sync?.asOfCache ?? _localAsOfCache;

  KlineCombineBundle? _bundleForZsAsOf(int? asOf) {
    if (asOf == null) return null;
    // chip 分支无缠论数据：禁止 as-of 全量 FFI（日志：2.6万根≈13–18s 卡死）
    // 踩坑：chipOnlyMode 下 _bundleForZsAsOf 必须返回 null，
    // 否则 paint() 会走 asOf 短前缀 Full FFI；十字每帧移动会卡死。
    if (widget.chipOnlyMode) {
      return null;
    }
    // 分窗：先命中全窗共享仓，避免 10 个窗各自重取同一段 as-of 结构。
    final dataKey = widget.bars;
    final shared = widget.sync;
    if (shared != null &&
        shared.zsAsOfKey == asOf &&
        identical(shared.zsAsOfDataKey, dataKey) &&
        shared.zsAsOfBundle != null) {
      _zsAsOfCacheKey = asOf;
      _zsAsOfBundle = shared.zsAsOfBundle;
      _zsAsOfDataKey = dataKey;
      return shared.zsAsOfBundle;
    }
    if (_zsAsOfCacheKey == asOf &&
        identical(_zsAsOfDataKey, dataKey) &&
        _zsAsOfBundle != null) {
      return _zsAsOfBundle;
    }
    final snap = widget.sessionAsOfBundle?.call(asOf);
    if (snap != null) {
      _rememberZsAsOf(asOf, dataKey, snap);
      return snap;
    }
    // 后台 asOf 尚未算完：不缓存空结果、不回落本地满量同步重算，避免卡住手势帧。
    if (widget.sessionAsOfAsync && widget.sessionAsOfBundle != null) {
      return null;
    }
    final slice = widget.bars.where((b) => b.idx <= asOf).toList();
    if (slice.isEmpty) return null;
    try {
      final bundle = ChanBridge.instance.buildKlineCombineBundle(
        slice,
        truncationCheck: widget.truncationCheck,
        earlyDynamicUnit: widget.earlyDynamicUnit,
        preFirstHighHigh:
            widget.preFirstFractalMode == PreFirstFractalMode.highHigh,
      );
      _rememberZsAsOf(asOf, dataKey, bundle);
      return bundle;
    } catch (_) {
      return null;
    }
  }

  void _rememberZsAsOf(int asOf, Object dataKey, KlineCombineBundle bundle) {
    _zsAsOfCacheKey = asOf;
    _zsAsOfBundle = bundle;
    _zsAsOfDataKey = dataKey;
    final shared = widget.sync;
    shared?.zsAsOfKey = asOf;
    shared?.zsAsOfBundle = bundle;
    shared?.zsAsOfDataKey = dataKey;
  }

  /// 数据/口径变化时作废 as-of 结构缓存（本窗 + 全窗共享槽，含数据身份）。
  void _clearAsOfCaches() {
    _zsAsOfCacheKey = null;
    _zsAsOfBundle = null;
    _zsAsOfDataKey = null;
    _asOfCache.clear();
    final shared = widget.sync;
    shared?.zsAsOfKey = null;
    shared?.zsAsOfBundle = null;
    shared?.zsAsOfDataKey = null;
  }

  /// 一次 step 一份 Lookup：引擎热路径；无引擎才回落 Full（测试/筹码）。
  BarFeatureLookup _lookupForPaint({
    int? asOf,
    KlineCombineBundle? asOfBundle,
    List<CrosshairTooltipRow> zsAfterK0 = const [],
    Map<int, List<CrosshairTooltipRow>> knZsAfterKn = const {},
    Set<SubChartIndicator> subIndicators = const {},
  }) {
    final engine = widget.lookupEngine;
    if (engine != null && !engine.isEmpty) {
      // 主图这五类轨迹按全历史逐柱读 lookup：勾选时才补齐全表，避免拖累默认启动。
      if (_needsFullLookupHistory) engine.ensureFull();
      if (asOf != null && asOfBundle != null && asOf < engine.step) {
        final cache = _asOfCache;
        if (!cache.matches(asOf, engine.gen)) {
          final bars = widget.bars;
          final prefixBars = (asOf >= 0 &&
                  asOf < bars.length &&
                  bars[asOf].idx == asOf)
              ? bars.sublist(0, asOf + 1)
              : bars.where((b) => b.idx <= asOf).toList();
          final view = engine.asOfView(
            asOf: asOf,
            asOfBundle: asOfBundle,
            prefixBars: prefixBars,
          );
          cache.byIdx = view.byIdx;
          cache.totalLevels = view.totalLevels;
          cache.maxBsClass = view.maxBsClass;
          cache.asOf = asOf;
          cache.gen = engine.gen;
        }
        return BarFeatureLookup.fromCached(
          byIdx: cache.byIdx!,
          totalLevels: cache.totalLevels,
          zsAfterK0: zsAfterK0,
          knZsAfterKn: knZsAfterKn,
          maxBsClass: cache.maxBsClass,
        );
      }
      return engine.toLookup(
        zsAfterK0: zsAfterK0,
        knZsAfterKn: knZsAfterKn,
      );
    }
    final tipLevels = asOf != null
        ? (asOfBundle?.levels ?? const <LevelBundle>[])
        : widget.levels;
    final tipK0Confirms = asOf != null
        ? (asOfBundle?.k0Confirms ?? const <K0ConfirmSignal>[])
        : widget.k0ConfirmSignals;
    final tipZsK0 = asOf != null
        ? (asOfBundle?.zsK0Frames ?? const <ZSFrame>[])
        : widget.zsK0Frames;
    // 首分型前合并框口径：绘制与 tooltip 必须同源，否则十字线上写的 MG/MD
    // 会和纸上画的框对不上。只动合并框（K0 / 各层 / K1），GG/DD 等其它字段不碰。
    final pfSubWindow = widget.displayLevel != null;
    final pfMode = widget.preFirstFractalMode;
    final pfK0Frames = applyPreFirstFractalMode(
      _effectiveK0CombineFrames,
      mode: pfMode,
      subWindow: pfSubWindow,
      earlyDynamicUnit: widget.earlyDynamicUnit,
    );
    final pfK1Frames = applyPreFirstFractalMode(
      _effectiveK1CombineFrames,
      mode: pfMode,
      subWindow: pfSubWindow,
      earlyDynamicUnit: widget.earlyDynamicUnit,
    );
    final pfLevels = applyPreFirstFractalToLevels(
      tipLevels,
      mode: pfMode,
      subWindow: pfSubWindow,
      earlyDynamicUnit: widget.earlyDynamicUnit,
    );
    return BarFeatureLookup.build(
      bars: widget.bars,
      combineFrames: pfK0Frames,
      k0Confirms: tipK0Confirms,
      barFeatures: widget.barFeatures,
      k0Lines: widget.k0Lines,
      k1Analysis: widget.k1Analysis,
      levels: pfLevels,
      k1CombineFrames: pfK1Frames,
      buy1HistoryByKn: widget.buy1HistoryByKn,
      sell1HistoryByKn: widget.sell1HistoryByKn,
      buy2HistoryByKn: widget.buy2HistoryByKn,
      sell2HistoryByKn: widget.sell2HistoryByKn,
      buyNHistoryByKn: widget.buyNHistoryByKn,
      sellNHistoryByKn: widget.sellNHistoryByKn,
      adjacentRatioHistoryByKn: widget.adjacentRatioHistoryByKn,
      stepRhythmHistoryByKn: widget.stepRhythmHistoryByKn,
      lineSlopeHistoryByKn: widget.lineSlopeHistoryByKn,
      subIndicators: subIndicators,
      truncationCheck: widget.truncationCheck,
      judgmentHistoryByKn: widget.judgmentHistoryByKn,
      zsJudgmentHistoryByKn: widget.zsJudgmentHistoryByKn,
      zsConfirmHistoryByKn: widget.zsConfirmHistoryByKn,
      asOf: asOf,
      zsAfterK0: zsAfterK0,
      knZsAfterKn: knZsAfterKn,
      mathIndicatorConfig: widget.mathIndicatorConfig,
      mathFreezeStore: widget.mathFreezeStore,
      diverFreezeStore: widget.diverFreezeStore,
      zsK0Frames: tipZsK0,
    );
  }

  Set<SubChartIndicator> get _activeSubs => widget.subIndicators;

  Set<MainChartIndicator> get _activeMains => widget.mainIndicators;

  /// 读 featureLookup 全历史轨迹的主图类别（默认关闭；勾选时才要求全表）。
  bool get _needsFullLookupHistory => _drawnMains.any(
    (e) =>
        e.kind == MainIndicatorKind.regressionChannel ||
        e.kind == MainIndicatorKind.fxQuadPair ||
        e.kind == MainIndicatorKind.fxChordTranslated ||
        e.kind == MainIndicatorKind.fxBottomSnug ||
        e.kind == MainIndicatorKind.fxTopSnug,
  );

  /// 实际绘制/读数：已选减去灰度关闭（单图口径）。
  ///
  /// 分窗时再按 [KlineChart.displayLevel] 过滤：本窗只画自己那层。
  /// 指标选择面板仍拿全量 `widget.mainIndicators`，所以这里不能改 `_activeMains`。
  Set<MainChartIndicator> get _drawnMains {
    final lv = widget.displayLevel;
    if (lv == null) return _levelMains.difference(_mutedMains);
    return drawnMainIndicatorsForLevel(
      level: lv,
      selected: _effectiveSelectedMains,
      muted: _mutedMains,
      catalog: _mainCatalog,
    );
  }

  /// 本窗生效的主图勾选集：单图直接用全局集；分窗里非百度/龙虎榜项取
  /// 全局集本层子集，百度六项/龙虎榜五项改取本窗本地开启集
  /// （默认全关，各层级窗互不影响，全局集里的该两类不串窗）。
  Set<MainChartIndicator> get _effectiveSelectedMains {
    if (widget.displayLevel == null) return _activeMains;
    return <MainChartIndicator>{
      ..._activeMains.where((e) =>
          !e.kind.isBaiduLocal && !e.kind.isBillboard && !e.kind.isEastmoneyLocal),
      ..._localBaiduOn,
      ..._localBillboardOn,
      ..._localEastmoneyOn,
    };
  }

  /// 实际绘制的副图指标：分窗时只画本层；本层没勾副图就留空
  /// （分窗不再默认补量柱；副图带高度仍由 [KlineChart.forceSubPane] 保证一致，
  /// 不影响十字横线对齐）。
  Set<SubChartIndicator> get _drawnSubs {
    final lv = widget.displayLevel;
    if (lv == null) return _levelSubs.difference(_mutedSubs);
    return drawnSubIndicatorsForLevel(
      level: lv,
      selected: _activeSubs,
      muted: _mutedSubs,
      localMarginOn: _localMarginOn,
      localBaiduOn: _localBaiduSubOn,
      localEastmoneyOn: _localEastmoneySubOn,
      localTvOn: _localTvSubOn,
    );
  }

  /// 本窗生效的副图勾选集：单图直接用全局集；分窗里非两融项取全局集本层子集，
  /// 两融三项改取本窗本地开启集（默认全关，各层级窗互不影响）。
  Set<SubChartIndicator> get _effectiveSelectedSubs {
    if (widget.displayLevel == null) return _activeSubs;
    return <SubChartIndicator>{
      ..._activeSubs.where((e) =>
          !e.kind.isMargin &&
          !e.kind.isBaiduSub &&
          !e.kind.isEastmoneySub &&
          !e.kind.isTvSub),
      ..._localMarginOn,
      ..._localBaiduSubOn,
      ..._localEastmoneySubOn,
      ..._localTvSubOn,
    };
  }

  /// 本窗显示层在全局勾选集里的子集（分窗时用于 chip 展示与读数）。
  Set<MainChartIndicator> get _levelMains {
    final lv = widget.displayLevel;
    if (lv == null) return _activeMains;
    return _activeMains.where((e) => e.displayLevel == lv).toSet();
  }

  Set<SubChartIndicator> get _levelSubs {
    final lv = widget.displayLevel;
    if (lv == null) return _activeSubs;
    // 两融三项跨层：本窗本地开启的并入本层（chip/读数与绘制同口径）。
    return <SubChartIndicator>{
      ..._activeSubs.where((e) =>
          e.displayLevel == lv &&
          !e.kind.isMargin &&
          !e.kind.isBaiduSub &&
          !e.kind.isEastmoneySub &&
          !e.kind.isTvSub),
      ..._localMarginOn,
      ..._localBaiduSubOn,
      ..._localEastmoneySubOn,
      ..._localTvSubOn,
    };
  }

  /// 当前数据最高 Kn → 动态生成可选指标
  int get _maxKn => chartMaxKn(
        levels: widget.levels,
        k0Lines: widget.k0Lines,
      );

  List<MainChartIndicator> get _mainCatalog =>
      buildMainIndicatorCatalog(_maxKn);

  List<SubChartIndicator> get _subCatalog =>
      buildSubIndicatorCatalog(_maxKn, truncationCheck: widget.truncationCheck);

  /// 指标选择面板实际列出的主图条目。
  ///
  /// 第二版口径：每窗只列本层指标（K1 窗只有 K1 的主图项，K0 窗只有 K0 的），
  /// 勾选也只作用于本层；单图集成（[KlineChart.displayLevel] 为 null）仍列全部层。
  List<MainChartIndicator> get _pickerMainCatalog {
    final lv = widget.displayLevel;
    if (lv == null) return _mainCatalog;
    // 百度母类六项/龙虎榜母类五项是跨层标记（只挂 K0 显示层）：每个层级窗
    // 的选择面板都要能开关它们，否则 K1/K2 窗无入口。
    // 面板展示时由 sharedLevelItem 并入本窗层级区块（不再额外冒出 K0 区块）。
    return _mainCatalog
        .where((e) =>
            e.displayLevel == lv ||
            e.kind.isBaiduLocal ||
            e.kind.isBillboard ||
            e.kind.isEastmoneyLocal)
        .toList();
  }

  /// 同 [_pickerMainCatalog]，副图版。
  List<SubChartIndicator> get _pickerSubCatalog {
    final lv = widget.displayLevel;
    if (lv == null) return _subCatalog;
    // 两融母类三项是跨层副图（只挂 K0）：每个层级窗的选择面板都要能开关它们，
    // 面板展示时由 sharedLevelItem 并入本窗层级区块（不再额外冒出 K0 区块）。
    return _subCatalog
        .where((e) =>
            e.displayLevel == lv ||
            e.kind.isMargin ||
            e.kind.isBaiduSub ||
            e.kind.isEastmoneySub ||
            e.kind.isTvSub)
        .toList();
  }

  /// 副图是否展开（无勾选副图指标则收起整块副图区）。
  /// 分窗模式 [KlineChart.forceSubPane] 恒为真：各窗几何必须一致，否则十字横线对不齐。
  /// 第二版起再叠一层「小眼睛」：收起后主图吃满，但勾选不丢，点眼睛可恢复。
  bool get _showSubPane => !_subPaneHidden && _subPaneVisible;

  /// 本窗是否存在副图块（有勾选副图，或分窗强制占位）。
  bool get _subPaneVisible =>
      _levelSubs.isNotEmpty || widget.forceSubPane;

  double _resolveMainPlotTop(BuildContext context) {
    // 桌面：原有顶留白。
    if (!widget.tapFlashEnabled) return KlineViewport.padT;
    // 安卓交互（含分窗）：外层 _buildAndroidShell 已把图表区贴到顶栏 Legend 下沿，
    // 此处不再叠加安全区，避免指标名称行与 Legend 之间出现大空隙；仅预留 chip 行高度。
    final chipExtra = _mainIndicatorReadoutExpanded ? _mainChipBarHeight : 0.0;
    return KlineViewport.mainIndicatorToggleBand + chipExtra;
  }

  /// 选择集增删后同步静音集：新勾选项默认打开绘制（不再自动 muted）。
  void _syncMutedWithSelection({
    Set<MainChartIndicator>? previousMains,
    Set<SubChartIndicator>? previousSubs,
  }) {
    final oldM = previousMains ?? <MainChartIndicator>{};
    final oldS = previousSubs ?? <SubChartIndicator>{};
    final addedM = _activeMains.difference(oldM);
    final addedS = _activeSubs.difference(oldS);
    _mutedMains = _mutedMains.intersection(_activeMains);
    _mutedSubs = _mutedSubs.intersection(_activeSubs);
    for (final e in addedM) {
      _mutedMains.remove(e);
    }
    for (final e in addedS) {
      _mutedSubs.remove(e);
    }
    for (final e in _activeSubs) {
      if (e.kind == SubIndicatorKind.divergence &&
          isMacdDivergenceAlgo(e.diverAlgo)) {
        _mutedSubs.remove(SubChartIndicator.macd(e.kn));
      }
    }
  }

  void _measureSubChipBar() {
    if (!mounted) return;
    final renderBox =
        _subChipBarKey.currentContext?.findRenderObject() as RenderBox?;
    if (renderBox != null && renderBox.hasSize) {
      final measured = renderBox.size.height + 4;
      final h = math.min(measured, KlineViewport.subIndicatorChipMaxBand);
      if ((h - _subChipBarHeight).abs() > 0.5) {
        setState(() => _subChipBarHeight = h);
      }
      // 分窗：被动窗没有这条胶囊条，照抄可交互窗量到的高度，
      // 保证各窗副图内区同高（不影响主图与十字线）。
      widget.sync?.setSubChipBand(h);
    }
  }

  void _measureMainChipBar() {
    if (!mounted || !_mainIndicatorReadoutExpanded) {
      if (_mainChipBarHeight != 0) {
        setState(() => _mainChipBarHeight = 0);
      }
      return;
    }
    final renderBox =
        _mainChipBarKey.currentContext?.findRenderObject() as RenderBox?;
    if (renderBox != null && renderBox.hasSize) {
      final h = math.min(
        renderBox.size.height + 2,
        KlineViewport.mainIndicatorChipMaxBand,
      );
      if ((h - _mainChipBarHeight).abs() > 0.5) {
        setState(() => _mainChipBarHeight = h);
      }
    }
  }

  void _closeTooltipKeepCrosshair() {
    if (!_crosshairShowTooltip) return;
    setState(() => _crosshairMode = CrosshairMode.linesOnly);
    // 关闭钮在面板上，面板在主图外面：点下去的瞬间鼠标会被算进主窗口，
    // 主窗口接手十字线后会把信息开关重新打开。短暂禁止升回，关闭才生效。
    final b = widget.tooltipBridge;
    if (b != null) {
      b.suppressTooltipUntilMs =
          DateTime.now().millisecondsSinceEpoch + 600;
      b.shown.value = false;
    }
    // 分窗时信息开关存在联动控制器里：只改本窗，广播仍带着「开着」，
    // 面板会立刻被重新打开。这里只改共用信息开关，不重新 broadcast 本窗的
    // 坐标/层号，避免关闭钮落在被动窗时偷换主窗、挪走十字线。
    final s = widget.sync;
    if (s != null && s.crosshairOn) {
      s.setCrosshairTooltip(false);
    }
    _publishTooltipToBridge();
  }

  /// 直接关闭十字线（轮盘“关闭十字线”/退出路径共用）：
  /// 清理冻结快照、停靠信息窗与多窗联动状态。
  void _closeCrosshair() {
    _clearTickIdleYinYang(rebuild: false);
    _endCrosshairFreeze(rebuild: false);
    setState(_clearCrosshairState);
    _publishTooltipToBridge(forceShown: false);
    final sync = widget.sync;
    if (sync != null) {
      _iAmCrosshairOwner = false;
      sync.publishCrosshair(on: false);
    }
  }

  /// 向父层桥广播 tooltip 状态（停靠子窗口用）：显示态 + 当前聚焦 K 的行。
  /// 无桥或内部悬浮态(dockTooltipPanel=false)时为空操作。
  void _publishTooltipToBridge({bool? forceShown}) {
    final b = widget.tooltipBridge;
    if (b == null || !widget.dockTooltipPanel) return;
    // 分窗时信息只由鼠标所在的主窗发布：被动窗也广播会把别的层盖上来。
    final s = widget.sync;
    if (forceShown == null &&
        s != null &&
        s.crosshairOn &&
        !_iAmCrosshairOwner) {
      // 主窗已经换走：只是不再由本窗写内容，面板本身不能在这里关掉。
      // 以前直接置 false，鼠标一跨窗，信息面板就消失了。
      return;
    }
    final show = forceShown ?? _crosshairShowTooltip;
    b.shown.value = show;
    if (show && _crosshairBarIdx != null) {
      var rows = _tooltipRowsForBar(_crosshairBarIdx!);
      // 安卓横向停靠面板（tapFlashEnabled + 停靠）：第三方数据源没数据时补占位横线，
      // 让「百度/东财/两融/龙虎榜/TV」这些类别始终占一块。
      // 桌面/悬浮面板 tapFlashEnabled=false，不受影响。
      if (widget.tapFlashEnabled && widget.dockTooltipPanel) {
        rows = _withEmptySourcePlaceholders(rows, _crosshairBarIdx!);
      }
      b.rows.value = rows;
    }
  }

  /// 为没有生成任何行的第三方数据源补一条「类别: 【—】」占位行。
  /// 用 label 前缀判断该类别在 [rows] 里是否已有真实数据行：
  /// - 百度价位/全部 label 形如「百度xxx」；东财「东财xxx」；两融「两融xxx」
  /// - 龙虎榜「龙虎榜」；TradingView 技术评级「TV评级」
  /// 只要该类别一个真实行都没有，就插入一条占位，value 用 boxNum(null)=【—】。
  List<CrosshairTooltipRow> _withEmptySourcePlaceholders(
    List<CrosshairTooltipRow> rows,
    int barIdx,
  ) {
    final hasLabel = <String, bool>{
      '百度': false,
      '东财': false,
      '两融': false,
      '龙虎榜': false,
      'TV': false, // TradingView 技术评级，label 前缀形如「TV评级」
    };
    for (final r in rows) {
      if (r.isSeparator || r.isStar) continue;
      for (final k in hasLabel.keys.toList()) {
        if (r.label.startsWith(k)) hasLabel[k] = true;
      }
    }
    // 各类别的数据源是否加载（没加载必然没数据；加载了也可能当前根没匹配到值）。
    // 这里统一以「rows 里有没有该类别的真实行」为准：没有就占位。
    final placeholders = <CrosshairTooltipRow>[];
    for (final k in hasLabel.keys) {
      if (hasLabel[k] == false) {
        placeholders.add(CrosshairTooltipRow.kv(k, CrosshairTooltipRow.boxNum(null)));
      }
    }
    if (placeholders.isEmpty) return rows;
    return [
      ...rows,
      const CrosshairTooltipRow.starSeparator(),
      ...placeholders,
    ];
  }

  // ───────────────────────── 层级分窗联动 ─────────────────────────

  bool _crosshairBroadcastScheduled = false;

  /// 本窗当前是不是十字线「主窗」：只有主窗会广播。
  ///
  /// 非主窗的十字线是联动控制器画上去的，若它们也广播，会把主窗刚设的
  /// bar/价格原样盖回去，甚至互相抢主窗。只有用户在本窗开十字线/点图/按方向键
  /// 时才升级为主窗（见 `_cycleCrosshair` / `_onZoneTapAt` / `_moveCrosshairBy`）。
  bool _iAmCrosshairOwner = false;

  /// 本帧结束后把十字线状态广播给其余窗（只能在帧后做：广播会触发别的窗 setState，
  /// 在 build 期间直接 notify 会撞「setState during build」）。
  void _scheduleCrosshairBroadcast() {
    if (widget.sync == null) return;
    if (_crosshairBroadcastScheduled) return;
    _crosshairBroadcastScheduled = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _crosshairBroadcastScheduled = false;
      if (!mounted) return;
      _publishCrosshairNow();
    });
  }

  /// 把本窗十字线广播出去：bar 下标 + 该像素对应的价格 + 主窗层号。
  ///
  /// 主窗层号变化时，[ChartSyncController] 会把其余窗视口切到主窗同一段，
  /// 这样「同一根 K 同一列、同一价格同一行」只在十字线开启时成立；
  /// 平时各窗各缩各的，互不牵连。
  void _publishCrosshairNow() {
    final s = widget.sync;
    if (s == null || !_iAmCrosshairOwner) return;
    final on = _crosshairEnabled && _crosshairBarIdx != null;
    if (!on) {
      _iAmCrosshairOwner = false;
      s.publishCrosshair(on: false);
      return;
    }
    s.publishCrosshair(
      on: true,
      barIdx: _crosshairBarIdx,
      price: _crosshairPriceNow(),
      ownerLevel: widget.displayLevel,
      ownerKey: _effectiveOwnerKey,
      matchMode: widget.crosshairMatchMode,
      barTimeMs: _crosshairTimeMsNow(),
      // 信息开关只升不降：鼠标刚跨进本窗时，本窗本地还停在「只有十字线」，
      // 若按本地状态广播会把共用开关关掉，面板跟着消失。
      // 关掉信息只能走关闭按钮（它直接发 tooltip:false，并在随后一小段时间
      // 禁止这里升回去，否则点关闭时鼠标进入主窗又把它打开）。
      tooltip: (s.crosshairTooltip ||
              _crosshairMode == CrosshairMode.withTooltip) &&
          !(widget.tooltipBridge?.tooltipSuppressed ?? false),
      // Ctrl 冻结图表：线照常广播给其余窗（各窗同步跟手），各窗图表按冻结点固定；
      // 十字信息面板由当前鼠标所在窗按本窗当前十字线根动态重算。
      dataFrozen: _crosshairFrozen,
      frozenTimeMs: _frozenBarTimeMs(),
      anchorTimeMs: _crosshairAnchorTimeMsNow(),
    );
  }

  /// 冻结那根 K 的时间戳：被动窗按时刻对齐各自的图表 as-of（信息面板仍随线重算）。
  int? _frozenBarTimeMs() {
    final i = _frozenBarIdx;
    if (i == null || widget.bars.isEmpty) return null;
    return widget.bars[i.clamp(0, widget.bars.length - 1)].timeMs;
  }

  /// 轮盘冻结起点锚线那根 K 的时间戳：供其它联动窗画同一根锚点竖线。
  int? _crosshairAnchorTimeMsNow() {
    final i = _crosshairAnchorBarIdx;
    if (i == null || widget.bars.isEmpty) return null;
    return widget.bars[i.clamp(0, widget.bars.length - 1)].timeMs;
  }

  double? _crosshairPriceNow() {
    final pr = _hitPriceRange;
    final y = _crosshairY;
    if (pr == null || y == null) return null;
    final plotH = _zoneContentBottom - _zonePlotTop;
    if (plotH <= 0) return null;
    return pr.priceFromY(y, _zonePlotTop, plotH);
  }

  /// 主窗十字线所在 K 的时间戳，供跨周期窗按「同一时刻」对位。
  int? _crosshairTimeMsNow() {
    final idx = _crosshairBarIdx;
    if (idx == null || idx < 0 || idx >= widget.bars.length) return null;
    return widget.bars[idx].timeMs;
  }

  /// 被动窗：把联动控制器广播的十字线落到本窗坐标系。
  ///
  /// 直接在 build 里改字段（不 setState）：随后的 `segAsOf` 与 painter
  /// 都读同一份 `_crosshairBarIdx`，保证被动窗与 K0 窗取的是同一时刻的 as-of，
  /// 不会出现「K0 回看历史、其余窗却显示末态」的未来数据。
  void _applySyncedCrosshair({
    required double width,
    required double plotTop,
    required double contentBottom,
    required PriceRange priceRange,
  }) {
    final s = widget.sync;
    if (s == null) return;
    final barIdx = s.crosshairBarIdx;
    if (!s.crosshairOn || barIdx == null || widget.bars.isEmpty) {
      _crosshairMode = CrosshairMode.off;
      _crosshairX = null;
      _crosshairY = null;
      _crosshairBarIdx = null;
      _crosshairAnchorBarIdx = null;
      return;
    }
    // Ctrl/轮盘冻结图表绘制：先按联动广播对齐本窗冻结点（只冻图表 as-of），
    // 再走下面实时更新十字线位置；十字信息窗仍按当前根动态重算。
    _applySyncedDataFreeze();
    final anchorMs = s.crosshairAnchorTimeMs;
    _crosshairAnchorBarIdx = anchorMs == null
        ? null
        : barIndexAtTimeMs(widget.bars, anchorMs);
    // 跨窗同步主窗冻结点，各窗图表保持按下 Ctrl 时的画面；
    // 十字信息窗口由当前鼠标所在窗按本窗当前十字线根动态补算（不拍行快照）。
    final plotH = math.max(1.0, contentBottom - plotTop);
    // 信息开关跟着共用状态走：鼠标还没进本窗时，本窗也要知道信息开着，
    // 否则鼠标一进来就按「只有十字线」广播，把面板关掉。
    _crosshairMode = s.crosshairTooltip
        ? CrosshairMode.withTooltip
        : CrosshairMode.linesOnly;
    final int idx;
    if (s.crosshairMatchMode == CrosshairMatchMode.timeMs &&
        s.crosshairBarTimeMs != null) {
      // 跨周期口径：按时刻找本窗覆盖该时刻的 K。各窗 bars 数量差 N/5/15 倍，
      // 直接 clamp 同一个下标会指到错误时刻；同时绝不平移视口，
      // 保持用户要求的「各窗缩放/平移始终独立」。
      idx = barIndexAtTimeMs(widget.bars, s.crosshairBarTimeMs!);
    } else {
      // 层级分窗口径：各窗 bars 同源同长，下标直接套用；
      // 绝不自动平移被动窗，各窗视口（位置/缩放）始终独立。
      idx = barIdx.clamp(0, widget.bars.length - 1);
    }
    _crosshairBarIdx = idx;
    _crosshairX = _viewport.barCenterX(idx, width);
    final price = s.crosshairPrice;
    final y = price == null
        ? plotTop + plotH / 2
        : priceRange.yOf(price, plotTop, plotH);
    _crosshairY = y.clamp(plotTop, contentBottom).toDouble();
  }

  /// 被动窗按联动广播同步 Ctrl 图表冻结（只在 build 里直接写字段，不 setState）。
  ///
  /// 只冻结本窗图表 as-of（各窗图表保持按下 Ctrl 时的画面）；十字信息面板
  /// 行不缓存，仍由当前十字线所在根动态重算。
  void _applySyncedDataFreeze() {
    // 本窗轮盘发起的冻结尚未广播完成时，不被联动里的旧状态清掉。
    if (_crosshairWheelFreeze) return;
    final s = widget.sync;
    if (s == null) return;
    final frozenTimeMs = s.crosshairFrozenTimeMs;
    if (!s.crosshairDataFrozen || frozenTimeMs == null) {
      if (_crosshairFrozen || _crosshairAnchorBarIdx != null) {
        _crosshairFrozen = false;
        _crosshairWheelFreeze = false;
        _frozenBarIdx = null;
        _frozenAsOf = null;
        _crosshairAnchorBarIdx = null;
        _crosshairCtrlDrag = false;
      }
      return;
    }
    if (_crosshairFrozen && _frozenAsOf != null) return;
    final fi = barIndexAtTimeMs(widget.bars, frozenTimeMs);
    final bar = widget.bars[fi.clamp(0, widget.bars.length - 1)];
    _crosshairFrozen = true;
    _frozenBarIdx = fi;
    _frozenAsOf = bar.idx;
  }

  @override
  void initState() {
    super.initState();
    // 第二版：每窗一份视口，各自初始化，互不牵连。
    _resetViewport();
    _tickIdleYinYang = widget.period == 'tick';
    _syncMutedWithSelection();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      if (_mainIndicatorReadoutExpanded) _measureMainChipBar();
      if (_subIndicatorReadoutExpanded) _measureSubChipBar();
      // 停靠面板是共享桥：新窗初建时先清掉上一次遗留的 shown，避免旧面板复活。
      if (widget.dockTooltipPanel) _publishTooltipToBridge(forceShown: false);
      if (_iAmCrosshairOwner) _publishCrosshairNow();
    });
    _bindInteraction();
    // Ctrl 冻结：每个窗各注册一份键盘监听（只处理 Ctrl 的按下/松开，不会重复步进）。
    HardwareKeyboard.instance.addHandler(_handleModifierKey);
    // tooltip 桥：注入 scroll 控制器与关闭回调，供父层停靠子窗口复用
    if (widget.tooltipBridge != null) {
      widget.tooltipBridge!.scrollController = _tooltipScroll;
      widget.tooltipBridge!.onRequestClose = _closeTooltipKeepCrosshair;
    }
  }

  /// 绑定交互：
  /// - 全局键盘只由 [KlineChart.ownsKeyboard] 那一格注册（方向键是全局事件，
  ///   N 个窗各注册一次会一次步进 N 根）；
  /// - 所有分窗都监听联动控制器（十字线接管、主副比例变化）。
  void _bindInteraction() {
    if (widget.ownsKeyboard) {
      HardwareKeyboard.instance.addHandler(_handleHardwareKey);
    }
    widget.sync?.addListener(_onSyncChanged);
    widget.sync?.crosshairVisualListenable
        .addListener(_onSyncCrosshairVisual);
  }

  /// 被动窗收到十字线坐标窄通知：只更新本窗十字线几何并重画十字线层；
  /// 换根时才防抖刷新本窗底图（不触发整棵分窗树 rebuild）。
  void _onSyncCrosshairVisual() {
    if (!mounted) return;
    final s = widget.sync;
    if (s == null || !s.crosshairOn || widget.bars.isEmpty) return;
    if (_iAmCrosshairOwner) return;
    if (_crosshairMode == CrosshairMode.off) return;
    final barIdx = s.crosshairBarIdx;
    if (barIdx == null) return;
    final idx = s.crosshairMatchMode == CrosshairMatchMode.timeMs &&
            s.crosshairBarTimeMs != null
        ? barIndexAtTimeMs(widget.bars, s.crosshairBarTimeMs!)
        : barIdx.clamp(0, widget.bars.length - 1);
    final barChanged = idx != _crosshairBarIdx;
    _crosshairBarIdx = idx;
    if (_chartSize.width > 0) {
      _crosshairX = _viewport.barCenterX(idx, _chartSize.width);
    }
    final pr = _hitPriceRange;
    final plotH = math.max(1.0, _zoneContentBottom - _zonePlotTop);
    final price = s.crosshairPrice;
    if (price != null && pr != null && _zoneContentBottom > _zonePlotTop) {
      _crosshairY = pr
          .yOf(price, _zonePlotTop, plotH)
          .clamp(_zonePlotTop, _zoneContentBottom)
          .toDouble();
    } else if (_crosshairY == null && _zoneContentBottom > _zonePlotTop) {
      _crosshairY = _zonePlotTop + plotH / 2;
    }
    _bumpCrosshairRepaint();
    if (barChanged) _scheduleCrosshairSettle();
  }

  void _onSyncChanged() {
    if (!mounted) return;
    final s = widget.sync;
    if (s != null) {
      // 别的窗把十字线关了：本地状态跟着清（含 tooltip）。
      // 但「本窗刚开、还没广播出去」这一段不能清：联动控制器此时仍是 off，
      // 若在此清掉，十字线会在广播前自我消失（副图比例变化等任何一次 notify 都会触发）。
      if (!s.crosshairOn &&
          _crosshairMode != CrosshairMode.off &&
          !_iAmCrosshairOwner) {
        setState(() {
          _clearCrosshairState();
        });
        return;
      }
      // 主窗换到别处：旧主窗必须放手，否则会继续广播、把新主窗又拽回来。
      // 身份用 slot（画板）或 displayLevel（层级窗），与联动口径解耦。
      final owner = s.crosshairOwnerKey ?? s.crosshairOwnerLevel;
      if (s.crosshairOn &&
          owner != null &&
          owner != _effectiveOwnerKey &&
          _iAmCrosshairOwner) {
        setState(_clearCrosshairState);
        return;
      }
    }
    // 关闭十字线只清十字线状态，不重置各窗视口：分窗每窗缩放/位置保持不变。
    // 主窗本地三态与共用信息开关对齐（例如别处关掉停靠面板时）。
    if (s != null &&
        s.crosshairOn &&
        _crosshairMode != CrosshairMode.off) {
      _crosshairMode = s.crosshairTooltip
          ? CrosshairMode.withTooltip
          : CrosshairMode.linesOnly;
    }
    setState(() {});
  }

  void _clearCrosshairState() {
    _crosshairSettleTimer?.cancel();
    _crosshairSettleTimer = null;
    _crosshairMode = CrosshairMode.off;
    _crosshairX = null;
    _crosshairY = null;
    _crosshairBarIdx = null;
    _crosshairPinRightmost = false;
    _tooltipScrollBarIdx = null;
    _iAmCrosshairOwner = false;
    // 十字线整体关掉，冻结快照一起作废。
    _crosshairFrozen = false;
    _crosshairWheelFreeze = false;
    _frozenBarIdx = null;
    _frozenAsOf = null;
    _crosshairAnchorBarIdx = null;
    _crosshairCtrlDrag = false;
  }

  @override
  void dispose() {
    _zoomBadgeTimer?.cancel();
    _middleTapTimer?.cancel();
    _tapFlashTimer?.cancel();
    _arrowStartTimer?.cancel();
    _arrowRepeatTimer?.cancel();
    _removeWheelOverlay();
    _crosshairSettleTimer?.cancel();
    _crosshairRepaint.dispose();
    _tooltipScroll.dispose();
    HardwareKeyboard.instance.removeHandler(_handleModifierKey);
    if (widget.ownsKeyboard) {
      HardwareKeyboard.instance.removeHandler(_handleHardwareKey);
    }
    widget.sync?.removeListener(_onSyncChanged);
    widget.sync?.crosshairVisualListenable
        .removeListener(_onSyncCrosshairVisual);
    super.dispose();
  }

  @override
  void didUpdateWidget(covariant KlineChart oldWidget) {
    super.didUpdateWidget(oldWidget);
    // 播放自然结束（到末尾/被外部停）：清掉持续显示的触发区。
    if (oldWidget.isPlaying && !widget.isPlaying && _playTriggerZone != null) {
      _playTriggerZone = null;
    }
    // 键盘归属/联动控制器换手：监听要跟着搬。
    if (oldWidget.ownsKeyboard != widget.ownsKeyboard ||
        oldWidget.sync != widget.sync) {
      if (oldWidget.ownsKeyboard) {
        HardwareKeyboard.instance.removeHandler(_handleHardwareKey);
      }
      oldWidget.sync?.removeListener(_onSyncChanged);
      oldWidget.sync?.crosshairVisualListenable
          .removeListener(_onSyncCrosshairVisual);
      _bindInteraction();
    }
    // 层级换了槽位：换成该层自己的视口（同层重建仍沿用原缩放）。
    if (oldWidget.sync != widget.sync ||
        oldWidget.displayLevel != widget.displayLevel) {
      _viewport = _resolveViewport();
      _resetViewport();
    }
    // 「恢复布局」：各窗复位视口（并清除手动调整标记，步进回到旧自动归位逻辑）。
    if (widget.resetViewSerial != oldWidget.resetViewSerial) {
      _resetViewport();
    }

    final lenChanged = oldWidget.bars.length != widget.bars.length;
    final seriesChanged = widget.bars.isEmpty ||
        oldWidget.bars.isEmpty ||
        oldWidget.bars.first.timeMs != widget.bars.first.timeMs;

    // 每窗推进自己的视口。
    if (widget.bars.isEmpty) {
      _resetViewport();
    } else if (seriesChanged) {
      _resetViewport();
    } else if (lenChanged) {
      _viewport.allXMax = math.max(0, widget.bars.length - 1).toDouble();
      if (widget.autoFollowLatest) {
        final last = widget.bars.length - 1;
        // 新口径：用户手动缩放/平移过、且这次确实是「步进」时，视窗按数据
        // 增量整体平移，最新 K 保持当前屏幕位置；跨度与纵轴缩放/位移都不动。
        // 换股/换周期/重载（stepSerial 没变）仍走旧口径复位。
        final hold = widget.stepSerial != oldWidget.stepSerial &&
            _viewport.userAdjustedView &&
            oldWidget.bars.isNotEmpty;
        if (hold) {
          _viewport.holdLatestThroughStep(
            lastIdx: last,
            prevLastIdx: oldWidget.bars.length - 1,
          );
        } else if (widget.displayLevel != null && !_crosshairEnabled) {
          // 没盯住某一根 K：各窗按根数把全部 K 放进来，并略靠右。
          _viewport.showAllBars();
        } else if (widget.displayLevel != null) {
          // 十字线开着才维持局部视窗，最新 K 比正中再靠右一截。
          _viewport.syncWindowOnStep(
            last,
            centerLatest: true,
            followPos: KlineViewport.stepFollowPosRight,
          );
          _viewport.centerLatestVertically(
            _barsForVerticalCenter(last),
            last,
          );
        } else {
          _viewport.syncWindowOnStep(last);
        }
      }
    }

    if (seriesChanged) {
      _clearAsOfCaches();
    }

    // 层级早生成开关切换：as-of 缓存只按 asOf 命中，必须整体作废，
    // 否则十字线回看会命中旧开关的 bundle（种子/预锚口径不一致）。
    if (oldWidget.earlyDynamicUnit != widget.earlyDynamicUnit) {
      _clearAsOfCaches();
    }
    if (oldWidget.preFirstFractalMode != widget.preFirstFractalMode ||
        oldWidget.truncationCheck != widget.truncationCheck) {
      _clearAsOfCaches();
    }

    if (widget.period != 'tick') {
      _tickIdleYinYang = false;
    } else if (seriesChanged) {
      _tickIdleYinYang = true;
    } else if (lenChanged) {
      _clearTickIdleYinYang(rebuild: false);
    }

    if (oldWidget.mainIndicators != widget.mainIndicators ||
        oldWidget.subIndicators != widget.subIndicators) {
      _syncMutedWithSelection(
        previousMains: oldWidget.mainIndicators,
        previousSubs: oldWidget.subIndicators,
      );
    }

    if (lenChanged || seriesChanged) {
      // 数据换了/根数变了：轮盘留下的冻结锚线作废，避免锚到错位的 K。
      final hadWheelAnchor =
          _crosshairAnchorBarIdx != null || _crosshairWheelFreeze;
      _crosshairAnchorBarIdx = null;
      if (_crosshairWheelFreeze) {
        _crosshairFrozen = false;
        _crosshairWheelFreeze = false;
        _frozenBarIdx = null;
        _frozenAsOf = null;
      }
      if (hadWheelAnchor) _scheduleCrosshairBroadcast();
      // 贴右步进 / autoFollowLatest：bars 变长后十字线吸附新最右端（步进当下性）
      if (widget.autoFollowLatest &&
          _crosshairEnabled &&
          widget.bars.isNotEmpty) {
        _crosshairBarIdx = widget.bars.length - 1;
        _crosshairX = _viewport.barCenterX(_crosshairBarIdx!, _chartSize.width);
        _crosshairY ??= KlineViewport.padT + 40;
        _crosshairPinRightmost = true;
      } else if (_crosshairPinRightmost &&
          _crosshairEnabled &&
          widget.bars.isNotEmpty) {
        _crosshairBarIdx = widget.bars.length - 1;
        _crosshairX = _viewport.barCenterX(_crosshairBarIdx!, _chartSize.width);
        _crosshairY ??= KlineViewport.padT + 40;
      } else {
        _crosshairX = null;
        _crosshairY = null;
        _crosshairBarIdx = null;
      }
    }

    // C：大序列跳末/换股/切到直方图指示后后台预热筹码前缀（不堵 UI；口径同同步 build）
    final wantChipHistWarmup = widget.mainIndicators
        .any((i) => i.kind == MainIndicatorKind.chipHistogram);
    if ((lenChanged ||
            seriesChanged ||
            oldWidget.mainIndicators != widget.mainIndicators) &&
        widget.bars.length >= 2048 &&
        (widget.chipConfig.enabled || wantChipHistWarmup)) {
      unawaited(
        ChipProfileCompute.warmUpInBackground(
          widget.chipBars ?? widget.bars,
          bucketStep: widget.chipConfig.bucketStep,
        ),
      );
    }

    if (widget.focusBarEpoch != oldWidget.focusBarEpoch &&
        widget.focusBarIdx != null) {
      _viewport.ensureBarVisible(widget.focusBarIdx!);
    }
  }

  /// 分笔进图后第一次实质操作：阴阳鱼换回圆点。
  void _clearTickIdleYinYang({bool rebuild = true}) {
    if (!_tickIdleYinYang) return;
    _tickIdleYinYang = false;
    if (rebuild && mounted) setState(() {});
  }

  /// 十字线跟随鼠标：竖线吸附 K 线中心，横线跟价格。鼠标移线解除贴右步进标记。
  ///
  /// 分窗时鼠标进入本窗即由本窗接管：竖线按本窗的 K 吸附，横线按本窗价格，
  /// 并广播给其余窗口（同一根 K 同一列、同一价格同一行）。
  void _updateCrosshairAt(
    Offset pos,
    double plotTop,
    double contentBottom, {
    bool publishNow = true,
    bool scheduleSettle = true,
  }) {
    // 指标选择面板打开时，十字线不响应：避免桌面 onHover 持续重绘（重建风暴）打断面板内点击
    if (_pickerPane != _IndicatorPickerPane.none) return;
    _crosshairPinRightmost = false;
    // 鼠标从别的子窗口移进来：十字线此前是联动控制器画的，本窗本地还是关的。
    // 先按控制器的状态接手（含信息开关），信息面板才能立刻换成这一窗的统计，
    // 而不是等下一次点击才出现。
    final s = widget.sync;
    if (s != null &&
        s.crosshairOn &&
        !_crosshairEnabled &&
        widget.bars.isNotEmpty &&
        _chartSize.width > 0) {
      _crosshairMode = s.crosshairTooltip
          ? CrosshairMode.withTooltip
          : CrosshairMode.linesOnly;
    }
    if (!_crosshairEnabled || widget.bars.isEmpty || _chartSize.width <= 0) return;
    // Ctrl 冻结必须在改线之前锁定图表 as-of：图表冻在按下 Ctrl 时线所在那根；
    // 十字信息窗口仍随改线后的当前根更新。
    _syncCrosshairFreezeFromKeyboard();
    // 鼠标进到本窗：本窗成为主窗，其余窗跟着本窗的位置走。
    // 记录「是否刚接手」：周期窗 K 数少时，被动落地算出的 barIdx/Y 可能与本次
    // hover 完全相同而触发下面的 early return；若不同步广播「本窗接管主窗」，
    // 主窗会卡在旧窗——光标进了本窗却联动不了。
    final becameOwner = widget.sync != null && !_iAmCrosshairOwner;
    if (widget.sync != null) _iAmCrosshairOwner = true;
    final barIdx = _viewport.barIndexAtCanvasX(
      pos.dx,
      _chartSize.width,
      widget.bars.length,
    );
    final y = pos.dy.clamp(plotTop, contentBottom);
    // 同 K 且 Y 几乎不变：跳过 setState，提升跟手。
    // 例外：光标刚从别的窗移进来、本窗第一次接手主窗时，即使位置没变
    // （周期窗 K 数少时被动落地值与 hover 值可能完全相同）也必须把
    // 「本窗接管主窗」同步广播出去，否则联动主窗会卡在旧窗、光标进了
    // 本窗却联动不了。hover 回调不在 build 期间，直接 publish 安全。
    if (barIdx == _crosshairBarIdx &&
        _crosshairY != null &&
        (_crosshairY! - y).abs() < 0.75) {
      if (becameOwner) _publishCrosshairNow();
      return;
    }
    final barChanged = barIdx != _crosshairBarIdx;
    _crosshairBarIdx = barIdx;
    _crosshairX = _viewport.barCenterX(barIdx, _chartSize.width);
    _crosshairY = y;
    // 十字信息跟随线更新：每移动一根都重置面板滚动位置。
    if (_crosshairShowTooltip) {
      _resetTooltipScrollIfNeeded(barIdx);
    }
    // 线立即跟手：只通知十字线层重画；底图/信息面板等停稳后防抖刷新。
    _bumpCrosshairRepaint();
    // 同根 K 内只做 Y 方向移动：不触发整窗重建与信息面板重算。
    // 先给主窗挂 settle 定时器再广播，保证跟随窗不会抢在主窗前自己算 as-of。
    if (scheduleSettle && (barChanged || becameOwner)) {
      _scheduleCrosshairSettle();
    }
    if (publishNow) _publishCrosshairNow();
  }

  /// 键盘方向键“按住连发加速”：单次 keydown 触发一次，按住超过阈值后按加速节奏连发；
  /// 同时吞掉系统自带重复（event.repeat），避免与自管连发叠加成双倍速度。
  static const _arrowStartMs = 300; // 按住多久后开始连发
  static const _arrowSlowMs = 110; // 连发起始间隔
  static const _arrowMidMs = 70; // 加速中段间隔
  static const _arrowFastMs = 40; // 最快间隔（越小越快）
  Timer? _arrowStartTimer; // 等待进入连发的计时
  Timer? _arrowRepeatTimer; // 连发计时
  int _arrowDir = 0; // 当前按住方向：-1 左 / +1 右
  int _arrowRepeatCount = 0; // 连发次数（用于节奏加速）

  /// 只处理 Ctrl 的按下/松开：十字线开着时按下即冻结图表，松开即解冻。
  /// 返回 false —— 不吞事件，其余窗与系统快捷键照常收到。
  bool _handleModifierKey(KeyEvent event) {
    final key = event.logicalKey;
    if (key != LogicalKeyboardKey.controlLeft &&
        key != LogicalKeyboardKey.controlRight) {
      return false;
    }
    if (!_crosshairWheelFreeze &&
        _crosshairFrozen &&
        !HardwareKeyboard.instance.isControlPressed) {
      _endCrosshairFreeze();
    }
    return false;
  }

  /// 键盘方向键交互（HardwareKeyboard 全局监听）：
  /// 十字线+tooltip：上/下滚动 tooltip；左/右移十字线（自管连发，吞系统 repeat）。
  /// 十字线无 tooltip：左/右移线；未激活：左=步退、右=步进。
  bool _handleHardwareKey(KeyEvent event) {
    final key = event.logicalKey;
    final isLeft = key == LogicalKeyboardKey.arrowLeft;
    final isRight = key == LogicalKeyboardKey.arrowRight;
    final isUp = key == LogicalKeyboardKey.arrowUp;
    final isDown = key == LogicalKeyboardKey.arrowDown;

    // tooltip 上下滚动（允许系统 repeat）
    if (isUp || isDown) {
      if (!_crosshairShowTooltip) return false;
      if (event is KeyUpEvent) return true;
      if (event is KeyDownEvent || event is KeyRepeatEvent) {
        _scrollTooltipBy(isDown ? 48.0 : -48.0);
        return true;
      }
      return false;
    }

    if (!isLeft && !isRight) return false;

    // 左/右：吞掉系统 KeyRepeatEvent，改由自管连发，避免双步进
    if (event is KeyRepeatEvent) {
      return true;
    }
    if (event is KeyDownEvent) {
      _startArrowRepeat(isRight ? 1 : -1);
      return true;
    }
    if (event is KeyUpEvent) {
      _stopArrowRepeat();
      return true;
    }
    return false;
  }

  /// 方向键按下：立即触发一次，随后自管加速连发。
  void _startArrowRepeat(int dir) {
    _arrowDir = dir;
    _arrowRepeatCount = 0;
    _fireArrowAction();
    _arrowStartTimer?.cancel();
    _arrowStartTimer = Timer(Duration(milliseconds: _arrowStartMs), _arrowTick);
  }

  void _arrowTick() {
    _arrowRepeatCount++;
    _fireArrowAction();
    final delay = _arrowRepeatCount < 8
        ? _arrowSlowMs
        : (_arrowRepeatCount < 20 ? _arrowMidMs : _arrowFastMs);
    _arrowRepeatTimer = Timer(Duration(milliseconds: delay), _arrowTick);
  }

  /// 十字线是否已吸附到最右端那根 K（再往右无 K 可移）。
  bool _isCrosshairAtRightmost() {
    if (!_crosshairEnabled || _crosshairBarIdx == null || widget.bars.isEmpty) {
      return false;
    }
    return _crosshairBarIdx! >= widget.bars.length - 1;
  }

  /// 执行一次方向键动作：
  /// 十字线态 → 右移到最右端后继续按→转为“步进”（喂入下一根 K，绝步退）；
  ///           左/右非最右端 → 竖线吸附相邻 K；左到最左端已 clamp，永不步退。
  /// 非十字线态 → 左=步退、右=步进（与点击左/右热区同义）。
  /// 重要：十字线态下方向键永不触发步退，仅最右端→可步进。
  void _fireArrowAction() {
    if (!_crosshairEnabled) {
      if (_arrowDir > 0) {
        widget.onTapStepForward?.call();
      } else {
        widget.onTapStepBack?.call();
      }
      return;
    }
    // 十字线态：向右且已到最右端 → 贴右步进（长按连发同理，节奏同见 _arrowTick）
    if (_arrowDir > 0 && _isCrosshairAtRightmost()) {
      _crosshairPinRightmost = true; // 重建后由 didUpdateWidget 吸附新最右端
      widget.onTapStepForward?.call();
      return;
    }
    // 其余情况：左右移线（左移会解除贴右标记）；永不步退
    _moveCrosshairBy(_arrowDir);
  }

  /// 方向键抬起/失焦：停止连发。
  void _stopArrowRepeat() {
    _arrowStartTimer?.cancel();
    _arrowRepeatTimer?.cancel();
    _arrowRepeatTimer = null;
  }

  /// 十字线按方向键左移/右移一格（dir=-1 左 / +1 右），竖线吸附相邻 K 线中心。
  /// 任何手动移线都解除“贴右步进”标记（左移到非最右端即恢复普通移线）。
  void _moveCrosshairBy(int dir) {
    _crosshairPinRightmost = false;
    if (_crosshairEnabled) _iAmCrosshairOwner = true;
    if (widget.bars.isEmpty || _chartSize.width <= 0) return;
    // 方向键移线同样受 Ctrl 冻结约束：先锁图表 as-of，再改线（信息面板随新根更新）。
    _syncCrosshairFreezeFromKeyboard();
    int barIdx = _crosshairBarIdx ??
        _viewport.barIndexAtCanvasX(
          _crosshairX ?? _chartSize.width / 2,
          _chartSize.width,
          widget.bars.length,
        );
    barIdx = (barIdx + dir).clamp(0, widget.bars.length - 1);
    _crosshairBarIdx = barIdx;
    _crosshairX = _viewport.barCenterX(barIdx, _chartSize.width);
    _crosshairY ??= KlineViewport.padT + 40;
    if (_crosshairShowTooltip) {
      _resetTooltipScrollIfNeeded(barIdx);
    }
    _crosshairSettleTimer?.cancel();
    _crosshairSettleTimer = null;
    _bumpCrosshairRepaint();
    _publishCrosshairNow();
    _scheduleRedraw();
    _publishTooltipToBridge();
  }

  /// 十字线开启时按当步 K 重建K1 bar view，与 bar_features 逐步冻结口径对齐。
  List<K1BarView> get _effectiveK1BarViews {
    if (!_crosshairEnabled || _crosshairBarIdx == null) {
      return widget.k1BarViews;
    }
    final asOf = _crosshairPaintAsOfIdx();
    final key = (
      widget.bars,
      widget.levels,
      widget.barFeatures,
      widget.defaultK0Policy,
      widget.sessionAsOfBundle,
      widget.sessionAsOfRevision,
      widget.chipOnlyMode,
      widget.stepIdx,
      widget.truncationCheck,
      widget.earlyDynamicUnit,
      widget.preFirstFractalMode,
      asOf,
    );
    final cached = _renderCache.effectiveK1BarViews;
    if (cached != null && cached.key == key) return cached.views;
    final asOfBars = _asOfK1Bars();
    final views = buildK1BarViews(asOfBars);
    _renderCache.effectiveK1BarViews = (key: key, views: views);
    return views;
  }

  /// 十字线开启时 K0合并框：优先 Rust asOfBundle.frames（与合并序同源）；
  /// bundle 失败→空（禁 Dart 本地重建冒充、禁末态框）；非十字用会话帧。
  List<KlineCombineFrame> get _effectiveK0CombineFrames {
    if (!_crosshairEnabled || _crosshairBarIdx == null) {
      return widget.combineFrames;
    }
    final asOf = _crosshairPaintAsOfIdx();
    final key = (
      widget.bars,
      widget.levels,
      widget.combineFrames,
      widget.k1CombineFrames,
      widget.barFeatures,
      widget.sessionAsOfBundle,
      widget.sessionAsOfRevision,
      widget.chipOnlyMode,
      widget.stepIdx,
      widget.truncationCheck,
      widget.earlyDynamicUnit,
      widget.preFirstFractalMode,
      asOf,
    );
    final cached = _renderCache.effectiveK0;
    if (cached != null && cached.key == key) return cached.frames;
    final bundle = _bundleForZsAsOf(asOf);
    final frames = bundle?.frames ?? const <KlineCombineFrame>[];
    _renderCache.effectiveK0 = (key: key, frames: frames);
    return frames;
  }

  /// 十字线开启时按当步K1 bar 重建K1合并框（展示轨：含进行中，与 Rust k1_combine_frames 同构）。
  List<KlineCombineFrame> get _effectiveK1CombineFrames {
    if (!_crosshairEnabled || _crosshairBarIdx == null) {
      return widget.k1CombineFrames;
    }
    final asOf = _crosshairPaintAsOfIdx();
    final key = (
      widget.bars,
      widget.levels,
      widget.barFeatures,
      widget.defaultK0Policy,
      widget.truncationCheck,
      widget.sessionAsOfBundle,
      widget.sessionAsOfRevision,
      widget.chipOnlyMode,
      widget.stepIdx,
      widget.earlyDynamicUnit,
      widget.preFirstFractalMode,
      asOf,
    );
    final cached = _renderCache.effectiveK1Frames;
    if (cached != null && cached.key == key) return cached.frames;
    final barsSlice = widget.bars.where((b) => b.idx <= asOf).toList();
    final frames = barsSlice.isEmpty
        ? const <KlineCombineFrame>[]
        : computeK1CombineFrames(
            barsSlice,
            // 展示轨：冻+进行中；永久结构仍只认冻结
            _asOfK1Bars(includeBuilding: true),
            truncationCheck: widget.truncationCheck,
          );
    _renderCache.effectiveK1Frames = (key: key, frames: frames);
    return frames;
  }

  int _crosshairAsOfIdx() =>
      widget.bars[_crosshairBarIdx!.clamp(0, widget.bars.length - 1)].idx;

  /// 图表绘制/取数走这里：Ctrl 冻结期间用冻结那一刻的 as-of（K 线图不变），
  /// 否则用十字线当前吸附根。十字信息窗口不走这里，始终按当前根补算。
  int _crosshairPaintAsOfIdx() {
    if (_crosshairFrozen && _frozenAsOf != null) return _frozenAsOf!;
    return _crosshairAsOfIdx();
  }

  /// 按当前键盘状态同步图表冻结开关（指针事件与键盘事件都会调用）。
  ///
  /// 进入冻结时只固定图表 as-of；十字信息行不拍快照，仍随十字线当前根动态重算；
  /// 退出时清空并让绘制回到跟线重算，同时按当前位置重新广播一次，其余窗跟着跳回。
  /// 轮盘「向后移动」触发的图表冻结：不依赖键盘，逻辑同 Ctrl 冻结。
  /// 多窗场景下以本窗当前十字线根为准，避免读到尚未刷新的旧联动冻结时刻。
  void _beginCrosshairFreezeForWheel({bool rebuild = true}) {
    if (!_crosshairEnabled || _crosshairBarIdx == null) return;
    final int frozenIdx = _crosshairBarIdx!;
    _crosshairWheelFreeze = true;
    _crosshairFrozen = true;
    _frozenBarIdx = frozenIdx;
    _frozenAsOf = widget.bars[frozenIdx.clamp(0, widget.bars.length - 1)].idx;
    if (rebuild) {
      _publishTooltipToBridge();
      _scheduleRedraw();
      _scheduleCrosshairBroadcast();
    }
  }

  void _syncCrosshairFreezeFromKeyboard({bool rebuild = true}) {
    // 轮盘冻结独立于键盘：手指移动/十字线跟手期间不能被“未按 Ctrl”自动解冻。
    if (_crosshairWheelFreeze) return;
    final ctrl = HardwareKeyboard.instance.isControlPressed;
    if (!ctrl) {
      // 联动里仍有冻结点（来自其它窗的轮盘向后移动 / Ctrl 冻结）：
      // 这是跨窗读历史态，不能因为本窗没按 Ctrl 就当成「本窗 Ctrl 冻结」清掉。
      // 否则：K0 轮盘向后移动冻结后，点进 K1 跟线时会在这里解冻并广播
      // dataFrozen=false，把全局冻结抹掉——表现为「切到 K1 后向后移动失效、
      // 看不到 K1 层级在冻结时点的十字信息」。桌面靠鼠标渐进 hover 恰好
      // 先以非主窗身份同步了冻结才接手，安卓 tap 瞬间接手则踩中此坑。
      final s5 = widget.sync;
      if (s5 != null && s5.crosshairDataFrozen) return;
      if (_crosshairFrozen) _endCrosshairFreeze(rebuild: rebuild);
      return;
    }
    if (_crosshairFrozen) return;
    if (!_crosshairEnabled || _crosshairBarIdx == null) return;
    // 联动里已经有冻结点：跨窗进来（或本窗还没冻上）必须对齐那个时刻，
    // 不能按鼠标当前所在根另起一份，否则跨窗时图表会「回到当下」。
    final s = widget.sync;
    final remoteMs = s != null && s.crosshairDataFrozen
        ? s.crosshairFrozenTimeMs
        : null;
    final int frozenIdx = remoteMs != null
        ? barIndexAtTimeMs(widget.bars, remoteMs)
        : _crosshairBarIdx!;
    _crosshairFrozen = true;
    _frozenBarIdx = frozenIdx;
    _frozenAsOf =
        widget.bars[frozenIdx.clamp(0, widget.bars.length - 1)].idx;
    if (rebuild) {
      _publishTooltipToBridge();
      _scheduleRedraw();
      // 立刻把「已冻结」广播出去，其余窗当下就冻住，不等下一次移线。
      _scheduleCrosshairBroadcast();
    }
  }

  void _endCrosshairFreeze({bool rebuild = true}) {
    if (!_crosshairFrozen &&
        !_crosshairWheelFreeze &&
        _frozenAsOf == null &&
        _crosshairAnchorBarIdx == null) {
      return;
    }
    _crosshairFrozen = false;
    _crosshairWheelFreeze = false;
    _frozenBarIdx = null;
    _frozenAsOf = null;
    // 关闭/切换十字线模式或重新发起十字线动作：冻结起点竖线一并作废。
    _crosshairAnchorBarIdx = null;
    _crosshairCtrlDrag = false;
    if (rebuild) {
      _publishTooltipToBridge();
      _scheduleRedraw();
      _scheduleCrosshairBroadcast();
    }
  }

  /// as-of K1 bar 重建：优先 asOfBundle.levels（与主图/量柱同源），失败=空。
  List<K1Bar> _asOfK1Bars({bool includeBuilding = true}) {
    final asOf = _crosshairPaintAsOfIdx();
    final bundle = _bundleForZsAsOf(asOf);
    return asOfK1Bars(
      bars: widget.bars,
      levels: bundle?.levels ?? const <LevelBundle>[],
      barFeatures: widget.barFeatures,
      defaultK0Policy: widget.defaultK0Policy,
      asOf: asOf,
      includeBuilding: includeBuilding,
    );
  }

  void _resetViewport() {
    _viewport.minViewSpan = widget.viewportMinSpan;
    _viewport.resetForBarCount(widget.bars.length);
    // 子窗口一进来就居中，不等用户先缩放一次。
    if (widget.displayLevel != null &&
        widget.autoFollowLatest &&
        widget.bars.isNotEmpty) {
      final last = widget.bars.length - 1;
      if (!_crosshairEnabled) {
        _viewport.showAllBars();
      } else {
        _viewport.syncWindowOnStep(
          last,
          centerLatest: true,
          followPos: KlineViewport.stepFollowPosRight,
        );
        _viewport.centerLatestVertically(_barsForVerticalCenter(last), last);
      }
    }
  }

  /// 垂直居中用的 K 序列：必须是本窗实际画出来的那些 K。
  ///
  /// K0 窗口画底层 K，直接用 bars。K1 窗口画 K1，K2 及以上画该层单元 K，
  /// 价格区间和底层 K0 不是一回事。取不到本层 K 时退回 bars，
  /// 至少不比原来更偏。
  List<KlineBar> _barsForVerticalCenter(int lastIdx) {
    final lv = widget.displayLevel;
    if (lv == null || lv <= 0) return widget.bars;
    final units = lv == 1
        ? widget.k1BarViews
            .map((v) => (x: v.viewX2, low: v.low, high: v.high))
            .toList()
        : _levelUnitViewsForCenter(lv)
            .map((v) => (x: v.viewX2, low: v.low, high: v.high))
            .toList();
    if (units.isEmpty) return widget.bars;

    // 步进当下：只取右端不超过当前最新 K 的单元，不用未来段的价格。
    ({int x, double low, double high})? latest;
    for (final u in units) {
      if (u.x > lastIdx) continue;
      if (latest == null || u.x >= latest.x) latest = u;
    }
    if (latest == null) return widget.bars;
    // 垂直居中只看最新一根本层 K 的高低：把整段历史高低都算进去，
    // 价格走远后最新 K 仍会被顶到窗口上下沿。
    return [
      KlineBar(
        idx: lastIdx,
        timeMs: 0,
        timeText: '',
        open: latest.low,
        high: latest.high,
        low: latest.low,
        close: latest.high,
        volume: 0,
        amount: 0,
      ),
    ];
  }

  /// 本层单元 K（未开十字线时的当前态）。K2 窗口对应结构层 1。
  List<LevelUnitBarView> _levelUnitViewsForCenter(int displayLevel) {
    final unitLevel = displayLevel - 1;
    for (final b in widget.levels) {
      if (b.level != unitLevel) continue;
      return buildLevelUnitBarViews(
        b.unitBars,
        activeUnit: b.activeUnit ??
            (b.segmentPolicy == 'pending' ? b.pendingUnit : null),
      );
    }
    return const [];
  }

  void _scheduleRedraw() {
    if (mounted) setState(() {});
  }

  void _bumpCrosshairRepaint() {
    if (mounted) _crosshairRepaint.value++;
  }

  /// 十字线移动防抖：期间底图/结构 as-of 不重算，停稳 [_crosshairSettleMs] 后一次刷新。
  void _scheduleCrosshairSettle() {
    _crosshairSettleTimer?.cancel();
    _crosshairSettleTimer = Timer(
      const Duration(milliseconds: _crosshairSettleMs),
      () {
        _crosshairSettleTimer = null;
        _flushCrosshairSettle();
      },
    );
  }

  void _flushCrosshairSettle() {
    _crosshairSettleTimer?.cancel();
    _crosshairSettleTimer = null;
    if (!mounted) return;
    if (!_crosshairEnabled || _crosshairBarIdx == null) return;
    // 主窗先备好当前 asOf 的共享 bundle，再通知跟随窗重建；
    // 跟随窗命中共享槽，不会抢在主窗之前各自重算一遍。
    _bundleForZsAsOf(_crosshairPaintAsOfIdx());
    _publishTooltipToBridge();
    _scheduleRedraw();
  }

  void _flushCrosshairSettleIfPending() {
    if (_crosshairSettleTimer != null) _flushCrosshairSettle();
  }

  /// 滚轮缩放时亮出「缩放方向」标志；2.4 秒后自动隐藏。
  /// 分窗/画板可见性归联动控制器（顶栏胶囊读它）；单图用本地状态。
  void _pulseZoomBadge() {
    final s = widget.sync;
    if (s != null) {
      s.pulseZoomBadge(_zoomAxisOwner);
      return;
    }
    _zoomBadgeTimer?.cancel();
    if (!_zoomBadgeVisible) {
      setState(() => _zoomBadgeVisible = true);
    }
    _zoomBadgeTimer = Timer(const Duration(milliseconds: 2400), () {
      if (!mounted) return;
      setState(() => _zoomBadgeVisible = false);
    });
  }

  void _onWheel(PointerScrollEvent e, double mainPlotH) {
    _clearTickIdleYinYang();
    if (widget.bars.isEmpty || !_viewport.ready || _chartSize.width <= 0) return;
    // 十字线开着时可在本窗自行缩放/平移：只改本窗视口，绝不影响其它分窗。
    if (_crosshairEnabled) _iAmCrosshairOwner = true;

    // 滚轮一动手，顶边栏亮出「横向/竖向」标志（翻信息框时也亮，提示当前轴）；
    // 点它切换缩放轴。
    _pulseZoomBadge();

    // 显示 tooltip：滚轮只翻信息框，不缩放 K 线；仅线(关tooltip)时仍可缩放
    if (_crosshairShowTooltip) {
      _scrollTooltipBy(e.scrollDelta.dy);
      return;
    }
    final ctrl = HardwareKeyboard.instance.isControlPressed ||
        HardwareKeyboard.instance.isMetaPressed;
    final factor = e.scrollDelta.dy > 0
        ? 1 / KlineViewport.zoomFactor
        : KlineViewport.zoomFactor;
    if (ctrl) {
      // Ctrl/⌘ + 滚轮 = 临时纵向（既有快捷方式，保留）。
      _viewport.markUserAdjusted();
      _zoomYAnchored(factor, e.localPosition.dy, mainPlotH);
    } else if (_zoomHorizontal) {
      // 默认：横向缩放，焦点钉在鼠标所在列；子窗口允许左侧留白。
      _viewport.markUserAdjusted();
      _viewport.zoomXAt(
        factor,
        e.localPosition.dx,
        _chartSize.width,
        allowLeftBlank: widget.displayLevel != null,
      );
    } else {
      // 竖向缩放：锚定鼠标所在价格（缩放前后该行价格不动）。
      _viewport.markUserAdjusted();
      _zoomYAnchored(factor, e.localPosition.dy, mainPlotH);
    }
    _scheduleRedraw();
  }

  /// 纵向锚定缩放（2026-11-16）：缩放围绕 [focalDy] 所在屏幕行，
  /// 该行价格缩放前后不动。base 取当前可见 K 的未缩放区间
  /// （与 priceRangeFor / centerLatestVertically 同口径）。
  void _zoomYAnchored(double factor, double focalDy, double mainPlotH) {
    if (_chartSize.width <= 0 || widget.bars.isEmpty) return;
    final plotTop = _zonePlotTop;
    final plotH = math.max(1.0, mainPlotH);
    final visible = _viewport.visibleBars(widget.bars);
    if (visible.isEmpty) return;
    var yMin = visible.first.low;
    var yMax = visible.first.high;
    for (final b in visible) {
      yMin = math.min(yMin, b.low);
      yMax = math.max(yMax, b.high);
    }
    if ((yMax - yMin).abs() < 1e-9) {
      yMin -= 0.5;
      yMax += 0.5;
    }
    final baseSpan = math.max(1e-6, yMax - yMin);
    final baseMid = (yMax + yMin) / 2;
    final range = _hitPriceRange ?? _viewport.priceRangeFor(visible);
    final anchorPrice = range.priceFromY(focalDy, plotTop, plotH);
    final rel = ((focalDy - plotTop) / plotH).clamp(0.0, 1.0);
    _viewport.zoomYAtPrice(factor, anchorPrice, rel, baseMid, baseSpan);
  }

  /// 十字信息实际用的滚动控制器。
  /// 停靠面板全窗共用一份（挂在桥上）；悬浮态各窗用自己的。
  /// 这样鼠标跨到任意窗口，滚轮翻的都是同一块信息面板。
  ScrollController get _tooltipScroller =>
      widget.dockTooltipPanel && widget.tooltipBridge?.scrollController != null
          ? widget.tooltipBridge!.scrollController!
          : _tooltipScroll;

  void _scrollTooltipBy(double dy) {
    final sc = _tooltipScroller;
    if (!sc.hasClients) return;
    final pos = sc.position;
    final next = (pos.pixels + dy).clamp(0.0, pos.maxScrollExtent);
    if (next != pos.pixels) {
      sc.jumpTo(next);
    }
  }

  void _resetTooltipScrollIfNeeded(int? barIdx) {
    if (barIdx != _tooltipScrollBarIdx) {
      _tooltipScrollBarIdx = barIdx;
      final sc = _tooltipScroller;
      if (sc.hasClients) {
        sc.jumpTo(0);
      } else {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (sc.hasClients) sc.jumpTo(0);
        });
      }
    }
  }

  /// 组装当前十字线 tooltip 行（含副图）。
  /// 分窗时只留本窗这一层：K0 窗只出 K0，K1 窗只出 K1，与「层级早生成」开关无关。
  /// 单图（displayLevel 为空）仍聚合全部层级。
  List<CrosshairTooltipRow> _tooltipRowsForBar(int barIdx) {
    // 十字信息窗口始终跟随十字线当前所在根更新（Ctrl 冻结图表时也照常重算）。
    // 同一根不随上下移动重复做全表 lookup/筹码/笔数分布/第三方行计算。
    final key = (
      barIdx,
      widget.bars,
      widget.levels,
      widget.combineFrames,
      widget.k1CombineFrames,
      widget.k1BarViews,
      widget.k0ConfirmSignals,
      widget.barFeatures,
      widget.stepIdx,
      widget.displayLevel,
      widget.preFirstFractalMode,
      widget.earlyDynamicUnit,
      widget.truncationCheck,
      widget.defaultK0Policy,
      widget.mainIndicators,
      widget.chipConfig,
      widget.chipBars,
      widget.chipOnlyMode,
      widget.period,
      widget.zsK0Frames,
      widget.baiduLevels,
      widget.baiduSeries,
      widget.baiduEvents,
      widget.marginRows,
      widget.billboardRows,
      widget.eastmoneySeries,
      widget.eastmoneyEvents,
      widget.tvRows,
      _zsAsOfCacheKey,
      _zsAsOfBundle,
    );
    if (_tooltipRowsCacheKey == key && _tooltipRowsCache != null) {
      return _tooltipRowsCache!;
    }
    final rows = _tooltipRowsAt(barIdx);
    _tooltipRowsCacheKey = key;
    _tooltipRowsCache = rows;
    return rows;
  }

  /// 某一根的完整行（含层过滤）：单图聚合全部层级，分窗只留本层。
  /// 百度读数跨层显示：单图随 K0 块输出；分窗在层过滤后追加到本窗信息末尾。
  List<CrosshairTooltipRow> _tooltipRowsAt(int barIdx) {
    final rows = _tooltipRowsAllLevels(barIdx);
    final lv = widget.displayLevel;
    if (lv == null) return rows;
    final filtered = crosshairRowsForLevel(rows, lv);
    final baidu = _baiduCrosshairRowsAt(barIdx);
    final baiduAll = _baiduAllCrosshairRowsAt(barIdx);
    final margin = _marginCrosshairRowsAt(barIdx);
    final billboard = _billboardCrosshairRowsAt(barIdx);
    final eastmoney = _eastmoneyCrosshairRowsAt(barIdx);
    final tv = _tvCrosshairRowsAt(barIdx);
    if (baidu.isEmpty &&
        baiduAll.isEmpty &&
        margin.isEmpty &&
        billboard.isEmpty &&
        eastmoney.isEmpty &&
        tv.isEmpty) {
      return filtered;
    }
    return [
      ...filtered,
      const CrosshairTooltipRow.starSeparator(),
      ...baidu,
      ...baiduAll,
      ...margin,
      ...billboard,
      ...eastmoney,
      ...tv,
    ];
  }

  // 读数/十字共用日期表缓存：按 bars 签名失效，避免每次重建逐根 copyWith。
  List<DateTime>? _baiduBarDatesCache;
  (int, int, int, int)? _baiduBarDatesSig;

  List<DateTime> _baiduBarDates() {
    final b = widget.bars;
    final sig = b.isEmpty
        ? (0, 0, 0, 0)
        : (b.length, b.first.timeMs, b.last.timeMs, b.last.idx);
    if (_baiduBarDatesCache != null && _baiduBarDatesSig == sig) {
      return _baiduBarDatesCache!;
    }
    final dates = [
      for (final bar in widget.bars)
        DateTime.fromMillisecondsSinceEpoch(bar.timeMs).copyWith(
          hour: 0,
          minute: 0,
          second: 0,
          millisecond: 0,
          microsecond: 0,
        ),
    ];
    _baiduBarDatesCache = dates;
    _baiduBarDatesSig = sig;
    return dates;
  }

  /// 十字信息里的百度六项读数（当前十字所在根及之前最近一组已生效快照）。
  List<CrosshairTooltipRow> _baiduCrosshairRowsAt(int barIdx) {
    if (widget.baiduLevels.isEmpty || widget.bars.isEmpty) return const [];
    final i = barIdx.clamp(0, widget.bars.length - 1);
    return baiduCrosshairTooltipRows(
      rows: widget.baiduLevels,
      barDates: _baiduBarDates(),
      barIdx: i,
    );
  }

  /// 指标栏（窗内读数条）百度六项数值：十字线当步 / 冻结根 / 否则末根；
  /// 与十字信息、图例旧口径同源（当前显示根及之前最近一组已生效快照）。
  Map<BaiduLevelField, String> _baiduReadoutTexts() {
    if (widget.baiduLevels.isEmpty || widget.bars.isEmpty) return const {};
    final frozenBar = _crosshairFrozen ? _frozenBarIdx : null;
    final barIdx = frozenBar ??
        ((_crosshairEnabled && _crosshairBarIdx != null)
            ? _crosshairBarIdx!
            : widget.bars.length - 1);
    final i = barIdx.clamp(0, widget.bars.length - 1);
    return baiduLevelValueTextsAtBar(
      widget.baiduLevels,
      _baiduBarDates(),
      i,
    );
  }

  /// 十字信息里的两融三项读数（当前十字所在根及之前最近一行已生效数据）。
  List<CrosshairTooltipRow> _marginCrosshairRowsAt(int barIdx) {
    if (widget.marginRows.isEmpty || widget.bars.isEmpty) return const [];
    final i = barIdx.clamp(0, widget.bars.length - 1);
    return marginCrosshairTooltipRows(
      rows: widget.marginRows,
      barDates: _baiduBarDates(),
      barIdx: i,
    );
  }

  /// 指标栏（窗内读数条）两融三项数值：十字线当步 / 冻结根 / 否则末根；
  /// 与十字信息同源（当前显示根及之前最近一行已生效数据）。
  Map<MarginField, String> _marginReadoutTexts() {
    if (widget.marginRows.isEmpty || widget.bars.isEmpty) return const {};
    final frozenBar = _crosshairFrozen ? _frozenBarIdx : null;
    final barIdx = frozenBar ??
        ((_crosshairEnabled && _crosshairBarIdx != null)
            ? _crosshairBarIdx!
            : widget.bars.length - 1);
    final i = barIdx.clamp(0, widget.bars.length - 1);
    return marginValueTextsAtBar(
      widget.marginRows,
      _baiduBarDates(),
      i,
    );
  }

  /// 十字信息里的龙虎榜读数（当前十字所在根及之前最近一条已生效事件）。
  List<CrosshairTooltipRow> _billboardCrosshairRowsAt(int barIdx) {
    if (widget.billboardRows.isEmpty || widget.bars.isEmpty) return const [];
    final i = barIdx.clamp(0, widget.bars.length - 1);
    return billboardCrosshairTooltipRows(
      rows: widget.billboardRows,
      barDates: _baiduBarDates(),
      barIdx: i,
    );
  }

  /// 指标栏（窗内读数条）龙虎榜五项数值：十字线当步 / 冻结根 / 否则末根；
  /// 与十字信息同源（每类取该类最近已生效事件净额，防未来管读数）。
  Map<BillboardCategory, String> _billboardReadoutTexts() {
    if (widget.billboardRows.isEmpty || widget.bars.isEmpty) return const {};
    final frozenBar = _crosshairFrozen ? _frozenBarIdx : null;
    final barIdx = frozenBar ??
        ((_crosshairEnabled && _crosshairBarIdx != null)
            ? _crosshairBarIdx!
            : widget.bars.length - 1);
    final i = barIdx.clamp(0, widget.bars.length - 1);
    return billboardValueTextsAtBar(
      widget.billboardRows,
      _baiduBarDates(),
      i,
    );
  }


  /// 十字信息里的百度全部指标读数（目标价/评分/分析/资金/情绪/股东/
  /// 技术事件分组汇总，与开关解耦、防未来管读数）。
  List<CrosshairTooltipRow> _baiduAllCrosshairRowsAt(int barIdx) {
    if ((widget.baiduSeries.isEmpty && widget.baiduEvents.isEmpty) ||
        widget.bars.isEmpty) {
      return const [];
    }
    final i = barIdx.clamp(0, widget.bars.length - 1);
    return baiduAllCrosshairTooltipRows(
      series: widget.baiduSeries,
      events: widget.baiduEvents,
      barDates: _baiduBarDates(),
      barIdx: i,
    );
  }

  int _readoutBarIdx() {
    final frozenBar = _crosshairFrozen ? _frozenBarIdx : null;
    final barIdx = frozenBar ??
        ((_crosshairEnabled && _crosshairBarIdx != null)
            ? _crosshairBarIdx!
            : widget.bars.length - 1);
    return barIdx.clamp(0, widget.bars.length - 1);
  }

  int? _baiduAllReadoutIdx;
  List<BaiduSeriesRow>? _baiduAllReadoutSeries;
  List<DateTime>? _baiduAllReadoutDates;
  Map<BaiduField, String> _baiduAllReadoutCache = const {};

  /// 指标栏百度全部字段数值（目标价+副图四十项）：最近已生效快照。
  /// 主图/副图图例同帧各调一次，按当前根缓存结果避免重复扫描。
  Map<BaiduField, String> _baiduAllReadoutTexts() {
    if (widget.baiduSeries.isEmpty || widget.bars.isEmpty) return const {};
    final idx = _readoutBarIdx();
    final dates = _baiduBarDates();
    if (_baiduAllReadoutIdx == idx &&
        identical(_baiduAllReadoutSeries, widget.baiduSeries) &&
        identical(_baiduAllReadoutDates, dates)) {
      return _baiduAllReadoutCache;
    }
    final texts = baiduValueTextsAtBar(widget.baiduSeries, dates, idx);
    _baiduAllReadoutIdx = idx;
    _baiduAllReadoutSeries = widget.baiduSeries;
    _baiduAllReadoutDates = dates;
    _baiduAllReadoutCache = texts;
    return texts;
  }

  /// 指标栏百度技术事件四类数值：每类最近已生效事件方向+名称。
  Map<BaiduEventCategory, String> _baiduEventReadoutTexts() {
    if (widget.baiduEvents.isEmpty || widget.bars.isEmpty) return const {};
    return baiduEventValueTextsAtBar(
      widget.baiduEvents,
      _baiduBarDates(),
      _readoutBarIdx(),
    );
  }

  /// 十字信息里的东财全部指标读数（分组汇总+事件+概念+诊断文本，
  /// 与开关解耦、防未来管读数）。
  List<CrosshairTooltipRow> _eastmoneyCrosshairRowsAt(int barIdx) {
    if ((widget.eastmoneySeries.isEmpty && widget.eastmoneyEvents.isEmpty) ||
        widget.bars.isEmpty) {
      return const [];
    }
    final i = barIdx.clamp(0, widget.bars.length - 1);
    return eastmoneyCrosshairTooltipRows(
      series: widget.eastmoneySeries,
      events: widget.eastmoneyEvents,
      barDates: _baiduBarDates(),
      barIdx: i,
    );
  }

  int? _eastmoneyReadoutIdx;
  List<EastmoneySeriesRow>? _eastmoneyReadoutSeries;
  List<DateTime>? _eastmoneyReadoutDates;
  Map<EastmoneyField, String> _eastmoneyReadoutCache = const {};

  /// 指标栏东财字段数值（主力成本+副图二十六项）：最近已生效快照，
  /// 按当前根缓存（主图/副图 chip 同帧各调一次不重复扫描）。
  Map<EastmoneyField, String> _eastmoneyReadoutTexts() {
    if (widget.eastmoneySeries.isEmpty || widget.bars.isEmpty) return const {};
    final idx = _readoutBarIdx();
    final dates = _baiduBarDates();
    if (_eastmoneyReadoutIdx == idx &&
        identical(_eastmoneyReadoutSeries, widget.eastmoneySeries) &&
        identical(_eastmoneyReadoutDates, dates)) {
      return _eastmoneyReadoutCache;
    }
    final texts = eastmoneyValueTextsAtBar(widget.eastmoneySeries, dates, idx);
    _eastmoneyReadoutIdx = idx;
    _eastmoneyReadoutSeries = widget.eastmoneySeries;
    _eastmoneyReadoutDates = dates;
    _eastmoneyReadoutCache = texts;
    return texts;
  }

  /// 指标栏东财价格三类数值：主力成本/研报目标价/大宗成交价最近已生效。
  Map<EastmoneyPriceKind, String> _eastmoneyPriceReadoutTexts() {
    if ((widget.eastmoneySeries.isEmpty && widget.eastmoneyEvents.isEmpty) ||
        widget.bars.isEmpty) {
      return const {};
    }
    return eastmoneyPriceValueTextsAtBar(
      widget.eastmoneySeries,
      widget.eastmoneyEvents,
      _baiduBarDates(),
      _readoutBarIdx(),
    );
  }

  /// 指标栏东财事件七类数值：每类最近已生效事件名称。
  Map<EastmoneyEventCategory, String> _eastmoneyEventReadoutTexts() {
    if (widget.eastmoneyEvents.isEmpty || widget.bars.isEmpty) return const {};
    return eastmoneyEventValueTextsAtBar(
      widget.eastmoneyEvents,
      _baiduBarDates(),
      _readoutBarIdx(),
    );
  }

  /// 十字信息里的 TV 技术评级读数（来源 TradingView，与开关解耦、
  /// 防未来管读数）。
  List<CrosshairTooltipRow> _tvCrosshairRowsAt(int barIdx) {
    if (widget.tvRows.isEmpty || widget.bars.isEmpty) return const [];
    final i = barIdx.clamp(0, widget.bars.length - 1);
    return tvCrosshairTooltipRows(
      rows: widget.tvRows,
      barDates: _baiduBarDates(),
      barIdx: i,
    );
  }

  int? _tvReadoutIdx;
  List<TvRatingRow>? _tvReadoutRows;
  List<DateTime>? _tvReadoutDates;
  Map<TvField, String> _tvReadoutCache = const {};

  /// 指标栏 TV 评级八项数值：最近已生效快照，按当前根缓存。
  Map<TvField, String> _tvReadoutTexts() {
    if (widget.tvRows.isEmpty || widget.bars.isEmpty) return const {};
    final idx = _readoutBarIdx();
    final dates = _baiduBarDates();
    if (_tvReadoutIdx == idx &&
        identical(_tvReadoutRows, widget.tvRows) &&
        identical(_tvReadoutDates, dates)) {
      return _tvReadoutCache;
    }
    final texts = tvValueTextsAtBar(widget.tvRows, dates, idx);
    _tvReadoutIdx = idx;
    _tvReadoutRows = widget.tvRows;
    _tvReadoutDates = dates;
    _tvReadoutCache = texts;
    return texts;
  }

  List<CrosshairTooltipRow> _tooltipRowsAllLevels(int barIdx) {
    final bar = widget.bars[barIdx.clamp(0, widget.bars.length - 1)];
    final minuteLike = KlineAxisFormat.isMinuteLike(widget.bars);
    // tick 周期十字时间也到秒
    final secondLike = widget.period == 'tick' || KlineAxisFormat.isSecondLike(widget.bars);
    final timePart = KlineAxisFormat.xLabel(bar.timeText,
        minuteLike: minuteLike, secondLike: secondLike);

    // chip 分支：只拼 OHLC 轻量行，禁止全表 BarFeatureLookup / 缠论 as-of
    if (widget.chipOnlyMode) {
      final out = <CrosshairTooltipRow>[
        CrosshairTooltipRow.kv('日期时间', timePart),
        const CrosshairTooltipRow.separator(),
        CrosshairTooltipRow.kv('K0 idx', CrosshairTooltipRow.boxNum(bar.idx)),
        CrosshairTooltipRow.kv(
          'K0',
          CrosshairTooltipRow.boxNumInString(
            'O${bar.open.toStringAsFixed(2)} '
            'H${bar.high.toStringAsFixed(2)} '
            'L${bar.low.toStringAsFixed(2)} '
            'C${bar.close.toStringAsFixed(2)} '
            'V${bar.volume}',
          ),
        ),
      ];
      return out;
    }

    // 十字信息按当前十字线所在根取历史 as-of（不复用 Ctrl 冻结的图表 as-of），
    // 这样图表保持不变时面板仍能读取 K0 idx 0..9 及 K1/K2/KN 各层历史信息。
    final asOf = _crosshairEnabled && _crosshairBarIdx != null
        ? bar.idx
        : null;
    final asOfBundle = _bundleForZsAsOf(asOf);
    // tooltip 应显尽显：中枢不按主图勾选过滤，按 maxKn 全层输出
    final maxKn = chartMaxKn(levels: widget.levels, k0Lines: widget.k0Lines);
    final allZs = buildMainIndicatorCatalog(maxKn)
        .where((e) => e.kind == MainIndicatorKind.zs)
        .toSet();
    final zsRows = zsCrosshairTooltipRows(
      asOfIdx: bar.idx,
      mainIndicators: allZs,
      combineFrames: widget.combineFrames,
      levels: widget.levels,
      barFeatures: widget.barFeatures,
      asOf: asOf,
      bars: widget.bars,
      truncationCheck: widget.truncationCheck,
      zsK0Frames: widget.zsK0Frames,
      asOfBundle: asOfBundle,
    );
    final k0Zs = zsRows.where((r) => r.label.startsWith('K0中枢')).toList();
    final knZs = <int, List<CrosshairTooltipRow>>{};
    for (final ind in allZs) {
      if (ind.kn <= 0) continue;
      final prefix = 'K${ind.kn}中枢';
      final part = zsRows.where((r) => r.label.startsWith(prefix)).toList();
      if (part.isEmpty) continue;
      knZs[ind.kn] = [...(knZs[ind.kn] ?? []), ...part];
    }
    // 副图计算全 catalog 喂入（tooltip 不按勾选门控）
    final allSubs = buildSubIndicatorCatalog(
      maxKn,
      truncationCheck: widget.truncationCheck,
    ).toSet();
    final lookup = _lookupForPaint(
      asOf: asOf,
      asOfBundle: asOfBundle,
      zsAfterK0: k0Zs,
      knZsAfterKn: knZs,
      subIndicators: allSubs,
    );
    // K0 筹码峰 / 笔数峰：未勾选任何筹码峰指标时直接跳过两份 profile 计算。
    final activeChipKinds = widget.mainIndicators
        .where((i) => i.kind.isChipPeak)
        .map((i) => i.kind)
        .toSet();
    final chipPeaks = <ProfilePeakRow>[];
    final tickPeaks = <ProfilePeakRow>[];
    if (activeChipKinds.isNotEmpty) {
      final cut = asOf ?? bar.idx;
      final step = widget.chipConfig.bucketStep;
      final chipProfile = ChipProfileCompute.compute(
        bars: widget.chipBars ?? widget.bars,
        cutoffX: cut,
        bucketStep: step,
      );
      final tickProfile = TickDistProfileCompute.compute(
        bars: widget.bars,
        cutoffX: cut,
        bucketStep: step,
      );
      PeakRankConfig cfgForKind(MainIndicatorKind k) {
        if (k == MainIndicatorKind.chipPeakVolume) {
          return widget.chipConfig.peakRankVolumeConfig;
        }
        if (k == MainIndicatorKind.chipPeakPure) {
          return widget.chipConfig.peakRankPureConfig;
        }
        return widget.chipConfig.peakRankSpatialConfig;
      }
      for (final k in activeChipKinds) {
        final cfg = cfgForKind(k);
        chipPeaks.addAll(classifyProfilePeaks(
          profile: chipProfile,
          low: bar.low,
          high: bar.high,
          close: bar.close,
          rank: cfg,
        ));
        tickPeaks.addAll(classifyProfilePeaks(
          profile: tickProfile,
          low: bar.low,
          high: bar.high,
          close: bar.close,
          rank: cfg,
        ));
      }
    }
    final out = lookup.crosshairTooltipRows(
      bar.idx,
      timePart: timePart,
      subIndicators: allSubs,
      chipPeaks: chipPeaks,
      tickPeaks: tickPeaks,
      baiduRows: widget.displayLevel == null
          ? _baiduCrosshairRowsAt(barIdx)
          : const [],
      marginRows: widget.displayLevel == null
          ? _marginCrosshairRowsAt(barIdx)
          : const [],
      billboardRows: widget.displayLevel == null
          ? _billboardCrosshairRowsAt(barIdx)
          : const [],
      baiduAllRows: widget.displayLevel == null
          ? _baiduAllCrosshairRowsAt(barIdx)
          : const [],
      eastmoneyRows: widget.displayLevel == null
          ? _eastmoneyCrosshairRowsAt(barIdx)
          : const [],
      tvRows:
          widget.displayLevel == null ? _tvCrosshairRowsAt(barIdx) : const [],
    );
    return out;
  }

  /// tooltip 锚点：钉在十字对侧上角，避免左右移时鼠标走进信息框。
  Offset _tooltipAnchor({
    required double chartW,
    required double contentBottom,
    required double plotTop,
    required double maxW,
    required double maxH,
  }) {
    final x = (_crosshairX ?? chartW / 2).toDouble();
    final minBoxX = KlineViewport.padL + 4.0;
    final maxBoxX = chartW - KlineViewport.padR - maxW - 4;
    // 十字在左半 → 框钉右上；在右半 → 框钉左上（躲开左上调节钮一点）
    var boxX = x < chartW * 0.5
        ? maxBoxX
        : minBoxX + 36;
    boxX = boxX.clamp(minBoxX, math.max(minBoxX, maxBoxX));
    final minBoxY = plotTop + 4.0;
    final maxBoxY = math.max(minBoxY, contentBottom - 40);
    final boxY = minBoxY.clamp(minBoxY, maxBoxY);
    return Offset(boxX, boxY);
  }

  /// 画板：命中分笔圆点（按 tick 圆点真实半径）。未命中返回 null。
  double _stateBarCenterX(int barIdx, double w, double slotW) =>
      _viewport.indexToX(barIdx.toDouble(), w) + slotW / 2;

  int? _hitTickDot(Offset p) {
    // K线画板走 K 线本体命中（见 _hitCandle），不用圆点命中：
    // 圆点只匹配 close 价格，抓不到 K 线实体。
    if (widget.onCandleGrab != null) return null;
    if ((widget.period != 'tick' && widget.onCandleDraw == null) ||
        widget.bars.isEmpty) return null;
    final w = _chartSize.width;
    final h = _chartSize.height;
    if (w <= 0 || h <= 0) return null;
    final plotTop = _resolveMainPlotTop(context);
    final mainH = _hitMainH > 1 ? _hitMainH : h * 0.79;
    final plotH = math.max(1.0, mainH - plotTop - KlineViewport.padB);
    final visible = _viewport.visibleBars(widget.bars);
    final range = _hitPriceRange ?? _viewport.priceRangeFor(visible);
    final slotW = _viewport.barSlotWidth(w);
    final dotR = tickDotRadius(slotW);
    final hitR = math.max(dotR + 4.0, dotR * 1.8);
    int? best;
    var bestD = hitR;
    // 圆点是按序号字段画的（见 _drawCandles 用 bars[i].idx 取中心），
    // 命中必须用同一套序号，否则画出的点和能按住的点对不上，
    // 表现为有的 K 线按住拖不动。
    for (final b in visible) {
      final cx = _stateBarCenterX(b.idx, w, slotW);
      final cy = range.yOf(b.close, plotTop, plotH);
      final d = (Offset(cx, cy) - p).distance;
      if (d <= bestD) {
        bestD = d;
        best = b.idx;
      }
    }
    return best;
  }

  double? _priceAt(Offset local) {
    final range = _hitPriceRange;
    if (range == null || _hitMainH <= 1) return null;
    final plotTop = _zonePlotTop;
    final plotH = math.max(1.0, _hitMainH - plotTop - KlineViewport.padB);
    return range.priceFromY(local.dy, plotTop, plotH);
  }

  /// 当前鼠标位置对应的 K 下标（画板用来把新 K 落在光标处）。
  ///
  /// 用视口的 xToIndex 换算，与蜡烛绘制同一套 x 映射（`barCenterX`）。
  int? barIndexAtPointer(Offset local) {
    if (widget.bars.isEmpty) return null;
    final w = _chartSize.width;
    if (w <= 0) return null;
    final idx = _viewport.xToIndex(local.dx, w).round();
    if (idx < 0 || idx >= widget.bars.length) return null;
    return idx;
  }

  /// 是否允许从这里开始「画新 K」：被选中 K **中心以右**的空白都放行。
  ///
  /// 空 board 任意位置放行（否则空板死锁，永远画不出第一根）。
  ///
  /// 2026-11-16 用户明确：点击一根 K 后，它右边的**任意位置**都能画新 K，
  /// 不要限制在「最右边」或某个狭窄区域。旧版用「选中 K 的槽位右缘」
  /// (`barCenterX(anchor) + 槽宽/2`) 当放行线：K 少时槽宽≈整屏绘图区
  /// （单根时 slotW≈393.5px / 画布≈399.5px），右缘几乎贴着画布最右，
  /// 于是只剩最右几像素能起笔 —— 正是用户说的「必须在最右边才能画」。
  ///
  /// 改为以「被点击 K 的中心」为界即可：命中 K 本体走 `_hitCandle` →
  /// 整根拖动；能走到本闸的指针本就不在任何 K 实体上，不会误吞拖拽。
  /// 右半侧实体仍由 `_hitCandle` 优先接管，二者不冲突。
  bool _canStartCandleDraw(Offset local) {
    if (widget.bars.isEmpty) return true;
    final anchor = widget.candleDrawAnchorIdx;
    if (anchor < 0 || anchor >= widget.bars.length) return false;
    final w = _chartSize.width;
    if (w <= 0) return false;
    final cx = _viewport.barCenterX(anchor, w);
    return local.dx > cx;
  }

  /// 命中 K 线本体：按「整根 K 的包络矩形（影线外沿 + 实体）」判定。
  ///
  /// 2026-11-16 起不分部位（废弃原实体上/下半、上下影线端点的四分法）：
  /// 抓 K 线任意处 = 整根平移，形状不变。
  /// 与 [_drawCandles] 同源（走 `kline_candle_geometry.dart`），
  /// 故「画在哪就抓得到哪」。
  int? _hitCandle(Offset p) {
    if (widget.onCandleGrab == null || widget.bars.isEmpty) return null;
    final w = _chartSize.width;
    if (w <= 0 || _hitMainH <= 1) return null;
    final plotTop = _resolveMainPlotTop(context);
    final plotH = math.max(1.0, _hitMainH - plotTop - KlineViewport.padB);
    final range = _hitPriceRange;
    if (range == null) return null;
    final viewport = _viewport;
    final visible = viewport.visibleBars(widget.bars);
    if (visible.isEmpty) return null;
    const grabSlop = 5.0;
    for (final bar in visible) {
      final g = candleGeometryOf(
        bar: bar,
        barIdx: bar.idx,
        viewport: viewport,
        canvasWidth: w,
        range: range,
        plotTop: plotTop,
        plotH: plotH,
      );
      // 整根 K 的包络：cx ± barW/2 的窄条 + 上下影线全长。
      // 实体宽时就是实体矩形；影线比实体长时覆盖影线段。
      final left = g.cx - g.barW / 2 - grabSlop;
      final right = g.cx + g.barW / 2 + grabSlop;
      final top = math.min(g.yHigh, g.bodyTop) - grabSlop;
      final bottom = math.max(g.yLow, g.bodyBottom) + grabSlop;
      if (p.dx >= left && p.dx <= right && p.dy >= top && p.dy <= bottom) {
        return bar.idx;
      }
    }
    return null;
  }

  /// 指针是否落在主副图分割把手的带子上（主图底边上下各 14 像素）。
  bool _isOnSplitHandle(Offset local) {
    if (!_showSubPane) return false;
    // 图表高度 = mainH + volH，主图底边即 mainH = _chartBodyH * _mainFraction。
    final mainBottom = _chartBodyH * _mainFraction;
    return local.dy >= mainBottom - 14 && local.dy <= mainBottom + 14;
  }

  void _onPointerDown(PointerDownEvent e) {
    // 轮盘手势期间底层指针监听不再抢状态（由轮盘独占这次长按）。
    if (_wheelActive) return;
    // 画板模式：主图底边那条带子是分割把手的位置，正好盖住影线端点。
    // 指针先到图表的 Listener（画板模式下把手让位），这里按
    // 「抓到的是 K 线本体还是空白」分流：抓到本体 → 整根平移（下面处理）；
    // 抓到空白且落在分割把手带子里 → 拖分割条（调窗格高度）。
    if (widget.onCandleGrab != null &&
        e.buttons & kPrimaryMouseButton != 0 &&
        _hitCandle(e.localPosition) == null &&
        _isOnSplitHandle(e.localPosition)) {
      _splitDragging = true;
      _clearTickIdleYinYang();
      _splitDragStartY = e.localPosition.dy;
      _splitDragStartFraction = _mainFraction;
      _panning = false;
      _panStart = null;
      return;
    }
    // K线画板：先看是不是抓住了某根 K 线本体（整根平移，不分部位）。
    // 抓住了 → 进入「拖整根 K」，不再走画新 K、十字线、平移。
    if (widget.onCandleGrab != null &&
        e.buttons & kPrimaryMouseButton != 0) {
      final hit = _hitCandle(e.localPosition);
      if (hit != null) {
        _candleDragIdx = hit;
        // 冻结价格区间：拖动期间区间不能跟着被拖的 K 变，
        // 否则像素↔价格映射漂移（拖不准）。
        _frozenPriceRange = _hitPriceRange;
        _candleDragStart = e.localPosition;
        _zonePointerDown = null;
        _zonePointerId = null;
        _zoneMoved = true;
        widget.onCandleGrab?.call(hit);
        return;
      }
    }
    // 画板：分笔圆点被按住 → 进入「拖圆点改价」，不再走十字线/平移。
    // 未选中的圆点也允许直接按下拖动：先选中再改价，
    // 否则用户必须先点一下再拖，表现为「按住 K 线无法移动」。
    if (widget.onCandleDraw != null &&
        e.buttons & kPrimaryMouseButton != 0 &&
        _hitTickDot(e.localPosition) == null &&
        _canStartCandleDraw(e.localPosition)) {
      final price = _priceAt(e.localPosition);
      if (price != null) {
        _candleDrawPointer = e.pointer;
        _candleDrawStartPrice = price;
        _frozenPriceRange = _hitPriceRange;
        _candleDrawPrice = price;
        widget.onCandleDraw?.call(
          price,
          price,
          false,
          barIndexAtPointer(e.localPosition),
        );
        return;
      }
    }
    if (widget.onTickDotDrag != null) {
      final hit = _hitTickDot(e.localPosition);
      if (hit != null) {
        if (widget.selectedTickIdx != hit) {
          widget.onTickDotTap?.call(hit);
        }
        _tickDragIdx = hit;
        _tickDragStart = e.localPosition;
        _zonePointerDown = null;
        _zonePointerId = null;
        _zoneMoved = true;
        return;
      }
    }
    // 信息框整体不接鼠标；关闭钮按位置判定（仅内部悬浮态；停靠子窗口由面板自身关闭钮处理）
    if (_crosshairShowTooltip && !widget.dockTooltipPanel) {
      final box = _tooltipKey.currentContext?.findRenderObject() as RenderBox?;
      if (box != null && box.hasSize) {
        final local = box.globalToLocal(e.position);
        final close = Rect.fromLTWH(box.size.width - 32, 0, 32, 32);
        if (close.contains(local)) {
          _closeTooltipKeepCrosshair();
          _zonePointerDown = null;
          _zonePointerId = null;
          _zoneMoved = false;
          return;
        }
      }
    }
    // 鼠标中键：关闭 → 仅十字线 → 十字线+tooltip → 全关（三态循环）
    if (e.buttons & kMiddleMouseButton != 0) {
      _toggleTooltipKeepCrosshair(e.localPosition);
      _zonePointerDown = null;
      _zonePointerId = null;
      _zoneMoved = false;
      return;
    }
    _zonePointerDown = e.localPosition;
    _zonePointerId = e.pointer;
    _zoneMoved = false;
  }

  void _onPointerMove(PointerMoveEvent e, double mainPlotH, double contentBottom) {
    // 轮盘激活（选扇区/连续操作阶段）时由 _onWheelMove 独占驱动，
    // 否则十字线开启后底层 Listener 会与轮盘重复更新十字线并误解除冻结。
    if (_wheelActive) return;
    // 画板：正在拖某根 K 线 → 交给外部整根平移（不参与平移/十字）。
    if (_candleDragIdx != null && _candleDragStart != null) {
      final dx = e.localPosition.dx - _candleDragStart!.dx;
      final dy = e.localPosition.dy - _candleDragStart!.dy;
      widget.onCandleDrag?.call(_candleDragIdx!, dx, dy);
      return;
    }
    if (_candleDrawPointer == e.pointer && _candleDrawStartPrice != null) {
      final price = _priceAt(e.localPosition) ?? _candleDrawPrice;
      if (price != null) {
        _candleDrawPrice = price;
        widget.onCandleDraw?.call(
          _candleDrawStartPrice!,
          price,
          false,
          barIndexAtPointer(e.localPosition),
        );
      }
      return;
    }
    // 画板：正在拖分笔圆点 → 交给外部改价（不参与平移/十字）。
    if (_tickDragIdx != null && _tickDragStart != null) {
      final dx = e.localPosition.dx - _tickDragStart!.dx;
      final dy = e.localPosition.dy - _tickDragStart!.dy;
      widget.onTickDotDrag?.call(_tickDragIdx!, dx, dy);
      _tickDragStart = e.localPosition;
      return;
    }
    if (_zonePointerId == e.pointer &&
        _zonePointerDown != null &&
        (e.localPosition - _zonePointerDown!).distance > _zoneTapSlop) {
      _zoneMoved = true;
    }
    if (_splitDragging) {
      _onSplitMove(e);
      return;
    }
    if (_crosshairEnabled) {
      _zoneMoved = true;
      _updateCrosshairAt(
        e.localPosition,
        KlineViewport.padT,
        contentBottom,
      );
      return;
    }

    if (_panning && _panStart != null) {
      final dx = e.localPosition.dx - _panStart!.dx;
      final dy = e.localPosition.dy - _panStart!.dy;
      _viewport.viewXMin = _panStartViewMin;
      _viewport.viewXMax = _panStartViewMax;
      _viewport.yShiftRatio = _panStartYShift;
      _viewport.markUserAdjusted();
      _viewport.panByPixels(dx, dy, _chartSize.width, mainPlotH);
      _scheduleRedraw();
      return;
    }
  }

  void _onPointerUp(PointerUpEvent e) {
    _flushCrosshairSettleIfPending();
    // 画板：拖 K 线结束。选中已在按下时完成，这里只收尾，
    // 不再补一次点击（否则「按下即选中」会被这次抬起反选掉）。
    if (_candleDragIdx != null) {
      _candleDragIdx = null;
      _candleDragStart = null;
      widget.onCandleDragEnd?.call();
      _frozenPriceRange = null;
      return;
    }
    // 画板：拖圆点结束。选中已在按下时完成，这里只收尾，
    // 不再补一次点击（否则「按下即选中」会被这次抬起反选掉）。
    if (_tickDragIdx != null) {
      _tickDragIdx = null;
      _tickDragStart = null;
      widget.onTickDotDragEnd?.call();
      return;
    }
    if (_candleDrawPointer == e.pointer && _candleDrawStartPrice != null) {
      final price = _priceAt(e.localPosition) ?? _candleDrawPrice ?? _candleDrawStartPrice!;
      widget.onCandleDraw?.call(
        _candleDrawStartPrice!,
        price,
        true,
        barIndexAtPointer(e.localPosition),
      );
      _candleDrawPointer = null;
      _frozenPriceRange = null;
      _candleDrawStartPrice = null;
      _candleDrawPrice = null;
      return;
    }
    if (_splitDragging) {
      _onSplitUp(e);
      _zonePointerDown = null;
      _zonePointerId = null;
      return;
    }
    _panning = false;
    _panStart = null;

    // 高优先：位移小于 slop 视为左/中/右热区点击（不依赖 GestureDetector 胜出）
    final down = _zonePointerDown;
    final isZoneTap = _zonePointerId == e.pointer &&
        down != null &&
        !_zoneMoved &&
        (e.localPosition - down).distance <= _zoneTapSlop;
    _zonePointerDown = null;
    _zonePointerId = null;
    if (isZoneTap) {
      _onZoneTapAt(e.localPosition, _zonePlotTop, _zoneContentBottom);
    }
  }

  void _onPointerLeave() {
    _flushCrosshairSettleIfPending();
    _panning = false;
    _panStart = null;
    _zonePointerDown = null;
    _zonePointerId = null;
    if (!_crosshairEnabled) {
      _crosshairX = null;
      _crosshairY = null;
      _crosshairBarIdx = null;
      _scheduleRedraw();
    }
  }

  /// 十字线三态循环（双击 / 中键共用同一实现，单窗与多窗一致）：
  /// 关 → 仅十字线（滚轮可缩放）→ 十字线+tooltip → 全关。
  ///
  /// 回到「全关」后下一次必定从「仅十字线」重新开始。多窗时必须把开关广播出去：
  /// 其余窗靠 `ChartSyncController.publishCrosshair` 跟线；关闭十字线只清状态，
  /// 不改各窗原有的缩放/平移（开启时也不接管，所以不需要还原）。
  void _cycleCrosshair(Offset pos, double plotTop, double contentBottom) {
    _clearTickIdleYinYang(rebuild: false);
    // 切态时先解除 Ctrl 图表冻结：冻结只属于「图表不动、信息窗随线读历史」的那一段。
    _endCrosshairFreeze(rebuild: false);
    setState(() {
      switch (_crosshairMode) {
        case CrosshairMode.off:
          _iAmCrosshairOwner = true;
          _crosshairMode = CrosshairMode.linesOnly;
          _tooltipScrollBarIdx = null;
          _updateCrosshairAt(
            pos,
            plotTop,
            contentBottom,
            publishNow: false,
            scheduleSettle: false,
          );
        case CrosshairMode.linesOnly:
          _iAmCrosshairOwner = true;
          _crosshairMode = CrosshairMode.withTooltip;
          _resetTooltipScrollIfNeeded(_crosshairBarIdx);
        case CrosshairMode.withTooltip:
          _crosshairSettleTimer?.cancel();
          _crosshairSettleTimer = null;
          _crosshairMode = CrosshairMode.off;
          _crosshairX = null;
          _crosshairY = null;
          _crosshairBarIdx = null;
          _crosshairPinRightmost = false;
          _tooltipScrollBarIdx = null;
      }
    });
    // 停靠态(dockTooltipPanel)由父层渲染左侧子窗口，模式变化后必须同步桥接。
    // 以本窗刚写入的模式为准：联动里的旧开关会让停靠窗第二下打不开、第三下关不掉。
    final showTip = _crosshairMode == CrosshairMode.withTooltip;
    _publishTooltipToBridge(forceShown: showTip);
    final sync = widget.sync;
    if (sync != null) {
      if (!_crosshairEnabled || _crosshairBarIdx == null) {
        _iAmCrosshairOwner = false;
        sync.publishCrosshair(on: false);
      } else {
        sync.publishCrosshair(
          on: true,
          barIdx: _crosshairBarIdx,
          price: _crosshairPriceNow(),
          ownerLevel: widget.displayLevel,
          ownerKey: _effectiveOwnerKey,
          matchMode: widget.crosshairMatchMode,
          barTimeMs: _crosshairTimeMsNow(),
          tooltip: showTip,
          dataFrozen: _crosshairFrozen,
          frozenTimeMs: _frozenBarTimeMs(),
        );
      }
    }
  }

  /// 鼠标中键：
  /// - 层级早生成开启：关闭 → 只开十字线 → 十字线+十字信息 → 全关。
  ///   第一次单击只出线，第二次单击才出信息；信息只显示光标所在窗口那一层。
  /// - 关闭时：同为三态，但信息仍聚合全部层级（经典口径）。
  /// 回到「全关」后下一次点击必定从「仅十字线」重新开始（纯状态机，无需额外步数计数）。
  void _toggleTooltipKeepCrosshair(Offset pos) {
    final plotTop = _zonePlotTop;
    final contentBottom = _zoneContentBottom > 0
        ? _zoneContentBottom
        : math.max(plotTop + 40, _chartSize.height - 8);
    _cycleCrosshair(pos, plotTop, contentBottom);
  }

  /// 左/中/右三等分热区
  // 安卓交互模式：左/右步进点击区各占 1/6（桌面仍 1/3），中间播放/暂停区放大。
  double get _zoneEdgeFrac => widget.tapFlashEnabled ? 1 / 6 : 1 / 3;

  int _hotZone(Offset local) {
    final w = math.max(1.0, _chartSize.width);
    final t = local.dx / w;
    if (t < _zoneEdgeFrac) return 0;
    if (t < 1 - _zoneEdgeFrac) return 1;
    return 2;
  }

  /// 安卓交互：整块 1/3 竖条一闪而过（触发实际动作时调用），随后恢复。
  void _flashZone(int zone) {
    if (!widget.tapFlashEnabled) return;
    _tapFlashTimer?.cancel();
    setState(() => _tapFlashZone = zone);
    _tapFlashTimer = Timer(const Duration(milliseconds: 120), () {
      if (!mounted) return;
      setState(() => _tapFlashZone = null);
    });
  }

  bool _tryTapStrategySignal(Offset local, double plotTop) {
    if (widget.onStrategySignalTap == null ||
        widget.strategySignals.isEmpty ||
        _hitPriceRange == null) {
      return false;
    }
    final plotH = math.max(1.0, _hitMainH - KlineViewport.padB - plotTop);
    final asOf = _crosshairEnabled && _crosshairBarIdx != null
        ? widget.bars[_crosshairBarIdx!.clamp(0, widget.bars.length - 1)].idx
        : null;
    final hit = hitTestStrategySignal(
      local: local,
      signals: widget.strategySignals,
      bars: widget.bars,
      viewport: _viewport,
      priceRange: _hitPriceRange!,
      canvasW: _chartSize.width,
      plotTop: plotTop,
      plotH: plotH,
      asOf: asOf,
      fills: widget.strategyFills,
    );
    if (hit == null) return false;
    widget.onStrategySignalTap!(hit.signal);
    return true;
  }

  void _onZoneTapAt(Offset local, double plotTop, double contentBottom) {
    if (widget.bars.isEmpty) return;
    _clearTickIdleYinYang();
    if (_tryTapStrategySignal(local, plotTop)) return;

    final zone = _hotZone(local);

    // 十字线激活：屏蔽步退/步进/播放，只保留中间双击切三态 + 点击跟线
    if (_crosshairEnabled) {
      // 在别的窗点线也接管主窗：各窗保持各自视口，不跳。
      _iAmCrosshairOwner = true;
      if (zone != 1) {
        _middleTapTimer?.cancel();
        _lastMiddleTapAt = null;
        _lastMiddleTapPos = null;
        _updateCrosshairAt(local, plotTop, contentBottom);
        return;
      }
      final now = DateTime.now();
      final last = _lastMiddleTapAt;
      final lastPos = _lastMiddleTapPos;
      // 十字线态的中间双击三态循环（含安卓交互模式）：给十字线提供明确的
      // “仅线 → 信息窗 → 关闭”退出路径；非十字线态的安卓中区单击仍不播放。
      if (last != null &&
          lastPos != null &&
          now.difference(last).inMilliseconds <= _doubleTapMs &&
          (local - lastPos).distance < 48) {
        _middleTapTimer?.cancel();
        _lastMiddleTapAt = null;
        _lastMiddleTapPos = null;
        _cycleCrosshair(local, plotTop, contentBottom);
        return;
      }
      _lastMiddleTapAt = now;
      _lastMiddleTapPos = local;
      _middleTapTimer?.cancel();
      // 单击只跟线，不触发播放
      _updateCrosshairAt(local, plotTop, contentBottom);
      _middleTapTimer = Timer(const Duration(milliseconds: _doubleTapMs), () {
        _lastMiddleTapAt = null;
        _lastMiddleTapPos = null;
      });
      return;
    }

    // 左/右：每次点击立刻步退/步进，连点即加速（不走系统双击）
    if (zone == 0) {
      _middleTapTimer?.cancel();
      _lastMiddleTapAt = null;
      _lastMiddleTapPos = null;
      _flashZone(0);
      widget.onTapStepBack?.call();
      return;
    }
    if (zone == 2) {
      _middleTapTimer?.cancel();
      _lastMiddleTapAt = null;
      _lastMiddleTapPos = null;
      _flashZone(2);
      widget.onTapStepForward?.call();
      return;
    }

    // 安卓交互模式：播放已并入长按轮盘、暂停改为图上暂停按钮，
    // 中区点击不再触发播放/暂停（左右热区步进保持；十字线开启时上面已处理跟线）。
    if (widget.tapFlashEnabled) return;

    // 桌面：中间播放中 → 立即暂停（高优先，不等双击窗口）
    if (widget.isPlaying) {
      _middleTapTimer?.cancel();
      _lastMiddleTapAt = null;
      _lastMiddleTapPos = null;
      if (mounted && _playTriggerZone != null) {
        setState(() => _playTriggerZone = null); // 暂停：停止持续显示
      }
      _flashZone(1); // 暂停一闪（⏸）
      widget.onTapPlay?.call();
      return;
    }

    // 中间未播放：自管双击=十字线三态；单击延迟后播放
    final now = DateTime.now();
    final last = _lastMiddleTapAt;
    final lastPos = _lastMiddleTapPos;
    if (!widget.tapFlashEnabled &&
        last != null &&
        lastPos != null &&
        now.difference(last).inMilliseconds <= _doubleTapMs &&
        (local - lastPos).distance < 48) {
      _middleTapTimer?.cancel();
      _lastMiddleTapAt = null;
      _lastMiddleTapPos = null;
      _cycleCrosshair(local, plotTop, contentBottom);
      return;
    }
    _lastMiddleTapAt = now;
    _lastMiddleTapPos = local;
    _middleTapTimer?.cancel();
    _middleTapTimer = Timer(const Duration(milliseconds: _doubleTapMs), () {
      _lastMiddleTapAt = null;
      _lastMiddleTapPos = null;
      if (mounted) {
        _playTriggerZone = 1; // 中区触发播放：播放中持续显示中区
        _flashZone(1);
      }
      widget.onTapPlay?.call();
    });
  }

  /// 长按开始时的热区（0 左 / 1 中 / 2 右），松手时据此决定是否停播。
  int? _longPressZone;

  void _onZoneLongPress(LongPressStartDetails d) {
    final zone = _hotZone(d.localPosition);
    final wheelZone = widget.tapFlashEnabled && zone == 1;
    // 十字线激活时：桌面仍屏蔽长按（步退/重载/播放）；安卓允许中区继续弹轮盘，
    // 便于在十字线态继续切缩放/设置，或用“关闭十字线”扇区退出。
    if (_crosshairEnabled && !wheelZone) return;
    if (widget.bars.isEmpty && !wheelZone) {
      // 无 K 线时：安卓轮盘仍可弹出（不可用扇区由 _wheelDisabledIndices 置灰，
      // 设置等不依赖 K 线的功能照常可用）；桌面中区空数据仅保留原重新加载长按。
      // 旧版把 wheelZone 也一并 return，导致无 K 线时完全弹不出轮盘。
      if (zone != 1) return;
    }
    _longPressZone = zone;
    // 安卓交互模式：中区长按 → 弹出手势轮盘（桌面仍走原重新加载）。
    if (wheelZone) {
      if (mounted) {
        final screenW = MediaQuery.sizeOf(context).width;
        final radius = math.min(
          GestureWheel.defaultRadius,
          math.max(80.0, (screenW - 16) / 2),
        );
        setState(() {
          _wheelActive = true;
          _wheelRadius = radius;
          _wheelCenter = d.localPosition;
          _wheelGlobalCenter = d.globalPosition;
          _wheelSelected = -1;
          _wheelAction = null;
          _wheelLeftCenter = false;
          _wheelInConfirmZone = false;
          _wheelLastPos = d.localPosition;
          _wheelPlotTop = _zonePlotTop;
          _wheelContentBottom = _zoneContentBottom;
          _holdZone = 1; // 中区长按期间持续显示反馈
        });
        _showWheelOverlay();
        // 长按压下已消费这次 pointer，抬手不要再当 tap 触发播放。
        _zonePointerId = null;
        _zonePointerDown = null;
      }
      MetalSfx.tick(); // 弹出反馈
      return;
    }
    // 安卓交互：播放已并入轮盘，右区长按不再触发播放；仅左区保留按住步退反馈。
    if (widget.tapFlashEnabled && _longPressZone == 2) {
      _longPressZone = null;
      return;
    }
    if (widget.tapFlashEnabled && _longPressZone == 0) {
      if (mounted) setState(() => _holdZone = 0);
    }
    switch (_longPressZone) {
      case 0:
        // 左边界：按住连续步退，松开（onLongPressResetStop）即停。
        widget.onLongPressReset?.call();
      case 1:
        widget.onLongPressReload?.call();
      default:
        // 桌面右边界：按住即播放，松开即暂停（安卓已并入轮盘，上面 return）。
        widget.onLongPressPlayStart?.call();
    }
  }

  bool _wheelActionEnabled(WheelAction action) {
    switch (action) {
      case WheelAction.restartFirst:
        return widget.onWheelRestartFirst != null;
      case WheelAction.runToEnd:
        return widget.onWheelRunToEnd != null;
      case WheelAction.openSettings:
        return widget.onWheelSettings != null;
      case WheelAction.togglePlay:
        return widget.onWheelTogglePlay != null;
      case WheelAction.verticalZoom:
      case WheelAction.crosshairInfo:
      case WheelAction.crosshairOnly:
      case WheelAction.historyMove:
      case WheelAction.resetView:
      case WheelAction.horizontalZoom:
        return widget.bars.isNotEmpty;
    }
  }

  Set<int> _wheelDisabledIndices() => {
    for (final action in WheelAction.values)
      if (!_wheelActionEnabled(action)) action.index,
  };

  void _showWheelOverlay() {
    _removeWheelOverlay();
    if (!mounted) return;
    final overlay = Overlay.maybeOf(context, rootOverlay: true);
    if (overlay == null) return;
    _wheelOverlay = OverlayEntry(builder: (ctx) {
      if (!_wheelActive || _wheelAction != null) {
        return const SizedBox.shrink();
      }
      final screen = MediaQuery.sizeOf(ctx);
      final pad = _wheelRadius * GestureWheel.confirmOuterFactor + 8;
      final cx = _wheelGlobalCenter.dx
          .clamp(pad, math.max(pad, screen.width - pad))
          .toDouble();
      final cy = _wheelGlobalCenter.dy
          .clamp(pad, math.max(pad, screen.height - pad))
          .toDouble();
      return Positioned.fill(
        child: GestureWheel(
          center: Offset(cx, cy),
          selectedIndex: _wheelSelected,
          radius: _wheelRadius,
          crosshairEnabled: _crosshairEnabled,
          disabledIndices: _wheelDisabledIndices(),
          inConfirmZone: _wheelInConfirmZone,
        ),
      );
    });
    overlay.insert(_wheelOverlay!);
  }

  void _removeWheelOverlay() {
    _wheelOverlay?.remove();
    _wheelOverlay = null;
  }

  void _refreshWheelOverlay() {
    _wheelOverlay?.markNeedsBuild();
  }

  void _closeWheelUi() {
    _removeWheelOverlay();
    if (!mounted) return;
    setState(() {
      _wheelActive = false;
      _wheelAction = null;
      _wheelSelected = -1;
      _wheelLastPos = null;
      _holdZone = null;
    });
  }

  /// 安卓轮盘：长按后手指移动。选扇区 → 滑到标签环触发 → 持续执行对应操作。
  void _onWheelMove(LongPressMoveUpdateDetails d) {
    if (!_wheelActive) return;
    final pos = d.localPosition;
    final delta = pos - (_wheelLastPos ?? pos);
    _wheelLastPos = pos;

    if (_wheelAction == null) {
      // 选扇区阶段：算角度 → 高亮；到触发半径 → 触发。
      final dx = pos.dx - _wheelCenter.dx;
      final dy = pos.dy - _wheelCenter.dy;
      final dist = math.sqrt(dx * dx + dy * dy);
      final angleDeg = math.atan2(dy, dx) * 180 / math.pi;
      // 回到中心区（< cancel）：只清除高亮、复位状态，仍允许再次滑出重新选择。
      // 旧版把「回中心」当成永久取消（_wheelCancelled 一旦置位本次长按全废），
      // 导致：跨扇区滑动时轨迹擦过中心就再无高亮/声音；退回中心后也无法重选。
      if (dist < _wheelCancelRadius) {
        _wheelLeftCenter = false;
        if (_wheelInConfirmZone) _wheelInConfirmZone = false;
        if (_wheelSelected != -1) {
          if (mounted) setState(() => _wheelSelected = -1);
          _refreshWheelOverlay();
        }
        return;
      }
      final idx = GestureWheel.indexFromAngle(angleDeg);
      if (idx != _wheelSelected) {
        if (mounted) setState(() => _wheelSelected = idx);
        _refreshWheelOverlay();
        if (idx >= 0 && _wheelActionEnabled(WheelAction.values[idx])) {
          MetalSfx.tick();
        }
      }
      // 手指是否落在确认环带（小圆与大圆之间）：用于环带变绿反馈。
      final nowInConfirm = dist >= _wheelConfirmRadius && idx >= 0;
      if (nowInConfirm != _wheelInConfirmZone) {
        _wheelInConfirmZone = nowInConfirm;
        _refreshWheelOverlay();
      }
      // 两段式：扇区环内只高亮选中；滑入确认环带（越过小圆边缘）即确认执行。
      // 不可用扇区保持高亮但不执行、不播确认音。
      if (nowInConfirm) {
        final action = WheelAction.values[idx];
        if (_wheelActionEnabled(action)) {
          _triggerWheelAction(action, triggerPos: pos);
        }
      }
      return;
    }

    // 操作阶段：把移动喂给对应功能。
    _applyWheelOperation(delta, pos);
  }

  /// 滑出扇区：确定动作、播放确认音、隐藏轮盘、按需初始化功能。
  /// [triggerPos] 为越过确认环那一刻的手指本地坐标（向后移动选起点用）。
  void _triggerWheelAction(WheelAction action, {Offset? triggerPos}) {
    if (!_wheelActionEnabled(action)) return;
    MetalSfx.confirm();
    // 十字线已开启时，“十字线”扇区文案变为“关闭十字线”，直接退出十字线态。
    if (action == WheelAction.crosshairOnly && _crosshairEnabled) {
      _closeCrosshair();
      _closeWheelUi();
      return;
    }
    // 一次性动作：重置 / 退至首根 / 进至末根 / 设置 / 播放暂停，执行后立即关闭轮盘。
    if (action == WheelAction.resetView ||
        action == WheelAction.restartFirst ||
        action == WheelAction.runToEnd ||
        action == WheelAction.openSettings ||
        action == WheelAction.togglePlay) {
      _closeWheelUi();
      switch (action) {
        case WheelAction.resetView:
          _resetViewport();
        case WheelAction.restartFirst:
          widget.onWheelRestartFirst?.call();
        case WheelAction.runToEnd:
          widget.onWheelRunToEnd?.call();
        case WheelAction.openSettings:
          widget.onWheelSettings?.call();
        case WheelAction.togglePlay:
          widget.onWheelTogglePlay?.call();
        default:
          break;
      }
      return;
    }
    if (mounted) {
      setState(() {
        _wheelAction = action;
        _wheelSelected = -1; // 隐藏轮盘UI，进入操作
      });
    }
    _removeWheelOverlay();
    // 十字线类：滑出即激活对应三态。
    if (action == WheelAction.crosshairOnly ||
        action == WheelAction.crosshairInfo ||
        action == WheelAction.historyMove) {
      _activateWheelCrosshair(
        // 向后移动固定开启十字信息窗，便于拖动选起点时同步读历史。
        withTooltip: action == WheelAction.crosshairInfo ||
            action == WheelAction.historyMove,
        // 向后移动在选起点阶段实时跟随手指（图表按当前根实时重算），
        // 等松手才锁定冻结起点并留下竖线。
        freeze: false,
        startPos: triggerPos,
      );
    }
  }

  /// 激活十字线（轮盘触发）：linesOnly / withTooltip / 实时跟随。
  /// [startPos] 为起始手指坐标；null 时用轮盘中心。
  void _activateWheelCrosshair({
    required bool withTooltip,
    required bool freeze,
    Offset? startPos,
  }) {
    _clearTickIdleYinYang(rebuild: false);
    _endCrosshairFreeze(rebuild: false);
    final pos = startPos ?? _wheelCenter;
    setState(() {
      _iAmCrosshairOwner = true;
      _crosshairMode = withTooltip
          ? CrosshairMode.withTooltip
          : CrosshairMode.linesOnly;
      _crosshairX = pos.dx;
      _crosshairY = pos.dy;
      _updateCrosshairAt(
        pos,
        _wheelPlotTop,
        _wheelContentBottom,
        publishNow: false,
        scheduleSettle: false,
      );
    });
    _publishTooltipToBridge(forceShown: withTooltip);
    if (_crosshairEnabled && _crosshairBarIdx != null) _publishCrosshairNow();
    if (freeze) _beginCrosshairFreezeForWheel(rebuild: true);
  }

  /// 轮盘“向后移动”松手锁定：冻结端点停在松手所在根，保留起点竖线。
  /// 此后十字线还可继续移动并更新信息窗，但图表 as-of 不再跟动。
  void _lockWheelHistoryAnchor({bool rebuild = true}) {
    if (!_crosshairEnabled) return;
    final idx = _crosshairBarIdx;
    if (idx == null || widget.bars.isEmpty) return;
    final clamped = idx.clamp(0, widget.bars.length - 1);
    _crosshairWheelFreeze = true;
    _crosshairFrozen = true;
    _crosshairAnchorBarIdx = clamped;
    _frozenBarIdx = clamped;
    _frozenAsOf = widget.bars[clamped].idx;
    _publishTooltipToBridge();
    _scheduleCrosshairBroadcast();
    if (rebuild) _scheduleRedraw();
  }

  /// 操作阶段：按动作把手指增量应用到缩放/十字线。
  void _applyWheelOperation(Offset delta, Offset pos) {
    final action = _wheelAction;
    if (action == null) return;
    switch (action) {
      case WheelAction.horizontalZoom:
        // 左右滑：dx 映射横向缩放（复用 pinch 的 0.012 系数）。
        if (delta.dx.abs() > 0.3) {
          _viewport.markUserAdjusted();
          _applyPinchZoomX(math.exp(-delta.dx * 0.012), pos.dx);
          // KlineViewport 不是 ChangeNotifier，改完数值必须显式重绘才能跟手。
          _scheduleRedraw();
        }
      case WheelAction.verticalZoom:
        // 上下滑：dy 映射纵向缩放。第三个参数是绘图区高度 mainPlotH，
        // 之前误传了顶部坐标 _wheelPlotTop（≈0），导致锚定价格算错、缩放忽大忽小。
        if (delta.dy.abs() > 0.3) {
          final zoomMainPlotH = math.max(
            1.0,
            _wheelContentBottom - _wheelPlotTop,
          );
          _viewport.markUserAdjusted();
          _applyPinchZoomY(
            math.exp(-delta.dy * 0.012),
            pos.dy,
            zoomMainPlotH,
          );
          // 立即重绘：手指滑多少 K 线当场缩放多少，不滞后、不放过头。
          _scheduleRedraw();
        }
      case WheelAction.crosshairOnly:
      case WheelAction.crosshairInfo:
      case WheelAction.historyMove:
        // 十字线跟随手指（冻结读历史时图表不动、线随指走）。
        _updateCrosshairAt(pos, _wheelPlotTop, _wheelContentBottom);
      case WheelAction.resetView:
      case WheelAction.restartFirst:
      case WheelAction.runToEnd:
      case WheelAction.openSettings:
      case WheelAction.togglePlay:
        // 一次性动作在 _triggerWheelAction 已执行，不进入操作阶段。
        break;
    }
  }

  void _onZoneLongPressEnd(LongPressEndDetails d) {
    // 轮盘抬手：结束本次操作；十字线类保持开启（用户确认），缩放模式退出。
    if (_wheelActive) {
      // 向后移动：松手这根就是后退起点，锁定冻结并留下起点竖线。
      if (_wheelAction == WheelAction.historyMove) {
        _lockWheelHistoryAnchor(rebuild: false);
      }
      _closeWheelUi();
      _longPressZone = null;
      return;
    }
    final zone = _longPressZone;
    _longPressZone = null;
    if (widget.tapFlashEnabled && _holdZone != null) {
      if (mounted) setState(() => _holdZone = null);
    }
    if (zone == 0) widget.onLongPressResetStop?.call();
    if (zone == 2) widget.onLongPressPlayStop?.call();
  }

  /// 长按被系统取消/路由接管时的统一清理（幂等：zone 置空后不重复触发 stop）。
  void _cancelLongPressState() {
    if (_wheelActive) {
      if (_wheelAction == WheelAction.historyMove) {
        _lockWheelHistoryAnchor(rebuild: false);
      }
      _closeWheelUi();
    }
    final zone = _longPressZone;
    _longPressZone = null;
    if (mounted && _holdZone != null) {
      setState(() => _holdZone = null);
    }
    if (zone == 0) widget.onLongPressResetStop?.call();
    if (zone == 2) widget.onLongPressPlayStop?.call();
  }

  void _onPointerCancel(PointerCancelEvent e) {
    _flushCrosshairSettleIfPending();
    if (_zonePointerId == e.pointer) {
      _zonePointerId = null;
      _zonePointerDown = null;
      _zoneMoved = false;
    }
    _cancelLongPressState();
  }

  void _onPanStart(DragStartDetails d, double mainPlotH) {
    if (widget.mobileLayout ||
        (widget.bars.isEmpty && widget.onCandleDraw == null) ||
        _splitDragging) return;
    if (_candleDrawPointer != null) return;
    // 画板：按住圆点改价时，整图平移不能同时生效。
    // 否则圆点跟着图一起走，看起来按住的那根没动，只能靠拖别的根
    // 把图挪开，间接改变它的相对位置。
    if (_tickDragIdx != null) return;
    // 画板：按住 K 线本体拖动（整根平移）时，整图平移不能同时生效。
    if (_candleDragIdx != null) return;
    _clearTickIdleYinYang();
    // Ctrl 冻结：拖动不平移整图，只把竖线（时间定位）与横线（价格）拖过去；
    // K 线图数据保持在按下 Ctrl 那一刻（图表不动），仅十字信息窗口随线读取历史。
    if (_crosshairEnabled && HardwareKeyboard.instance.isControlPressed) {
      _syncCrosshairFreezeFromKeyboard();
      _iAmCrosshairOwner = true;
      _crosshairCtrlDrag = true;
      _panning = false;
      _panStart = null;
      final bottom = _zoneContentBottom > 0
          ? _zoneContentBottom
          : math.max(_zonePlotTop + 40, _chartSize.height - 8);
      _updateCrosshairAt(d.localPosition, _zonePlotTop, bottom);
      return;
    }
    if (_crosshairEnabled) _iAmCrosshairOwner = true;
    _panning = true;
    _panStart = d.localPosition;
    _panStartViewMin = _viewport.viewXMin;
    _panStartViewMax = _viewport.viewXMax;
    _panStartYShift = _viewport.yShiftRatio;
  }

  void _onPanUpdate(DragUpdateDetails d, double mainPlotH) {
    // Ctrl 冻结拖动：只移线，不平移视口。
    if (_crosshairCtrlDrag) {
      final bottom = _zoneContentBottom > 0
          ? _zoneContentBottom
          : math.max(_zonePlotTop + 40, _chartSize.height - 8);
      _updateCrosshairAt(d.localPosition, _zonePlotTop, bottom);
      return;
    }
    if (!_panning ||
        _panStart == null ||
        _splitDragging ||
        _candleDrawPointer != null ||
        _candleDragIdx != null) {
      return;
    }
    final dx = d.localPosition.dx - _panStart!.dx;
    final dy = d.localPosition.dy - _panStart!.dy;
    _viewport.viewXMin = _panStartViewMin;
    _viewport.viewXMax = _panStartViewMax;
    _viewport.yShiftRatio = _panStartYShift;
    _viewport.markUserAdjusted();
    _viewport.panByPixels(dx, dy, _chartSize.width, mainPlotH);
    _scheduleRedraw();
  }

  void _onPanEnd(DragEndDetails d) {
    _panning = false;
    _panStart = null;
    _crosshairCtrlDrag = false;
    _flushCrosshairSettleIfPending();
  }

  /// 手机：单指平移；双指锁定轴向缩放（拖动 + 捏合）。
  void _onPinchScaleStart(ScaleStartDetails d) {
    // 轮盘激活期间禁用双指捏合，避免手势冲突。
    if (_wheelActive) return;
    if (!widget.mobileLayout || widget.bars.isEmpty) return;
    _clearTickIdleYinYang();
    // 十字线开启：单指/双指都只跟线，禁止缩放抢手势
    if (_crosshairEnabled) {
      _pinchScaling = false;
      _panning = false;
      _panStart = null;
      return;
    }
    _pinchScaling = true;
    _pinchScaleBaseline = 1.0;
    _pinchAxis = _PinchZoomAxis.undecided;
    _pinchAccumDx = 0;
    _pinchAccumDy = 0;
    _panning = false;
    _panStart = null;
  }

  void _applyPinchZoomX(double factor, double anchorX) {
    if ((factor - 1.0).abs() <= 1e-6 || _chartSize.width <= 0) return;
    _viewport.zoomXAt(factor, anchorX, _chartSize.width);
  }

  void _applyPinchZoomY(double factor, double focalDy, double mainPlotH) {
    if ((factor - 1.0).abs() <= 1e-6) return;
    // 2026-11-16 纵向锚定缩放：围绕双指焦点行，焦点下价格不动
    _zoomYAnchored(factor, focalDy, mainPlotH);
  }

  void _onPinchScaleUpdate(ScaleUpdateDetails d, double mainPlotH) {
    if (!widget.mobileLayout || !_pinchScaling || widget.bars.isEmpty) return;
    if (_crosshairEnabled) return;
    _viewport.markUserAdjusted();
    if (d.pointerCount < 2) {
      // 单指：仅平移，禁止缩放
      if (d.focalPointDelta != Offset.zero) {
        _viewport.panByPixels(
          d.focalPointDelta.dx,
          d.focalPointDelta.dy,
          _chartSize.width,
          mainPlotH,
        );
      }
      _scheduleRedraw();
      return;
    }

    _pinchAccumDx += d.focalPointDelta.dx;
    _pinchAccumDy += d.focalPointDelta.dy;
    if (_pinchAxis == _PinchZoomAxis.undecided) {
      if (_pinchAccumDx.abs() >= _pinchAxisLockSlop ||
          _pinchAccumDy.abs() >= _pinchAxisLockSlop) {
        _pinchAxis = _pinchAccumDx.abs() >= _pinchAccumDy.abs()
            ? _PinchZoomAxis.horizontal
            : _PinchZoomAxis.vertical;
      } else if ((d.scale - 1.0).abs() > 0.04) {
        // 纯捏合：按双指横向/纵向展开量选轴
        final hScale = d.horizontalScale;
        final vScale = d.verticalScale;
        _pinchAxis = (hScale - 1.0).abs() >= (vScale - 1.0).abs()
            ? _PinchZoomAxis.horizontal
            : _PinchZoomAxis.vertical;
      }
    }

    final scaleStep = d.scale / _pinchScaleBaseline;
    final pinchActive = (scaleStep - 1.0).abs() > 0.003;
    final dragMag = _pinchAccumDx.abs() + _pinchAccumDy.abs();

    if (_pinchAxis == _PinchZoomAxis.horizontal) {
      var factor = 1.0;
      if (pinchActive && dragMag < _pinchAxisLockSlop * 2) {
        factor = scaleStep;
      } else if (d.focalPointDelta.dx.abs() > 0.3) {
        factor = math.exp(-d.focalPointDelta.dx * 0.012);
      }
      _applyPinchZoomX(factor, d.localFocalPoint.dx);
    } else if (_pinchAxis == _PinchZoomAxis.vertical) {
      var factor = 1.0;
      if (pinchActive && dragMag < _pinchAxisLockSlop * 2) {
        factor = scaleStep;
      } else if (d.focalPointDelta.dy.abs() > 0.3) {
        factor = math.exp(-d.focalPointDelta.dy * 0.012);
      }
      _applyPinchZoomY(factor, d.localFocalPoint.dy, mainPlotH);
    } else if (pinchActive) {
      // 未锁定轴向时先响应捏合，默认横向
      _applyPinchZoomX(scaleStep, d.localFocalPoint.dx);
    }

    if (pinchActive) {
      _pinchScaleBaseline = d.scale;
    }
    _scheduleRedraw();
  }

  void _onPinchScaleEnd(ScaleEndDetails d) {
    _pinchScaling = false;
    _pinchScaleBaseline = 1.0;
    _pinchAxis = _PinchZoomAxis.undecided;
    _pinchAccumDx = 0;
    _pinchAccumDy = 0;
  }

  void _closeIndicatorPicker() {
    if (_pickerPane == _IndicatorPickerPane.none) return;
    setState(() => _pickerPane = _IndicatorPickerPane.none);
  }

  void _toggleMainIndicatorPicker() {
    if (!widget.indicatorsEnabled) return;
    _clearTickIdleYinYang(rebuild: false);
    setState(() {
      _pickerPane = _pickerPane == _IndicatorPickerPane.main
          ? _IndicatorPickerPane.none
          : _IndicatorPickerPane.main;
    });
  }

  void _toggleSubIndicatorPicker() {
    if (!widget.indicatorsEnabled) return;
    _clearTickIdleYinYang(rebuild: false);
    setState(() {
      _pickerPane = _pickerPane == _IndicatorPickerPane.sub
          ? _IndicatorPickerPane.none
          : _IndicatorPickerPane.sub;
    });
  }

  Widget _buildIndicatorPickerOverlay() {
    if (_pickerPane == _IndicatorPickerPane.none) {
      return const SizedBox.shrink();
    }
    final isMain = _pickerPane == _IndicatorPickerPane.main;
    if (isMain) {
      return IndicatorPickerOverlay<MainChartIndicator>(
        key: const ValueKey('main-indicator-picker'),
        title: widget.displayLevel == null ? '主图指标' : '主图指标（K${widget.displayLevel}）',
        catalog: _pickerMainCatalog,
        // 面板勾选态按本窗实际显示态：分窗时被本窗本地关掉的百度项显示为未勾选。
        selected: _pickerSelectedMains,
        onToggle: _toggleMainFromPicker,
        labelOf: (e) => e.label,
        displayLevelOf: (e) => e.displayLevel,
        categoryLabelOf: (e) => e.kind.categoryLabel,
        categoryOrderOf: (e) => e.kind.categoryOrder,
        subCategoryLabelOf: (e) => e.kind.subCategoryLabel,
        subCategoryOrderOf: (e) => e.kind.subCategoryOrder,
        itemOrderOf: (e) => e.kindOrderInLevel,
        // 百度/龙虎榜数值只放窗内指标栏与十字；选择面板只显示指标名称，不带变量值。
        // 分窗各层窗口：百度母类各项并入本层区块（面板结构各层统一）;
        // 单图集成：百度母类自然挂在 K0 层下，不跨层重复。
        sharedLevelItem: widget.displayLevel == null
            ? null
            : (e) =>
                e.kind.isBaiduLocal || e.kind.isBillboard || e.kind.isEastmoneyLocal,
        onClose: _closeIndicatorPicker,
      );
    }
    return IndicatorPickerOverlay<SubChartIndicator>(
      key: const ValueKey('sub-indicator-picker'),
      title: widget.displayLevel == null ? '副图指标' : '副图指标（K${widget.displayLevel}）',
      catalog: _pickerSubCatalog,
      // 面板勾选态按本窗实际显示态：分窗时被本窗本地关掉的两融项显示为未勾选。
      selected: _effectiveSelectedSubs,
      onToggle: _toggleSubFromPicker,
      labelOf: (e) => e.label,
      displayLevelOf: (e) => e.displayLevel,
      categoryLabelOf: (e) => e.kind.categoryLabel,
      categoryOrderOf: (e) => e.kind.categoryOrder,
      subCategoryLabelOf: (e) => e.kind.subCategoryLabel,
      subCategoryOrderOf: (e) => e.kind.subCategoryOrder,
      itemOrderOf: subIndicatorPickerOrder,
      // 两融/百度数值只放窗内指标栏与十字；选择面板只显示指标名称，不带变量值。
      // 分窗各层窗口：两融母类三项并入本层区块（面板结构各层统一）；
      // 单图集成：两融自然挂在 K0 层下，不跨层重复。
      sharedLevelItem: widget.displayLevel == null
          ? null
          : (e) =>
              e.kind.isMargin ||
              e.kind.isBaiduSub ||
              e.kind.isEastmoneySub ||
              e.kind.isTvSub,
      onClose: _closeIndicatorPicker,
    );
  }

  Widget _buildIndicatorToggleShell({
    required Widget child,
  }) {
    return Opacity(
      opacity: 0.42,
      child: Material(
        color: AppPalette.canvasBg.withValues(alpha: 0.13),
        borderRadius: BorderRadius.circular(4),
        child: child,
      ),
    );
  }

  /// 滚轮缩放方向胶囊：横向 ↔ / 竖向 ↕，点一下切换。
  Widget _buildZoomAxisBadge() {
    final horizontal = _zoomHorizontal;
    return ZoomAxisBadge(
      horizontal: horizontal,
      onTap: () {
        final s = widget.sync;
        if (s != null) {
          s.toggleZoomHorizontal(_zoomAxisOwner);
        } else {
          setState(() => _localZoomHorizontal = !_localZoomHorizontal);
        }
        _pulseZoomBadge();
      },
    );
  }

  Widget _buildMainIndicatorControlRow() {
    return _buildIndicatorToggleShell(
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          InkWell(
            borderRadius: const BorderRadius.horizontal(
              left: Radius.circular(4),
            ),
            onTap: _toggleMainIndicatorPicker,
            child: Padding(
              padding: EdgeInsets.all(6),
              child: Icon(
                _pickerPane == _IndicatorPickerPane.main
                    ? Icons.expand_less
                    : Icons.expand_more,
                size: 18,
                color: AppPalette.textSecondary,
              ),
            ),
          ),
          Container(width: 1, height: 18, color: AppPalette.border),
          InkWell(
            borderRadius: const BorderRadius.horizontal(
              right: Radius.circular(4),
            ),
            onTap: _toggleMainIndicatorReadout,
            child: Padding(
              padding: const EdgeInsets.all(6),
              child: Icon(
                _mainIndicatorReadoutExpanded
                    ? Icons.chevron_left
                    : Icons.chevron_right,
                size: 18,
                color: AppPalette.textSecondary,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildSubIndicatorControlRow() {
    return _buildIndicatorToggleShell(
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          InkWell(
            borderRadius: const BorderRadius.horizontal(
              left: Radius.circular(4),
            ),
            onTap: _toggleSubIndicatorPicker,
            child: Padding(
              padding: EdgeInsets.all(6),
              child: Icon(
                _pickerPane == _IndicatorPickerPane.sub
                    ? Icons.expand_less
                    : Icons.expand_more,
                size: 18,
                color: AppPalette.textSecondary,
              ),
            ),
          ),
          Container(width: 1, height: 18, color: AppPalette.border),
          InkWell(
            borderRadius: const BorderRadius.horizontal(
              right: Radius.circular(4),
            ),
            onTap: _toggleSubIndicatorReadout,
            child: Padding(
              padding: const EdgeInsets.all(6),
              child: Icon(
                _subIndicatorReadoutExpanded
                    ? Icons.chevron_left
                    : Icons.chevron_right,
                size: 18,
                color: AppPalette.textSecondary,
              ),
            ),
          ),
        ],
      ),
    );
  }

  void _toggleMainIndicatorReadout() {
    if (!widget.indicatorsEnabled) return;
    _clearTickIdleYinYang(rebuild: false);
    setState(() {
      _mainIndicatorReadoutExpanded = !_mainIndicatorReadoutExpanded;
      if (!_mainIndicatorReadoutExpanded) {
        _mainChipBarHeight = 0;
      }
    });
    if (_mainIndicatorReadoutExpanded) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _measureMainChipBar());
    }
  }

  void _toggleSubIndicatorReadout() {
    if (!widget.indicatorsEnabled) return;
    _clearTickIdleYinYang(rebuild: false);
    setState(() {
      _subIndicatorReadoutExpanded = !_subIndicatorReadoutExpanded;
      if (!_subIndicatorReadoutExpanded) {
        _subChipBarHeight = _subChipBarHeightDefault;
      }
    });
    if (_subIndicatorReadoutExpanded) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _measureSubChipBar());
    } else {
      widget.sync?.setSubChipBand(_subChipBarHeightDefault);
    }
  }

  /// 分窗窗口面板的勾选显示集：非百度项取全局勾选集，百度项取本窗本地开启集
  ///（2026-12-17 用户明确：多窗口各层级百度开关独立且默认全关）。
  Set<MainChartIndicator> get _pickerSelectedMains => _effectiveSelectedMains;

  /// 面板点选：分窗里百度六项改为切本窗本地开关（不影响其它层级窗口）；
  /// 其余指标与单图口径不变，走全局勾选集。
  void _toggleMainFromPicker(MainChartIndicator item) {
    if (item.kind.isBaiduLocal && widget.displayLevel != null) {
      _toggleLocalBaidu(item);
      return;
    }
    if (item.kind.isBillboard && widget.displayLevel != null) {
      _toggleLocalBillboard(item);
      return;
    }
    if (item.kind.isEastmoneyLocal && widget.displayLevel != null) {
      _toggleLocalEastmoney(item);
      return;
    }
    _toggleMainSelection(item);
  }

  /// 分窗本窗本地切换龙虎榜五项：默认全关，首次点击加入本地开启集；
  /// 再次点击移除。只影响本窗，不回调全局勾选集；变更同时上报父层
  ///（父层汇总各窗并集供顶栏图例，互不影响其它层）。
  void _toggleLocalBillboard(MainChartIndicator item) {
    final current = _localBillboardOn;
    final next = Set<MainChartIndicator>.from(current);
    final turningOn = !next.contains(item);
    if (turningOn) {
      next.add(item);
    } else {
      next.remove(item);
    }
    setState(() {
      if (turningOn) {
        _mutedMains = Set<MainChartIndicator>.from(_mutedMains)..remove(item);
      }
      if (widget.localBillboardOn == null) _localBillboardOnState = next;
    });
    if (widget.localBillboardOn != null ||
        widget.onLocalBillboardChanged != null) {
      widget.onLocalBillboardChanged?.call(next);
    }
  }

  /// 分窗本窗本地切换百度六项：默认全关，首次点击加入本地开启集；
  /// 再次点击移除。只影响本窗，不回调全局勾选集；变更同时上报父层
  ///（父层汇总各窗并集供顶栏图例，互不影响其它层）。
  void _toggleLocalBaidu(MainChartIndicator item) {
    final current = _localBaiduOn;
    final next = Set<MainChartIndicator>.from(current);
    final turningOn = !next.contains(item);
    if (turningOn) {
      next.add(item);
    } else {
      next.remove(item);
    }
    setState(() {
      if (turningOn) {
        _mutedMains = Set<MainChartIndicator>.from(_mutedMains)..remove(item);
      }
      if (widget.localBaiduOn == null) _localBaiduOnState = next;
    });
    if (widget.localBaiduOn != null || widget.onLocalBaiduChanged != null) {
      widget.onLocalBaiduChanged?.call(next);
    }
  }

  /// 分窗本窗本地切换东财主图十项：默认全关，只影响本窗，
  /// 变更上报父层汇总顶栏图例并集（与百度同一模型）。
  void _toggleLocalEastmoney(MainChartIndicator item) {
    final current = _localEastmoneyOn;
    final next = Set<MainChartIndicator>.from(current);
    final turningOn = !next.contains(item);
    if (turningOn) {
      next.add(item);
    } else {
      next.remove(item);
    }
    setState(() {
      if (turningOn) {
        _mutedMains = Set<MainChartIndicator>.from(_mutedMains)..remove(item);
      }
      if (widget.localEastmoneyOn == null) _localEastmoneyOnState = next;
    });
    if (widget.localEastmoneyOn != null ||
        widget.onLocalEastmoneyChanged != null) {
      widget.onLocalEastmoneyChanged?.call(next);
    }
  }

  void _toggleLocalMuteMain(MainChartIndicator item) {
    setState(() {
      if (_mutedMains.contains(item)) {
        _mutedMains = Set<MainChartIndicator>.from(_mutedMains)..remove(item);
      } else {
        _mutedMains = Set<MainChartIndicator>.from(_mutedMains)..add(item);
      }
    });
  }

  void _toggleMuteMain(MainChartIndicator item) {
    if (!widget.indicatorsEnabled) return;
    _clearTickIdleYinYang(rebuild: false);
    // 单图：百度项 chip 点按走全局勾选集（面板同步取消勾选、图例同步去掉）。
    // 分窗：各层级窗口独立，chip 点按只切本窗本地开关，不影响其它层级窗
    //（2026-12-17 用户明确：多窗口模式下各层级指标显示状态互不影响）。
    if (item.kind.isBaiduLocal) {
      if (widget.displayLevel != null) {
        _toggleLocalBaidu(item);
        return;
      }
      if (widget.onMainIndicatorsChanged != null) {
        _toggleMainSelection(item);
        return;
      }
    }
    // 龙虎榜五项同百度：单图走全局勾选集，分窗只切本窗本地开关。
    if (item.kind.isBillboard) {
      if (widget.displayLevel != null) {
        _toggleLocalBillboard(item);
        return;
      }
      if (widget.onMainIndicatorsChanged != null) {
        _toggleMainSelection(item);
        return;
      }
    }
    // 东财十项同百度：单图走全局勾选集，分窗只切本窗本地开关。
    if (item.kind.isEastmoneyLocal) {
      if (widget.displayLevel != null) {
        _toggleLocalEastmoney(item);
        return;
      }
      if (widget.onMainIndicatorsChanged != null) {
        _toggleMainSelection(item);
        return;
      }
    }
    _toggleLocalMuteMain(item);
  }

  /// 面板点选：分窗里两融三项改为切本窗本地开关（不影响其它层级窗口）；
  /// 其余指标与单图口径不变，走全局勾选集。
  void _toggleSubFromPicker(SubChartIndicator item) {
    if (item.kind.isMargin && widget.displayLevel != null) {
      _toggleLocalMargin(item);
      return;
    }
    if (item.kind.isBaiduSub && widget.displayLevel != null) {
      _toggleLocalBaiduSub(item);
      return;
    }
    if (item.kind.isEastmoneySub && widget.displayLevel != null) {
      _toggleLocalEastmoneySub(item);
      return;
    }
    if (item.kind.isTvSub && widget.displayLevel != null) {
      _toggleLocalTvSub(item);
      return;
    }
    _toggleSubSelection(item);
  }

  /// 分窗本窗本地切换百度副图四十项：默认全关，只影响本窗，
  /// 变更上报父层汇总顶栏图例并集（与两融同一模型）。
  void _toggleLocalBaiduSub(SubChartIndicator item) {
    final current = _localBaiduSubOn;
    final next = Set<SubChartIndicator>.from(current);
    final turningOn = !next.contains(item);
    if (turningOn) {
      next.add(item);
    } else {
      next.remove(item);
    }
    setState(() {
      if (turningOn) {
        _mutedSubs = Set<SubChartIndicator>.from(_mutedSubs)..remove(item);
      }
      if (widget.localBaiduSubOn == null) _localBaiduSubOnState = next;
    });
    if (widget.localBaiduSubOn != null ||
        widget.onLocalBaiduSubChanged != null) {
      widget.onLocalBaiduSubChanged?.call(next);
    }
  }

  /// 分窗本窗本地切换东财副图二十六项：默认全关，只影响本窗，
  /// 变更上报父层汇总顶栏图例并集（与百度副图同一模型）。
  void _toggleLocalEastmoneySub(SubChartIndicator item) {
    final current = _localEastmoneySubOn;
    final next = Set<SubChartIndicator>.from(current);
    final turningOn = !next.contains(item);
    if (turningOn) {
      next.add(item);
    } else {
      next.remove(item);
    }
    setState(() {
      if (turningOn) {
        _mutedSubs = Set<SubChartIndicator>.from(_mutedSubs)..remove(item);
      }
      if (widget.localEastmoneySubOn == null) {
        _localEastmoneySubOnState = next;
      }
    });
    if (widget.localEastmoneySubOn != null ||
        widget.onLocalEastmoneySubChanged != null) {
      widget.onLocalEastmoneySubChanged?.call(next);
    }
  }

  /// 分窗本窗本地切换 TV评级副图八项：默认全关，只影响本窗，
  /// 变更上报父层汇总顶栏图例并集（与东财副图同一模型）。
  void _toggleLocalTvSub(SubChartIndicator item) {
    final current = _localTvSubOn;
    final next = Set<SubChartIndicator>.from(current);
    final turningOn = !next.contains(item);
    if (turningOn) {
      next.add(item);
    } else {
      next.remove(item);
    }
    setState(() {
      if (turningOn) {
        _mutedSubs = Set<SubChartIndicator>.from(_mutedSubs)..remove(item);
      }
      if (widget.localTvSubOn == null) {
        _localTvSubOnState = next;
      }
    });
    if (widget.localTvSubOn != null || widget.onLocalTvSubChanged != null) {
      widget.onLocalTvSubChanged?.call(next);
    }
  }

  /// 分窗本窗本地切换两融三项：默认全关，首次点击加入本地开启集；
  /// 再次点击移除。只影响本窗，不回调全局勾选集；变更同时上报父层
  ///（父层汇总各窗并集供顶栏图例，互不影响其它层）。
  void _toggleLocalMargin(SubChartIndicator item) {
    final current = _localMarginOn;
    final next = Set<SubChartIndicator>.from(current);
    final turningOn = !next.contains(item);
    if (turningOn) {
      next.add(item);
    } else {
      next.remove(item);
    }
    setState(() {
      if (turningOn) {
        _mutedSubs = Set<SubChartIndicator>.from(_mutedSubs)..remove(item);
      }
      if (widget.localMarginOn == null) _localMarginOnState = next;
    });
    if (widget.localMarginOn != null || widget.onLocalMarginChanged != null) {
      widget.onLocalMarginChanged?.call(next);
    }
  }

  void _toggleMuteSub(SubChartIndicator item) {
    if (!widget.indicatorsEnabled) return;
    _clearTickIdleYinYang(rebuild: false);
    // 单图：两融项 chip 点按走全局勾选集（面板同步取消勾选、图例同步去掉）。
    // 分窗：各层级窗口独立，chip 点按只切本窗本地开关，不影响其它层级窗。
    if (item.kind.isMargin) {
      if (widget.displayLevel != null) {
        _toggleLocalMargin(item);
        return;
      }
      if (widget.onSubIndicatorsChanged != null) {
        _toggleSubSelection(item);
        return;
      }
    }
    // 百度副图四十项同两融：单图走全局勾选集，分窗只切本窗本地开关。
    if (item.kind.isBaiduSub) {
      if (widget.displayLevel != null) {
        _toggleLocalBaiduSub(item);
        return;
      }
      if (widget.onSubIndicatorsChanged != null) {
        _toggleSubSelection(item);
        return;
      }
    }
    // 东财副图二十六项同两融：单图走全局勾选集，分窗只切本窗本地开关。
    if (item.kind.isEastmoneySub) {
      if (widget.displayLevel != null) {
        _toggleLocalEastmoneySub(item);
        return;
      }
      if (widget.onSubIndicatorsChanged != null) {
        _toggleSubSelection(item);
        return;
      }
    }
    // TV评级八项同东财副图：单图走全局勾选集，分窗只切本窗本地开关。
    if (item.kind.isTvSub) {
      if (widget.displayLevel != null) {
        _toggleLocalTvSub(item);
        return;
      }
      if (widget.onSubIndicatorsChanged != null) {
        _toggleSubSelection(item);
        return;
      }
    }
    setState(() {
      if (_mutedSubs.contains(item)) {
        _mutedSubs = Set<SubChartIndicator>.from(_mutedSubs)..remove(item);
      } else {
        _mutedSubs = Set<SubChartIndicator>.from(_mutedSubs)..add(item);
      }
    });
  }

  List<IndicatorChipEntry> _mainChipEntries() {
    // 百度母类六项跨层：各窗顶部 chip 都显示本窗已开启的百度项，与绘制集同口径。
    final selected = _effectiveSelectedMains;
    final list = _mainCatalog
        .where((e) =>
            (e.kind.isBaiduLocal || e.kind.isBillboard || e.kind.isEastmoneyLocal)
                ? selected.contains(e)
                : _levelMains.contains(e))
        .toList()
      // 顺序与选择面板从上到下一致（层级 → 母类 → 层内序），从左往右排；
      // 分窗里百度并入本层母类末尾，不再前置到本层指标之前（2026-12-17 修正）。
      ..sort((a, b) => compareMainIndicatorsByPanelOrder(
            a,
            b,
            windowLevel: widget.displayLevel,
          ));
    // 百度六项数值挂在指标栏对应 chip 的 valueText 上（2026-12-17 用户明确：
    // 数值不再进顶栏图例，改在指标栏对应指标名后显示）。
    final baiduValues = _baiduReadoutTexts();
    final billboardValues = _billboardReadoutTexts();
    final baiduAllValues = _baiduAllReadoutTexts();
    final baiduEventValues = _baiduEventReadoutTexts();
    final eastmoneyPriceValues = _eastmoneyPriceReadoutTexts();
    final eastmoneyEventValues = _eastmoneyEventReadoutTexts();
    return [
      for (final e in list)
        IndicatorChipEntry(
          label: e.label,
          displayLevel: e.displayLevel,
          muted: _mutedMains.contains(e),
          valueText: e.kind.baiduField != null
              ? baiduValues[e.kind.baiduField]
              : e.kind.baiduTargetField != null
                  ? baiduAllValues[e.kind.baiduTargetField]
                  : e.kind.baiduEventCategory != null
                      ? baiduEventValues[e.kind.baiduEventCategory]
                      : e.kind.eastmoneyPriceKind != null
                          ? eastmoneyPriceValues[e.kind.eastmoneyPriceKind]
                          : e.kind.eastmoneyEventCategory != null
                              ? eastmoneyEventValues[e.kind.eastmoneyEventCategory]
                              : (e.kind.billboardCategory == null
                                  ? null
                                  : billboardValues[e.kind.billboardCategory]),
          onTapToggle: () => _toggleMuteMain(e),
        ),
    ];
  }

  List<IndicatorChipEntry> _subChipEntries() {
    final values = _subChipValueByInd();
    // 两融三项跨层：各窗副图 chip 都显示本窗已开启的两融项，与绘制集同口径；
    // 数值挂在对应 chip 的 valueText 上（顶栏图例只留图形+名称）。
    final marginValues = _marginReadoutTexts();
    final baiduSubValues = _baiduAllReadoutTexts();
    final eastmoneySubValues = _eastmoneyReadoutTexts();
    final tvSubValues = _tvReadoutTexts();
    final list = _subCatalog.where(_levelSubs.contains).toList()
      ..sort((a, b) {
        // 顺序与选择面板从上到下一致（母类 → 层内序）；分窗里两融并入本层
        // 母类末尾，不按 K0 层前置到本层指标之前。
        final la = widget.displayLevel != null &&
                (a.kind.isMargin ||
                    a.kind.isBaiduSub ||
                    a.kind.isEastmoneySub ||
                    a.kind.isTvSub)
            ? widget.displayLevel!
            : a.displayLevel;
        final lb = widget.displayLevel != null &&
                (b.kind.isMargin ||
                    b.kind.isBaiduSub ||
                    b.kind.isEastmoneySub ||
                    b.kind.isTvSub)
            ? widget.displayLevel!
            : b.displayLevel;
        final lv = la.compareTo(lb);
        if (lv != 0) return lv;
        final c = a.kind.categoryOrder.compareTo(b.kind.categoryOrder);
        if (c != 0) return c;
        final o = subIndicatorPickerOrder(a).compareTo(
          subIndicatorPickerOrder(b),
        );
        if (o != 0) return o;
        return a.label.compareTo(b.label);
      });
    return [
      for (final e in list)
        IndicatorChipEntry(
          label: e.label,
          displayLevel: e.displayLevel,
          muted: _mutedSubs.contains(e),
          valueText: e.kind.marginField != null
              ? marginValues[e.kind.marginField]
              : e.kind.baiduSubField != null
                  ? baiduSubValues[e.kind.baiduSubField]
                  : e.kind.eastmoneySubField != null
                      ? eastmoneySubValues[e.kind.eastmoneySubField]
                      : e.kind.tvSubField != null
                          ? tvSubValues[e.kind.tvSubField]
                          : values[e],
          onTapToggle: () => _toggleMuteSub(e),
        ),
    ];
  }

  Widget _buildMainIndicatorToggleButton() {
    return _buildMainIndicatorControlRow();
  }

  Widget _buildSubIndicatorToggleButton() {
    return _buildSubIndicatorControlRow();
  }

  /// 副图小眼睛：收起整块副图（主图吃满），再点恢复。
  ///
  /// 只影响本窗显示，不改勾选集 —— 收起期间指标仍被记住，恢复后原样回来。
  Widget _buildSubPaneEyeButton() {
    final hidden = _subPaneHidden;
    return Tooltip(
      message: hidden ? '展开副图' : '收起副图',
      child: MouseRegion(
        cursor: SystemMouseCursors.click,
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: () => setState(() => _subPaneHidden = !_subPaneHidden),
          child: Container(
            width: 22,
            height: 22,
            decoration: BoxDecoration(
              color: AppPalette.canvasBg.withValues(alpha: 0.2),
              borderRadius: BorderRadius.circular(4),
              border: Border.all(color: AppPalette.border),
            ),
            child: Icon(
              hidden ? Icons.visibility_off : Icons.visibility,
              size: 15,
              color: AppPalette.rgb(0x8890A4AE),
            ),
          ),
        ),
      ),
    );
  }

  void _toggleMainSelection(MainChartIndicator item) {
    if (!widget.indicatorsEnabled) return;
    final next = Set<MainChartIndicator>.from(_activeMains);
    if (next.contains(item)) {
      next.remove(item);
    } else {
      next.add(item);
    }
    widget.onMainIndicatorsChanged?.call(next);
  }

  void _toggleSubSelection(SubChartIndicator item) {
    if (!widget.indicatorsEnabled) return;
    final next = Set<SubChartIndicator>.from(_activeSubs);
    if (next.contains(item)) {
      next.remove(item);
    } else {
      next.add(item);
    }
    widget.onSubIndicatorsChanged?.call(next);
  }

  void _onSplitDown(PointerDownEvent e) {
    if (e.kind == PointerDeviceKind.mouse &&
        e.buttons != kPrimaryMouseButton) {
      return;
    }
    // 画板模式（onCandleGrab != null）下分割把手让位给图表的指针通道，
    // 这里只在非画板模式被调用。
    if (_candleDragIdx != null || _candleDrawPointer != null) return;
    _splitDragging = true;
    _clearTickIdleYinYang();
    _splitDragStartY = e.localPosition.dy;
    _splitDragStartFraction = _mainFraction;
    _panning = false;
    _panStart = null;
  }

  void _onSplitMove(PointerMoveEvent e) {
    if (!_splitDragging || _chartBodyH <= 0) return;
    final delta = e.localPosition.dy - _splitDragStartY;
    final next = (_splitDragStartFraction * _chartBodyH + delta) / _chartBodyH;
    setState(() {
      _mainFraction = next.clamp(_minMainFraction, _maxMainFraction);
    });
  }

  void _onSplitUp(PointerUpEvent e) {
    _splitDragging = false;
  }

  /// 副图 chip 后方读数：十字线当步 / 否则末根；与旧右上读数同源。
  /// 踩坑：勿在 painter 右上再画独立读数框；值挂 IndicatorChipEntry.valueText。
  Map<SubChartIndicator, String> _subChipValueByInd() {
    if (widget.bars.isEmpty || _levelSubs.isEmpty) return const {};
    try {
      // Ctrl 冻结：副图读数也停在冻结那一根，不跟竖线走。
      final frozenBar = _crosshairFrozen ? _frozenBarIdx : null;
      final barIdx = frozenBar ??
          ((_crosshairEnabled && _crosshairBarIdx != null)
              ? _crosshairBarIdx!
              : widget.bars.length - 1);
      final bar = widget.bars[barIdx.clamp(0, widget.bars.length - 1)];
      final asOf = frozenBar != null
          ? (_frozenAsOf ?? bar.idx)
          : ((_crosshairEnabled && _crosshairBarIdx != null) ? bar.idx : null);
      final asOfBundle =
          widget.chipOnlyMode ? null : _bundleForZsAsOf(asOf);
      final lookup = _lookupForPaint(
        asOf: asOf,
        asOfBundle: asOfBundle,
        subIndicators: _levelSubs,
      );
      final out = <SubChartIndicator, String>{};
      for (final e in _levelSubs.where((e) => !e.kind.isMargin && !e.kind.isBaiduSub)) {
        final rows = lookup.crosshairSubRows(bar.idx, {e});
        out[e] = rows.isNotEmpty ? rows.first.value : '0';
      }
      return out;
    } catch (_) {
      return const {};
    }
  }

  @override
  Widget build(BuildContext context) {
    // 无 K 线时：桌面显示占位文本；安卓交互模式仍构建完整图表（含手势），
    // 以便长按弹出轮盘调用设置等不依赖 K 线的功能（依赖 K 线的扇区自动置灰）。
    if (widget.bars.isEmpty &&
        widget.onCandleDraw == null &&
        !widget.tapFlashEnabled) {
      return const Center(child: Text('暂无 K 线（请加载后逐K播放）'));
    }
    _scheduleCrosshairBroadcast();
    return LayoutBuilder(
      builder: (context, constraints) {
        final w = constraints.maxWidth;
        final h = constraints.maxHeight;
        _chartBodyH = math.max(1.0, h);
        // 无副图指标：收起副图，主图吃满（底部只留 X 轴）
        final double mainH;
        final double volH;
        if (_showSubPane) {
          mainH = _chartBodyH * _mainFraction;
          volH = _chartBodyH - mainH;
        } else {
          volH = KlineViewport.xAxisH;
          mainH = math.max(1.0, _chartBodyH - volH);
        }
        final xAxisTop = mainH + volH - KlineViewport.xAxisH;
        final contentBottom = xAxisTop;
        final prevChartW = _chartSize.width;
        _chartSize = Size(w, mainH + volH);
        // 宽度变化（如 tooltip 停靠面板出现/拖宽、窗口缩放）时，十字线竖线
        // 重新吸附同一根 K：旧 X 是按旧宽算的，不重算会脱离所指 K 线。
        if (_crosshairEnabled &&
            _crosshairBarIdx != null &&
            prevChartW > 0 &&
            (prevChartW - w).abs() > 0.5) {
          _crosshairX = _viewport.barCenterX(_crosshairBarIdx!, w);
        }

        final visible = _viewport.visibleBars(widget.bars);
        // 画板拖动期间用冻结的区间：否则被拖的 K 一变形，区间就跟着变，
        // 像素↔价格映射在拖动中漂移（拖动自己追自己）。
        var priceRange = _frozenPriceRange ??
            (visible.isEmpty
                ? const PriceRange(9, 11)
                : _viewport.priceRangeFor(visible));
        // 画板：可见只有 1 根时，别把视图缩放到「这一根顶天立地」。
        //
        // 2026-11-17 用户反馈：画第一根 K，落笔后它突然被拉得异常长，
        // 与鼠标拖拽的高度对不上。根因：单根时 priceRangeFor 的跨度就等于
        // 该根 high-low，整根占满绘图区（拖拽时用的是空板的 9~11 跨度）。
        // 这里把单根视图跨度放大到 3 倍、且不小于 1.6，让落笔前后的像素↔
        // 价格比例接近，K 的长度就与拖拽范围一致。≥2 根时按真实极值走，
        // 不受影响。
        if (widget.onCandleGrab != null &&
            _frozenPriceRange == null &&
            visible.length == 1) {
          final mid = (priceRange.min + priceRange.max) / 2;
          final half = math.max(priceRange.span * 1.5, 0.8);
          priceRange = PriceRange(mid - half, mid + half);
        }
        // K0（tick）画的是圆点：价格区间正好等于可见 K 极值时，最上/最下的
        // 圆点有一半落在绘图区外被裁掉。这里给区间留出半个圆点的余量，
        // 保证「原点完整渲染、不裁剪」（2026-11-13 用户明确）。
        if (widget.period == 'tick' && visible.isNotEmpty) {
          // 余量必须是「圆点半径对应的价格」，即 dotR * span / plotH。
          // 之前写成 dotR * plotH / span，把区间撑大几百倍，圆点全挤在
          // 绘图区上下边缘、看起来仍被裁掉（2026-11-13 用户复测仍被裁）。
          final slotW0 = _viewport.barSlotWidth(w);
          final dotR0 = tickDotRadius(slotW0);
          final plotH0 = math.max(
            1.0,
            mainH - _resolveMainPlotTop(context) - KlineViewport.padB,
          );
          priceRange = tickDotPaddedRange(
            raw: priceRange,
            dotR: dotR0,
            plotH: plotH0,
          );
        }
        _hitPriceRange = priceRange;
        _hitMainH = mainH;

        // 视口变化（缩放/平移/换数据/宽度变化）后通知外部：画板据此重算
        // 圆点屏幕坐标与聚焦框，避免放大后点不中、框不跟着走。
        final vp = _viewport;
        final vpSig =
            '${vp.viewXMin}/${vp.viewXMax}/${vp.yZoomRatio}/${vp.yShiftRatio}/${vp.allXMax}/$w/$h';
        if (widget.onViewportChanged != null &&
            vpSig != _lastNotifiedViewportSig) {
          _lastNotifiedViewportSig = vpSig;
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (mounted) widget.onViewportChanged?.call();
          });
        }

        final cursor = _crosshairEnabled
            ? SystemMouseCursors.precise
            : (_panning ? SystemMouseCursors.grabbing : SystemMouseCursors.grab);
        final plotTop = _resolveMainPlotTop(context);
        _zonePlotTop = plotTop;
        _zoneContentBottom = contentBottom;

        // 非主窗：把主窗广播的十字线落到本窗坐标系。
        // 按「bar 下标 + 价格」换算：竖线是同一根 K，横线是同一价格；
        // 各窗视口始终独立，同一根 K 在各自缩放/平移下落到各自的位置。
        // 主窗自己绝不走这一支：主窗刚开、还没广播时 owner 还是 null，
        // 若按「身份不相等」判断会把主窗自己的十字线当场清掉。
        // timeMs 跨周期口径：所有非主窗都按时刻把线落上去；
        // levelIdx 层级口径：按 owner 身份判定。
        final syncedCrosshair = widget.sync != null &&
            !_iAmCrosshairOwner &&
            (widget.sync!.crosshairMatchMode == CrosshairMatchMode.timeMs ||
             (widget.sync!.crosshairOwnerKey ??
                     widget.sync!.crosshairOwnerLevel) !=
                 _effectiveOwnerKey);
        if (syncedCrosshair) {
          _applySyncedCrosshair(
            width: w,
            plotTop: plotTop,
            contentBottom: contentBottom,
            priceRange: priceRange,
          );
        }

        final segAsOf = _crosshairEnabled && _crosshairBarIdx != null
            ? _crosshairPaintAsOfIdx()
            : null;
        final zsAsOfBundle =
            widget.chipOnlyMode ? null : _bundleForZsAsOf(segAsOf);
        // 十字 asOf：连线/量柱/合并等统一只吃 asOfBundle（失败=空，禁会话末态+裁x）
        final paintLevels = segAsOf != null
            ? (zsAsOfBundle?.levels ?? const <LevelBundle>[])
            : widget.levels;
        final paintZsK0 = segAsOf != null
            ? (zsAsOfBundle?.zsK0Frames ?? const <ZSFrame>[])
            : widget.zsK0Frames;
        final paintK0Confirms = segAsOf != null
            ? (zsAsOfBundle?.k0Confirms ?? const <K0ConfirmSignal>[])
            : widget.k0ConfirmSignals;

        final paintLookup = widget.chipOnlyMode
            ? BarFeatureLookup.empty()
            : _lookupForPaint(
                asOf: segAsOf,
                asOfBundle: zsAsOfBundle,
                subIndicators: _drawnSubs,
              );

        // 三类派生结果每帧只算一次：base / chip / crosshair 三层共用，
        // 也供十字线层独立重画时复用。
        final effectiveK0Frames = _effectiveK0CombineFrames;
        final effectiveK1Views = _effectiveK1BarViews;
        final effectiveK1Frames = _effectiveK1CombineFrames;
        _KlineCompositePainter paintLayer(_ChartPaintLayer layer) =>
            _KlineCompositePainter(
              renderCache: _renderCache,
              bars: widget.bars,
              chipBars: widget.chipBars,
              period: widget.period,
              tickIdleYinYang: _tickIdleYinYang,
              combineFrames: effectiveK0Frames,
              k0ConfirmSignals: paintK0Confirms,
              barFeatures: widget.barFeatures,
              k0Lines: widget.k0Lines,
              k1BarViews: effectiveK1Views,
              k1CombineFrames: effectiveK1Frames,
              k1Analysis: widget.k1Analysis,
              levels: paintLevels,
              zsK0Frames: paintZsK0,
              buy1K0Frames: widget.buy1K0Frames,
              sell1K0Frames: widget.sell1K0Frames,
              buy2K0Frames: widget.buy2K0Frames,
              sell2K0Frames: widget.sell2K0Frames,
              buyNK0Frames: widget.buyNK0Frames,
              sellNK0Frames: widget.sellNK0Frames,
              zsAsOfBundle: zsAsOfBundle,
              mainIndicators: _drawnMains,
              subIndicators: _drawnSubs,
              viewport: _viewport,
              priceRange: priceRange,
              visible: visible,
              mainH: mainH,
              volH: volH,
              mainPlotTop: plotTop,
              crosshairEnabled: _crosshairEnabled,
              crosshairShowTooltip: _crosshairShowTooltip,
              crosshairX: _crosshairX,
              crosshairY: _crosshairY,
              crosshairBarIdx: _crosshairBarIdx,
              crosshairAnchorBarIdx: _crosshairAnchorBarIdx,
              truncationCheck: widget.truncationCheck,
              showBuildingDash: widget.showBuildingDash,
              earlyDynamicUnit: widget.earlyDynamicUnit,
              subWindow: widget.displayLevel != null,
              drawZones: widget.showDrawZones,
              hoverZoneX: _hoverZoneX,
              candleDrawAnchorIdx: widget.candleDrawAnchorIdx,
              preFirstFractalMode: widget.preFirstFractalMode,
              // 分窗：全窗照抄同一个胶囊条占位，副图内区才同高。
              subChipBarHeight:
                  widget.sync?.subChipBand ?? _subChipBarHeight,
              defaultK0Policy: widget.defaultK0Policy,
              segAsOf: segAsOf,
              stepIdx: widget.stepIdx,
              judgmentHistoryByKn: widget.judgmentHistoryByKn,
              zsJudgmentHistoryByKn: widget.zsJudgmentHistoryByKn,
              zsConfirmHistoryByKn: widget.zsConfirmHistoryByKn,
              buy1HistoryByKn: widget.buy1HistoryByKn,
              sell1HistoryByKn: widget.sell1HistoryByKn,
              buy2HistoryByKn: widget.buy2HistoryByKn,
              sell2HistoryByKn: widget.sell2HistoryByKn,
              buyNHistoryByKn: widget.buyNHistoryByKn,
              sellNHistoryByKn: widget.sellNHistoryByKn,
              bsVerdictHistoryByKn: widget.bsVerdictHistoryByKn,
              overlayBsVerdictWrong: widget.overlayBsVerdictWrong,
              adjacentRatioHistoryByKn: widget.adjacentRatioHistoryByKn,
              stepRhythmHistoryByKn: widget.stepRhythmHistoryByKn,
              lineSlopeHistoryByKn: widget.lineSlopeHistoryByKn,
              chipConfig: widget.chipConfig,
              tickDistConfig: widget.tickDistConfig,
              mathIndicatorConfig: widget.mathIndicatorConfig,
              mathFreezeStore: widget.mathFreezeStore,
              diverFreezeStore: widget.diverFreezeStore,
              chipPeakStore: widget.chipPeakStore,
              chipOnlyMode: widget.chipOnlyMode,
              baiduLevels: widget.baiduLevels,
              marginRows: widget.marginRows,
              billboardRows: widget.billboardRows,
              baiduSeries: widget.baiduSeries,
              baiduEvents: widget.baiduEvents,
              eastmoneySeries: widget.eastmoneySeries,
              eastmoneyEvents: widget.eastmoneyEvents,
              tvRows: widget.tvRows,
              layer: layer,
              featureLookup: layer == _ChartPaintLayer.chip
                  ? BarFeatureLookup.empty()
                  : paintLookup,
              strategySignals: widget.strategySignals,
              strategyFills: widget.strategyFills,
              strategyRoundBySignalId: widget.strategyRoundBySignalId,
              highlightedStrategyIds: widget.highlightedStrategyIds,
            );

        final chartSize = Size(w, mainH + volH);
        // 与 _resolveMainPlotTop 同一口径：安卓交互（含分窗）不再叠加安全区，
        // 外层图表区已贴顶栏 Legend 下沿，指标名行紧贴 Legend 不留空隙。
        final overlayTop = 0.0;
        final tree = Stack(
          clipBehavior: Clip.hardEdge,
          children: [
            // A：底图 / 筹码 / 十字 三层独立重绘
            RepaintBoundary(
              child: CustomPaint(
                size: chartSize,
                painter: paintLayer(_ChartPaintLayer.base),
              ),
            ),
            RepaintBoundary(
              child: CustomPaint(
                size: chartSize,
                painter: paintLayer(_ChartPaintLayer.chip),
              ),
            ),
            RepaintBoundary(
              child: ValueListenableBuilder<int>(
                valueListenable: _crosshairRepaint,
                builder: (context, _, __) => CustomPaint(
                  size: chartSize,
                  painter: paintLayer(_ChartPaintLayer.crosshair),
                ),
              ),
            ),
            Positioned.fill(
              child: widget.mobileLayout
                  ? Listener(
                      behavior: HitTestBehavior.opaque,
                      onPointerDown: _onPointerDown,
                      onPointerMove: (e) => _onPointerMove(
                        e,
                        mainH - KlineViewport.padT - KlineViewport.padB,
                        contentBottom,
                      ),
                      onPointerUp: _onPointerUp,
                      onPointerCancel: _onPointerCancel,
                      child: GestureDetector(
                        behavior: HitTestBehavior.opaque,
                        onLongPressStart: _onZoneLongPress,
                        onLongPressMoveUpdate: _onWheelMove,
                        onLongPressEnd: _onZoneLongPressEnd,
                        onLongPressCancel: _cancelLongPressState,
                        onScaleStart: _onPinchScaleStart,
                        onScaleUpdate: (d) => _onPinchScaleUpdate(
                          d,
                          mainH - KlineViewport.padT - KlineViewport.padB,
                        ),
                        onScaleEnd: _onPinchScaleEnd,
                        child: const SizedBox.expand(),
                      ),
                    )
                  : Listener(
                      behavior: HitTestBehavior.opaque,
                      onPointerHover: (e) {
                        if (widget.showDrawZones &&
                            _hoverZoneX != e.localPosition.dx) {
                          _hoverZoneX = e.localPosition.dx;
                          _scheduleRedraw();
                        }
                        if (!_panning && !_wheelActive) {
                          _updateCrosshairAt(
                            e.localPosition,
                            plotTop,
                            contentBottom,
                          );
                        }
                      },
                      onPointerSignal: (e) {
                        if (e is PointerScrollEvent) {
                          _onWheel(
                            e,
                            mainH - KlineViewport.padT - KlineViewport.padB,
                          );
                        }
                      },
                      onPointerDown: _onPointerDown,
                      onPointerMove: (e) => _onPointerMove(
                        e,
                        mainH - KlineViewport.padT - KlineViewport.padB,
                        contentBottom,
                      ),
                      onPointerUp: _onPointerUp,
                      onPointerCancel: _onPointerCancel,
                      child: GestureDetector(
                        behavior: HitTestBehavior.translucent,
                        onLongPressStart: _onZoneLongPress,
                        onLongPressMoveUpdate: _onWheelMove,
                        onLongPressEnd: _onZoneLongPressEnd,
                        onLongPressCancel: _cancelLongPressState,
                        onPanStart: (d) => _onPanStart(
                          d,
                          mainH - KlineViewport.padT - KlineViewport.padB,
                        ),
                        onPanUpdate: (d) => _onPanUpdate(
                          d,
                          mainH - KlineViewport.padT - KlineViewport.padB,
                        ),
                        onPanEnd: _onPanEnd,
                        child: const SizedBox.expand(),
                      ),
                    ),
            ),
            // 十字线 tooltip：可滚动 + 右上角关闭（保留十字线）。
            // 停靠态(dockTooltipPanel)由父层渲染左侧子窗口，这里不再画内部悬浮面板。
            if (_crosshairShowTooltip &&
                !widget.dockTooltipPanel &&
                _crosshairX != null &&
                _crosshairY != null &&
                _crosshairBarIdx != null)
              Builder(builder: (context) {
                final barIdx = _crosshairBarIdx!;
                final rows = _tooltipRowsForBar(barIdx);
                final maxW = math.min(420.0, w * 0.55);
                final maxH = math.min(contentBottom - plotTop - 16, h * 0.55);
                final anchor = _tooltipAnchor(
                  chartW: w,
                  contentBottom: contentBottom,
                  plotTop: plotTop,
                  maxW: maxW,
                  maxH: maxH,
                );
                return Positioned(
                  left: anchor.dx,
                  top: anchor.dy,
                  child: IgnorePointer(
                    ignoring: true,
                    key: _tooltipKey,
                    child: CrosshairTooltipPanel(
                      rows: rows,
                      scrollController: _tooltipScroll,
                      maxWidth: maxW,
                      maxHeight: maxH,
                      onClose: _closeTooltipKeepCrosshair,
                    ),
                  ),
                );
              }),
            // 分窗几何占位：该层没有副图指标时也要占满同样高度，
            // 否则各窗绘图区高度不同，十字横线就落不到同一行。
            // 分窗几何占位：无副图指标时仍占高度（十字线对齐）。
            // 子窗口下不显示占位文案，避免挡图形。
            if (widget.forceSubPane &&
                _drawnSubs.isEmpty &&
                widget.displayLevel == null)
              Positioned(
                left: 0,
                right: 0,
                top: mainH,
                height: math.max(0.0, volH - KlineViewport.xAxisH),
                child: IgnorePointer(
                  child: Center(
                    child: Text(
                      widget.subPanePlaceholder,
                      style: TextStyle(
                        fontSize: 11,
                        color: AppPalette.textMuted,
                      ),
                    ),
                  ),
                ),
              ),
            if (widget.forceSubPane &&
                _drawnSubs.isEmpty &&
                widget.displayLevel != null)
              Positioned(
                left: 0,
                right: 0,
                top: mainH,
                height: math.max(0.0, volH - KlineViewport.xAxisH),
                child: const IgnorePointer(child: SizedBox.expand()),
              ),
            // 主副图分割：显式拖动手柄（不再隐式拖整条）。只有含 K0 的窗能拖。
            if (_showSubPane && widget.interactive)
              Positioned(
                left: 0,
                right: 0,
                top: mainH - 14,
                height: 28,
                child: Center(
                    // 分割把手在 Stack 里盖在图表 Listener **上面**：指针先到它。
                    // 但它这一带（主图底边 28 像素）正好是影线端点所在，
                    // 若它先接管，拖 K 线就变成拖分割条（窗格高度跟着变，
                    // K 线在屏幕上滑动，完全跟不上）。
                    // 故：画板模式下把手让给图表的指针通道（它有正确的
                    // 图表坐标，且已内建 _splitDragging 处理）。
                    child: widget.onCandleGrab != null
                        ? const SizedBox.shrink()
                        : Opacity(
                            opacity: 0.42,
                            child: Listener(
                              behavior: HitTestBehavior.opaque,
                              onPointerDown: _onSplitDown,
                              onPointerMove: _onSplitMove,
                              onPointerUp: _onSplitUp,
                              child: MouseRegion(
                                cursor: SystemMouseCursors.resizeUpDown,
                                child: Container(
                                  width: 44,
                                  height: 22,
                                  decoration: BoxDecoration(
                                    color: _splitDragging
                                        ? AppPalette.accent.withValues(alpha: 0.33)
                                        : AppPalette.canvasBg.withValues(alpha: 0.2),
                                    border: Border.all(
                                      color: _splitDragging
                                          ? AppPalette.accent.withValues(alpha: 0.4)
                                          : AppPalette.border,
                                    ),
                                    borderRadius: BorderRadius.circular(11),
                                  ),
                                  child: Icon(
                                    Icons.drag_handle,
                                    size: 16,
                                    color: _splitDragging
                                        ? AppPalette.accent
                                        : AppPalette.textMuted,
                                  ),
                                ),
                              ),
                            ),
                          ),
                ),
              ),
            // 主图收纳钮：伸展=全屏列表，右箭头=已选名+读数
            // 分窗的被动窗不显示：它不能点，空胶囊只会挡住图形。
            if (widget.interactive)
              Positioned(
                left: 0,
                top: overlayTop,
                child: Opacity(
                  opacity: widget.indicatorsEnabled ? 1 : 0.35,
                  child: IgnorePointer(
                    ignoring: !widget.indicatorsEnabled,
                    child: _buildMainIndicatorToggleButton(),
                  ),
                ),
              ),
            if (widget.interactive && _mainIndicatorReadoutExpanded)
              Positioned(
                // 安卓交互（单图/分窗）：左侧控制行（两个 30px 按钮 + 1px 竖线 ≈ 61px），
                // chip 必须从其右侧 66px 起，否则 < 按钮与 K0 文字重叠。
                left: (widget.mobileLayout || widget.tapFlashEnabled) ? 66 : 76,
                top: overlayTop,
                right: (widget.mobileLayout || widget.tapFlashEnabled) ? 8 : 216,
                child: Builder(
                  key: _mainChipBarKey,
                  builder: (_) {
                    WidgetsBinding.instance
                        .addPostFrameCallback((_) => _measureMainChipBar());
                    return IgnorePointer(
                      ignoring: !widget.indicatorsEnabled,
                      child: Opacity(
                        opacity: widget.indicatorsEnabled ? 1 : 0.35,
                        child: IndicatorPickerChip(
                          entries: _mainChipEntries(),
                          maxWidth: (widget.mobileLayout || widget.tapFlashEnabled)
                              ? math.max(80.0, w - 52)
                              : math.max(120.0, w - 220),
                          maxHeight: KlineViewport.mainIndicatorChipMaxBand,
                          horizontalScroll: widget.tapFlashEnabled,
                          showEmptyPlaceholder: widget.displayLevel == null,
                        ),
                      ),
                    );
                  },
                ),
              ),
            // 滚轮缩放方向标志：分窗/画板由顶栏胶囊承载（见 main.dart），
            // 单图（sync=null）在内部右上角兜底显示；滚轮时亮出、2.4 秒后回落。
            // 安卓交互模式：缩放方向由手势直接切换，不显示此胶囊。
            if (widget.interactive && widget.sync == null && !widget.mobileLayout)
              Positioned(
                right: widget.mobileLayout ? 88 : 176,
                top: overlayTop,
                child: Opacity(
                  opacity: _zoomBadgeVisible ? 1.0 : 0.55,
                  child: _buildZoomAxisBadge(),
                ),
              ),
            // 副图收纳钮：副图收起时贴在主图底 / X 轴上方
            if (widget.interactive)
              Positioned(
                left: KlineViewport.padL,
                top: _showSubPane
                    ? mainH + 2
                    : math.max(
                        overlayTop + 4,
                        mainH - KlineViewport.subIndicatorEntryBand,
                      ),
                child: Opacity(
                  opacity: widget.indicatorsEnabled ? 1 : 0.35,
                  child: IgnorePointer(
                    ignoring: !widget.indicatorsEnabled,
                    child: _buildSubIndicatorToggleButton(),
                  ),
                ),
              ),
            if (widget.interactive && _subIndicatorReadoutExpanded)
              Positioned(
                left: KlineViewport.padL,
                top: _showSubPane
                    ? mainH + 2
                    : math.max(
                        overlayTop + 4,
                        mainH - KlineViewport.subIndicatorEntryBand,
                      ),
                // 安卓交互（含分窗）右缘收紧到 8，尽量占满格宽；桌面保留 30。
                right: (widget.mobileLayout || widget.tapFlashEnabled) ? 8 : 30,
                child: Builder(
                  key: _subChipBarKey,
                  builder: (_) {
                    WidgetsBinding.instance
                        .addPostFrameCallback((_) => _measureSubChipBar());
                    return IgnorePointer(
                      ignoring: !widget.indicatorsEnabled,
                      child: Opacity(
                        opacity: widget.indicatorsEnabled ? 1 : 0.35,
                        child: Padding(
                          padding: EdgeInsets.only(
                            // 避开左侧副图控制行（两个按钮 + 竖线 ≈ 61px），66 起不重叠。
                            left: (widget.mobileLayout || widget.tapFlashEnabled)
                                ? 66
                                : 72,
                          ),
                          child: IndicatorPickerChip(
                            entries: _subChipEntries(),
                            maxWidth: (widget.mobileLayout || widget.tapFlashEnabled)
                                ? math.max(80.0, w - 56)
                                : math.max(120.0, w - 220),
                            maxHeight: KlineViewport.subIndicatorChipMaxBand,
                            horizontalScroll: widget.tapFlashEnabled,
                            showEmptyPlaceholder: widget.displayLevel == null,
                          ),
                        ),
                      ),
                    );
                  },
                ),
              ),
            // 副图小眼睛：收起/展开整块副图（单图与分窗都有）。
            if (widget.interactive && _subPaneVisible)
              Positioned(
                right: _showSubPane ? 4 : 58,
                top: _showSubPane
                    ? mainH + 2
                    : math.max(overlayTop + 4, mainH - 26),
                child: Opacity(
                  opacity: widget.indicatorsEnabled ? 1 : 0.35,
                  child: IgnorePointer(
                    ignoring: !widget.indicatorsEnabled,
                    child: _buildSubPaneEyeButton(),
                  ),
                ),
              ),
            _buildIndicatorPickerOverlay(),
            // 安卓交互：热区反馈（竖条 + 方向图标，不拦截手势）。与 _hotZone 同为三等分。
            // 单击一闪而过；长按/播放期间持续显示；图标：◀ 步退 / ▶ 步进 / ▶⏸ 播放。
            if (widget.tapFlashEnabled && _feedbackZone != null)
              Positioned.fill(
                child: IgnorePointer(
                  child: Row(
                    children: List.generate(3, (z) {
                      final active = _feedbackZone == z;
                      // flex 与 _hotZone 一致：安卓 1:4:1（中区放大）。
                      return Expanded(
                        flex: widget.tapFlashEnabled && z == 1 ? 4 : 1,
                        child: AnimatedContainer(
                          duration: const Duration(milliseconds: 90),
                          color: active
                              ? AppPalette.rgb(0x33FFFFFF)
                              : const Color(0x00000000),
                          child: active
                              ? Center(
                                  child: Icon(
                                    _feedbackIcon(z),
                                    size: 44,
                                    color: AppPalette.rgb(0xCCFFFFFF),
                                    shadows: const [
                                      Shadow(
                                        color: Color(0x99000000),
                                        blurRadius: 6,
                                      ),
                                    ],
                                  ),
                                )
                              : null,
                        ),
                      );
                    }),
                  ),
                ),
              ),
          ],
        );
        if (widget.mobileLayout) return tree;
        // 外层跟鼠标：信息框是子孙，划过信息框十字仍更新（勿把 MouseRegion 放在信息框下面当兄弟）
        return MouseRegion(
          cursor: cursor,
          onExit: (_) => _onPointerLeave(),
          onHover: (e) {
            if (!_panning && !_wheelActive) {
              _updateCrosshairAt(e.localPosition, plotTop, contentBottom);
            }
          },
          child: tree,
        );
      },
    );
  }
}

/// 图表分层：底图（蜡烛/缠论/轴）/筹码/十字线，互不拖累重绘。
/// 踩坑：之前所有绘制都在一个 CustomPaint 里，十字线移动时 shouldRepaint=true
/// 导致蜡烛和筹码也要重绘（尤其 5 万根 K 线 + 前缀索引查找）。拆三层后：
///   — base：只有蜡烛/缠论/坐标轴变动时重绘
///   — chip：只有筹码数据/几何变动时重绘
///   — crosshair：纯鼠标移动，只重绘十字线（极轻量）
enum _ChartPaintLayer { base, chip, crosshair }

/// 构建中连线的「顶点只增不减」跨步缓存。
///
/// painter 每次 build 都会重建（缓存放实例字段活不过一步），所以钉住的折线
/// 必须放在这里。只钉「已经画到屏幕上」的几何，不钉原始判断事件——因此不会
/// 把 2026-11-25 那个「引擎确认链把 K3 首框极值拖走」的旧 bug 带回来。
///
/// 触发时机：某层 `useDisplayPoles` 由开变关（首分型正式成立、展示轨极点数
/// 归零）这一步。此前画出的折线原地保留，只允许在末端之后续画；候选链里出现
/// 的结构位置更早的极点（典型 K1 idx=134 的 44/104/117）不再重画。
class DisplayBuildingPinStore {
  final Map<int, List<DisplayBuildingLine>> byKn = {};
  /// 每层上一步的「首分型正式成立」标记（S4：true→false 整链 rebase）。
  final Map<int, bool> lastBeforeFirstStdByKn = {};
  /// 已因「截断章」整链 rebase 过的章键（S9：同一章只 rebase 一次）。
  final Set<String> rebaseKeys = {};
  /// 连续被判「塌顶点」的步数（诊断用）。
  final Map<int, int> stuckStreakByKn = {};
  /// 上一次记进历史的被吞顶点串（变了才再记，避免每步刷屏）。
  final Map<int, String> lastEatenByKn = {};
  String token = '';
  int asOf = -1;

  /// 数据/口径换套、步进回退或步进跳跃 → 全部清空，避免带未来数据。
  ///
  /// 跳跃阈值取 2：单帧内可能有多步状态只被 build 一次（回放快速连步），
  /// 跨 1 步不算跳，跨 2 步以上中间帧根本没画过、无从「只增不减」（S2b）。
  void sync(String nextToken, int nextAsOf) {
    final jumped =
        asOf >= 0 && (nextAsOf < asOf || nextAsOf - asOf > 2);
    if (nextToken != token || jumped) {
      byKn.clear();
      lastBeforeFirstStdByKn.clear();
      stuckStreakByKn.clear();
      rebaseKeys.clear();
    }
    token = nextToken;
    asOf = nextAsOf;
  }
}

/// 钉住链上的一个顶点（用于「塌顶点」判定）。
class _PinVert {
  final int barIdx;
  /// 该顶点作为「上一段终点」的来源：confirm / judgment / open / dynamic。
  final String src;
  const _PinVert(this.barIdx, this.src);
}

/// 段列表 → 顶点链（取最后一条连续子链；不连续处之前的段不参与判定）。
List<_PinVert> _pinVerts(List<DisplayBuildingLine> lines) {
  if (lines.isEmpty) return const [];
  var out = <_PinVert>[];
  for (final l in lines) {
    if (out.isNotEmpty && out.last.barIdx != l.begin.barIdx) {
      // 中间段被冻结接管 / 画框禁令跳过 → 断开重起，只比最后一段连续链
      out = <_PinVert>[];
    }
    if (out.isEmpty) out.add(_PinVert(l.begin.barIdx, l.beginSrc));
    out.add(_PinVert(l.end.barIdx, l.endSrc));
  }
  return out;
}

final DisplayBuildingPinStore displayBuildingPin = DisplayBuildingPinStore();

DisplayBuildingLine _asSolidDisplayLine(DisplayBuildingLine line) {
  if (line.asSolid) return line;
  return DisplayBuildingLine(
    begin: line.begin,
    end: line.end,
    dir: line.dir,
    unitIdx: line.unitIdx,
    anchorX: line.anchorX,
    corrected: line.corrected,
    asSolid: true,
    isOpenTip: false,
    beginSrc: line.beginSrc,
    endSrc: line.endSrc,
  );
}

class _KlineCompositePainter extends CustomPainter {
  final _ChartRenderCache? renderCache;

  _KlineCompositePainter({
    this.renderCache,
    required this.bars,
    this.chipBars,
    this.period = 'tick',
    this.tickIdleYinYang = false,
    required this.combineFrames,
    required this.k0ConfirmSignals,
    required this.barFeatures,
    required this.k0Lines,
    required this.k1BarViews,
    required this.k1CombineFrames,
    required this.k1Analysis,
    required this.levels,
    this.zsK0Frames = const [],
    this.buy1K0Frames = const [],
    this.sell1K0Frames = const [],
    this.buy2K0Frames = const [],
    this.sell2K0Frames = const [],
    this.buyNK0Frames = const [],
    this.sellNK0Frames = const [],
    this.zsAsOfBundle,
    required this.mainIndicators,
    required this.subIndicators,
    required this.viewport,
    required this.priceRange,
    required this.visible,
    required this.mainH,
    required this.volH,
    this.mainPlotTop = KlineViewport.padT,
    required this.crosshairEnabled,
    required this.crosshairShowTooltip,
    required this.crosshairX,
    required this.crosshairY,
    required this.crosshairBarIdx,
    this.crosshairAnchorBarIdx,
    this.truncationCheck = true,
    this.showBuildingDash = true,
    this.earlyDynamicUnit = true,
    this.subWindow = false,
    this.drawZones = false,
    this.hoverZoneX,
    this.candleDrawAnchorIdx = -1,
    this.preFirstFractalMode = PreFirstFractalMode.defaultMode,
    this.subChipBarHeight = KlineViewport.subIndicatorChipBand,
    this.defaultK0Policy = 'pending',
    this.segAsOf,
    this.stepIdx = -1,
    this.judgmentHistoryByKn = const {},
    this.zsJudgmentHistoryByKn = const {},
    this.zsConfirmHistoryByKn = const {},
    this.buy1HistoryByKn = const {},
    this.sell1HistoryByKn = const {},
    this.buy2HistoryByKn = const {},
    this.sell2HistoryByKn = const {},
    this.buyNHistoryByKn = const {},
    this.sellNHistoryByKn = const {},
    this.bsVerdictHistoryByKn = const {},
    this.overlayBsVerdictWrong = true,
    this.adjacentRatioHistoryByKn = const {},
    this.stepRhythmHistoryByKn = const {},
    this.lineSlopeHistoryByKn = const {},
    this.chipConfig = const ChipConfig(),
    this.tickDistConfig = const TickDistConfig(),
    this.mathIndicatorConfig = const MathIndicatorConfig(),
    this.mathFreezeStore,
    this.diverFreezeStore,
    this.chipPeakStore,
    this.chipOnlyMode = false,
    this.baiduLevels = const [],
    this.marginRows = const [],
    this.billboardRows = const [],
    this.baiduSeries = const [],
    this.baiduEvents = const [],
    this.eastmoneySeries = const [],
    this.eastmoneyEvents = const [],
    this.tvRows = const [],
    this.layer = _ChartPaintLayer.base,
    required this.featureLookup,
    this.strategySignals = const [],
    this.strategyFills = const [],
    this.strategyRoundBySignalId = const {},
    this.highlightedStrategyIds = const {},
  })  : _viewXMin = viewport.viewXMin,
        _viewXMax = viewport.viewXMax,
        _yZoom = viewport.yZoomRatio,
        _yShift = viewport.yShiftRatio;

  /// 分层绘制：底图/筹码/十字 独立 shouldRepaint（计算口径不变）
  final _ChartPaintLayer layer;
  final List<KlineBar> bars;
  /// 筹码专用 bars（底座 + 区间）；null=与 [bars] 相同。
  final List<KlineBar>? chipBars;
  final String period;
  /// 分笔刚进图、尚未操作：画稍小阴阳鱼。
  final bool tickIdleYinYang;
  final List<KlineCombineFrame> combineFrames;
  final List<K0ConfirmSignal> k0ConfirmSignals;
  final List<BarCrosshairFeature> barFeatures;
  final List<K0Line> k0Lines;
  final List<K1BarView> k1BarViews;

  /// K0 确认信号索引：旧实现每条连线端点都线性扫全表 O(线数×确认数)。
  List<K0ConfirmSignal>? _k0ConfirmLookupSource;
  int _k0ConfirmLookupLen = -1;
  Map<(int, int, int), K0ConfirmSignal>? _k0ConfirmLookup;
  final List<KlineCombineFrame> k1CombineFrames;
  final K1AnalysisBundle k1Analysis;
  final List<LevelBundle> levels;
  final List<ZSFrame> zsK0Frames;
  final List<Buy1Frame> buy1K0Frames;
  final List<Sell1Frame> sell1K0Frames;
  final List<Buy2Frame> buy2K0Frames;
  final List<Sell2Frame> sell2K0Frames;
  final List<BuyNFrame> buyNK0Frames;
  final List<SellNFrame> sellNK0Frames;
  final KlineCombineBundle? zsAsOfBundle;
  final Set<MainChartIndicator> mainIndicators;
  final Set<SubChartIndicator> subIndicators;
  final BarFeatureLookup featureLookup;
  final KlineViewport viewport;
  final PriceRange priceRange;
  final List<KlineBar> visible;
  final double mainH;
  final double volH;
  final double mainPlotTop;
  final bool crosshairEnabled;
  /// false=仅画十字线与价格标签，不画 K0/Kn 信息框
  final bool crosshairShowTooltip;
  final double? crosshairX;
  final double? crosshairY;
  final int? crosshairBarIdx;
  /// 轮盘「向后移动」松手留下的冻结起点竖线（bars 下标）；null=不画。
  final int? crosshairAnchorBarIdx;
  /// 截断机制开关：关则不画 Kn截断副图
  final bool truncationCheck;
  /// 构建中/未确认元素虚线开关：开=末组合并框虚线 + K0/K1/KN 构建中连线虚线；关=全部实线（不区分构建中）
  final bool showBuildingDash;
  /// 层级早生成动态单元：开=隐藏种子框/种子相虚线，K0 首确认前由预锚单元画构建中虚线
  final bool earlyDynamicUnit;

  /// 子窗口模式（层级分窗 / K线画板）：只影响首框并框口径，
  /// **不再**决定「只有一根 K 不画合并框」——那条已全模式统一。
  final bool subWindow;

  /// 画「移动区 / 绘制区」色块（K线画板专用）。
  final bool drawZones;

  /// 鼠标当前 X（用于高亮所在区域）；null = 不知道，按常态淡色。
  final double? hoverZoneX;

  /// 被选中的 K（绘制区锚点）；-1 = 无选中，不画色块。
  final int candleDrawAnchorIdx;
  /// 首分型前合并框口径：种子框=不合并 / 高高 / 低低（绘制与 tooltip 同源）。
  final PreFirstFractalMode preFirstFractalMode;
  /// 副图左上指标开关按钮实际高度（自 px 落点下方 2px 起算；动态测量防覆盖）
  final double subChipBarHeight;
  /// 与 asOfK1Bars 同构的默认 K0 策略（pending/purged）
  final String defaultK0Policy;
  /// 十字线 as-of 2 段连线截止 K（null=末态全量）
  final int? segAsOf;
  /// 步进当步下标：末根 K 影线在「未确认 / 已确认」之间切换。
  final int stepIdx;

  /// 分型判断会话事件日志（步进追加；绘制扫全部历史点）
  final Map<int, List<FractalJudgmentEvent>> judgmentHistoryByKn;
  /// 中枢判断会话历史
  final Map<int, List<ZsSignalEvent>> zsJudgmentHistoryByKn;
  /// 中枢确认会话历史
  final Map<int, List<ZsSignalEvent>> zsConfirmHistoryByKn;
  /// 一类买会话事件日志（对齐分型判断）
  final Map<int, List<Buy1Frame>> buy1HistoryByKn;
  /// 一类卖会话事件日志
  final Map<int, List<Sell1Frame>> sell1HistoryByKn;
  /// 二类买会话事件日志
  final Map<int, List<Buy2Frame>> buy2HistoryByKn;
  /// 二类卖会话事件日志
  final Map<int, List<Sell2Frame>> sell2HistoryByKn;
  /// 三类+买会话事件日志
  final Map<int, List<BuyNFrame>> buyNHistoryByKn;
  /// 三类+卖会话事件日志
  final Map<int, List<SellNFrame>> sellNHistoryByKn;
  /// BSP 在线对错会话
  final Map<int, List<BsVerdictFrame>> bsVerdictHistoryByKn;
  /// 错标叠加 X
  final bool overlayBsVerdictWrong;
  /// Kn相邻比例会话历史
  final Map<int, List<AdjacentRatioPoint>> adjacentRatioHistoryByKn;
  /// Kn步进节奏会话历史
  final Map<int, List<StepRhythmLinePoint>> stepRhythmHistoryByKn;
  /// Kn连线斜率会话历史
  final Map<int, List<LineSlopePoint>> lineSlopeHistoryByKn;
  /// 筹码分布配置
  final ChipConfig chipConfig;
  /// 笔数分布配置（主图左侧）
  final TickDistConfig tickDistConfig;
  /// 数学指标参数
  final MathIndicatorConfig mathIndicatorConfig;
  /// Math 会话冻结仓（有则读仓）
  final MathSeriesFreezeStore? mathFreezeStore;
  /// 背驰会话冻结仓（有则读仓）
  final DivergenceFreezeStore? diverFreezeStore;
  /// K0 筹码峰价序列（主图折线）
  final ChipPeakFreezeStore? chipPeakStore;
  /// chip 分支：仅显示筹码分布，关闭所有缠论渲染
  final bool chipOnlyMode;
  final List<BaiduLevelRow> baiduLevels;
  final List<MarginRow> marginRows;
  final List<BillboardRow> billboardRows;
  final List<BaiduSeriesRow> baiduSeries;
  final List<BaiduEventRow> baiduEvents;
  final List<EastmoneySeriesRow> eastmoneySeries;
  final List<EastmoneyEventRow> eastmoneyEvents;
  final List<TvRatingRow> tvRows;

  /// 策略买/卖：跟蜡烛同一套柱心，平移时一起走
  final List<SignalEvent> strategySignals;
  final List<Fill> strategyFills;
  final Map<String, int> strategyRoundBySignalId;
  final Set<String> highlightedStrategyIds;

  /// 视口快照：viewport 是可变对象，平移时同一份被改掉，不能跟共享 viewXMin 比
  final double _viewXMin;
  final double _viewXMax;
  final double _yZoom;
  final double _yShift;

  @override
  void paint(Canvas canvas, Size size) {
    final plotTop = mainPlotTop;
    final plotBottom = mainH - KlineViewport.padB;
    final plotH = math.max(1.0, plotBottom - plotTop);
    // 筹码右 / 笔数左：叠在主图两侧；蜡烛坐标系不变。
    // 右侧窗格：峰线（内列，贴主图）与直方图（外列，含价签槽）可并排同时画，
    // 共用同一价格纵轴；单开任一个时窗格宽仍按 paneWidth，与旧行为一致。
    final wantChipHistogram =
        mainIndicators.any((i) => i.kind == MainIndicatorKind.chipHistogram);
    final showChipPane =
        (chipConfig.enabled || wantChipHistogram) && bars.isNotEmpty;
    final showChipPeak = showChipPane && chipConfig.enabled;
    final showChipHist = showChipPane && wantChipHistogram;
    final showTickDist = tickDistConfig.enabled && bars.isNotEmpty;
    final chipCols = ChipPaneColumns.resolve(
      windowWidth: size.width,
      paneWidth: chipConfig.paneWidth,
      showPeak: showChipPeak,
      showHistogram: showChipHist,
    );
    final chipPaneW = chipCols.totalWidth;
    final tickPaneW =
        showTickDist ? math.max(24.0, tickDistConfig.paneWidth) : 0.0;
    final plotW = math.max(1.0, size.width - KlineViewport.padL - KlineViewport.padR);
    final span = math.max(viewport.xSpan, 1e-6);
    final slotW = plotW / span;
    final barW = _candleBodyW(slotW);
    final xAxisTop = contentBottom;
    final plotLeft = KlineViewport.padL + tickPaneW;
    final plotRight = math.max(plotLeft + 40, size.width - chipPaneW);

    if (layer == _ChartPaintLayer.crosshair) {
      if (crosshairEnabled && crosshairX != null && crosshairY != null) {
        _drawCrosshairAnchor(canvas, size, contentBottom, plotTop);
        _drawCrosshair(canvas, size, contentBottom, plotTop, priceRange);
      }
      return;
    }

    if (layer == _ChartPaintLayer.chip) {
      canvas.save();
      canvas.clipRect(
        Rect.fromLTWH(0, plotTop, size.width, math.max(1, mainH - plotTop)),
      );
      final cut = bars.isEmpty ? 0 : (segAsOf ?? bars.last.idx);
      final yOf = (double p) => priceRange.yOf(p, plotTop, plotH);
      final cutBar = bars.isEmpty
          ? null
          : (_barAtIndex(bars, cut) ?? bars.last);
      final activeChipPeak =
          mainIndicators.any((i) => i.kind.isChipPeak);
      if (showTickDist) {
        // 笔数分布：主图左侧；桶宽与筹码共用，价轴对齐
        final step = chipConfig.bucketStep;
        final profile = TickDistProfileCompute.compute(
          bars: bars,
          cutoffX: cut,
          bucketStep: step,
        );
        final marks = (tickDistConfig.peakLineEnabled &&
                cutBar != null &&
                activeChipPeak)
            ? _buildChipPeakMarksForActive(
                profile, cutBar.low, cutBar.high, cutBar.close)
            : null;
        ChipProfilePainter.draw(
          canvas: canvas,
          profile: profile,
          config: tickDistConfig.toChipConfig().copyWith(bucketStep: step),
          plotLeft: plotLeft,
          plotRight: plotRight,
          plotTop: plotTop,
          plotBottom: plotBottom,
          yOfPrice: yOf,
          highlightKn: 0,
          alignLeft: true,
          peakMarks: marks,
        );
      }
      if (showChipPane) {
        // 峰线与直方图同源同 cutoff：共用一份 profile，并排画在同一右侧窗格。
        final profile = ChipProfileCompute.compute(
          bars: chipBars ?? bars,
          cutoffX: cut,
          bucketStep: chipConfig.bucketStep,
          decayEnabled: chipConfig.decayEnabled,
          decayK: chipConfig.decayK,
        );
        if (showChipPeak) {
          ({double b, double s, double w})? hoverBar;
          if (crosshairEnabled &&
              crosshairBarIdx != null &&
              crosshairBarIdx! >= 0 &&
              crosshairBarIdx! < bars.length) {
            hoverBar = _singleBarChipSums(bars[crosshairBarIdx!]);
          }
          final marks = (chipConfig.peakLineEnabled &&
                  cutBar != null &&
                  activeChipPeak)
              ? _buildChipPeakMarksForActive(
                  profile, cutBar.low, cutBar.high, cutBar.close)
              : null;
          ChipProfilePainter.draw(
            canvas: canvas,
            profile: profile,
            config: chipConfig,
            plotLeft: plotLeft,
            plotRight: plotRight,
            paneWidth: chipCols.peakWidth,
            plotTop: plotTop,
            plotBottom: plotBottom,
            yOfPrice: yOf,
            highlightKn: 0,
            hoverBar: hoverBar,
            peakMarks: marks,
          );
        }
        if (showChipHist) {
          // 直方图列在外（双列时紧贴峰线右侧），右侧价签槽留给 _drawYLabels。
          _paintChipHistogramMain(
            canvas,
            profile: profile,
            close: cutBar?.close,
            paneLeft: plotRight + chipCols.peakWidth,
            paneWidth: chipCols.histogramWidth,
            plotTop: plotTop,
            plotBottom: plotBottom,
            yOf: yOf,
          );
        }
      }
      // 价签叠在筹码/笔数柱上面，允许互相挡住；始终画在主图右侧。
      _drawYLabels(canvas, size.width, plotTop, plotH, priceRange);
      canvas.restore();
      return;
    }

    // —— base：蜡烛 / 缠论 / 坐标轴（不含筹码与十字）——
    canvas.save();
    canvas.clipRect(
      Rect.fromLTWH(0, plotTop, size.width, math.max(1, mainH - plotTop)),
    );
    final chanDraw = !chipOnlyMode;
    // 方案B：K0 蜡烛/合并/连线 kn==0
    final showK0 = !chipOnlyMode
        ? mainIndicators.contains(const MainChartIndicator.kn(0))
        : true;
    if (showK0) {
      _drawCandleZones(
        canvas,
        size,
        plotTop,
        plotH,
        plotLeft,
        plotRight,
        slotW,
      );
      _drawCandles(canvas, size.width, plotTop, plotH, barW, slotW);
    }
    if (chanDraw && mainIndicators.isNotEmpty) {
      for (final ind in mainIndicators) {
        if (ind.kind == MainIndicatorKind.combine) {
          if (ind.kn == 0) {
            _drawKlineCombineOnMainChart(
                canvas, size.width, plotTop, plotH, barW, slotW);
          } else if (ind.kn == 1) {
            _drawK1CombineOnMainChart(
                canvas, size.width, plotTop, plotH, barW, slotW);
          } else {
            _drawLevelCombineOnMainChart(
                canvas, size.width, plotTop, plotH, barW, slotW, ind.kn);
          }
        } else if (ind.kind == MainIndicatorKind.kn) {
          if (ind.kn == 1) {
            // 子窗口（层级分窗 / K 线画板）：K1 蜡烛必须与合并框同源——
            // 合并框取「含构建中」的 level 0 虚拟单元，蜡烛也取同一份 view，
            // 否则会出现「框 2 个 vs 蜡烛 1 根」。单图保持原路径。
            if (subWindow) {
              final views = _levelUnitViewsForLevel(0);
              if (views.isNotEmpty) {
                _drawLevelUnitCandles(
                  canvas,
                  size.width,
                  plotTop,
                  plotH,
                  barW,
                  slotW,
                  views,
                  displayKn: 1,
                  faint: true,
                );
              } else {
                // 该层还没有 bundle / 单元：退回 K1 bar view，别把蜡烛整层画没
                _drawK1Candles(
                    canvas, size.width, plotTop, plotH, barW, slotW, faint: true);
              }
            } else {
              // 单图同样走首分型前统一取轨（全层同构 · 2026-11-26）：适用时不画引擎 K1。
              final asOfU = segAsOf ?? (bars.isEmpty ? -1 : bars.last.idx);
              final pre = _preFirstUnits(1, asOfU, _engineUnitsForLevel(0));
              if (pre == null) {
                _drawK1Candles(
                    canvas, size.width, plotTop, plotH, barW, slotW, faint: true);
              } else if (pre.isNotEmpty) {
                _drawLevelUnitCandles(
                  canvas,
                  size.width,
                  plotTop,
                  plotH,
                  barW,
                  slotW,
                  _displayTrack.levelUnitViewsFromVirtualK1Bars(
                    pre,
                    frozenIdx: _displayTrack.confirmedUnitIdx(pre, asOfU),
                  ),
                  displayKn: 1,
                  faint: true,
                );
              }
            }
          } else if (ind.kn >= 2) {
            _drawLevelUnitCandlesOnMainChart(
                canvas, size.width, plotTop, plotH, barW, slotW, ind.kn);
          }
        } else if (ind.kind == MainIndicatorKind.line) {
          if (ind.kn == 0) {
            _drawK0Lines(canvas, size.width, plotTop, plotH, slotW);
          } else {
            _drawK1LinesForLevel(
                canvas, size.width, plotTop, plotH, slotW, ind.kn);
          }
        } else if (ind.kind == MainIndicatorKind.zs) {
          _drawZSOnMainChart(
            canvas,
            size.width,
            plotTop,
            plotH,
            barW,
            slotW,
            ind.kn,
          );
        } else if (ind.kind == MainIndicatorKind.fxTripleParallel) {
          _drawFxTripleParallel(
            canvas,
            size.width,
            plotTop,
            plotH,
            slotW,
            ind.kn,
          );
        } else if (ind.kind == MainIndicatorKind.fxQuadPair) {
          _drawFxQuadPair(
            canvas,
            size.width,
            plotTop,
            plotH,
            slotW,
            ind.kn,
          );
        } else if (ind.kind == MainIndicatorKind.fxChordTranslated) {
          _drawFxChordTranslated(
            canvas,
            size.width,
            plotTop,
            plotH,
            slotW,
            ind.kn,
          );
        } else if (ind.kind == MainIndicatorKind.wnmrSegment) {
          _drawWnmrSegment(
            canvas,
            size.width,
            plotTop,
            plotH,
            slotW,
            ind.kn,
          );
        } else if (ind.kind == MainIndicatorKind.trendLine) {
          _drawTrendLine(
            canvas,
            size.width,
            plotTop,
            plotH,
            slotW,
            ind.kn,
          );
        } else if (ind.kind == MainIndicatorKind.fxBottomSnug) {
          _drawFxBottomSnug(
            canvas,
            size.width,
            plotTop,
            plotH,
            slotW,
            ind.kn,
          );
        } else if (ind.kind == MainIndicatorKind.fxTopSnug) {
          _drawFxTopSnug(
            canvas,
            size.width,
            plotTop,
            plotH,
            slotW,
            ind.kn,
          );
        } else if (ind.kind == MainIndicatorKind.meanLine) {
          _drawMeanLine(
            canvas,
            size.width,
            plotTop,
            plotH,
            slotW,
            ind.kn,
          );
        } else if (ind.kind == MainIndicatorKind.costMa) {
          _drawCostMa(canvas, size.width, plotTop, plotH, slotW);
        } else if (ind.kind == MainIndicatorKind.trendChannel) {
          _drawTrendChannel(
            canvas,
            size.width,
            plotTop,
            plotH,
            slotW,
            ind.kn,
          );
        } else if (ind.kind == MainIndicatorKind.boll) {
          _drawBoll(
            canvas,
            size.width,
            plotTop,
            plotH,
            slotW,
            ind.kn,
          );
        } else if (ind.kind == MainIndicatorKind.donchian) {
          _drawDonchian(
            canvas,
            size.width,
            plotTop,
            plotH,
            slotW,
            ind.kn,
          );
        } else if (ind.kind == MainIndicatorKind.regressionChannel) {
          _drawRegressionChannel(
            canvas,
            size.width,
            plotTop,
            plotH,
            slotW,
            ind.kn,
          );
        } else if (ind.kind == MainIndicatorKind.demark) {
          _drawDemarkMain(
            canvas,
            size.width,
            plotTop,
            plotH,
            slotW,
            ind.kn,
          );
        } else if (ind.kind == MainIndicatorKind.stepRhythm) {
          _drawStepRhythmMain(
            canvas,
            size.width,
            plotTop,
            plotH,
            slotW,
            ind.kn,
          );
        } else if (ind.kind.isChipPeak) {
          _drawChipPeakLines(
            canvas,
            size.width,
            plotTop,
            plotH,
            slotW,
            ind,
          );
        }
      }
      // 爬虫主图四类标记（百度价位 / 龙虎榜 / 目标价 / 技术事件）：
      // 一次算完 + 共享每根 K 的槽位列布局（同根多类互不重叠），
      // 日期表/步进位走 painter 缓存，不再每类各建一遍。
      _drawCrawlerMainMarkers(
          canvas, size.width, plotTop, plotH, slotW, mainIndicators);
    }
    if (chanDraw && strategySignals.isNotEmpty) {
      // 策略买/卖与蜡烛同一套柱心，平移时跟 K 线走（不再单独一层 overlay）
      paintStrategyMarkersOnChart(
        canvas: canvas,
        signals: strategySignals,
        bars: bars,
        barCenterX: (x) => _barCenterX(x, size.width, slotW),
        priceRange: priceRange,
        plotTop: plotTop,
        plotH: plotH,
        asOf: segAsOf,
        isTickPeriod: period == 'tick',
        fills: strategyFills,
        roundBySignalId: strategyRoundBySignalId,
        highlightedIds: highlightedStrategyIds,
      );
    }
    canvas.restore();

    if (chanDraw && subIndicators.isNotEmpty) {
      canvas.save();
      canvas.clipRect(Rect.fromLTWH(0, mainH, size.width, math.max(1, volH)));
      _drawSubCharts(canvas, size.width, mainH, barW, slotW);
      canvas.restore();
    }

    _drawXAxis(canvas, size.width, xAxisTop);
  }

  double get contentBottom => mainH + volH - KlineViewport.xAxisH;

  /// 主图蜡烛实体宽：与绘制/命中/聚焦共用 `candleBodyWidth`（含 20px 封顶）。
  /// 少根 K 时不让实体占满画板，否则右侧空白全被判为「抓 K 本体」，
  /// 用户就只能在最右边画新 K（2026-11-16 用户反馈）。
  double _candleBodyW(double slotW) => candleBodyWidth(slotW);

  /// Kn（K1 及以上）实体最小高：一段退化成「四价全等」时只有 1px，
  /// 会被当成没画出来。K1 / Kn 同一条；K0 原始 K 不走这里（保持真实价差）。
  static const double _minKnBodyPx = 3.0;

  /// Kn 蜡烛实体矩形：实体不足 [_minKnBodyPx] 时以中轴为心撑到最小高；
  /// 影线端另用 [Rect.top] / [Rect.bottom] 兜住，不会比实体短。
  Rect _knCandleBodyRect(
    double left,
    double spanW,
    double yOpen,
    double yClose,
  ) {
    var top = math.min(yOpen, yClose);
    var bottom = math.max(yOpen, yClose);
    if (bottom - top < _minKnBodyPx) {
      final mid = (top + bottom) / 2;
      top = mid - _minKnBodyPx / 2;
      bottom = mid + _minKnBodyPx / 2;
    }
    return Rect.fromLTWH(left, top, spanW, bottom - top);
  }


  /// 合并线框横向：以 x1/x2 对应 K 线中轴为起止基准（非实体左右边）。
  (double left, double right) _combineFrameHSpan(
    int x1,
    int x2,
    double w,
    double slotW,
    double barW,
  ) {
    final cx1 = _barCenterX(x1, w, slotW);
    final cx2 = _barCenterX(x2, w, slotW);
    var left = math.min(cx1, cx2);
    var right = math.max(cx1, cx2);
    if (right - left < barW) {
      final mid = (left + right) / 2;
      left = mid - barW / 2;
      right = mid + barW / 2;
    }
    return (left, right);
  }

  /// 线框横向：合并 K 中轴口径 + K1合并框半侧锚定（与K1 bar [_k1BarHSpan] 同逻辑）。
  (double left, double right) _combineFrameSpan(
    KlineCombineFrame f,
    double w,
    double slotW,
    double barW,
  ) {
    var (left, right) = _combineFrameHSpan(f.x1, f.x2, w, slotW, barW);
    if (f.endAtLeftHalf) {
      final junctionRight = _barCenterX(f.x2, w, slotW);
      right = math.min(right, junctionRight);
    }
    if (f.startAtRightHalf) {
      final junctionLeft = _barCenterX(f.x1, w, slotW);
      left = math.max(left, junctionLeft);
    }
    if (f.endAtLeftHalf || f.startAtRightHalf) {
      if (right - left < 2.0) {
        final mid = (left + right) / 2;
        left = mid - 1.0;
        right = mid + 1.0;
      }
    }
    return (left, right);
  }

  /// K1 bar 横向：衔接 K 左/右半侧锚定，避免相邻K0连线在中轴处留空。
  (double left, double right) _k1BarHSpan(
    K1BarView v,
    double w,
    double slotW,
    double barW,
  ) {
    var (left, right) = _combineFrameHSpan(v.viewX1, v.viewX2, w, slotW, barW);
    if (v.endAtLeftHalf) {
      final junctionRight = _barCenterX(v.viewX2, w, slotW);
      right = math.min(right, junctionRight);
    }
    if (v.startAtRightHalf) {
      final junctionLeft = _barCenterX(v.viewX1, w, slotW);
      left = math.max(left, junctionLeft);
    }
    if (right - left < 2.0) {
      final mid = (left + right) / 2;
      left = mid - 1.0;
      right = mid + 1.0;
    }
    return (left, right);
  }

  // 合并框横向：**只用框自身 x1/x2 + 半侧标志**（[_combineFrameSpan]），
  // K0 / K1 / Kn 同一条，不做层级特例。
  //
  // 旧实现按 `count` 反查 k1BarViews（`viewX1 == f.x1`）：框起始与某个零宽单元
  // 同起点时会取错跨度，框被压成 `barW/2` 宽的竖条（2026-11-18 修复）。

  double _barCenterX(int barIdx, double w, double slotW) =>
      viewport.indexToX(barIdx.toDouble(), w) + slotW / 2;

  // 主/副图不再绘制网格横线与右侧封口竖线（价格标签仍保留）

  /// K1 bar（展示层 view 区间）：横向 [_k1BarHSpan]，与K1合并框 [_combineFrameSpan] 同口径。
  void _drawK1Candles(
    Canvas canvas,
    double w,
    double plotTop,
    double plotH,
    double barW,
    double slotW, {
    bool faint = false,
  }) {
    if (k1BarViews.isEmpty) return;

    // 动态 K（构建中 / 未确认）**一律虚线外框**：这是用户明确要的标记，
    // 不能因为「该层只有一根」就改实线。单根时只由合并框那一侧负责不画跨根框。
    // faint：主图K1合并底层，低不透明度以免压住 1 分钟 K
    final upBody = faint ? AppPalette.rgb(0x38E53935) : AppPalette.rgb(0x88E53935);
    final dnBody = faint ? AppPalette.rgb(0x3826A69A) : AppPalette.rgb(0x8826A69A);
    // 外框用实色，和 K 线合并框一样能看清虚实。填充可以淡。
    final upFrame = AppPalette.rgb(0xFFE53935);
    final dnFrame = AppPalette.rgb(0xFF26A69A);
    // 循环外复用 Paint，避免每根 K 线都 new 好几个对象制造 GC 压力。
    final bodyFillPaint = Paint();
    final wickPaint = Paint()..style = PaintingStyle.fill;
    final framePaint = Paint();

    for (final v in k1BarViews) {
      if (v.viewX2 < viewport.viewXMin - 1 || v.viewX1 > viewport.viewXMax + 1) {
        continue;
      }

      final (left, right) = _k1BarHSpan(v, w, slotW, barW);
      final cx = (left + right) / 2;
      final spanW = math.max(2.0, right - left);
      final isUp = v.isUp;

      final yH = priceRange.yOf(v.high, plotTop, plotH);
      final yL = priceRange.yOf(v.low, plotTop, plotH);
      final yO = priceRange.yOf(v.open, plotTop, plotH);
      final yC = priceRange.yOf(v.close, plotTop, plotH);
      final rect = _knCandleBodyRect(left, spanW, yO, yC);
      // 四价全等（一段=一根 K）时影线与实体等高，兜一下避免影线倒挂
      final yWickHigh = math.min(yH, rect.top);
      final yWickLow = math.max(yL, rect.bottom);
      final building = _unitBarIsBuilding(
        confirmX: v.confirmX,
        viewX2: v.viewX2,
        barIdx: v.idx,
        barX1: v.bar.x1,
        barX2: v.bar.x2,
        unitLevelForActive: 0,
      );
      final wickDash = ChartLevelLineStyle.forDisplayKn(1).buildingDashPattern;
      final frameDashed = building && showBuildingDash;
      // 正在走的这根：影线虚线外框居中，宽度约为柱体四成。确认后的影线仍是实线。
      if (frameDashed) {
        _strokeWickDashFrame(
          canvas,
          cx: cx,
          bodyWidth: spanW,
          widthMult: _wickWidthMultForConfirmStep(confirmX: v.confirmX, barIdx: v.viewX2),
          yHigh: yWickHigh,
          yLow: yWickLow,
          bodyTop: rect.top,
          bodyBottom: rect.bottom,
          color: isUp ? upFrame : dnFrame,
          fillColor: isUp ? upBody : dnBody,
          dashPattern: wickDash,
        );
      } else {
        _drawCandleWick(
          canvas,
          cx: cx,
          yHigh: yWickHigh,
          yLow: yWickLow,
          bodyTop: rect.top,
          bodyBottom: rect.bottom,
          bodyWidth: spanW,
          color: isUp ? upBody : dnBody,
          widthMult: _wickWidthMultForConfirmStep(confirmX: v.confirmX, barIdx: v.viewX2),
          reuse: wickPaint,
        );
      }
      canvas.drawRect(
        _candleBodyFillRect(rect, dashed: frameDashed),
        bodyFillPaint..color = isUp ? upBody : dnBody,
      );
      _strokeUnitBarFrame(
        canvas,
        rect,
        color: isUp ? upFrame : dnFrame,
        dashed: frameDashed,
        dashPattern: wickDash,
        reuse: framePaint,
      );
    }
  }

  /// 连线端点归属检查：两个 x 坐标是否落在同一个合并框内（含首分型前并框口径）。
  bool _lineEndpointsInSameCombineFrame(int x1, int x2, int displayKn) {
    final frames = _displayCombineFrames(displayKn);
    // 相邻合并框共享边界 bar（左框 x2 == 右框 x1），端点可能同时命中两框。
    // 只有两端点命中的框集合完全相同（即都严格落在同一框内部）才算同框；
    // 任一端点落在共享边界上（集合大小为 2）视为可分离，不误杀跨框连线。
    final hits1 = _combineFrameHitsAt(frames, x1);
    final hits2 = _combineFrameHitsAt(frames, x2);
    if (hits1.isEmpty) return false;
    if (hits1.length != hits2.length) return false;
    for (final i in hits1) {
      if (!hits2.contains(i)) return false;
    }
    return true;
  }

  void _drawK0Lines(
    Canvas canvas,
    double w,
    double plotTop,
    double plotH,
    double slotW,
  ) {
    // 全模式、全层同构：该层视觉上只有 1 个合并框时不画连线（含构建中虚线 / 种子线）。
    // 连线的两端是分型，分型至少要有两个合并框才成立，单框画出去的那条是凭空指路。
    if (_displayCombineFrames(0).length <= 1) return;

    // 层级早生成开启时，首确认前也要用预锚动态单元画构建中虚线；
    // 种子线已由 _drawSeedPhaseLines 隐藏，因此只剩这一条。
    if (!earlyDynamicUnit && k0Lines.isEmpty && k0ConfirmSignals.isEmpty) return;

    // 十字线 as-of：只展示已确认且 <= asOf 的 K0连线，与 K1 逐K当下冻结口径对齐
    final asOf = segAsOf;
    final segs = (asOf == null)
        ? k0Lines
        : k0Lines.where((s) => s.endConfirmX <= asOf).toList();

    final paint = Paint()
      ..strokeWidth = 1.6
      ..style = PaintingStyle.stroke;

    for (final seg in segs) {
      final xMin = [
        seg.beginFractalX1,
        seg.beginFractalX2,
        seg.endFractalX1,
        seg.endFractalX2,
      ].reduce(math.min);
      final xMax = [
        seg.beginFractalX1,
        seg.beginFractalX2,
        seg.endFractalX1,
        seg.endFractalX2,
      ].reduce(math.max);
      if (xMax < viewport.viewXMin - 1 || xMin > viewport.viewXMax + 1) {
        continue;
      }
      // 基础生成单元内只有单个合并框时，连线的两个端点不得同时落在同一个合并框内
      // （单个合并框内最多只允许一个端点，另一端点必须落在其他合并框里）
      // 检查两端所在合并框：用分型框 x1 作为端点 x 坐标
      final beginX1 = seg.beginFractalX1;
      final endX1 = seg.endFractalX1;
      if (_lineEndpointsInSameCombineFrame(beginX1, endX1, 0)) {
        continue; // 两端同框，禁止画这条线
      }
      final (beginX, beginPrice) =
          _k0LineEndpoint(seg, isBegin: true, w: w, slotW: slotW);
      final (endX, endPrice) =
          _k0LineEndpoint(seg, isBegin: false, w: w, slotW: slotW);
      final y1 = priceRange.yOf(beginPrice, plotTop, plotH);
      final y2 = priceRange.yOf(endPrice, plotTop, plotH);
      paint.color = seg.isBootstrap
          ? ChartLineColors.bi.withValues(alpha: 0.55)
          : ChartLineColors.bi;
      canvas.drawLine(Offset(beginX, y1), Offset(endX, y2), paint);
    }

    // 二元素未盖章阶段：构建中虚线让位给首连线逻辑（2026-11-24 口径）。
    if (!_preFirstTwoElementPending(0)) {
      _drawBuildingK0Line(canvas, w, plotTop, plotH, slotW);
    }
    // 方案B：种子框首段 structure level==0
    _drawSeedPhaseLines(canvas, w, plotTop, plotH, slotW, level: 0, style: null);
    // 首分型前二元素章预告线（独立通道，不受正式连线三条禁令限制）
    _drawPreFirstFractalTipLines(canvas, w, plotTop, plotH, slotW, displayKn: 0);
  }

  /// 首分型前「二元素未盖章」阶段判定（2026-11-24 口径，全层同构）：
  /// earlyDynamicUnit 开启档 + 该层首框未盖两元素章 + 仍处首分型前。
  /// K0 帧不带 beforeFirstStandardFx 标记，按 displayKn==0 放行。
  /// 此阶段构建中虚线让位给首连线逻辑（见 AGENTS「首连线 / 构建中虚线分段口径」）。
  bool _preFirstTwoElementPending(int displayKn) {
    if (!earlyDynamicUnit) return false;
    final frames = _displayCombineFrames(displayKn);
    if (frames.isEmpty) return false;
    final f = frames.first;
    if (f.fx == 'TOP' || f.fx == 'BOTTOM') return false;
    if (displayKn == 0) {
      // K0 帧不带 beforeFirstStandardFx：要求全帧未盖章才算前段，
      // 避免首框比较不出方向但后续已有正式分型时误压构建中虚线。
      return frames.every((x) => x.fx != 'TOP' && x.fx != 'BOTTOM');
    }
    return f.beforeFirstStandardFx;
  }

  /// 展示轨首框已盖二元素章（TOP/BOTTOM）但仍处首分型前（2026-11-25 口径，全层同构）。
  ///
  /// 此阶段构建中连线极点只取展示轨重放事件（与合并框同源），不混入引擎确认 /
  /// 累积判定历史；展示轨首分型正式成立（beforeFirstStandardFx=false）后恢复原口径。
  /// K0 帧不带 beforeFirstStandardFx，且框与线同为原始 K，不走本分支。
  bool _displayPreFirstPairStamped(int displayKn) {
    if (!earlyDynamicUnit || displayKn <= 0) return false;
    final frames = _displayCombineFrames(displayKn);
    if (frames.isEmpty) return false;
    final f = frames.first;
    if (f.fx != 'TOP' && f.fx != 'BOTTOM') return false;
    return f.beforeFirstStandardFx;
  }

  /// 二元素比较定方向（首连线逻辑前置）：中组高低同高于右组→顶，
  /// 同低于右组→底，比较不出方向返回 null（不画线）。
  bool? _tipPairDirection(KlineCombineFrame first, KlineCombineFrame second) {
    if (first.high > second.high && first.low > second.low) return true;
    if (first.high < second.high && first.low < second.low) return false;
    return null;
  }

  /// 二元素分型盖章前的第一根连线：连接当前两个元素各自的极点。
  /// 二元素盖章后由既有构建中虚线逻辑接管，本函数退出（2026-11-24 口径）。
  void _drawPreFirstFractalTipLines(
    Canvas canvas,
    double w,
    double plotTop,
    double plotH,
    double slotW, {
    required int displayKn,
    _LevelLineGate? gate,
  }) {
    if (!earlyDynamicUnit) return;
    if (!_preFirstTwoElementPending(displayKn)) return;
    final frames = _displayCombineFrames(displayKn);
    if (frames.length < 2) return;
    final first = frames.first;
    final second = frames[1];
    if (first.x2 <= first.x1 || second.x2 <= second.x1) return;
    final top = _tipPairDirection(first, second);
    if (top == null) return;
    if (bars.isEmpty) return;
    final beginIdx = _poleBarInSpan(first.x1, first.x2, useHigh: top);
    final endIdx = _poleBarInSpan(second.x1, second.x2, useHigh: !top);
    if (beginIdx < 0 || endIdx < 0) return;
    if (gate != null && !gate.acceptBuilding(beginIdx, endIdx)) return;
    final beginPrice = top ? first.high : first.low;
    final endPrice = top ? second.low : second.high;

    // 视口是 K 线序号，不是屏幕像素。拿像素和序号比会把整条线判到画面外。
    final geomMin = math.min(beginIdx, endIdx);
    final geomMax = math.max(beginIdx, endIdx);
    if (geomMax < viewport.viewXMin - 1 || geomMin > viewport.viewXMax + 1) {
      return;
    }
    final x1 = _barCenterX(beginIdx, w, slotW);
    final x2 = _barCenterX(endIdx, w, slotW);
    final y1 = priceRange.yOf(beginPrice, plotTop, plotH);
    final y2 = priceRange.yOf(endPrice, plotTop, plotH);
    final style = ChartLevelLineStyle.forDisplayKn(displayKn);
    final paint = Paint()
      ..color = style.color.withValues(alpha: 0.55)
      ..strokeWidth = 1.2
      ..style = PaintingStyle.stroke;
    _drawDashedLine(canvas, Offset(x1, y1), Offset(x2, y2), paint);
  }

  /// 取 as-of 当下该层种子框快照（逐K冻结，与 tooltip/ML 同源）
  LevelSnap? _asOfSeedSnap(int level) {
    if (barFeatures.isEmpty || bars.isEmpty) return null;
    final asOf = segAsOf ?? bars.last.idx;
    if (asOf < 0) return null;
    final idx = asOf.clamp(0, barFeatures.length - 1);
    final feat = barFeatures[idx];
    // 方案B：只按 lv.level 匹配，允许 level==0
    for (final s in feat.levels) {
      if (s.level == level) return s;
    }
    return null;
  }

  double _polePriceAt(int x, {required bool useHigh}) {
    if (x < 0 || x >= bars.length) return 0;
    return useHigh ? bars[x].high : bars[x].low;
  }

  /// 一段 K 里的极点落在哪一根。同价取先出现的那根。
  int _poleBarInSpan(int x1, int x2, {required bool useHigh}) {
    if (bars.isEmpty) return -1;
    final a = x1 < 0 ? 0 : x1;
    var b = x2;
    if (b >= bars.length) b = bars.length - 1;
    if (a > b || a >= bars.length) return -1;
    var best = a;
    var price = useHigh ? bars[a].high : bars[a].low;
    for (var i = a + 1; i <= b; i++) {
      final p = useHigh ? bars[i].high : bars[i].low;
      final better = useHigh ? p > price : p < price;
      if (better) {
        price = p;
        best = i;
      }
    }
    return best;
  }

  /// 展示轨合并框重放发射的分型判断事件（displayKn → 事件列表）。
  ///
  /// 与画框完全同单元源（动态链/开口跨度），覆盖 judgmentHistoryByKn 收集器
  /// （bundle 原始单元重放）看不到的截断盖章与动态链分型——顶点只增不减的
  /// 连线极点来源之一。随本 painter 实例生命周期存在，天然不含未来数据。
  final Map<int, List<FractalJudgmentEvent>> _displayJudgmentEvents = {};

  /// 展示轨与承载单元统一走公共计算入口（步骤 A：行为零变化抽取）。
  late final DisplayTrackComputer _displayTrack = DisplayTrackComputer(
    bars: bars,
    levels: levels,
    barFeatures: barFeatures,
    combineFrames: combineFrames,
    k1CombineFrames: k1CombineFrames,
    segAsOf: segAsOf,
    subWindow: subWindow,
    earlyDynamicUnit: earlyDynamicUnit,
    preFirstFractalMode: preFirstFractalMode,
    truncationCheck: truncationCheck,
    displayJudgmentEvents: _displayJudgmentEvents,
  );

  /// 顶点只增不减的极点来源：累积判定历史 ∪ 展示轨重放事件。
  ///
  /// - 历史非空：并集（历史保过去顶点、展示重放补当步新章如截断）；
  /// - 历史为空：展示重放优先（与画框同源，比 collect 兜底更稳），再退回当步重放。
  List<FractalJudgmentEvent> _poleJudgmentEvents(
    int displayKn, {
    required List<FractalJudgmentEvent> Function() liveFallback,
  }) {
    final hist =
        judgmentHistoryByKn[displayKn] ?? const <FractalJudgmentEvent>[];
    final disp =
        _displayJudgmentEvents[displayKn] ?? const <FractalJudgmentEvent>[];
    if (hist.isEmpty) return disp.isNotEmpty ? disp : liveFallback();
    if (disp.isEmpty) return hist;
    final seen = <String>{};
    final out = <FractalJudgmentEvent>[];
    for (final j in [...hist, ...disp]) {
      final k =
          '${j.x}|${j.fx}|${j.truncated ? 1 : 0}|${j.fractalX1}|${j.fractalX2}|${j.rightX1}|${j.rightX2}';
      if (seen.add(k)) out.add(j);
    }
    return out;
  }

  /// 窗口 Kn 的蜡烛单元（结构层 kn-1），供连线/闸门按「承载单元」取盖章框极点用。
  /// K0 没有本层单元，返回空。统一委托给展示轨公共入口。
  List<K1Bar> _poleUnitsOfLevel(int displayKn) =>
      _displayTrack.poleUnitsOfLevel(displayKn);

  /// 首分型前各层统一取轨入口（委托公共展示轨）。
  List<K1Bar>? _preFirstUnits(int kn, int asOfX, List<K1Bar> engineUnits) =>
      _displayTrack.preFirstUnits(kn, asOfX, engineUnits);

  /// 某结构层的引擎单元（与 [_levelUnitViewsForLevel] 同取法，不含首分型前改写）。
  List<K1Bar> _engineUnitsForLevel(int unitLevel) {
    final asOf = segAsOf;
    if (asOf != null) {
      return asOfLevelVirtualK1Bars(
        levels: levels,
        barFeatures: barFeatures,
        level: unitLevel,
        asOf: asOf,
        includeBuilding: true,
      );
    }
    for (final b in levels) {
      if (b.level == unitLevel) return levelBundleVirtualK1Bars(b);
    }
    return const [];
  }

  /// 取 displayKn 层**实际画出来**的合并框列表（全模式、全层同构）。
  /// 统一委托给展示轨公共入口 [DisplayTrackComputer.displayFrames]。
  List<KlineCombineFrame> _displayCombineFrames(int displayKn) =>
      _displayTrack.displayFrames(displayKn);

  /// 展示轨是否覆盖到本层结构段的末极点。
  ///
  /// 展示框由上一层单元合并而来；框的末沿落在末极点之前即判「轨不完整」
  /// （历史：动态链整链替换只到首链末端，002003 1m 的 K2 末框止于 K0 idx=820，
  /// 而结构段已到 2258）。此时连线不得按「框数 ≤1」早退，也不得拿框过滤段，
  /// 否则整层连线静默消失或跨段拉长线。
  bool _displayTrackCoversSegments(
    int kn,
    int tailIdx,
    List<KlineCombineFrame> frames,
  ) {
    final cache = renderCache;
    final cacheKey = (levels, kn, tailIdx, segAsOf);
    if (cache != null) {
      final hit = cache.trackCovers[kn];
      if (hit != null && hit.key == cacheKey) return hit.covers;
    }
    final segs = _asOfSegmentsFor(kn, tailIdx);
    if (segs.isEmpty) {
      cache?.trackCovers[kn] = (key: cacheKey, covers: true);
      return true;
    }
    var maxPole = -1;
    for (final s in segs) {
      if (s.beginPoleX > maxPole) maxPole = s.beginPoleX;
      if (s.endPoleX > maxPole) maxPole = s.endPoleX;
    }
    if (maxPole < 0) {
      cache?.trackCovers[kn] = (key: cacheKey, covers: true);
      return true;
    }
    if (frames.isEmpty) {
      cache?.trackCovers[kn] = (key: cacheKey, covers: false);
      return false;
    }
    var maxX2 = frames.first.x2;
    for (final f in frames) {
      if (f.x2 > maxX2) maxX2 = f.x2;
    }
    final covers = maxX2 >= maxPole;
    cache?.trackCovers[kn] = (key: cacheKey, covers: covers);
    return covers;
  }

  /// as-of 结构段按 (levels, level, asOf) 缓存在 State：
  /// 纯平移/缩放不重复重建整棵段列表；数据或 asOf 变则自动失效。
  List<LevelSegmentN> _asOfSegmentsFor(int level, int asOf) {
    final cache = renderCache;
    if (cache == null) {
      return asOfLevelSegments(levels: levels, level: level, asOf: asOf);
    }
    final key = (levels, level, asOf);
    final hit = cache.asOfSegments[level];
    if (hit != null && hit.key == key) return hit.segs;
    final segs = asOfLevelSegments(levels: levels, level: level, asOf: asOf);
    cache.asOfSegments[level] = (key: key, segs: segs);
    return segs;
  }

  /// 种子框画线全层同构入口：UNKNOWN→开口虚线；JUDGE/CONFIRM→ABC（互斥）。
  void _drawSeedPhaseLines(
    Canvas canvas,
    double w,
    double plotTop,
    double plotH,
    double slotW, {
    required int level,
    required ChartLevelLineStyle? style,
  }) {
    if (!seedPhaseVisible(earlyDynamicUnit: earlyDynamicUnit)) return;
    _drawSeedUnknownOpenTip(
      canvas,
      w,
      plotTop,
      plotH,
      slotW,
      level: level,
      style: style,
    );
    _drawSeedAbcLines(
      canvas,
      w,
      plotTop,
      plotH,
      slotW,
      level: level,
      style: style,
    );
  }

  /// 种子 UNKNOWN 开口虚线（方案2·D2·S-b，全层同构）：有 group1 才画。
  void _drawSeedUnknownOpenTip(
    Canvas canvas,
    double w,
    double plotTop,
    double plotH,
    double slotW, {
    required int level,
    required ChartLevelLineStyle? style,
  }) {
    // 首分型前合并框内不画开口虚线。第一根连线等二元素分型，改走预告线。
    if (earlyDynamicUnit) return;
    final snap = _asOfSeedSnap(level);
    if (snap == null) return;
    final asOf = segAsOf ?? (bars.isEmpty ? -1 : bars.last.idx);
    final line = computeSeedUnknownOpenTip(
      bars: bars,
      asOf: asOf,
      seedBoxX1: snap.seedBoxX1,
      seedBoxX2: snap.seedBoxX2,
      seedBoxHigh: snap.seedBoxHigh,
      seedBoxLow: snap.seedBoxLow,
      seedLeaveDir: snap.seedLeaveDir,
      firstFxState: snap.firstFxState,
      seedConfirmed: snap.seedConfirmed,
    );
    if (line == null) return;
    _paintDisplayBuildingLines(
      canvas,
      w,
      plotTop,
      plotH,
      slotW,
      lines: [line],
      style: style,
      displayKn: level,
    );
  }

  /// 种子框画线：JUDGE→两线虚；CONFIRM→A→B 由冻结段承担，仅画 B→C 虚线
  void _drawSeedAbcLines(
    Canvas canvas,
    double w,
    double plotTop,
    double plotH,
    double slotW, {
    required int level,
    required ChartLevelLineStyle? style,
  }) {
    final snap = _asOfSeedSnap(level);
    if (snap == null) return;
    final state = snap.firstFxState;
    if (state != 'JUDGE' && state != 'CONFIRM') return;
    if (snap.drawAX < 0 || snap.drawBX < 0) return;
    if (snap.seedFx != 'TOP' && snap.seedFx != 'BOTTOM') return;

    final seedTop = snap.seedFx == 'TOP';
    final aPrice = _polePriceAt(snap.drawAX, useHigh: seedTop);
    final bPrice = _polePriceAt(snap.drawBX, useHigh: !seedTop);

    void paintSeg(int x0, double p0, int x1, double p1, {required bool dashed}) {
      final geomMin = math.min(x0, x1);
      final geomMax = math.max(x0, x1);
      if (geomMax < viewport.viewXMin - 1 || geomMin > viewport.viewXMax + 1) {
        return;
      }
      // 基础生成单元内只有单个合并框时，连线两端不得同时落在同一个合并框内。
      if (_lineEndpointsInSameCombineFrame(x0, x1, level)) return;
      final a = Offset(
        _barCenterX(x0, w, slotW),
        priceRange.yOf(p0, plotTop, plotH),
      );
      final b = Offset(
        _barCenterX(x1, w, slotW),
        priceRange.yOf(p1, plotTop, plotH),
      );
      if (style != null) {
        final paint = Paint()
          ..color = style.color
          ..strokeWidth = dashed ? style.buildingStrokeWidth : style.strokeWidth
          ..style = PaintingStyle.stroke;
        _drawStyledSegmentLine(
          canvas,
          a,
          b,
          paint,
          style,
          building: dashed && showBuildingDash,
        );
      } else {
        final paint = Paint()
          ..color = ChartLineColors.bi.withValues(alpha: dashed ? 0.55 : 1.0)
          ..strokeWidth = dashed ? 1.4 : 1.6
          ..style = PaintingStyle.stroke;
        if (dashed && showBuildingDash) {
          _drawDashedLine(canvas, a, b, paint);
        } else {
          canvas.drawLine(a, b, paint);
        }
      }
    }

    if (state == 'JUDGE') {
      paintSeg(snap.drawAX, aPrice, snap.drawBX, bPrice, dashed: true);
      if (snap.drawCX >= 0) {
        final cPrice = _polePriceAt(snap.drawCX, useHigh: seedTop);
        paintSeg(snap.drawBX, bPrice, snap.drawCX, cPrice, dashed: true);
      }
    } else {
      // CONFIRM：A→B 实线由已冻结 LevelSegment 绘制；此处只补 B→C 虚线
      if (snap.drawCX >= 0) {
        final cPrice = _polePriceAt(snap.drawCX, useHigh: seedTop);
        paintSeg(snap.drawBX, bPrice, snap.drawCX, cPrice, dashed: true);
      }
    }
  }

  /// 种子合并框叠加（确认前可虚线，确认后实线；色=同层合并色）
  void _drawSeedBoxOverlay(
    Canvas canvas,
    double w,
    double plotTop,
    double plotH,
    double barW,
    double slotW, {
    required int level,
    List<double> buildingDashPattern = const [4, 3],
  }) {
    if (!seedPhaseVisible(earlyDynamicUnit: earlyDynamicUnit)) return;
    final snap = _asOfSeedSnap(level);
    if (snap == null || snap.seedBoxSeq < 0) return;
    if (snap.seedBoxX1 < 0 || snap.seedBoxX2 < 0) return;
    if (!snap.seedBoxHigh.isFinite || !snap.seedBoxLow.isFinite) return;

    // 方案 A（2026-11-19 用户确认）：首分型前 K1 种子框也以父层首框为准。
    // 否则会和已修正的合并框叠成「青色 10.22~10.10 + 黄色 10.10~9.98」双层假象。
    var seedHigh = snap.seedBoxHigh;
    var seedLow = snap.seedBoxLow;
    if (level >= 1 && earlyDynamicUnit) {
      final parentFrames = _displayCombineFrames(level - 1);
      if (parentFrames.isNotEmpty) {
        final head = parentFrames.first;
        if (head.beforeFirstStandardFx || fxIsUnknownCodeUnit(head.fx)) {
          seedHigh = head.high;
          seedLow = head.low;
        }
      }
    }

    final frame = KlineCombineFrame(
      x1: snap.seedBoxX1,
      x2: snap.seedBoxX2,
      t1: '',
      t2: '',
      high: seedHigh,
      low: seedLow,
      fx: snap.seedFx == 'UNKNOWN' ? 'UNKNOWN' : snap.seedFx,
      // 种子框按真实跨度记根数：「只有 1 根 K 不画合并框」对它同样成立。
      count: math.max(1, snap.seedBoxX2 - snap.seedBoxX1 + 1),
    );
    // 种子框跟该层合并同色（方案B：level=displayKn）
    final seedColor = ChartLevelLineStyle.forDisplayKn(level).color;
    _drawCombineFramesOnMainChart(
      canvas,
      w,
      plotTop,
      plotH,
      barW,
      slotW,
      [frame],
      seedColor,
      seedColor.withValues(alpha: 0.12),
      lastAsBuilding: !snap.seedConfirmed && showBuildingDash,
      buildingDashPattern: buildingDashPattern,
      // 首分型前的首框：一根也算框（2026-11-19 用户明确）
      beforeFirstStandardFx: true,
    );
  }

  /// K0 构建中虚线：动态 K1 bar（asOfK1Bars）当确认段画虚线；确认纠正/改实线。
  /// 末段开口端点取「最后盖章框之后最右一只合并框」（2026-12-16 口径）。
  /// 若最后盖章框右侧出现两只及以上未盖章框，记一条调试日志（CHAN_DBG=1 时落盘），
  /// 便于排查「最新框切换导致开口端点跳价 / 回退」的问题。
  void _logOpenTipMultiUnstampedFrames(
    int displayKn,
    List<KlineCombineFrame> frames,
  ) {
    if (!_dbgOn || frames.isEmpty) return;
    var lastStamped = -1;
    for (var i = 0; i < frames.length; i++) {
      final fx = frames[i].fx;
      if (fx == 'TOP' || fx == 'BOTTOM') lastStamped = i;
    }
    if (lastStamped < 0) return;
    final unstamped = frames.length - 1 - lastStamped;
    if (unstamped <= 1) return;
    _dbgPipe('OPEN_TIP_MULTI_UNSTAMPED kn=$displayKn lastStamped=$lastStamped '
        'unstamped=$unstamped frames='
        '${frames.map((f) => '${f.x1}..${f.x2}:${f.fx}').join('|')}');
  }

  void _drawBuildingK0Line(
    Canvas canvas,
    double w,
    double plotTop,
    double plotH,
    double slotW,
  ) {
    if (bars.isEmpty) return;
    final asOf = segAsOf;
    final tailIdx = asOf ?? bars.last.idx;
    if (tailIdx < 0 || tailIdx >= bars.length) return;

    final displayFrames = _displayCombineFrames(0);
    final cache = renderCache;
    final k0CacheKey = (
      bars,
      levels,
      combineFrames,
      k1CombineFrames,
      barFeatures,
      k0ConfirmSignals,
      k0Lines,
      tailIdx,
      stepIdx,
      earlyDynamicUnit,
      truncationCheck,
      defaultK0Policy,
      preFirstFractalMode,
      judgmentHistoryByKn[0],
      _displayJudgmentEvents[0],
      displayFrames,
    );
    final cached = cache?.buildingK0Lines;
    if (cached != null && cache!.buildingK0Key == k0CacheKey) {
      _paintDisplayBuildingLines(
        canvas,
        w,
        plotTop,
        plotH,
        slotW,
        lines: cached,
        style: null,
        displayKn: 0,
      );
      return;
    }

    // 与动态合并同输入：冻+进行中虚拟单元
    final virtualUnits = asOfK1Bars(
      bars: bars,
      levels: levels,
      barFeatures: barFeatures,
      defaultK0Policy: defaultK0Policy,
      asOf: tailIdx,
      includeBuilding: true,
    );
    // 方案B：K0连线 structure level==0；分型判断 kn==0
    final frozenIdx = <int>{
      for (final s in _asOfSegmentsFor(0, tailIdx)) s.idx,
    };
    final liveJudgments = collectFractalJudgmentEvents(
      kn: 0,
      bars: bars,
      levels: levels,
      barFeatures: barFeatures,
      asOf: tailIdx,
      truncationCheck: truncationCheck,
    );
    // 顶点只增不减：极点来源 = 累积判定历史 ∪ 展示轨重放事件；皆空退回当步重放。
    final poleJudgments =
        _poleJudgmentEvents(0, liveFallback: () => liveJudgments);
    _logOpenTipMultiUnstampedFrames(0, displayFrames);
    final lines = computeDisplayBuildingLines(
      bars: bars,
      asOf: tailIdx,
      virtualUnits: virtualUnits,
      frozenIdx: frozenIdx,
      k0Confirms: k0ConfirmSignals,
      liveJudgments: poleJudgments,
      // 全层同构：K0 也走「顶点只认展示轨盖章框」口径。
      displayFrames: displayFrames,
    );
    if (cache != null) {
      cache.buildingK0Key = k0CacheKey;
      cache.buildingK0Lines = lines;
    }
    // 历史记录调试摘要（内容变才追加，便于复制排查）。这是 K0 通道，kn 记 0。
    // 默认关闭，避免绘制热路径拼长字符串。
    if (MsgHistory.debugBuildingLinesRuntimeEnabled) {
      MsgHistory.instance.appendDisplayBuildingLinesRuntime(
        kn: 0,
        asOf: tailIdx,
        virtualUnits: virtualUnits,
        frozenIdx: frozenIdx,
        lines: lines,
        liveJudgments: poleJudgments,
      );
    }
    _paintDisplayBuildingLines(
      canvas,
      w,
      plotTop,
      plotH,
      slotW,
      lines: lines,
      style: null,
      displayKn: 0,
    );
  }

  /// K0连线端点：引导K0连线起点走分型框极值；其余严格匹配K0连线确认信号。
  (double, double) _k0LineEndpoint(
    K0Line seg, {
    required bool isBegin,
    required double w,
    required double slotW,
  }) {
    final fx1 = isBegin ? seg.beginFractalX1 : seg.endFractalX1;
    final fx2 = isBegin ? seg.beginFractalX2 : seg.endFractalX2;
    final wantHigh = isBegin ? seg.dir < 0 : seg.dir > 0;

    if (isBegin && seg.isBootstrap) {
      return _fractalBoxExtremeAnchor(fx1, fx2, wantHigh, w, slotW);
    }

    final confirmX = isBegin ? seg.beginConfirmX : seg.endConfirmX;
    final conf = _k0ConfirmAt(confirmX, fx1, fx2);
    if (conf != null) {
      return _k0ExtremeAnchorPoint(
        conf,
        fx1,
        fx2,
        w,
        slotW,
        fallbackWantHigh: wantHigh,
      );
    }
    return _fractalBoxExtremeAnchor(fx1, fx2, wantHigh, w, slotW);
  }

  /// 分型框内极点 K 锚点（无K0连线确认信号时用，如引导K0连线虚拟起点）。
  (double, double) _fractalBoxExtremeAnchor(
    int fractalX1,
    int fractalX2,
    bool wantHigh,
    double w,
    double slotW,
  ) {
    final lo = fractalX1 < fractalX2 ? fractalX1 : fractalX2;
    final hi = fractalX1 > fractalX2 ? fractalX1 : fractalX2;
    if (lo < 0 || hi >= bars.length || lo > hi) {
      return (
        _fractalCenterX(fractalX1, fractalX2, w, slotW),
        _combineFramePriceAt(fractalX1, wantHigh),
      );
    }
    var extremeIdx = lo;
    if (wantHigh) {
      var peak = double.negativeInfinity;
      for (var j = lo; j <= hi; j++) {
        if (bars[j].high > peak) {
          peak = bars[j].high;
          extremeIdx = j;
        }
      }
      return (_barCenterX(extremeIdx, w, slotW), bars[extremeIdx].high);
    }
    var trough = double.infinity;
    for (var j = lo; j <= hi; j++) {
      if (bars[j].low < trough) {
        trough = bars[j].low;
        extremeIdx = j;
      }
    }
    return (_barCenterX(extremeIdx, w, slotW), bars[extremeIdx].low);
  }

  /// 按确认步 + 分型框严格匹配K0连线确认信号（禁止仅按 x 退化匹配，避免引导K0连线起终点重合）。
  K0ConfirmSignal? _k0ConfirmAt(int confirmX, int fractalX1, int fractalX2) {
    final source = k0ConfirmSignals;
    var map = _k0ConfirmLookup;
    if (map == null ||
        !identical(_k0ConfirmLookupSource, source) ||
        _k0ConfirmLookupLen != source.length) {
      map = <(int, int, int), K0ConfirmSignal>{};
      for (final c in source) {
        map.putIfAbsent((c.x, c.fractalX1, c.fractalX2), () => c);
      }
      _k0ConfirmLookupSource = source;
      _k0ConfirmLookupLen = source.length;
      _k0ConfirmLookup = map;
    }
    return map[(confirmX, fractalX1, fractalX2)];
  }

  /// K0连线端点：极点 K 中轴 + 极点价（与 K线分型极点距同口径，仅展示用）。
  (double, double) _k0ExtremeAnchorPoint(
    K0ConfirmSignal? conf,
    int fractalX1,
    int fractalX2,
    double w,
    double slotW, {
    required bool fallbackWantHigh,
  }) {
    if (conf != null) {
      final extremeIdx = fractalExtremeBarIdx(bars, conf);
      if (extremeIdx != null &&
          extremeIdx >= 0 &&
          extremeIdx < bars.length) {
        final bar = bars[extremeIdx];
        final price = conf.fx == 'TOP' ? bar.high : bar.low;
        return (_barCenterX(extremeIdx, w, slotW), price);
      }
    }
    final cx = _fractalCenterX(fractalX1, fractalX2, w, slotW);
    final price = _combineFramePriceAt(fractalX1, fallbackWantHigh);
    return (cx, price);
  }

  double _combineFramePriceAt(int x, bool wantHigh) {
    final hits = _combineFrameHitsAt(combineFrames, x);
    if (hits.isNotEmpty) {
      final f = combineFrames[hits.first];
      return wantHigh ? f.high : f.low;
    }
    if (x >= 0 && x < bars.length) {
      return wantHigh ? bars[x].high : bars[x].low;
    }
    return 0;
  }

  /// 方案B：指定层连线（kn≥1 → K{kn}连线）；勾哪层画哪层。
  void _drawK1LinesForLevel(
    Canvas canvas,
    double w,
    double plotTop,
    double plotH,
    double slotW,
    int kn,
  ) {
    if (kn < 1) return;
    final tailIdx = segAsOf ?? (bars.isEmpty ? -1 : bars.last.idx);
    if (tailIdx < 0) return;
    // 全模式、全层同构：该层视觉上只有 1 个合并框时不画连线（含构建中虚线 / 种子线）。
    final displayFrames = _displayCombineFrames(kn);
    // 展示轨与结构段脱节时（末框早于末极点），不按框数早退、也不拿框过滤段，
    // 否则整层连线会静默消失或被拉成跨段长线（2026-12-02 用户反馈的 Kn>0 混乱）。
    final trackOk = _displayTrackCoversSegments(kn, tailIdx, displayFrames);
    if (_dbgOn) {
      _dbgPipe('KN kn=$kn asOf=$tailIdx trackOk=$trackOk'
          ' preFirst=${displayFrames.isEmpty ? '-' : displayFrames.first.beforeFirstStandardFx}'
          ' frames='
          '${displayFrames.map((f) => '${f.x1}..${f.x2}:${f.fx}').join('|')}');
    }
    if (trackOk && displayFrames.length <= 1) return;

    LevelBundle? bundle;
    for (final b in levels) {
      if (b.level == kn) {
        bundle = b;
        break;
      }
    }

    final structureDrawAllowed = levelLineDrawAllowed(
      levels: levels,
      barFeatures: barFeatures,
      level: kn,
      asOf: tailIdx,
    );
    // 首分型前（首连线/二元素章已盖的首条构建虚线）只依赖展示轨首框与
    // 右组框，不能等本层结构层先出现——否则 300949 idx467 K4 已有两框
    // 却没有结构层 bundle，连线通道直接早退漏画（全层同构）。
    final preFirstDisplayLineAllowed = preFirstDisplayLinesAllowed(
      displayFrames: displayFrames,
      earlyDynamicUnit: earlyDynamicUnit,
    );
    final drawAllowed = structureDrawAllowed || preFirstDisplayLineAllowed;
    // 三层通道共用一道闸门：同一对端点只画一次；冻结段另加盖章框极点判定。
    // 盖章框极点与画框、构建线同源（12-05 盖章框口径），冻结实线才与构建虚线画在同一处。
    var stampedPoles = const <int>{};
    final cache = renderCache;
    if (trackOk) {
      final poleUnits = _poleUnitsOfLevel(kn);
      if (cache != null) {
        final poleKey = (
          bars,
          levels,
          combineFrames,
          k1CombineFrames,
          barFeatures,
          displayFrames,
          tailIdx,
          poleUnits,
          stepIdx,
          earlyDynamicUnit,
          truncationCheck,
          defaultK0Policy,
          preFirstFractalMode,
        );
        final cachedPole = cache.stampedPoles[kn];
        if (cachedPole != null && cachedPole.key == poleKey) {
          stampedPoles = cachedPole.poles;
        } else {
          stampedPoles = stampedFramePoleIdx(
            bars: bars,
            frames: displayFrames,
            asOf: tailIdx,
            poleUnits: poleUnits,
            refineUnitEndpointToFirstBar: true,
          );
          cache.stampedPoles[kn] = (key: poleKey, poles: stampedPoles);
        }
      } else {
        stampedPoles = stampedFramePoleIdx(
          bars: bars,
          frames: displayFrames,
          asOf: tailIdx,
          poleUnits: poleUnits,
          refineUnitEndpointToFirstBar: true,
        );
      }
    }
    final gate = trackOk ? _LevelLineGate(displayFrames, stampedPoles) : null;

    if (bundle != null) {
      if (drawAllowed) {
        _drawOneLevelLines(
          canvas,
          w,
          plotTop,
          plotH,
          slotW,
          bundle: bundle,
          tailIdx: tailIdx,
          skipSameFrame: !trackOk,
          gate: gate,
        );
      }
      _drawSeedPhaseLines(
        canvas,
        w,
        plotTop,
        plotH,
        slotW,
        level: kn,
        style: ChartLevelLineStyle.forDisplayKn(kn),
      );
      // 首分型前二元素章预告线（独立通道）
      _drawPreFirstFractalTipLines(
        canvas,
        w,
        plotTop,
        plotH,
        slotW,
        displayKn: kn,
        gate: gate,
      );
      return;
    }
    if (kn > 1) {
      // 本层结构层尚未生成（levels 里没有 bundle），但展示轨已进入首分型前
      // 两框阶段：按展示轨直接画首条构建虚线/首连线，不能被 bundle==null 拦掉。
      if (drawAllowed) {
        final style = ChartLevelLineStyle.forDisplayKn(kn);
        _drawBuildingLevelLine(
          canvas,
          w,
          plotTop,
          plotH,
          slotW,
          level: kn,
          style: style,
          tailIdx: tailIdx,
          confirms: const [],
          useLegacyK1Analysis: false,
          skipSameFrame: !trackOk,
          gate: gate,
        );
        _drawPreFirstFractalTipLines(
          canvas,
          w,
          plotTop,
          plotH,
          slotW,
          displayKn: kn,
          gate: gate,
        );
      }
      return;
    }
    // 回退：仅 K1 且无 levels 时用旧 k1Analysis
    if (kn != 1 || !drawAllowed) return;
    final style = ChartLevelLineStyle.forDisplayKn(1);
    final paint = Paint()
      ..color = style.color
      ..strokeWidth = style.strokeWidth
      ..style = PaintingStyle.stroke;
    for (final seg in k1Analysis.k1Lines) {
      final beginIdx = seg.beginX;
      final endIdx = seg.endX;
      if (endIdx > tailIdx) continue;
      if (endIdx < viewport.viewXMin - 1 || beginIdx > viewport.viewXMax + 1) {
        continue;
      }
      // 基础生成单元内只有单个合并框时，连线两端不得同时落在同一个合并框内。
      if (_lineEndpointsInSameCombineFrame(beginIdx, endIdx, 1)) continue;
      final beginFx = seg.dir < 0 ? 'TOP' : 'BOTTOM';
      final endFx = seg.dir > 0 ? 'TOP' : 'BOTTOM';
      final beginPrice = poleBarPrice(bars, beginIdx, beginFx);
      final endPrice = poleBarPrice(bars, endIdx, endFx);
      if (beginPrice == null || endPrice == null) continue;
      final a = Offset(_barCenterX(beginIdx, w, slotW), priceRange.yOf(beginPrice, plotTop, plotH));
      final b = Offset(_barCenterX(endIdx, w, slotW), priceRange.yOf(endPrice, plotTop, plotH));
      _drawStyledSegmentLine(canvas, a, b, paint, style, building: false);
    }
    if (tailIdx >= 0) {
      _drawBuildingLevelLine(
        canvas,
        w,
        plotTop,
        plotH,
        slotW,
        level: 1,
        style: style,
        tailIdx: tailIdx,
        confirms: const [],
        useLegacyK1Analysis: true,
      );
    }
  }

  /// 主图 Kn 合并（kn≥2）：只描该层**展示轨**合并框（冻+进行中）；淡实体线已拆出到 KN 指标。
  ///
  /// 窗口 Kn 的 K 蜡烛/合并框来自结构层 `kn-1` 的虚拟单元（K1 窗口同口径：
  /// K0 蜡烛取 level 0）；连线仍取 level `kn`。此处只负责 K 蜡烛侧。
  void _drawLevelCombineOnMainChart(
    Canvas canvas,
    double w,
    double plotTop,
    double plotH,
    double barW,
    double slotW,
    int kn,
  ) {
    final unitLevel = kn - 1;
    LevelBundle? bundle;
    for (final b in levels) {
      if (b.level == unitLevel) {
        bundle = b;
        break;
      }
    }
    if (bundle == null) return;

    // 展示轨合并框：不画永久 combineFrames，改由虚拟单元重算。
    // 与连线的「只有 1 个合并框不画」判定共用 [_displayCombineFrames] 缓存，同源同一次计算。
    var frames = _displayCombineFrames(kn);
    if (frames.isEmpty) return;

    final style = ChartLevelLineStyle.forDisplayKn(kn);
    _drawCombineFramesOnMainChart(
      canvas,
      w,
      plotTop,
      plotH,
      barW,
      slotW,
      frames,
      style.color.withValues(alpha: 0.85),
      style.color.withValues(alpha: 0.08),
      lastAsBuilding: showBuildingDash,
      buildingDashPattern: style.buildingDashPattern,
    );
    // 种子合并框：用 LevelSnap.seed_box_*（全层同构，不限 displayFrames.first）
    _drawSeedBoxOverlay(
      canvas,
      w,
      plotTop,
      plotH,
      barW,
      slotW,
      level: kn,
      buildingDashPattern: style.buildingDashPattern,
    );
  }

  /// 取某结构层 `unitLevel` 的单元 view（用于合并框横向对齐 / KN 指标画淡实体），
  /// 含十字线 as-of 重算。统一委托给展示轨公共入口 [DisplayTrackComputer.unitViewsForLevel]。
  List<LevelUnitBarView> _levelUnitViewsForLevel(int unitLevel) =>
      _displayTrack.unitViewsForLevel(unitLevel);
  /// KN 指标用的单层淡实体蜡烛（原内嵌于 KN合并；拆出后由 KN 指标统一控制）。
  /// 窗口 Kn 的 K 蜡烛来自结构层 `kn-1`。
  void _drawLevelUnitCandlesOnMainChart(
    Canvas canvas,
    double w,
    double plotTop,
    double plotH,
    double barW,
    double slotW,
    int kn,
  ) {
    if (kn < 2) return;
    final views = _levelUnitViewsForLevel(kn - 1);
    if (views.isNotEmpty) {
      _drawLevelUnitCandles(
        canvas,
        w,
        plotTop,
        plotH,
        barW,
        slotW,
        views,
        displayKn: kn,
        faint: true,
      );
    }
  }

  /// 主图 K{n}三极平行线（方案B：kn==displayKn）。
  /// 同时绘制「十字信息值轨迹线（实线，切窗断开）」与「当前动态延长线（点虚线）」。
  void _drawFxTripleParallel(
    Canvas canvas,
    double w,
    double plotTop,
    double plotH,
    double slotW,
    int kn,
  ) {
    if (kn < 0 || bars.isEmpty) return;
    final displayKn = kn;
    final asOf = segAsOf;
    // 十字 asOf：层/确认只认 asOfBundle（失败=空，禁末态）
    final lv = asOf != null
        ? (zsAsOfBundle?.levels ?? const <LevelBundle>[])
        : levels;
    final k0 = asOf != null
        ? (zsAsOfBundle?.k0Confirms ?? const <K0ConfirmSignal>[])
        : k0ConfirmSignals;

    // 1) 十字信息值（fx_triple_price_$displayKn）历史轨迹线：同层主色 + 实线，切窗断开
    final trajectory = calcTripleTrajectorySeries(
      displayKn: displayKn,
      bars: bars,
      k0Confirms: k0,
      levels: lv,
      asOf: asOf,
    );
    _paintTripleTrajectory(
      canvas,
      w,
      plotTop,
      plotH,
      slotW,
      trajectory: trajectory,
      displayKn: displayKn,
    );

    // 2) 当前动态延长线：无十字→仅最新窗；有十字→近邻窗（与 tip 同口径）
    final poles = collectLevelFxPoles(
      displayKn: displayKn,
      bars: bars,
      k0Confirms: k0,
      levels: lv,
      asOf: asOf,
    );
    final focusX = asOf;
    final rays = selectFxExtendRays(
      calcAllTripleGroups(poles),
      focusX: focusX,
    );
    for (final ray in rays) {
      _paintFxExtendRay(
        canvas,
        w,
        plotTop,
        plotH,
        slotW,
        ray: ray,
        displayKn: displayKn,
      );
    }
  }

  /// 绘制三极平行线历史轨迹（与十字信息 `fx_triple_price` 同源；切窗断开）。
  void _paintTripleTrajectory(
    Canvas canvas,
    double w,
    double plotTop,
    double plotH,
    double slotW, {
    required List<TripleTrajectoryPoint?> trajectory,
    required int displayKn,
  }) {
    if (bars.isEmpty || trajectory.isEmpty) return;
    final style = ChartLevelLineStyle.forDisplayKn(displayKn);
    final paint = Paint()
      ..color = style.color
      ..strokeWidth = 1.2
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;
    final maxX = segAsOf ?? bars.last.idx;

    canvas.save();
    canvas.clipRect(
      Rect.fromLTWH(
        KlineViewport.padL,
        plotTop,
        math.max(1, w - KlineViewport.padL - KlineViewport.padR),
        math.max(1, plotH),
      ),
    );
    Offset? prev;
    int? prevGroupId;
    for (var i = 0; i < bars.length && i < trajectory.length; i++) {
      final idx = bars[i].idx;
      if (idx > maxX) {
        prev = null;
        prevGroupId = null;
        continue;
      }
      final sample = trajectory[i];
      if (sample == null) {
        prev = null;
        prevGroupId = null;
        continue;
      }
      if (idx < viewport.viewXMin - 2 || idx > viewport.viewXMax + 2) {
        prev = null;
        prevGroupId = null;
        continue;
      }
      final pt = Offset(
        _barCenterX(idx, w, slotW),
        priceRange.yOf(sample.price, plotTop, plotH),
      );
      if (prev != null && prevGroupId == sample.groupId) {
        canvas.drawLine(prev, pt, paint);
      }
      prev = pt;
      prevGroupId = sample.groupId;
    }
    canvas.restore();
  }

  /// 绘制极贴合线历史轨迹（与十字信息同一数据入口；跨父段断开）。
  void _paintSnugTrajectory(
    Canvas canvas,
    double w,
    double plotTop,
    double plotH,
    double slotW, {
    required List<double?> prices,
    required List<int> spans,
    required int displayKn,
  }) {
    _paintSlotTrajectory(
      canvas,
      w,
      plotTop,
      plotH,
      slotW,
      prices: prices,
      spans: spans,
      color: ChartLevelLineStyle.forDisplayKn(displayKn).color,
    );
  }

  /// 通用槽位轨迹：逐柱取「同一数据入口」的价，span 变即断线。
  void _paintSlotTrajectory(
    Canvas canvas,
    double w,
    double plotTop,
    double plotH,
    double slotW, {
    required List<double?> prices,
    required List<int> spans,
    required Color color,
    double strokeWidth = 1.2,
    List<double>? dashPattern,
  }) {
    if (bars.isEmpty || prices.isEmpty) return;
    final paint = Paint()
      ..color = color
      ..strokeWidth = strokeWidth
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;
    final maxX = segAsOf ?? bars.last.idx;

    canvas.save();
    canvas.clipRect(
      Rect.fromLTWH(
        KlineViewport.padL,
        plotTop,
        math.max(1, w - KlineViewport.padL - KlineViewport.padR),
        math.max(1, plotH),
      ),
    );
    Offset? prev;
    int? prevSpan;
    for (var i = 0; i < bars.length && i < prices.length; i++) {
      final idx = bars[i].idx;
      if (idx > maxX) {
        prev = null;
        prevSpan = null;
        continue;
      }
      final price = prices[i];
      if (price == null) {
        prev = null;
        prevSpan = null;
        continue;
      }
      if (idx < viewport.viewXMin - 2 || idx > viewport.viewXMax + 2) {
        prev = null;
        prevSpan = null;
        continue;
      }
      final span = i < spans.length ? spans[i] : -1;
      final pt = Offset(
        _barCenterX(idx, w, slotW),
        priceRange.yOf(price, plotTop, plotH),
      );
      if (prev != null && prevSpan == span) {
        if (dashPattern == null) {
          canvas.drawLine(prev, pt, paint);
        } else {
          _drawPatternLine(canvas, prev, pt, paint, dashPattern);
        }
      }
      prev = pt;
      prevSpan = span;
    }
    canvas.restore();
  }

  /// 主图 K{n}对弦平移线（ab斜率平移至c点）。方案B：kn==displayKn。
  /// 历史轨迹直接读十字信息同一入口（featureLookup 槽位），换版断开；
  /// 当前组仍画点虚线延长射线。
  void _drawFxChordTranslated(
    Canvas canvas,
    double w,
    double plotTop,
    double plotH,
    double slotW,
    int kn,
  ) {
    if (kn < 0 || bars.isEmpty) return;
    final displayKn = kn;
    final asOf = segAsOf;
    final lv = asOf != null
        ? (zsAsOfBundle?.levels ?? const <LevelBundle>[])
        : levels;
    final k0 = asOf != null
        ? (zsAsOfBundle?.k0Confirms ?? const <K0ConfirmSignal>[])
        : k0ConfirmSignals;

    // 1) 历史轨迹：逐柱读同一入口，跨版断开
    final prices = <double?>[];
    final spans = <int>[];
    for (final b in bars) {
      final sub = featureLookup.at(b.idx)?['sub'];
      final p = sub is Map ? sub['fx_chord_translated_price_$displayKn'] : null;
      final s = sub is Map ? sub['fx_chord_translated_span_$displayKn'] : null;
      prices.add(p is num ? p.toDouble() : null);
      spans.add(s is int ? s : -1);
    }
    _paintSlotTrajectory(
      canvas,
      w,
      plotTop,
      plotH,
      slotW,
      prices: prices,
      spans: spans,
      color: ChartLevelLineStyle.forDisplayKn(displayKn).color,
    );

    // 2) 当前组：ab 斜率平移到 c 点后向右延长（点虚线）
    final poles = collectLevelFxPoles(
      displayKn: displayKn,
      bars: bars,
      k0Confirms: k0,
      levels: lv,
      asOf: asOf,
    );
    final rays = selectFxExtendRays(
      calcAllChordTranslatedGroups(poles),
      focusX: asOf,
    );
    for (final ray in rays) {
      _paintFxExtendRay(
        canvas,
        w,
        plotTop,
        plotH,
        slotW,
        ray: ray,
        displayKn: displayKn,
      );
    }
  }

  /// 主图无脑买入线段：相邻两段价格区间完全分开才画标记。
  void _drawWnmrSegment(
    Canvas canvas,
    double w,
    double plotTop,
    double plotH,
    double slotW,
    int kn,
  ) {
    if (kn < 0 || bars.isEmpty) return;
    final asOf = segAsOf;
    final source = asOf != null
        ? (zsAsOfBundle?.levels ?? const <LevelBundle>[])
        : levels;
    LevelBundle? bundle;
    for (final lv in source) {
      if (lv.level == kn) {
        bundle = lv;
        break;
      }
    }
    final segments = bundle?.segments ?? const <LevelSegmentN>[];
    if (segments.length < 2) return;
    final visible = asOf == null
        ? segments
        : [
            for (final s in segments)
              if (s.endConfirmX <= asOf) s,
          ];
    final marks = wnmrSegmentMarks(visible);
    final range = priceRange;
    for (final mark in marks) {
      if (mark.barIndex < viewport.viewXMin.floor() ||
          mark.barIndex > viewport.viewXMax.ceil()) {
        continue;
      }
      final buy = mark.side == 'buy';
      final color = buy ? const Color(0xFFE53935) : const Color(0xFF26A69A);
      final center = Offset(
        _barCenterX(mark.barIndex, w, slotW),
        range.yOf(mark.price, plotTop, plotH),
      );
      final paint = Paint()
        ..color = color
        ..style = PaintingStyle.fill;
      if (buy) {
        final path = Path()
          ..moveTo(center.dx, center.dy - 7)
          ..lineTo(center.dx - 6, center.dy + 5)
          ..lineTo(center.dx + 6, center.dy + 5)
          ..close();
        canvas.drawPath(path, paint);
      } else {
        final path = Path()
          ..moveTo(center.dx, center.dy + 7)
          ..lineTo(center.dx - 6, center.dy - 5)
          ..lineTo(center.dx + 6, center.dy - 5)
          ..close();
        canvas.drawPath(path, paint);
      }
    }
  }

  /// 主图 K{n}顶底对弦线（两顶线 + 两底线）。方案B：kn==displayKn。
  /// 历史轨迹直接读十字信息同一入口（featureLookup 槽位），换版断开；
  /// 当前组仍画点虚线延长射线。
  void _drawFxQuadPair(
    Canvas canvas,
    double w,
    double plotTop,
    double plotH,
    double slotW,
    int kn,
  ) {
    if (kn < 0 || bars.isEmpty) return;
    final displayKn = kn;
    final asOf = segAsOf;
    final lv = asOf != null
        ? (zsAsOfBundle?.levels ?? const <LevelBundle>[])
        : levels;
    final k0 = asOf != null
        ? (zsAsOfBundle?.k0Confirms ?? const <K0ConfirmSignal>[])
        : k0ConfirmSignals;
    final base = ChartLevelLineStyle.forDisplayKn(displayKn).color;

    // 1) 历史轨迹：顶弦、底弦各一条，逐柱读同一入口，跨版断开
    final topPrices = <double?>[];
    final topSpans = <int>[];
    final botPrices = <double?>[];
    final botSpans = <int>[];
    for (final b in bars) {
      final sub = featureLookup.at(b.idx)?['sub'];
      final tp = sub is Map ? sub['fx_quad_top_price_$displayKn'] : null;
      final ts = sub is Map ? sub['fx_quad_top_span_$displayKn'] : null;
      final bp = sub is Map ? sub['fx_quad_bottom_price_$displayKn'] : null;
      final bs = sub is Map ? sub['fx_quad_bottom_span_$displayKn'] : null;
      topPrices.add(tp is num ? tp.toDouble() : null);
      topSpans.add(ts is int ? ts : -1);
      botPrices.add(bp is num ? bp.toDouble() : null);
      botSpans.add(bs is int ? bs : -1);
    }
    _paintSlotTrajectory(
      canvas,
      w,
      plotTop,
      plotH,
      slotW,
      prices: topPrices,
      spans: topSpans,
      color: base,
    );
    _paintSlotTrajectory(
      canvas,
      w,
      plotTop,
      plotH,
      slotW,
      prices: botPrices,
      spans: botSpans,
      color: base.withValues(alpha: 0.6),
    );

    // 2) 当前组：顶线/底线向右延长（点虚线）
    final poles = collectLevelFxPoles(
      displayKn: displayKn,
      bars: bars,
      k0Confirms: k0,
      levels: lv,
      asOf: asOf,
    );
    final rays = selectFxExtendRays(
      calcAllQuadGroups(poles),
      focusX: asOf,
    );
    for (final ray in rays) {
      _paintFxExtendRay(
        canvas,
        w,
        plotTop,
        plotH,
        slotW,
        ray: ray,
        displayKn: displayKn,
      );
    }
  }

  /// 主图 K0 筹码峰价折线（-1 / +1；无峰断开；与侧栏峰色一致）。
  void _drawChipPeakLines(
    Canvas canvas,
    double w,
    double plotTop,
    double plotH,
    double slotW,
    MainChartIndicator ind,
  ) {
    if (ind.kn != 0 || bars.isEmpty) return;
    final store = chipPeakStore;
    if (store == null || store.isEmpty) return;
    final cfg = _chipPeakRankForKind(ind.kind);
    final scheme = cfg.schemeId;
    final isPure = ind.kind == MainIndicatorKind.chipPeakPure;
    final suffixes = isPure
        ? [for (var n = 1; n <= cfg.clampedMaxPure; n++) 'PURE$n']
        : const ['-1', '+1'];
    for (final s in suffixes) {
      final series = store.priceSeriesForBars(
        kind: 'chip',
        suffix: s,
        bars: bars,
        scheme: scheme,
      );
      if (series.every((e) => e == null)) continue;
      // + 档虚线 / − 档实线（pure 全实线）：peakRingColor 给 ± / PURE 各自配色
      final dash = isPure ? null : (s.startsWith('+') ? const [4.0, 3.0] : null);
      _paintPriceSeries(
        canvas,
        w,
        plotTop,
        plotH,
        slotW,
        series: series,
        color: ChipProfilePainter.peakRingColor(s),
        strokeWidth: 1.4,
        dashPattern: dash,
      );
    }
  }

  /// 按筹码峰指标种类取对应的编号方案配置（来自 chipConfig）。
  PeakRankConfig _chipPeakRankForKind(MainIndicatorKind k) {
    if (k == MainIndicatorKind.chipPeakVolume) {
      return chipConfig.peakRankVolumeConfig;
    }
    if (k == MainIndicatorKind.chipPeakPure) return chipConfig.peakRankPureConfig;
    return chipConfig.peakRankSpatialConfig;
  }

  /// 当前激活的筹码峰指标（空间/量级/纯量级）合并生成的侧边栏延长线标记。
  List<({double price, String label, Color color})> _buildChipPeakMarksForActive(
    ChipProfileData profile,
    double low,
    double high,
    double close,
  ) {
    final kinds =
        mainIndicators.where((i) => i.kind.isChipPeak).map((i) => i.kind).toSet();
    if (kinds.isEmpty) return const [];
    final out = <({double price, String label, Color color})>[];
    for (final k in kinds) {
      out.addAll(
        _buildChipPeakMarks(profile, low, high, close, _chipPeakRankForKind(k)),
      );
    }
    return out;
  }

  /// 主图成本均线（只画在 K0 价格坐标上：5 / 13 / 34 / 无穷）。
  void _drawCostMa(
    Canvas canvas,
    double w,
    double plotTop,
    double plotH,
    double slotW,
  ) {
    if (bars.isEmpty) return;
    final series = ChenhaoSeriesCache.of(chipBars ?? bars);
    const colors = <Color>[
      Color(0xFFEAB308),
      Color(0xFF22C55E),
      Color(0xFF38BDF8),
      Color(0xFFF97316),
    ];
    const fields = <ChenhaoField>[
      ChenhaoField.cyc5,
      ChenhaoField.cyc13,
      ChenhaoField.cyc34,
      ChenhaoField.cycInf,
    ];
    for (var i = 0; i < fields.length; i++) {
      _paintPriceSeries(
        canvas,
        w,
        plotTop,
        plotH,
        slotW,
        series: series.column(bars, fields[i]),
        color: colors[i],
        strokeWidth: i == 3 ? 1.6 : 1.2,
      );
    }
  }

  /// 主图 Kn均线（kn=显示层；收盘价滑窗 MEAN）。

  /// 爬虫主图四类标记统一入口（百度价位 / 龙虎榜 / 目标价 / 技术事件）：
    /// 四类都只画在对齐到的 K 槽位，无数据不画、不连线；同一根 K 上同时
    /// 出现多类标记时按标记总数共享槽宽等分列（见 crawler_marker_columns.dart），
    /// 类内再各自分列/叠层，避免各类都挤槽中心互相盖住。
    /// 日期表/步进位走 painter 缓存，一次 paint 只算一遍。
    void _drawCrawlerMainMarkers(
      Canvas canvas,
      double w,
      double plotTop,
      double plotH,
      double slotW,
      Set<MainChartIndicator> indicators,
    ) {
      if (bars.isEmpty || indicators.isEmpty) return;
      final levelFields = <BaiduLevelField>{
        for (final ind in indicators)
          if (ind.kind.baiduField != null) ind.kind.baiduField!,
      };
      final billboardCategories = <BillboardCategory>{
        for (final ind in indicators)
          if (ind.kind.billboardCategory != null) ind.kind.billboardCategory!,
      };
      final targetFields = <BaiduField>{
        for (final ind in indicators)
          if (ind.kind.baiduTargetField != null) ind.kind.baiduTargetField!,
      };
      final eventCategories = <BaiduEventCategory>{
        for (final ind in indicators)
          if (ind.kind.baiduEventCategory != null) ind.kind.baiduEventCategory!,
      };
      final eastmoneyPriceKinds = <EastmoneyPriceKind>{
        for (final ind in indicators)
          if (ind.kind.eastmoneyPriceKind != null) ind.kind.eastmoneyPriceKind!,
      };
      final eastmoneyEventCategories = <EastmoneyEventCategory>{
        for (final ind in indicators)
          if (ind.kind.eastmoneyEventCategory != null)
            ind.kind.eastmoneyEventCategory!,
      };
      if (levelFields.isEmpty &&
          billboardCategories.isEmpty &&
          targetFields.isEmpty &&
          eventCategories.isEmpty &&
          eastmoneyPriceKinds.isEmpty &&
          eastmoneyEventCategories.isEmpty) {
        return;
      }
      final barDates = _crawlerBarDates();
      final stepPos = _crawlerStepPos();
      final segs = (baiduLevels.isEmpty || levelFields.isEmpty)
          ? const <BaiduLevelSegment>[]
          : baiduLevelSegments(
              rows: baiduLevels,
              barDates: barDates,
              stepBarIdx: stepPos,
            ).where((s) => levelFields.contains(s.field)).toList();
      final billByBar = (billboardRows.isEmpty || billboardCategories.isEmpty)
          ? const <int, List<BillboardRow>>{}
          : billboardEventsByBar(
              rows: billboardRows,
              barDates: barDates,
              stepBarIdx: stepPos,
              categories: billboardCategories,
            );
      final targetMarks = (baiduSeries.isEmpty || targetFields.isEmpty)
          ? const <BaiduTargetMark>[]
          : baiduTargetMarks(
              rows: baiduSeries,
              barDates: barDates,
              stepBarIdx: stepPos,
              fields: targetFields,
            );
      final eventByBar = (baiduEvents.isEmpty || eventCategories.isEmpty)
          ? const <int, List<BaiduEventRow>>{}
          : baiduEventsByBar(
              rows: baiduEvents,
              barDates: barDates,
              stepBarIdx: stepPos,
              categories: eventCategories,
            );
      final emPriceMarks =
          (eastmoneyPriceKinds.isEmpty ||
                  (eastmoneySeries.isEmpty && eastmoneyEvents.isEmpty))
              ? const <EastmoneyPriceMark>[]
              : eastmoneyPriceMarks(
                  series: eastmoneySeries,
                  events: eastmoneyEvents,
                  barDates: barDates,
                  stepBarIdx: stepPos,
                  kinds: eastmoneyPriceKinds,
                );
      final eastmoneyEventByBar =
          (eastmoneyEvents.isEmpty || eastmoneyEventCategories.isEmpty)
              ? const <int, List<EastmoneyEventRow>>{}
              : eastmoneyEventsByBar(
                  rows: eastmoneyEvents,
                  barDates: barDates,
                  stepBarIdx: stepPos,
                  categories: eastmoneyEventCategories,
                );
      if (segs.isEmpty &&
          billByBar.isEmpty &&
          targetMarks.isEmpty &&
          eventByBar.isEmpty &&
          emPriceMarks.isEmpty &&
          eastmoneyEventByBar.isEmpty) {
        return;
      }
      final levelCounts = <int, int>{};
      for (final s in segs) {
        levelCounts[s.startBarIdx] = (levelCounts[s.startBarIdx] ?? 0) + 1;
      }
      final targetCounts = <int, int>{};
      for (final m in targetMarks) {
        targetCounts[m.barIdx] = (targetCounts[m.barIdx] ?? 0) + 1;
      }
      final eastmoneyPriceCounts = <int, int>{};
      for (final m in emPriceMarks) {
        eastmoneyPriceCounts[m.barIdx] =
            (eastmoneyPriceCounts[m.barIdx] ?? 0) + 1;
      }
      final columns = buildCrawlerMarkerColumns(
        baiduLevels: levelCounts,
        billboard: {for (final e in billByBar.entries) e.key: e.value.length},
        baiduTargets: targetCounts,
        baiduEvents: {for (final e in eventByBar.entries) e.key: e.value.length},
        eastmoneyPrices: eastmoneyPriceCounts,
        eastmoneyEvents: {
          for (final e in eastmoneyEventByBar.entries) e.key: e.value.length
        },
      );
      if (segs.isNotEmpty) {
        _paintBaiduLevelMarkers(
            canvas, w, plotTop, plotH, slotW, segs, columns);
      }
      if (billByBar.isNotEmpty) {
        _paintBillboardMarkers(
            canvas, w, plotTop, plotH, slotW, billByBar, columns);
      }
      if (targetMarks.isNotEmpty) {
        _paintBaiduTargetMarkers(
            canvas, w, plotTop, plotH, slotW, targetMarks, columns);
      }
      if (eventByBar.isNotEmpty) {
        _paintBaiduEventMarkers(
            canvas, w, plotTop, plotH, slotW, eventByBar, columns);
      }
      if (emPriceMarks.isNotEmpty) {
        _paintEastmoneyPriceMarkers(
            canvas, w, plotTop, plotH, slotW, emPriceMarks, columns);
      }
      if (eastmoneyEventByBar.isNotEmpty) {
        _paintEastmoneyEventMarkers(
            canvas, w, plotTop, plotH, slotW, eastmoneyEventByBar, columns);
      }
    }

    /// 东财价格标记（爬虫）：主力成本空心圆/研报目标价空心五角星/大宗
    /// 成交价空心菱形，圆心贴价位；价位超出绘图区时贴边并画外指箭头 +
    /// 价位文字（复用百度目标价 baiduTargetMarkerPlacement 模式，
    /// 箭头 y 加 plotTop）。不连线、不阶梯延伸。
    void _paintEastmoneyPriceMarkers(
      Canvas canvas,
      double w,
      double plotTop,
      double plotH,
      double slotW,
      List<EastmoneyPriceMark> marks,
      CrawlerMarkerColumns columns,
    ) {
      final layouts = eastmoneyPriceLayout(
        marks,
        slotW,
        slotWAt: (barIdx) => slotW *
            columns.spanOf(barIdx, CrawlerMarkerFamily.eastmoneyPrices).width,
      );
      final bottom = plotTop + plotH;
      for (final m in layouts) {
        final span =
            columns.spanOf(m.mark.barIdx, CrawlerMarkerFamily.eastmoneyPrices);
        final x1 = _barCenterX(bars[m.mark.barIdx].idx, w, slotW) - slotW / 2;
        final segW = slotW * span.width;
        final cx = x1 + slotW * span.start + segW * m.centerFraction;
        final rawY = priceRange.yOf(m.mark.price, plotTop, plotH);
        final place = baiduTargetMarkerPlacement(
          rawY: rawY,
          plotTop: plotTop,
          plotH: plotH,
          radius: m.radius + 8,
        );
        final color = EastmoneyStyle.priceColorOf(m.mark.kind);
        canvas.drawPath(
          eastmoneyPriceMarkerPath(m.mark.kind, cx, place.y, m.radius),
          Paint()
            ..color = color
            ..style = PaintingStyle.stroke
            ..strokeWidth = 1.6
            ..strokeJoin = StrokeJoin.round,
        );
        if (!place.offscreen) continue;
        final arrowPaint = Paint()
          ..color = color
          ..style = PaintingStyle.fill;
        if (place.edge == BaiduTargetEdge.above) {
          final baseY = plotTop + 6.0;
          canvas.drawPath(
            Path()
              ..moveTo(cx, plotTop + 1.0)
              ..lineTo(cx - 3.2, baseY)
              ..lineTo(cx + 3.2, baseY)
              ..close(),
            arrowPaint,
          );
        } else {
          final baseY = bottom - 6.0;
          canvas.drawPath(
            Path()
              ..moveTo(cx, bottom - 1.0)
              ..lineTo(cx - 3.2, baseY)
              ..lineTo(cx + 3.2, baseY)
              ..close(),
            arrowPaint,
          );
        }
        final tp = TextPainter(
          text: TextSpan(
            text: m.mark.price.toStringAsFixed(2),
            style: TextStyle(
              color: color,
              fontSize: 9,
              height: 1.1,
              fontWeight: FontWeight.w600,
            ),
          ),
          textDirection: TextDirection.ltr,
        )..layout();
        final tx = (cx - tp.width / 2)
            .clamp(2.0, math.max(2.0, w - tp.width - 2.0))
            .toDouble();
        final ty = place.edge == BaiduTargetEdge.above
            ? place.y + m.radius + 1.5
            : place.y - m.radius - tp.height - 1.5;
        tp.paint(canvas, Offset(tx, ty));
        tp.dispose();
      }
    }

    /// 东财事件标记（爬虫）：有事件才画、无数据不连线；形状分类型
    /// （预告三角/增减持菱形/解禁方块/分红圆点/公告五边形/研报六边形/
    /// 涨跌停十字），颜色分方向（看涨红贴最低价下方、看跌绿贴最高价
    /// 上方、其他灰在下方）；同根多事件横向错开+纵向叠层。
    void _paintEastmoneyEventMarkers(
      Canvas canvas,
      double w,
      double plotTop,
      double plotH,
      double slotW,
      Map<int, List<EastmoneyEventRow>> eventsByBar,
      CrawlerMarkerColumns columns,
    ) {
      final layouts = eastmoneyEventLayout(
        eventsByBar,
        slotW,
        slotWAt: (barIdx) => slotW *
            columns.spanOf(barIdx, CrawlerMarkerFamily.eastmoneyEvents).width,
      );
      for (final m in layouts) {
        final bar = bars[m.barIdx];
        final anchorPrice = m.below ? bar.low : bar.high;
        final anchorY = priceRange.yOf(anchorPrice, plotTop, plotH) +
            (m.below ? m.layerOffset : -m.layerOffset);
        if (anchorY < plotTop - 14 || anchorY > plotTop + plotH + 14) continue;
        final span =
            columns.spanOf(m.barIdx, CrawlerMarkerFamily.eastmoneyEvents);
        final x1 = _barCenterX(bar.idx, w, slotW) - slotW / 2;
        final segW = slotW * span.width;
        final cx = x1 + slotW * span.start + segW * m.centerFraction;
        final path = eastmoneyEventMarkerPath(
          m.row.category,
          cx,
          anchorY,
          m.radius,
          below: m.below,
        );
        final color = EastmoneyStyle.eventColorOf(m.row.direction);
        canvas.drawPath(
          path,
          Paint()
            ..color = color
            ..style = PaintingStyle.fill,
        );
        canvas.drawPath(
          path,
          Paint()
            ..color = color
            ..style = PaintingStyle.stroke
            ..strokeWidth = 1.0
            ..strokeJoin = StrokeJoin.round,
        );
      }
    }
  
    /// 百度母类价位标记（爬虫）：防未来对齐见 crawler_levels.dart。
    /// 绘图区不画文字；数值在窗内指标栏对应指标名后显示（顶栏图例只留图形+名称，
    /// 十字信息含百度读数）。每组快照只在对齐到的那根 K 槽位内画标记，
    /// 无数据不画、不连线、不向未来延伸。
    void _paintBaiduLevelMarkers(
      Canvas canvas,
      double w,
      double plotTop,
      double plotH,
      double slotW,
      List<BaiduLevelSegment> segs,
      CrawlerMarkerColumns columns,
    ) {
      final layouts = baiduMarkerLayout(
        segs,
        slotW,
        slotWAt: (barIdx) =>
            slotW * columns.spanOf(barIdx, CrawlerMarkerFamily.baiduLevels).width,
      );
      // 标记绘制：短期空心三角、长期空心菱形、止损空心点；顶点对齐价位。
      for (final m in layouts) {
        final seg = m.segment;
        final y = priceRange.yOf(seg.price, plotTop, plotH);
        if (y < plotTop - 6 || y > plotTop + plotH + 6) continue;
        final span = columns.spanOf(seg.startBarIdx, CrawlerMarkerFamily.baiduLevels);
        final x1 = _barCenterX(bars[seg.startBarIdx].idx, w, slotW) - slotW / 2;
        final segW = slotW * span.width;
        final cx = x1 + slotW * span.start + segW * m.centerFraction;
        final r = m.radius;
        final paint = Paint()
          ..color = BaiduLevelStyle.colorOf(seg.field)
          ..style = PaintingStyle.stroke
          ..strokeWidth = BaiduLevelStyle.markerStrokeWidth
          ..strokeJoin = StrokeJoin.round;
        // 与图例小样共用同一套图形与顶点对齐路径（crawler_levels.dart）。
        canvas.drawPath(baiduMarkerPath(seg.field, cx, y, r), paint);
      }
    }
  
    /// 龙虎榜母类事件标记（爬虫）：防未来对齐见 crawler_billboard.dart。
    /// 绘图区不画文字；数值在窗内指标栏对应指标名后显示（顶栏图例只留
    /// 图形+名称，十字信息含龙虎榜读数）。有事件才画、无数据不连线：
    /// 每条事件只落在 effective_date 对齐的第一根 K，净买入画在该 K
    /// 最低价下方（红）、净卖出画在最高价上方（绿）、净额为零灰色在下方；
    /// 形状分类型，顶点/边贴价位；同根多事件横向错开+纵向叠层。
    void _paintBillboardMarkers(
      Canvas canvas,
      double w,
      double plotTop,
      double plotH,
      double slotW,
      Map<int, List<BillboardRow>> eventsByBar,
      CrawlerMarkerColumns columns,
    ) {
      final layouts = billboardMarkerLayout(
        eventsByBar,
        slotW,
        slotWAt: (barIdx) =>
            slotW * columns.spanOf(barIdx, CrawlerMarkerFamily.billboard).width,
      );
      for (final m in layouts) {
        final bar = bars[m.barIdx];
        final anchorPrice = m.below ? bar.low : bar.high;
        final anchorY = priceRange.yOf(anchorPrice, plotTop, plotH) +
            (m.below ? m.layerOffset : -m.layerOffset);
        if (anchorY < plotTop - 14 || anchorY > plotTop + plotH + 14) continue;
        final span = columns.spanOf(m.barIdx, CrawlerMarkerFamily.billboard);
        final x1 = _barCenterX(bar.idx, w, slotW) - slotW / 2;
        final segW = slotW * span.width;
        final cx = x1 + slotW * span.start + segW * m.centerFraction;
        final path = billboardMarkerPath(
          m.row.category,
          cx,
          anchorY,
          m.radius,
          below: m.below,
        );
        final color = BillboardStyle.colorOfNet(m.row.netAmt);
        canvas.drawPath(
          path,
          Paint()
            ..color = color
            ..style = PaintingStyle.fill,
        );
        // 同色描边加深轮廓，叠层/分列相邻时形状各自可辨。
        canvas.drawPath(
          path,
          Paint()
            ..color = color
            ..style = PaintingStyle.stroke
            ..strokeWidth = 1.0
            ..strokeJoin = StrokeJoin.round,
        );
      }
    }
  
    /// 步进/十字截止位置（爬虫标记/副图共用）：stepIdx/segAsOf 取更早者。
    /// painter 实例内缓存，一次 paint 多处复用。
    int? _crawlerStepPosCache;
  
    int _crawlerStepPos() {
      final cached = _crawlerStepPosCache;
      if (cached != null) return cached;
      var stepPos = bars.length - 1;
      if (stepIdx >= 0) {
        final i = bars.indexWhere((b) => b.idx == stepIdx);
        if (i >= 0) stepPos = i;
      }
      if (segAsOf != null) {
        final i = bars.lastIndexWhere((b) => b.idx <= segAsOf!);
        if (i >= 0 && i < stepPos) stepPos = i;
      }
      return _crawlerStepPosCache = stepPos;
    }
  
    List<DateTime>? _crawlerDatesCache;
  
    List<DateTime> _crawlerBarDates() => _crawlerDatesCache ??= [
          for (final b in bars)
            DateTime.fromMillisecondsSinceEpoch(b.timeMs).copyWith(
                hour: 0, minute: 0, second: 0, millisecond: 0, microsecond: 0),
        ];
  
    /// 百度目标价标记（爬虫）：防未来对齐见 crawler_baidu.dart。
    /// 每组快照只占对齐到的那一根 K 槽位，空心五角星圆心贴目标价（图内按
    /// 真实价位 y）；价位超出绘图区时贴边并画外指箭头 + 价位文字（不再
    /// 无声钳成一条边线，看不出真实价位与图外方向）。不连线、不阶梯延伸。
    void _paintBaiduTargetMarkers(
      Canvas canvas,
      double w,
      double plotTop,
      double plotH,
      double slotW,
      List<BaiduTargetMark> marks,
      CrawlerMarkerColumns columns,
    ) {
      final layouts = baiduTargetLayout(
        marks,
        slotW,
        slotWAt: (barIdx) =>
            slotW * columns.spanOf(barIdx, CrawlerMarkerFamily.baiduTargets).width,
      );
      final bottom = plotTop + plotH;
      for (final m in layouts) {
        final span = columns.spanOf(m.mark.barIdx, CrawlerMarkerFamily.baiduTargets);
        final x1 = _barCenterX(bars[m.mark.barIdx].idx, w, slotW) - slotW / 2;
        final segW = slotW * span.width;
        final cx = x1 + slotW * span.start + segW * m.centerFraction;
        final rawY = priceRange.yOf(m.mark.price, plotTop, plotH);
        final place = baiduTargetMarkerPlacement(
          rawY: rawY,
          plotTop: plotTop,
          plotH: plotH,
          radius: m.radius + 8,
        );
        final color = BaiduStyle.targetColorOf(m.mark.field);
        canvas.drawPath(
          baiduTargetMarkerPath(cx, place.y, m.radius),
          Paint()
            ..color = color
            ..style = PaintingStyle.stroke
            ..strokeWidth = 1.6
            ..strokeJoin = StrokeJoin.round,
        );
        if (!place.offscreen) continue;
        final arrowPaint = Paint()
          ..color = color
          ..style = PaintingStyle.fill;
        if (place.edge == BaiduTargetEdge.above) {
          // 箭头 y 必须加 plotTop（曾漏加画到绘图区上方，2026-12-18 修）。
          final baseY = plotTop + 6.0;
          canvas.drawPath(
            Path()
              ..moveTo(cx, plotTop + 1.0)
              ..lineTo(cx - 3.2, baseY)
              ..lineTo(cx + 3.2, baseY)
              ..close(),
            arrowPaint,
          );
        } else {
          final baseY = bottom - 6.0;
          canvas.drawPath(
            Path()
              ..moveTo(cx, bottom - 1.0)
              ..lineTo(cx - 3.2, baseY)
              ..lineTo(cx + 3.2, baseY)
              ..close(),
            arrowPaint,
          );
        }
        final tp = TextPainter(
          text: TextSpan(
            text: m.mark.price.toStringAsFixed(2),
            style: TextStyle(
              color: color,
              fontSize: 9,
              height: 1.1,
              fontWeight: FontWeight.w600,
            ),
          ),
          textDirection: TextDirection.ltr,
        )..layout();
        final tx = (cx - tp.width / 2)
            .clamp(2.0, math.max(2.0, w - tp.width - 2.0))
            .toDouble();
        final ty = place.edge == BaiduTargetEdge.above
            ? place.y + m.radius + 1.5
            : place.y - m.radius - tp.height - 1.5;
        tp.paint(canvas, Offset(tx, ty));
        tp.dispose();
      }
    }
  
    /// 百度技术事件标记（爬虫）：防未来对齐见 crawler_baidu.dart。
    /// 有事件才画、无数据不连线；形状分类型（经典三角/蜡烛体/指标菱形/
    /// 摆动圆点），颜色分方向（看涨红贴最低价下方、看跌绿贴最高价
    /// 上方、其他灰在下方）；同根多事件横向错开+纵向叠层。
    void _paintBaiduEventMarkers(
      Canvas canvas,
      double w,
      double plotTop,
      double plotH,
      double slotW,
      Map<int, List<BaiduEventRow>> eventsByBar,
      CrawlerMarkerColumns columns,
    ) {
      final layouts = baiduEventLayout(
        eventsByBar,
        slotW,
        slotWAt: (barIdx) =>
            slotW * columns.spanOf(barIdx, CrawlerMarkerFamily.baiduEvents).width,
      );
      for (final m in layouts) {
        final bar = bars[m.barIdx];
        final anchorPrice = m.below ? bar.low : bar.high;
        final anchorY = priceRange.yOf(anchorPrice, plotTop, plotH) +
            (m.below ? m.layerOffset : -m.layerOffset);
        if (anchorY < plotTop - 14 || anchorY > plotTop + plotH + 14) continue;
        final span = columns.spanOf(m.barIdx, CrawlerMarkerFamily.baiduEvents);
        final x1 = _barCenterX(bar.idx, w, slotW) - slotW / 2;
        final segW = slotW * span.width;
        final cx = x1 + slotW * span.start + segW * m.centerFraction;
        final path = baiduEventMarkerPath(
          m.row.category,
          cx,
          anchorY,
          m.radius,
          below: m.below,
        );
        final color = BaiduStyle.eventColorOf(m.row.direction);
        canvas.drawPath(
          path,
          Paint()
            ..color = color
            ..style = PaintingStyle.fill,
        );
        canvas.drawPath(
          path,
          Paint()
            ..color = color
            ..style = PaintingStyle.stroke
            ..strokeWidth = 1.0
            ..strokeJoin = StrokeJoin.round,
        );
      }
    }
  void _drawMeanLine(
    Canvas canvas,
    double w,
    double plotTop,
    double plotH,
    double slotW,
    int kn,
  ) {
    if (bars.isEmpty) return;
    final asOf = segAsOf;
    final frozen = mathFreezeStore?.mean(kn);
    final Map<int, List<double?>> seriesMap;
    if (frozen != null) {
      seriesMap = frozen;
    } else {
      final lv = asOf != null
          ? (zsAsOfBundle?.levels ?? const <LevelBundle>[])
          : levels;
      seriesMap = computeMeanSeriesForLevel(
        displayKn: kn,
        bars: bars,
        levels: lv,
        periods: mathIndicatorConfig.meanPeriods,
        asOf: asOf,
      );
    }
    final periods = seriesMap.keys.toList()..sort();
    for (var i = 0; i < periods.length; i++) {
      final t = periods[i];
      final series = seriesMap[t];
      if (series == null) continue;
      final color = IndicatorLinePalette.meanLine(i);
      _paintPriceSeries(
        canvas,
        w,
        plotTop,
        plotH,
        slotW,
        series: series,
        color: color,
        strokeWidth: 1.2,
      );
    }
  }

  /// 主图 Kn通道（MAX 上轨 + MIN 下轨）。
  void _drawTrendChannel(
    Canvas canvas,
    double w,
    double plotTop,
    double plotH,
    double slotW,
    int kn,
  ) {
    if (bars.isEmpty) return;
    final asOf = segAsOf;
    final frozen = mathFreezeStore?.channel(kn);
    final Map<int, ({List<double?> max, List<double?> min})> seriesMap;
    if (frozen != null) {
      seriesMap = frozen;
    } else {
      final lv = asOf != null
          ? (zsAsOfBundle?.levels ?? const <LevelBundle>[])
          : levels;
      seriesMap = computeChannelSeriesForLevel(
        displayKn: kn,
        bars: bars,
        levels: lv,
        periods: mathIndicatorConfig.channelPeriods,
        asOf: asOf,
      );
    }
    final periods = seriesMap.keys.toList()..sort();
    for (var i = 0; i < periods.length; i++) {
      final t = periods[i];
      final pair = seriesMap[t];
      if (pair == null) continue;
      final top = IndicatorLinePalette.channelTop(i);
      final bot = IndicatorLinePalette.channelBottom(i);
      _paintPriceSeries(
        canvas,
        w,
        plotTop,
        plotH,
        slotW,
        series: pair.max,
        color: top,
        strokeWidth: 1.4,
      );
      _paintPriceSeries(
        canvas,
        w,
        plotTop,
        plotH,
        slotW,
        series: pair.min,
        color: bot,
        strokeWidth: 1.4,
      );
    }
  }

  /// 按 K0 下标连价序列（null 段断开；十字 asOf 时右侧 x>asOf 不画）。
  void _paintPriceSeries(
    Canvas canvas,
    double w,
    double plotTop,
    double plotH,
    double slotW, {
    required List<double?> series,
    required Color color,
    double strokeWidth = 1.2,
    /// 非空则按该 pattern 画虚线（如 [4,3]）；空/null 为实线。
    List<double>? dashPattern,
  }) {
    final paint = Paint()
      ..color = color
      ..strokeWidth = strokeWidth
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;
    final maxX = segAsOf ?? (bars.isEmpty ? -1 : bars.last.idx);
    Offset? prev;
    for (var i = 0; i < bars.length && i < series.length; i++) {
      final idx = bars[i].idx;
      // 十字开启：右侧(idx>asOf)不画，与蜡烛/成交量同构
      if (idx > maxX) {
        prev = null;
        continue;
      }
      final v = series[i];
      if (v == null) {
        prev = null;
        continue;
      }
      if (idx < viewport.viewXMin - 1 || idx > viewport.viewXMax + 1) {
        prev = null;
        continue;
      }
      final pt = Offset(
        _barCenterX(idx, w, slotW),
        priceRange.yOf(v, plotTop, plotH),
      );
      if (prev != null) {
        if (dashPattern == null || dashPattern.isEmpty) {
          canvas.drawLine(prev, pt, paint);
        } else {
          _drawPatternLine(canvas, prev, pt, paint, dashPattern);
        }
      }
      prev = pt;
    }
  }

  /// 主图 Kn布林带（MID/UP/DOWN）。
  void _drawBoll(
    Canvas canvas,
    double w,
    double plotTop,
    double plotH,
    double slotW,
    int kn,
  ) {
    if (bars.isEmpty) return;
    final asOf = segAsOf;
    final BollK0Series boll = mathFreezeStore?.boll(kn) ??
        computeBollForLevel(
          displayKn: kn,
          bars: bars,
          levels: asOf != null
              ? (zsAsOfBundle?.levels ?? const <LevelBundle>[])
              : levels,
          n: mathIndicatorConfig.bollN,
          asOf: asOf,
        );
    final midColor = ChartLevelLineStyle.colorForDisplayKn(kn);
    final upperColor = IndicatorLinePalette.bandUpper(midColor);
    final lowerColor = IndicatorLinePalette.bandLower(midColor);
    // 布林线型签名：中轨实线、上轨实线、下轨虚线（与唐奇安完全不同的签名）
    _paintPriceSeries(
      canvas,
      w,
      plotTop,
      plotH,
      slotW,
      series: boll.mid,
      color: midColor,
      strokeWidth: 1.4,
      dashPattern: LegendDash.solid,
    );
    _paintPriceSeries(
      canvas,
      w,
      plotTop,
      plotH,
      slotW,
      series: boll.up,
      color: upperColor,
      strokeWidth: 1.0,
      dashPattern: LegendDash.solid,
    );
    _paintPriceSeries(
      canvas,
      w,
      plotTop,
      plotH,
      slotW,
      series: boll.down,
      color: lowerColor,
      strokeWidth: 1.0,
      dashPattern: LegendDash.dash,
    );
  }

  /// 主图 Kn唐奇安通道（UP=窗口最高价最大 / MID=(UP+DOWN)/2 / DOWN=窗口最低价最小）。
  void _drawDonchian(
    Canvas canvas,
    double w,
    double plotTop,
    double plotH,
    double slotW,
    int kn,
  ) {
    if (bars.isEmpty) return;
    final asOf = segAsOf;
    final DonchianK0Series don = mathFreezeStore?.donchian(kn) ??
        computeDonchianForLevel(
          displayKn: kn,
          bars: bars,
          levels: asOf != null
              ? (zsAsOfBundle?.levels ?? const <LevelBundle>[])
              : levels,
          n: mathIndicatorConfig.donchianN,
          asOf: asOf,
        );
    final midColor = ChartLevelLineStyle.colorForDisplayKn(kn);
    final upperColor = IndicatorLinePalette.bandUpper(midColor);
    final lowerColor = IndicatorLinePalette.bandLower(midColor);
    // 唐奇安线型签名：中轨长虚线、上轨点虚线、下轨实线
    // （与布林「中实/上实/下虚」完全不同，三类通道一眼可分）
    _paintPriceSeries(
      canvas,
      w,
      plotTop,
      plotH,
      slotW,
      series: don.mid,
      color: midColor,
      strokeWidth: 1.4,
      dashPattern: LegendDash.longDash,
    );
    _paintPriceSeries(
      canvas,
      w,
      plotTop,
      plotH,
      slotW,
      series: don.up,
      color: upperColor,
      strokeWidth: 1.0,
      dashPattern: LegendDash.dotDash,
    );
    _paintPriceSeries(
      canvas,
      w,
      plotTop,
      plotH,
      slotW,
      series: don.down,
      color: lowerColor,
      strokeWidth: 1.0,
      dashPattern: LegendDash.solid,
    );
  }

  /// 主图 Kn回归通道（父层连线绑定）：基准 = 父层 K{n+1}连线最后一段，
  /// 中轨=该区间内样本收盘价最小二乘回归线，上下轨 = 中轨 ± k×残差总体标准差。
  /// **全部读十字信息同一入口**：历史轨迹读 `regress_hist_*`（逐柱「当时那一段」，
  /// 与三极/贴合线同范式：实线、段变断线），当前通道读 `regress_mid/up/down`（虚线）。
  void _drawRegressionChannel(
    Canvas canvas,
    double w,
    double plotTop,
    double plotH,
    double slotW,
    int kn,
  ) {
    if (bars.isEmpty) return;
    final mid = <double?>[];
    final up = <double?>[];
    final down = <double?>[];
    final spans = <int>[];
    final hMid = <double?>[];
    final hUp = <double?>[];
    final hDown = <double?>[];
    final hSpans = <int>[];
    for (final b in bars) {
      final sub = featureLookup.at(b.idx)?['sub'];
      double? numOf(String key) {
        final v = sub is Map ? sub[key] : null;
        return v is num ? v.toDouble() : null;
      }

      int spanOf(String key) {
        final v = sub is Map ? sub[key] : null;
        return v is int ? v : -1;
      }

      mid.add(numOf('regress_mid_$kn'));
      up.add(numOf('regress_up_$kn'));
      down.add(numOf('regress_down_$kn'));
      spans.add(spanOf('regress_span_$kn'));
      hMid.add(numOf('regress_hist_mid_$kn'));
      hUp.add(numOf('regress_hist_up_$kn'));
      hDown.add(numOf('regress_hist_down_$kn'));
      hSpans.add(spanOf('regress_hist_span_$kn'));
    }
    final style = ChartLevelLineStyle.forDisplayKn(kn);
    // 1) 历史轨迹：每段「当时那一段」的回归通道（实线，段变断线，贯穿全图）
    //    中轨最重；上下轨同实线、略淡，保证三条都在图上看得见。
    if (hMid.any((e) => e != null) ||
        hUp.any((e) => e != null) ||
        hDown.any((e) => e != null)) {
      _paintSlotTrajectory(
        canvas,
        w,
        plotTop,
        plotH,
        slotW,
        prices: hMid,
        spans: hSpans,
        color: style.color.withValues(alpha: 0.85),
        strokeWidth: 1.2,
      );
      if (hUp.any((e) => e != null) || hDown.any((e) => e != null)) {
        _paintSlotTrajectory(
          canvas,
          w,
          plotTop,
          plotH,
          slotW,
          prices: hUp,
          spans: hSpans,
          color: style.color.withValues(alpha: 0.55),
          strokeWidth: 1.0,
        );
        _paintSlotTrajectory(
          canvas,
          w,
          plotTop,
          plotH,
          slotW,
          prices: hDown,
          spans: hSpans,
          color: style.color.withValues(alpha: 0.55),
          strokeWidth: 1.0,
        );
      }
    }
    // 2) 当前通道：最后一段中轨 + 上下轨（虚线，与图例一致）
    if (mid.every((e) => e == null)) return;
    const lineDash = LegendDash.dash;
    _paintSlotTrajectory(
      canvas,
      w,
      plotTop,
      plotH,
      slotW,
      prices: mid,
      spans: spans,
      color: style.color.withValues(alpha: style.buildingAlpha),
      strokeWidth: style.buildingStrokeWidth,
      dashPattern: lineDash,
    );
    // 上下轨：同虚线、同宽，略淡作通道带（次级），但要能独立看见
    _paintSlotTrajectory(
      canvas,
      w,
      plotTop,
      plotH,
      slotW,
      prices: up,
      spans: spans,
      color: style.color.withValues(alpha: style.buildingAlpha * 0.8),
      strokeWidth: style.buildingStrokeWidth,
      dashPattern: lineDash,
    );
    _paintSlotTrajectory(
      canvas,
      w,
      plotTop,
      plotH,
      slotW,
      prices: down,
      spans: spans,
      color: style.color.withValues(alpha: style.buildingAlpha * 0.8),
      strokeWidth: style.buildingStrokeWidth,
      dashPattern: lineDash,
    );
  }

  /// 主图 Kn Demark：锚在 K0 最低价上方；多标记垂直排；买/卖与类型分色。
  void _drawDemarkMain(
    Canvas canvas,
    double w,
    double plotTop,
    double plotH,
    double slotW,
    int displayKn,
  ) {
    if (bars.isEmpty) return;
    final asOf = segAsOf;
    final DemarkK0Series demark = computeDemarkForLevel(
      displayKn: displayKn,
      bars: bars,
      levels: asOf != null
          ? (zsAsOfBundle?.levels ?? const <LevelBundle>[])
          : levels,
      config: mathIndicatorConfig,
      asOf: asOf,
    );
    final maxX = asOf ?? bars.last.idx;
    final fontSize = math.max(8.0, slotW * 0.45);
    final lineH = fontSize + 1.5;
    final tp = TextPainter(
      textAlign: TextAlign.center,
      textDirection: TextDirection.ltr,
    );
    for (var i = 0; i < bars.length && i < demark.marksAt.length; i++) {
      final raw = demark.marksAt[i];
      if (raw == null || raw.isEmpty) continue;
      final bar = bars[i];
      final x = bar.idx;
      if (x > maxX) continue;
      if (x < viewport.viewXMin - 1 || x > viewport.viewXMax + 1) continue;
      final marks = BarFeatureLookup.orderDemarkMarksForPaint(raw);
      final cx = _barCenterX(x, w, slotW);
      // 锚 K0 最低价，文字自低点向上叠
      var y = priceRange.yOf(bar.low, plotTop, plotH) - 2;
      for (final m in marks) {
        final isComplete = m.type == 'complete';
        tp.text = TextSpan(
          text: BarFeatureLookup.formatDemarkMark(m),
          style: TextStyle(
            color: _demarkMarkColor(m),
            fontSize: isComplete ? fontSize + 0.5 : fontSize,
            fontWeight: isComplete || m.type == 'setup'
                ? FontWeight.w700
                : FontWeight.w500,
          ),
        );
        tp.layout();
        y -= tp.height;
        tp.paint(canvas, Offset(cx - tp.width / 2, y));
        y -= (lineH - tp.height).clamp(0.0, lineH);
      }
    }
  }

  /// Demark：买(dir<0)红系、卖(dir>0)绿系；完成信号最醒目；countdown 换档区分。
  Color _demarkMarkColor(DemarkMark m) {
    final isBuy = m.dir < 0;
    if (m.type == 'complete') {
      return isBuy ? AppPalette.rgb(0xFFB91C1C) : AppPalette.rgb(0xFF15803D);
    }
    if (m.type == 'setup') {
      return isBuy ? AppPalette.rgb(0xFFDC2626) : AppPalette.rgb(0xFF16A34A);
    }
    return isBuy ? AppPalette.rgb(0xFFF97316) : AppPalette.rgb(0xFF0D9488);
  }

  /// 主图 Kn趋势线（父段内支撑/压力；子线层同号）。方案B：kn==displayKn。
  void _drawTrendLine(
    Canvas canvas,
    double w,
    double plotTop,
    double plotH,
    double slotW,
    int kn,
  ) {
    if (kn < 0 || bars.isEmpty) return;
    final displayKn = kn;
    final asOf = segAsOf;
    // 十字 asOf：只认 asOfBundle（失败=空，禁末态）
    final lv = asOf != null
        ? (zsAsOfBundle?.levels ?? const <LevelBundle>[])
        : levels;
    final rays = selectFxExtendRays(
      calcTrendLineGroupsForLevel(
        displayKn: displayKn,
        levels: lv,
        asOf: asOf,
      ),
      focusX: asOf,
    );
    for (final ray in rays) {
      _paintFxExtendRay(
        canvas,
        w,
        plotTop,
        plotH,
        slotW,
        ray: ray,
        displayKn: displayKn,
      );
    }
  }

  /// 主图 K{n}底极贴合线（父段内底极点拟合；子线层同号）。方案B：kn==displayKn。
  void _drawFxBottomSnug(
    Canvas canvas,
    double w,
    double plotTop,
    double plotH,
    double slotW,
    int kn,
  ) {
    if (kn < 0 || bars.isEmpty) return;
    final displayKn = kn;
    final asOf = segAsOf;
    final lv = asOf != null
        ? (zsAsOfBundle?.levels ?? const <LevelBundle>[])
        : levels;
    final k0 = asOf != null
        ? (zsAsOfBundle?.k0Confirms ?? const <K0ConfirmSignal>[])
        : k0ConfirmSignals;

    // 1) 历史轨迹：直接读十字信息同一入口（featureLookup）的贴合线槽位，有值必画
    final prices = <double?>[];
    final spans = <int>[];
    for (final b in bars) {
      final sub = featureLookup.at(b.idx)?['sub'];
      final p = sub is Map ? sub['fx_bottom_snug_price_$displayKn'] : null;
      final sp = sub is Map ? sub['fx_bottom_snug_span_$displayKn'] : null;
      prices.add(p is num ? p.toDouble() : null);
      spans.add(sp is int ? sp : -1);
    }
    _paintSnugTrajectory(
      canvas,
      w,
      plotTop,
      plotH,
      slotW,
      prices: prices,
      spans: spans,
      displayKn: displayKn,
    );

    // 2) 当前动态贴合线：点虚线
    final rays = selectFxExtendRays(
      calcBottomSnugGroupsForLevel(
        displayKn: displayKn,
        bars: bars,
        k0Confirms: k0,
        levels: lv,
        asOf: asOf,
      ),
      focusX: asOf,
    );
    for (final ray in rays) {
      _paintFxSnugRay(
        canvas,
        w,
        plotTop,
        plotH,
        slotW,
        ray: ray,
        displayKn: displayKn,
      );
    }
  }

  /// 主图 K{n}顶极贴合线（父段内顶极点拟合；子线层同号）。方案B：kn==displayKn。
  void _drawFxTopSnug(
    Canvas canvas,
    double w,
    double plotTop,
    double plotH,
    double slotW,
    int kn,
  ) {
    if (kn < 0 || bars.isEmpty) return;
    final displayKn = kn;
    final asOf = segAsOf;
    final lv = asOf != null
        ? (zsAsOfBundle?.levels ?? const <LevelBundle>[])
        : levels;
    final k0 = asOf != null
        ? (zsAsOfBundle?.k0Confirms ?? const <K0ConfirmSignal>[])
        : k0ConfirmSignals;

    // 1) 历史轨迹：直接读十字信息同一入口（featureLookup）的贴合线槽位，有值必画
    final prices = <double?>[];
    final spans = <int>[];
    for (final b in bars) {
      final sub = featureLookup.at(b.idx)?['sub'];
      final p = sub is Map ? sub['fx_top_snug_price_$displayKn'] : null;
      final sp = sub is Map ? sub['fx_top_snug_span_$displayKn'] : null;
      prices.add(p is num ? p.toDouble() : null);
      spans.add(sp is int ? sp : -1);
    }
    _paintSnugTrajectory(
      canvas,
      w,
      plotTop,
      plotH,
      slotW,
      prices: prices,
      spans: spans,
      displayKn: displayKn,
    );

    // 2) 当前动态贴合线：点虚线
    final rays = selectFxExtendRays(
      calcTopSnugGroupsForLevel(
        displayKn: displayKn,
        bars: bars,
        k0Confirms: k0,
        levels: lv,
        asOf: asOf,
      ),
      focusX: asOf,
    );
    for (final ray in rays) {
      _paintFxSnugRay(
        canvas,
        w,
        plotTop,
        plotH,
        slotW,
        ray: ray,
        displayKn: displayKn,
      );
    }
  }

  /// 极贴合线：自首个同型极点沿拟合斜率画到 asOf（步进末根或十字）；不向视口右缘外推。
  void _paintFxSnugRay(
    Canvas canvas,
    double w,
    double plotTop,
    double plotH,
    double slotW, {
    required FxExtendRay ray,
    required int displayKn,
  }) {
    if (bars.isEmpty) return;
    final effectiveAsOf = segAsOf ?? bars.last.idx;
    if (effectiveAsOf < ray.x0.round()) return;

    final style = ChartLevelLineStyle.forDisplayKn(displayKn);
    final paint = Paint()
      ..color = style.color.withValues(alpha: style.buildingAlpha)
      ..strokeWidth = style.buildingStrokeWidth
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round;

    const dotDash = <double>[1, 3];
    final endX = effectiveAsOf.toDouble();
    final endY = ray.y0 + ray.slope * (endX - ray.x0);
    final sx = _barCenterX(ray.x0.round(), w, slotW);
    final sy = priceRange.yOf(ray.y0, plotTop, plotH);
    final ex = _barCenterX(endX.round(), w, slotW);
    final ey = priceRange.yOf(endY, plotTop, plotH);
    _drawPatternLine(
      canvas,
      Offset(sx, sy),
      Offset(ex, ey),
      paint,
      dotDash,
    );
  }

  /// 画延伸射线：可选弦 (x1,y1)→(x0,y0)，再自 (x0,y0) 外推。
  /// 十字 asOf：右端截到 asOf 柱心（与蜡烛/均线同构，不向未来画）；无十字仍到视口右缘。
  void _paintFxExtendRay(
    Canvas canvas,
    double w,
    double plotTop,
    double plotH,
    double slotW, {
    required FxExtendRay ray,
    required int displayKn,
  }) {
    final style = ChartLevelLineStyle.forDisplayKn(displayKn);
    final paint = Paint()
      ..color = style.color.withValues(alpha: style.buildingAlpha)
      ..strokeWidth = style.buildingStrokeWidth
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round;

    final asOf = segAsOf;
    // 锚点已在 asOf 右侧：整条不画
    if (asOf != null && ray.x0 > asOf) return;

    // 延伸组统一点线：与虚拟连线（短虚线）区分，与图例共用 LegendDash.extendDot
    const dotDash = LegendDash.extendDot;

    // 弦：左锚 → 右锚（左锚若越过 asOf 则跳过弦，只画开口）
    if (ray.x1 != null &&
        ray.y1 != null &&
        (asOf == null || ray.x1! <= asOf)) {
      final ax = _barCenterX(ray.x1!.round(), w, slotW);
      final ay = priceRange.yOf(ray.y1!, plotTop, plotH);
      final bx = _barCenterX(ray.x0.round(), w, slotW);
      final by = priceRange.yOf(ray.y0, plotTop, plotH);
      _drawPatternLine(
        canvas,
        Offset(ax, ay),
        Offset(bx, by),
        paint,
        dotDash,
      );
    }

    // 向右外推：无十字→视口右缘；有 asOf→截到 asOf
    final viewEnd = viewport.xToIndex(w - KlineViewport.padR, w);
    final endBarF =
        asOf != null ? math.min(viewEnd, asOf.toDouble()) : viewEnd;
    if (endBarF <= ray.x0) return;
    final endPrice = ray.y0 + ray.slope * (endBarF - ray.x0);
    final sx = _barCenterX(ray.x0.round(), w, slotW);
    final sy = priceRange.yOf(ray.y0, plotTop, plotH);
    final ex = asOf != null
        ? _barCenterX(endBarF.round(), w, slotW)
        : (w - KlineViewport.padR);
    final ey = priceRange.yOf(endPrice, plotTop, plotH);
    _drawPatternLine(
      canvas,
      Offset(sx, sy),
      Offset(ex, ey),
      paint,
      dotDash,
    );
  }

  /// 主图 Kn中枢框：强制消费 Rust zs_* JSON（K0=分钟K段；Kn=连线段）。
  /// 自定义：框内斜线填充，与「Kn合并」纯色半透明框区分（全层同构）。
  void _drawZSOnMainChart(
    Canvas canvas,
    double w,
    double plotTop,
    double plotH,
    double barW,
    double slotW,
    int kn,
  ) {
    final frames = computeZsFramesAtAsOf(
      kn: kn,
      combineFrames: combineFrames,
      levels: levels,
      barFeatures: barFeatures,
      asOf: zsAsOfBundle != null ? segAsOf : null,
      bars: bars,
      truncationCheck: truncationCheck,
      zsK0Frames: zsK0Frames,
      asOfBundle: zsAsOfBundle,
    );
    if (frames.isEmpty) return;

    final style = ChartLevelLineStyle.forZS(kn);
    final stroke = Paint()
      ..color = style.color.withValues(alpha: 0.9)
      ..strokeWidth = 1.4
      ..style = PaintingStyle.stroke;
    final hatch = Paint()
      ..color = style.color.withValues(alpha: 0.82)
      ..strokeWidth = 1.6
      ..style = PaintingStyle.stroke;
    // 自定义：中枢框填充加深，与合并框半透明纯色更易辨
    final wash = Paint()..color = style.color.withValues(alpha: 0.22);

    for (var i = 0; i < frames.length; i++) {
      final f = frames[i];
      if (f.x2 < viewport.viewXMin - 1 || f.x1 > viewport.viewXMax + 1) {
        continue;
      }
      final (xLeft, xRight) = _combineFrameHSpan(f.x1, f.x2, w, slotW, barW);
      final yHigh = priceRange.yOf(f.high, plotTop, plotH);
      final yLow = priceRange.yOf(f.low, plotTop, plotH);
      var top = math.min(yHigh, yLow);
      var bottom = math.max(yHigh, yLow);
      if ((bottom - top).abs() < 3.0) {
        final mid = (top + bottom) / 2;
        top = mid - 1.5;
        bottom = mid + 1.5;
      }

      final rect = Rect.fromLTRB(
        math.min(xLeft, xRight),
        top,
        math.max(xLeft, xRight),
        bottom,
      );
      // 浅底 + 斜线填充（与合并框纯色区分）
      canvas.drawRect(rect, wash);
      _fillHatchRect(canvas, rect, hatch);
      // 虚实线跟 is_sure：确认离开定型→实线；动态离开/末开放→虚线（禁未来）
      // 只画框，不画「Kn中枢xx」文字（与 tooltip「Kn中枢」对齐、减遮挡）
      final useDash = !f.isSure && showBuildingDash;
      if (useDash) {
        _strokeDashedRect(canvas, rect, stroke, const [4, 4]);
      } else {
        canvas.drawRect(rect, stroke);
      }
    }
  }

  /// Kn中枢框内斜线填充（自定义图形，区分合并框；加深便于辨认）。
  void _fillHatchRect(Canvas canvas, Rect rect, Paint paint) {
    if (rect.width < 1 || rect.height < 1) return;
    canvas.save();
    canvas.clipRect(rect);
    const step = 5.0;
    final start = rect.left - rect.height;
    for (var x = start; x < rect.right; x += step) {
      canvas.drawLine(
        Offset(x, rect.bottom),
        Offset(x + rect.height, rect.top),
        paint,
      );
    }
    canvas.restore();
  }

  /// Kn 单元线（淡色底层，仿K1 bar [_drawK1Candles]）。
  void _drawLevelUnitCandles(
    Canvas canvas,
    double w,
    double plotTop,
    double plotH,
    double barW,
    double slotW,
    List<LevelUnitBarView> views, {
    required int displayKn,
    bool faint = false,
  }) {
    if (views.isEmpty) return;
    // 动态 K（构建中 / 未确认）**一律虚线外框**，与 K1 同一条；单根也照画。
    // 2026-12-03：K2/K3 单元跨度大（一根跨几十根 K0），0x38 淡底几乎看不见，
    // 用户反馈「K3 的 K 线没画出来」。提到 0x66：仍弱于主图 K1，但填色与影线可辨。
    final upBody = faint ? AppPalette.rgb(0x66E53935) : AppPalette.rgb(0x88E53935);
    final dnBody = faint ? AppPalette.rgb(0x6626A69A) : AppPalette.rgb(0x8826A69A);
    final upFrame = AppPalette.rgb(0xFFE53935);
    final dnFrame = AppPalette.rgb(0xFF26A69A);
    final bodyFillPaint = Paint();
    final wickPaint = Paint()..style = PaintingStyle.fill;
    final framePaint = Paint();

    for (final v in views) {
      if (v.viewX2 < viewport.viewXMin - 1 || v.viewX1 > viewport.viewXMax + 1) {
        continue;
      }
      final (left, right) = _levelUnitBarHSpan(v, w, slotW, barW);
      final cx = (left + right) / 2;
      final spanW = math.max(2.0, right - left);
      final isUp = v.isUp;

      final yH = priceRange.yOf(v.high, plotTop, plotH);
      final yL = priceRange.yOf(v.low, plotTop, plotH);
      final yO = priceRange.yOf(v.open, plotTop, plotH);
      final yC = priceRange.yOf(v.close, plotTop, plotH);
      final rect = _knCandleBodyRect(left, spanW, yO, yC);
      // 四价全等（一段=一根 K）时影线与实体等高，兜一下避免影线倒挂
      final yWickHigh = math.min(yH, rect.top);
      final yWickLow = math.max(yL, rect.bottom);
      final building = _unitBarIsBuilding(
        confirmX: v.bar.confirmX,
        viewX2: v.viewX2,
        barIdx: v.bar.idx,
        barX1: v.bar.x1,
        barX2: v.bar.x2,
        unitLevelForActive: displayKn - 1,
      );
      final wickDash = ChartLevelLineStyle.forDisplayKn(displayKn).buildingDashPattern;
      final frameDashed = building && showBuildingDash;
      if (frameDashed) {
        _strokeWickDashFrame(
          canvas,
          cx: cx,
          bodyWidth: spanW,
          widthMult: _wickWidthMultForConfirmStep(
            confirmX: v.bar.confirmX,
            barIdx: v.viewX2,
          ),
          yHigh: yWickHigh,
          yLow: yWickLow,
          bodyTop: rect.top,
          bodyBottom: rect.bottom,
          color: isUp ? upFrame : dnFrame,
          fillColor: isUp ? upBody : dnBody,
          dashPattern: wickDash,
        );
      } else {
        _drawCandleWick(
          canvas,
          cx: cx,
          yHigh: yWickHigh,
          yLow: yWickLow,
          bodyTop: rect.top,
          bodyBottom: rect.bottom,
          bodyWidth: spanW,
          color: isUp ? upBody : dnBody,
          widthMult:
              _wickWidthMultForConfirmStep(confirmX: v.bar.confirmX, barIdx: v.viewX2),
          reuse: wickPaint,
        );
      }
      canvas.drawRect(
        _candleBodyFillRect(rect, dashed: frameDashed),
        bodyFillPaint..color = isUp ? upBody : dnBody,
      );
      _strokeUnitBarFrame(
        canvas,
        rect,
        color: isUp ? upFrame : dnFrame,
        dashed: frameDashed,
        dashPattern: wickDash,
        reuse: framePaint,
      );
    }
  }

  /// Kn 单元线横向半侧锚定（同 [_k1BarHSpan]）。
  (double left, double right) _levelUnitBarHSpan(
    LevelUnitBarView v,
    double w,
    double slotW,
    double barW,
  ) {
    var (left, right) = _combineFrameHSpan(v.viewX1, v.viewX2, w, slotW, barW);
    if (v.endAtLeftHalf) {
      right = math.min(right, _barCenterX(v.viewX2, w, slotW));
    }
    if (v.startAtRightHalf) {
      left = math.max(left, _barCenterX(v.viewX1, w, slotW));
    }
    if (right - left < 2.0) {
      final mid = (left + right) / 2;
      left = mid - 1.0;
      right = mid + 1.0;
    }
    return (left, right);
  }

  // Kn 合并框横向与 K0 / K1 同一条：直接走 [_combineFrameSpan]（框自身 x1/x2 +
  // 半侧标志），不再按 count 反查单元 view。

  /// 单层 N 段（方案B：level≥1）已冻结段 + 构建中段。
  /// 某层确认分型索引按 confirms 列表引用缓存在 State；
  /// 纯平移/缩放不重建索引，连线端点查找从 O(确认数) 降到 O(1)。
  Map<(int, int, int), LevelConfirm> _levelConfirmIndexFor(
    int level,
    List<LevelConfirm> confirms,
  ) {
    final cache = renderCache;
    if (cache == null) return buildLevelConfirmIndex(confirms);
    final hit = cache.levelConfirmIndex[level];
    if (hit != null && identical(hit.source, confirms)) return hit.index;
    final index = buildLevelConfirmIndex(confirms);
    cache.levelConfirmIndex[level] = (source: confirms, index: index);
    return index;
  }

  void _drawOneLevelLines(
    Canvas canvas,
    double w,
    double plotTop,
    double plotH,
    double slotW, {
    required LevelBundle bundle,
    required int tailIdx,
    bool skipSameFrame = false,
    _LevelLineGate? gate,
  }) {
    final level = bundle.level;
    if (level < 1) return;
    final confirmIndex = _levelConfirmIndexFor(level, bundle.confirms);
    final style = ChartLevelLineStyle.forDisplayKn(level);
    final paint = Paint()
      ..color = style.color
      ..strokeWidth = style.strokeWidth
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round;

    final segments = segAsOf != null
        ? _asOfSegmentsFor(level, segAsOf!)
        : bundle.segments;
    var segDrawn = 0;
    var segRej = 0;

    for (final seg in segments) {
      final begin = levelSegmentEndpoint(
        bars: bars,
        seg: seg,
        confirms: bundle.confirms,
        isBegin: true,
        confirmIndex: confirmIndex,
      );
      final end = levelSegmentEndpoint(
        bars: bars,
        seg: seg,
        confirms: bundle.confirms,
        isBegin: false,
        confirmIndex: confirmIndex,
      );
      if (begin == null || end == null) {
        segRej++;
        if (_dbgOn) {
          _dbgPipe('SEGNULL kn=$level idx=${seg.idx} bp=${seg.beginPoleX} '
              'ep=${seg.endPoleX} ec=${seg.endConfirmX}');
        }
        continue;
      }
      // 基础生成单元内只有单个合并框时，连线的两个端点不得同时落在同一个合并框内
      // （单个合并框内最多只允许一个端点，另一端点必须落在其他合并框里）
      if (!skipSameFrame) {
        if (gate != null) {
          if (!gate.acceptFrozen(begin.barIdx, end.barIdx)) {
            segRej++;
            if (_dbgOn) {
              _dbgPipe('SEGREJ kn=$level ${begin.barIdx}->${end.barIdx} '
                  'fa=${gate.framesOf(begin.barIdx)} fb=${gate.framesOf(end.barIdx)}');
            }
            continue;
          }
        } else if (_lineEndpointsInSameCombineFrame(
            begin.barIdx, end.barIdx, level)) {
          segRej++;
          continue; // 两端同框，禁止画这条线
        }
      }
      final xMin = math.min(begin.barIdx, end.barIdx);
      final xMax = math.max(begin.barIdx, end.barIdx);
      if (xMax < viewport.viewXMin - 1 || xMin > viewport.viewXMax + 1) {
        segRej++;
        continue;
      }
      final a = Offset(
        _barCenterX(begin.barIdx, w, slotW),
        priceRange.yOf(begin.price, plotTop, plotH),
      );
      final b = Offset(
        _barCenterX(end.barIdx, w, slotW),
        priceRange.yOf(end.price, plotTop, plotH),
      );
      _drawStyledSegmentLine(canvas, a, b, paint, style, building: false);
      segDrawn++;
    }
    if (_dbgOn) {
      _dbgPipe('SEG kn=$level asOf=${segAsOf ?? tailIdx} '
          'segs=${segments.length} drawn=$segDrawn rej=$segRej');
    }

    if (tailIdx >= 0) {
      // 最后一条已确认结构段的终点：构建线的起点不得早于它，否则会出现
      // 「上一框同一端点分出两条线」（段 366→388 与构建线 366→414 同起点，
      // 002003 K0 idx=423 用户反馈）。构建线只从段终点往后画。
      LevelLineEndpoint? lastSegEnd;
      if (segments.isNotEmpty) {
        lastSegEnd = levelSegmentEndpoint(
          bars: bars,
          seg: segments.last,
          confirms: bundle.confirms,
          isBegin: false,
          confirmIndex: confirmIndex,
        );
      }
      _drawBuildingLevelLine(
        canvas,
        w,
        plotTop,
        plotH,
        slotW,
        level: level,
        style: style,
        tailIdx: tailIdx,
        confirms: bundle.confirms,
        useLegacyK1Analysis: false,
        skipSameFrame: skipSameFrame,
        gate: gate,
        lastSegEnd: lastSegEnd,
        lastSegDir: segments.isEmpty ? 0 : segments.last.dir,
      );
    }
  }

  /// 按层级样式画K1连线（实线或 pattern 虚线）。
  void _drawStyledSegmentLine(
    Canvas canvas,
    Offset a,
    Offset b,
    Paint paint,
    ChartLevelLineStyle style, {
    required bool building,
  }) {
    if (building) {
      final p = Paint()
        ..color = style.color.withValues(alpha: style.buildingAlpha)
        ..strokeWidth = style.buildingStrokeWidth
        ..style = PaintingStyle.stroke
        ..strokeCap = StrokeCap.round;
      _drawPatternLine(canvas, a, b, p, style.buildingDashPattern);
      return;
    }
    if (style.frozenDashPattern == null) {
      canvas.drawLine(a, b, paint);
    } else {
      _drawPatternLine(canvas, a, b, paint, style.frozenDashPattern!);
    }
  }

  /// 构建中 N 段虚线：动态 KN 虚拟单元当确认段画虚线（确认纠正/改实线；全层同构）。
  void _drawBuildingLevelLine(
    Canvas canvas,
    double w,
    double plotTop,
    double plotH,
    double slotW, {
    required int level,
    required ChartLevelLineStyle style,
    required int tailIdx,
    required List<LevelConfirm> confirms,
    required bool useLegacyK1Analysis,
    bool skipSameFrame = false,
    _LevelLineGate? gate,
    LevelLineEndpoint? lastSegEnd,
    int lastSegDir = 0,
  }) {
    if (bars.isEmpty || tailIdx < 0 || tailIdx >= bars.length) return;
    // 二元素未盖章阶段：构建中虚线让位给首连线逻辑（2026-11-24 口径，全层同构）。
    if (_preFirstTwoElementPending(level)) return;

    // 派生缓存：纯平移/缩放时数据、asOf、层级都没变，直接复用上一帧的线。
    final pinFrames = _displayCombineFrames(level);
    final cache = renderCache;
    final levelCacheKey = (
      bars,
      levels,
      combineFrames,
      k1CombineFrames,
      k1Analysis,
      barFeatures,
      k0ConfirmSignals,
      judgmentHistoryByKn[level],
      _displayJudgmentEvents[level],
      pinFrames,
      _poleUnitsOfLevel(level),
      level,
      tailIdx,
      stepIdx,
      earlyDynamicUnit,
      truncationCheck,
      defaultK0Policy,
      preFirstFractalMode,
      useLegacyK1Analysis,
      useLegacyK1Analysis ? k1Analysis : confirms,
      lastSegEnd?.barIdx,
      lastSegEnd?.price,
    );
    final cachedLines = cache?.buildingLevelLines[level];
    if (cachedLines != null && cachedLines.key == levelCacheKey) {
      _paintDisplayBuildingLines(
        canvas,
        w,
        plotTop,
        plotH,
        slotW,
        lines: cachedLines.lines,
        style: style,
        displayKn: level,
        skipSameFrame: skipSameFrame,
        gate: gate,
        clipBeginTo: lastSegEnd,
        lastSegDir: lastSegDir,
      );
      return;
    }

    List<LevelConfirm> levelConfirms = confirms;
    if (useLegacyK1Analysis && confirms.isEmpty) {
      levelConfirms = [
        for (final c in k1Analysis.k1Confirms)
          if (c.x <= tailIdx && (c.fx == 'TOP' || c.fx == 'BOTTOM'))
            LevelConfirm(
              x: c.x,
              fx: c.fx,
              value: c.value,
              fractalX1: c.fractalX1,
              fractalX2: c.fractalX2,
              fractalHigh: c.fractalHigh,
              fractalLow: c.fractalLow,
            ),
      ];
    }

    // 与动态 KN 合并框同输入
    final List<K1Bar> virtualUnits;
    final Set<int> frozenIdx;
    if (useLegacyK1Analysis) {
      // 旧 K1Analysis 回退：无 levels 时用已确认 k1Lines 当冻 + 无进行中则无虚线单元
      virtualUnits = [
        for (final seg in k1Analysis.k1Lines)
          if (seg.endX <= tailIdx)
            K1Bar(
              idx: seg.idx,
              dir: seg.dir,
              x1: seg.beginX < seg.endX ? seg.beginX : seg.endX,
              x2: seg.beginX > seg.endX ? seg.beginX : seg.endX,
              open: seg.beginPrice,
              high: math.max(seg.beginPrice, seg.endPrice),
              low: math.min(seg.beginPrice, seg.endPrice),
              close: seg.endPrice,
              confirmX: seg.endX,
            ),
      ];
      // 旧路径无进行中动态单元：全部当冻结，虚线跳过（实线已画）
      frozenIdx = {for (final u in virtualUnits) u.idx};
    } else {
      // 构建中 N 段 = 本层（level）自己的进行中段；虚拟单元取 level 自身的
      // 冻段+active（与 _drawOneLevelLines 的实线同源）。
      // 层级早生成开启时，本层还没有确认段也接收预锚单元，用来补首分型前虚线；
      // 开关关闭时不接收，保持经典口径。
      virtualUnits = asOfLevelVirtualK1Bars(
        levels: levels,
        barFeatures: barFeatures,
        level: level,
        asOf: tailIdx,
        includeBuilding: true,
        includePreAnchor: earlyDynamicUnit,
      );
      frozenIdx = {
        for (final s in _asOfSegmentsFor(level, tailIdx))
          s.idx,
      };
    }

    // 展示轨首框已盖二元素章、但仍处首分型前（beforeFirstStandardFx）时，
    // 连线极点必须与合并框同源：只用展示轨重放事件，不混入引擎确认 /
    // 累积历史（二者走 Rust 原始单元，首框经高高/低低合并后与展示轨不一致，
    // 例：默认数据 asOf=47 K3 首框 0..30 极值 (4,10.47)，引擎确认链却把
    // 起点推到 (30,10.41)）。展示轨首分型正式成立后恢复原口径。全层同构。
    final displayPreFirstPair =
        !useLegacyK1Analysis && _displayPreFirstPairStamped(level);
    final dispEvents = displayPreFirstPair
        ? (_displayJudgmentEvents[level] ?? const <FractalJudgmentEvent>[])
        : const <FractalJudgmentEvent>[];
    final useDisplayPoles = displayPreFirstPair && dispEvents.isNotEmpty;
    final List<FractalJudgmentEvent> poleJudgments;
    if (useDisplayPoles) {
      poleJudgments = dispEvents;
      levelConfirms = const <LevelConfirm>[];
    } else {
      final liveJudgments = collectFractalJudgmentEvents(
        kn: level,
        bars: bars,
        levels: levels,
        barFeatures: barFeatures,
        asOf: tailIdx,
        truncationCheck: truncationCheck,
      );
      // 顶点只增不减：极点来源 = 累积判定历史 ∪ 展示轨重放事件；皆空退回当步重放。
      poleJudgments =
          _poleJudgmentEvents(level, liveFallback: () => liveJudgments);
    }
    // S4 信号：展示轨首框是否仍处「首分型前」（beforeFirstStandardFx true→false 即正式成立）
    _logOpenTipMultiUnstampedFrames(level, pinFrames);
    final beforeFirstStdFx =
        pinFrames.isNotEmpty && pinFrames.first.beforeFirstStandardFx;
    var freshLines = computeDisplayBuildingLines(
      bars: bars,
      asOf: tailIdx,
      virtualUnits: virtualUnits,
      frozenIdx: frozenIdx,
      levelConfirms: levelConfirms,
      liveJudgments: poleJudgments,
      // K1：第一段（顶分型前最低点 → 顶分型最高点）保持虚线。
      seedBeforeFirstPoleSolid: level != 1,
      // 2026-12-05 用户确认：顶点只认展示轨盖章框，极点取框内极值；
      // 相邻两只盖章框之间有且仅有一条线（与画框同源，不看引擎 poleX）。
      displayFrames: pinFrames,
      poleUnits: _poleUnitsOfLevel(level),
      refineUnitEndpointToFirstBar: true,
    );
    // 起点早于「最后一条结构段终点」的构建线，一律从段终点起画：
    // 否则它与那条结构段共享同一端点，画面上就是从同一点分叉出两条线。
    // 终点价沿用原线（当前极值），不用段终点的价。
    // 2026-12-05 口径：只裁**开口段**；历史构建线一律保留（是否与结构段重复
    // 交给 gate 的「同一对端点只画一次」），见 _clipBuildingLinesAfterSegEnd。
    if (lastSegEnd != null) {
      freshLines = [
        for (final l in freshLines)
          if (l.isOpenTip &&
              l.begin.barIdx < lastSegEnd.barIdx &&
              l.end.barIdx > lastSegEnd.barIdx)
            DisplayBuildingLine(
              begin: lastSegEnd,
              end: l.end,
              dir: l.end.price >= lastSegEnd.price ? 1 : -1,
              unitIdx: l.unitIdx,
              anchorX: lastSegEnd.barIdx,
              corrected: l.corrected,
              beginSrc: 'confirm',
              endSrc: l.endSrc,
              asSolid: l.asSolid,
              isOpenTip: l.isOpenTip,
            )
          else
            l,
      ];
    }
    // 展示轨盖章框口径（2026-12-05 用户确认）：顶点由「盖章框序列 + 框内极值」
    // 唯一确定，不存在引擎极点漂移，**不再走钉住链**——钉住链的
    // _normalizeChainByFrames / _stitchByFrames 会按当步帧把顶点重定位，
    // 正是「顶点被偷偷换掉」的入口。钉住仓同时清空，避免残留旧几何。
    final List<DisplayBuildingLine> lines;
    if (pinFrames.isNotEmpty) {
      displayBuildingPin.sync(
        '${bars.isEmpty ? '' : bars.first.timeText}|'
        '${earlyDynamicUnit ? 1 : 0}|${preFirstFractalMode.name}|'
        '${truncationCheck ? 1 : 0}',
        tailIdx,
      );
      displayBuildingPin.byKn.remove(level);
      lines = List<DisplayBuildingLine>.of(freshLines);
    } else {
      lines = _mergeDisplayBuildingPin(
        level: level,
        asOf: tailIdx,
        virtualUnits: virtualUnits,
        frozenIdx: frozenIdx,
        beforeFirstStdFx: beforeFirstStdFx,
        judgments: poleJudgments,
        frames: pinFrames,
        fresh: freshLines,
      );
    }
    cache?.buildingLevelLines[level] = (key: levelCacheKey, lines: lines);
    // 默认关闭；打开也只在缓存未命中（数据/asOf 变化）时记录一次，不再每帧拼串。
    if (MsgHistory.debugBuildingLinesRuntimeEnabled) {
      MsgHistory.instance.appendDisplayBuildingLinesRuntime(
        kn: level,
        asOf: tailIdx,
        virtualUnits: virtualUnits,
        frozenIdx: frozenIdx,
        lines: lines,
        liveJudgments: poleJudgments,
      );
    }
    _paintDisplayBuildingLines(
      canvas,
      w,
      plotTop,
      plotH,
      slotW,
      lines: lines,
      style: style,
      displayKn: level,
      skipSameFrame: skipSameFrame,
      gate: gate,
      clipBeginTo: lastSegEnd,
      lastSegDir: lastSegDir,
    );
  }

  /// 构建中连线顶点只增不减（2026-12-01 用户确认）。
  ///
  /// 触发点：某层 `useDisplayPoles` 由开变关——首分型正式成立、展示轨极点数
  /// 归零那一步（002003 1m K1 idx=134）。此前画到屏幕上的折线钉住不动，只在
  /// 末端之后续画；候选链里结构位置更早的极点（idx=134 的 44/104/117）不再
  /// 重画，避免「收口移位 + 起点跳变 + 凭空多一条虚线」。
  ///
  /// 缓存放在 [displayBuildingPin]：painter 每次 build 重建，实例字段活不过一步。
  /// 数据换套 / 步进回退 / 步进跳跃时按 token + asOf 自动清空，不携带未来数据。
  ///
  /// 判定链（2026-12-01 用户确认）：每步比对，不再依赖 `useDisplayPoles` 翻转。
  /// 合法整链 rebase 只有两类——S4 首分型正式成立（beforeFirstStandardFx 由 true 变 false）、
  /// S9 截断章首次出现；其余一步一比对，只拦「塌顶点」：
  /// 中间顶点被一整条**含 confirm 端点**的段跨过（S7），
  /// 跨过段两端都不是 confirm 的属于同向判断向右推进（S8），放行；
  /// 该区间已被冻结单元接管（S10）也放行。
  List<DisplayBuildingLine> _mergeDisplayBuildingPin({
    required int level,
    required int asOf,
    required List<K1Bar> virtualUnits,
    required Set<int> frozenIdx,
    required bool beforeFirstStdFx,
    required List<FractalJudgmentEvent> judgments,
    required List<KlineCombineFrame> frames,
    required List<DisplayBuildingLine> fresh,
  }) {
    // 只认「数据集 + 口径」：bars 会随 asOf 增长，不能进 token（否则每步都被清）。
    final token = '${bars.isEmpty ? '' : bars.first.timeText}|'
        '${earlyDynamicUnit ? 1 : 0}|${preFirstFractalMode.name}|'
        '${truncationCheck ? 1 : 0}';
    final store = displayBuildingPin;
    store.sync(token, asOf);

    // S4 不再整链 rebase：首分型正式成立与 S3（useDisplayPoles 由开变关）是同一事件，
    // 语义是「钉住已画几何」，不是换链。实测按 rebase 处理会回归 2026-12-01 K1 idx=134
    // 的修复（fresh 会把 44/104/117 那条更早的结构链重新画出来）。
    // 这里只留信号记录，供调试日志对照。
    final lastBf = store.lastBeforeFirstStdByKn[level];
    store.lastBeforeFirstStdByKn[level] = beforeFirstStdFx;
    if (lastBf == true && !beforeFirstStdFx) {
      MsgHistory.instance.append(
        '【调试·钉住链阶段】kn=$level asOf=$asOf 首分型正式成立（保留已画几何，不换链）',
      );
    }

    // S9：截断章首次出现 → 整链 rebase 一次（同一章只放一次，避免反复重置）
    var rebaseS9 = false;
    for (final j in judgments) {
      if (!j.truncated) continue;
      final key = '$level|${j.x}|${j.fx}|${j.fractalX1}|${j.fractalX2}';
      if (store.rebaseKeys.add(key)) rebaseS9 = true;
    }

    if (rebaseS9) {
      store.byKn[level] = List<DisplayBuildingLine>.of(fresh);
      store.stuckStreakByKn[level] = 0;
      store.lastEatenByKn[level] = '';
      return List<DisplayBuildingLine>.of(fresh);
    }

    // 口径（2026-12-03 用户明确 · 全层同构）：只有相邻两只合并框可以互连框内极值。
    // 落地为「每只合并框最多贡献一个顶点」：候选链里同一只框内的多余顶点直接丢掉，
    // 框外那一侧的几何照旧；这样一条线两端必然落在相邻两框，不依赖具体数据形态。
    final freshN = _normalizeChainByFrames(fresh, frames);

    final pinned = store.byKn[level];
    if (pinned == null || pinned.isEmpty) {
      store.byKn[level] = List<DisplayBuildingLine>.of(freshN);
      store.stuckStreakByKn[level] = 0;
      return List<DisplayBuildingLine>.of(freshN);
    }

    // 顶点只增不减：新链只覆盖「从它首顶点所在框」往后，之前的旧几何一律保留。
    // 例：K0 idx=133 画出 93→开口尖端，134 步确认落到 117（与 93 不同框）——
    // 旧顶点 93 必须留着，与 117 连成实线，而不是整根消失（用户三次反馈的那条）。
    // 钉住链**不再按当步帧做归一**：归一会把上一帧画出去的分型极点（127）
    // 重定位到本帧框内极值（117），等于把已画顶点偷偷换掉——134 步「127 消失、
    // 凭空多出 117 折点」的真正入口（2026-12-05 用户确认 a1：已画几何不回撤）。
    final merged = _stitchByFrames(
      pinned: pinned,
      fresh: freshN,
      frames: frames,
    );

    final eaten = _eatenPinVertices(
      base: merged,
      fresh: freshN,
      virtualUnits: virtualUnits,
      frozenIdx: frozenIdx,
    );

    // 防卡死：钉住链末端落后当步超过 20 根 → 说明确实卡住了，改用候选链并记日志。
    final pinnedVerts = _pinVerts(merged);
    final pinnedEnd = pinnedVerts.isEmpty ? asOf : pinnedVerts.last.barIdx;
    if (asOf - pinnedEnd > 20) {
      store.byKn[level] = List<DisplayBuildingLine>.of(freshN);
      store.stuckStreakByKn[level] = 0;
      store.lastEatenByKn[level] = '';
      MsgHistory.instance.append(
        '【调试·钉住链自愈】kn=$level asOf=$asOf 钉住末端=$pinnedEnd 落后超过20根，'
        '被吞顶点=${eaten.join(",")} → 改用候选链',
      );
      return List<DisplayBuildingLine>.of(freshN);
    }
    store.stuckStreakByKn[level] = (store.stuckStreakByKn[level] ?? 0) + 1;

    final base = merged;
    // 收口：fresh 有一条实线段收束到钉住链末端点 → 末端那一段转实线。
    var lastEnd = base.last.end.barIdx;
    for (final f in freshN) {
      if (f.asSolid && f.end.barIdx == lastEnd) {
        base[base.length - 1] = _asSolidDisplayLine(base.last);
        break;
      }
    }
    // 开口尖端：从钉住链的最后一个端点续画到当步最新极值（顶点只增不减）。
    DisplayBuildingLine? freshTip;
    for (final f in freshN) {
      if (f.isOpenTip &&
          (freshTip == null || f.end.barIdx > freshTip.end.barIdx)) {
        freshTip = f;
      }
    }
    lastEnd = base.last.end.barIdx;
    if (freshTip != null && freshTip.end.barIdx > lastEnd) {
      if (base.last.isOpenTip) {
        // 同一尖端继续延伸：起点不动，只把终点推到新极值。
        base[base.length - 1] = DisplayBuildingLine(
          begin: base.last.begin,
          end: freshTip.end,
          dir: freshTip.end.price >= base.last.begin.price ? 1 : -1,
          unitIdx: base.last.unitIdx,
          anchorX: base.last.anchorX,
          corrected: false,
          beginSrc: base.last.beginSrc,
          endSrc: freshTip.endSrc,
          asSolid: false,
          isOpenTip: true,
        );
      } else {
        base.add(DisplayBuildingLine(
          begin: base.last.end,
          end: freshTip.end,
          dir: freshTip.dir,
          unitIdx: freshTip.unitIdx,
          anchorX: freshTip.anchorX,
          corrected: false,
          beginSrc: base.last.endSrc,
          endSrc: freshTip.endSrc,
          asSolid: false,
          isOpenTip: true,
        ));
      }
      lastEnd = base.last.end.barIdx;
    }
    // 其余段：只接受整体落在钉住链末端点之后的非开口段。
    for (final f in freshN) {
      if (!f.isOpenTip && f.begin.barIdx >= lastEnd && f.end.barIdx > lastEnd) {
        base.add(f);
      }
    }
    store.byKn[level] = base;
    // 日志节流：被吞顶点集合变化才记，或每 10 步记一次（现场可看又不刷屏）。
    final eatenKey = eaten.join(",");
    if (store.lastEatenByKn[level] != eatenKey || asOf % 10 == 0) {
      store.lastEatenByKn[level] = eatenKey;
      MsgHistory.instance.append(
        '【调试·钉住链拦截】kn=$level asOf=$asOf '
        '被吞顶点=$eatenKey 钉住段数=${base.length}',
      );
    }
    return List<DisplayBuildingLine>.of(base);
  }

  /// 顶点归一到合并框：同一只框内最多留一个顶点（保留先出现者，通常是真正极值）。
  /// 两端 bar 落在相邻两框共享边界时按「后一只框」归属，保证跨框那条线不被误杀。
  List<DisplayBuildingLine> _normalizeChainByFrames(
    List<DisplayBuildingLine> lines,
    List<KlineCombineFrame> frames,
  ) {
    if (lines.isEmpty || frames.length < 2) return lines;
    final eps = <LevelLineEndpoint>[];
    final srcs = <String>[];
    eps.add(lines.first.begin);
    srcs.add(lines.first.beginSrc);
    var lastIsTip = false;
    for (final l in lines) {
      eps.add(l.end);
      srcs.add(l.endSrc);
      lastIsTip = l.isOpenTip;
    }
    final keptEps = <LevelLineEndpoint>[];
    final keptSrc = <String>[];
    int? lastFrame;
    for (var i = 0; i < eps.length; i++) {
      final fi = _frameIndexOfBar(eps[i].barIdx, frames);
      if (fi != null && lastFrame != null && fi == lastFrame) {
        // 同一只框内重复顶点：后出现的这个不作顶点（它只是框内极值点）
        continue;
      }
      keptEps.add(eps[i]);
      keptSrc.add(srcs[i]);
      lastFrame = fi ?? lastFrame;
    }
    if (keptEps.length == eps.length) return lines;
    return _chainToLines(keptEps, keptSrc, lastIsTip: lastIsTip);
  }

  /// 旧链前缀 + 新链：旧链只保留「新链首顶点所在框之前」的几何。
  List<DisplayBuildingLine> _stitchByFrames({
    required List<DisplayBuildingLine> pinned,
    required List<DisplayBuildingLine> fresh,
    required List<KlineCombineFrame> frames,
  }) {
    if (fresh.isEmpty) return pinned;
    if (pinned.isEmpty) return fresh;
    final startFrame = _frameIndexOfBar(fresh.first.begin.barIdx, frames);
    // 新链首点早于钉住末端（134：fresh 从 117 起，钉住末端是 127）：
    // **钉住链整条保留，只把新链里晚于末端的那截接上**（→ 93→127→134）。
    // 新链那个更早的首点（117）不回画，等结构段真正成立时由实线接替（2026-12-05 a1）。
    if (pinned.isNotEmpty && fresh.first.begin.barIdx < pinned.last.end.barIdx) {
      final out = List<DisplayBuildingLine>.of(pinned);
      for (final l in fresh) {
        if (l.end.barIdx <= out.last.end.barIdx) continue;
        final from = out.last.end;
        out.add(DisplayBuildingLine(
          begin: from,
          end: l.end,
          dir: l.end.price >= from.price ? 1 : -1,
          unitIdx: l.unitIdx,
          anchorX: from.barIdx,
          corrected: l.corrected,
          beginSrc: 'confirm',
          endSrc: l.endSrc,
          asSolid: false,
          isOpenTip: l.isOpenTip,
        ));
      }
      return out;
    }
    if (startFrame == null) return fresh;
    if (startFrame <= 0) {
      // 新链从首框重画（002003 K1 idx=134：第二框盖 BOTTOM 章、首分型正式成立，
      // fresh 变成 93->117 / 117->134）。2026-12-05 用户确认 a1：**已画几何不回撤**，
      // 这里保留钉住链，只由后面的「开口尖端」从钉住末端续画到当前极值；
      // 117 这个确认折点等结构段真正成立（44->162）时再由实线接替。
      // 仅当钉住链首点反而晚于新链首点（确实要更早重画）才换链。
      if (pinned.first.begin.barIdx <= fresh.first.begin.barIdx) return pinned;
      return fresh;
    }
    final eps = <LevelLineEndpoint>[];
    final srcs = <String>[];
    eps.add(pinned.first.begin);
    srcs.add(pinned.first.beginSrc);
    for (final l in pinned) {
      eps.add(l.end);
      srcs.add(l.endSrc);
    }
    final keepEps = <LevelLineEndpoint>[];
    final keepSrc = <String>[];
    for (var i = 0; i < eps.length; i++) {
      final fi = _frameIndexOfBar(eps[i].barIdx, frames);
      if (fi == null) break;
      if (fi >= startFrame) break;
      keepEps.add(eps[i]);
      keepSrc.add(srcs[i]);
    }
    if (keepEps.isEmpty) return fresh;
    // 前缀最后一点与新链首点不同框 → 直接接上；同框说明新链已覆盖，交给 fresh
    final last = keepEps.last;
    if (last.barIdx == fresh.first.begin.barIdx) return fresh;
    final head = <DisplayBuildingLine>[
      ..._chainToLines(keepEps, keepSrc, lastIsTip: false),
    ];
    final bothFractal =
        _isFractalSrc(keepSrc.last) && _isFractalSrc(fresh.first.beginSrc);
    head.add(DisplayBuildingLine(
      begin: last,
      end: fresh.first.begin,
      dir: fresh.first.begin.price >= last.price ? 1 : -1,
      unitIdx: -1,
      anchorX: last.barIdx,
      corrected: keepSrc.last == 'confirm' || fresh.first.beginSrc == 'confirm',
      beginSrc: keepSrc.last,
      endSrc: fresh.first.beginSrc,
      asSolid: bothFractal,
      isOpenTip: false,
    ));
    return <DisplayBuildingLine>[...head, ...fresh];
  }

  bool _isFractalSrc(String s) => s == 'confirm' || s == 'judgment';

  /// 顶点 → 线段（同框归一/前缀拼接共用）。
  List<DisplayBuildingLine> _chainToLines(
    List<LevelLineEndpoint> eps,
    List<String> srcs, {
    required bool lastIsTip,
  }) {
    final out = <DisplayBuildingLine>[];
    for (var i = 0; i + 1 < eps.length; i++) {
      final a = eps[i];
      final b = eps[i + 1];
      if (a.barIdx == b.barIdx) continue;
      final isLast = i + 2 == eps.length;
      out.add(DisplayBuildingLine(
        begin: a,
        end: b,
        dir: b.price >= a.price ? 1 : -1,
        unitIdx: -1,
        anchorX: a.barIdx,
        corrected: srcs[i] == 'confirm' || srcs[i + 1] == 'confirm',
        beginSrc: srcs[i],
        endSrc: srcs[i + 1],
        asSolid: _isFractalSrc(srcs[i]) && _isFractalSrc(srcs[i + 1]),
        isOpenTip: isLast && (lastIsTip || srcs[i + 1] == 'open'),
      ));
    }
    return out;
  }

  int? _frameIndexOfBar(int barIdx, List<KlineCombineFrame> frames) {
    int? found;
    for (var i = 0; i < frames.length; i++) {
      final f = frames[i];
      if (barIdx >= f.x1 && barIdx <= f.x2) found = i;
    }
    return found;
  }

  /// 找出候选链里被「含 confirm 端点的一整段」跨过的钉住顶点（塌顶点）。
  ///
  /// 只判中间顶点（钉住链末点不算，它是开口尖端，本来每步都要延伸）。
  /// - 跨过段两端都不是 confirm → 同向判断向右推进（S8），放行；
  /// - 该区间已被冻结单元接管（S10，实线由 segments 画）→ 放行；
  /// - 其余一律算塌顶点，由调用方保留钉住几何。
  List<int> _eatenPinVertices({
    required List<DisplayBuildingLine> base,
    required List<DisplayBuildingLine> fresh,
    required List<K1Bar> virtualUnits,
    required Set<int> frozenIdx,
  }) {
    final bv = _pinVerts(base);
    final fv = _pinVerts(fresh);
    if (bv.length < 2 || fv.length < 2) return const [];
    final pinnedEnd = bv.last.barIdx;
    final freshIdx = <int>{for (final v in fv) v.barIdx};
    final out = <int>[];
    for (var i = 0; i < bv.length - 1; i++) {
      final v = bv[i];
      if (v.barIdx >= pinnedEnd) continue;
      if (freshIdx.contains(v.barIdx)) continue;
      DisplayBuildingLine? bridged;
      for (final l in fresh) {
        if (l.begin.barIdx < v.barIdx && l.end.barIdx > v.barIdx) {
          bridged = l;
          break;
        }
      }
      if (bridged == null) continue; // 不在候选覆盖范围内，按移交/截断处理
      // S8：跨过段两端都不是 confirm = 同向判断向右推进，不是塌顶点
      if (bridged.beginSrc != 'confirm' && bridged.endSrc != 'confirm') {
        continue;
      }
      // S10：该区间已被冻结单元接管（实线另由 K{n} 段/k0Lines 画）
      if (_pinFrozenCovers(
        bridged.begin.barIdx,
        bridged.end.barIdx,
        virtualUnits,
        frozenIdx,
      )) {
        continue;
      }
      out.add(v.barIdx);
    }
    return out;
  }

  /// 该区间是否正好是一只已冻结单元（与 `_frozenCoversPoles` 同判据）。
  bool _pinFrozenCovers(
    int a,
    int b,
    List<K1Bar> virtualUnits,
    Set<int> frozenIdx,
  ) {
    final lo = a < b ? a : b;
    final hi = a > b ? a : b;
    for (final u in virtualUnits) {
      if (!frozenIdx.contains(u.idx)) continue;
      if ((u.x1 == lo && u.x2 == hi) || (u.x1 == hi && u.x2 == lo)) {
        return true;
      }
    }
    return false;
  }

  /// 绘制展示轨构建中虚线列表（style=null 时用 K0 连线色）。
  ///
  /// [displayKn]：用于连线端点归属判定（基础生成单元内只有单个合并框时，
  /// 两端不得同时落在同一只框内）。
  /// 构建线只画在「最后一条已确认结构段终点」之后（见调用处注释的三条规则）。
  /// 吸附之后调用：吸附会把端点钉回框内极值，必须在它之后才裁得准。
  /// 只做一件事：**开口段（最后一个分型 → 当前极值那一截）的起点，不得早于
  /// 最后一条已确认结构段的终点**。
  ///
  /// 2026-12-05 用户口径：连线按分型顺序、不跨连。判定极点偶尔会落后于确认链，
  /// 直接扫到 asOf 就会画出一条跨过所有中间分型的直线（如 136→1046）。
  /// 已确认的历史段交给结构段画，其余构建线一律保留；只把开口那截钉到段终点。
  List<DisplayBuildingLine> _clipBuildingLinesAfterSegEnd(
    List<DisplayBuildingLine> lines,
    LevelLineEndpoint? segEnd,
  ) {
    if (segEnd == null) return lines;
    return [
      for (final line in lines)
        if (line.isOpenTip &&
            line.begin.barIdx < segEnd.barIdx &&
            line.end.barIdx > segEnd.barIdx)
          DisplayBuildingLine(
            begin: segEnd,
            end: line.end,
            dir: line.end.price >= segEnd.price ? 1 : -1,
            unitIdx: line.unitIdx,
            anchorX: segEnd.barIdx,
            corrected: false,
            beginSrc: 'confirm',
            endSrc: 'open',
            asSolid: false,
            isOpenTip: true,
          )
        else
          line,
    ];
  }

  void _paintDisplayBuildingLines(
    Canvas canvas,
    double w,
    double plotTop,
    double plotH,
    double slotW, {
    required List<DisplayBuildingLine> lines,
    required ChartLevelLineStyle? style,
    required int displayKn,
    bool skipSameFrame = false,
    _LevelLineGate? gate,
    LevelLineEndpoint? clipBeginTo,
    int lastSegDir = 0,
  }) {
    // 口径（2026-12-03 用户明确）：只有相邻两只合并框可以互连，且端点必须是框内极值
    // （顶框→底框 = 极高→极低）。生成侧极点可能落在框内部（例：确认极点 117 落在
    // 104..133 这只框里，而该框的极低是 127），这里统一吸附到框内极高/极低，
    // 每对相邻框只留一条线 —— 与具体数据形态无关，镜像/换标的都成立。
    // 2026-12-05 用户口径（推翻 12-03 的「框极值 / 段终点裁剪」那一套）：
    // **任何层级，顶、底分型之间有且仅有一条 Kn 连线，按顺序，不能跨连。**
    // 合并框只是显示单位，不参与连线形状：
    //   · 不做框极值吸附（端点就是分型极点）；
    //   · 不做相邻框约束（一条分型连线可以横跨多只框，属正常）；
    //   · 不做「段终点之后」裁剪（那会把早期整段连线全丢掉，正是 103..180、
    //     595..642 在末尾消失的原因）；
    //   · 重复只由 gate 的「同一对端点只画一次」处理——结构段先画，构建线
    //     里同一条会被拒，保证「有且仅有一条」。
    final paintLines = _clipBuildingLinesAfterSegEnd(lines, clipBeginTo);
    for (final line in paintLines) {
      final dbg = _dbgOn
          ? 'BL kn=$displayKn ${line.begin.barIdx}->${line.end.barIdx} '
              'tip=${line.isOpenTip} solid=${line.asSolid} '
              '${line.beginSrc}->${line.endSrc}'
          : '';
      final geomMin = math.min(line.begin.barIdx, line.end.barIdx);
      final geomMax = math.max(line.begin.barIdx, line.end.barIdx);
      if (geomMax < viewport.viewXMin - 1 || geomMin > viewport.viewXMax + 1) {
        if (_dbgOn) _dbgPipe('$dbg REJ outOfView');
        continue;
      }
      // 二元素出现前，首框内部不画虚线（第一根连线由二元素极点那条负责）。
      // 只判「两端都在首框内」：首框暂时没有分型章（pre/合并后 fx=UNKNOWN）时，
      // 不能连首框跨到邻框的那根线一起杀掉——那会造成 idx=134 首根虚线整根消失
      // （2026-12-03 用户反馈）。
      if (earlyDynamicUnit) {
        final headFrames = _displayCombineFrames(displayKn);
        if (headFrames.isNotEmpty) {
          final head = headFrames.first;
          // 只拦「首分型前」的首框：首框一旦盖上顶/底章，框内到框右端那条线就是
          // 正常结构线。002003 扩展区间 K1 idx=618..636 首框 0..524 已 TOP，
          // 93→524 被无条件拦掉，整段 K1 没有连线（2026-12-03 用户反馈）。
          // 只有「首框还没有分型章、且仍处首分型前」才拦。
          // 首框一旦盖上顶/底章（哪怕正式确认还差一步），框内到框右端那条线
          // 就是构建中结构线，必须画（002003 扩展区间 K1 idx=618..636 首框
          // 0..524 已 TOP，框内 93→524 被无条件拦掉 → 整段没有 K1 连线）。
          final headPreFirst =
              head.beforeFirstStandardFx && fxIsUnknownCodeUnit(head.fx);
          final inside = line.begin.barIdx >= head.x1 &&
              line.begin.barIdx <= head.x2 &&
              line.end.barIdx >= head.x1 &&
              line.end.barIdx <= head.x2;
          if (headPreFirst && inside) {
            if (_dbgOn) _dbgPipe('$dbg REJ head(inside)');
            continue;
          }
        }
      }
      // 基础生成单元内只有单个合并框时，连线两端不得同时落在同一个合并框内。
      // 开口尾巴段（isOpenTip：最后极点→当前方向极值）豁免同框检查——
      // 极点与极值同处末框时仍要画出开口虚线（2026-11-25 用户确认）。
      if (!skipSameFrame) {
        if (gate != null) {
          if (!gate.acceptBuilding(line.begin.barIdx, line.end.barIdx,
              openTip: line.isOpenTip)) {
            if (_dbgOn) {
              _dbgPipe('$dbg REJ gate '
                  'fa=${gate.framesOf(line.begin.barIdx)} '
                  'fb=${gate.framesOf(line.end.barIdx)}');
            }
            continue;
          }
        } else if (!line.isOpenTip &&
            _lineEndpointsInSameCombineFrame(
              line.begin.barIdx,
              line.end.barIdx,
              displayKn,
            )) {
          if (_dbgOn) _dbgPipe('$dbg REJ sameFrame');
          continue;
        }
      }
      if (_dbgOn) _dbgPipe('$dbg DRAW');
      final a = Offset(
        _barCenterX(line.begin.barIdx, w, slotW),
        priceRange.yOf(line.begin.price, plotTop, plotH),
      );
      final b = Offset(
        _barCenterX(line.end.barIdx, w, slotW),
        priceRange.yOf(line.end.price, plotTop, plotH),
      );
      if (style != null) {
        final paint = Paint()
          ..color = style.color
          ..strokeWidth = style.buildingStrokeWidth
          ..style = PaintingStyle.stroke;
        // asSolid：判断↔判断定格/确认段 → 实线；其余受虚线开关控制
        final useDash = showBuildingDash && !line.asSolid;
        _drawStyledSegmentLine(
          canvas,
          a,
          b,
          paint,
          style,
          building: useDash,
        );
      } else {
        final paint = Paint()
          ..color = ChartLineColors.bi.withValues(alpha: 0.45)
          ..strokeWidth = 1.4
          ..style = PaintingStyle.stroke;
        final useDash = showBuildingDash && !line.asSolid;
        if (useDash) {
          _drawDashedLine(canvas, a, b, paint);
        } else {
          canvas.drawLine(a, b, paint);
        }
      }
    }
  }

  double _fractalCenterX(int x1, int x2, double w, double slotW) {
    final cx1 = viewport.indexToX(x1.toDouble(), w) + slotW / 2;
    final cx2 = viewport.indexToX(x2.toDouble(), w) + slotW / 2;
    return (cx1 + cx2) / 2;
  }

  /// 步进当步对应的 **K 线索引 idx**（与 `confirmX` / `bar.idx` 同坐标系）。
  ///
  /// [stepIdx] 来自 main 是 **可见 bars 的下标**（0..len-1），不是分钟 K 的 idx。
  /// 与 confirmX 直接比较会把「未确认」误判成已确认，动态框走实线。
  int? get _stepAsOfBarIdx {
    if (bars.isEmpty) return null;
    if (stepIdx < 0) return bars.last.idx;
    final i = stepIdx.clamp(0, bars.length - 1);
    return bars[i].idx;
  }

  /// 影线额外乘档：未到确认步略细，达到确认步及之后略粗。
  ///
  /// - K1/Kn：[confirmX] 为确认当步 idx；当前步 idx < confirmX 时仍在构建。
  /// - K0 无 confirm 时：用 [barIdx] 与当步 idx 比。
  double _wickWidthMultForConfirmStep({int? confirmX, required int barIdx}) {
    final cap = segAsOf ?? _stepAsOfBarIdx;
    if (cap == null) return 1.15;
    final cx = confirmX;
    if (cx == null || cx < 0) {
      return barIdx < cap ? 1.15 : 0.88;
    }
    return cap < cx ? 0.88 : 1.15;
  }

  /// 某结构层 [unitLevel] 的 [activeUnit] 是否与展示柱 [barIdx]/[barX1]..[barX2]
  /// 为同一根单元 K。
  ///
  /// 用于确认当步 `cap == confirmX`：分型已在当步确认，但单元仍在
  /// `LevelBundle.activeUnit` 中延伸时，外框应继续虚线。
  /// idx/x1/x2 三者都要一致：首分型前动态链（idx=0 开口那根）的 idx 会与
  /// 引擎 activeUnit 的 idx 撞号，但二元素盖章后它已被裁成历史 K，
  /// 不能再按「仍是活跃单元」判虚线。
  bool _levelActiveUnitMatchesBar({
    required int unitLevel,
    required int barIdx,
    required int barX1,
    required int barX2,
  }) {
    for (final b in levels) {
      if (b.level != unitLevel) continue;
      final a = b.activeUnit;
      return a != null &&
          a.idx == barIdx &&
          a.x1 == barX1 &&
          a.x2 == barX2;
    }
    return false;
  }

  /// K1/Kn 单元：未到确认步=动态（虚线框），达到确认步=确认（实线框）。
  ///
  /// [confirmX] < 0：Rust 未给确认步时，用视窗右沿 [viewX2] 与当步 idx 比。
  /// 须含 **viewX2 == cap**：尾柱动态时右沿常等于当步 minute idx。
  ///
  /// [barIdx] / [unitLevelForActive]：该层 [activeUnit] 仍是本柱时，外框继续虚线。
  /// 不能只在 `cap == confirmX` 才认，步子走过确认点后这根影线仍在延伸，外框必须还是虚线。
  bool _unitBarIsBuilding({
    required int confirmX,
    required int viewX2,
    int? barIdx,
    int? barX1,
    int? barX2,
    int? unitLevelForActive,
  }) {
    final cap = segAsOf ?? _stepAsOfBarIdx;
    final active = barIdx != null &&
        barX1 != null &&
        barX2 != null &&
        unitLevelForActive != null &&
        _levelActiveUnitMatchesBar(
          unitLevel: unitLevelForActive,
          barIdx: barIdx,
          barX1: barX1,
          barX2: barX2,
        );
    final bool building;
    if (cap == null || active) {
      building = true;
    } else if (confirmX >= 0) {
      building = cap < confirmX;
    } else {
      building = cap <= viewX2;
    }
    return building;
  }

  /// 虚线外框时，填充收到框内，避免实心色块的外沿盖住虚线，看起来仍是实线。
  Rect _candleBodyFillRect(Rect rect, {required bool dashed}) {    if (!dashed) return rect;
    const inset = 1.4;
    final r = rect.deflate(inset);
    if (r.width < 1 || r.height < 1) return rect;
    return r;
  }

  void _strokeUnitBarFrame(
    Canvas canvas,
    Rect rect, {
    required Color color,
    required bool dashed,
    List<double>? dashPattern,
    Paint? reuse,
  }) {
    // 与 K 线合并框同一线宽，虚线直接描在外沿，不再缩进填充里。
    final strokeW = 1.4;
    final p = reuse ?? Paint();
    p
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = strokeW
      ..strokeJoin = StrokeJoin.miter;
    // 实体极扁（一字线/几乎一字线）：上下两条边只隔一两个像素，四边虚线会挤成
    // 一段错位的锯齿（看着像一条小蛇）。此时只描一条居中横线；虚线按此宽度
    // 对称排「实-空-实」，避免定长 pattern 在一字线上只剩一小截残段。
    if (rect.height < 3.0) {
      final y = rect.center.dy;
      final a = Offset(rect.left, y);
      final b = Offset(rect.right, y);
      if (!dashed || dashPattern == null || dashPattern.isEmpty) {
        canvas.drawLine(a, b, p);
      } else {
        final span = rect.width;
        final dash = math.max(2.0, span * 0.32);
        final gap = math.max(1.5, span - dash * 2);
        _drawPatternLine(canvas, a, b, p, [dash, gap, dash]);
      }
      return;
    }
    if (!dashed || dashPattern == null || dashPattern.isEmpty) {
      canvas.drawRect(rect, p);
      return;
    }
    _strokeDashedRect(canvas, rect, p, dashPattern);
  }

  void _drawCandles(
    Canvas canvas,
    double w,
    double plotTop,
    double plotH,
    double barW,
    double slotW,
  ) {
    // tick：一字线画点；其它周期：红涨绿跌实体+影线
    final up = AppPalette.rgb(0xFFE53935);
    final down = AppPalette.rgb(0xFF26A69A);
    final drawDots = period == 'tick';
    final dotR = tickDotRadius(slotW);
    if (bars.isEmpty) return;

    // 踩坑：之前 _drawCandles 遍历 bars 全部索引（5 万+），每帧都在空转循环；
    // 改为只扫视口附近 ±2 根，大幅降低滚动/缩放时的 CPU 开销。
    final i0 = (viewport.viewXMin.floor() - 2).clamp(0, bars.length - 1);
    final i1 = (viewport.viewXMax.ceil() + 2).clamp(0, bars.length - 1);
    final bodyFillPaint = Paint();
    final wickPaint = Paint()..style = PaintingStyle.fill;
    final framePaint = Paint();
    for (var i = i0; i <= i1; i++) {
      final idx = bars[i].idx;
      // 十字线激活时，按当步截断：右侧(idx>segAsOf)的 K0 蜡烛不绘制，与 K1/K2/.../Kn 各层一致
      final asOf = segAsOf;
      if (asOf != null && idx > asOf) continue;
      if (idx < viewport.viewXMin - 1 || idx > viewport.viewXMax + 1) continue;
      final b = bars[i];
      final cx = _barCenterX(idx, w, slotW);
      // 一字线 open==close：相对前收着色，避免全红
      final Color color;
      if (drawDots) {
        if (i > 0 && b.close != bars[i - 1].close) {
          color = b.close > bars[i - 1].close ? up : down;
        } else {
          color = up;
        }
      } else {
        color = b.isUp ? up : down;
      }

      if (drawDots) {
        final y = priceRange.yOf(b.close, plotTop, plotH);
        canvas.drawCircle(Offset(cx, y), dotR, bodyFillPaint..color = color);
        continue;
      }

      final x = cx - barW / 2;

      final yH = priceRange.yOf(b.high, plotTop, plotH);
      final yL = priceRange.yOf(b.low, plotTop, plotH);
      final yO = priceRange.yOf(b.open, plotTop, plotH);
      final yC = priceRange.yOf(b.close, plotTop, plotH);
      final top = math.min(yO, yC);
      final bottom = math.max(yO, yC);
      final bodyH = math.max(1.0, bottom - top);
      final bodyRect = Rect.fromLTWH(x, top, barW, bodyH);
      // K0 是原始 K：没有「未确认 / 正在生成」这种动态态，**一律实线外框**。
      // 旧口径把「当步那根」画成虚线外框，视觉上就是给普通 K 套了一只合并框，
      // 而且它不受「Kn 合并」指标开关控制（取消合并后框还在），已按用户口径废止。
      // 动态虚线外框只属于 K1+ 的构建中单元（见 _drawK1Candles / _drawLevelUnitCandles）。
      _drawCandleWick(
        canvas,
        cx: cx,
        yHigh: yH,
        yLow: yL,
        bodyTop: top,
        bodyBottom: top + bodyH,
        bodyWidth: barW,
        color: color,
        widthMult: _wickWidthMultForConfirmStep(barIdx: idx),
        reuse: wickPaint,
      );

      canvas.drawRect(bodyRect, bodyFillPaint..color = color);
      _strokeUnitBarFrame(
        canvas,
        bodyRect,
        color: color,
        dashed: false,
        reuse: framePaint,
      );
    }
  }

  /// 上下影线：只画实体之外的两段，粗细随实体宽度走。
  ///
  /// 以前影线固定 1.2 像素，K 放宽后影线细得看不清；实体中间那截竖杠
  /// 又把阳线、阴线从中劈开。这里影线取实体宽度约四成（最细 1、最粗 12），
  /// 可选 [widthMult] 再乘一档（末根未确认略细、确认后略粗）。
  /// 正在走的影线：虚线外框居中，宽度约为柱体四成（最宽 12），不铺满柱体。
  /// 框线本身仍是 1.4，虚线节奏与柱体外框相同。
  void _strokeWickDashFrame(
    Canvas canvas, {
    required double cx,
    required double bodyWidth,
    double widthMult = 1.0,
    required double yHigh,
    required double yLow,
    required double bodyTop,
    required double bodyBottom,
    required Color color,
    required Color fillColor,
    required List<double> dashPattern,
  }) {
    const sw = 1.4;
    final wickW = candleWickWidth(bodyWidth, widthMult: widthMult);
    final left = cx - wickW / 2;
    final right = cx + wickW / 2;
    final paint = Paint()
      ..color = color
      ..strokeWidth = sw
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.butt;
    final fill = Paint()..color = fillColor;
    // 极扁单元（实体不到 3 像素、上下影线合计不到 4 像素）：两个影线框会挤在
    // 一两个像素里，虚线互相错位，画出来像一条扭曲的小蛇。此时不画影线框，
    // 由实体框 [_strokeUnitBarFrame] 退化的那条横线负责标示。
    if (bodyBottom - bodyTop < 3.0 &&
        (bodyTop - yHigh) + (yLow - bodyBottom) < 4.0) {
      return;
    }
    void seg(double x0, double y0, double x1, double y1) {
      if ((Offset(x1, y1) - Offset(x0, y0)).distance < 0.5) return;
      _drawPatternLine(canvas, Offset(x0, y0), Offset(x1, y1), paint, dashPattern);
    }

    if (yHigh < bodyTop - 0.5) {
      canvas.drawRect(Rect.fromLTRB(left, yHigh, right, bodyTop), fill);
      seg(left, yHigh, right, yHigh);
      seg(left, yHigh, left, bodyTop);
      seg(right, yHigh, right, bodyTop);
    }
    if (yLow > bodyBottom + 0.5) {
      canvas.drawRect(Rect.fromLTRB(left, bodyBottom, right, yLow), fill);
      seg(left, bodyBottom, left, yLow);
      seg(right, bodyBottom, right, yLow);
      seg(left, yLow, right, yLow);
    }
  }
  /// 已确认影线走实线。正在走的影线改走 [_strokeWickDashFrame]。
  void _drawCandleWick(
    Canvas canvas, {
    required double cx,
    required double yHigh,
    required double yLow,
    required double bodyTop,
    required double bodyBottom,
    required double bodyWidth,
    required Color color,
    double widthMult = 1.0,
    bool dashed = false,
    List<double>? dashPattern,
    Paint? reuse,
  }) {
    final sw = candleWickWidth(bodyWidth, widthMult: widthMult);
    final wick = reuse ?? Paint();
    wick
      ..color = color
      ..style = PaintingStyle.fill;
    final half = sw / 2;
    // 已确认影线用柱体同色填实，宽度仍约为柱体四成。
    if (!dashed) {
      if (yHigh < bodyTop - 0.5) {
        canvas.drawRect(Rect.fromLTRB(cx - half, yHigh, cx + half, bodyTop), wick);
      }
      if (yLow > bodyBottom + 0.5) {
        canvas.drawRect(Rect.fromLTRB(cx - half, bodyBottom, cx + half, yLow), wick);
      }
      return;
    }
    final gap = math.min(0.85, sw * 0.35);
    final pat = dashPattern;
    final useDash = dashed && pat != null && pat.isNotEmpty;
    final dashPat = pat;
    void strokeVertical(double y0, double y1) {
      final a = Offset(cx, y0);
      final b = Offset(cx, y1);
      if (useDash && dashPat != null) {
        _drawPatternLine(canvas, a, b, wick, dashPat);
      } else {
        canvas.drawLine(a, b, wick);
      }
    }
    if (yHigh < bodyTop - 0.5) {
      final yStop = bodyTop - gap;
      final yStart = math.min(yHigh, yStop);
      strokeVertical(yStart, yStop);
    }
    if (yLow > bodyBottom + 0.5) {
      final yStart = bodyBottom + gap;
      final yStop = math.max(yLow, yStart);
      strokeVertical(yStart, yStop);
    }
  }

  /// 画板：「移动区 / 绘制区」两块色带（2026-11-17 用户要求）。
  ///
  /// - 移动区 = 被选中 K 的槽位：抓这里拖动 = 整根平移，形状不变；
  /// - 绘制区 = 槽位右缘到绘图区右边：在这里按下拖动 = 新 K 插到选中 K 右侧。
  /// 鼠标所在的那块加深、另一块保持很淡，随移动实时切换（智能辨识当前能干什么）。
  void _drawCandleZones(
    Canvas canvas,
    Size size,
    double plotTop,
    double plotH,
    double plotLeft,
    double plotRight,
    double slotW,
  ) {
    if (!drawZones) return;
    final anchor = candleDrawAnchorIdx;
    if (anchor < 0 || anchor >= bars.length) return;
    final w = size.width;
    if (w <= 0) return;
    final cx = viewport.barCenterX(anchor, w);
    final half = math.max(slotW / 2, 6.0);
    final moveL = math.max(plotLeft, cx - half);
    final moveR = math.min(plotRight, cx + half);
    if (moveR <= moveL) return;
    final drawL = moveR;
    final drawR = plotRight;
    final hover = hoverZoneX;
    final inMove = hover != null && hover >= moveL && hover <= moveR;
    final inDraw = hover != null && hover >= drawL && hover <= drawR;
    final top = plotTop;
    final bottom = plotTop + plotH;
    const moveColor = Color(0xFF3B82F6); // 蓝：移动区
    const drawColor = Color(0xFF10B981); // 青绿：绘制区
    canvas.drawRect(
      Rect.fromLTRB(moveL, top, moveR, bottom),
      Paint()..color = moveColor.withValues(alpha: inMove ? 0.20 : 0.08),
    );
    canvas.drawRect(
      Rect.fromLTRB(moveL, top, moveR, bottom),
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1
        ..color = moveColor.withValues(alpha: inMove ? 0.85 : 0.45),
    );
    if (drawR > drawL) {
      canvas.drawRect(
        Rect.fromLTRB(drawL, top, drawR, bottom),
        Paint()..color = drawColor.withValues(alpha: inDraw ? 0.16 : 0.06),
      );
      canvas.drawRect(
        Rect.fromLTRB(drawL, top, drawL + 1, bottom),
        Paint()..color = drawColor.withValues(alpha: inDraw ? 0.85 : 0.4),
      );
    }
  }

  /// 主图 K0合并：只描 K0合并框（K0 原始蜡烛已由底图始终绘制，不再在此附带）。
  void _drawKlineCombineOnMainChart(
    Canvas canvas,
    double w,
    double plotTop,
    double plotH,
    double barW,
    double slotW,
  ) {
    if (combineFrames.isEmpty) return;
    // 开关开时（首分型前走「高高」）：旧的种子组合并框不再画，
    // 改为用该层预锚单元重建成「高高」首组框（high 取最高、low 也取最高），
    // 与动态 K 蜡烛/连线同一输入，全层同构。
    // 开关开（全层同构）：首分型前从第一根 K 起合成一个框（高高）。
    // 与「只有 1 个合并框不画连线」共用同一份缓存，口径不会分叉。
    final frames = _displayCombineFrames(0);
    if (frames.isEmpty) return;
    // 末组=构建中合并（虚线）；前组=已冻结合并（实线）。
    // 信号取 CombineEngine.groups 末项（已在 combineFrames 末尾），不是 activeUnit（那是进行中段）。
    // 方案B：K0 displayKn=0
    final k0Style = ChartLevelLineStyle.forDisplayKn(0);
    _drawCombineFramesOnMainChart(
      canvas,
      w,
      plotTop,
      plotH,
      barW,
      slotW,
      frames,
      k0Style.color,
      k0Style.color.withValues(alpha: 0.13),
      lastAsBuilding: showBuildingDash,
      buildingDashPattern: k0Style.buildingDashPattern,
      // 首分型前（K0 还没有任何确认信号）一根也算框（2026-11-19 用户明确）
      beforeFirstStandardFx: earlyDynamicUnit && k0ConfirmSignals.isEmpty,
    );
    // 种子框（K0合并层=structure 0）
    _drawSeedBoxOverlay(
      canvas,
      w,
      plotTop,
      plotH,
      barW,
      slotW,
      level: 0,
      buildingDashPattern: ChartLevelLineStyle.forDisplayKn(0).buildingDashPattern,
    );
  }

  /// 主图 K线合并 / K1合并线框：按真实价格坐标叠加。
  /// [lastAsBuilding]=true 时：末框虚线（构建中合并），前框实线（已冻结）；只画框不标「顶/底」。
  /// 口径：CombineEngine 末组仍可继续 absorb，即「构建中合并框」；与构建中连线同「虚线=未确认」。
  /// **整层只有 1 根 K（1 个单元）时不画框**——所有模式、所有层级同一条，不再看 subWindow。
  void _drawCombineFramesOnMainChart(
    Canvas canvas,
    double w,
    double plotTop,
    double plotH,
    double barW,
    double slotW,
    List<KlineCombineFrame> frames,
    Color strokeColor,
    Color fillColor, {
    bool lastAsBuilding = false,
    List<double> buildingDashPattern = const <double>[5, 4],
    bool beforeFirstStandardFx = false,
  }) {
    if (frames.isEmpty) return;

    const minFramePx = 6.0;
    final framePaint = Paint()
      ..color = strokeColor
      ..strokeWidth = 1.4
      ..style = PaintingStyle.stroke;
    final fillPaint = Paint()
      ..color = fillColor
      ..style = PaintingStyle.fill;

    final last = frames.length - 1;
    var totalUnits = 0;
    for (final f in frames) {
      totalUnits += f.count;
    }
    // 全模式（单图 / 子窗口 / K线画板 / 分笔画板）、全层级同一条规则：
    // 整层只有 1 根 K（1 个单元）时不画合并框——一根 K 谈不上「合并」，
    // 画出来只是给蜡烛套一只四边虚线的壳。
    // **首分型前例外**（2026-11-19 用户明确）：一根也算框；
    // 首分型正式成立后恢复「单根不画」。
    final bool allowSingleBar = beforeFirstStandardFx ||
        (frames.isNotEmpty && frames.first.beforeFirstStandardFx);
    if (totalUnits <= 1 && !allowSingleBar) return;
    for (var i = 0; i < frames.length; i++) {
      final f = frames[i];
      if (f.x2 < viewport.viewXMin - 1 || f.x1 > viewport.viewXMax + 1) {
        continue;
      }

      // 合并框横向：框自身 x1/x2 + 半侧标志，K0 / K1 / Kn 同一条。
      final (xLeft, xRight) = _combineFrameSpan(f, w, slotW, barW);
      var yTop = priceRange.yOf(f.high, plotTop, plotH);
      var yBottom = priceRange.yOf(f.low, plotTop, plotH);
      var height = (yBottom - yTop).abs();
      if (height < minFramePx) {
        final mid = (yTop + yBottom) / 2;
        yTop = mid - minFramePx / 2;
        yBottom = mid + minFramePx / 2;
        height = minFramePx;
      }
      final rect = Rect.fromLTRB(
        math.min(xLeft, xRight),
        math.min(yTop, yBottom),
        math.max(xLeft, xRight),
        math.max(yTop, yBottom),
      );
      canvas.drawRect(rect, fillPaint);
      // 末组虚线=构建中；其余实线=已冻结；主图合并框只画框，不标「顶/底」
      final building = lastAsBuilding && i == last;
      if (building) {
        _strokeDashedRect(canvas, rect, framePaint, buildingDashPattern);
      } else {
        canvas.drawRect(rect, framePaint);
      }
    }
  }

  /// 主图K1合并：只描K1合并框（淡K1 bar 实体已拆出到 KN 指标统一控制）。
  void _drawK1CombineOnMainChart(
    Canvas canvas,
    double w,
    double plotTop,
    double plotH,
    double barW,
    double slotW,
  ) {
    if (k1CombineFrames.isEmpty && k1BarViews.isEmpty) return;

    // 开关开（首分型前走「高高」）：不再用永久 k1CombineFrames（其首组就是旧种子框，
    // 低点取区间真实最低），改走与 Kn≥2 同一套「按当层虚拟单元重算」路径，
    // 预锚单元本身即高高，从而蜡烛/合并框/连线三层口径一致。
    if (earlyDynamicUnit) {
      _drawLevelCombineOnMainChart(canvas, w, plotTop, plotH, barW, slotW, 1);
      return;
    }

    if (k1CombineFrames.isNotEmpty) {
      // 方案B：K1 displayKn=1
      final k1Style = ChartLevelLineStyle.forDisplayKn(1);
      _drawCombineFramesOnMainChart(
        canvas,
        w,
        plotTop,
        plotH,
        barW,
        slotW,
        _displayCombineFrames(1),
        k1Style.color.withValues(alpha: 0.85),
        k1Style.color.withValues(alpha: 0.08),
        // 末组=构建中合并（虚线）；前组=已冻结合并（实线）；showBuildingDash 关则全实线
        lastAsBuilding: showBuildingDash,
        buildingDashPattern: k1Style.buildingDashPattern,
      );
    }
    // 种子框（K1合并层=structure 1）
    _drawSeedBoxOverlay(
      canvas,
      w,
      plotTop,
      plotH,
      barW,
      slotW,
      level: 1,
      buildingDashPattern: ChartLevelLineStyle.forDisplayKn(1).buildingDashPattern,
    );
  }

  void _drawSubCharts(
    Canvas canvas,
    double w,
    double volTop,
    double barW,
    double slotW,
  ) {
    final chipBand = math.min(
      subChipBarHeight,
      KlineViewport.subIndicatorChipMaxBand,
    );
    var innerTop = volTop + chipBand;
    var innerBottom = contentBottom - 4;
    var innerH = math.max(
      KlineViewport.minSubMarkerPlotH,
      innerBottom - innerTop,
    );
    if (innerH <= 0) return;

    // 陈浩筹码：一项一块面板（各自一套 y 轴，互不挤占）；其余副图指标共用剩余上半段。
    final chenhaoItems = subIndicators
        .where((e) => e.kn == 0 && _isChenhaoSubKind(e.kind))
        .toList();
    final otherSubCount = subIndicators.length - chenhaoItems.length;
    var chenhaoTop = innerTop;
    var chenhaoH = 0.0;
    if (chenhaoItems.isNotEmpty) {
      if (otherSubCount == 0) {
        chenhaoH = innerH;
        chenhaoTop = innerTop;
      } else {
        final share =
            (chenhaoItems.length / (chenhaoItems.length + 1.0)).clamp(0.35, 0.70);
        chenhaoH = innerH * share;
        chenhaoTop = innerTop + (innerH - chenhaoH);
        innerH = innerH - chenhaoH;
        innerBottom = innerTop + innerH;
      }
    }

    // 两融母类 + 百度副图（爬虫）：每项一块独立面板（各自 y 轴，互不叠画）；
    // 这组面板占一块区域，其余副图指标共用剩余上半段。
    final marginFields = <MarginField>{
      for (final e in subIndicators)
        if (e.kind.marginField != null) e.kind.marginField!,
    };
    final baiduSubFields = <BaiduField>{
      for (final e in subIndicators)
        if (e.kind.baiduSubField != null) e.kind.baiduSubField!,
    };
    final eastmoneySubFields = <EastmoneyField>{
      for (final e in subIndicators)
        if (e.kind.eastmoneySubField != null) e.kind.eastmoneySubField!,
    };
    final tvSubFields = <TvField>{
      for (final e in subIndicators)
        if (e.kind.tvSubField != null) e.kind.tvSubField!,
    };
    final crawlerPanelCount = (marginFields.isNotEmpty && marginRows.isNotEmpty
            ? 1
            : 0) +
        (baiduSeries.isEmpty ? 0 : baiduSubFields.length) +
        (eastmoneySeries.isEmpty ? 0 : eastmoneySubFields.length) +
        (tvRows.isEmpty ? 0 : tvSubFields.length);
    final crawlerPickedCount = subIndicators
        .where((e) =>
            e.kind.marginField != null ||
            e.kind.baiduSubField != null ||
            e.kind.eastmoneySubField != null ||
            e.kind.tvSubField != null)
        .length;
    final otherSubCountAfter = otherSubCount - crawlerPickedCount;
    var crawlerTop = innerTop;
    var crawlerH = 0.0;
    if (crawlerPanelCount > 0) {
      if (otherSubCountAfter <= 0) {
        crawlerH = innerH;
        crawlerTop = innerTop;
        innerH = 0.0;
        innerBottom = innerTop;
      } else {
        final share = (crawlerPanelCount / (crawlerPanelCount + 1.0))
            .clamp(0.30, 0.75);
        crawlerH = innerH * share;
        crawlerTop = innerTop + (innerH - crawlerH);
        innerH = innerH - crawlerH;
        innerBottom = innerTop + innerH;
      }
    }

    if (innerH > 0 && subIndicators.any((e) => e.kind == SubIndicatorKind.volume)) {
      final volKns = subIndicators
          .where((e) => e.kind == SubIndicatorKind.volume)
          .map((e) => e.kn)
          .toList()
        ..sort();
      // 全层一次算：K0 原生；K(n+1)=下层增量在本层单元上累加步进
      final allVol = computeAllKnVolumeSeries(
        bars: bars,
        levels: levels,
        barFeatures: barFeatures,
      );
      // Kn>0 买入量系列，用于红绿叠柱
      final allBuyVol = computeAllKnBuyVolumeSeries(
        bars: bars,
        levels: levels,
        barFeatures: barFeatures,
      );
      for (final kn in volKns) {
        _drawVolume(
          canvas,
          w,
          innerTop,
          innerBottom,
          innerH,
          barW,
          slotW,
          kn: kn,
          allVolSeries: allVol,
          allBuyVolSeries: allBuyVol,
          // Kn>0 传入该层 B/S 历史打点，用于 B/S 方向着色；K0 传 null 保持原逻辑
          buy1Frames: kn > 0 ? _buy1FramesForKn(kn) : null,
          sell1Frames: kn > 0 ? _sell1FramesForKn(kn) : null,
        );
      }
    }
    // Kn笔数：与成交量同设计逻辑，复用 _drawVolume
    if (subIndicators.any((e) => e.kind == SubIndicatorKind.tickCount)) {
      final tickKns = subIndicators
          .where((e) => e.kind == SubIndicatorKind.tickCount)
          .map((e) => e.kn)
          .toList()
        ..sort();
      final allTick = computeAllKnTickCountSeries(
        bars: bars,
        levels: levels,
        barFeatures: barFeatures,
      );
      final allBuyTick = computeAllKnBuyTickCountSeries(
        bars: bars,
        levels: levels,
        barFeatures: barFeatures,
      );
      for (final kn in tickKns) {
        _drawVolume(
          canvas,
          w,
          innerTop,
          innerBottom,
          innerH,
          barW,
          slotW,
          kn: kn,
          allVolSeries: allTick,
          allBuyVolSeries: allBuyTick,
          buy1Frames: kn > 0 ? _buy1FramesForKn(kn) : null,
          sell1Frames: kn > 0 ? _sell1FramesForKn(kn) : null,
        );
      }
    }
    // 勾哪层画哪层；叠加时横向错位+描边，避免同 x 盖住
    final confirmKns = subIndicators
        .where((e) => e.kind == SubIndicatorKind.fractalConfirm)
        .map((e) => e.kn)
        .toList()
      ..sort();
    for (var i = 0; i < confirmKns.length; i++) {
      _drawKnFractalConfirmSubChart(
        canvas,
        w,
        innerTop,
        innerH,
        barW,
        slotW,
        confirmKns[i],
        stackRank: i,
        stackCount: confirmKns.length,
      );
    }
    // 分型判断：确认式打点（成立当步）；半透明空心，可与确认叠画
    final judgmentKns = subIndicators
        .where((e) => e.kind == SubIndicatorKind.fractalJudgment)
        .map((e) => e.kn)
        .toList()
      ..sort();
    for (var i = 0; i < judgmentKns.length; i++) {
      _drawKnFractalJudgmentSubChart(
        canvas,
        w,
        innerTop,
        innerH,
        barW,
        slotW,
        judgmentKns[i],
        stackRank: i,
        stackCount: judgmentKns.length,
      );
    }
    final peakKns = subIndicators
        .where((e) => e.kind == SubIndicatorKind.fractalPeakDist)
        .map((e) => e.kn)
        .toList()
      ..sort();
    for (final kn in peakKns) {
      _drawKnFractalPeakDistSubChart(
          canvas, w, innerTop, innerH, barW, slotW, kn);
    }
    // Kn截断：只画 truncated=true；且仅截断机制开启时绘制
    final truncKns = truncationCheck
        ? (subIndicators
            .where((e) => e.kind == SubIndicatorKind.truncation)
            .map((e) => e.kn)
            .toList()
          ..sort())
        : <int>[];
    for (var i = 0; i < truncKns.length; i++) {
      _drawKnTruncationSubChart(
        canvas,
        w,
        innerTop,
        innerH,
        barW,
        slotW,
        truncKns[i],
        stackRank: i,
        stackCount: truncKns.length,
      );
    }
    // Kn中枢确认：实心；色=上个框相对前一枢抬高红/下移绿
    final zsConfirmKns = subIndicators
        .where((e) => e.kind == SubIndicatorKind.zsConfirm)
        .map((e) => e.kn)
        .toList()
      ..sort();
    for (var i = 0; i < zsConfirmKns.length; i++) {
      _drawKnZsSignalSubChart(
        canvas,
        w,
        innerTop,
        innerH,
        barW,
        slotW,
        zsConfirmKns[i],
        historyByKn: zsConfirmHistoryByKn,
        hollow: false,
        stackRank: i,
        stackCount: zsConfirmKns.length,
      );
    }
    // Kn中枢判断：空心；离开窗上个 + 确认同拍共点（对象=未确认框，非新芽）
    final zsJudgeKns = subIndicators
        .where((e) => e.kind == SubIndicatorKind.zsJudgment)
        .map((e) => e.kn)
        .toList()
      ..sort();
    for (var i = 0; i < zsJudgeKns.length; i++) {
      _drawKnZsSignalSubChart(
        canvas,
        w,
        innerTop,
        innerH,
        barW,
        slotW,
        zsJudgeKns[i],
        historyByKn: zsJudgmentHistoryByKn,
        hollow: true,
        stackRank: i,
        stackCount: zsJudgeKns.length,
      );
    }
    // BS标记全局 stack：所有类型/kns/classes 共用计数，避免文字重叠
    final class1Kns = subIndicators
        .where((e) => e.kind == SubIndicatorKind.buy1)
        .map((e) => e.kn)
        .toList()
      ..sort();
    final class2Kns = subIndicators
        .where((e) => e.kind == SubIndicatorKind.buy2)
        .map((e) => e.kn)
        .toList()
      ..sort();
    final classNItems = subIndicators
        .where((e) => e.kind == SubIndicatorKind.buyN && e.bsClass != null)
        .toList()
      ..sort((a, b) {
        final c = a.kn.compareTo(b.kn);
        if (c != 0) return c;
        return (a.bsClass ?? 0).compareTo(b.bsClass ?? 0);
      });
    for (final kn in class1Kns) {
      _drawKnClass1BsSubChart(canvas, w, innerTop, innerH, barW, slotW, kn);
    }
    for (final kn in class2Kns) {
      _drawKnClass2BsSubChart(canvas, w, innerTop, innerH, barW, slotW, kn);
    }
    for (final ind in classNItems) {
      _drawKnClassNBsSubChart(
        canvas, w, innerTop, innerH, barW, slotW, ind.kn, ind.bsClass!,
      );
    }
    // Kn相邻比例：折线 + 1.000/1.382 参考线（动态计算：冻段+展示轨虚线）
    final ratioKns = subIndicators
        .where((e) => e.kind == SubIndicatorKind.adjacentRatio)
        .map((e) => e.kn)
        .toList()
      ..sort();
    for (final kn in ratioKns) {
      _drawAdjacentRatioSubChart(canvas, w, innerTop, innerH, barW, slotW, kn);
    }
    // Kn连线斜率：折线 + 0 轴虚线（动态：冻段+展示轨）
    // （Kn节奏已迁主图 MainIndicatorKind.stepRhythm）
    final slopeKns = subIndicators
        .where((e) => e.kind == SubIndicatorKind.lineSlope)
        .map((e) => e.kn)
        .toList()
      ..sort();
    for (final kn in slopeKns) {
      _drawLineSlopeSubChart(canvas, w, innerTop, innerH, barW, slotW, kn);
    }
    // Kn MACD / RSI / KDJ
    final macdKns = subIndicators
        .where((e) => e.kind == SubIndicatorKind.macd)
        .map((e) => e.kn)
        .toList()
      ..sort();
    for (final kn in macdKns) {
      _drawMacdSubChart(canvas, w, innerTop, innerH, barW, slotW, kn);
    }
    final rsiKns = subIndicators
        .where((e) => e.kind == SubIndicatorKind.rsi)
        .map((e) => e.kn)
        .toList()
      ..sort();
    for (final kn in rsiKns) {
      _drawRsiSubChart(canvas, w, innerTop, innerH, barW, slotW, kn);
    }
    final kdjKns = subIndicators
        .where((e) => e.kind == SubIndicatorKind.kdj)
        .map((e) => e.kn)
        .toList()
      ..sort();
    for (final kn in kdjKns) {
      _drawKdjSubChart(canvas, w, innerTop, innerH, barW, slotW, kn);
    }
    _drawChenhaoSubs(
      canvas, w, chenhaoTop, chenhaoH, slotW, chenhaoItems,
    );
    // 两融 + 百度副图：独立面板区（每项一块面板，各自 y 轴，互不叠画）。
    if (crawlerPanelCount > 0) {
      _drawCrawlerSubPanels(
        canvas,
        w,
        crawlerTop,
        crawlerH,
        barW,
        slotW,
        marginFields,
        baiduSubFields,
        eastmoneySubFields,
        tvSubFields,
      );
    }
    // Kn Demark 已迁主图
    // Kn背驰：ratio 折线 + diver 柱（1/-1/0）
    final diverItems = subIndicators
        .where((e) =>
            e.kind == SubIndicatorKind.divergence && e.diverAlgo != null)
        .toList()
      ..sort((a, b) {
        final c = a.kn.compareTo(b.kn);
        if (c != 0) return c;
        return (a.diverAlgo?.index ?? 0).compareTo(b.diverAlgo?.index ?? 0);
      });
    for (final ind in diverItems) {
      _drawDivergenceSubChart(
        canvas,
        w,
        innerTop,
        innerH,
        barW,
        slotW,
        ind.kn,
        ind.diverAlgo!,
      );
    }
  }

  /// 副图 Kn背驰：ratio 折线；diver 在事件变化点画 ±1 短柱。
  void _drawDivergenceSubChart(
    Canvas canvas,
    double w,
    double innerTop,
    double innerH,
    double barW,
    double slotW,
    int displayKn,
    DivergenceAlgo algo,
  ) {
    if (bars.isEmpty) return;
    final asOf = segAsOf;
    final lv = asOf != null
        ? (zsAsOfBundle?.levels ?? const <LevelBundle>[])
        : levels;
    final zsK0 = asOf != null
        ? (zsAsOfBundle?.zsK0Frames ?? const <ZSFrame>[])
        : zsK0Frames;
    // 优先读会话冻结仓；无仓再现场算（单测/冷启动）
    Map<DivergenceAlgo, DivergenceAlgoK0Series> map;
    final frozen = diverFreezeStore?.level(displayKn);
    if (frozen != null) {
      map = truncateDivergenceMap(frozen, bars.length, asOf: asOf);
    } else {
      map = computeDivergenceForLevel(
        displayKn: displayKn,
        bars: bars,
        levels: lv,
        zsK0Frames: zsK0,
        config: mathIndicatorConfig,
        asOf: asOf,
        mathFreezeStore: mathFreezeStore,
      );
    }
    final series = map[algo];
    if (series == null) return;
    final maxX = asOf ?? bars.last.idx;
    var minV = -1.0;
    var maxV = 1.0;
    var any = false;
    for (var i = 0; i < bars.length && i < series.ratioAt.length; i++) {
      if (bars[i].idx > maxX) continue;
      final r = series.ratioAt[i];
      if (r == null || !r.isFinite) continue;
      if (!any) {
        minV = r;
        maxV = r;
        any = true;
      } else {
        if (r < minV) minV = r;
        if (r > maxV) maxV = r;
      }
    }
    if (minV > -1) minV = -1;
    if (maxV < 1) maxV = 1;
    if ((maxV - minV).abs() < 1e-12) {
      minV -= 1e-6;
      maxV += 1e-6;
    }
    final span = math.max(1e-9, maxV - minV);
    double subY(double v) => innerTop + (maxV - v) / span * innerH;

    final zeroPaint = Paint()
      ..color = AppPalette.rgb(0x6694A3B8)
      ..strokeWidth = 1
      ..style = PaintingStyle.stroke;
    _drawDashedLine(
      canvas,
      Offset(KlineViewport.padL, subY(0)),
      Offset(w - KlineViewport.padR, subY(0)),
      zeroPaint,
    );

    // 学习观察：十字 asOf 下，背驰副图高亮比较两段整 Kn 区间（全体算法）
    // in=蓝 / out=琥珀；MACD 类另在 MACD 副图按贡献柱差异高亮
    if (asOf != null && diverFreezeStore != null) {
      final cmp = diverFreezeStore!.spanAtOrBefore(displayKn, asOf);
      if (cmp != null) {
        void paintBand(int lo, int hi, Color color) {
          final a = lo < hi ? lo : hi;
          final b = lo < hi ? hi : lo;
          for (var x = a; x <= b; x++) {
            if (x > maxX) continue;
            if (x < viewport.viewXMin - 1 || x > viewport.viewXMax + 1) {
              continue;
            }
            final cx = _barCenterX(x, w, slotW);
            final half = math.max(1.0, slotW * 0.45);
            canvas.drawRect(
              Rect.fromLTRB(cx - half, innerTop, cx + half, innerTop + innerH),
              Paint()..color = color,
            );
          }
        }

        paintBand(cmp.inLoX, cmp.inHiX, AppPalette.rgb(0x552563EB));
        paintBand(cmp.outLoX, cmp.outHiX, AppPalette.rgb(0x55F59E0B));
      }
    }

    final upBar = Paint()..color = IndicatorLinePalette.histUp;
    final dnBar = Paint()..color = IndicatorLinePalette.histDown;
    final halfW = math.max(1.0, barW * 0.3);
    var prevFlag = 0;
    for (var i = 0; i < bars.length && i < series.diverAt.length; i++) {
      final x = bars[i].idx;
      if (x > maxX) continue;
      final flag = series.diverAt[i];
      final changed = flag != prevFlag;
      prevFlag = flag;
      if (!changed || flag == 0) continue;
      if (x < viewport.viewXMin - 1 || x > viewport.viewXMax + 1) continue;
      final cx = _barCenterX(x, w, slotW);
      final y0 = subY(0);
      final y1 = subY(flag.toDouble());
      final top = math.min(y0, y1);
      final bot = math.max(y0, y1);
      canvas.drawRect(
        Rect.fromLTRB(
            cx - halfW, top, cx + halfW, bot < top + 1 ? top + 1 : bot),
        flag > 0 ? upBar : dnBar,
      );
    }

    final linePaint = Paint()
      ..color = ChartLevelLineStyle.colorForDisplayKn(displayKn)
      ..strokeWidth = 1.2
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round;
    Offset? prev;
    for (var i = 0; i < bars.length && i < series.ratioAt.length; i++) {
      final x = bars[i].idx;
      if (x > maxX) {
        prev = null;
        continue;
      }
      final r = series.ratioAt[i];
      if (r == null || !r.isFinite) {
        prev = null;
        continue;
      }
      if (x < viewport.viewXMin - 1 || x > viewport.viewXMax + 1) {
        prev = null;
        continue;
      }
      final pt = Offset(_barCenterX(x, w, slotW), subY(r));
      if (prev != null) canvas.drawLine(prev, pt, linePaint);
      prev = pt;
    }
  }

  /// 副图 Kn相邻比例。
  void _drawAdjacentRatioSubChart(
    Canvas canvas,
    double w,
    double innerTop,
    double innerH,
    double barW,
    double slotW,
    int displayKn,
  ) {
    final hist = adjacentRatioHistoryByKn[displayKn] ?? const [];
    if (hist.isEmpty || bars.isEmpty) return;
    final asOf = segAsOf ?? bars.last.idx;
    var minV = 0.0;
    var maxV = 1.382;
    for (final p in hist) {
      if (p.x > asOf) continue;
      if (p.ratio < minV) minV = p.ratio;
      if (p.ratio > maxV) maxV = p.ratio;
    }
    final span = math.max(1e-9, maxV - minV);
    double subY(double v) => innerTop + (maxV - v) / span * innerH;

    // 参考线 1.000 / 1.382
    final refPaint = Paint()
      ..color = AppPalette.rgb(0x6694A3B8)
      ..strokeWidth = 1
      ..style = PaintingStyle.stroke;
    for (final ref in [1.0, 1.382]) {
      if (ref < minV || ref > maxV) continue;
      final y = subY(ref);
      _drawDashedLine(
        canvas,
        Offset(KlineViewport.padL, y),
        Offset(w - KlineViewport.padR, y),
        refPaint,
      );
    }

    final linePaint = Paint()
      ..color = AppPalette.rgb(0xFF2563EB)
      ..strokeWidth = 1.5
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round;
    Offset? prev;
    final sorted = [...hist]..sort((a, b) => a.x.compareTo(b.x));
    for (final p in sorted) {
      if (p.x > asOf) {
        prev = null;
        continue;
      }
      if (p.x < viewport.viewXMin - 1 || p.x > viewport.viewXMax + 1) {
        prev = null;
        continue;
      }
      final pt = Offset(_barCenterX(p.x, w, slotW), subY(p.ratio));
      if (prev != null) canvas.drawLine(prev, pt, linePaint);
      prev = pt;
    }
  }

  /// 副图 Kn连线斜率：折线连相邻有点 K0；仅画 0 轴虚线；升/降点色区分。
  void _drawLineSlopeSubChart(
    Canvas canvas,
    double w,
    double innerTop,
    double innerH,
    double barW,
    double slotW,
    int displayKn,
  ) {
    final hist = lineSlopeHistoryByKn[displayKn] ?? const [];
    if (hist.isEmpty || bars.isEmpty) return;
    final asOf = segAsOf ?? bars.last.idx;
    var minV = 0.0;
    var maxV = 0.0;
    var any = false;
    for (final p in hist) {
      if (p.x > asOf) continue;
      if (!any) {
        minV = p.slope;
        maxV = p.slope;
        any = true;
      } else {
        if (p.slope < minV) minV = p.slope;
        if (p.slope > maxV) maxV = p.slope;
      }
    }
    if (!any) return;
    // 保证 0 轴落在可视内
    if (minV > 0) minV = 0;
    if (maxV < 0) maxV = 0;
    if ((maxV - minV).abs() < 1e-12) {
      minV -= 1e-6;
      maxV += 1e-6;
    }
    final span = math.max(1e-9, maxV - minV);
    double subY(double v) => innerTop + (maxV - v) / span * innerH;

    final zeroPaint = Paint()
      ..color = AppPalette.rgb(0x6694A3B8)
      ..strokeWidth = 1
      ..style = PaintingStyle.stroke;
    _drawDashedLine(
      canvas,
      Offset(KlineViewport.padL, subY(0)),
      Offset(w - KlineViewport.padR, subY(0)),
      zeroPaint,
    );

    final layerColor = ChartLevelLineStyle.colorForDisplayKn(displayKn);
    final linePaint = Paint()
      ..color = layerColor
      ..strokeWidth = 1.5
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round;
    final upDot = Paint()
      ..color = AppPalette.rgb(0xFFE11D48)
      ..style = PaintingStyle.fill;
    final downDot = Paint()
      ..color = AppPalette.rgb(0xFF2563EB)
      ..style = PaintingStyle.fill;

    Offset? prev;
    final sorted = [...hist]..sort((a, b) => a.x.compareTo(b.x));
    for (final p in sorted) {
      if (p.x > asOf) {
        prev = null;
        continue;
      }
      if (p.x < viewport.viewXMin - 1 || p.x > viewport.viewXMax + 1) {
        prev = null;
        continue;
      }
      final pt = Offset(_barCenterX(p.x, w, slotW), subY(p.slope));
      if (prev != null) canvas.drawLine(prev, pt, linePaint);
      canvas.drawCircle(pt, 2.2, p.dir == 'up' ? upDot : downDot);
      prev = pt;
    }
  }

  /// 副图 Kn MACD：DIF/DEA 线 + MACD 柱。
  void _drawMacdSubChart(
    Canvas canvas,
    double w,
    double innerTop,
    double innerH,
    double barW,
    double slotW,
    int displayKn,
  ) {
    if (bars.isEmpty) return;
    final asOf = segAsOf;
    final MacdK0Series macd = mathFreezeStore?.macd(displayKn) ??
        computeMacdForLevel(
          displayKn: displayKn,
          bars: bars,
          levels: asOf != null
              ? (zsAsOfBundle?.levels ?? const <LevelBundle>[])
              : levels,
          fast: mathIndicatorConfig.macdFast,
          slow: mathIndicatorConfig.macdSlow,
          signal: mathIndicatorConfig.macdSignal,
          asOf: asOf,
        );
    final maxX = asOf ?? bars.last.idx;
    var minV = 0.0;
    var maxV = 0.0;
    var any = false;
    final dif = macd.dif;
    final dea = macd.dea;
    final histArr = macd.macd;
    final nMacd = math.min(bars.length, math.min(dif.length, math.min(dea.length, histArr.length)));
    for (var i = 0; i < nMacd; i++) {
      if (bars[i].idx > maxX) continue;
      for (final v in [dif[i], dea[i], histArr[i]]) {
        if (v == null) continue;
        if (!any) {
          minV = v;
          maxV = v;
          any = true;
        } else {
          if (v < minV) minV = v;
          if (v > maxV) maxV = v;
        }
      }
    }
    if (!any) return;
    if (minV > 0) minV = 0;
    if (maxV < 0) maxV = 0;
    if ((maxV - minV).abs() < 1e-12) {
      minV -= 1e-6;
      maxV += 1e-6;
    }
    final span = math.max(1e-9, maxV - minV);
    double subY(double v) => innerTop + (maxV - v) / span * innerH;

    final zeroPaint = Paint()
      ..color = AppPalette.rgb(0x6694A3B8)
      ..strokeWidth = 1
      ..style = PaintingStyle.stroke;
    _drawDashedLine(
      canvas,
      Offset(KlineViewport.padL, subY(0)),
      Offset(w - KlineViewport.padR, subY(0)),
      zeroPaint,
    );

    // 学习观察：十字 asOf 下按算法差异高亮实际贡献柱
    // area=同号连续段；peak/full_area=整段同向柱；diff=整段全部非空柱；peak 另标极值点
    // in=蓝半透明底，out=琥珀半透明底
    final macdAlgo = macdDivergenceAlgoForKn(subIndicators, displayKn);
    if (asOf != null &&
        macdAlgo != null &&
        diverFreezeStore != null) {
      final cmp = diverFreezeStore!.spanAtOrBefore(displayKn, asOf);
      final hl = cmp == null
          ? null
          : buildDivergenceMacdHighlight(
              algo: macdAlgo,
              span: cmp,
              macdHist: histArr,
            );
      if (hl != null) {
        void paintXs(List<int> xs, Color color) {
          for (final x in xs) {
            if (x > maxX) continue;
            if (x < viewport.viewXMin - 1 || x > viewport.viewXMax + 1) {
              continue;
            }
            final cx = _barCenterX(x, w, slotW);
            final half = math.max(1.0, slotW * 0.45);
            canvas.drawRect(
              Rect.fromLTRB(cx - half, innerTop, cx + half, innerTop + innerH),
              Paint()..color = color,
            );
          }
        }

        void paintPeakMark(int? peakX, Color color) {
          if (peakX == null || peakX > maxX) return;
          if (peakX < viewport.viewXMin - 1 || peakX > viewport.viewXMax + 1) {
            return;
          }
          final cx = _barCenterX(peakX, w, slotW);
          final half = math.max(1.5, slotW * 0.5);
          canvas.drawRect(
            Rect.fromLTRB(
              cx - half,
              innerTop,
              cx + half,
              innerTop + innerH,
            ),
            Paint()
              ..color = color
              ..style = PaintingStyle.stroke
              ..strokeWidth = 2,
          );
        }

        paintXs(hl.inXs, AppPalette.rgb(0x552563EB)); // in 蓝
        paintXs(hl.outXs, AppPalette.rgb(0x55F59E0B)); // out 琥珀
        if (hl.algo == DivergenceAlgo.peak) {
          paintPeakMark(hl.inPeakX, AppPalette.rgb(0xFF2563EB));
          paintPeakMark(hl.outPeakX, AppPalette.rgb(0xFFF59E0B));
        }
      }
    }

    final upBar = Paint()..color = IndicatorLinePalette.histUp;
    final dnBar = Paint()..color = IndicatorLinePalette.histDown;
    final halfW = math.max(1.0, barW * 0.35);
    for (var i = 0; i < nMacd; i++) {
      final x = bars[i].idx;
      if (x > maxX) continue;
      if (x < viewport.viewXMin - 1 || x > viewport.viewXMax + 1) continue;
      final hist = histArr[i];
      if (hist == null) continue;
      final cx = _barCenterX(x, w, slotW);
      final y0 = subY(0);
      final y1 = subY(hist);
      final top = math.min(y0, y1);
      final bot = math.max(y0, y1);
      canvas.drawRect(
        Rect.fromLTRB(cx - halfW, top, cx + halfW, bot < top + 1 ? top + 1 : bot),
        hist >= 0 ? upBar : dnBar,
      );
    }

    final difPaint = Paint()
      ..color = IndicatorLinePalette.macdDif
      ..strokeWidth = 1.2
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round;
    final deaPaint = Paint()
      ..color = IndicatorLinePalette.macdDea
      ..strokeWidth = 1.2
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round;
    Offset? prevDif;
    Offset? prevDea;
    for (var i = 0; i < nMacd; i++) {
      final x = bars[i].idx;
      if (x > maxX) {
        prevDif = null;
        prevDea = null;
        continue;
      }
      if (x < viewport.viewXMin - 1 || x > viewport.viewXMax + 1) {
        prevDif = null;
        prevDea = null;
        continue;
      }
      final cx = _barCenterX(x, w, slotW);
      final d = dif[i];
      if (d != null) {
        final pt = Offset(cx, subY(d));
        if (prevDif != null) canvas.drawLine(prevDif, pt, difPaint);
        prevDif = pt;
      } else {
        prevDif = null;
      }
      final e = dea[i];
      if (e != null) {
        final pt = Offset(cx, subY(e));
        if (prevDea != null) canvas.drawLine(prevDea, pt, deaPaint);
        prevDea = pt;
      } else {
        prevDea = null;
      }
    }
  }

  /// 陈浩筹码副图项（全部仅 K0）。一项一块面板，各面板独立 y 轴。
  static const Set<SubIndicatorKind> _chenhaoSubKinds = {
    SubIndicatorKind.chipDist,
    SubIndicatorKind.winner,
    SubIndicatorKind.trapped,
    SubIndicatorKind.cys,
    SubIndicatorKind.cyqk,
    SubIndicatorKind.cyqkBar,
    SubIndicatorKind.lockFactor,
    SubIndicatorKind.asr,
    SubIndicatorKind.ckdp,
    SubIndicatorKind.ckdw,
    SubIndicatorKind.cbw,
    SubIndicatorKind.rpy,
    SubIndicatorKind.myp,
    SubIndicatorKind.shiftDown,
    SubIndicatorKind.sideways,
    SubIndicatorKind.ninetyThree,
    SubIndicatorKind.cyf,
  };

  static bool _isChenhaoSubKind(SubIndicatorKind k) =>
      _chenhaoSubKinds.contains(k);

  /// 勾了主图「筹码分布直方图」时，chip 层要跟十字线所在根重绘（它只画当前一根）。
  bool get _needsChipHistogramFollow =>
      mainIndicators.any((e) => e.kind == MainIndicatorKind.chipHistogram);

  /// 两融副图（爬虫 q_margin）：融资净买入柱（红涨绿跌）+ 融资余额占比线
  /// （蓝）+ 融券余额线（紫）。防未来与百度同口径：行先按 effective_date
  /// 对齐到 >= effective_date 的首根（每行只占对齐的那一根），再以步进
  /// 当步截断（步进回退看不到未来行）。
  /// 无数据不画：空值/无行根不画柱、线在该处断开，绝不跨越空值连线，
  /// 也不用最近已生效值补画（最近已生效只用于读数）。
  /// 比例：三项量纲不同（元 vs %），各自按自身全程极值归一（双轴口径），
  /// 柱以 0 为轴；数值看指标栏/十字信息。
  /// 副图爬虫面板区：两融（一块）+ 百度每字段一块，纵向等分，
    /// 项间 2px + 分隔虚线；每块面板独立裁剪与 y 轴，不再几十项叠画一窗。
    void _drawCrawlerSubPanels(
      Canvas canvas,
      double w,
      double top,
      double innerH,
      double barW,
      double slotW,
      Set<MarginField> marginFields,
      Set<BaiduField> baiduFields,
      Set<EastmoneyField> eastmoneyFields,
      Set<TvField> tvFields,
    ) {
      if (bars.isEmpty || innerH <= 0) return;
      final hasMargin = marginFields.isNotEmpty && marginRows.isNotEmpty;
      final orderedBaidu = baiduSeries.isEmpty
          ? const <BaiduField>[]
          : [
              for (final f in BaiduField.values)
                if (baiduFields.contains(f)) f,
            ];
      final orderedEastmoney = eastmoneySeries.isEmpty
          ? const <EastmoneyField>[]
          : [
              for (final f in EastmoneyField.values)
                if (eastmoneyFields.contains(f)) f,
            ];
      final orderedTv = tvRows.isEmpty
          ? const <TvField>[]
          : [
              for (final f in TvField.values)
                if (tvFields.contains(f)) f,
            ];
      final n = (hasMargin ? 1 : 0) +
          orderedBaidu.length +
          orderedEastmoney.length +
          orderedTv.length;
      if (n <= 0) return;
      var gap = n > 1 ? 2.0 : 0.0;
      var bandH = (innerH - gap * (n - 1)) / n;
      if (bandH < 4) {
        gap = 0.0;
        bandH = innerH / n;
      }
      final sepPaint = Paint()
        ..color = AppPalette.rgb(0x3347546B)
        ..strokeWidth = 1
        ..style = PaintingStyle.stroke;
      final barDates = _crawlerBarDates();
      final stepPos = _crawlerStepPos();
      final baiduValues = orderedBaidu.isEmpty
          ? const <BaiduField, List<double?>>{}
          : baiduSeriesAtBarsForFields(
              rows: baiduSeries,
              barDates: barDates,
              stepBarIdx: stepPos,
              fields: orderedBaidu.toSet(),
            );
      final eastmoneyValues = orderedEastmoney.isEmpty
          ? const <EastmoneyField, List<double?>>{}
          : eastmoneySeriesAtBarsForFields(
              rows: eastmoneySeries,
              barDates: barDates,
              stepBarIdx: stepPos,
              fields: orderedEastmoney.toSet(),
            );
      final tvValues = orderedTv.isEmpty
          ? const <TvField, List<double?>>{}
          : tvSeriesAtBarsForFields(
              rows: tvRows,
              barDates: barDates,
              stepBarIdx: stepPos,
              fields: orderedTv.toSet(),
            );
      final marginValues = hasMargin
          ? {
              for (final f in marginFields)
                f: marginSeriesAtBars(
                  rows: marginRows,
                  barDates: barDates,
                  stepBarIdx: stepPos,
                  field: f,
                ),
            }
          : const <MarginField, List<double?>>{};
      var curTop = top;
      var panelIdx = 0;
      if (hasMargin) {
        canvas.save();
        canvas.clipRect(Rect.fromLTWH(0, curTop, w, bandH));
        _drawMarginPanel(
            canvas, w, curTop, bandH, barW, slotW, marginFields, marginValues);
        canvas.restore();
        curTop += bandH + gap;
        panelIdx++;
      }
      for (final f in orderedBaidu) {
        if (panelIdx > 0) {
          _drawDashedLine(
            canvas,
            Offset(KlineViewport.padL, curTop - gap / 2),
            Offset(w - KlineViewport.padR, curTop - gap / 2),
            sepPaint,
          );
        }
        canvas.save();
        canvas.clipRect(Rect.fromLTWH(0, curTop, w, bandH));
        _drawBaiduFieldPanel(canvas, w, curTop, bandH, barW, slotW, f,
            baiduValues[f] ?? const []);
        canvas.restore();
        curTop += bandH + gap;
        panelIdx++;
      }
      for (final f in orderedEastmoney) {
        if (panelIdx > 0) {
          _drawDashedLine(
            canvas,
            Offset(KlineViewport.padL, curTop - gap / 2),
            Offset(w - KlineViewport.padR, curTop - gap / 2),
            sepPaint,
          );
        }
        canvas.save();
        canvas.clipRect(Rect.fromLTWH(0, curTop, w, bandH));
        _drawEastmoneyFieldPanel(canvas, w, curTop, bandH, barW, slotW, f,
            eastmoneyValues[f] ?? const []);
        canvas.restore();
        curTop += bandH + gap;
        panelIdx++;
      }
      for (final f in orderedTv) {
        if (panelIdx > 0) {
          _drawDashedLine(
            canvas,
            Offset(KlineViewport.padL, curTop - gap / 2),
            Offset(w - KlineViewport.padR, curTop - gap / 2),
            sepPaint,
          );
        }
        canvas.save();
        canvas.clipRect(Rect.fromLTWH(0, curTop, w, bandH));
        _drawTvFieldPanel(
            canvas, w, curTop, bandH, barW, slotW, f, tvValues[f] ?? const []);
        canvas.restore();
        curTop += bandH + gap;
        panelIdx++;
      }
    }

    /// TV 技术评级单字段面板（来源 TradingView）：评分固定量程 -1~1，
    /// 五档区间背景按红涨绿跌着色（强买/买入红、中性灰、卖出/强卖绿），
    /// 0 轴实线、±0.5 强买/强卖分界与 ±0.1 中性分界虚线；快照孤立点
    /// 画圆点 + 槽宽短段（填充方向色、描边字段色），绝不跨根连线。
    void _drawTvFieldPanel(
      Canvas canvas,
      double w,
      double innerTop,
      double innerH,
      double barW,
      double slotW,
      TvField field,
      List<double?> vals,
    ) {
      if (innerH <= 0 || vals.isEmpty) return;
      final stepPos = _crawlerStepPos();
      double cxOf(int i) => _barCenterX(bars[i].idx, w, slotW);
      double yOf(double v) =>
          innerTop + (1.0 - (v.clamp(-1.0, 1.0) + 1.0) / 2.0) * innerH;
      final left = KlineViewport.padL;
      final right = w - KlineViewport.padR;
      // 五档区间背景
      for (var b = 0; b < TvStyle.bandColors.length; b++) {
        final y1 = yOf(TvStyle.bandEdges[b]);
        final y2 = yOf(TvStyle.bandEdges[b + 1]);
        canvas.drawRect(
          Rect.fromLTRB(left, y1, right, y2),
          Paint()..color = TvStyle.bandColors[b],
        );
      }
      // 分界线：0 轴实线，±0.5/±0.1 虚线
      final zeroPaint = Paint()
        ..color = const Color(0xFF9E9E9E).withValues(alpha: 0.65)
        ..strokeWidth = 1;
      canvas.drawLine(Offset(left, yOf(0)), Offset(right, yOf(0)), zeroPaint);
      final dashPaint = Paint()
        ..color = const Color(0xFF9E9E9E).withValues(alpha: 0.45)
        ..strokeWidth = 1;
      for (final edge in const [0.5, 0.1, -0.1, -0.5]) {
        final y = yOf(edge);
        for (var x = left; x < right; x += 8) {
          canvas.drawLine(
              Offset(x, y), Offset(math.min(x + 4, right), y), dashPaint);
        }
      }
      // 孤立点 + 槽宽短段（不跨根连线）
      final fieldColor = TvStyle.colorOf(field);
      for (var i = 0; i <= stepPos && i < vals.length; i++) {
        final v = vals[i];
        if (v == null) continue;
        final cx = cxOf(i);
        if (cx < -slotW || cx > w + slotW) continue;
        final y = yOf(v);
        final segPaint = Paint()
          ..color = TvStyle.directionColorOf(v)
          ..strokeWidth = 2.2
          ..strokeCap = StrokeCap.round;
        final half = math.max(2.0, slotW / 2);
        canvas.drawLine(Offset(cx - half, y), Offset(cx + half, y), segPaint);
        canvas.drawCircle(
          Offset(cx, y),
          3.0,
          Paint()..color = TvStyle.directionColorOf(v),
        );
        canvas.drawCircle(
          Offset(cx, y),
          3.0,
          Paint()
            ..color = fieldColor
            ..style = PaintingStyle.stroke
            ..strokeWidth = 1.4,
        );
      }
    }

    /// 两融面板：净买入柱 + 占比线 + 融券线，共用本面板内区（各自归一）。
    void _drawMarginPanel(
      Canvas canvas,
      double w,
      double innerTop,
      double innerH,
      double barW,
      double slotW,
      Set<MarginField> fields,
      Map<MarginField, List<double?>> values,
    ) {
      if (innerH <= 0) return;
      final stepPos = _crawlerStepPos();
      final bottom = innerTop + innerH;
      double cxOf(int i) => _barCenterX(bars[i].idx, w, slotW);
  
      // 净买入柱：极值含 0 对称取整轴（步进截止内全程极值，不随平移跳变）。
      if (fields.contains(MarginField.netBuy)) {
        final vals = values[MarginField.netBuy] ?? const <double?>[];
        var maxAbs = 0.0;
        for (final v in vals) {
          if (v != null && v.abs() > maxAbs) maxAbs = v.abs();
        }
        if (maxAbs > 0) {
          maxAbs *= 1.08;
          final zeroY = innerTop + innerH / 2;
          final dash = Paint()
            ..color = const Color(0xFF9E9E9E).withValues(alpha: 0.5)
            ..strokeWidth = 1;
          for (var x = 0.0; x < w; x += 8) {
            canvas.drawLine(
                Offset(x, zeroY), Offset(math.min(x + 4, w), zeroY), dash);
          }
          final upPaint = Paint()..color = MarginStyle.netBuyUp;
          final downPaint = Paint()..color = MarginStyle.netBuyDown;
          final bw = math.max(1.0, barW * 0.7);
          for (var i = 0; i <= stepPos && i < vals.length; i++) {
            final v = vals[i];
            if (v == null || v == 0) continue;
            final cx = cxOf(i);
            if (cx < -slotW || cx > w + slotW) continue;
            final y = zeroY - (v / maxAbs) * (innerH / 2);
            canvas.drawRect(
              Rect.fromLTRB(cx - bw / 2, math.min(y, zeroY), cx + bw / 2,
                  math.max(y, zeroY)),
              v > 0 ? upPaint : downPaint,
            );
          }
        }
      }
  
      // 占比/融券线：各自全程极值归一到内区（留 6% 边距）；相邻两根都有值
      // 才连段，空值/无行处断线；孤立单点画小圆点。
      for (final f in const [
        MarginField.balanceRatio,
        MarginField.shortBalance,
      ]) {
        if (!fields.contains(f)) continue;
        final vals = values[f] ?? const <double?>[];
        double? lo, hi;
        for (final v in vals) {
          if (v == null) continue;
          if (lo == null || v < lo) lo = v;
          if (hi == null || v > hi) hi = v;
        }
        if (lo == null || hi == null) continue;
        var span = hi - lo;
        if (span <= 0) span = hi.abs() > 0 ? hi.abs() * 0.1 : 1.0;
        final pad = span * 0.06;
        final minV = lo - pad;
        final maxV = hi + pad;
        double yOf(double v) => bottom - ((v - minV) / (maxV - minV)) * innerH;
        final linePaint = Paint()
          ..color = MarginStyle.colorOf(f)
          ..strokeWidth = 1.4
          ..style = PaintingStyle.stroke;
        final dotPaint = Paint()..color = MarginStyle.colorOf(f);
        for (var i = 0; i <= stepPos && i < vals.length; i++) {
          final v = vals[i];
          if (v == null) continue;
          final cx = cxOf(i);
          if (cx < -slotW || cx > w + slotW) continue;
          final prev = i > 0 ? vals[i - 1] : null;
          final next = i + 1 < vals.length ? vals[i + 1] : null;
          if (prev != null) {
            canvas.drawLine(
              Offset(cxOf(i - 1), yOf(prev)),
              Offset(cx, yOf(v)),
              linePaint,
            );
          } else if (next == null) {
            canvas.drawCircle(Offset(cx, yOf(v)), 1.8, dotPaint);
          }
        }
      }
    }
  
    /// 百度副图单字段面板（爬虫快照）：防未来对齐见 crawler_baidu.dart。
    /// 一块面板只画一个字段、独立 y 轴：快照孤立点，相邻两根都有值才连线，
    /// 孤立单点画小圆点；柱按自身极值含 0 对称定轴，正/负柱各用该字段
    /// 专属正负色（与其它字段、与图例一致）。
    void _drawBaiduFieldPanel(
      Canvas canvas,
      double w,
      double innerTop,
      double innerH,
      double barW,
      double slotW,
      BaiduField field,
      List<double?> vals,
    ) {
      if (innerH <= 0 || vals.isEmpty) return;
      final stepPos = _crawlerStepPos();
      final bottom = innerTop + innerH;
      double cxOf(int i) => _barCenterX(bars[i].idx, w, slotW);
  
      if (field.isBar) {
        var maxAbs = 0.0;
        for (final v in vals) {
          if (v != null && v.abs() > maxAbs) maxAbs = v.abs();
        }
        if (maxAbs <= 0) return;
        maxAbs *= 1.08;
        final zeroY = innerTop + innerH / 2;
        final dash = Paint()
          ..color = const Color(0xFF9E9E9E).withValues(alpha: 0.5)
          ..strokeWidth = 1;
        for (var x = 0.0; x < w; x += 8) {
          canvas.drawLine(
              Offset(x, zeroY), Offset(math.min(x + 4, w), zeroY), dash);
        }
        final posPaint = Paint()..color = BaiduStyle.barPositiveOf(field);
        final negPaint = Paint()..color = BaiduStyle.barNegativeOf(field);
        final bw = math.max(1.0, math.min(barW * 0.7, slotW * 0.7));
        for (var i = 0; i <= stepPos && i < vals.length; i++) {
          final v = vals[i];
          if (v == null || v == 0) continue;
          final cx = cxOf(i);
          if (cx < -slotW || cx > w + slotW) continue;
          final y = zeroY - (v / maxAbs) * (innerH / 2);
          canvas.drawRect(
            Rect.fromLTRB(cx - bw / 2, math.min(y, zeroY), cx + bw / 2,
                math.max(y, zeroY)),
            v > 0 ? posPaint : negPaint,
          );
        }
        return;
      }
  
      double? lo, hi;
      for (final v in vals) {
        if (v == null) continue;
        if (lo == null || v < lo) lo = v;
        if (hi == null || v > hi) hi = v;
      }
      if (lo == null || hi == null) return;
      var span = hi - lo;
      if (span <= 0) span = hi.abs() > 0 ? hi.abs() * 0.1 : 1.0;
      final pad = span * 0.06;
      final minV = lo - pad;
      final maxV = hi + pad;
      double yOf(double v) => bottom - ((v - minV) / (maxV - minV)) * innerH;
      final color = BaiduStyle.colorOf(field);
      final linePaint = Paint()
        ..color = color
        ..strokeWidth = 1.4
        ..style = PaintingStyle.stroke;
      final dotPaint = Paint()..color = color;
      for (var i = 0; i <= stepPos && i < vals.length; i++) {
        final v = vals[i];
        if (v == null) continue;
        final cx = cxOf(i);
        if (cx < -slotW || cx > w + slotW) continue;
        final prev = i > 0 ? vals[i - 1] : null;
        final next = i + 1 < vals.length ? vals[i + 1] : null;
        if (prev != null) {
          canvas.drawLine(
            Offset(cxOf(i - 1), yOf(prev)),
            Offset(cx, yOf(v)),
            linePaint,
          );
        } else if (next == null) {
          canvas.drawCircle(Offset(cx, yOf(v)), 1.8, dotPaint);
        }
      }
    }

    /// 东财副图单字段面板（爬虫快照）：一字段一块面板独立 y 轴，
    /// 与百度单字段面板同一绘制口径（柱正实色/负同色半透明+零线，
    /// 线相邻都有值才连、孤立点画圆点）。
    void _drawEastmoneyFieldPanel(
      Canvas canvas,
      double w,
      double innerTop,
      double innerH,
      double barW,
      double slotW,
      EastmoneyField field,
      List<double?> vals,
    ) {
      if (innerH <= 0 || vals.isEmpty) return;
      final stepPos = _crawlerStepPos();
      final bottom = innerTop + innerH;
      double cxOf(int i) => _barCenterX(bars[i].idx, w, slotW);

      if (field.isBar) {
        var maxAbs = 0.0;
        for (final v in vals) {
          if (v != null && v.abs() > maxAbs) maxAbs = v.abs();
        }
        if (maxAbs <= 0) return;
        maxAbs *= 1.08;
        final zeroY = innerTop + innerH / 2;
        final dash = Paint()
          ..color = const Color(0xFF9E9E9E).withValues(alpha: 0.5)
          ..strokeWidth = 1;
        for (var x = 0.0; x < w; x += 8) {
          canvas.drawLine(
              Offset(x, zeroY), Offset(math.min(x + 4, w), zeroY), dash);
        }
        final posPaint = Paint()..color = EastmoneyStyle.barPositiveOf(field);
        final negPaint = Paint()..color = EastmoneyStyle.barNegativeOf(field);
        final bw = math.max(1.0, math.min(barW * 0.7, slotW * 0.7));
        for (var i = 0; i <= stepPos && i < vals.length; i++) {
          final v = vals[i];
          if (v == null || v == 0) continue;
          final cx = cxOf(i);
          if (cx < -slotW || cx > w + slotW) continue;
          final y = zeroY - (v / maxAbs) * (innerH / 2);
          canvas.drawRect(
            Rect.fromLTRB(cx - bw / 2, math.min(y, zeroY), cx + bw / 2,
                math.max(y, zeroY)),
            v > 0 ? posPaint : negPaint,
          );
        }
        return;
      }

      double? lo, hi;
      for (final v in vals) {
        if (v == null) continue;
        if (lo == null || v < lo) lo = v;
        if (hi == null || v > hi) hi = v;
      }
      if (lo == null || hi == null) return;
      var span = hi - lo;
      if (span <= 0) span = hi.abs() > 0 ? hi.abs() * 0.1 : 1.0;
      final pad = span * 0.06;
      final minV = lo - pad;
      final maxV = hi + pad;
      double yOf(double v) => bottom - ((v - minV) / (maxV - minV)) * innerH;
      final color = EastmoneyStyle.colorOf(field);
      final linePaint = Paint()
        ..color = color
        ..strokeWidth = 1.4
        ..style = PaintingStyle.stroke;
      final dotPaint = Paint()..color = color;
      for (var i = 0; i <= stepPos && i < vals.length; i++) {
        final v = vals[i];
        if (v == null) continue;
        final cx = cxOf(i);
        if (cx < -slotW || cx > w + slotW) continue;
        final prev = i > 0 ? vals[i - 1] : null;
        final next = i + 1 < vals.length ? vals[i + 1] : null;
        if (prev != null) {
          canvas.drawLine(
            Offset(cxOf(i - 1), yOf(prev)),
            Offset(cx, yOf(v)),
            linePaint,
          );
        } else if (next == null) {
          canvas.drawCircle(Offset(cx, yOf(v)), 1.8, dotPaint);
        }
      }
    }
  /// 副图陈浩筹码。一项一块面板：纵向等分，项与项之间留 2px 并画一条分隔虚线。
  /// 比例类用 0～1，盈亏和带宽按自己的数撑开。不改 K 线画法。
  void _drawChenhaoSubs(
    Canvas canvas,
    double w,
    double innerTop,
    double innerH,
    double slotW,
    List<SubChartIndicator> picked,
  ) {
    if (bars.isEmpty || picked.isEmpty || innerH <= 0) return;
    final series = ChenhaoSeriesCache.of(chipBars ?? bars);
    final n = picked.length;
    final gap = n > 1 ? 2.0 : 0.0;
    final bandH = math.max(6.0, (innerH - gap * (n - 1)) / n);
    final sepPaint = Paint()
      ..color = AppPalette.rgb(0x3347546B)
      ..strokeWidth = 1
      ..style = PaintingStyle.stroke;
    for (var i = 0; i < n; i++) {
      final top = innerTop + i * (bandH + gap);
      if (i > 0) {
        _drawDashedLine(
          canvas,
          Offset(KlineViewport.padL, top - gap / 2),
          Offset(w - KlineViewport.padR, top - gap / 2),
          sepPaint,
        );
      }
      _paintChenhaoPanel(canvas, w, top, bandH, slotW, series, picked[i].kind);
    }
  }

  /// 单个筹码面板。y 轴按本面板自己的数据定域，不与其它筹码指标互相挤占。
  void _paintChenhaoPanel(
    Canvas canvas,
    double w,
    double innerTop,
    double innerH,
    double slotW,
    ChenhaoSeries series,
    SubIndicatorKind kind,
  ) {
    const gold = Color(0xFFEAB308);
    const green = Color(0xFF22C55E);
    const blue = Color(0xFF38BDF8);
    const orange = Color(0xFFF97316);
    const rose = Color(0xFFF43F5E);
    switch (kind) {
        case SubIndicatorKind.chipDist:
          _paintChenhaoLines(
            canvas, w, innerTop, innerH, slotW, series,
            fields: const [ChenhaoField.concentration],
            colors: const [blue],
            fixedMin: 0,
            fixedMax: 1,
            bandField: ChenhaoField.shape,
            bandColor: IndicatorLinePalette.chipShapeBand,
          );
        case SubIndicatorKind.winner:
          _paintChenhaoLines(
            canvas, w, innerTop, innerH, slotW, series,
            fields: const [ChenhaoField.winner],
            colors: const [green],
            fixedMin: 0,
            fixedMax: 1,
            refs: const [0.9],
          );
        case SubIndicatorKind.trapped:
          _paintChenhaoLines(
            canvas, w, innerTop, innerH, slotW, series,
            fields: const [ChenhaoField.trapped],
            colors: const [rose],
            fixedMin: 0,
            fixedMax: 1,
          );
        case SubIndicatorKind.cys:
          _paintChenhaoLines(
            canvas, w, innerTop, innerH, slotW, series,
            fields: const [
              ChenhaoField.cys5,
              ChenhaoField.cys13,
              ChenhaoField.cys34,
              ChenhaoField.cysInf,
            ],
            colors: const [gold, green, blue, orange],
            zeroLine: true,
          );
        case SubIndicatorKind.cyqk:
          _paintChenhaoLines(
            canvas, w, innerTop, innerH, slotW, series,
            fields: const [ChenhaoField.cyqkLen],
            colors: const [orange],
            fixedMin: 0,
            fixedMax: 100,
            refs: const [20, 50, 80],
            bandField: ChenhaoField.cyqkZone,
            bandColor: IndicatorLinePalette.chipZoneBand,
          );
        case SubIndicatorKind.cyqkBar:
          _paintChenhaoCyqkBar(canvas, w, innerTop, innerH, slotW, series);
        case SubIndicatorKind.lockFactor:
          _paintChenhaoLines(
            canvas, w, innerTop, innerH, slotW, series,
            fields: const [ChenhaoField.lockFactor],
            colors: const [gold],
            fixedMin: 0,
            fixedMax: 100,
            refs: const [33, 50, 67],
          );
        case SubIndicatorKind.asr:
          _paintChenhaoLines(
            canvas, w, innerTop, innerH, slotW, series,
            fields: const [ChenhaoField.asr],
            colors: const [blue],
            fixedMin: 0,
            fixedMax: 1,
          );
        case SubIndicatorKind.ckdp:
          _paintChenhaoLines(
            canvas, w, innerTop, innerH, slotW, series,
            fields: const [ChenhaoField.ckdp],
            colors: const [gold],
            fixedMin: 0,
            fixedMax: 1,
          );
        case SubIndicatorKind.ckdw:
          _paintChenhaoLines(
            canvas, w, innerTop, innerH, slotW, series,
            fields: const [ChenhaoField.ckdw],
            colors: const [green],
            fixedMin: 0,
            fixedMax: 1,
          );
        case SubIndicatorKind.cbw:
          _paintChenhaoLines(
            canvas, w, innerTop, innerH, slotW, series,
            fields: const [ChenhaoField.cbw],
            colors: const [rose],
          );
        case SubIndicatorKind.rpy:
          _paintChenhaoLines(
            canvas, w, innerTop, innerH, slotW, series,
            fields: const [ChenhaoField.rpy],
            colors: const [blue],
            fixedMin: 0,
            fixedMax: 1,
          );
        case SubIndicatorKind.myp:
          _paintChenhaoLines(
            canvas, w, innerTop, innerH, slotW, series,
            fields: const [ChenhaoField.myp],
            colors: const [gold],
          );
        case SubIndicatorKind.shiftDown:
          _paintChenhaoLines(
            canvas, w, innerTop, innerH, slotW, series,
            fields: const [ChenhaoField.shiftDown],
            colors: const [green],
            fixedMin: 0,
            fixedMax: 1,
          );
        case SubIndicatorKind.sideways:
          _paintChenhaoLines(
            canvas, w, innerTop, innerH, slotW, series,
            fields: const [ChenhaoField.sideways],
            colors: const [blue],
            fixedMin: 0,
            fixedMax: 1,
          );
        case SubIndicatorKind.ninetyThree:
          _paintChenhaoLines(
            canvas, w, innerTop, innerH, slotW, series,
            fields: const [ChenhaoField.ninety3],
            colors: const [rose],
            fixedMin: 0,
            fixedMax: 1,
            stems: true,
          );
        case SubIndicatorKind.cyf:
          _paintChenhaoLines(
            canvas, w, innerTop, innerH, slotW, series,
            fields: const [ChenhaoField.cyf13],
            colors: const [gold],
            fixedMin: 0,
            fixedMax: 100,
            refs: const [20, 80],
          );
        case SubIndicatorKind.volume:
        case SubIndicatorKind.tickCount:
        case SubIndicatorKind.fractalConfirm:
        case SubIndicatorKind.fractalJudgment:
        case SubIndicatorKind.fractalPeakDist:
        case SubIndicatorKind.truncation:
        case SubIndicatorKind.zsConfirm:
        case SubIndicatorKind.zsJudgment:
        case SubIndicatorKind.buy1:
        case SubIndicatorKind.buy2:
        case SubIndicatorKind.buyN:
        case SubIndicatorKind.adjacentRatio:
        case SubIndicatorKind.lineSlope:
        case SubIndicatorKind.macd:
        case SubIndicatorKind.rsi:
        case SubIndicatorKind.kdj:
        case SubIndicatorKind.divergence:
        case SubIndicatorKind.marginNetBuy:
        case SubIndicatorKind.marginBalanceRatio:
        case SubIndicatorKind.marginShortBalance:
      case SubIndicatorKind.baiduScoreSynthesis:
      case SubIndicatorKind.baiduScoreTechnology:
      case SubIndicatorKind.baiduScoreCapital:
      case SubIndicatorKind.baiduScoreMarket:
      case SubIndicatorKind.baiduScoreFinance:
      case SubIndicatorKind.baiduAnalysisSynthesis:
      case SubIndicatorKind.baiduAnalysisPrice:
      case SubIndicatorKind.baiduAnalysisIncome:
      case SubIndicatorKind.baiduAnalysisFinance:
      case SubIndicatorKind.baiduAnalysisValuation:
      case SubIndicatorKind.baiduAnalysisRisk:
      case SubIndicatorKind.baiduAnalysisBeatPct:
      case SubIndicatorKind.baiduBeta:
      case SubIndicatorKind.baiduCorr:
      case SubIndicatorKind.baiduVol90d:
      case SubIndicatorKind.baiduVol5y:
      case SubIndicatorKind.baiduFundSuperNet:
      case SubIndicatorKind.baiduFundLargeNet:
      case SubIndicatorKind.baiduFundMediumNet:
      case SubIndicatorKind.baiduFundLittleNet:
      case SubIndicatorKind.baiduFundMainNet:
      case SubIndicatorKind.baiduFundMainRank:
      case SubIndicatorKind.baiduFundFloatPct:
      case SubIndicatorKind.baiduIndustryL1MainNet:
      case SubIndicatorKind.baiduIndustryL2MainNet:
      case SubIndicatorKind.baiduIndustryL2Net3d:
      case SubIndicatorKind.baiduIndustryL2Net5d:
      case SubIndicatorKind.baiduIndustryL2Net10d:
      case SubIndicatorKind.baiduIndustryL2Net20d:
      case SubIndicatorKind.baiduVoteUpRate:
      case SubIndicatorKind.baiduVoteWeekRate:
      case SubIndicatorKind.baiduSentimentGoodPct:
      case SubIndicatorKind.baiduSentimentNeutralPct:
      case SubIndicatorKind.baiduSentimentBadPct:
      case SubIndicatorKind.baiduSentimentRank:
      case SubIndicatorKind.baiduSentimentNewsCount:
      case SubIndicatorKind.baiduHolderCount:
      case SubIndicatorKind.baiduTop10HolderPct:
      case SubIndicatorKind.baiduTop10FloatPct:
      case SubIndicatorKind.eastmoneyEmcScore:
      case SubIndicatorKind.eastmoneyEmcRank:
      case SubIndicatorKind.eastmoneyEmcFocus:
      case SubIndicatorKind.eastmoneyEmcOrg:
      case SubIndicatorKind.eastmoneyEmcPrimeInflow:
      case SubIndicatorKind.eastmoneyPeTtm:
      case SubIndicatorKind.eastmoneyPb:
      case SubIndicatorKind.eastmoneyPsTtm:
      case SubIndicatorKind.eastmoneyPeg:
      case SubIndicatorKind.eastmoneyTotalMktCap:
      case SubIndicatorKind.eastmoneyRise1Prob:
      case SubIndicatorKind.eastmoneyRise5Prob:
      case SubIndicatorKind.eastmoneyParticipation:
      case SubIndicatorKind.eastmoneyPopularityRank:
      case SubIndicatorKind.eastmoneyFocusIndex:
      case SubIndicatorKind.eastmoneyFinEps:
      case SubIndicatorKind.eastmoneyFinRoe:
      case SubIndicatorKind.eastmoneyFinRevYoy:
      case SubIndicatorKind.eastmoneyFinNpYoy:
      case SubIndicatorKind.eastmoneyFinGrossMargin:
      case SubIndicatorKind.eastmoneyFinDebtRatio:
      case SubIndicatorKind.eastmoneyFinBps:
      case SubIndicatorKind.eastmoneyPledgeRatio:
      case SubIndicatorKind.eastmoneyHolderNum:
      case SubIndicatorKind.eastmoneyHolderRatio:
      case SubIndicatorKind.eastmoneyAvgHold:
      case SubIndicatorKind.eastmoneyConsensusEps:
      case SubIndicatorKind.eastmoneyConsensusRating:
      case SubIndicatorKind.eastmoneyConsensusOrgNum:
      case SubIndicatorKind.tvRecommend:
      case SubIndicatorKind.tvMa:
      case SubIndicatorKind.tvOsc:
      case SubIndicatorKind.tvRec15m:
      case SubIndicatorKind.tvRec1h:
      case SubIndicatorKind.tvRec4h:
      case SubIndicatorKind.tvRec1w:
      case SubIndicatorKind.tvRec1m:
      case SubIndicatorKind.baiduFloatShareRatio:
          break;
      }
  }

  /// 筹码分布直方图列（主图右侧窗格）：价格纵轴与主图共用，横条右对齐向左伸。
  ///
  /// 数据与「筹码分布·峰线」同源：`ChipProfileCompute` 的细价桶（bucketStep），
  /// 由 [ChipHistogramPainter] 按**可见价段**重采样成 histogramBins 条——柱高恒为
  /// 可见价段/档数，不受全历史价格跨度影响；获利/套牢按收盘价分色，收盘价黄虚线。
  /// 与峰线共用 profile/cutoff；双列并排时画在外列（[paneLeft] 为峰线列右缘）。
  void _paintChipHistogramMain(
    Canvas canvas, {
    required ChipProfileData profile,
    required double? close,
    required double paneLeft,
    required double paneWidth,
    required double plotTop,
    required double plotBottom,
    required double Function(double) yOf,
  }) {
    if (profile.isEmpty) return;
    ChipHistogramPainter.draw(
      canvas: canvas,
      profile: profile,
      close: close,
      paneLeft: paneLeft,
      plotTop: plotTop,
      plotBottom: plotBottom,
      priceMin: priceRange.min,
      priceMax: priceRange.max,
      yOfPrice: yOf,
      paneWidth: math.max(24.0, paneWidth),
      bins: chipConfig.histogramBins,
      stretchLevel: chipConfig.stretchLevel,
    );
  }

  /// 博弈K线本体：开高低收四个价各自是「该价位下方筹码占比」0～1，按 K 线画法画。
  /// 纵轴 0 = 价位下方没有筹码，1 = 筹码全在下方（书里 CYQK 的 0～100 换算成 0～1）。
  void _paintChenhaoCyqkBar(
    Canvas canvas,
    double w,
    double innerTop,
    double innerH,
    double slotW,
    ChenhaoSeries series,
  ) {
    final opens = series.column(bars, ChenhaoField.cyqkOpen);
    final highs = series.column(bars, ChenhaoField.cyqkHigh);
    final lows = series.column(bars, ChenhaoField.cyqkLow);
    final closes = series.column(bars, ChenhaoField.cyqkClose);
    final maxX = segAsOf ?? bars.last.idx;
    final refPaint = Paint()
      ..color = AppPalette.rgb(0x6694A3B8)
      ..strokeWidth = 1
      ..style = PaintingStyle.stroke;
    // 三条横坐标参考线：20 / 50 / 80（博弈K线标准口径，纵轴是 0~100 折算成 0~1）。
    for (final ref in const [0.2, 0.5, 0.8]) {
      final y = innerTop + (1 - ref) * innerH;
      _drawDashedLine(
        canvas,
        Offset(KlineViewport.padL, y),
        Offset(w - KlineViewport.padR, y),
        refPaint,
      );
    }
    final bodyW = math.max(1.0, math.min(6.0, slotW * 0.7));
    const upColor = Color(0xFFDC2626);
    const downColor = Color(0xFF16A34A);
    double subY(double v) => innerTop + (1 - v.clamp(0.0, 1.0)) * innerH;
    final nMin = math.min(math.min(opens.length, highs.length),
        math.min(lows.length, closes.length));
    for (var i = 0; i < bars.length && i < nMin; i++) {
      final x = bars[i].idx;
      if (x > maxX) continue;
      if (x < viewport.viewXMin - 1 || x > viewport.viewXMax + 1) continue;
      final o = opens[i];
      final h = highs[i];
      final l = lows[i];
      final c = closes[i];
      if (o == null || h == null || l == null || c == null) continue;
      final up = c >= o;
      final paint = Paint()
        ..color = up ? upColor : downColor
        ..strokeWidth = 1
        ..style = PaintingStyle.stroke;
      final cx = _barCenterX(x, w, slotW);
      canvas.drawLine(Offset(cx, subY(h)), Offset(cx, subY(l)), paint);
      final top = subY(math.max(o, c));
      final bot = math.max(subY(math.min(o, c)), top + 1);
      final rect = Rect.fromLTRB(cx - bodyW / 2, top, cx + bodyW / 2, bot);
      canvas.drawRect(
        rect,
        up ? (Paint()..color = upColor..style = PaintingStyle.fill) : paint,
      );
    }
  }

  void _paintChenhaoLines(
    Canvas canvas,
    double w,
    double innerTop,
    double innerH,
    double slotW,
    ChenhaoSeries series, {
    required List<ChenhaoField> fields,
    required List<Color> colors,
    double? fixedMin,
    double? fixedMax,
    List<double> refs = const [],
    bool zeroLine = false,
    bool stems = false,
    /// 状态色带（形态 / 密区稀区）：面板底部一条窄带，按每根的值着色。
    /// 取值与十字信息同一份（[ChenhaoSeries]），不另算一套。
    ChenhaoField? bandField,
    Color Function(double v)? bandColor,
    double bandHeight = 6,
  }) {
    final columns = [for (final f in fields) series.column(bars, f)];
    final maxX = segAsOf ?? bars.last.idx;
    double? lo = fixedMin;
    double? hi = fixedMax;
    if (lo == null || hi == null) {
      var minV = double.infinity;
      var maxV = double.negativeInfinity;
      for (final col in columns) {
        for (var i = 0; i < bars.length && i < col.length; i++) {
          if (bars[i].idx > maxX) continue;
          final v = col[i];
          if (v == null || !v.isFinite) continue;
          if (v < minV) minV = v;
          if (v > maxV) maxV = v;
        }
      }
      if (minV == double.infinity) return;
      if (zeroLine) {
        if (minV > 0) minV = 0;
        if (maxV < 0) maxV = 0;
      }
      final pad = (maxV - minV).abs() < 1e-9 ? 1.0 : (maxV - minV) * 0.08;
      lo = minV - pad;
      hi = maxV + pad;
    }
    final span = (hi! - lo!).abs() < 1e-12 ? 1.0 : (hi - lo);
    double subY(double v) {
      final c = v.clamp(lo!, hi!);
      return innerTop + (hi - c) / span * innerH;
    }

    final refPaint = Paint()
      ..color = AppPalette.rgb(0x6694A3B8)
      ..strokeWidth = 1
      ..style = PaintingStyle.stroke;
    final marks = <double>[...refs, if (zeroLine) 0];
    for (final ref in marks) {
      if (ref < lo || ref > hi) continue;
      final y = subY(ref);
      _drawDashedLine(
        canvas,
        Offset(KlineViewport.padL, y),
        Offset(w - KlineViewport.padR, y),
        refPaint,
      );
    }
    for (var si = 0; si < columns.length; si++) {
      final col = columns[si];
      final paint = Paint()
        ..color = colors[si]
        ..strokeWidth = stems ? 2.2 : 1.3
        ..style = PaintingStyle.stroke
        ..strokeCap = StrokeCap.round;
      Offset? prev;
      for (var i = 0; i < bars.length && i < col.length; i++) {
        final x = bars[i].idx;
        if (x > maxX) {
          prev = null;
          continue;
        }
        if (x < viewport.viewXMin - 1 || x > viewport.viewXMax + 1) {
          prev = null;
          continue;
        }
        final v = col[i];
        if (v == null || !v.isFinite) {
          prev = null;
          continue;
        }
        final cx = _barCenterX(x, w, slotW);
        final pt = Offset(cx, subY(v));
        if (stems) {
          if (v.abs() < 1e-9) {
            prev = null;
            continue;
          }
          canvas.drawLine(Offset(cx, subY(0)), pt, paint);
          continue;
        }
        if (prev != null) canvas.drawLine(prev, pt, paint);
        prev = pt;
      }
    }
    // 状态色带画在线条之后、面板底部：线不遮带，带不挡线。
    if (bandField != null && bandColor != null && innerH > 10) {
      final bandCol = series.column(bars, bandField);
      final h = math.min(bandHeight, innerH * 0.25);
      final top = innerTop + innerH - h;
      final half = math.max(1.0, slotW) / 2;
      for (var i = 0; i < bars.length && i < bandCol.length; i++) {
        final x = bars[i].idx;
        if (x > maxX) continue;
        if (x < viewport.viewXMin - 1 || x > viewport.viewXMax + 1) continue;
        final v = bandCol[i];
        if (v == null || !v.isFinite) continue;
        final cx = _barCenterX(x, w, slotW);
        canvas.drawRect(
          Rect.fromLTWH(cx - half, top, half * 2, h),
          Paint()
            ..color = bandColor(v)
            ..style = PaintingStyle.fill,
        );
      }
    }
  }

  /// 副图 Kn RSI：0–100 折线 + 30/70 参考线。
  void _drawRsiSubChart(
    Canvas canvas,
    double w,
    double innerTop,
    double innerH,
    double barW,
    double slotW,
    int displayKn,
  ) {
    if (bars.isEmpty) return;
    final asOf = segAsOf;
    final List<double?> rsi = mathFreezeStore?.rsi(displayKn) ??
        computeRsiForLevel(
          displayKn: displayKn,
          bars: bars,
          levels: asOf != null
              ? (zsAsOfBundle?.levels ?? const <LevelBundle>[])
              : levels,
          period: mathIndicatorConfig.rsiPeriod,
          asOf: asOf,
        );
    const minV = 0.0;
    const maxV = 100.0;
    final span = maxV - minV;
    double subY(double v) => innerTop + (maxV - v) / span * innerH;
    final refPaint = Paint()
      ..color = AppPalette.rgb(0x6694A3B8)
      ..strokeWidth = 1
      ..style = PaintingStyle.stroke;
    for (final ref in [30.0, 70.0]) {
      final y = subY(ref);
      _drawDashedLine(
        canvas,
        Offset(KlineViewport.padL, y),
        Offset(w - KlineViewport.padR, y),
        refPaint,
      );
    }
    final linePaint = Paint()
      ..color = ChartLevelLineStyle.colorForDisplayKn(displayKn)
      ..strokeWidth = 1.5
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round;
    final maxX = asOf ?? bars.last.idx;
    final nRsi = math.min(bars.length, rsi.length);
    Offset? prev;
    for (var i = 0; i < nRsi; i++) {
      final x = bars[i].idx;
      if (x > maxX) {
        prev = null;
        continue;
      }
      if (x < viewport.viewXMin - 1 || x > viewport.viewXMax + 1) {
        prev = null;
        continue;
      }
      final v = rsi[i];
      if (v == null) {
        prev = null;
        continue;
      }
      final pt = Offset(_barCenterX(x, w, slotW), subY(v));
      if (prev != null) canvas.drawLine(prev, pt, linePaint);
      prev = pt;
    }
  }

  /// 副图 Kn KDJ：K/D/J 三线。
  void _drawKdjSubChart(
    Canvas canvas,
    double w,
    double innerTop,
    double innerH,
    double barW,
    double slotW,
    int displayKn,
  ) {
    if (bars.isEmpty) return;
    final asOf = segAsOf;
    final KdjK0Series kdj = mathFreezeStore?.kdj(displayKn) ??
        computeKdjForLevel(
          displayKn: displayKn,
          bars: bars,
          levels: asOf != null
              ? (zsAsOfBundle?.levels ?? const <LevelBundle>[])
              : levels,
          period: mathIndicatorConfig.kdjPeriod,
          asOf: asOf,
        );
    const minV = 0.0;
    const maxV = 100.0;
    final span = maxV - minV;
    double subY(double v) => innerTop + (maxV - v) / span * innerH;
    final maxX = asOf ?? bars.last.idx;
    final paints = <Paint>[
      Paint()
        ..color = IndicatorLinePalette.kdjK
        ..strokeWidth = 1.2
        ..style = PaintingStyle.stroke
        ..strokeCap = StrokeCap.round,
      Paint()
        ..color = IndicatorLinePalette.kdjD
        ..strokeWidth = 1.2
        ..style = PaintingStyle.stroke
        ..strokeCap = StrokeCap.round,
      Paint()
        ..color = IndicatorLinePalette.kdjJ
        ..strokeWidth = 1.2
        ..style = PaintingStyle.stroke
        ..strokeCap = StrokeCap.round,
    ];
    final series = [kdj.k, kdj.d, kdj.j];
    for (var si = 0; si < series.length; si++) {
      final s = series[si];
      final nKdj = math.min(bars.length, s.length);
      Offset? prev;
      for (var i = 0; i < nKdj; i++) {
        final x = bars[i].idx;
        if (x > maxX) {
          prev = null;
          continue;
        }
        if (x < viewport.viewXMin - 1 || x > viewport.viewXMax + 1) {
          prev = null;
          continue;
        }
        final v = s[i];
        if (v == null) {
          prev = null;
          continue;
        }
        final pt = Offset(_barCenterX(x, w, slotW), subY(v.clamp(minV, maxV)));
        if (prev != null) canvas.drawLine(prev, pt, paints[si]);
        prev = pt;
      }
    }
  }

  /// 升组暖色（同父级 roundRef 共用一色：0-0/0-1/0-2…）
  /// 节奏点取色（升暖降冷，同父级 roundRef 共用一色）：与图例同源。
  Color _rhythmColorFor(StepRhythmLinePoint p) =>
      IndicatorLinePalette.rhythm(p);

  /// 主图 Kn步进节奏：value=节奏投影价，挂价轴；Δx==1 点线续连；名在左侧；同父级同色；升暖降冷。
  void _drawStepRhythmMain(
    Canvas canvas,
    double w,
    double plotTop,
    double plotH,
    double slotW,
    int displayKn,
  ) {
    final hist = stepRhythmHistoryByKn[displayKn] ?? const [];
    if (hist.isEmpty || bars.isEmpty) return;
    final asOf = segAsOf ?? bars.last.idx;
    final visible = hist.where((e) => e.x <= asOf).toList();
    if (visible.isEmpty) return;

    // 按 key 分组（不同 label/组不混连）
    final byKey = <String, List<StepRhythmLinePoint>>{};
    for (final p in visible) {
      byKey.putIfAbsent(p.key, () => []).add(p);
    }
    final tp = TextPainter(
      textAlign: TextAlign.right,
      textDirection: TextDirection.ltr,
    );
    for (final entry in byKey.entries) {
      final pts = entry.value..sort((a, b) => a.x.compareTo(b.x));
      if (pts.isEmpty) continue;
      final color = _rhythmColorFor(pts.first);
      final linePaint = Paint()
        ..color = color.withValues(alpha: 0.85)
        ..strokeWidth = 1.2
        ..style = PaintingStyle.stroke
        ..strokeCap = StrokeCap.round;
      final dotPaint = Paint()
        ..color = color
        ..style = PaintingStyle.fill;

      StepRhythmLinePoint? prevP;
      Offset? prevPt;
      Offset? labelAnchor; // 左侧标名：取视口内最左点
      for (final p in pts) {
        if (p.x < viewport.viewXMin - 1 || p.x > viewport.viewXMax + 1) {
          prevP = null;
          prevPt = null;
          continue;
        }
        // value 已是节奏投影价（挂分型锚点价附近），直接映射主图价轴
        final pt = Offset(
          _barCenterX(p.x, w, slotW),
          priceRange.yOf(p.value, plotTop, plotH),
        );
        // 仅相邻 K0（Δx==1）点线续连；中间无值则断开（不自动跨缺口）
        if (prevP != null && prevPt != null && p.x - prevP.x == 1) {
          _drawDashedLine(canvas, prevPt, pt, linePaint);
        }
        // K0 颗粒度打点（对准柱心）
        canvas.drawCircle(pt, 2.2, dotPaint);
        labelAnchor ??= pt;
        prevP = p;
        prevPt = pt;
      }
      // 名称显示在左侧（相对该系列视口内最左点）
      if (labelAnchor != null) {
        tp.text = TextSpan(
          text: pts.first.label,
          style: TextStyle(
            color: color,
            fontSize: 9,
            fontWeight: FontWeight.w600,
          ),
        );
        tp.layout();
        final lx = (labelAnchor.dx - tp.width - 4).clamp(2.0, w - tp.width);
        tp.paint(canvas, Offset(lx, labelAnchor.dy - tp.height / 2));
      }
    }
  }

  /// 取某层一买：只扫会话历史（对齐分型判断；禁止 asOf/末态覆盖消点）。
  List<Buy1Frame> _buy1FramesForKn(int kn) =>
      buy1HistoryForKn(buy1HistoryByKn, kn);

  /// 取某层一卖：同上。
  List<Sell1Frame> _sell1FramesForKn(int kn) =>
      sell1HistoryForKn(sell1HistoryByKn, kn);

  List<Buy2Frame> _buy2FramesForKn(int kn) =>
      buy2HistoryForKn(buy2HistoryByKn, kn);

  List<Sell2Frame> _sell2FramesForKn(int kn) =>
      sell2HistoryForKn(sell2HistoryByKn, kn);

  List<BuyNFrame> _buyNFramesForKn(int kn, int cls) =>
      buyNHistoryForKn(buyNHistoryByKn, kn).where((e) => e.cls == cls).toList();

  List<SellNFrame> _sellNFramesForKn(int kn, int cls) =>
      sellNHistoryForKn(sellNHistoryByKn, kn)
          .where((e) => e.cls == cls)
          .toList();

  bool _bsMarkIsWrong({
    required int kn,
    required String side,
    required int cls,
    required int segIdx,
    required String label,
  }) {
    if (!overlayBsVerdictWrong) return false;
    final asOf = segAsOf ?? (bars.isEmpty ? -1 : bars.last.idx);
    final v = verdictAtAsOf(
      bsVerdictHistoryForKn(bsVerdictHistoryByKn, kn),
      level: kn,
      side: side,
      cls: cls,
      segIdx: segIdx,
      label: label,
      asOf: asOf,
    );
    return v != null && v.isWrong;
  }

  void _paintWrongX(Canvas canvas, double cx, double y, double r) {
    final p = Paint()
      ..color = AppPalette.rgb(0xFFE53935)
      ..strokeWidth = math.max(1.6, r * 0.42)
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round;
    final d = r * 0.95;
    canvas.drawLine(Offset(cx - d, y - d), Offset(cx + d, y + d), p);
    canvas.drawLine(Offset(cx + d, y - d), Offset(cx - d, y + d), p);
  }

  /// 副图 Kn一类BS：扫会话历史；S 在上(+1)、B 在下(-1)；暖B冷S。
  /// 踩坑：只画「首次发现 x」不够——同动态 Kn 延伸步必须已在 history 里有本步 x。
  /// 注意：cx 不加 dx — BS标记必须与主图 K0 / 十字线严格对齐。
  void _drawKnClass1BsSubChart(
    Canvas canvas,
    double w,
    double innerTop,
    double innerH,
    double barW,
    double slotW,
    int kn,
  ) {
    const minV = -1.0;
    const maxV = 1.0;
    final span = maxV - minV;
    double subY(double v) => innerTop + (maxV - v) / span * innerH;
    // S 上方 / B 下方
    final ySell = subY(1.0);
    final yBuy = subY(-1.0);
    final buyColor = ChartLevelLineStyle.forBSP(1, true);
    final sellColor = ChartLevelLineStyle.forBSP(1, false);
    final maxX = segAsOf ?? (bars.isEmpty ? -1 : bars.last.idx);
    final buyFrames = _buy1FramesForKn(kn);
    final sellFrames = _sell1FramesForKn(kn);
    final tp = TextPainter(
      textAlign: TextAlign.center,
      textDirection: TextDirection.ltr,
    );

    void paintMark({
      required int x,
      required String label,
      required double yMark,
      required Color color,
      required bool labelBelow,
      bool wrong = false,
    }) {
      if (x < 0
       || x > maxX) return;
      if (x < viewport.viewXMin - 1 || x > viewport.viewXMax + 1) return;
      final cx = _barCenterX(x, w, slotW);
      final r = math.max(2.5, barW * 0.28);
      canvas.drawCircle(Offset(cx, yMark), r, Paint()..color = color);
      if (wrong) _paintWrongX(canvas, cx, yMark, r);
      tp.text = TextSpan(
        text: label,
        style: TextStyle(
          color: color,
          fontSize: math.max(8.0, barW * 0.55),
          fontWeight: FontWeight.w600,
        ),
      );
      tp.layout();
      final ty = labelBelow ? yMark + r + 1 : yMark - r - 1 - tp.height;
      tp.paint(canvas, Offset(cx - tp.width / 2, ty));
    }

    for (final p in buyFrames) {
      paintMark(
        x: p.x,
        label: p.label,
        yMark: yBuy,
        color: buyColor,
        labelBelow: false,
        wrong: _bsMarkIsWrong(
          kn: kn,
          side: 'B',
          cls: 1,
          segIdx: p.segIdx,
          label: p.label,
        ),
      );
    }
    for (final p in sellFrames) {
      paintMark(
        x: p.x,
        label: p.label,
        yMark: ySell,
        color: sellColor,
        labelBelow: true,
        wrong: _bsMarkIsWrong(
          kn: kn,
          side: 'S',
          cls: 1,
          segIdx: p.segIdx,
          label: p.label,
        ),
      );
    }
  }

  /// 副图 Kn二类BS：S上B下；二类暖/冷色阶。
  void _drawKnClass2BsSubChart(
    Canvas canvas,
    double w,
    double innerTop,
    double innerH,
    double barW,
    double slotW,
    int kn,
  ) {
    const minV = -1.0;
    const maxV = 1.0;
    final span = maxV - minV;
    double subY(double v) => innerTop + (maxV - v) / span * innerH;
    final ySell = subY(1.0);
    final yBuy = subY(-1.0);
    final buyColor = ChartLevelLineStyle.forBSP(2, true);
    final sellColor = ChartLevelLineStyle.forBSP(2, false);
    final maxX = segAsOf ?? (bars.isEmpty ? -1 : bars.last.idx);
    final buyFrames = _buy2FramesForKn(kn);
    final sellFrames = _sell2FramesForKn(kn);
    final tp = TextPainter(
      textAlign: TextAlign.center,
      textDirection: TextDirection.ltr,
    );

    void paintMark({
      required int x,
      required String label,
      required double yMark,
      required Color color,
      required bool labelBelow,
      bool wrong = false,
    }) {
      if (x < 0 || x > maxX) return;
      if (x < viewport.viewXMin - 1 || x > viewport.viewXMax + 1) return;
      final cx = _barCenterX(x, w, slotW);
      final r = math.max(2.5, barW * 0.28);
      canvas.drawCircle(Offset(cx, yMark), r, Paint()..color = color);
      if (wrong) _paintWrongX(canvas, cx, yMark, r);
      tp.text = TextSpan(
        text: label,
        style: TextStyle(
          color: color,
          fontSize: math.max(8.0, barW * 0.55),
          fontWeight: FontWeight.w600,
        ),
      );
      tp.layout();
      final ty = labelBelow ? yMark + r + 1 : yMark - r - 1 - tp.height;
      tp.paint(canvas, Offset(cx - tp.width / 2, ty));
    }

    for (final p in buyFrames) {
      paintMark(
        x: p.x,
        label: p.label,
        yMark: yBuy,
        color: buyColor,
        labelBelow: false,
        wrong: _bsMarkIsWrong(
          kn: kn,
          side: 'B',
          cls: 2,
          segIdx: p.segIdx,
          label: p.label,
        ),
      );
    }
    for (final p in sellFrames) {
      paintMark(
        x: p.x,
        label: p.label,
        yMark: ySell,
        color: sellColor,
        labelBelow: true,
        wrong: _bsMarkIsWrong(
          kn: kn,
          side: 'S',
          cls: 2,
          segIdx: p.segIdx,
          label: p.label,
        ),
      );
    }
  }

  /// 副图 Kn N类BS（cls≥3）：同框按序标；S上B下；冷暖分族。
  void _drawKnClassNBsSubChart(
    Canvas canvas,
    double w,
    double innerTop,
    double innerH,
    double barW,
    double slotW,
    int kn,
    int cls,
  ) {
    const minV = -1.0;
    const maxV = 1.0;
    final span = maxV - minV;
    double subY(double v) => innerTop + (maxV - v) / span * innerH;
    final ySell = subY(1.0);
    final yBuy = subY(-1.0);
    final buyColor = ChartLevelLineStyle.forBSP(cls, true);
    final sellColor = ChartLevelLineStyle.forBSP(cls, false);
    final maxX = segAsOf ?? (bars.isEmpty ? -1 : bars.last.idx);
    final buyFrames = _buyNFramesForKn(kn, cls);
    final sellFrames = _sellNFramesForKn(kn, cls);
    final tp = TextPainter(
      textAlign: TextAlign.center,
      textDirection: TextDirection.ltr,
    );

    void paintMark({
      required int x,
      required String label,
      required double yMark,
      required Color color,
      required bool labelBelow,
      bool wrong = false,
    }) {
      if (x < 0 || x > maxX) return;
      if (x < viewport.viewXMin - 1 || x > viewport.viewXMax + 1) return;
      final cx = _barCenterX(x, w, slotW);
      final r = math.max(2.5, barW * 0.28);
      canvas.drawCircle(Offset(cx, yMark), r, Paint()..color = color);
      if (wrong) _paintWrongX(canvas, cx, yMark, r);
      tp.text = TextSpan(
        text: label,
        style: TextStyle(
          color: color,
          fontSize: math.max(8.0, barW * 0.55),
          fontWeight: FontWeight.w600,
        ),
      );
      tp.layout();
      final ty = labelBelow ? yMark + r + 1 : yMark - r - 1 - tp.height;
      tp.paint(canvas, Offset(cx - tp.width / 2, ty));
    }

    for (final p in buyFrames) {
      paintMark(
        x: p.x,
        label: p.label,
        yMark: yBuy,
        color: buyColor,
        labelBelow: false,
        wrong: _bsMarkIsWrong(
          kn: kn,
          side: 'B',
          cls: cls,
          segIdx: p.segIdx,
          label: p.label,
        ),
      );
    }
    for (final p in sellFrames) {
      paintMark(
        x: p.x,
        label: p.label,
        yMark: ySell,
        color: sellColor,
        labelBelow: true,
        wrong: _bsMarkIsWrong(
          kn: kn,
          side: 'S',
          cls: cls,
          segIdx: p.segIdx,
          label: p.label,
        ),
      );
    }
  }

  /// 副图成交量：K0=原生；Kn=下层增量在本层单元上动态累加（共享极点归已确认段）。
  /// Kn>0 时用 allBuyVolSeries 做红绿叠柱：下绿（卖出）上红（买入）。
  void _drawVolume(
    Canvas canvas,
    double w,
    double innerTop,
    double innerBottom,
    double innerH,
    double barW,
    double slotW, {
    required int kn,
    required Map<int, List<double>> allVolSeries,
    Map<int, List<double>>? allBuyVolSeries,
    List<Buy1Frame>? buy1Frames,
    List<Sell1Frame>? sell1Frames,
  }) {
    if (bars.isEmpty) return;
    final series = allVolSeries[kn];
    if (series == null || series.isEmpty) return;
    var maxV = 1.0;
    for (final v in series) {
      if (v > maxV) maxV = v;
    }
    // 多层叠画时用层色；K0 仍涨红跌绿半透明
    final levelTint = kn <= 0
        ? null
        : ChartLevelLineStyle.forZS(kn).color.withValues(alpha: 0.55);
    // tick 周期：所有层都按 K0 分笔方向着色（B 红 / S 绿 / 无 BS 灰），不再看涨跌
    final tickColored = period == 'tick';
    // Kn>0 买入量系列，用于红绿叠柱
    final List<double>? buySeries;
    if (kn > 0 && allBuyVolSeries != null) {
      buySeries = allBuyVolSeries[kn];
    } else {
      buySeries = null;
    }
    final hasStacked = buySeries != null && buySeries.isNotEmpty;
    // Kn>0 B/S 着色：用该层 buy1HistoryByKn / sell1HistoryByKn 历史打点
    final asOf = segAsOf;
    final maxX = asOf ?? bars.last.idx;
    final Set<int> buyIdxs;
    final Set<int> sellIdxs;
    final b1 = buy1Frames;
    final s1 = sell1Frames;
    final hasBsColored = kn > 0 && b1 != null && s1 != null;
    if (hasBsColored) {
      buyIdxs = b1.where((f) => f.x <= maxX).map((f) => f.x).toSet();
      sellIdxs = s1.where((f) => f.x <= maxX).map((f) => f.x).toSet();
    } else {
      buyIdxs = const <int>{};
      sellIdxs = const <int>{};
    }
    final nVol = math.min(bars.length, series.length);
    for (var i = 0; i < nVol; i++) {
      final idx = bars[i].idx;
      // 十字线激活时，按当步截断：右侧(idx>asOf)的成交量不绘制
      if (asOf != null && idx > asOf) continue;
      if (idx < viewport.viewXMin - 1 || idx > viewport.viewXMax + 1) continue;
      final vol = series[i];
      if (vol <= 0) continue;
      final b = bars[i];
      final cx = _barCenterX(idx, w, slotW);
      final x = cx - barW / 2;
      final bh = vol / maxV * innerH;
      if (hasStacked) {
        // Kn>0 红绿叠柱：下绿（卖出）上红（买入）
        final buyVol =
            (i < buySeries!.length ? buySeries[i] : 0.0).clamp(0.0, vol);
        final sellVol = vol - buyVol;
        final buyH = buyVol / maxV * innerH;
        final sellH = sellVol / maxV * innerH;
        if (sellH > 0) {
          canvas.drawRect(
            Rect.fromLTWH(x, innerBottom - sellH, barW, sellH),
            Paint()..color = AppPalette.rgb(0x6626A69A),
          );
        }
        if (buyH > 0) {
          canvas.drawRect(
            Rect.fromLTWH(x, innerBottom - sellH - buyH, barW, buyH),
            Paint()..color = AppPalette.rgb(0x66E53935),
          );
        }
      } else {
        final Color color;
        // 颜色优先级：tickColored（B红/S绿/灰）> bsColored > levelTint > K0涨跌
        if (tickColored) {
          // tick 周期：所有层继承 K0 分笔方向色
          color = _tickSideColor(b);
        } else if (hasBsColored) {
          if (buyIdxs.contains(idx)) {
            color = AppPalette.rgb(0x66E53935);
          } else if (sellIdxs.contains(idx)) {
            color = AppPalette.rgb(0x6626A69A);
          } else {
            color = AppPalette.rgb(0x669CA3AF);
          }
        } else if (levelTint != null) {
          color = levelTint;
        } else {
          color = b.isUp
              ? AppPalette.rgb(0x66E53935)
              : AppPalette.rgb(0x6626A69A);
        }
        canvas.drawRect(
          Rect.fromLTWH(x, innerBottom - bh, barW, bh),
          Paint()..color = color,
        );
      }
    }
  }

  /// 逐笔方向色：优先 metrics.tick_side（""|"B"|"S"）；老数据兜底按 bins 推断。
  Color _tickSideColor(KlineBar b) {
    final side = b.metrics['tick_side'];
    if (side is String) {
      if (side == 'B') return AppPalette.rgb(0x66E53935);
      if (side == 'S') return AppPalette.rgb(0x6626A69A);
      return AppPalette.rgb(0x669CA3AF);
    }
    bool hasQty(List<dynamic>? v) {
      if (v == null) return false;
      for (final e in v) {
        if ((e as num).toDouble() > 0) return true;
      }
      return false;
    }

    final bins = b.metrics['chip_tick_bins'];
    if (bins is Map) {
      if (hasQty(bins['b'] as List<dynamic>?)) {
        return AppPalette.rgb(0x66E53935);
      }
      if (hasQty(bins['s'] as List<dynamic>?)) {
        return AppPalette.rgb(0x6626A69A);
      }
    }
    return AppPalette.rgb(0x669CA3AF);
  }

  /// 单层 Kn 分型确认（自定义色：底分型红 / 顶分型蓝；形状按 Kn）。
  void _drawKnFractalConfirmSubChart(
    Canvas canvas,
    double w,
    double innerTop,
    double innerH,
    double barW,
    double slotW,
    int labelKn, {
    int stackRank = 0,
    int stackCount = 1,
  }) {
    const minV = -1.0;
    const maxV = 1.0;
    final span = maxV - minV;
    double subY(double v) => innerTop + (maxV - v) / span * innerH;
    final y0 = subY(0);
    final shape = confirmMarkerShapeForKn(labelKn);
    final level = labelKn;
    final dx = confirmStackOffsetX(
      rank: stackRank,
      count: stackCount,
      barW: barW,
    );

    // 十字线激活时按当步截断：右侧(x>asOf)确认点不画，与成交量/分型判断同构
    final asOf = segAsOf;
    void paintPoint(int x, int value) {
      if (asOf != null && x > asOf) return;
      if (x < viewport.viewXMin - 1 || x > viewport.viewXMax + 1) return;
      if (value == 0) return;
      final cx = _barCenterX(x, w, slotW) + dx;
      final yp = subY(value.toDouble());
      paintFractalConfirmMarker(
        canvas,
        cx: cx,
        y0: y0,
        yp: yp,
        value: value,
        shape: shape,
        barW: barW,
        withOutline: stackCount > 1,
      );
    }

    // 方案B：labelKn==0（K0分型确认）只画 k0ConfirmSignals
    if (labelKn == 0) {
      for (final s in k0ConfirmSignals) {
        paintPoint(s.x, s.value);
      }
      return;
    }
    LevelBundle? bundle;
    for (final b in levels) {
      if (b.level == level) {
        bundle = b;
        break;
      }
    }
    if (bundle != null) {
      for (final c in bundle.confirms) {
        if ((c.fx == 'TOP' || c.fx == 'BOTTOM') && c.value != 0) {
          paintPoint(c.x, c.value);
        }
      }
    }
  }

  /// 副图 Kn 分型判断（自定义色同确认：底红顶蓝；半透明空心；扫会话历史）。
  void _drawKnFractalJudgmentSubChart(
    Canvas canvas,
    double w,
    double innerTop,
    double innerH,
    double barW,
    double slotW,
    int labelKn, {
    int stackRank = 0,
    int stackCount = 1,
  }) {
    // 方案B：分型判断 kn≥0
    if (bars.isEmpty || labelKn < 0) return;
    const minV = -1.0;
    const maxV = 1.0;
    final span = maxV - minV;
    double subY(double v) => innerTop + (maxV - v) / span * innerH;
    final y0 = subY(0);
    final shape = confirmMarkerShapeForKn(labelKn);
    final dx = confirmStackOffsetX(
      rank: stackRank,
      count: stackCount,
      barW: barW,
    );

    final history = judgmentHistoryByKn[labelKn] ?? const <FractalJudgmentEvent>[];
    final maxX = segAsOf ?? bars.last.idx;
    // 直接扫事件列表：每个曾经出现过的点都画，不经 Map-by-x 折叠成「只剩末点」
    for (final e in history) {
      if (e.x < 0 || e.x > maxX) continue;
      final value = fxToSigned(e.fx);
      if (value == 0) continue;
      if (e.x < viewport.viewXMin - 1 || e.x > viewport.viewXMax + 1) continue;
      final cx = _barCenterX(e.x, w, slotW) + dx;
      final yp = subY(value.toDouble());
      paintFractalConfirmMarker(
        canvas,
        cx: cx,
        y0: y0,
        yp: yp,
        value: value,
        shape: shape,
        barW: barW,
        withOutline: stackCount > 1,
        fillAlpha: 0.45,
        hollow: true,
      );
    }
  }

  /// Kn中枢判断/确认副图（与分型同标记；确认实心、判断空心；升红降绿同色）。
  void _drawKnZsSignalSubChart(
    Canvas canvas,
    double w,
    double innerTop,
    double innerH,
    double barW,
    double slotW,
    int kn, {
    required Map<int, List<ZsSignalEvent>> historyByKn,
    required bool hollow,
    int stackRank = 0,
    int stackCount = 1,
  }) {
    if (bars.isEmpty) return;
    const minV = -1.0;
    const maxV = 1.0;
    final span = maxV - minV;
    double subY(double v) => innerTop + (maxV - v) / span * innerH;
    final y0 = subY(0);
    final shape = confirmMarkerShapeForKn(kn);
    final dx = confirmStackOffsetX(
      rank: stackRank,
      count: stackCount,
      barW: barW,
    );
    final history = historyByKn[kn] ?? const <ZsSignalEvent>[];
    final maxX = segAsOf ?? bars.last.idx;
    for (final e in history) {
      if (e.x < 0 || e.x > maxX) continue;
      if (e.value == 0) continue;
      if (e.x < viewport.viewXMin - 1 || e.x > viewport.viewXMax + 1) continue;
      final cx = _barCenterX(e.x, w, slotW) + dx;
      final yp = subY(e.value.toDouble());
      paintFractalConfirmMarker(
        canvas,
        cx: cx,
        y0: y0,
        yp: yp,
        value: e.value,
        shape: shape,
        barW: barW,
        withOutline: stackCount > 1,
        fillAlpha: hollow ? 0.45 : 1.0,
        hollow: hollow,
        colorOverride: ZsSignalColors.of(e.value),
      );
    }
  }

  /// 由确认列表生成逐 K 极点距（确认当步起算；不含极点 K；对齐 Rust enrich）。
  List<int> _peakDistSeries(int barCount, List<LevelConfirm> confirms) {
    final out = List<int>.filled(barCount, 0);
    if (barCount <= 0) return out;
    var ptr = 0;
    int? extreme;
    for (var i = 0; i < barCount; i++) {
      while (ptr < confirms.length && confirms[ptr].x <= i) {
        final c = confirms[ptr];
        if ((c.fx == 'TOP' || c.fx == 'BOTTOM') && c.poleX >= 0) {
          extreme = c.poleX;
        }
        ptr++;
      }
      out[i] = extreme == null ? 0 : i - extreme;
    }
    return out;
  }

  /// 单层 Kn 分型极点距：不同 Kn 换线型/粗细，叠画可辨。
  void _drawKnFractalPeakDistSubChart(
    Canvas canvas,
    double w,
    double innerTop,
    double innerH,
    double barW,
    double slotW,
    int labelKn,
  ) {
    if (bars.isEmpty) return;
    final n = bars.length;
    final level = labelKn;

    List<int> series;
    Color color;
    LevelBundle? bundle;
    for (final b in levels) {
      if (b.level == level) {
        bundle = b;
        break;
      }
    }
    // 方案B：labelKn==0 只读 barFeatures；kn≥1 用 bundle.confirms
    if (labelKn == 0 && barFeatures.isNotEmpty) {
      series = List<int>.generate(
        n,
        (i) => i < barFeatures.length ? barFeatures[i].fractalPeakDist : 0,
      );
      color = AppPalette.rgb(0xFF38BDF8);
    } else if (bundle != null) {
      series = _peakDistSeries(n, bundle.confirms);
      color = ChartLevelLineStyle.forDisplayKn(level).color;
    } else {
      return;
    }

    var maxV = 1.0;
    for (final v in series) {
      if (v > maxV) maxV = v.toDouble();
    }
    final span = math.max(1.0, maxV);
    double subY(double v) => innerTop + (span - v) / span * innerH;

    final style = peakDistLineStyleForKn(labelKn);
    final linePaint = Paint()
      ..color = color
      ..strokeWidth = style.stroke
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round;

    // 十字线激活时按当步截断：右侧(idx>asOf)极点距折线不画，与主图/成交量同构
    final asOf = segAsOf;
    Offset? prev;
    for (var i = 0; i < series.length; i++) {
      final idx = bars[i].idx;
      if (asOf != null && idx > asOf) {
        prev = null;
        continue;
      }
      if (idx < viewport.viewXMin - 1 || idx > viewport.viewXMax + 1) {
        prev = null;
        continue;
      }
      final p = Offset(_barCenterX(idx, w, slotW), subY(series[i].toDouble()));
      if (prev != null) {
        if (style.dash.isEmpty) {
          canvas.drawLine(prev, p, linePaint);
        } else {
          _drawPatternLine(canvas, prev, p, linePaint, style.dash);
        }
      }
      prev = p;
    }
  }

  /// 单层 Kn 截断：只画 truncated 确认点（x=触发截断当步 K）。
  /// 自定义：向下截断=底分型截断→红；顶分型截断→蓝（与分型确认同色，另加橙描边）。
  void _drawKnTruncationSubChart(
    Canvas canvas,
    double w,
    double innerTop,
    double innerH,
    double barW,
    double slotW,
    int labelKn, {
    int stackRank = 0,
    int stackCount = 1,
  }) {
    const minV = -1.0;
    const maxV = 1.0;
    final span = maxV - minV;
    double subY(double v) => innerTop + (maxV - v) / span * innerH;
    final y0 = subY(0);
    final shape = confirmMarkerShapeForKn(labelKn);
    final level = labelKn;
    final dx = confirmStackOffsetX(
      rank: stackRank,
      count: stackCount,
      barW: barW,
    );

    // 十字线激活时按当步截断：右侧(x>asOf)截断点不画，与分型确认/成交量同构
    final asOf = segAsOf;
    void paintPoint(int x, int value) {
      if (asOf != null && x > asOf) return;
      if (x < viewport.viewXMin - 1 || x > viewport.viewXMax + 1) return;
      if (value == 0) return;
      final cx = _barCenterX(x, w, slotW) + dx;
      final yp = subY(value.toDouble());
      paintTruncationMarker(
        canvas,
        cx: cx,
        y0: y0,
        yp: yp,
        value: value,
        shape: shape,
        barW: barW,
      );
    }

    LevelBundle? bundle;
    for (final b in levels) {
      if (b.level == level) {
        bundle = b;
        break;
      }
    }
    // 方案B：labelKn==0 只画 k0ConfirmSignals；kn≥1 用 LevelBundle
    if (labelKn == 0) {
      for (final s in k0ConfirmSignals) {
        if (!s.truncated) continue;
        paintPoint(s.x, s.value);
      }
      return;
    }
    if (bundle != null) {
      for (final c in bundle.confirms) {
        if (!c.truncated) continue;
        if ((c.fx == 'TOP' || c.fx == 'BOTTOM') && c.value != 0) {
          paintPoint(c.x, c.value);
        }
      }
    }
  }

  /// 主图 Y 轴价签：始终在右侧，与筹码柱允许重叠。
  void _drawYLabels(
    Canvas canvas,
    double w,
    double plotTop,
    double plotH,
    PriceRange pr,
  ) {
    final style = TextStyle(color: AppPalette.textSecondary, fontSize: 9);
    for (var i = 0; i <= 4; i++) {
      final p = pr.max - pr.span * i / 4;
      final y = plotTop + plotH * i / 4;
      final tp = TextPainter(
        text: TextSpan(text: p.toStringAsFixed(2), style: style),
        textDirection: TextDirection.ltr,
      )..layout();
      tp.paint(canvas, Offset(w - tp.width - 3, y - tp.height / 2));
    }
  }

  void _drawXAxis(Canvas canvas, double w, double axisTop) {
    if (bars.isEmpty) return;

    final plotW = math.max(1.0, w - KlineViewport.padL - KlineViewport.padR);
    final span = math.max(viewport.xSpan, 1e-6);
    final axisBars = visible.isNotEmpty ? visible : bars;
    final i0 = viewport.viewXMin.floor().clamp(0, bars.length - 1);
    // 刻度间隔按首个完整标签估算，避免按缩写后的短标签排得过密。
    final sample = KlineAxisFormat.xAxisLabels(
      [bars[i0].timeText],
      period: period,
      bars: axisBars,
    ).first;
    final interval = KlineAxisFormat.xTickInterval(plotW, span, sample);

    final startX = ((viewport.viewXMin / interval).ceil() * interval).toInt();
    final endX = viewport.viewXMax.ceil().clamp(0, bars.length - 1);
    final tickIndices = <int>[];
    for (var xi = startX; xi <= endX; xi += interval) {
      if (xi < 0 || xi >= bars.length) continue;
      tickIndices.add(xi);
    }
    final tickLabels = KlineAxisFormat.xAxisLabels(
      [for (final xi in tickIndices) bars[xi].timeText],
      period: period,
      bars: axisBars,
    );
    final tickPaint = Paint()
      ..color = AppPalette.border
      ..strokeWidth = 1;
    final labelStyle = TextStyle(color: AppPalette.textSecondary, fontSize: 9);

    for (var ti = 0; ti < tickIndices.length; ti++) {
      final xi = tickIndices[ti];
      final cx = viewport.barCenterX(xi, w);
      canvas.drawLine(Offset(cx, axisTop), Offset(cx, axisTop + 4), tickPaint);

      final label = tickLabels[ti];
      final tp = TextPainter(
        text: TextSpan(text: label, style: labelStyle),
        textDirection: TextDirection.ltr,
      )..layout();

      final perBarPx = plotW / span;
      final dense = perBarPx * interval < tp.width + 6;
      if (dense) {
        canvas.save();
        canvas.translate(cx, axisTop + KlineViewport.xAxisH - 2);
        canvas.rotate(-0.65);
        tp.paint(canvas, Offset(-tp.width / 2, -tp.height));
        canvas.restore();
      } else {
        var lx = cx - tp.width / 2;
        lx = lx.clamp(KlineViewport.padL, w - KlineViewport.padR - tp.width).toDouble();
        tp.paint(canvas, Offset(lx, axisTop + 5));
      }
    }
  }

  /// 轮盘「向后移动」冻结起点：只画一根与十字线竖线同样式的竖线，
  /// 不带横线和价格标签；活动十字线照常在其之上绘制。
  void _drawCrosshairAnchor(
    Canvas canvas,
    Size size,
    double contentBottom,
    double plotTop,
  ) {
    final idx = crosshairAnchorBarIdx;
    if (idx == null || idx < 0) return;
    final safeRight = math.max(KlineViewport.padL, size.width - KlineViewport.padR);
    final x = viewport.barCenterX(idx, size.width);
    if (!x.isFinite || x < KlineViewport.padL || x > safeRight) return;
    final paint = Paint()
      ..color = AppPalette.textPrimary
      ..strokeWidth = 1.2;
    canvas.drawLine(Offset(x, plotTop), Offset(x, contentBottom), paint);
  }

  void _drawCrosshair(Canvas canvas, Size size, double contentBottom, double plotTop, PriceRange pr) {
    // 绘图区高度不足时避免 clamp 下界>上界
    final safeRight = math.max(KlineViewport.padL, size.width - KlineViewport.padR);
    final safeBottom = math.max(plotTop, contentBottom);
    final x = crosshairX!.clamp(KlineViewport.padL, safeRight).toDouble();
    final y = crosshairY!.clamp(plotTop, safeBottom).toDouble();
    final plotH = math.max(1.0, mainH - mainPlotTop - KlineViewport.padB);

    final paint = Paint()
      ..color = AppPalette.textPrimary
      ..strokeWidth = 1.2;

    canvas.drawLine(Offset(x, plotTop), Offset(x, contentBottom), paint);
    canvas.drawLine(
      Offset(KlineViewport.padL, y),
      Offset(size.width - KlineViewport.padR, y),
      paint,
    );

    final price = pr.priceFromY(y, plotTop, plotH);

    final labelBg = Paint()..color = AppPalette.overlayBg;
    final labelBorder = Paint()
      ..color = AppPalette.textPrimary
      ..style = PaintingStyle.stroke;
    final tp = TextPainter(
      text: TextSpan(
        text: price.toStringAsFixed(2),
        style: TextStyle(
          color: AppPalette.textPrimary,
          fontSize: 11,
          fontWeight: FontWeight.bold,
        ),
      ),
      textDirection: TextDirection.ltr,
    )..layout();
    final lw = tp.width + 12;
    final lh = tp.height + 8;
    final ly = y - lh / 2;
    // 十字价格标签始终在右侧，与筹码柱允许重叠（筹码层在下、十字层在上）。
    final lx = size.width - lw - 3;
    canvas.drawRect(Rect.fromLTWH(lx, ly, lw, lh), labelBg);
    canvas.drawRect(Rect.fromLTWH(lx, ly, lw, lh), labelBorder);
    tp.paint(canvas, Offset(lx + 6, ly + 4));

    // tooltip 改由 Flutter 覆盖层绘制（表格对齐 + 可滚动半透明）
  }

  /// 通用 pattern 虚线（pattern=[画,空,画,空,…] 像素）。
  void _drawPatternLine(
    Canvas canvas,
    Offset a,
    Offset b,
    Paint paint,
    List<double> pattern,
  ) {
    if (pattern.isEmpty) {
      canvas.drawLine(a, b, paint);
      return;
    }
    final total = (b - a).distance;
    if (total <= 0 || !total.isFinite) return;
    final dir = (b - a) / total;
    var dist = 0.0;
    var patIdx = 0;
    // 硬上限：防止异常坐标导致虚线循环卡死 UI
    final maxIter = (total / 0.5).ceil().clamp(1, 100000) + pattern.length;
    var iter = 0;
    while (dist < total && iter < maxIter) {
      iter++;
      final segLen = pattern[patIdx % pattern.length];
      // segLen<=0 会死循环卡死 UI（白屏），强制前进
      final step = segLen > 0 ? segLen : 1.0;
      final next = math.min(dist + step, total);
      if (patIdx % 2 == 0 && segLen > 0) {
        canvas.drawLine(a + dir * dist, a + dir * next, paint);
      }
      dist = next;
      patIdx++;
    }
  }

  void _drawDashedLine(Canvas canvas, Offset a, Offset b, Paint paint) {
    _drawPatternLine(canvas, a, b, paint, const [4, 4]);
  }

  /// 虚线矩形描边（构建中合并框用）：四边各画一段 pattern 虚线。
  void _strokeDashedRect(
    Canvas canvas,
    Rect rect,
    Paint paint,
    List<double> pattern,
  ) {
    _drawPatternLine(
        canvas, Offset(rect.left, rect.top), Offset(rect.right, rect.top), paint, pattern);
    _drawPatternLine(
        canvas, Offset(rect.right, rect.top), Offset(rect.right, rect.bottom), paint, pattern);
    _drawPatternLine(canvas, Offset(rect.right, rect.bottom),
        Offset(rect.left, rect.bottom), paint, pattern);
    _drawPatternLine(canvas, Offset(rect.left, rect.bottom),
        Offset(rect.left, rect.top), paint, pattern);
  }

  /// 十字悬停单根筹码量：取该根 chip_tick_bins 的 B/S/灰 累计（无 bins 返回 null）。
  ({double b, double s, double w})? _singleBarChipSums(KlineBar bar) {
    final bins = bar.metrics['chip_tick_bins'];
    if (bins is! Map) return null;
    double qty(String key) {
      final v = bins[key];
      if (v is! List) return 0.0;
      var s = 0.0;
      for (final e in v) {
        s += (e as num).toDouble();
      }
      return s;
    }

    final bsum = qty('b');
    final ssum = qty('s');
    final wsum = qty('w');
    if (bsum <= 0 && ssum <= 0 && wsum <= 0) return null;
    return (b: bsum, s: ssum, w: wsum);
  }

  @override
  bool shouldRepaint(covariant _KlineCompositePainter oldDelegate) {
    if (oldDelegate.layer != layer) return true;
    final geomChanged = oldDelegate.mainH != mainH ||
        oldDelegate.volH != volH ||
        oldDelegate.mainPlotTop != mainPlotTop ||
        oldDelegate._viewXMin != _viewXMin ||
        oldDelegate._viewXMax != _viewXMax ||
        oldDelegate._yZoom != _yZoom ||
        oldDelegate._yShift != _yShift ||
        oldDelegate.priceRange.min != priceRange.min ||
        oldDelegate.priceRange.max != priceRange.max;
    // 指标集合在 build 里每次都是新 Set（按本层过滤后的子集），不能用引用不等
    // 判定「数据变了」，否则任何无关 rebuild 都会把全部绘制层判成要重绘。
    final sameMains = setEquals(oldDelegate.mainIndicators, mainIndicators);
    final sameSubs = setEquals(oldDelegate.subIndicators, subIndicators);
    final dataChanged = oldDelegate.bars != bars ||
        oldDelegate.chipBars != chipBars ||
        oldDelegate.period != period ||
        oldDelegate.tickIdleYinYang != tickIdleYinYang ||
        oldDelegate.combineFrames != combineFrames ||
        oldDelegate.k0ConfirmSignals != k0ConfirmSignals ||
        oldDelegate.barFeatures != barFeatures ||
        oldDelegate.k0Lines != k0Lines ||
        oldDelegate.k1BarViews != k1BarViews ||
        oldDelegate.k1CombineFrames != k1CombineFrames ||
        oldDelegate.k1Analysis != k1Analysis ||
        oldDelegate.levels != levels ||
        oldDelegate.zsK0Frames != zsK0Frames ||
        oldDelegate.buy1K0Frames != buy1K0Frames ||
        oldDelegate.sell1K0Frames != sell1K0Frames ||
        oldDelegate.buy2K0Frames != buy2K0Frames ||
        oldDelegate.sell2K0Frames != sell2K0Frames ||
        oldDelegate.buyNK0Frames != buyNK0Frames ||
        oldDelegate.sellNK0Frames != sellNK0Frames ||
        oldDelegate.zsAsOfBundle != zsAsOfBundle ||
        !sameMains ||
        !sameSubs ||
        oldDelegate.truncationCheck != truncationCheck ||
        oldDelegate.showBuildingDash != showBuildingDash ||
        oldDelegate.earlyDynamicUnit != earlyDynamicUnit ||
        oldDelegate.preFirstFractalMode != preFirstFractalMode ||
        oldDelegate.subChipBarHeight != subChipBarHeight ||
        oldDelegate.defaultK0Policy != defaultK0Policy ||
        oldDelegate.stepIdx != stepIdx ||
        oldDelegate.baiduLevels != baiduLevels ||
        oldDelegate.marginRows != marginRows ||
        oldDelegate.billboardRows != billboardRows ||
        oldDelegate.baiduSeries != baiduSeries ||
        oldDelegate.baiduEvents != baiduEvents ||
        oldDelegate.eastmoneySeries != eastmoneySeries ||
        oldDelegate.eastmoneyEvents != eastmoneyEvents ||
        oldDelegate.tvRows != tvRows ||
        oldDelegate.judgmentHistoryByKn != judgmentHistoryByKn ||
        oldDelegate.zsJudgmentHistoryByKn != zsJudgmentHistoryByKn ||
        oldDelegate.zsConfirmHistoryByKn != zsConfirmHistoryByKn ||
        oldDelegate.buy1HistoryByKn != buy1HistoryByKn ||
        oldDelegate.sell1HistoryByKn != sell1HistoryByKn ||
        oldDelegate.buy2HistoryByKn != buy2HistoryByKn ||
        oldDelegate.sell2HistoryByKn != sell2HistoryByKn ||
        oldDelegate.buyNHistoryByKn != buyNHistoryByKn ||
        oldDelegate.sellNHistoryByKn != sellNHistoryByKn ||
        oldDelegate.bsVerdictHistoryByKn != bsVerdictHistoryByKn ||
        oldDelegate.overlayBsVerdictWrong != overlayBsVerdictWrong ||
        oldDelegate.adjacentRatioHistoryByKn != adjacentRatioHistoryByKn ||
        oldDelegate.stepRhythmHistoryByKn != stepRhythmHistoryByKn ||
        oldDelegate.lineSlopeHistoryByKn != lineSlopeHistoryByKn ||
        oldDelegate.chipOnlyMode != chipOnlyMode ||
        oldDelegate.strategySignals != strategySignals ||
        oldDelegate.strategyFills != strategyFills ||
        oldDelegate.strategyRoundBySignalId != strategyRoundBySignalId ||
        !setEquals(oldDelegate.highlightedStrategyIds, highlightedStrategyIds) ||
        oldDelegate.chipConfig != chipConfig ||
        oldDelegate.tickDistConfig != tickDistConfig ||
        oldDelegate.mathIndicatorConfig != mathIndicatorConfig ||
        !identical(oldDelegate.featureLookup.byIdx, featureLookup.byIdx) ||
        oldDelegate.chipPeakStore?.ingestedBarCount !=
            chipPeakStore?.ingestedBarCount;

    switch (layer) {
      case _ChartPaintLayer.base:
        // 不含 crosshairX/Y：纯移价位线不重画蜡烛。
        return dataChanged ||
            geomChanged ||
            oldDelegate.segAsOf != segAsOf ||
            oldDelegate.crosshairEnabled != crosshairEnabled ||
            oldDelegate.chipPeakStore?.ingestedBarCount !=
                chipPeakStore?.ingestedBarCount;
      case _ChartPaintLayer.chip:
        // 筹码分布直方图只画「当前那一根」，必须跟着十字线所在根重绘。
        return dataChanged ||
            geomChanged ||
            oldDelegate.segAsOf != segAsOf ||
            oldDelegate.chipConfig != chipConfig ||
            oldDelegate.tickDistConfig != tickDistConfig ||
            oldDelegate.crosshairEnabled != crosshairEnabled ||
            (_needsChipHistogramFollow &&
                oldDelegate.crosshairBarIdx != crosshairBarIdx);
      case _ChartPaintLayer.crosshair:
        return geomChanged ||
            oldDelegate.crosshairEnabled != crosshairEnabled ||
            oldDelegate.crosshairShowTooltip != crosshairShowTooltip ||
            oldDelegate.crosshairX != crosshairX ||
            oldDelegate.crosshairY != crosshairY ||
            oldDelegate.crosshairBarIdx != crosshairBarIdx ||
            oldDelegate.crosshairAnchorBarIdx != crosshairAnchorBarIdx ||
            oldDelegate.segAsOf != segAsOf ||
            !sameSubs ||
            oldDelegate.chipConfig != chipConfig ||
            oldDelegate.bars != bars;
    }
  }
}

/// 测试/机器人验证用：读取轮盘冻结起点、冻结 as-of 与当前活动十字线的状态。
({int? anchorBarIdx, int? frozenAsOf, int? frozenBarIdx, int? crosshairBarIdx,
  bool wheelFreeze, bool frozen}) debugCrosshairWheelStateOf(State state) {
  if (state is! _KlineChartState) {
    return (
      anchorBarIdx: null,
      frozenAsOf: null,
      frozenBarIdx: null,
      crosshairBarIdx: null,
      wheelFreeze: false,
      frozen: false,
    );
  }
  return (
    anchorBarIdx: state._crosshairAnchorBarIdx,
    frozenAsOf: state._frozenAsOf,
    frozenBarIdx: state._frozenBarIdx,
    crosshairBarIdx: state._crosshairBarIdx,
    wheelFreeze: state._crosshairWheelFreeze,
    frozen: state._crosshairFrozen,
  );
}

/// 机器人验证/测试用：跑真实 painter 的展示轨计算，返回某窗口实际画出的
/// K 蜡烛 view 列表与合并框列表（不绘制、不写盘）。
///
/// [unitLevel] 是结构层：K1 窗口=0，K2 窗口=1，K3 窗口=2；
/// 合并框取 `_displayCombineFrames(unitLevel + 1)` 与蜡烛走同一份 painter 状态。
/// 2026-12-16 复核整改：机器人验证必须直接断言这里的 `views.length`，
/// 才能锁住「引擎 25 根、画出来 3 根」这类展示轨症状。
typedef DebugWindowDisplayForVerify = ({
  List<LevelUnitBarView> views,
  List<KlineCombineFrame> frames,
});

DebugWindowDisplayForVerify debugComputeWindowDisplayForVerify({
  required int unitLevel,
  required List<KlineBar> bars,
  required KlineCombineBundle bundle,
  PreFirstFractalMode preFirstFractalMode = PreFirstFractalMode.defaultMode,
  int? segAsOf,
  bool earlyDynamicUnit = true,
  bool truncationCheck = true,
  bool subWindow = true,
}) {
  final painter = _KlineCompositePainter(
    bars: bars,
    combineFrames: bundle.frames,
    k0ConfirmSignals: bundle.k0Confirms,
    barFeatures: bundle.barFeatures,
    k0Lines: bundle.k0Lines,
    k1BarViews: const [],
    k1CombineFrames: bundle.k1CombineFrames,
    k1Analysis: bundle.k1Analysis,
    levels: bundle.levels,
    mainIndicators: const {},
    subIndicators: const {},
    viewport: KlineViewport(),
    priceRange: const PriceRange(0, 1),
    visible: bars,
    mainH: 400,
    volH: 100,
    crosshairEnabled: false,
    crosshairShowTooltip: false,
    crosshairX: null,
    crosshairY: null,
    crosshairBarIdx: null,
    truncationCheck: truncationCheck,
    earlyDynamicUnit: earlyDynamicUnit,
    subWindow: subWindow,
    preFirstFractalMode: preFirstFractalMode,
    segAsOf: segAsOf,
    featureLookup: BarFeatureLookup.empty(),
  );
  return (
    views: painter._levelUnitViewsForLevel(unitLevel),
    frames: painter._displayCombineFrames(unitLevel + 1),
  );
}

/// 临时调试落盘（定位连线消失用；只有 CHAN_DBG=1 时才写，验证完删除）。
bool _dbgOn = io.Platform.environment['CHAN_DBG'] == '1';

void _dbgPipe(String s) {
  if (!_dbgOn) return;
  try {
    final base = io.Platform.environment['TEMP'] ?? '.';
    final dir = io.Directory('$base\\chan_dbg');
    if (!dir.existsSync()) dir.createSync(recursive: true);
    io.File('${dir.path}\\paint.log').writeAsStringSync(
      '${DateTime.now().toIso8601String()} $s\n',
      mode: io.FileMode.append,
      flush: true,
    );
  } catch (_) {}
}

/// 连线闸门（全层同构 · 只认端点关系，不认具体数据）。
///
/// 现行口径（2026-12-05 用户明确）：
/// - **冻结段（实线）的两端必须是本层展示轨的盖章框极点**（12-05 盖章框口径）：
///   端点不是盖章框极点的段不画（002003 1m K0 idx=189 时 K1 段 `44→162`，
///   起点 44 不是任何盖章框的极点，用户判为「凭空多出的一条线」，按本口径禁掉）。
/// - 其余线只保证「同一对端点只画一次」，消掉「冻结段 + 构建段」重复画同一根线。
///
/// 冻结段与构建线分开处理：
/// - 冻结段（引擎认定的结构段）：加盖章框极点判定，端点须落在本层合法顶点上。
/// - 构建中虚线（盖章框口径逐段生成）：端点天然就是盖章框极点，不加判定。
///
/// 为什么不用「跨框」判据：跨框把**未盖章的 UNKNOWN 框**也算进了框序列，
/// 于是 `571..610`(BOTTOM，极点 587) 与 `622..643`(TOP，极点 636) 被判成「不相邻」
/// → 误杀合法连线 `587→636`（002003 1m K0 idx=645 复现：该线刚变实线就整条消失，
/// 因为冻结通道被拒、构建通道又被 `_frozenCoversPoles` 跳过，两条通道都不画）。
/// 盖章框口径下这两只框本就是**相邻盖章框**（中间那只 610..622 是 UNKNOWN，不参与）。
class _LevelLineGate {
  _LevelLineGate(this.frames, this.stampedPoles);

  final List<KlineCombineFrame> frames;

  /// 本层展示轨盖章框极点的 barIdx 集合（12-05 盖章框口径）。
  final Set<int> stampedPoles;

  final Set<String> _pairs = {};

  /// 调试用：bar 落在哪些框。
  List<int> framesOf(int barIdx) => _framesOf(barIdx);

  List<int> _framesOf(int barIdx) {
    final hit = <int>[];
    for (var i = 0; i < frames.length; i++) {
      if (barIdx >= frames[i].x1 && barIdx <= frames[i].x2) hit.add(i);
    }
    return hit;
  }

  bool _firstTime(int a, int b) {
    if (a == b) return false;
    final key = a < b ? '$a-$b' : '$b-$a';
    if (_pairs.contains(key)) return false;
    _pairs.add(key);
    return true;
  }

  /// 冻结段：两端都必须是本层盖章框极点；其余只保证「同一对端点只画一次」。
  ///
  /// 2026-12-05 用户口径：冻结段的端点必须落在展示轨的合法顶点上。
  /// - 002003 1m K0 idx=189：K1 段 `44→162`，起点 44 不是任何盖章框极点 → 拒。
  /// - 002003 1m K0 idx=645：K1 段 `587→636`，587 / 636 分别是
  ///   `571..610`(BOTTOM) 与 `622..643`(TOP) 的框内极值 → 放行。
  ///
  /// 实测 asOf 40..719：与旧「跨框」判据的唯一行为差异就是放行 `587→636` 这一段，
  /// 没有任何一段被新判据新拒掉（旧判据下另有 112 处跨框段因端点非极点被拒，
  /// 新判据下同样被拒）。
  bool acceptFrozen(int a, int b) {
    if (!stampedPoles.contains(a) || !stampedPoles.contains(b)) return false;
    return _firstTime(a, b);
  }

  /// 构建中虚线：只保证「同一对端点只画一次」。
  ///
  /// 构建线本身按盖章框序列逐段生成（2026-12-05 口径：顶点只认盖章框），
  /// 端点天然就是盖章框极点，故此处不再加顶点判定。
  bool acceptBuilding(int a, int b, {bool openTip = false}) =>
      _firstTime(a, b);
}

/// 滚轮缩放方向胶囊：横向 ↔ / 竖向 ↕，点一下切换。
///
/// 分窗/画板由顶栏胶囊承载；单图在内部右上角兜底使用。
class ZoomAxisBadge extends StatelessWidget {
  const ZoomAxisBadge({
    super.key,
    required this.horizontal,
    required this.onTap,
  });

  /// true=横向，false=竖向。
  final bool horizontal;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: horizontal
          ? '滚轮缩放：横向（点一下切竖向）'
          : '滚轮缩放：竖向（点一下切横向）',
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        child: Container(
          height: 22,
          padding: const EdgeInsets.symmetric(horizontal: 8),
          decoration: BoxDecoration(
            color: AppPalette.canvasBg.withValues(alpha: 0.92),
            border: Border.all(color: AppPalette.accent.withValues(alpha: 0.55)),
            borderRadius: BorderRadius.circular(11),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                horizontal ? Icons.swap_horiz : Icons.swap_vert,
                size: 13,
                color: AppPalette.accent,
              ),
              const SizedBox(width: 4),
              Text(
                horizontal ? '横向' : '竖向',
                style: TextStyle(fontSize: 10, color: AppPalette.accent),
              ),
            ],
          ),
        ),
      ),
    );
  }
}


