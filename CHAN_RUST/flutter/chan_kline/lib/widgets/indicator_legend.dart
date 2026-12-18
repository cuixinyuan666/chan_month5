import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';

import '../compute/step_rhythm_compute.dart';
import '../data/crawler_levels.dart';
import '../data/crawler_margin.dart';
import '../data/crawler_billboard.dart';
import '../data/crawler_baidu.dart';
import '../data/crawler_eastmoney.dart';
import '../data/crawler_tv.dart';
import '../models/chart_indicator.dart';
import '../models/math_indicator_config.dart';
import 'chart_level_line_style.dart';
import 'package:chan_kline/theme/app_palette.dart';

/// 指标图例：一条线一行（色块 + 名称），一个指标一段。
///
/// 只收「一个指标画出多条线」的指标（均线/通道/布林/唐奇安/回归通道/趋势线/
/// 顶底对弦线/步进节奏 + MACD/KDJ/背驰）；单线指标（连线、合并、中枢、延伸单线、
/// RSI、斜率、比例、量柱、BS 副图）不进图例。
class LegendLine {
  final String label;

  /// 主色（线色 / 柱的正色）。
  final Color color;

  /// 虚线节距（单位 px），null = 实线。
  /// **与画布 `_paintPriceSeries(dashPattern:)` 用同一份数值**，
  /// 图例小样按它画，图上就按它画 —— 不会「图上是长虚线、图例画三个点」。
  final List<double>? dashPattern;

  /// 百度母类专用标记（空心三角/空心菱形/空心点）；非 null 时按标记画小样，
  /// 与主图 `_drawBaiduLevels` 同源（[BaiduLevelStyle.patternOf]）。
  final BaiduLinePattern? baiduPattern;

  /// 百度标记朝向：true=朝上（支撑侧），false=朝下（压力侧）。
  /// 三角按它决定尖端朝上/朝下；菱形按它决定上/下顶点对齐价位线。
  final bool baiduPointsUp;

  /// 百度字段（图例小样直接复用主图同一套标记路径与顶点对齐口径）。
  final BaiduLevelField? baiduField;

  /// 龙虎榜类别（图例小样按类别形状画，左右半红/绿表示净买/净卖双色）；
  /// 非 null 时按事件标记画小样，与主图 `_drawBillboardMarkers` 同源。
  final BillboardCategory? billboardCategory;

  /// 百度目标价字段（图例小样按空心五角星画，与主图同源）。
  final BaiduField? baiduTargetField;

  /// 百度技术事件类别（图例小样按类别形状画，左右半红/绿表示
  /// 看涨/看跌双色，与主图 `_drawBaiduEventMarkers` 同源）。
  final BaiduEventCategory? baiduEventCategory;

  /// 东财价格类别（图例小样按类别形状画，与主图同源）。
  final EastmoneyPriceKind? eastmoneyPriceKind;

  /// 东财事件类别（图例小样按类别形状画，左右半红/绿表示方向双色）。
  final EastmoneyEventCategory? eastmoneyEventCategory;

  /// 柱状元素（MACD 柱、背驰 ±1 柱）。
  final bool bar;

  /// 柱的第二色（红涨绿跌的负色）；非柱为 null。
  final Color? color2;

  const LegendLine(
    this.label, {
    required this.color,
    this.dashPattern,
    this.baiduPattern,
    this.baiduPointsUp = true,
    this.baiduField,
    this.billboardCategory,
    this.baiduTargetField,
    this.baiduEventCategory,
    this.eastmoneyPriceKind,
    this.eastmoneyEventCategory,
    this.bar = false,
    this.color2,
  });

  /// 是否虚线/点线（供绘制与测试判定）。
  bool get dashed =>
      dashPattern != null ||
      baiduPattern != null ||
      billboardCategory != null ||
      baiduTargetField != null ||
      baiduEventCategory != null ||
      eastmoneyPriceKind != null ||
      eastmoneyEventCategory != null;
}

/// 各类线条的**线型签名**，图上与图例共用的唯一落点。
///
/// 2026-10-09：布林与唐奇安原先在图上完全同型（同层同色、三条都实线），
/// 图例两行色块也一模一样。现在用「中/上/下三档各自的实虚」把三类通道区分开：
/// - 布林：中轨实线、上轨实线、下轨虚线（突破轨惯例）
/// - 唐奇安：中轨长虚线、上轨点虚线、下轨实线（与布林签名完全不同）
/// - 回归通道：三条全虚线、整体更淡（既有形态，不动）
class LegendDash {
  const LegendDash._();

  static const List<double>? solid = null;
  static const List<double> dash = [4, 3];
  static const List<double> longDash = [7, 4];
  static const List<double> dotDash = [2, 3];
  static const List<double> extendDot = [1, 3];
}

class IndicatorLegendGroup {
  final String title;
  final List<LegendLine> lines;

  const IndicatorLegendGroup(this.title, this.lines);
}

/// 多线指标取色的**唯一出处**：painter 与图例都调这里，保证图上颜色与图例色块一致。
///
/// 这里的每个函数都是把原来内联在 `kline_chart.dart` 里的公式原样搬过来，
/// 取值一个不改（改色值会同时改动图上线条与图例，属于显示语义变更，须先确认）。
class IndicatorLinePalette {
  const IndicatorLinePalette._();

  /// 均线第 i 条（i 按周期升序）：hue = i*0.17。
  static Color meanLine(int i) =>
      HSVColor.fromAHSV(1, ((i * 0.17) % 1.0) * 360, 0.75, 0.95).toColor();

  /// 通道第 i 组上轨：hue = 0.05 + i*0.21。
  static Color channelTop(int i) {
    final hue = (0.05 + i * 0.21) % 1.0;
    return HSVColor.fromAHSV(1, hue * 360, 0.8, 0.95).toColor();
  }

  /// 通道第 i 组下轨：上轨色相 +0.45（明度略低）。
  static Color channelBottom(int i) {
    final hue = (0.05 + i * 0.21) % 1.0;
    return HSVColor.fromAHSV(1, ((hue + 0.45) % 1.0) * 360, 0.8, 0.9).toColor();
  }

