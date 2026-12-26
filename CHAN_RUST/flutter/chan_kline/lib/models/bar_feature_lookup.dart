import 'k0_confirm_signal.dart';
import 'bar_crosshair_feature.dart';
import 'buy1_frame.dart';
import 'sell1_frame.dart';
import 'buy2_frame.dart';
import 'sell2_frame.dart';
import 'buy_n_frame.dart';
import 'sell_n_frame.dart';
import 'k0_line.dart';
import 'kline_bar.dart';
import 'chart_indicator.dart';
import 'kline_combine_frame.dart';
import 'level_models.dart';
import 'k1_analysis.dart';
import 'pre_first_fractal_mode.dart';
import '../compute/display_track_compute.dart';
import '../compute/fractal_judgment_compute.dart';
import '../compute/zs_signal_compute.dart';
import '../compute/class1_bs_compute.dart';
import '../compute/class2_bs_compute.dart';
import '../compute/class_n_bs_compute.dart';
import '../compute/kn_volume_series_compute.dart';
import '../compute/adjacent_ratio_compute.dart';
import '../compute/line_slope_compute.dart';
import '../compute/fx_extend_line_compute.dart';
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
import '../compute/profile_peak_classify.dart';
import '../ml/ml_bs_code.dart';
import 'divergence_algo.dart';
import 'math_indicator_config.dart';
import 'zs_frame.dart';
import '../data/crawler_levels.dart';
import '../data/crawler_margin.dart';
import '../data/crawler_billboard.dart';
import '../data/crawler_baidu.dart';
import '../data/crawler_eastmoney.dart';
import '../data/crawler_tv.dart';

/// 节奏名 "0-1" → 1、"1-0" → 10（ML 数值；tooltip 仍用原 label）
int _stepRhythmLabelToInt(String? label) {
  if (label == null || label.isEmpty) return 0;
  final m = RegExp(r'^(\d+)-(\d+)$').firstMatch(label);
  if (m == null) return 0;
  return int.parse(m.group(1)!) * 10 + int.parse(m.group(2)!);
}

/// 节奏方向 "up"/"down" → +1/-1（ML 数值；tip 仍用原 dir 字符串）
int _stepRhythmDirToInt(String? dir) {
  if (dir == 'up') return 1;
  if (dir == 'down') return -1;
  return 0;
}

/// 十字线 tooltip 一行：键值 / 层级分隔线 / 同层内容分隔线。
class CrosshairTooltipRow {
  const CrosshairTooltipRow.kv(this.label, this.value)
      : isSeparator = false,
        isStar = false;
  const CrosshairTooltipRow.separator()
      : label = '',
        value = '',
        isSeparator = true,
        isStar = false;
  const CrosshairTooltipRow.starSeparator()
      : label = '',
        value = '',
        isSeparator = false,
        isStar = true;

  final String label;
  final String value;
  final bool isSeparator;
  final bool isStar;

  /// 扁平字符串（测试/历史快照用）
  String get flat {
    if (isSeparator) return '===============================';
    if (isStar) return '-。-。-。-。-。-。-。-。-。-';
    return '$label:$value';
  }

  /// 数字值外接方形框，便于与字符串区分
  static String boxNum(dynamic v) => v == null ? '【—】' : '【$v】';

  /// 复合字符串中所有数字（含小数）外接方形框
  /// 例：O11.89/H11.90 → O【11.89】/H【11.90】
  static final _numRe = RegExp(r'(\d+\.?\d*)');
  static String boxNumInString(String s) =>
      s.replaceAllMapped(_numRe, (m) => '【${m.group(0)}】');
}

/// 十字信息只留某一层。
///
/// 行按 `===` 分隔线切块：第 0 块是日期头，第 1 块是 K0，第 2 块是 K1……
/// [kn] 为窗口层级（K0 窗传 0，K1 窗传 1）。日期头始终保留，其余层整块去掉。
/// 单图模式不调用本函数，仍显示全部层。
List<CrosshairTooltipRow> crosshairRowsForLevel(
  List<CrosshairTooltipRow> rows,
  int kn,
) {
  if (kn < 0) return rows;
  final blocks = <List<CrosshairTooltipRow>>[];
  var cur = <CrosshairTooltipRow>[];
  for (final r in rows) {
    if (r.isSeparator) {
      blocks.add(cur);
      cur = <CrosshairTooltipRow>[];
    } else {
      cur.add(r);
    }
  }
  blocks.add(cur);

  // 第 0 块是日期头，层级 kn 对应第 kn+1 块。
  final blockIdx = kn + 1;
  if (blockIdx >= blocks.length) return const [];

  return [
    ...blocks[0],
    const CrosshairTooltipRow.separator(),
    ...blocks[blockIdx],
  ];
}

/// 十字信息里的百度读数行（2026-12-17 用户明确：百度指标必须纳入十字信息）。
/// 与指标栏读数同源：取当前十字所在根及之前最近一组已生效快照；
/// 生效日前无快照返回空表（不占行、不偷看未来）。
List<CrosshairTooltipRow> baiduCrosshairTooltipRows({
  required List<BaiduLevelRow> rows,
  required List<DateTime> barDates,
  required int barIdx,
}) {
  if (rows.isEmpty || barDates.isEmpty || barIdx < 0) return const [];
  final texts = baiduLevelValueTextsAtBar(rows, barDates, barIdx);
  if (texts.isEmpty) return const [];
  return [
    for (final f in BaiduLevelField.values)
      if (texts[f] != null)
        CrosshairTooltipRow.kv(
          '百度${f.label}',
          CrosshairTooltipRow.boxNum(texts[f]),
        ),
  ];
}

/// 十字信息里的两融读数行（与百度同口径：纳入十字信息、与开关解耦）。
/// 取当前十字所在根及之前最近一行已生效数据；生效日前无数据返回空表。
List<CrosshairTooltipRow> marginCrosshairTooltipRows({
  required List<MarginRow> rows,
  required List<DateTime> barDates,
  required int barIdx,
}) {
  if (rows.isEmpty || barDates.isEmpty || barIdx < 0) return const [];
  final texts = marginValueTextsAtBar(rows, barDates, barIdx);
  if (texts.isEmpty) return const [];
  return [
    for (final f in MarginField.values)
      if (texts[f] != null)
        CrosshairTooltipRow.kv(
          '两融${f.label}',
          CrosshairTooltipRow.boxNum(texts[f]),
        ),
  ];
}

/// 十字信息里的龙虎榜读数行（与百度/两融同口径：纳入十字信息、与开关解耦）。
/// 取当前十字所在根及之前最近一条已生效事件（日期/类型/净额）；
/// 生效日前无事件返回空表（防未来管读数，不偷看 T 日盘后才公布的事件）。
List<CrosshairTooltipRow> billboardCrosshairTooltipRows({
  required List<BillboardRow> rows,
  required List<DateTime> barDates,
  required int barIdx,
}) {
  if (rows.isEmpty || barDates.isEmpty || barIdx < 0) return const [];
  final e = billboardLatestEventAtBar(rows, barDates, barIdx);
  if (e == null) return const [];
  final d = e.tradeDate;
  final date =
      '${d.year.toString().padLeft(4, '0')}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';
  return [
    CrosshairTooltipRow.kv(
      '龙虎榜',
      CrosshairTooltipRow.boxNum(
        '$date ${e.category.label} ${billboardNetText(e.netAmt)}',
      ),
    ),
  ];
}

/// 十字信息里的百度全部指标读数行（目标价/评分/分析/资金/情绪/股东/
/// 技术事件，与百度价位同口径：纳入十字信息、与开关解耦）。
/// 43 字段按组汇总成行：组内用 [BaiduField.shortLabel] 短名 + 值（空格分隔），
/// 避免每行拼四十多个字把十字框撑宽；无已生效快照的组不占行；
/// 每字段取当前十字所在根及之前最近一行已生效快照（防未来管读数）。
List<CrosshairTooltipRow> baiduAllCrosshairTooltipRows({
  required List<BaiduSeriesRow> series,
  required List<BaiduEventRow> events,
  required List<DateTime> barDates,
  required int barIdx,
}) {
  if (barDates.isEmpty || barIdx < 0) return const [];
  if (series.isEmpty && events.isEmpty) return const [];
  final texts = baiduValueTextsAtBar(series, barDates, barIdx);
  String? group(List<BaiduField> fields) {
    final parts = [
      for (final f in fields)
        if (texts[f] != null) '${f.shortLabel}${texts[f]}',
    ];
    return parts.isEmpty ? null : parts.join(' ');
  }

  final rows = <CrosshairTooltipRow>[];
  void add(String label, String? value) {
    if (value != null) {
      rows.add(CrosshairTooltipRow.kv(
        label,
        CrosshairTooltipRow.boxNumInString(value),
      ));
    }
  }

  add('百度目标价', group(const [
    BaiduField.targetAvg,
    BaiduField.targetMax,
    BaiduField.targetMin,
  ]));
  add('百度评分', group(const [
    BaiduField.scoreSynthesis,
    BaiduField.scoreTechnology,
    BaiduField.scoreCapital,
    BaiduField.scoreMarket,
    BaiduField.scoreFinance,
  ]));
  add('百度分析评分', group(const [
    BaiduField.analysisSynthesis,
    BaiduField.analysisPrice,
    BaiduField.analysisIncome,
    BaiduField.analysisFinance,
    BaiduField.analysisValuation,
    BaiduField.analysisRisk,
    BaiduField.analysisBeatPct,
  ]));
  add('百度分析', group(const [
    BaiduField.beta,
    BaiduField.corr,
    BaiduField.vol90d,
    BaiduField.vol5y,
  ]));
  add('百度资金净额', group(const [
    BaiduField.fundSuperNet,
    BaiduField.fundLargeNet,
    BaiduField.fundMediumNet,
    BaiduField.fundLittleNet,
    BaiduField.fundMainNet,
  ]));
  add('百度主力', group(const [
    BaiduField.fundMainRank,
    BaiduField.fundFloatPct,
  ]));
  add('百度行业资金', group(const [
    BaiduField.industryL1MainNet,
    BaiduField.industryL2MainNet,
    BaiduField.industryL2Net3d,
    BaiduField.industryL2Net5d,
    BaiduField.industryL2Net10d,
    BaiduField.industryL2Net20d,
  ]));
  add('百度情绪', group(const [
    BaiduField.voteUpRate,
    BaiduField.voteWeekRate,
    BaiduField.sentimentGoodPct,
    BaiduField.sentimentNeutralPct,
    BaiduField.sentimentBadPct,
    BaiduField.sentimentRank,
    BaiduField.sentimentNewsCount,
  ]));
  add('百度股东', group(const [
    BaiduField.holderCount,
    BaiduField.top10HolderPct,
    BaiduField.top10FloatPct,
    BaiduField.floatShareRatio,
  ]));
  final e = baiduLatestEventAtBar(events, barDates, barIdx);
  if (e != null) {
    final d = e.eventDate;
    final date =
        '${d.year.toString().padLeft(4, '0')}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';
    add('百度技术事件',
        '$date ${e.category.label} ${baiduEventValueText(e)}');
  }
  return rows;
}


/// 十字信息里的东财全部指标读数行（价位/千股千评/估值/诊断/财务/质押/
/// 一致预期/事件/概念/诊断文本，与百度同口径：纳入十字信息、与开关解耦）。
/// 27 字段按组汇总成行：组内用 [EastmoneyField.shortLabel] 短名 + 值；
/// 无已生效快照的组不占行；每字段取当前十字所在根及之前最近一行
/// 已生效快照（防未来管读数）。事件取最近已生效一条（日期/类别/名称），
/// 概念与诊断文本取最近已生效文本。
List<CrosshairTooltipRow> eastmoneyCrosshairTooltipRows({
  required List<EastmoneySeriesRow> series,
  required List<EastmoneyEventRow> events,
  required List<DateTime> barDates,
  required int barIdx,
}) {
  if (barDates.isEmpty || barIdx < 0) return const [];
  if (series.isEmpty && events.isEmpty) return const [];
  final texts = eastmoneyValueTextsAtBar(series, barDates, barIdx);
  String? group(List<EastmoneyField> fields) {
    final parts = [
      for (final f in fields)
        if (texts[f] != null) '${f.shortLabel}${texts[f]}',
    ];
    return parts.isEmpty ? null : parts.join(' ');
  }

  final rows = <CrosshairTooltipRow>[];
  void add(String label, String? value) {
    if (value != null) {
      rows.add(CrosshairTooltipRow.kv(
        label,
        CrosshairTooltipRow.boxNumInString(value),
      ));
    }
  }

  String dateOf(DateTime d) =>
      '${d.year.toString().padLeft(4, '0')}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

  add('东财价位', group(const [EastmoneyField.primeCost]));
  final priceTexts =
      eastmoneyPriceValueTextsAtBar(series, events, barDates, barIdx);
  final aim = priceTexts[EastmoneyPriceKind.researchAim];
  final block = priceTexts[EastmoneyPriceKind.blockTrade];
  if (aim != null || block != null) {
    add('东财目标/大宗价',
        [if (aim != null) '研报$aim', if (block != null) '大宗$block'].join(' '));
  }
  for (final g in EastmoneyField.subGroups) {
    add(
      '东财$g',
      group([
        for (final f in EastmoneyField.values)
          if (f.group == g) f,
      ]),
    );
  }
  // 最近已生效事件（七类开关事件 + 大宗，不含概念/诊断文本）
  EastmoneyEventRow? latest;
  for (final c in EastmoneyEventCategory.values) {
    if (c == EastmoneyEventCategory.concept ||
        c == EastmoneyEventCategory.diagText) {
      continue;
    }
    final e = eastmoneyLatestEventAtBar(events, barDates, barIdx, category: c);
    if (e != null &&
        (latest == null || e.effectiveDate.isAfter(latest.effectiveDate))) {
      latest = e;
    }
  }
  if (latest != null) {
    add('东财事件',
        '${dateOf(latest.eventDate)} ${latest.category.label} ${eastmoneyEventValueText(latest)}');
  }
  final concept = eastmoneyLatestEventAtBar(events, barDates, barIdx,
      category: EastmoneyEventCategory.concept);
  if (concept != null && concept.name.isNotEmpty) {
    add('东财概念', concept.name);
  }
  final diag = eastmoneyLatestEventAtBar(events, barDates, barIdx,
      category: EastmoneyEventCategory.diagText);
  if (diag != null && diag.name.isNotEmpty) {
    add('东财诊断', diag.name);
  }
  return rows;
}