  /// 布林 / 唐奇安：**上下轨透明度分级**（2026-10-09）。
  ///
  /// 原先上轨与下轨用同一个 alpha，图例上两行色块完全同色同型、肉眼分不出。
  /// 现在上轨更实、下轨更淡**且下轨画虚线** —— 与市面软件「突破轨」的惯例一致，
  /// 颜色淡的一眼就知道是下轨。三类通道的签名：
  /// - 布林 / 唐奇安：中轨实线 + 上轨实线 + 下轨虚线（深浅分级）
  /// - 回归通道：三条全虚线、整体更淡（既有形态，不动）
  ///
  /// 同层主色仍取 [ChartLevelLineStyle]（全工程统一的层色），不动。
  static Color bandSide(Color mid, {double alpha = 0.55}) =>
      mid.withValues(alpha: alpha);

  /// 上轨：偏实。
  static Color bandUpper(Color mid) => bandSide(mid, alpha: 0.8);

  /// 下轨：偏淡（配合虚线，图例上一眼分得开）。
  static Color bandLower(Color mid) => bandSide(mid, alpha: 0.45);

  /// MACD DIF / DEA / KDJ K·D。
  static Color get macdDif => AppPalette.rgb(0xFF2563EB);
  static Color get macdDea => AppPalette.rgb(0xFFF59E0B);
  static Color get kdjK => AppPalette.rgb(0xFF2563EB);
  static Color get kdjD => AppPalette.rgb(0xFFF59E0B);
  static Color get kdjJ => AppPalette.rgb(0xFF9333EA);

  /// MACD 柱 / 背驰 ±1 柱：正红负绿。
  static Color get histUp => AppPalette.rgb(0xCCDC2626);
  static Color get histDown => AppPalette.rgb(0xCC16A34A);

  /// 陈浩筹码形态色带（筹码分布指标底部窄带）：0 发散 / 1 单峰低位 / 2 单峰高位 /
  /// 3 低位锁定 / 4 双峰。painter 与图例共用这一份，避免「图上是紫色、图例写单峰高位」。
  static Color chipShapeBand(double code) {
    switch (code.round()) {
      case 1:
        return AppPalette.rgb(0xCC9333EA);
      case 2:
        return AppPalette.rgb(0xCCDC2626);
      case 3:
        return AppPalette.rgb(0xCC3B82F6);
      case 4:
        return AppPalette.rgb(0xCCF59E0B);
      default:
        return AppPalette.rgb(0x5564748B);
    }
  }

  /// 博弈K线长的密区 / 稀区色带：正 = 穿过密区（红）、负 = 走在稀区（绿）、
  /// 零 = 中间（灰）。与十字信息里的 `cyqk_zone` 同一份取值。
  static Color chipZoneBand(double zone) {
    if (zone > 0.5) return AppPalette.rgb(0xCCDC2626);
    if (zone < -0.5) return AppPalette.rgb(0xCC16A34A);
    return AppPalette.rgb(0x5564748B);
  }

  /// 副图零轴 / 参考虚线。
  static Color get axisRef => AppPalette.rgb(0x6694A3B8);

  /// 步进节奏：升组暖色（同 roundRef 共用一色）。
  static List<Color> get rhythmWarm => [
    AppPalette.rgb(0xFFE11D48), // 玫红
    AppPalette.rgb(0xFFF59E0B), // 琥珀
    AppPalette.rgb(0xFFF97316), // 橙
    AppPalette.rgb(0xFFEF4444), // 红
    AppPalette.rgb(0xFFD97706), // 深琥珀
    AppPalette.rgb(0xFFFB7185), // 浅玫
    AppPalette.rgb(0xFFEA580C), // 深橙
    AppPalette.rgb(0xFFB45309), // 棕橙
    AppPalette.rgb(0xFFF43F5E), // 玫
  ];

  /// 步进节奏：降组冷色。
  static List<Color> get rhythmCool => [
    AppPalette.rgb(0xFF2563EB), // 蓝
    AppPalette.rgb(0xFF0EA5E9), // 天蓝
    AppPalette.rgb(0xFF14B8A6), // 青
    AppPalette.rgb(0xFF6366F1), // 靛
    AppPalette.rgb(0xFF06B6D4), // 青蓝
    AppPalette.rgb(0xFF3B82F6), // 亮蓝
    AppPalette.rgb(0xFF8B5CF6), // 紫（偏冷）
    AppPalette.rgb(0xFF0284C7), // 深蓝
    AppPalette.rgb(0xFF0D9488), // 深青
  ];

  /// 节奏点取色（升暖降冷，按 roundRef 上色）。
  static Color rhythm(StepRhythmLinePoint p) {
    final palette = p.dir == 'up' ? rhythmWarm : rhythmCool;
    return palette[p.roundRef.clamp(0, palette.length - 1)];
  }
}

/// 全局顶栏图例的主图勾选来源：
/// - 单图：直接用单图勾选集；
/// - 分窗：非百度/龙虎榜项取分窗勾选集，百度六项/龙虎榜五项按各层窗
///   本地开启集的并集（2026-12-17：分窗百度改本地开关后，顶栏图例
///   不能丢「百度」组，只去数值不去图例；任一层窗开了该项，图例即
///   显示该项图形+名称。龙虎榜同口径）。
Set<MainChartIndicator> captionLegendMains({
  required bool splitActive,
  required Set<MainChartIndicator> singleMains,
  required Set<MainChartIndicator> splitMains,
  Iterable<Set<MainChartIndicator>> splitWindowBaiduOn = const [],
  Iterable<Set<MainChartIndicator>> splitWindowBillboardOn = const [],
  Iterable<Set<MainChartIndicator>> splitWindowEastmoneyOn = const [],
}) {
  if (!splitActive) return singleMains;
  return <MainChartIndicator>{
    ...splitMains.where((e) =>
        !e.kind.isBaiduLocal && !e.kind.isBillboard && !e.kind.isEastmoneyLocal),
    for (final on in splitWindowBaiduOn)
      ...on.where((e) => e.kind.isBaiduLocal),
    for (final on in splitWindowBillboardOn)
      ...on.where((e) => e.kind.isBillboard),
    for (final on in splitWindowEastmoneyOn)
      ...on.where((e) => e.kind.isEastmoneyLocal),
  };
}