/// 十字信息里的 TV 技术评级读数行（来源 TradingView，与东财同口径：
/// 纳入十字信息、与开关解耦）。综合/均线/振荡器一行、多周期一行，
/// 组内用 [TvField.shortLabel] 短名 +「评分 等级」；无已生效快照不占行；
/// 取当前十字所在根及之前最近一行已生效快照（防未来管读数）。
List<CrosshairTooltipRow> tvCrosshairTooltipRows({
  required List<TvRatingRow> rows,
  required List<DateTime> barDates,
  required int barIdx,
}) {
  if (rows.isEmpty || barDates.isEmpty || barIdx < 0) return const [];
  final texts = tvValueTextsAtBar(rows, barDates, barIdx);
  if (texts.isEmpty) return const [];
  String? group(List<TvField> fields) {
    final parts = [
      for (final f in fields)
        if (texts[f] != null) '${f.shortLabel}${texts[f]}',
    ];
    return parts.isEmpty ? null : parts.join(' ');
  }

  final out = <CrosshairTooltipRow>[];
  void add(String label, String? value) {
    if (value != null) {
      out.add(CrosshairTooltipRow.kv(
        label,
        CrosshairTooltipRow.boxNumInString(value),
      ));
    }
  }

  add('TV评级', group(const [TvField.recommend, TvField.ma, TvField.osc]));
  add(
      'TV多周期',
      group(const [
        TvField.rec15m,
        TvField.rec1h,
        TvField.rec4h,
        TvField.rec1w,
        TvField.rec1m,
      ]));
  return out;
}

/// 逐 K 字典式特征索引（ML / 十字线 tooltip 同源，均用 barFeatures 逐步冻结快照）。
class BarFeatureLookup {
  BarFeatureLookup._({
    required this.byIdx,
    this.totalLevels = 0,
    this.zsAfterK0 = const [],
    this.knZsAfterKn = const {},
    this.maxBsClass = 9,
  });

  final Map<int, Map<String, dynamic>> byIdx;

  /// 穷尽后的 N 段总层数（tooltip 对未诞生层输出占位行）
  final int totalLevels;

  /// 十字线：K0 块后追加的中枢 ZG/ZD 行
  final List<CrosshairTooltipRow> zsAfterK0;

  /// 十字线：各 Kn 块后追加的中枢 ZG/ZD 行
  final Map<int, List<CrosshairTooltipRow>> knZsAfterKn;

  /// tip 三类+BS 上界（与 catalog 同口径）
  final int maxBsClass;

  factory BarFeatureLookup.empty() =>
      BarFeatureLookup._(byIdx: const <int, Map<String, dynamic>>{});

  /// 增量仓包装：不扫描历史。黄金全量仍走 [build]。
  factory BarFeatureLookup.fromCached({
    required Map<int, Map<String, dynamic>> byIdx,
    int totalLevels = 0,
    List<CrosshairTooltipRow> zsAfterK0 = const [],
    Map<int, List<CrosshairTooltipRow>> knZsAfterKn = const {},
    int maxBsClass = 9,
  }) =>
      BarFeatureLookup._(
        byIdx: byIdx,
        totalLevels: totalLevels,
        zsAfterK0: zsAfterK0,
        knZsAfterKn: knZsAfterKn,
        maxBsClass: maxBsClass,
      );

  /// 逐 K 字典式特征索引（ML / 十字线 tooltip 同源）。
  /// [barFeatures] 应来自 PresentationCache（历史行冻结只追加），核心填表算法不变。
  factory BarFeatureLookup.build({
    required List<KlineBar> bars,
    required List<KlineCombineFrame> combineFrames,
    required List<K0ConfirmSignal> k0Confirms,
    List<BarCrosshairFeature> barFeatures = const [],
    List<K0Line> k0Lines = const [],
    K1AnalysisBundle k1Analysis = const K1AnalysisBundle(),
    List<LevelBundle> levels = const [],
    /// 主图 K1合并展示轨（与 tip「K1合并」MG/MD 同源；覆盖 level==1 永久框）
    List<KlineCombineFrame> k1CombineFrames = const [],
    Map<int, List<Buy1Frame>> buy1HistoryByKn = const {},
    Map<int, List<Sell1Frame>> sell1HistoryByKn = const {},
    Map<int, List<Buy2Frame>> buy2HistoryByKn = const {},
    Map<int, List<Sell2Frame>> sell2HistoryByKn = const {},
    Map<int, List<BuyNFrame>> buyNHistoryByKn = const {},
    Map<int, List<SellNFrame>> sellNHistoryByKn = const {},
    Map<int, List<AdjacentRatioPoint>> adjacentRatioHistoryByKn = const {},
    Map<int, List<StepRhythmLinePoint>> stepRhythmHistoryByKn = const {},
    Map<int, List<LineSlopePoint>> lineSlopeHistoryByKn = const {},
    List<Buy1Frame> buy1K0Frames = const [],
    List<Sell1Frame> sell1K0Frames = const [],
    List<Buy2Frame> buy2K0Frames = const [],
    List<Sell2Frame> sell2K0Frames = const [],
    List<BuyNFrame> buyNK0Frames = const [],
    List<SellNFrame> sellNK0Frames = const [],
    Set<SubChartIndicator> subIndicators = const {},
    bool truncationCheck = true,
    /// 分型判断会话事件日志（有则优先；扫全部历史点）
    Map<int, List<FractalJudgmentEvent>> judgmentHistoryByKn = const {},
    /// 中枢判断/确定会话历史（与中枢同号）
    Map<int, List<ZsSignalEvent>> zsJudgmentHistoryByKn = const {},
    Map<int, List<ZsSignalEvent>> zsConfirmHistoryByKn = const {},
    /// 当步截断位（idx）：与副图指标 _drawKnFractalJudgmentSubChart 的 maxX=segAsOf 一致，
    /// 十字线激活时传入 widget.segAsOf，使 tooltip 分型判断与副图同源同截断。
    int? asOf,
    /// 展示轨口径（与主图同一套展示框/承载单元）。
    bool earlyDynamicUnit = true,
    PreFirstFractalMode preFirstFractalMode = PreFirstFractalMode.defaultMode,
    bool subWindow = false,
    List<CrosshairTooltipRow> zsAfterK0 = const [],
    Map<int, List<CrosshairTooltipRow>> knZsAfterKn = const {},
    MathIndicatorConfig mathIndicatorConfig = const MathIndicatorConfig(),
    MathSeriesFreezeStore? mathFreezeStore,
    DivergenceFreezeStore? diverFreezeStore,
    List<ZSFrame> zsK0Frames = const [],
    /// tip 三类+上界（与 catalog maxBsClass 同口径；默认至少 9）
    int maxBsClass = 9,
    /// 可选外部共享展示轨（与本步 ratio/rhythm 等复用同一次重算）。
    DisplayTrackComputer? displayTrackOverride,

    /// 可见窗口（按 bar.idx 闭区间）；null=全量。窗口化只产出该范围内的行，
    /// 用于启动/换股时先建眼前范围，其余按需扩展。
    int? windowStart,
    int? windowEnd,
  }) {
    final trendModelConfig = mathIndicatorConfig.asTrendModel;
    final byIdx = <int, Map<String, dynamic>>{};
    final winLo = windowStart ?? 0;
    final winHi = windowEnd ?? (bars.isEmpty ? -1 : bars.last.idx);
    final windowed = windowStart != null || windowEnd != null;
    bool inWindow(int x) => !windowed || (x >= winLo && x <= winHi);
    final windowBars = windowed
        ? [
            for (final b in bars)
              if (inWindow(b.idx)) b,
          ]
        : bars;

    final featureByIdx = {for (final f in barFeatures) f.idx: f};

    // 各层确认查表：level_confirms[structureLevel][x]（方案B：0=K0连线）
    final levelConfirmByX = <int, Map<int, LevelConfirm>>{};
    for (final lv in levels) {
      final m = <int, LevelConfirm>{};
      for (final c in lv.confirms) {
        if (c.value == 1 || c.value == -1) m[c.x] = c;
      }
      levelConfirmByX[lv.level] = m;
    }

    for (final b in windowBars) {
      final feat = featureByIdx[b.idx];
      byIdx[b.idx] = {
        'idx': b.idx,
        'time_ms': b.timeMs,
        'time_text': b.timeText,
        'weekday': feat?.weekday ?? '-',
        'merge_inner_seq': feat?.mergeInnerSeq ?? 0,
        'merge_count': feat?.mergeCount ?? 1,
        'merge_box_seq': feat?.mergeBoxSeq ?? -1,
        'combine_fx': feat?.combineFx ?? 'UNKNOWN',
        'combine_high': feat?.combineHigh ?? b.high,
        'combine_low': feat?.combineLow ?? b.low,
        'k1_idx': feat?.k1Idx,
        'k1_merge_inner_seq': feat?.k1MergeInnerSeq ?? 0,
        'k1_merge_count': feat?.k1MergeCount ?? 1,
        'k1_open': feat?.k1Open ?? 0,
        'k1_high': feat?.k1High ?? 0,
        'k1_low': feat?.k1Low ?? 0,
        'k1_close': feat?.k1Close ?? 0,
        'k1_volume': feat?.k1Volume ?? 0,
        'k1_combine_high': feat?.k1CombineHigh ?? 0,
        'k1_combine_low': feat?.k1CombineLow ?? 0,
        'k1_combine_fx': feat?.k1CombineFx ?? 'UNKNOWN',
        'levels': feat?.levels ?? const <LevelSnap>[],
        'level_confirms': {
          for (final e in levelConfirmByX.entries)
            if (e.value.containsKey(b.idx)) e.key: e.value[b.idx]!,
        },
        'open': b.open,
        'high': b.high,
        'low': b.low,
        'close': b.close,
        'volume': b.volume,
        'amount': b.amount,
        if (b.metrics.isNotEmpty) 'metrics': Map<String, dynamic>.from(b.metrics),
        'sub': <String, dynamic>{},
      };
    }

    writeChenhaoFeatures(
      bars: bars,
      byIdx: byIdx,
      asOf: asOf,
      windowStart: windowed ? winLo : null,
      windowEnd: windowed ? winHi : null,
    );

    // 合并线框仅结构展示；十字线/ML 的 fx、count 取自 barFeatures 逐步口径
    // GG/DD=组内原始区间极值（原始K高低，逐K当下、无未来函数）；MG/MD=合并框框体高低点
    final barByIdx = {for (final b in bars) b.idx: b};
    for (final f in combineFrames) {
      if (windowed && (f.x2 < winLo || f.x1 > winHi)) continue;
      var rangeHigh = double.negativeInfinity;
      var rangeLow = double.infinity;
      for (var x = f.x1; x <= f.x2; x++) {
        final b = barByIdx[x];
        if (b != null) {
          if (b.high > rangeHigh) rangeHigh = b.high;
          if (b.low < rangeLow) rangeLow = b.low;
        }
        final row = byIdx[x];
        if (row == null) continue;
        row['combine'] = {
          'x1': f.x1,
          'x2': f.x2,
          'high': f.high,
          'low': f.low,
          'fx': f.fx,
          'count': f.count,
          'in_merge': f.count > 1,
        };
        if (rangeHigh.isFinite && rangeLow.isFinite) {
          row['combine_range_high'] = rangeHigh;
          row['combine_range_low'] = rangeLow;
        }
      }
    }

    // 方案B·连线族：tip「K{n}合并」MG/MD ← structure.level==n 的合并框
    // （K0合并仍走上方 combineFrames→row['combine']；勿再把 level0 框写入 combine_box_1）
    for (final lv in levels) {
      if (lv.level < 1) continue;
      final displayKn = lv.level;
      for (final f in lv.combineFrames) {
        if (windowed && (f.x2 < winLo || f.x1 > winHi)) continue;
        for (var x = f.x1; x <= f.x2; x++) {
          if (asOf != null && x > asOf) continue;
          final row = byIdx[x];
          if (row == null) continue;
          row['combine_box_$displayKn'] = {'high': f.high, 'low': f.low};
        }
      }
    }
    // K1合并与主图展示轨同源（构建中虚线框也在 k1CombineFrames）
    for (final f in k1CombineFrames) {
      if (windowed && (f.x2 < winLo || f.x1 > winHi)) continue;
      for (var x = f.x1; x <= f.x2; x++) {
        if (asOf != null && x > asOf) continue;
        final row = byIdx[x];
        if (row == null) continue;
        row['combine_box_1'] = {'high': f.high, 'low': f.low};
      }
    }

    // tip Kn块 GG/DD：snap.level==n-1 → 键 combine_range_*_n（块号仍 +1 相对 structure）
    for (final lv in levels) {
      final displayKn = lv.level + 1;
      var curStart = -2;
      var rangeHigh = double.negativeInfinity;
      var rangeLow = double.infinity;
      for (final b in bars) {
        final snaps = featureByIdx[b.idx]?.levels ?? const <LevelSnap>[];
        LevelSnap? snap;
        for (final s in snaps) {
          if (s.level == lv.level) {
            snap = s;
            break;
          }
        }
        if (snap == null || snap.unitIdx == null || snap.combineX1 < 0) {
          curStart = -2;
          continue;
        }
        if (snap.combineX1 != curStart) {
          curStart = snap.combineX1;
          rangeHigh = double.negativeInfinity;
          rangeLow = double.infinity;
        }
        if (snap.unitHigh > rangeHigh) rangeHigh = snap.unitHigh;
        if (snap.unitLow < rangeLow) rangeLow = snap.unitLow;
        if (!inWindow(b.idx)) continue;
        final row = byIdx[b.idx];
        if (row == null) continue;
        row['combine_range_high_$displayKn'] = rangeHigh;
        row['combine_range_low_$displayKn'] = rangeLow;
      }
    }

    for (final sig in k0Confirms) {
      final row = byIdx[sig.x];
      if (row == null) continue;
      row['k0_confirm'] = {
        'x': sig.x,
        'fx': sig.fx,
        'value': sig.value,
        'fractal_x1': sig.fractalX1,
        'fractal_x2': sig.fractalX2,
        'truncated': sig.truncated,
      };
      if (subIndicators.any((e) =>
          e.kind == SubIndicatorKind.fractalConfirm && e.kn == 0)) {
        // 方案B：kn=0=K0分型，回退源旧 k0_confirm
        (row['sub'] as Map<String, dynamic>)['k0_confirm_value'] = sig.value;
      }
    }

    for (final sig in k1Analysis.k1Confirms) {
      if (sig.fx != 'TOP' && sig.fx != 'BOTTOM') continue;
      if (sig.value == 0) continue;
      final row = byIdx[sig.x];
      if (row == null) continue;
      row['k1_confirm_signal'] = {
        'x': sig.x,
        'fx': sig.fx,
        'value': sig.value,
        'peak_k1_idx': sig.peakK1Idx,
        'fractal_x1': sig.fractalX1,
        'fractal_x2': sig.fractalX2,
      };
    }

    for (final seg in k0Lines) {
      if (windowed && (seg.endConfirmX < winLo || seg.beginConfirmX > winHi)) {
        continue;
      }
      for (var x = seg.beginConfirmX; x <= seg.endConfirmX; x++) {
        final row = byIdx[x];
        if (row == null) continue;
        row['k0_line'] = {
          'idx': seg.idx,
          'dir': seg.dir,
          'begin_confirm_x': seg.beginConfirmX,
          'end_confirm_x': seg.endConfirmX,
          'prev_idx': seg.prevIdx,
          'next_idx': seg.nextIdx,
        };
      }
    }

    for (final snap in k1Analysis.barSubSnapshots) {
      final row = byIdx[snap.idx];
      if (row == null) continue;
      row['k1_snapshot'] = {
        'building_seg_dir': snap.buildingSegDir,
        'first_seg_dir': snap.firstSegDir,
        'k1_confirm': snap.k1Confirm,
      };
      // 已删副图「首K1向 / K2确认」：快照字段仍保留供其它用途
    }

    // Kn成交量：K0=原生；Kn=下层增量累加步进（与副图绘制同源）。
    // 另写 B/S/G 三分解供 tooltip（G=gray）；副图叠柱仍用 volume_/既有 buy 系列。
    {
      final allVol = computeAllKnVolumeSeries(
        bars: bars,
        levels: levels,
        barFeatures: barFeatures,
      );
      final allBuy = computeAllKnBuyVolumeBsgSeries(
        bars: bars,
        levels: levels,
        barFeatures: barFeatures,
      );
      final allSell = computeAllKnSellVolumeSeries(
        bars: bars,
        levels: levels,
        barFeatures: barFeatures,
      );
      final allGray = computeAllKnGrayVolumeSeries(
        bars: bars,
        levels: levels,
        barFeatures: barFeatures,
      );
      for (final e in allVol.entries) {
        final series = e.value;
        final buyS = allBuy[e.key] ?? const <double>[];
        final sellS = allSell[e.key] ?? const <double>[];
        final grayS = allGray[e.key] ?? const <double>[];
        for (var i = 0; i < bars.length; i++) {
          // 与其余 tooltip 区段一致：悬停 asOf 之外的 K 不写入（防御性，保持当下性纪律统一）
          if (asOf != null && bars[i].idx > asOf) continue;
          final row = byIdx[bars[i].idx];
          if (row == null) continue;
          final sub =
              row.putIfAbsent('sub', () => <String, dynamic>{})
                  as Map<String, dynamic>;
          sub['volume_${e.key}'] = i < series.length ? series[i] : 0.0;
          sub['buy_volume_${e.key}'] = i < buyS.length ? buyS[i] : 0.0;
          sub['sell_volume_${e.key}'] = i < sellS.length ? sellS[i] : 0.0;
          sub['gray_volume_${e.key}'] = i < grayS.length ? grayS[i] : 0.0;
        }
      }
    }

    // Kn笔数：与成交量同结构；另写 B/S/G 供 tooltip（应显尽显，不依赖副图勾选）。
    {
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
      final allSellTick = computeAllKnSellTickCountSeries(
        bars: bars,
        levels: levels,
        barFeatures: barFeatures,
      );
      final allGrayTick = computeAllKnGrayTickCountSeries(
        bars: bars,
        levels: levels,
        barFeatures: barFeatures,
      );
      for (final e in allTick.entries) {
        final series = e.value;
        final buySeries = allBuyTick[e.key] ?? const <double>[];
        final sellSeries = allSellTick[e.key] ?? const <double>[];
        final graySeries = allGrayTick[e.key] ?? const <double>[];
        for (var i = 0; i < bars.length; i++) {
          // 与其余 tooltip 区段一致：悬停 asOf 之外的 K 不写入（防御性，保持当下性纪律统一）
          if (asOf != null && bars[i].idx > asOf) continue;
          final row = byIdx[bars[i].idx];
          if (row == null) continue;
          final sub =
              row.putIfAbsent('sub', () => <String, dynamic>{})
                  as Map<String, dynamic>;
          sub['tick_count_${e.key}'] = i < series.length ? series[i] : 0.0;
          sub['buy_tick_count_${e.key}'] = i < buySeries.length
              ? buySeries[i]
              : 0.0;
          sub['sell_tick_count_${e.key}'] = i < sellSeries.length
              ? sellSeries[i]
              : 0.0;
          sub['gray_tick_count_${e.key}'] = i < graySeries.length
              ? graySeries[i]
              : 0.0;
        }
      }
    }

    // Kn一类BS：只扫会话历史（含动态 active 各 K0 颗粒度点）；禁止 asOf 重算消点。
    // 踩坑：history 若缺本步 x，十字 asOf=当前步会 sellAtAsOf=null（26有点、27空）。
    {
      // 兼容：未传 history 时回退 K0 帧（旧调用）
      final buyHist = Map<int, List<Buy1Frame>>.from(buy1HistoryByKn);
      final sellHist = Map<int, List<Sell1Frame>>.from(sell1HistoryByKn);
      if (buyHist.isEmpty && buy1K0Frames.isNotEmpty) {
        buyHist[0] = buy1K0Frames;
      }
      if (sellHist.isEmpty && sell1K0Frames.isNotEmpty) {
        sellHist[0] = sell1K0Frames;
      }
      // 禁 levels 末态帧兜底（会破「不回写」）；history 空 → tip 【0】

      final barCount = bars.isEmpty ? 0 : bars.last.idx + 1;
      final kns = <int>{...buyHist.keys, ...sellHist.keys};
      for (final kn in kns) {
        final buySeries = expandBuy1LabelsToSeries(
          buyHist[kn] ?? const [],
          barCount,
          maxX: asOf,
        );
        final sellSeries = expandSell1LabelsToSeries(
          sellHist[kn] ?? const [],
          barCount,
          maxX: asOf,
        );
        for (final b in windowBars) {
          final row = byIdx[b.idx];
          if (row == null) continue;
          final sub =
              row.putIfAbsent('sub', () => <String, dynamic>{})
                  as Map<String, dynamic>;
          if (b.idx >= 0 &&
              b.idx < buySeries.length &&
              buySeries[b.idx] != null) {
            // tip 仍用字符串；ML 用 *_code 数值编码
            sub['buy1_$kn'] = buySeries[b.idx];
            sub['buy1_${kn}_code'] = MlBsCode.encode(buySeries[b.idx]);
          }
          if (b.idx >= 0 &&
              b.idx < sellSeries.length &&
              sellSeries[b.idx] != null) {
            sub['sell1_$kn'] = sellSeries[b.idx];
            sub['sell1_${kn}_code'] = MlBsCode.encode(sellSeries[b.idx]);
          }
        }
      }
    }

    // Kn二类BS：与一类同构冻结（会话历史优先）
    {
      final buyHist = Map<int, List<Buy2Frame>>.from(buy2HistoryByKn);
      final sellHist = Map<int, List<Sell2Frame>>.from(sell2HistoryByKn);
      if (buyHist.isEmpty && buy2K0Frames.isNotEmpty) {
        buyHist[0] = buy2K0Frames;
      }
      if (sellHist.isEmpty && sell2K0Frames.isNotEmpty) {
        sellHist[0] = sell2K0Frames;
      }
      // 禁 levels 末态帧兜底

      final barCount = bars.isEmpty ? 0 : bars.last.idx + 1;
      final kns = <int>{...buyHist.keys, ...sellHist.keys};
      for (final kn in kns) {
        final buySeries = expandBuy2LabelsToSeries(
          buyHist[kn] ?? const [],
          barCount,
          maxX: asOf,
        );
        final sellSeries = expandSell2LabelsToSeries(
          sellHist[kn] ?? const [],
          barCount,
          maxX: asOf,
        );
        for (final b in windowBars) {
          final row = byIdx[b.idx];
          if (row == null) continue;
          final sub =
              row.putIfAbsent('sub', () => <String, dynamic>{})
                  as Map<String, dynamic>;
          if (b.idx >= 0 &&
              b.idx < buySeries.length &&
              buySeries[b.idx] != null) {
            sub['buy2_$kn'] = buySeries[b.idx];
            sub['buy2_${kn}_code'] = MlBsCode.encode(buySeries[b.idx]);
          }
          if (b.idx >= 0 &&
              b.idx < sellSeries.length &&
              sellSeries[b.idx] != null) {
            sub['sell2_$kn'] = sellSeries[b.idx];
            sub['sell2_${kn}_code'] = MlBsCode.encode(sellSeries[b.idx]);
          }
        }
      }
    }

    // Kn三类+BS：按 cls 分键 buyN_${kn}_$cls
    {
      final buyHist = Map<int, List<BuyNFrame>>.from(buyNHistoryByKn);
      final sellHist = Map<int, List<SellNFrame>>.from(sellNHistoryByKn);
      if (buyHist.isEmpty && buyNK0Frames.isNotEmpty) {
        buyHist[0] = buyNK0Frames;
      }
      if (sellHist.isEmpty && sellNK0Frames.isNotEmpty) {
        sellHist[0] = sellNK0Frames;
      }
      // 禁 levels 末态帧兜底

      final barCount = bars.isEmpty ? 0 : bars.last.idx + 1;
      final kns = <int>{...buyHist.keys, ...sellHist.keys};
      final classes = <int>{};
      for (final list in buyHist.values) {
        for (final e in list) {
          classes.add(e.cls);
        }
      }
      for (final list in sellHist.values) {
        for (final e in list) {
          classes.add(e.cls);
        }
      }
      // tooltip 应显尽显：N类至少算到 9，不依赖副图勾选
      for (var cls = 3; cls <= 9; cls++) {
        classes.add(cls);
      }
      for (final ind in subIndicators) {
        if (ind.kind == SubIndicatorKind.buyN && ind.bsClass != null) {
          classes.add(ind.bsClass!);
        }
      }
      for (final kn in kns) {
        for (final cls in classes) {
          final buySeries = expandBuyNLabelsToSeries(
            buyHist[kn] ?? const [],
            barCount,
            maxX: asOf,
            cls: cls,
          );
          final sellSeries = expandSellNLabelsToSeries(
            sellHist[kn] ?? const [],
            barCount,
            maxX: asOf,
            cls: cls,
          );
          for (final b in windowBars) {
            final row = byIdx[b.idx];
            if (row == null) continue;
            final sub =
                row.putIfAbsent('sub', () => <String, dynamic>{})
                    as Map<String, dynamic>;
            if (b.idx >= 0 &&
                b.idx < buySeries.length &&
                buySeries[b.idx] != null) {
              sub['buyN_${kn}_$cls'] = buySeries[b.idx];
              sub['buyN_${kn}_${cls}_code'] =
                  MlBsCode.encode(buySeries[b.idx]);
            }
            if (b.idx >= 0 &&
                b.idx < sellSeries.length &&
                sellSeries[b.idx] != null) {
              sub['sellN_${kn}_$cls'] = sellSeries[b.idx];
              sub['sellN_${kn}_${cls}_code'] =
                  MlBsCode.encode(sellSeries[b.idx]);
            }
          }
        }
      }
    }

    // 方案B：峰距键与 display 对齐；K0→_0；structure L≥1 → fractal_peak_dist_L
    for (final f in barFeatures) {
      final row = byIdx[f.idx];
      if (row == null) continue;
      final sub =
          row.putIfAbsent('sub', () => <String, dynamic>{})
              as Map<String, dynamic>;
      sub['fractal_peak_dist'] = f.fractalPeakDist;
      sub['fractal_peak_dist_0'] = f.fractalPeakDist;
    }
    for (final bundle in levels) {
      // structure 0=K0连线，峰距已由 barFeatures 写好，跳过覆盖
      if (bundle.level < 1 || bars.isEmpty) continue;
      final series = _peakDistSeries(bars.length, bundle.confirms);
      for (var i = 0; i < bars.length; i++) {
        final row = byIdx[bars[i].idx];
        if (row == null) continue;
        (row['sub']
                as Map<String, dynamic>)['fractal_peak_dist_${bundle.level}'] =
            series[i];
      }
    }

    // 方案B：分型判断 kn=0..levels.length（0=K0；L=structure L 的 Kn连线分型）
    // tooltip 与副图同源：judgmentHistoryByKn[kn] + asOf 截断。
    if (bars.isNotEmpty) {
      for (var kn = 0; kn <= levels.length; kn++) {
        final history = judgmentHistoryByKn[kn];
        final fxSeries = history != null && history.isNotEmpty
            ? expandJudgmentEventsToSeries(history, bars.last.idx + 1,
                maxX: asOf)
            : const <String>[];
        final truncSeries = history != null && history.isNotEmpty
            ? expandJudgmentEventsToTruncSeries(history, bars.last.idx + 1,
                maxX: asOf)
            : const <bool>[];
        for (final b in windowBars) {
          final row = byIdx[b.idx];
          if (row == null) continue;
          final fx = b.idx >= 0 && b.idx < fxSeries.length
              ? fxSeries[b.idx]
              : 'UNKNOWN';
          (row['sub'] as Map<String, dynamic>)['fractal_judgment_$kn'] = fx;
          final trunc = b.idx >= 0 && b.idx < truncSeries.length
              ? truncSeries[b.idx]
              : false;
          (row['sub'] as Map<String, dynamic>)['fractal_judgment_trunc_$kn'] =
              trunc;
        }
      }
    }

    // Kn中枢判断/确定：会话历史写入 sub（与副图同源；asOf 截断）
    if (bars.isNotEmpty) {
      final barCount = bars.last.idx + 1;
      for (final e in zsJudgmentHistoryByKn.entries) {
        final series = expandZsSignalToSeries(e.value, barCount, maxX: asOf);
        for (final b in windowBars) {
          final row = byIdx[b.idx];
          if (row == null) continue;
          final sub =
              row.putIfAbsent('sub', () => <String, dynamic>{})
                  as Map<String, dynamic>;
          sub['zs_judgment_${e.key}'] = b.idx >= 0 && b.idx < series.length
              ? series[b.idx]
              : 0;
        }
      }
      for (final e in zsConfirmHistoryByKn.entries) {
        final series = expandZsSignalToSeries(e.value, barCount, maxX: asOf);
        for (final b in windowBars) {
          final row = byIdx[b.idx];
          if (row == null) continue;
          final sub =
              row.putIfAbsent('sub', () => <String, dynamic>{})
                  as Map<String, dynamic>;
          sub['zs_confirm_${e.key}'] = b.idx >= 0 && b.idx < series.length
              ? series[b.idx]
              : 0;
        }
      }
    }

    // Kn相邻比例 / 步进节奏 / 连线斜率：会话历史写入 sub（与副图同源；动态计算口径）
    if (bars.isNotEmpty) {
      final barCount = bars.last.idx + 1;
      for (final e in adjacentRatioHistoryByKn.entries) {
        final series = expandAdjacentRatioToSeries(
          e.value,
          barCount,
          maxX: asOf,
        );
        for (final b in windowBars) {
          final row = byIdx[b.idx];
          if (row == null) continue;
          final sub =
              row.putIfAbsent('sub', () => <String, dynamic>{})
                  as Map<String, dynamic>;
          if (b.idx >= 0 && b.idx < series.length && series[b.idx] != null) {
            sub['adjacent_ratio_${e.key}'] = series[b.idx];
          }
        }
      }
      for (final e in stepRhythmHistoryByKn.entries) {
        for (final b in windowBars) {
          if (asOf != null && b.idx > asOf) continue;
          final row = byIdx[b.idx];
          if (row == null) continue;
          final sub =
              row.putIfAbsent('sub', () => <String, dynamic>{})
                  as Map<String, dynamic>;
          // 同 K0 可多条节奏（0-0/0-1…）；tooltip 按动态名逐行显
          final at = e.value.where((p) => p.x == b.idx).toList();
          sub['step_rhythm_lines_${e.key}'] = [
            for (final p in at)
              {
                'label': p.label, // tip 用
                'labelInt': _stepRhythmLabelToInt(p.label), // ML 数值
                'value': p.value,
                'ratio': p.ratio,
                'dir': p.dir, // tip/规则分用 up|down
                'dirInt': _stepRhythmDirToInt(p.dir), // ML：+1升/-1降
              },
          ];
          sub['step_rhythm_${e.key}'] =
              formatStepRhythmReadout(e.value, b.idx);
        }
      }
      for (final e in lineSlopeHistoryByKn.entries) {
        final series = expandLineSlopeToSeries(e.value, barCount, maxX: asOf);
        for (final b in windowBars) {
          final row = byIdx[b.idx];
          if (row == null) continue;
          final sub =
              row.putIfAbsent('sub', () => <String, dynamic>{})
                  as Map<String, dynamic>;
          if (b.idx >= 0 && b.idx < series.length && series[b.idx] != null) {
            sub['line_slope_${e.key}'] = series[b.idx];
          }
        }
      }
    }

    // K{n}三极平行 / 顶底对弦 / 趋势线 / 数学 / 背驰：按柱 asOf 取近邻窗读数
    if (bars.isNotEmpty &&
        (k0Confirms.isNotEmpty ||
            levels.isNotEmpty ||
            zsK0Frames.isNotEmpty)) {
      // 方案B：三极平行/顶底对弦属连线族，dkn==structure.level，上界=structureMax（勿再用 level-1）
      var maxLevel = 0;
      for (final lv in levels) {
        if (lv.level > maxLevel) maxLevel = lv.level;
      }
      final maxD = maxLevel;
      // 技术线族（三极/对弦/对弦平移/贴合）统一走「一次扫窗、逐柱取槽位」轨迹：
      // 旧实现逐柱重排极点并重建全部窗组，8452 根数据是 O(n²) 级卡死主因。
      for (var dkn = 0; dkn <= maxD; dkn++) {
        final tripleSeries = calcTripleTrajectorySeries(
          displayKn: dkn,
          bars: bars,
          k0Confirms: k0Confirms,
          levels: levels,
          asOf: asOf,
          windowStart: windowed ? winLo : null,
          windowEnd: windowed ? winHi : null,
        );
        final quadSeries = calcQuadPairTrajectorySeries(
          displayKn: dkn,
          bars: bars,
          k0Confirms: k0Confirms,
          levels: levels,
          asOf: asOf,
          windowStart: windowed ? winLo : null,
          windowEnd: windowed ? winHi : null,
        );
        final chordSeries = calcChordTranslatedTrajectorySeries(
          displayKn: dkn,
          bars: bars,
          k0Confirms: k0Confirms,
          levels: levels,
          asOf: asOf,
          windowStart: windowed ? winLo : null,
          windowEnd: windowed ? winHi : null,
        );
        for (var bi = 0; bi < bars.length; bi++) {
          final b = bars[bi];
          if (!inWindow(b.idx)) continue;
          final row = byIdx[b.idx];
          if (row == null) continue;
          if (asOf != null && b.idx > asOf) continue;
          final sub =
              row.putIfAbsent('sub', () => <String, dynamic>{})
                  as Map<String, dynamic>;
          final tPx = bi < tripleSeries.length ? tripleSeries[bi]?.price : null;
          if (tPx != null) sub['fx_triple_price_$dkn'] = tPx;
          final q = bi < quadSeries.length ? quadSeries[bi] : null;
          if (q != null) {
            if (q.topPrice != null) {
              sub['fx_quad_top_price_$dkn'] = q.topPrice;
              sub['fx_quad_top_span_$dkn'] = q.span;
            }
            if (q.bottomPrice != null) {
              sub['fx_quad_bottom_price_$dkn'] = q.bottomPrice;
              sub['fx_quad_bottom_span_$dkn'] = q.span;
            }
          }
          final chord = bi < chordSeries.length ? chordSeries[bi] : null;
          if (chord != null) {
            sub['fx_chord_translated_price_$dkn'] = chord.price;
            sub['fx_chord_translated_span_$dkn'] = chord.span;
          }
        }
      }
      // 无脑买入线段：相邻两段缺口标记只依赖相邻段，一次扫完即可；
      // 旧实现逐柱重扫全部已可见段（O(n²)）。
      for (var dkn = 0; dkn <= maxD; dkn++) {
        LevelBundle? bundle;
        for (final lv in levels) {
          if (lv.level == dkn) {
            bundle = lv;
            break;
          }
        }
        final segments = bundle?.segments ?? const <LevelSegmentN>[];
        if (segments.length < 2) continue;
        for (var si = 0; si + 1 < segments.length; si++) {
          final prev = segments[si];
          final next = segments[si + 1];
          final String side;
          final double price;
          if (prev.high < next.low) {
            side = 'buy';
            price = next.low;
          } else if (prev.low > next.high) {
            side = 'sell';
            price = next.high;
          } else {
            continue;
          }
          // 与旧逻辑同口径：标记在 prev.endConfirmX 当柱显示，且该柱时下一段也已可见。
          final markX = prev.endConfirmX;
          if (asOf != null && markX > asOf) continue;
          if (next.endConfirmX > markX) continue;
          final row = byIdx[markX];
          if (row == null) continue;
          final sub = row.putIfAbsent('sub', () => <String, dynamic>{})
              as Map<String, dynamic>;
          sub[side == 'buy'
              ? 'wnmr_segment_buy_$dkn'
              : 'wnmr_segment_sell_$dkn'] = price;
        }
      }
      // 底/顶极贴合线：与主图轨迹共用一次扫版的 trajectory（旧实现逐柱重算版本）。
      final trendMaxD = maxLevel >= 1 ? maxLevel - 1 : -1;
      for (var dkn = 0; dkn <= trendMaxD; dkn++) {
        final bottomSeries = calcBottomSnugTrajectorySeries(
          displayKn: dkn,
          bars: bars,
          k0Confirms: k0Confirms,
          levels: levels,
          asOf: asOf,
          windowStart: windowed ? winLo : null,
          windowEnd: windowed ? winHi : null,
        );
        final topSeries = calcTopSnugTrajectorySeries(
          displayKn: dkn,
          bars: bars,
          k0Confirms: k0Confirms,
          levels: levels,
          asOf: asOf,
          windowStart: windowed ? winLo : null,
          windowEnd: windowed ? winHi : null,
        );
        for (var bi = 0; bi < bars.length; bi++) {
          final b = bars[bi];
          if (!inWindow(b.idx)) continue;
          if (asOf != null && b.idx > asOf) continue;
          final bottom =
              bi < bottomSeries.length ? bottomSeries[bi] : null;
          final top = bi < topSeries.length ? topSeries[bi] : null;
          if (bottom == null && top == null) continue;
          final row = byIdx[b.idx];
          if (row == null) continue;
          final sub =
              row.putIfAbsent('sub', () => <String, dynamic>{})
                  as Map<String, dynamic>;
          if (bottom != null) {
            sub['fx_bottom_snug_price_$dkn'] = bottom.price;
            sub['fx_bottom_snug_span_$dkn'] = bottom.tag;
          }
          if (top != null) {
            sub['fx_top_snug_price_$dkn'] = top.price;
            sub['fx_top_snug_span_$dkn'] = top.tag;
          }
        }
      }
      // 趋势线：父层=displayKn+1（structure），dkn 最大 structureMax-1；
      // 一次扫全图，按父段确认/活跃父段增量拟合（旧逐柱重算 O(n³) 已废）。
      for (var dkn = 0; dkn <= trendMaxD; dkn++) {
        final trendSeries = calcTrendLineTrajectorySeries(
          displayKn: dkn,
          bars: bars,
          barFeatures: barFeatures,
          levels: levels,
          asOf: asOf,
          windowStart: windowed ? winLo : null,
          windowEnd: windowed ? winHi : null,
        );
        for (var bi = 0; bi < bars.length; bi++) {
          final b = bars[bi];
          if (!inWindow(b.idx)) continue;
          final tl = bi < trendSeries.length ? trendSeries[bi] : null;
          if (tl == null || (tl.support == null && tl.resistance == null)) {
            continue;
          }
          if (asOf != null && b.idx > asOf) continue;
          final row = byIdx[b.idx];
          if (row == null) continue;
          final sub =
              row.putIfAbsent('sub', () => <String, dynamic>{})
                  as Map<String, dynamic>;
          if (tl.support != null) {
            sub['trend_support_price_$dkn'] = tl.support;
          }
          if (tl.resistance != null) {
            sub['trend_resist_price_$dkn'] = tl.resistance;
          }
        }
      }

      // 均线 / 通道 / 背驰：显示层 0..chartMaxKn（K0原生；K1+=structure kn-1）
      final meanMaxD = maxLevel + 1;
      for (var dkn = 0; dkn <= meanMaxD; dkn++) {
        final means = mathFreezeStore?.mean(dkn) ??
            computeMeanSeriesForLevel(
              displayKn: dkn,
              bars: bars,
              levels: levels,
              periods: trendModelConfig.meanPeriods,
              asOf: asOf,
            );
        final chans = mathFreezeStore?.channel(dkn) ??
            computeChannelSeriesForLevel(
              displayKn: dkn,
              bars: bars,
              levels: levels,
              periods: trendModelConfig.channelPeriods,
              asOf: asOf,
            );
        for (final b in windowBars) {
          if (asOf != null && b.idx > asOf) continue;
          final row = byIdx[b.idx];
          if (row == null) continue;
          final sub =
              row.putIfAbsent('sub', () => <String, dynamic>{})
                  as Map<String, dynamic>;
          final meanParts = <String>[];
          for (final t in (means.keys.toList()..sort())) {
            final series = means[t]!;
            if (b.idx >= 0 && b.idx < series.length && series[b.idx] != null) {
              final v = series[b.idx]!;
              sub['mean_${dkn}_$t'] = v;
              meanParts.add('$t:${v.toStringAsFixed(2)}');
            }
          }
          if (meanParts.isNotEmpty) {
            sub['mean_text_$dkn'] = meanParts.join(' ');
          }
          final chanParts = <String>[];
          for (final t in (chans.keys.toList()..sort())) {
            final pair = chans[t]!;
            final hi = b.idx < pair.max.length ? pair.max[b.idx] : null;
            final lo = b.idx < pair.min.length ? pair.min[b.idx] : null;
            if (hi != null) sub['channel_max_${dkn}_$t'] = hi;
            if (lo != null) sub['channel_min_${dkn}_$t'] = lo;
            if (hi != null || lo != null) {
              chanParts.add(
                '$t:${hi != null ? hi.toStringAsFixed(2) : "-"}/'
                '${lo != null ? lo.toStringAsFixed(2) : "-"}',
              );
            }
          }
          if (chanParts.isNotEmpty) {
            sub['channel_text_$dkn'] = chanParts.join(' ');
          }
        }
      }

      // MACD/BOLL/RSI/KDJ/Demark：优先读会话冻结仓
      final displayTrack = displayTrackOverride ??
          DisplayTrackComputer(
        bars: bars,
        levels: levels,
        barFeatures: barFeatures,
        combineFrames: combineFrames,
        k1CombineFrames: k1CombineFrames,
        segAsOf: asOf,
        subWindow: subWindow,
        earlyDynamicUnit: earlyDynamicUnit,
        preFirstFractalMode: preFirstFractalMode,
        truncationCheck: truncationCheck,
      );
      for (var dkn = 0; dkn <= maxLevel; dkn++) {
        final classicFrozenMacd = mathFreezeStore?.macd(dkn);
        final classicFrozenBoll = mathFreezeStore?.boll(dkn);
        final classicFrozenDon = mathFreezeStore?.donchian(dkn);
        final classicFrozenRsi = mathFreezeStore?.rsi(dkn);
        final classicFrozenKdj = mathFreezeStore?.kdj(dkn);
        final classic = (classicFrozenMacd != null &&
                classicFrozenBoll != null &&
                classicFrozenDon != null &&
                classicFrozenRsi != null &&
                classicFrozenKdj != null)
            ? (
                macd: classicFrozenMacd,
                boll: classicFrozenBoll,
                donchian: classicFrozenDon,
                rsi: classicFrozenRsi,
                kdj: classicFrozenKdj,
              )
            : computeClassicMathForLevel(
                displayKn: dkn,
                bars: bars,
                levels: levels,
                config: mathIndicatorConfig,
                asOf: asOf,
              );
        final demark =
            mathFreezeStore?.demark(dkn) ??
            computeDemarkForLevel(
              displayKn: dkn,
              bars: bars,
              levels: levels,
              config: mathIndicatorConfig,
              asOf: asOf,
            );
        // 回归通道不读冻结仓：基准=父层连线最后一段，随父层端点实时重算
        final hasParentLevel = levels.any((lv) => lv.level == dkn + 1);
        final historyForRegress = judgmentHistoryByKn[dkn + 1];
        final liveJudge = historyForRegress != null &&
                historyForRegress.isNotEmpty
            ? (asOf == null
                ? historyForRegress
                : [
                    for (final e in historyForRegress)
                      if (e.x <= asOf) e,
                  ])
            : collectFractalJudgmentEvents(
                kn: dkn + 1,
                bars: bars,
                levels: levels,
                barFeatures: barFeatures,
                asOf: asOf,
                truncationCheck: truncationCheck,
              );
        final RegressionChannelK0Series regress;
        if (!hasParentLevel) {
          regress = RegressionChannelK0Series(
            mid: const <double?>[],
            up: const <double?>[],
            down: const <double?>[],
          );
        } else {
          final frames = displayTrack.displayFrames(dkn + 1);
          final units = displayTrack.poleUnitsOfLevel(dkn + 1);
          regress = computeRegressionChannelForLevel(
            displayKn: dkn,
            bars: bars,
            levels: levels,
            barFeatures: barFeatures,
            liveJudgments: liveJudge,
            k: mathIndicatorConfig.regressK,
            asOf: asOf,
            displayFrames: frames,
            poleUnits: units,
            windowStart: windowed ? winLo : null,
            windowEnd: windowed ? winHi : null,
          );
        }
        // 回归通道历史轨迹（逐柱「当时那一段」）：与十字同一入口，
        // 末态视图逐柱现算（不冻结）；回看早于末根时只算当前段，避免 O(n²) 卡顿。
        final fullView = asOf == null || asOf >= bars.length - 1;
        RegressionChannelHistory? regressHist;
        if (fullView && bars.isNotEmpty) {
          regressHist = computeRegressionChannelHistoryFast(
            displayKn: dkn,
            bars: bars,
            levels: levels,
            k: mathIndicatorConfig.regressK,
            displayFrames: displayTrack.displayFrames(dkn + 1),
            poleUnits: displayTrack.poleUnitsOfLevel(dkn + 1),
            judgmentEvents: liveJudge,
            barFeatures: barFeatures,
            truncationCheck: truncationCheck,
            preFirstFractalMode: preFirstFractalMode,
            windowStart: windowed ? winLo : null,
            windowEnd: windowed ? winHi : null,
          );
        }
        for (final b in windowBars) {
          if (asOf != null && b.idx > asOf) continue;
          final i = b.idx;
          final row = byIdx[b.idx];
          if (row == null) continue;
          final sub =
              row.putIfAbsent('sub', () => <String, dynamic>{})
                  as Map<String, dynamic>;
          if (i >= 0 && i < classic.macd.dif.length) {
            final dif = classic.macd.dif[i];
            final dea = classic.macd.dea[i];
            final hist = classic.macd.macd[i];
            if (dif != null) sub['macd_dif_$dkn'] = dif;
            if (dea != null) sub['macd_dea_$dkn'] = dea;
            if (hist != null) sub['macd_hist_$dkn'] = hist;
          }
          if (i >= 0 && i < classic.boll.mid.length) {
            final mid = classic.boll.mid[i];
            final up = classic.boll.up[i];
            final down = classic.boll.down[i];
            if (mid != null) sub['boll_mid_$dkn'] = mid;
            if (up != null) sub['boll_up_$dkn'] = up;
            if (down != null) sub['boll_down_$dkn'] = down;
          }
          if (i >= 0 && i < classic.donchian.mid.length) {
            final mid = classic.donchian.mid[i];
            final up = classic.donchian.up[i];
            final down = classic.donchian.down[i];
            if (mid != null) sub['donchian_mid_$dkn'] = mid;
            if (up != null) sub['donchian_up_$dkn'] = up;
            if (down != null) sub['donchian_down_$dkn'] = down;
          }
          if (i >= 0 && i < regress.mid.length) {
            final mid = regress.mid[i];
            final up = regress.up[i];
            final down = regress.down[i];
            if (mid != null) {
              sub['regress_mid_$dkn'] = mid;
              if (regress.basisX1 != null) {
                sub['regress_span_$dkn'] = regress.basisX1!;
              }
            }
            if (up != null) sub['regress_up_$dkn'] = up;
            if (down != null) sub['regress_down_$dkn'] = down;
          }
          final rh = regressHist;
          if (rh != null) {
            final hm = rh.mid[i];
            if (hm != null) {
              sub['regress_hist_mid_$dkn'] = hm;
              final hu = rh.up[i];
              final hd = rh.down[i];
              if (hu != null) sub['regress_hist_up_$dkn'] = hu;
              if (hd != null) sub['regress_hist_down_$dkn'] = hd;
              sub['regress_hist_span_$dkn'] = rh.span[i];
            }
          }
          if (i >= 0 && i < classic.rsi.length) {
            final rsi = classic.rsi[i];
            if (rsi != null) sub['rsi_$dkn'] = rsi;
          }
          if (i >= 0 && i < classic.kdj.k.length) {
            final k = classic.kdj.k[i];
            final d = classic.kdj.d[i];
            final j = classic.kdj.j[i];
            if (k != null) sub['kdj_k_$dkn'] = k;
            if (d != null) sub['kdj_d_$dkn'] = d;
            if (j != null) sub['kdj_j_$dkn'] = j;
          }
          if (i >= 0 && i < demark.marksAt.length) {
            final marks = demark.marksAt[i];
            if (marks != null && marks.isNotEmpty) {
              // tip 仍用字符串汇总；ML 用 demark_marks 结构化数组
              sub['demark_text_$dkn'] = formatDemarkMarks(marks);
              sub['demark_marks_$dkn'] = [
                for (final m in marks)
                  {
                    // 0=setup, 1=countdown, 2=complete
                    'type': m.type == 'setup'
                        ? 0
                        : (m.type == 'countdown' ? 1 : 2),
                    'dir': m.dir, // +1卖向 / -1买向
                    'idx': m.idx,
                  },
              ];
            }
          }
        }

        // 背驰：优先读冻结仓；无仓再现场算（本层力度）
        final frozenDiver = diverFreezeStore?.level(dkn);
        final diverMap = frozenDiver != null
            ? truncateDivergenceMap(frozenDiver, bars.length, asOf: asOf)
            : computeDivergenceForLevel(
                displayKn: dkn,
                bars: bars,
                levels: levels,
                zsK0Frames: zsK0Frames,
                config: mathIndicatorConfig,
                asOf: asOf,
                mathFreezeStore: mathFreezeStore,
              );
        for (final algo in DivergenceAlgoMeta.all) {
          final series = diverMap[algo];
          if (series == null) continue;
          for (final b in windowBars) {
            if (asOf != null && b.idx > asOf) continue;
            final i = b.idx;
            final row = byIdx[i];
            if (row == null) continue;
            final sub =
                row.putIfAbsent('sub', () => <String, dynamic>{})
                    as Map<String, dynamic>;
            if (i >= 0 && i < series.inAt.length) {
              final vin = series.inAt[i];
              final vout = series.outAt[i];
              final vr = series.ratioAt[i];
              final vf = series.diverAt[i];
              if (vin != null) {
                sub[diverFeatureKey(algo, 'in', dkn)] = vin;
              }
              if (vout != null) {
                sub[diverFeatureKey(algo, 'out', dkn)] = vout;
              }
              if (vr != null) {
                sub[diverFeatureKey(algo, 'ratio', dkn)] = vr;
              }
              sub[diverFeatureKey(algo, 'flag', dkn)] = vf;
            }
          }
        }
      }
    }

    // ML/十字同源：把中枢框写入 sub（bar_features 本身无 zs/BS；BS 已由会话历史写入）
    _writeZsFeaturesIntoSub(
      byIdx: byIdx,
      bars: bars,
      asOf: asOf,
      zsK0Frames: zsK0Frames,
      levels: levels,
      windowStart: windowed ? winLo : null,
      windowEnd: windowed ? winHi : null,
    );

    // tip 上界：入参与会话观察到的更高类取 max（至少 9）
    var bsClassHi = maxBsClass < 3 ? 3 : maxBsClass;
    final observed = maxBuyNClassObserved(
      buyNHistoryByKn: buyNHistoryByKn,
      sellNHistoryByKn: sellNHistoryByKn,
    );
    if (observed > bsClassHi) bsClassHi = observed;
    if (bsClassHi < 9) bsClassHi = 9;
    return BarFeatureLookup._(
      byIdx: byIdx,
      totalLevels: levels.length,
      zsAfterK0: zsAfterK0,
      knZsAfterKn: knZsAfterKn,
      maxBsClass: bsClassHi,
    );
  }