/// 全局顶栏图例的副图勾选来源（与 [captionLegendMains] 同口径）：
/// - 单图：直接用单图勾选集；
/// - 分窗：非两融项取分窗勾选集，两融三项按各层窗本地开启集的并集
///   （任一层窗开了两融项，图例即显示该项图形+名称，不带数值）。
Set<SubChartIndicator> captionLegendSubs({
  required bool splitActive,
  required Set<SubChartIndicator> singleSubs,
  required Set<SubChartIndicator> splitSubs,
  Iterable<Set<SubChartIndicator>> splitWindowMarginOn = const [],
  Iterable<Set<SubChartIndicator>> splitWindowBaiduSubOn = const [],
  Iterable<Set<SubChartIndicator>> splitWindowEastmoneySubOn = const [],
  Iterable<Set<SubChartIndicator>> splitWindowTvSubOn = const [],
}) {
  if (!splitActive) return singleSubs;
  return <SubChartIndicator>{
    ...splitSubs.where((e) =>
        !e.kind.isMargin &&
        !e.kind.isBaiduSub &&
        !e.kind.isEastmoneySub &&
        !e.kind.isTvSub),
    for (final on in splitWindowMarginOn)
      ...on.where((e) => e.kind.isMargin),
    for (final on in splitWindowBaiduSubOn)
      ...on.where((e) => e.kind.isBaiduSub),
    for (final on in splitWindowEastmoneySubOn)
      ...on.where((e) => e.kind.isEastmoneySub),
    for (final on in splitWindowTvSubOn) ...on.where((e) => e.kind.isTvSub),
  };
}