  /// 将盖住该 K0 的中枢 high/low/sure 写入 sub（K0=zsK0；Kn=frame.level 显示号）
  static void _writeZsFeaturesIntoSub({
    required Map<int, Map<String, dynamic>> byIdx,
    required List<KlineBar> bars,
    required int? asOf,
    required List<ZSFrame> zsK0Frames,
    required List<LevelBundle> levels,
    int? windowStart,
    int? windowEnd,
  }) {
    void paintFrame(ZSFrame f, int kn) {
      final lo = windowStart != null && f.x1 < windowStart ? windowStart : f.x1;
      final hi = windowEnd != null && f.x2 > windowEnd ? windowEnd : f.x2;
      for (var x = lo; x <= hi; x++) {
        if (asOf != null && x > asOf) continue;
        final row = byIdx[x];
        if (row == null) continue;
        final sub = row.putIfAbsent('sub', () => <String, dynamic>{})
            as Map<String, dynamic>;
        sub['zs_high_$kn'] = f.high;
        sub['zs_low_$kn'] = f.low;
        sub['zs_sure_$kn'] = f.isSure ? 1 : 0;
        sub['zs_seq_$kn'] = f.seq;
      }
    }

    for (final f in zsK0Frames) {
      paintFrame(f, 0);
    }
    for (final lv in levels) {
      for (final f in lv.zsFrames) {
        // 帧上 level=显示中枢号（structure+1）；与副图/主图同号
        final kn = f.level >= 0 ? f.level : (lv.level + 1);
        paintFrame(f, kn);
      }
    }
  }