/// 按当前显示的主/副图指标生成图例分组；无多线指标时返回空表（钮自动隐藏）。
///
/// [mains] / [subs] 传「实际绘制集」（已扣灰度），[mathConfig] 提供均线/通道周期，
/// [stepRhythmByKn] 提供步进节奏分组（图上名与图例名同源）。
List<IndicatorLegendGroup> buildIndicatorLegends({
  required Set<MainChartIndicator> mains,
  required Set<SubChartIndicator> subs,
  required MathIndicatorConfig mathConfig,
  Map<int, List<StepRhythmLinePoint>> stepRhythmByKn = const {},
}) {
  final out = <IndicatorLegendGroup>[];

  // 主图指标顺序与面板从上到下保持一致：层级 → 母类（categoryOrder）
  // → 层内指标序（与顶部名称条同一份比较器）。
  final sortedMains = mains.toList()
    ..sort(compareMainIndicatorsByPanelOrder);
  final meanPeriods = mathConfig.meanPeriods.toList()..sort();
  final channelPeriods = mathConfig.channelPeriods.toList()..sort();
  // 百度母类：六项拆成独立指标后，图例仍合成一组「百度」，
  // 只列已勾选的那几项（字段序固定）。
  final baiduFields = <BaiduLevelField>[
    for (final f in BaiduLevelField.values)
      if (sortedMains.any((m) => m.kind.baiduField == f)) f,
  ];
  var baiduLegendAdded = false;
  // 百度目标价三项 + 技术事件四类并入同一组「百度」（只图形+名称）。
  final baiduTargetFields = <BaiduField>[
    for (final f in BaiduField.values)
      if (f.isTarget && sortedMains.any((m) => m.kind.baiduTargetField == f)) f,
  ];
  final baiduEventCategories = <BaiduEventCategory>[
    for (final c in BaiduEventCategory.values)
      if (sortedMains.any((m) => m.kind.baiduEventCategory == c)) c,
  ];
  // 龙虎榜母类：五项拆成独立指标后，图例仍合成一组「龙虎榜」，
  // 只列已勾选的那几项（类别序固定），只图形+名称不带数值。
  final billboardCategories = <BillboardCategory>[
    for (final c in BillboardCategory.values)
      if (sortedMains.any((m) => m.kind.billboardCategory == c)) c,
  ];
  var billboardLegendAdded = false;
  // 东财母类：价位三项 + 事件七类合成一组「东财」（只图形+名称）。
  final eastmoneyPriceKinds = <EastmoneyPriceKind>[
    for (final k in EastmoneyPriceKind.values)
      if (sortedMains.any((m) => m.kind.eastmoneyPriceKind == k)) k,
  ];
  final eastmoneyEventCategories = <EastmoneyEventCategory>[
    for (final c in EastmoneyEventCategory.values)
      if (c.isToggle &&
          sortedMains.any((m) => m.kind.eastmoneyEventCategory == c))
        c,
  ];
  var eastmoneyLegendAdded = false;

  for (final m in sortedMains) {
    switch (m.kind) {
      case MainIndicatorKind.meanLine:
        if (meanPeriods.length < 2) break;
        out.add(IndicatorLegendGroup(
          m.label,
          [
            for (var i = 0; i < meanPeriods.length; i++)
              LegendLine('MA${meanPeriods[i]}',
                  color: IndicatorLinePalette.meanLine(i)),
          ],
        ));
      case MainIndicatorKind.costMa:
        out.add(IndicatorLegendGroup(m.label, const [
          LegendLine('5日', color: Color(0xFFEAB308)),
          LegendLine('13日', color: Color(0xFF22C55E)),
          LegendLine('34日', color: Color(0xFF38BDF8)),
          LegendLine('无穷', color: Color(0xFFF97316)),
        ]));
      case MainIndicatorKind.baiduShortSupport:
      case MainIndicatorKind.baiduShortResistance:
      case MainIndicatorKind.baiduLongSupport:
      case MainIndicatorKind.baiduLongResistance:
      case MainIndicatorKind.baiduStopLossBull:
      case MainIndicatorKind.baiduStopLossBear:
      case MainIndicatorKind.baiduTargetAvg:
      case MainIndicatorKind.baiduTargetMax:
      case MainIndicatorKind.baiduTargetMin:
      case MainIndicatorKind.baiduEventClassic:
      case MainIndicatorKind.baiduEventCandlestick:
      case MainIndicatorKind.baiduEventIndicator:
      case MainIndicatorKind.baiduEventOscillator:
        if (!baiduLegendAdded &&
            (baiduFields.isNotEmpty ||
                baiduTargetFields.isNotEmpty ||
                baiduEventCategories.isNotEmpty)) {
          baiduLegendAdded = true;
          out.add(IndicatorLegendGroup('百度', [
            // 图例只保留图形 + 名称；数值改在窗内指标栏对应指标名后显示
            // （2026-12-17 用户明确）。
            for (final f in baiduFields)
              LegendLine(
                  f.label,
                  color: BaiduLevelStyle.colorOf(f),
                  baiduPattern: BaiduLevelStyle.patternOf(f),
                  baiduPointsUp: BaiduLevelStyle.pointsUp(f),
                  baiduField: f),
            for (final f in baiduTargetFields)
              LegendLine(f.label,
                  color: BaiduStyle.targetColorOf(f), baiduTargetField: f),
            for (final c in baiduEventCategories)
              LegendLine(
                c.label,
                color: BaiduStyle.eventLongColor,
                color2: BaiduStyle.eventShortColor,
                baiduEventCategory: c,
              ),
          ]));
        }
      case MainIndicatorKind.billboardRise:
      case MainIndicatorKind.billboardFall:
      case MainIndicatorKind.billboardAmplitude:
      case MainIndicatorKind.billboardTurnover:
      case MainIndicatorKind.billboardOther:
        if (!billboardLegendAdded && billboardCategories.isNotEmpty) {
          billboardLegendAdded = true;
          out.add(IndicatorLegendGroup('龙虎榜', [
            for (final c in billboardCategories)
              LegendLine(
                c.label,
                color: BillboardStyle.netBuyColor,
                color2: BillboardStyle.netSellColor,
                billboardCategory: c,
              ),
          ]));
        }
      case MainIndicatorKind.eastmoneyPrimeCost:
      case MainIndicatorKind.eastmoneyResearchAim:
      case MainIndicatorKind.eastmoneyBlockPrice:
      case MainIndicatorKind.eastmoneyEarnForecast:
      case MainIndicatorKind.eastmoneyHolderChange:
      case MainIndicatorKind.eastmoneyUnlock:
      case MainIndicatorKind.eastmoneyDividend:
      case MainIndicatorKind.eastmoneyAnnounce:
      case MainIndicatorKind.eastmoneyResearch:
      case MainIndicatorKind.eastmoneyLimitPool:
        if (!eastmoneyLegendAdded &&
            (eastmoneyPriceKinds.isNotEmpty ||
                eastmoneyEventCategories.isNotEmpty)) {
          eastmoneyLegendAdded = true;
          out.add(IndicatorLegendGroup('东财', [
            for (final k in eastmoneyPriceKinds)
              LegendLine(k.label,
                  color: EastmoneyStyle.priceColorOf(k),
                  eastmoneyPriceKind: k),
            for (final c in eastmoneyEventCategories)
              LegendLine(
                c.label,
                color: EastmoneyStyle.eventLongColor,
                color2: EastmoneyStyle.eventShortColor,
                eastmoneyEventCategory: c,
              ),
          ]));
        }
      case MainIndicatorKind.chipHistogram:
        out.add(IndicatorLegendGroup(m.label, const [
          LegendLine('获利盘', color: Color(0xFFF43F5E)),
          LegendLine('套牢盘', color: Color(0xFF22C55E)),
          LegendLine('收盘价', color: Color(0xFFEAB308)),
        ]));
      case MainIndicatorKind.trendChannel:
        if (channelPeriods.isEmpty) break;
        out.add(IndicatorLegendGroup(m.label, [
          for (var i = 0; i < channelPeriods.length; i++) ...[
            LegendLine('T${channelPeriods[i]}上',
                color: IndicatorLinePalette.channelTop(i)),
            LegendLine('T${channelPeriods[i]}下',
                color: IndicatorLinePalette.channelBottom(i)),
          ],
        ]));
      case MainIndicatorKind.boll:
        final mid = ChartLevelLineStyle.colorForDisplayKn(m.kn);
        out.add(IndicatorLegendGroup('${m.label}(${mathConfig.bollN})', [
          LegendLine('中轨', color: mid, dashPattern: LegendDash.solid),
          LegendLine('上轨',
              color: IndicatorLinePalette.bandUpper(mid),
              dashPattern: LegendDash.solid),
          LegendLine('下轨',
              color: IndicatorLinePalette.bandLower(mid),
              dashPattern: LegendDash.dash),
        ]));
      case MainIndicatorKind.donchian:
        final mid = ChartLevelLineStyle.colorForDisplayKn(m.kn);
        out.add(IndicatorLegendGroup('${m.label}(${mathConfig.donchianN})', [
          // 与布林完全不同的线型签名：中长虚 / 上点虚 / 下实线
          LegendLine('中轨', color: mid, dashPattern: LegendDash.longDash),
          LegendLine('上轨',
              color: IndicatorLinePalette.bandUpper(mid),
              dashPattern: LegendDash.dotDash),
          LegendLine('下轨',
              color: IndicatorLinePalette.bandLower(mid),
              dashPattern: LegendDash.solid),
        ]));
      case MainIndicatorKind.regressionChannel:
        final c = ChartLevelLineStyle.forDisplayKn(m.kn).color;
        final k = mathConfig.regressK.toStringAsFixed(1);
        out.add(IndicatorLegendGroup('${m.label}(k=$k)', [
          LegendLine('历史轨迹', color: c, dashPattern: LegendDash.solid),
          LegendLine('历史上下轨',
              color: c.withValues(alpha: 0.55), dashPattern: LegendDash.solid),
          LegendLine('中轨', color: c, dashPattern: LegendDash.dash),
          LegendLine('上轨',
              color: c.withValues(alpha: 0.52), dashPattern: LegendDash.dash),
          LegendLine('下轨',
              color: c.withValues(alpha: 0.52), dashPattern: LegendDash.dash),
        ]));
      case MainIndicatorKind.trendLine:
        final c = ChartLevelLineStyle.forDisplayKn(m.kn).color;
        out.add(IndicatorLegendGroup(m.label, [
          LegendLine('支撑', color: c, dashPattern: LegendDash.dash),
          LegendLine('压力', color: c, dashPattern: LegendDash.dash),
        ]));
      case MainIndicatorKind.fxQuadPair:
        final c = ChartLevelLineStyle.forDisplayKn(m.kn).color;
        final qStyle = ChartLevelLineStyle.forDisplayKn(m.kn);
        out.add(IndicatorLegendGroup(m.label, [
          LegendLine('顶弦轨迹', color: c, dashPattern: LegendDash.solid),
          LegendLine(
            '底弦轨迹',
            color: c.withValues(alpha: 0.6),
            dashPattern: LegendDash.solid,
          ),
          LegendLine(
            '动态线',
            color: c.withValues(alpha: qStyle.buildingAlpha),
            dashPattern: LegendDash.extendDot,
          ),
        ]));
      case MainIndicatorKind.stepRhythm:
        final pts = stepRhythmByKn[m.kn] ?? const <StepRhythmLinePoint>[];
        final seen = <String>{};
        final lines = <LegendLine>[];
        for (final p in pts) {
          if (!seen.add(p.key)) continue;
          lines.add(LegendLine(p.label, color: IndicatorLinePalette.rhythm(p)));
        }
        if (lines.isEmpty) break;
        out.add(IndicatorLegendGroup(m.label, lines));
      case MainIndicatorKind.fxTripleParallel:
        final style = ChartLevelLineStyle.forDisplayKn(m.kn);
        out.add(IndicatorLegendGroup(m.label, [
          LegendLine(
            '轨迹线',
            color: style.color,
            dashPattern: LegendDash.solid,
          ),
          LegendLine(
            '动态线',
            color: style.color.withValues(alpha: style.buildingAlpha),
            dashPattern: LegendDash.extendDot,
          ),
        ]));
      case MainIndicatorKind.fxBottomSnug:
      case MainIndicatorKind.fxTopSnug:
        final snugStyle = ChartLevelLineStyle.forDisplayKn(m.kn);
        out.add(IndicatorLegendGroup(m.label, [
          LegendLine(
            '轨迹线',
            color: snugStyle.color,
            dashPattern: LegendDash.solid,
          ),
          LegendLine(
            '动态线',
            color: snugStyle.color.withValues(alpha: snugStyle.buildingAlpha),
            dashPattern: LegendDash.extendDot,
          ),
        ]));
      case MainIndicatorKind.fxChordTranslated:
        final cStyle = ChartLevelLineStyle.forDisplayKn(m.kn);
        out.add(IndicatorLegendGroup(m.label, [
          LegendLine(
            '轨迹线',
            color: cStyle.color,
            dashPattern: LegendDash.solid,
          ),
          LegendLine(
            '动态线',
            color: cStyle.color.withValues(alpha: cStyle.buildingAlpha),
            dashPattern: LegendDash.extendDot,
          ),
        ]));
      // 单线/非线指标不进图例：连线、合并、中枢、无脑买天线段。
      case MainIndicatorKind.line:
      case MainIndicatorKind.combine:
      case MainIndicatorKind.zs:
      case MainIndicatorKind.wnmrSegment:
        break;
      case MainIndicatorKind.demark:
      case MainIndicatorKind.chipPeakSpatial:
      case MainIndicatorKind.chipPeakVolume:
      case MainIndicatorKind.chipPeakPure:
      case MainIndicatorKind.kn:
        break;
    }
  }

  final marginFields = <MarginField>[
    for (final f in MarginField.values)
      if (subs.any((e) => e.kind.marginField == f)) f,
  ];
  var marginLegendAdded = false;
  // 百度副图五母类：每组只列已勾选字段（字段序固定），只图形+名称。
  final baiduSubGroups = <String, List<BaiduField>>{
    for (final g in BaiduField.subGroups)
      g: [
        for (final f in BaiduField.values)
          if (f.group == g && subs.any((e) => e.kind.baiduSubField == f)) f,
      ],
  };
  var baiduSubLegendAdded = false;
  // 东财副图六子分组：每组只列已勾选字段（字段序固定），只图形+名称。
  final eastmoneySubGroups = <String, List<EastmoneyField>>{
    for (final g in EastmoneyField.subGroups)
      g: [
        for (final f in EastmoneyField.values)
          if (f.group == g && subs.any((e) => e.kind.eastmoneySubField == f)) f,
      ],
  };
  var eastmoneySubLegendAdded = false;
  // TV评级母类：直属三项合成一组「TV评级」、多周期五项一组
  // 「TV评级·多周期」（只图形+名称，来源 TradingView）。
  final tvFields = <TvField>[
    for (final f in TvField.values)
      if (subs.any((e) => e.kind.tvSubField == f)) f,
  ];
  var tvSubLegendAdded = false;
  final sortedSubs = subs.toList()
    ..sort((a, b) {
      final c = a.kn.compareTo(b.kn);
      if (c != 0) return c;
      return subIndicatorPickerOrder(a).compareTo(subIndicatorPickerOrder(b));
    });
  for (final s in sortedSubs) {
    switch (s.kind) {
      case SubIndicatorKind.macd:
        out.add(IndicatorLegendGroup(
            '${s.label}(${mathConfig.macdFast}/${mathConfig.macdSlow}/'
            '${mathConfig.macdSignal})',
            [
              LegendLine('DIF', color: IndicatorLinePalette.macdDif),
              LegendLine('DEA', color: IndicatorLinePalette.macdDea),
              LegendLine(
                'MACD柱',
                color: IndicatorLinePalette.histUp,
                bar: true,
                color2: IndicatorLinePalette.histDown,
              ),
            ]));
      case SubIndicatorKind.kdj:
        out.add(IndicatorLegendGroup(
            '${s.label}(${mathConfig.kdjPeriod})',
            [
              LegendLine('K', color: IndicatorLinePalette.kdjK),
              LegendLine('D', color: IndicatorLinePalette.kdjD),
              LegendLine('J', color: IndicatorLinePalette.kdjJ),
            ]));
      case SubIndicatorKind.cys:
        out.add(IndicatorLegendGroup(s.label, const [
          LegendLine('5日', color: Color(0xFFEAB308)),
          LegendLine('13日', color: Color(0xFF22C55E)),
          LegendLine('34日', color: Color(0xFF38BDF8)),
          LegendLine('无穷', color: Color(0xFFF97316)),
        ]));
      case SubIndicatorKind.cyf:
        out.add(IndicatorLegendGroup(s.label, [
          const LegendLine('浮筹率', color: Color(0xFFEAB308)),
          const LegendLine('冷 20 / 热 80', color: Color(0x6694A3B8)),
        ]));
      case SubIndicatorKind.chipDist:
        out.add(IndicatorLegendGroup(s.label, [
          const LegendLine('密集度', color: Color(0xFF38BDF8)),
          LegendLine('发散', color: IndicatorLinePalette.chipShapeBand(0)),
          LegendLine('单峰低位', color: IndicatorLinePalette.chipShapeBand(1)),
          LegendLine('单峰高位', color: IndicatorLinePalette.chipShapeBand(2)),
          LegendLine('低位锁定', color: IndicatorLinePalette.chipShapeBand(3)),
          LegendLine('双峰', color: IndicatorLinePalette.chipShapeBand(4)),
        ]));
      case SubIndicatorKind.cyqk:
        out.add(IndicatorLegendGroup(s.label, [
          const LegendLine('博弈K线长（收-开）', color: Color(0xFFF97316)),
          LegendLine('穿过密区', color: IndicatorLinePalette.chipZoneBand(1)),
          LegendLine('走在稀区', color: IndicatorLinePalette.chipZoneBand(-1)),
        ]));
      case SubIndicatorKind.cyqkBar:
        out.add(IndicatorLegendGroup(s.label, [
          LegendLine(
            '博弈K线',
            color: IndicatorLinePalette.histUp,
            bar: true,
            color2: IndicatorLinePalette.histDown,
          ),
          const LegendLine('20/50/80参考', color: Color(0x6694A3B8)),
        ]));
      case SubIndicatorKind.lockFactor:
        out.add(IndicatorLegendGroup(s.label, [
          const LegendLine('锁定因子', color: Color(0xFFEAB308)),
          const LegendLine('33/50/67参考', color: Color(0x6694A3B8)),
        ]));
      case SubIndicatorKind.marginNetBuy:
      case SubIndicatorKind.marginBalanceRatio:
      case SubIndicatorKind.marginShortBalance:
        // 两融母类：三项拆成独立指标后，图例仍合成一组「两融」，
        // 只列已勾选的那几项（字段序固定）；只图形+名称，数值在指标栏。
        if (!marginLegendAdded && marginFields.isNotEmpty) {
          marginLegendAdded = true;
          out.add(IndicatorLegendGroup('两融', [
            for (final f in marginFields)
              LegendLine(
                f.label,
                color: MarginStyle.colorOf(f),
                bar: MarginStyle.isBar(f),
                color2: MarginStyle.isBar(f) ? MarginStyle.netBuyDown : null,
              ),
          ]));
        }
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
      case SubIndicatorKind.baiduFloatShareRatio:
        if (!baiduSubLegendAdded) {
          baiduSubLegendAdded = true;
          for (final g in BaiduField.subGroups) {
            final fields = baiduSubGroups[g]!;
            if (fields.isEmpty) continue;
            out.add(IndicatorLegendGroup(g, [
              for (final f in fields)
                LegendLine(
                  f.label,
                  // 柱字段用各自字段色（正实色/负同色半透明），与图上同源，
                  // 不再所有柱都是同一对红绿导致图例分不清字段。
                  color: f.isBar
                      ? BaiduStyle.barPositiveOf(f)
                      : BaiduStyle.colorOf(f),
                  bar: f.isBar,
                  color2: f.isBar ? BaiduStyle.barNegativeOf(f) : null,
                ),
            ]));
          }
        }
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
        if (!eastmoneySubLegendAdded) {
          eastmoneySubLegendAdded = true;
          for (final g in EastmoneyField.subGroups) {
            final fields = eastmoneySubGroups[g]!;
            if (fields.isEmpty) continue;
            out.add(IndicatorLegendGroup('东财·$g', [
              for (final f in fields)
                LegendLine(
                  f.label,
                  color: f.isBar
                      ? EastmoneyStyle.barPositiveOf(f)
                      : EastmoneyStyle.colorOf(f),
                  bar: f.isBar,
                  color2: f.isBar ? EastmoneyStyle.barNegativeOf(f) : null,
                ),
            ]));
          }
        }
      case SubIndicatorKind.tvRecommend:
      case SubIndicatorKind.tvMa:
      case SubIndicatorKind.tvOsc:
      case SubIndicatorKind.tvRec15m:
      case SubIndicatorKind.tvRec1h:
      case SubIndicatorKind.tvRec4h:
      case SubIndicatorKind.tvRec1w:
      case SubIndicatorKind.tvRec1m:
        if (!tvSubLegendAdded) {
          tvSubLegendAdded = true;
          final direct = [for (final f in tvFields) if (f.group == null) f];
          final multi = [for (final f in tvFields) if (f.group != null) f];
          if (direct.isNotEmpty) {
            out.add(IndicatorLegendGroup('TV评级', [
              for (final f in direct)
                LegendLine(f.label, color: TvStyle.colorOf(f)),
            ]));
          }
          if (multi.isNotEmpty) {
            out.add(IndicatorLegendGroup('TV评级·多周期', [
              for (final f in multi)
                LegendLine(f.label, color: TvStyle.colorOf(f)),
            ]));
          }
        }
      case SubIndicatorKind.divergence:
        final c = ChartLevelLineStyle.colorForDisplayKn(s.kn);
        out.add(IndicatorLegendGroup(s.label, [
          LegendLine('+1柱',
              color: IndicatorLinePalette.histUp,
              bar: true,
              color2: IndicatorLinePalette.histDown),
          LegendLine('比值线', color: c),
        ]));
      // 单要素副图不进图例：成交量/笔数/分型类/截断/中枢类/BS/比例/斜率/RSI。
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
      case SubIndicatorKind.rsi:
      case SubIndicatorKind.winner:
      case SubIndicatorKind.trapped:
      case SubIndicatorKind.asr:
      case SubIndicatorKind.ckdp:
      case SubIndicatorKind.ckdw:
      case SubIndicatorKind.cbw:
      case SubIndicatorKind.rpy:
      case SubIndicatorKind.myp:
      case SubIndicatorKind.shiftDown:
      case SubIndicatorKind.sideways:
      case SubIndicatorKind.ninetyThree:
        break;
    }
  }

  return out;
}