  Map<String, dynamic>? operator [](int idx) => byIdx[idx];

  Map<String, dynamic>? at(int idx) => byIdx[idx];

  /// 星期中文 → w1..w7（周一=w1 … 周六=w6，周日=w7）。
  static String weekdayToW(String weekday) {
    const map = {
      '周一': 'w1',
      '周二': 'w2',
      '周三': 'w3',
      '周四': 'w4',
      '周五': 'w5',
      '周六': 'w6',
      '周日': 'w7',
    };
    return map[weekday] ?? weekday;
  }

  static String _fmtPrice(double v) => v.toStringAsFixed(2);

  static String _fmtVol(num vol) => vol == vol.roundToDouble()
      ? vol.toInt().toString()
      : vol.toStringAsFixed(2);

  /// Demark 单标记文案：S1…S9 / C1…C13 / 德马克买|德马克卖
  static String formatDemarkMark(DemarkMark m) {
    if (m.type == 'complete') {
      return m.dir < 0 ? '德马克买' : '德马克卖';
    }
    final prefix = m.type == 'setup' ? 'S' : 'C';
    return '$prefix${m.idx}';
  }

  /// Demark 标记文案：多标记空格拼接（十字 tip）。
  static String formatDemarkMarks(List<DemarkMark> marks) {
    return orderDemarkMarksForPaint(marks).map(formatDemarkMark).join(' ');
  }