/// 全局顶栏图例条用的横向滚轮容器：普通鼠标滚轮（垂直 delta）也横向滚动。
///
/// 用不透明命中区域吃掉滚轮/点击，避免同时冒泡给图表缩放。
class HorizontalWheelScroll extends StatefulWidget {
  const HorizontalWheelScroll({
    super.key,
    required this.children,
    this.enableTouch = false,
  });

  final List<Widget> children;

  /// true（安卓触摸）：放开拖拽手势，可左右拖动查看被截断的图例；
  /// false（桌面）：仅鼠标滚轮滚动，保持原行为。
  final bool enableTouch;

  @override
  State<HorizontalWheelScroll> createState() => _HorizontalWheelScrollState();
}

class _HorizontalWheelScrollState extends State<HorizontalWheelScroll> {
  final ScrollController _ctl = ScrollController();

  @override
  void dispose() {
    _ctl.dispose();
    super.dispose();
  }

  void _onSignal(PointerSignalEvent e) {
    if (e is! PointerScrollEvent) return;
    if (!_ctl.hasClients) return;
    final pos = _ctl.position;
    final d = e.scrollDelta.dy != 0 ? e.scrollDelta.dy : e.scrollDelta.dx;
    if (d == 0) return;
    final next = (pos.pixels + d).clamp(pos.minScrollExtent, pos.maxScrollExtent);
    if (next != pos.pixels) _ctl.jumpTo(next);
  }

  @override
  Widget build(BuildContext context) {
    return Listener(
      behavior: HitTestBehavior.opaque,
      onPointerSignal: _onSignal,
      child: ScrollConfiguration(
        // 桌面顶栏条不需要拖拽手势（滚轮已由 Listener 处理）；
        // 安卓触摸放开拖拽，才能左右拖动看完整图例。
        behavior: ScrollConfiguration.of(context).copyWith(
          dragDevices: widget.enableTouch
              ? <PointerDeviceKind>{
                  PointerDeviceKind.touch,
                  PointerDeviceKind.stylus,
                  PointerDeviceKind.invertedStylus,
                  PointerDeviceKind.mouse,
                }
              : const <PointerDeviceKind>{},
          scrollbars: false,
        ),
        child: SingleChildScrollView(
          controller: _ctl,
          scrollDirection: Axis.horizontal,
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: widget.children,
          ),
        ),
      ),
    );
  }
}

/// 图例小样：实线/虚线画一段线，柱状画一条渐变条（与图上同一套线型）。
class LegendLineSwatch extends StatelessWidget {
  const LegendLineSwatch(this.line, {super.key});

  final LegendLine line;

  @override
  Widget build(BuildContext context) {
    if (line.bar) {
      return Container(
        width: 16,
        height: 5,
        decoration: BoxDecoration(
          gradient: line.color2 != null
              ? LinearGradient(colors: [line.color, line.color2!])
              : null,
          color: line.color2 == null ? line.color : null,
          borderRadius: BorderRadius.circular(1.5),
        ),
      );
    }
    return CustomPaint(
      size: const Size(16, 12),
      painter: LegendLineSwatchPainter(
        color: line.color,
        dashPattern: line.dashPattern,
        baiduPattern: line.baiduPattern,
        baiduPointsUp: line.baiduPointsUp,
        baiduField: line.baiduField,
        billboardCategory: line.billboardCategory,
        baiduTargetField: line.baiduTargetField,
        baiduEventCategory: line.baiduEventCategory,
        eastmoneyPriceKind: line.eastmoneyPriceKind,
        eastmoneyEventCategory: line.eastmoneyEventCategory,
        color2: line.color2,
      ),
    );
  }
}