  /// setup → countdown → 完成信号（同 K0 多标记上下排）。
  static List<DemarkMark> orderDemarkMarksForPaint(List<DemarkMark> marks) {
    int rank(String t) {
      if (t == 'setup') return 0;
      if (t == 'countdown') return 1;
      return 2;
    }

    final out = List<DemarkMark>.from(marks);
    out.sort((a, b) {
      final c = rank(a.type).compareTo(rank(b.type));
      if (c != 0) return c;
      return a.idx.compareTo(b.idx);
    });
    return out;
  }

  /// VOL/笔数 B/S/G 片段（G=gray）；经 boxNumInString 后为 B【】/S【】/G【】。
  static String _fmtBsg({required num b, required num s, required num g}) =>
      'B${_fmtVol(b)}/S${_fmtVol(s)}/G${_fmtVol(g)}';

  /// OHLC 独立；成交量另起「Kn成交量」行（B/S/G）。
  static String _fmtOhlc({
    required double open,
    required double high,
    required double low,
    required double close,
  }) {
    return 'O${_fmtPrice(open)}/H${_fmtPrice(high)}/L${_fmtPrice(low)}/C${_fmtPrice(close)}';
  }

  /// 同层类别块用 `-。-` 拼接；层末不挂尾分隔（下一层只用 ===）。
  static List<CrosshairTooltipRow> _joinCategories(
      List<List<CrosshairTooltipRow>> cats) {
    final nonempty = [for (final c in cats) if (c.isNotEmpty) c];
    final out = <CrosshairTooltipRow>[];
    for (var i = 0; i < nonempty.length; i++) {
      if (i > 0) out.add(const CrosshairTooltipRow.starSeparator());
      out.addAll(nonempty[i]);
    }
    return out;
  }

  ({num b, num s, num g}) _volBsg(Map? sub, int kn, {num? totalFallback}) {
    final b = (sub?['buy_volume_$kn'] as num?) ?? 0;
    final s = (sub?['sell_volume_$kn'] as num?) ?? 0;
    final g = (sub?['gray_volume_$kn'] as num?) ?? 0;
    if (b == 0 && s == 0 && g == 0 && totalFallback != null) {
      return (b: 0, s: 0, g: totalFallback);
    }
    return (b: b, s: s, g: g);
  }

  ({num b, num s, num g}) _tickBsg(Map? sub, int kn) {
    return (
      b: (sub?['buy_tick_count_$kn'] as num?) ?? 0,
      s: (sub?['sell_tick_count_$kn'] as num?) ?? 0,
      g: (sub?['gray_tick_count_$kn'] as num?) ?? 0,
    );
  }

  static List<CrosshairTooltipRow> _peakCategoryRows(
    String prefix,
    List<ProfilePeakRow> peaks,
  ) {
    if (peaks.isEmpty) return const [];
    return [
      for (final p in peaks)
        CrosshairTooltipRow.kv(p.label(prefix), p.valueText()),
    ];
  }

  /// 十字线主 tooltip 结构化行（表格渲染用）。
  /// 应显尽显：不按副图/主图勾选过滤；层内用 `-。-`，层间只用 `===`。
  /// [chipPeaks]/[tickPeaks] 仅 K0：筹码峰 / 笔数峰动态名。
  List<CrosshairTooltipRow> crosshairTooltipRows(
    int idx, {
    required String timePart,
    Set<SubChartIndicator> subIndicators = const {},
    List<ProfilePeakRow> chipPeaks = const [],
    List<ProfilePeakRow> tickPeaks = const [],
    List<CrosshairTooltipRow> baiduRows = const [],
    List<CrosshairTooltipRow> marginRows = const [],
    List<CrosshairTooltipRow> billboardRows = const [],
    List<CrosshairTooltipRow> baiduAllRows = const [],
    List<CrosshairTooltipRow> eastmoneyRows = const [],
    List<CrosshairTooltipRow> tvRows = const [],
  }) {
    final row = byIdx[idx];
    if (row == null) return const [];

    final weekday = weekdayToW(row['weekday'] as String? ?? '-');
    final mergeInner = row['merge_inner_seq'] ?? 0;
    final mergeBoxSeq = row['merge_box_seq'] ?? 0;

    final open = (row['open'] as num?)?.toDouble() ?? 0;
    final high = (row['high'] as num?)?.toDouble() ?? 0;
    final low = (row['low'] as num?)?.toDouble() ?? 0;
    final close = (row['close'] as num?)?.toDouble() ?? 0;
    final subMap = row['sub'] is Map ? row['sub'] as Map : null;
    final vol0 = (subMap?['volume_0'] as num?) ?? ((row['volume'] as num?) ?? 0);
    final vBsg = _volBsg(subMap, 0, totalFallback: vol0);
    final tBsg = _tickBsg(subMap, 0);
    final combineHigh = (row['combine_high'] as num?)?.toDouble() ?? high;
    final combineLow = (row['combine_low'] as num?)?.toDouble() ?? low;
    final rangeHigh = (row['combine_range_high'] as num?)?.toDouble();
    final rangeLow = (row['combine_range_low'] as num?)?.toDouble();

    // 原始K分型确认（=k0_confirms）；仅 ±1 显示，截断加"(截断)"，未确认为 0
    var combineFxConfirm = '0';
    final k0Confirm = row['k0_confirm'];
    if (k0Confirm is Map) {
      final v = k0Confirm['value'];
      if (v is num && (v == 1 || v == -1)) {
        combineFxConfirm = k0Confirm['truncated'] == true ? '$v(截断)' : '$v';
      }
    }
    // 方案B：K0分型判断与副图 kn=0 同源
    var combineFxJudge = '0';
    final fx0 = subMap?['fractal_judgment_0'];
    if (fx0 == 'TOP') {
      combineFxJudge =
          subMap?['fractal_judgment_trunc_0'] == true ? '-1(截断)' : '-1';
    } else if (fx0 == 'BOTTOM') {
      combineFxJudge =
          subMap?['fractal_judgment_trunc_0'] == true ? '1(截断)' : '1';
    }

    final k0Core = <CrosshairTooltipRow>[
      CrosshairTooltipRow.kv('K0 idx', CrosshairTooltipRow.boxNum(row['idx'])),
      CrosshairTooltipRow.kv(
        'K0',
        CrosshairTooltipRow.boxNumInString(_fmtOhlc(
          open: open,
          high: high,
          low: low,
          close: close,
        )),
      ),
      CrosshairTooltipRow.kv(
        'K0成交量',
        CrosshairTooltipRow.boxNumInString(
            _fmtBsg(b: vBsg.b, s: vBsg.s, g: vBsg.g)),
      ),
      CrosshairTooltipRow.kv(
        'K0笔数',
        CrosshairTooltipRow.boxNumInString(
            _fmtBsg(b: tBsg.b, s: tBsg.s, g: tBsg.g)),
      ),
    ];
    final k0Merge = <CrosshairTooltipRow>[
      ..._mergeRows(
        label: 'K0合并',
        gg: rangeHigh ?? combineHigh,
        dd: rangeLow ?? combineLow,
        mg: _frameBox(row['combine'], fallback: combineHigh),
        md: _frameBox(row['combine'], fallback: combineLow, useLow: true),
      ),
      CrosshairTooltipRow.kv(
          'K0合并K0 idx', CrosshairTooltipRow.boxNum(mergeInner)),
      CrosshairTooltipRow.kv('K0合并 idx',
          mergeBoxSeq >= 0 ? CrosshairTooltipRow.boxNum(mergeBoxSeq) : '未成框'),
      CrosshairTooltipRow.kv(
          'K0分型确认', CrosshairTooltipRow.boxNum(combineFxConfirm)),
      CrosshairTooltipRow.kv(
          'K0分型判断', CrosshairTooltipRow.boxNum(combineFxJudge)),
    ];
    // subIndicators 参数保留兼容；显示侧忽略勾选，按层应显尽显
    final k0Cats = _levelCategoryExtras(idx, 0);
    final chipPeakRows = _peakCategoryRows('K0筹码峰', chipPeaks);
    final tickPeakRows = _peakCategoryRows('K0笔数峰', tickPeaks);

    final out = <CrosshairTooltipRow>[
      CrosshairTooltipRow.kv('日期时间', '$timePart     $weekday'),
      const CrosshairTooltipRow.separator(),
      ..._joinCategories([
        k0Core,
        chipPeakRows,
        tickPeakRows,
        k0Merge,
        zsAfterK0,
        baiduRows,
        baiduAllRows,
        marginRows,
        billboardRows,
        eastmoneyRows,
        tvRows,
        k0Cats.fxExtra,
        k0Cats.bs,
        k0Cats.divergence,
        k0Cats.ratioRhythm,
        k0Cats.otherMath,
      ]),
      ..._levelBlockRows(idx),
    ];
    return out;
  }

  /// 扁平字符串列表（测试/历史快照兼容）。
  List<String> crosshairTooltipLines(int idx, {required String timePart}) {
    return crosshairTooltipRows(idx, timePart: timePart).map((e) => e.flat).toList();
  }

  List<String> crosshairSubLines(int idx, Set<SubChartIndicator> active) {
    return crosshairSubRows(idx, active).map((e) => e.flat).toList();
  }

  List<CrosshairTooltipRow> crosshairSubRows(
    int idx,
    Set<SubChartIndicator> active,
  ) {
    final row = byIdx[idx];
    if (row == null) return const [];
    final sub = row['sub'];
    if (sub is! Map || sub.isEmpty) return const [];

    final lines = <CrosshairTooltipRow>[];
    void add(String label, dynamic v) {
      if (v == null) return;
      lines.add(CrosshairTooltipRow.kv(label, '$v'));
    }

    for (final ind in active) {
      if (ind.kind == SubIndicatorKind.volume) {
        final key = 'volume_${ind.kn}';
        if (sub.containsKey(key)) {
          add(ind.label, sub[key]);
        } else if (ind.kn <= 0) {
          // 回退：旧 volume 字段
          add(ind.label, sub['volume'] ?? row['volume']);
        }
      }
      // Kn笔数：优先真实 tick_count（Rust 第4列求和）；无则回退买笔数标记不显示
      if (ind.kind == SubIndicatorKind.tickCount) {
        final key = 'tick_count_${ind.kn}';
        if (sub.containsKey(key)) {
          final v = sub[key];
          add(ind.label, v);
        }
      }
      // 筹码已迁设置面板控制（仅K0），不走副图读数
      if (ind.kind == SubIndicatorKind.fractalConfirm) {
        dynamic v;
        var truncated = false;
        // 方案B：kn==0→k0；kn≥1→level_confirms[kn]
        if (ind.kn == 0) {
          v = sub['k0_confirm_value'];
          final bc = row['k0_confirm'];
          if (bc is Map) truncated = bc['truncated'] == true;
        } else {
          final confirms = row['level_confirms'];
          if (confirms is Map && confirms.containsKey(ind.kn)) {
            final c = confirms[ind.kn];
            if (c is LevelConfirm) {
              v = c.value;
              truncated = c.truncated;
            } else if (c is Map) {
              v = c['value'];
              truncated = c['truncated'] == true;
            }
          }
        }
        add(ind.label, v == null ? '0' : (truncated ? '$v(截断)' : '$v'));
      }
      if (ind.kind == SubIndicatorKind.fractalJudgment) {
        final fx = sub['fractal_judgment_${ind.kn}'];
        // 与主 tooltip K 块同口径：TOP→-1，BOTTOM→+1，未确认(UNKNOWN)→0；
        // 截断加"(截断)"。使副图 tooltip 行 / 副图读数框 与主 K 块一致（不再用 TOP/BOTTOM 串）。
        String v;
        if (fx == 'TOP') {
          v = '-1';
        } else if (fx == 'BOTTOM') {
          v = '1';
        } else {
          v = '0';
        }
        final truncated = sub['fractal_judgment_trunc_${ind.kn}'] == true;
        add(ind.label, truncated ? '$v(截断)' : v);
      }
      if (ind.kind == SubIndicatorKind.zsConfirm) {
        add(ind.label, sub['zs_confirm_${ind.kn}'] ?? 0);
      }
      if (ind.kind == SubIndicatorKind.zsJudgment) {
        add(ind.label, sub['zs_judgment_${ind.kn}'] ?? 0);
      }
      if (ind.kind == SubIndicatorKind.fractalPeakDist) {
        // 方案B：kn==0 优先 feat；kn≥1 读 fractal_peak_dist_{kn}
        if (ind.kn == 0) {
          add(ind.label, sub['fractal_peak_dist_0'] ?? sub['fractal_peak_dist']);
        } else if (sub.containsKey('fractal_peak_dist_${ind.kn}')) {
          add(ind.label, sub['fractal_peak_dist_${ind.kn}']);
        }
      }
      if (ind.kind == SubIndicatorKind.truncation) {
        // 方案B：kn==0 只读 k0_confirm；kn≥1 读 level_confirms[kn]
        dynamic v;
        if (ind.kn == 0) {
          final bc = row['k0_confirm'];
          if (bc is Map && bc['truncated'] == true) {
            v = bc['value'];
          }
        } else {
          final confirms = row['level_confirms'];
          if (confirms is Map && confirms.containsKey(ind.kn)) {
            final c = confirms[ind.kn];
            if (c is LevelConfirm && c.truncated) {
              v = c.value;
            } else if (c is Map && c['truncated'] == true) {
              v = c['value'];
            }
          }
        }
        add(ind.label, v);
      }
      if (ind.kind == SubIndicatorKind.buy1) {
        final buy = sub['buy1_${ind.kn}'];
        final sell = sub['sell1_${ind.kn}'];
        if (buy != null || sell != null) {
          final parts = <String>[
            if (buy != null) '$buy',
            if (sell != null) '$sell',
          ];
          add(ind.label, parts.join(' '));
        } else {
          add(ind.label, null);
        }
      }
      if (ind.kind == SubIndicatorKind.buy2) {
        final buy = sub['buy2_${ind.kn}'];
        final sell = sub['sell2_${ind.kn}'];
        if (buy != null || sell != null) {
          final parts = <String>[
            if (buy != null) '$buy',
            if (sell != null) '$sell',
          ];
          add(ind.label, parts.join(' '));
        } else {
          add(ind.label, null);
        }
      }
      if (ind.kind == SubIndicatorKind.buyN) {
        final cls = ind.bsClass ?? 3;
        final buy = sub['buyN_${ind.kn}_$cls'];
        final sell = sub['sellN_${ind.kn}_$cls'];
        if (buy != null || sell != null) {
          final parts = <String>[
            if (buy != null) '$buy',
            if (sell != null) '$sell',
          ];
          add(ind.label, parts.join(' '));
        } else {
          add(ind.label, null);
        }
      }
      if (ind.kind == SubIndicatorKind.adjacentRatio) {
        final v = sub['adjacent_ratio_${ind.kn}'];
        if (v is num) {
          add(ind.label, v.toStringAsFixed(3));
        } else {
          add(ind.label, '0');
        }
      }
      if (ind.kind == SubIndicatorKind.lineSlope) {
        final v = sub['line_slope_${ind.kn}'];
        if (v is num) {
          add(ind.label, v.toStringAsFixed(4));
        } else {
          add(ind.label, '0');
        }
      }
      if (ind.kind == SubIndicatorKind.macd) {
        final dif = sub['macd_dif_${ind.kn}'];
        final dea = sub['macd_dea_${ind.kn}'];
        final hist = sub['macd_hist_${ind.kn}'];
        if (dif is num || dea is num || hist is num) {
          final parts = <String>[
            if (dif is num) 'DIF${dif.toStringAsFixed(3)}',
            if (dea is num) 'DEA${dea.toStringAsFixed(3)}',
            if (hist is num) 'MACD${hist.toStringAsFixed(3)}',
          ];
          add(ind.label, parts.join('/'));
        } else {
          add(ind.label, '0');
        }
      }
      if (ind.kind == SubIndicatorKind.rsi) {
        final v = sub['rsi_${ind.kn}'];
        add(ind.label, v is num ? v.toStringAsFixed(2) : '0');
      }
      if (ind.kind == SubIndicatorKind.divergence && ind.diverAlgo != null) {
        final algo = ind.diverAlgo!;
        final vin = sub[diverFeatureKey(algo, 'in', ind.kn)];
        final vout = sub[diverFeatureKey(algo, 'out', ind.kn)];
        final vr = sub[diverFeatureKey(algo, 'ratio', ind.kn)];
        final vf = sub[diverFeatureKey(algo, 'flag', ind.kn)];
        if (vin is num || vout is num || vr is num || vf is num) {
          final parts = <String>[
            if (vin is num) 'in${vin.toStringAsFixed(4)}',
            if (vout is num) 'out${vout.toStringAsFixed(4)}',
            if (vr is num) 'r${vr.toStringAsFixed(4)}',
            'd${vf is num ? vf.toInt() : 0}',
          ];
          add(ind.label, parts.join('/'));
        } else {
          add(ind.label, '0');
        }
      }
      if (ind.kind == SubIndicatorKind.kdj) {
        final k = sub['kdj_k_${ind.kn}'];
        final d = sub['kdj_d_${ind.kn}'];
        final j = sub['kdj_j_${ind.kn}'];
        if (k is num || d is num || j is num) {
          final parts = <String>[
            if (k is num) 'K${k.toStringAsFixed(2)}',
            if (d is num) 'D${d.toStringAsFixed(2)}',
            if (j is num) 'J${j.toStringAsFixed(2)}',
          ];
          add(ind.label, parts.join('/'));
        } else {
          add(ind.label, '0');
        }
      }
      final chipKind = _chenhaoReadoutKind(ind.kind);
      if (chipKind != null) {
        add(ind.label, chenhaoReadout(chipKind, sub) ?? '无');
      }
    }
    return lines;
  }

  /// Kn 块（K1=K0连线，K2=K1连线，…）；每层前仅 `===`（不挂类别尾分隔）。
  List<CrosshairTooltipRow> _levelBlockRows(int idx) {
    final row = byIdx[idx];
    if (row == null) return const [];

    final snaps = row['levels'];
    final confirms = row['level_confirms'];
    final sub = row['sub'];
    final snapList = snaps is List<LevelSnap> ? snaps : const <LevelSnap>[];
    final total = totalLevels > snapList.length ? totalLevels : snapList.length;
    final subMap = sub is Map ? sub : null;

    final lines = <CrosshairTooltipRow>[];
    // 方案B：Kn块 n=1..；snap.level==n-1；分型确认/判断键=structure n（Kn连线）
    for (var n = 1; n <= total; n++) {
      LevelSnap? snap;
      for (final s in snapList) {
        if (s.level == n - 1) {
          snap = s;
          break;
        }
      }
      int? confirmVal;
      var confirmTruncated = false;
      if (confirms is Map) {
        final v = confirms[n];
        if (v is LevelConfirm && (v.value == 1 || v.value == -1)) {
          confirmVal = v.value;
          confirmTruncated = v.truncated;
        }
      }
      int? judgeVal;
      var judgeTruncated = false;
      final fx = subMap?['fractal_judgment_$n'];
      if (fx == 'TOP') {
        judgeVal = -1;
      } else if (fx == 'BOTTOM') {
        judgeVal = 1;
      }
      if (judgeVal != null) {
        judgeTruncated = subMap?['fractal_judgment_trunc_$n'] == true;
      }
      final knVol = (subMap?['volume_$n'] as num?) ?? snap?.unitVolume;
      final vBsg = _volBsg(subMap, n, totalFallback: knVol);
      final tBsg = _tickBsg(subMap, n);
      lines.add(const CrosshairTooltipRow.separator());
      final box = row['combine_box_$n'];
      final cats = _levelCategoryExtras(idx, n);
      lines.addAll(_levelBlockRowsFor(
        n,
        snap,
        confirmVal,
        confirmTruncated,
        judgeVal,
        judgeTruncated,
        buyVol: vBsg.b,
        sellVol: vBsg.s,
        grayVol: vBsg.g,
        buyTick: tBsg.b,
        sellTick: tBsg.s,
        grayTick: tBsg.g,
        combineBoxHigh: _frameBox(box, fallback: snap?.combineHigh ?? 0),
        combineBoxLow:
            _frameBox(box, fallback: snap?.combineLow ?? 0, useLow: true),
        gg: (row['combine_range_high_$n'] as num?)?.toDouble(),
        dd: (row['combine_range_low_$n'] as num?)?.toDouble(),
        fxExtra: cats.fxExtra,
        bs: cats.bs,
        divergence: cats.divergence,
        ratioRhythm: cats.ratioRhythm,
        otherMath: cats.otherMath,
      ));
    }
    return lines;
  }

  /// 兼容旧调用：扁平 Kn 行。
  List<String> crosshairLevelLines(int idx) {
    return _levelBlockRows(idx)
        .where((e) => !e.isSeparator)
        .map((e) => e.flat)
        .toList();
  }

  List<CrosshairTooltipRow> _levelBlockRowsFor(
    int n,
    LevelSnap? snap,
    int? confirmVal,
    bool confirmTruncated,
    int? judgeVal,
    bool judgeTruncated, {
    required num buyVol,
    required num sellVol,
    required num grayVol,
    required num buyTick,
    required num sellTick,
    required num grayTick,
    double? combineBoxHigh,
    double? combineBoxLow,
    double? gg,
    double? dd,
    List<CrosshairTooltipRow> fxExtra = const [],
    List<CrosshairTooltipRow> bs = const [],
    List<CrosshairTooltipRow> divergence = const [],
    List<CrosshairTooltipRow> ratioRhythm = const [],
    List<CrosshairTooltipRow> otherMath = const [],
  }) {
    final label = 'K$n';
    final confirmText = confirmVal == null
        ? '0'
        : (confirmTruncated ? '$confirmVal(截断)' : '$confirmVal');
    final judgeText = judgeVal == null
        ? '0'
        : (judgeTruncated ? '$judgeVal(截断)' : '$judgeVal');

    final List<CrosshairTooltipRow> core;
    final List<CrosshairTooltipRow> merge;
    if (snap == null || snap.unitIdx == null) {
      core = [
        CrosshairTooltipRow.kv('$label idx', '首K$n确认前'),
        CrosshairTooltipRow.kv(label, '—'),
        CrosshairTooltipRow.kv(
          '$label成交量',
          CrosshairTooltipRow.boxNumInString(
              _fmtBsg(b: buyVol, s: sellVol, g: grayVol)),
        ),
        CrosshairTooltipRow.kv(
          '$label笔数',
          CrosshairTooltipRow.boxNumInString(
              _fmtBsg(b: buyTick, s: sellTick, g: grayTick)),
        ),
      ];
      merge = [
        CrosshairTooltipRow.kv('$label合并', '—'),
        CrosshairTooltipRow.kv('$label合并$label idx', '—'),
        CrosshairTooltipRow.kv('$label合并 idx', '—'),
        CrosshairTooltipRow.kv(
            '$label分型确认', CrosshairTooltipRow.boxNum(confirmText)),
        CrosshairTooltipRow.kv(
            '$label分型判断', CrosshairTooltipRow.boxNum(judgeText)),
      ];
    } else {
      core = [
        CrosshairTooltipRow.kv(
            '$label idx', CrosshairTooltipRow.boxNum(snap.unitIdx)),
        CrosshairTooltipRow.kv(
          label,
          CrosshairTooltipRow.boxNumInString(_fmtOhlc(
            open: snap.unitOpen,
            high: snap.unitHigh,
            low: snap.unitLow,
            close: snap.unitClose,
          )),
        ),
        CrosshairTooltipRow.kv(
          '$label成交量',
          CrosshairTooltipRow.boxNumInString(
              _fmtBsg(b: buyVol, s: sellVol, g: grayVol)),
        ),
        CrosshairTooltipRow.kv(
          '$label笔数',
          CrosshairTooltipRow.boxNumInString(
              _fmtBsg(b: buyTick, s: sellTick, g: grayTick)),
        ),
      ];
      merge = [
        ..._mergeRows(
          label: '$label合并',
          gg: gg ?? snap.combineHigh,
          dd: dd ?? snap.combineLow,
          mg: combineBoxHigh ?? snap.combineHigh,
          md: combineBoxLow ?? snap.combineLow,
        ),
        CrosshairTooltipRow.kv('$label合并$label idx',
            CrosshairTooltipRow.boxNum(snap.mergeInnerSeq)),
        CrosshairTooltipRow.kv(
            '$label合并 idx',
            snap.mergeBoxSeq >= 0
                ? CrosshairTooltipRow.boxNum(snap.mergeBoxSeq)
                : '未成框'),
        CrosshairTooltipRow.kv(
            '$label分型确认', CrosshairTooltipRow.boxNum(confirmText)),
        CrosshairTooltipRow.kv(
            '$label分型判断', CrosshairTooltipRow.boxNum(judgeText)),
      ];
    }

    return _joinCategories([
      core,
      merge,
      knZsAfterKn[n] ?? const [],
      fxExtra,
      bs,
      divergence,
      ratioRhythm,
      otherMath,
    ]);
  }