/// 图例线样绘制：节距累加算法与 `_paintPriceSeries(dashPattern:)` 同源。
class LegendLineSwatchPainter extends CustomPainter {
  const LegendLineSwatchPainter({
    required this.color,
    required this.dashPattern,
    this.baiduPattern,
    this.baiduPointsUp = true,
    this.baiduField,
    this.billboardCategory,
    this.baiduTargetField,
    this.baiduEventCategory,
    this.eastmoneyPriceKind,
    this.eastmoneyEventCategory,
    this.color2,
  });

  final Color color;
  final List<double>? dashPattern;
  final BaiduLinePattern? baiduPattern;
  final bool baiduPointsUp;
  final BaiduLevelField? baiduField;
  final BillboardCategory? billboardCategory;
  final BaiduField? baiduTargetField;
  final BaiduEventCategory? baiduEventCategory;
  final EastmoneyPriceKind? eastmoneyPriceKind;
  final EastmoneyEventCategory? eastmoneyEventCategory;

  /// 龙虎榜小样右半色（净卖绿）；左半用 [color]（净买红）。
  final Color? color2;

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = color
      ..strokeWidth = 1.4
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round
      ..style = PaintingStyle.stroke;
    final y = size.height / 2;
    // 百度母类标记小样：与主图同一套图形与顶点口径
    // （支撑三角/菱形尖端朝上、压力朝下；2026-12-17 用户明确）。
    // 龙虎榜事件标记小样：形状分类型（与主图同一路径），左右半红/绿
    // 表示颜色分方向（净买红/净卖绿），图例不带数值。
    final bbCat = billboardCategory;
    if (bbCat != null) {
      final cx = size.width / 2;
      const r = 4.6;
      // 小样整体居中：按下方标记口径取锚点（图形在锚点下方约 1.6r）。
      final anchorY = y - r * 0.8;
      final path = billboardMarkerPath(bbCat, cx, anchorY, r, below: true);
      final fill = Paint()..style = PaintingStyle.fill;
      canvas.save();
      canvas.clipRect(Rect.fromLTWH(0, 0, cx, size.height));
      fill.color = color;
      canvas.drawPath(path, fill);
      canvas.restore();
      canvas.save();
      canvas.clipRect(Rect.fromLTWH(cx, 0, size.width - cx, size.height));
      fill.color = color2 ?? color;
      canvas.drawPath(path, fill);
      canvas.restore();
      return;
    }
    if (baiduTargetField != null) {
      canvas.drawPath(
          baiduTargetMarkerPath(size.width / 2, y, 5.2), paint);
      return;
    }
    final evCat = baiduEventCategory;
    if (evCat != null) {
      final cx = size.width / 2;
      const r = 4.6;
      final anchorY = y - r * 0.8;
      final path = baiduEventMarkerPath(evCat, cx, anchorY, r, below: true);
      final fill = Paint()..style = PaintingStyle.fill;
      canvas.save();
      canvas.clipRect(Rect.fromLTWH(0, 0, cx, size.height));
      fill.color = color;
      canvas.drawPath(path, fill);
      canvas.restore();
      canvas.save();
      canvas.clipRect(Rect.fromLTWH(cx, 0, size.width - cx, size.height));
      fill.color = color2 ?? color;
      canvas.drawPath(path, fill);
      canvas.restore();
      return;
    }
    final emPrice = eastmoneyPriceKind;
    if (emPrice != null) {
      canvas.drawPath(
          eastmoneyPriceMarkerPath(emPrice, size.width / 2, y, 5.2), paint);
      return;
    }
    final emCat = eastmoneyEventCategory;
    if (emCat != null) {
      final cx = size.width / 2;
      const r = 4.6;
      final anchorY = y - r * 0.8;
      final path = eastmoneyEventMarkerPath(emCat, cx, anchorY, r, below: true);
      final fill = Paint()..style = PaintingStyle.fill;
      canvas.save();
      canvas.clipRect(Rect.fromLTWH(0, 0, cx, size.height));
      fill.color = color;
      canvas.drawPath(path, fill);
      canvas.restore();
      canvas.save();
      canvas.clipRect(Rect.fromLTWH(cx, 0, size.width - cx, size.height));
      fill.color = color2 ?? color;
      canvas.drawPath(path, fill);
      canvas.restore();
      return;
    }
    if (baiduPattern != null) {
      final cx = size.width / 2;
      const r = 4.6;
      final field = baiduField;
      if (field == null) return;
      final half = baiduMarkerGlyphHalfHeight(field, r);
      // 图例小样整体居中：支撑图形在价位锚点下方，压力在上方。
      final anchorY = y + (BaiduLevelStyle.pointsUp(field) ? -half : half);
      canvas.drawPath(baiduMarkerPath(field, cx, anchorY, r), paint);
      return;
    }
    final pattern = dashPattern;
    if (pattern == null) {
      canvas.drawLine(Offset(0, y), Offset(size.width, y), paint);
      return;
    }
    var x = 0.0;
    var on = true;
    var i = 0;
    while (x < size.width) {
      final len = pattern[i % pattern.length];
      if (on) {
        canvas.drawLine(
          Offset(x, y),
          Offset(x + len > size.width ? size.width : x + len, y),
          paint,
        );
      }
      x += len;
      on = !on;
      i++;
    }
  }

  @override
  bool shouldRepaint(covariant LegendLineSwatchPainter old) {
    if (old.color != color ||
        old.color2 != color2 ||
        old.billboardCategory != billboardCategory ||
        old.baiduTargetField != baiduTargetField ||
        old.baiduEventCategory != baiduEventCategory ||
        old.eastmoneyPriceKind != eastmoneyPriceKind ||
        old.eastmoneyEventCategory != eastmoneyEventCategory ||
        old.baiduPattern != baiduPattern ||
        old.baiduField != baiduField ||
        old.baiduPointsUp != baiduPointsUp) {
      return true;
    }
    final a = old.dashPattern;
    final b = dashPattern;
    if (a == null || b == null) return a != b;
    if (a.length != b.length) return true;
    for (var i = 0; i < a.length; i++) {
      if (a[i] != b[i]) return true;
    }
    return false;
  }
}