  /// 层内其它类别：极点距/截断 | X类BS | 背驰 | 比例+节奏 | 其它指标（应显尽显，数值一律【】）。
  ({
    List<CrosshairTooltipRow> fxExtra,
    List<CrosshairTooltipRow> bs,
    List<CrosshairTooltipRow> divergence,
    List<CrosshairTooltipRow> ratioRhythm,
    List<CrosshairTooltipRow> otherMath,
  }) _levelCategoryExtras(int idx, int displayKn) {
    final empty = (
      fxExtra: const <CrosshairTooltipRow>[],
      bs: const <CrosshairTooltipRow>[],
      divergence: const <CrosshairTooltipRow>[],
      ratioRhythm: const <CrosshairTooltipRow>[],
      otherMath: const <CrosshairTooltipRow>[],
    );
    final row = byIdx[idx];
    if (row == null) return empty;
    final sub = row['sub'] is Map ? row['sub'] as Map : null;

    CrosshairTooltipRow kv(String label, String value) =>
        CrosshairTooltipRow.kv(label, value);

    // —— 极点距 / 截断 —— 方案B：键与 display 对齐
    final fxExtra = <CrosshairTooltipRow>[];
    dynamic peak;
    if (displayKn == 0) {
      peak = sub?['fractal_peak_dist_0'] ?? sub?['fractal_peak_dist'];
    } else {
      peak = sub == null ? null : sub['fractal_peak_dist_$displayKn'];
    }
    fxExtra.add(kv(
        'K$displayKn分型极点距', CrosshairTooltipRow.boxNum(peak ?? 0)));

    dynamic truncV;
    final confirms = row['level_confirms'];
    if (displayKn == 0) {
      final bc = row['k0_confirm'];
      if (bc is Map && bc['truncated'] == true) {
        truncV = bc['value'];
      }
    } else if (confirms is Map && confirms.containsKey(displayKn)) {
      final c = confirms[displayKn];
      if (c is LevelConfirm && c.truncated) {
        truncV = c.value;
      } else if (c is Map && c['truncated'] == true) {
        truncV = c['value'];
      }
    }
    fxExtra.add(
        kv('K$displayKn截断', CrosshairTooltipRow.boxNum(truncV ?? 0)));

    // —— X类BS（独立类别）——
    String bsVal(dynamic buy, dynamic sell) {
      if (buy == null && sell == null) return CrosshairTooltipRow.boxNum(0);
      final parts = <String>[
        if (buy != null) CrosshairTooltipRow.boxNum(buy),
        if (sell != null) CrosshairTooltipRow.boxNum(sell),
      ];
      return parts.join(' ');
    }

    final hi = maxBsClass < 3 ? 3 : maxBsClass;
    final bs = <CrosshairTooltipRow>[
      kv('K$displayKn一类BS',
          bsVal(sub?['buy1_$displayKn'], sub?['sell1_$displayKn'])),
      kv('K$displayKn二类BS',
          bsVal(sub?['buy2_$displayKn'], sub?['sell2_$displayKn'])),
      for (var cls = 3; cls <= hi; cls++)
        kv(
          'K$displayKn${bsClassChinese(cls)}类BS',
          bsVal(sub?['buyN_${displayKn}_$cls'],
              sub?['sellN_${displayKn}_$cls']),
        ),
    ];

    // —— 背驰（独立一类；12 算法）——
    final divergence = <CrosshairTooltipRow>[];
    for (final algo in DivergenceAlgoMeta.all) {
      final vin = sub?[diverFeatureKey(algo, 'in', displayKn)];
      final vout = sub?[diverFeatureKey(algo, 'out', displayKn)];
      final vr = sub?[diverFeatureKey(algo, 'ratio', displayKn)];
      final vf = sub?[diverFeatureKey(algo, 'flag', displayKn)];
      if (vin is num || vout is num || vr is num || vf is num) {
        final parts = <String>[
          if (vin is num) 'in${vin.toStringAsFixed(4)}',
          if (vout is num) 'out${vout.toStringAsFixed(4)}',
          if (vr is num) 'r${vr.toStringAsFixed(4)}',
          'd${vf is num ? vf.toInt() : 0}',
        ];
        divergence.add(kv(
          'K$displayKn背驰_${algo.labelSuffix}',
          CrosshairTooltipRow.boxNum(parts.join('/')),
        ));
      } else {
        divergence.add(kv(
          'K$displayKn背驰_${algo.labelSuffix}',
          CrosshairTooltipRow.boxNum(0),
        ));
      }
    }

    // —— 比例 + 节奏（独立一类；节奏按 0-0 动态多行）——
    final ratioRhythm = <CrosshairTooltipRow>[];
    final ar = sub?['adjacent_ratio_$displayKn'];
    ratioRhythm.add(kv(
      'K$displayKn比例',
      CrosshairTooltipRow.boxNum(
          ar is num ? ar.toStringAsFixed(3) : 0),
    ));
    final rhythmLines = sub?['step_rhythm_lines_$displayKn'];
    if (rhythmLines is List && rhythmLines.isNotEmpty) {
      for (final raw in rhythmLines) {
        if (raw is! Map) continue;
        final name = '${raw['label'] ?? '0-0'}';
        final v = raw['value'];
        final text = v is num ? v.toStringAsFixed(3) : '$v';
        ratioRhythm.add(kv(
          'K$displayKn节奏$name',
          CrosshairTooltipRow.boxNum(text),
        ));
      }
    } else {
      ratioRhythm.add(
          kv('K$displayKn节奏', CrosshairTooltipRow.boxNum(0)));
    }

    // —— 其它指标（均线/通道/斜率/延伸/Math/Demark）——
    final otherMath = <CrosshairTooltipRow>[];
    final slope = sub?['line_slope_$displayKn'];
    otherMath.add(kv(
      'K$displayKn连线斜率',
      CrosshairTooltipRow.boxNum(
          slope is num ? slope.toStringAsFixed(4) : 0),
    ));
    // 三极平行 / 顶底对弦 / 对弦平移线：延长线落到本根 K0 的价格
    final triple = sub?['fx_triple_price_$displayKn'];
    otherMath.add(kv(
      'K$displayKn三极平行线',
      CrosshairTooltipRow.boxNum(
          triple is num ? triple.toStringAsFixed(2) : 0),
    ));
    final qTop = sub?['fx_quad_top_price_$displayKn'];
    final qBot = sub?['fx_quad_bottom_price_$displayKn'];
    if (qTop is num || qBot is num) {
      final parts = <String>[
        if (qTop is num) '顶${qTop.toStringAsFixed(2)}',
        if (qBot is num) '底${qBot.toStringAsFixed(2)}',
      ];
      otherMath.add(kv(
        'K$displayKn顶底对弦线',
        CrosshairTooltipRow.boxNum(parts.join(' ')),
      ));
    } else {
      otherMath.add(
          kv('K$displayKn顶底对弦线', CrosshairTooltipRow.boxNum(0)));
    }
    final chordTranslated = sub?['fx_chord_translated_price_$displayKn'];
    otherMath.add(kv(
      'K$displayKn对弦平移线',
      CrosshairTooltipRow.boxNum(
          chordTranslated is num ? chordTranslated.toStringAsFixed(2) : 0),
    ));
    final wnmrBuy = sub?['wnmr_segment_buy_$displayKn'];
    final wnmrSell = sub?['wnmr_segment_sell_$displayKn'];
    final wnmrText = wnmrBuy is num
        ? '买 ${wnmrBuy.toStringAsFixed(2)}'
        : wnmrSell is num
            ? '卖 ${wnmrSell.toStringAsFixed(2)}'
            : '无';
    otherMath.add(kv(
      'K$displayKn无脑买入线段',
      CrosshairTooltipRow.boxNum(wnmrText),
    ));
    // 趋势线：支撑/压力延长线落到本根 K0 的价格
    final tSup = sub?['trend_support_price_$displayKn'];
    final tRes = sub?['trend_resist_price_$displayKn'];
    if (tSup is num || tRes is num) {
      final parts = <String>[
        if (tSup is num) '撑${tSup.toStringAsFixed(2)}',
        if (tRes is num) '压${tRes.toStringAsFixed(2)}',
      ];
      otherMath.add(kv(
        'K$displayKn趋势线',
        CrosshairTooltipRow.boxNum(parts.join(' ')),
      ));
    } else {
      otherMath.add(
          kv('K$displayKn趋势线', CrosshairTooltipRow.boxNum(0)));
    }
    final bottomSnug = sub?['fx_bottom_snug_price_$displayKn'];
    otherMath.add(kv(
      'K$displayKn底极贴合线',
      CrosshairTooltipRow.boxNum(
          bottomSnug is num ? bottomSnug.toStringAsFixed(2) : 0),
    ));
    final topSnug = sub?['fx_top_snug_price_$displayKn'];
    otherMath.add(kv(
      'K$displayKn顶极贴合线',
      CrosshairTooltipRow.boxNum(
          topSnug is num ? topSnug.toStringAsFixed(2) : 0),
    ));
    final meanText = sub?['mean_text_$displayKn'];
    otherMath.add(kv(
      'K$displayKn均线',
      CrosshairTooltipRow.boxNum(meanText is String ? meanText : 0),
    ));
    final chanText = sub?['channel_text_$displayKn'];
    otherMath.add(kv(
      'K$displayKn通道',
      CrosshairTooltipRow.boxNum(chanText is String ? chanText : 0),
    ));
    // MACD / 布林 / RSI / KDJ / Demark
    final macdDif = sub?['macd_dif_$displayKn'];
    final macdDea = sub?['macd_dea_$displayKn'];
    final macdHist = sub?['macd_hist_$displayKn'];
    if (macdDif is num || macdDea is num || macdHist is num) {
      final parts = <String>[
        if (macdDif is num) 'DIF${macdDif.toStringAsFixed(3)}',
        if (macdDea is num) 'DEA${macdDea.toStringAsFixed(3)}',
        if (macdHist is num) 'MACD${macdHist.toStringAsFixed(3)}',
      ];
      otherMath.add(kv('K$displayKn MACD', CrosshairTooltipRow.boxNum(parts.join('/'))));
    } else {
      otherMath.add(kv('K$displayKn MACD', CrosshairTooltipRow.boxNum(0)));
    }
    final bMid = sub?['boll_mid_$displayKn'];
    final bUp = sub?['boll_up_$displayKn'];
    final bDn = sub?['boll_down_$displayKn'];
    if (bMid is num || bUp is num || bDn is num) {
      final parts = <String>[
        if (bMid is num) 'M${bMid.toStringAsFixed(2)}',
        if (bUp is num) 'U${bUp.toStringAsFixed(2)}',
        if (bDn is num) 'D${bDn.toStringAsFixed(2)}',
      ];
      otherMath.add(kv('K$displayKn布林', CrosshairTooltipRow.boxNum(parts.join('/'))));
    } else {
      otherMath.add(kv('K$displayKn布林', CrosshairTooltipRow.boxNum(0)));
    }
    final dMid = sub?['donchian_mid_$displayKn'];
    final dUp = sub?['donchian_up_$displayKn'];
    final dDn = sub?['donchian_down_$displayKn'];
    if (dMid is num || dUp is num || dDn is num) {
      final parts = <String>[
        if (dUp is num) 'U${dUp.toStringAsFixed(2)}',
        if (dMid is num) 'M${dMid.toStringAsFixed(2)}',
        if (dDn is num) 'D${dDn.toStringAsFixed(2)}',
      ];
      otherMath.add(
          kv('K$displayKn唐奇安', CrosshairTooltipRow.boxNum(parts.join('/'))));
    } else {
      otherMath.add(kv('K$displayKn唐奇安', CrosshairTooltipRow.boxNum(0)));
    }
    final rMid = sub?['regress_mid_$displayKn'];
    final rUp = sub?['regress_up_$displayKn'];
    final rDn = sub?['regress_down_$displayKn'];
    if (rMid is num || rUp is num || rDn is num) {
      final parts = <String>[
        if (rMid is num) 'M${rMid.toStringAsFixed(2)}',
        if (rUp is num) 'U${rUp.toStringAsFixed(2)}',
        if (rDn is num) 'D${rDn.toStringAsFixed(2)}',
      ];
      otherMath.add(
          kv('K$displayKn回归通道', CrosshairTooltipRow.boxNum(parts.join('/'))));
    } else {
      otherMath.add(kv('K$displayKn回归通道', CrosshairTooltipRow.boxNum(0)));
    }
    final rsi = sub?['rsi_$displayKn'];
    otherMath.add(kv(
      'K$displayKn RSI',
      CrosshairTooltipRow.boxNum(rsi is num ? rsi.toStringAsFixed(2) : 0),
    ));
    final kdjK = sub?['kdj_k_$displayKn'];
    final kdjD = sub?['kdj_d_$displayKn'];
    final kdjJ = sub?['kdj_j_$displayKn'];
    if (kdjK is num || kdjD is num || kdjJ is num) {
      final parts = <String>[
        if (kdjK is num) 'K${kdjK.toStringAsFixed(2)}',
        if (kdjD is num) 'D${kdjD.toStringAsFixed(2)}',
        if (kdjJ is num) 'J${kdjJ.toStringAsFixed(2)}',
      ];
      otherMath.add(kv('K$displayKn KDJ', CrosshairTooltipRow.boxNum(parts.join('/'))));
    } else {
      otherMath.add(kv('K$displayKn KDJ', CrosshairTooltipRow.boxNum(0)));
    }
    final demarkText = sub?['demark_text_$displayKn'];
    otherMath.add(kv(
      'K$displayKn Demark',
      CrosshairTooltipRow.boxNum(demarkText is String ? demarkText : 0),
    ));
    if (displayKn == 0) {
      for (final line in chenhaoTooltipLines(sub)) {
        otherMath.add(kv(line.label, CrosshairTooltipRow.boxNum(line.value)));
      }
    }

    return (
      fxExtra: fxExtra,
      bs: bs,
      divergence: divergence,
      ratioRhythm: ratioRhythm,
      otherMath: otherMath,
    );
  }

  /// 合并行：GG/DD=组内原始区间极值（原始K高低 max/min，逐K当下、无未来函数）；MG/MD=合并框框体高低点（M=merge）。
  List<CrosshairTooltipRow> _mergeRows({
    required String label,
    required double gg,
    required double dd,
    required double mg,
    required double md,
  }) {
    return [
      CrosshairTooltipRow.kv(
        label,
        CrosshairTooltipRow.boxNumInString(
            'GG${_fmtPrice(gg)}/DD${_fmtPrice(dd)}/MG${_fmtPrice(mg)}/MD${_fmtPrice(md)}'),
      ),
    ];
  }

  /// 取合并框框体高低点（row['combine'] / row['combine_box_n']）；无框体时回退极值。
  static double _frameBox(dynamic box, {required double fallback, bool useLow = false}) {
    if (box is Map) {
      final v = box[useLow ? 'low' : 'high'];
      if (v is num) return v.toDouble();
    }
    return fallback;
  }

  /// 由确认列表生成逐 K 极点距（确认当步起算；不含极点 K；对齐副图/Rust）。
  static List<int> _peakDistSeries(int barCount, List<LevelConfirm> confirms) {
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
}

/// 副图筹码指标对应十字读数的种类。不是这套指标时返回 null。
String? _chenhaoReadoutKind(SubIndicatorKind kind) {
  switch (kind) {
    case SubIndicatorKind.chipDist:
      return 'chipDist';
    case SubIndicatorKind.cyf:
      return 'cyf';
    case SubIndicatorKind.winner:
      return 'winner';
    case SubIndicatorKind.trapped:
      return 'trapped';
    case SubIndicatorKind.cys:
      return 'cys';
    case SubIndicatorKind.cyqk:
      return 'cyqk';
    case SubIndicatorKind.cyqkBar:
      return 'cyqkBar';
    case SubIndicatorKind.lockFactor:
      return 'lockFactor';
    case SubIndicatorKind.asr:
      return 'asr';
    case SubIndicatorKind.ckdp:
      return 'ckdp';
    case SubIndicatorKind.ckdw:
      return 'ckdw';
    case SubIndicatorKind.cbw:
      return 'cbw';
    case SubIndicatorKind.rpy:
      return 'rpy';
    case SubIndicatorKind.myp:
      return 'myp';
    case SubIndicatorKind.shiftDown:
      return 'shiftDown';
    case SubIndicatorKind.sideways:
      return 'sideways';
    case SubIndicatorKind.ninetyThree:
      return 'ninetyThree';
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
      return null;
  }
}