/// 图例一行：色块 + 名称（横向紧凑版，顶栏用）。
class LegendLineItem extends StatelessWidget {
  const LegendLineItem(this.line, {super.key});

  final LegendLine line;

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        SizedBox(width: 16, child: Center(child: LegendLineSwatch(line))),
        const SizedBox(width: 3),
        Text(
          line.label,
          style: TextStyle(
            color: AppPalette.textSecondary,
            fontSize: 10,
            height: 1.1,
          ),
        ),
      ],
    );
  }
}

/// 全局顶栏图例条：多线指标图例**一行**排开，超宽用鼠标滚轮横向滚动。
///
/// 数据与图上同源（[buildIndicatorLegends]）；空分组整条隐藏。
/// 桌面顶栏（`kDesktopCaptionBarHeight`）里横向占位，右侧留空白拖拽区。
class IndicatorLegendStrip extends StatelessWidget {
  const IndicatorLegendStrip({
    super.key,
    required this.groups,
    this.maxWidth,
    this.enableTouch = false,
  });

  final List<IndicatorLegendGroup> groups;

  /// 最大宽度；null 时取父约束（顶栏里由外层 Expanded/Flexible 约束）。
  final double? maxWidth;

  /// 安卓触摸设备放开左右拖拽（桌面保持滚轮滚动）。
  final bool enableTouch;

  @override
  Widget build(BuildContext context) {
    if (groups.isEmpty) return const SizedBox.shrink();
    final items = <Widget>[];
    for (var g = 0; g < groups.length; g++) {
      final group = groups[g];
      if (g > 0) {
        items.add(Container(
          width: 1,
          height: 12,
          margin: const EdgeInsets.symmetric(horizontal: 8),
          color: AppPalette.border,
        ));
      }
      items.add(Text(
        group.title,
        style: TextStyle(
          color: AppPalette.textPrimary,
          fontSize: 10,
          fontWeight: FontWeight.w600,
          height: 1.1,
        ),
      ));
      for (final line in group.lines) {
        items.add(const SizedBox(width: 8));
        items.add(LegendLineItem(line));
      }
    }
    final strip = Padding(
      padding: const EdgeInsets.symmetric(horizontal: 6),
      child: HorizontalWheelScroll(
        children: items,
        enableTouch: enableTouch,
      ),
    );
    if (maxWidth == null) return strip;
    return ConstrainedBox(
      constraints: BoxConstraints(maxWidth: maxWidth!),
      child: strip,
    );
  }
}