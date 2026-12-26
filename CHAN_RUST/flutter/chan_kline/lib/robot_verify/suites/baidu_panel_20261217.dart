/// 百度母类面板 / 配色 / 标记 / 数值专项套件（2026-12-17，二次修正版）。
///
/// 覆盖本轮改动（用户确认的 4 个 bug 修复）：
/// - 百度母类六项：短期支撑/短期压力/长期支撑/长期压力/多头止损/空头止损；
/// - 百度分类下所有指标默认关闭（单图与分窗默认集均不含六项）；
/// - 指标数值（含百度六项）不再放进顶栏图例：图例只保留图形+名称；
///   数值改在窗内指标栏（chip 读数条）对应指标名后与面板项右侧显示；
///   分窗顶栏图例保留「百度」组，按各层窗本地开启集并集展示图形+名称（不带数值）；
/// - 左侧箭头展开主图/副图指标后直接展示 Kn 层级及其下各母类标题行
///   （延伸/均线/筹码峰/百度等），无需再点 Kn；母类内部仍默认折叠；
/// - 百度指标纳入十字信息（与指标栏同源：当前根及之前最近一组已生效快照）；
/// - 分窗各层级百度开关互相独立（本窗本地开启集，默认全关，不写全局勾选集），
///   展开百度后点击任一指标项可在本窗选中/取消，且不影响其它层窗口；
///   单图与分窗集不再互相镜像；
/// - 顶部名称条 / 图例顺序与选择面板从上到下一致（层级→母类→层内序），
///   分窗里百度并入本层母类末尾、不再前置；
/// - 标记改版：短期空心三角（支撑尖端朝上/压力尖端朝下），长期空心菱形
///   （正方形旋转 45°），止损空心点；三角/菱形按朝向那一侧的顶点对齐价位线；
/// - 配色统一：支撑侧红、压力侧绿。
import 'dart:ui' show Color;

import 'package:chan_kline/data/crawler_levels.dart';
import 'package:chan_kline/models/bar_feature_lookup.dart';
import 'package:chan_kline/models/chart_indicator.dart';
import 'package:chan_kline/models/math_indicator_config.dart';
import 'package:chan_kline/widgets/indicator_legend.dart';
import 'package:chan_kline/widgets/indicator_picker_overlay.dart';

import '../robot_verify_flutter_test.dart';
import '../robot_verify_model.dart';

const String kBaiduPanel20261217SuiteId = 'baidu_panel_20261217';

Future<RobotVerifyPhase> runBaiduPanelFlutterTestPhase({
  required String klineRoot,
}) {
  return runFlutterTestJsonPhase(
    phaseId: 'flutter_test_baidu_panel',
    workingDirectory: klineRoot,
    testPathArgs: [
      'test/crawler_levels_test.dart',
      'test/indicator_picker_hierarchy_test.dart',
      'test/baidu_picker_toggle_test.dart',
    ],
  );
}

Future<RobotVerifyPhase> runBaiduPanelInProcessPhase() async {
  const phaseId = 'inprocess_baidu_panel';
  final checks = <Map<String, Object?>>[];
  void check(String id, bool ok, Map<String, Object?> data) {
    checks.add({'id': id, 'ok': ok, ...data});
  }

  final catalog = buildMainIndicatorCatalog(3);
  final k0 = catalog.where((e) => e.displayLevel == 0).toList();
  final baidu = k0.where((e) => e.kind.isBaiduLevel).toList();

  // ① 母类命名与六项：分类「百度」、与延伸/均线/筹码峰同级、标签与字段映射
  check(
    'baidu_category_and_six_items',
    baidu.length == 6 &&
        baidu.every((e) => e.kind.categoryLabel == '百度') &&
        ['延伸', '均线', '筹码峰']
            .every((c) => k0.any((e) => e.kind.categoryLabel == c)) &&
        baidu.map((e) => e.label).join('|') ==
            '短期支撑|短期压力|长期支撑|长期压力|多头止损|空头止损' &&
        baidu.map((e) => e.kind.baiduField).toSet().length ==
            BaiduLevelField.values.length,
    {
      'labels': baidu.map((e) => e.label).toList(),
      'categories': baidu.map((e) => e.kind.categoryLabel).toSet().toList(),
    },
  );

  // ② 默认全部关闭（单图默认集 + 分窗默认集均不含百度六项，但 catalog 仍在）
  final defK0 = defaultMainIndicatorsK0();
  final defSplit = defaultLevelWindowMainIndicators([0, 1, 2]);
  check(
    'default_all_six_off',
    baidu.every((b) =>
        !defK0.contains(b) &&
        !defSplit.contains(b) &&
        catalog.contains(b)) &&
        !defK0.any((e) => e.kind.isBaiduLevel) &&
        !defSplit.any((e) => e.kind.isBaiduLevel),
    {'defaultMain': defK0.length, 'defaultSplit': defSplit.length},
  );

  // ③ 分窗各层级独立：本地静音一项只影响本窗，其它层照画且其余五项照画
  final selOn = <MainChartIndicator>{
    MainChartIndicator.kn(0),
    MainChartIndicator.kn(1),
    MainChartIndicator.kn(2),
    ...baiduMainIndicators,
  };
  Set<MainChartIndicator> drawnAt(
          int lv, Set<MainChartIndicator> sel, Set<MainChartIndicator> muted) =>
      drawnMainIndicatorsForLevel(
        level: lv,
        selected: sel,
        muted: muted,
        catalog: catalog,
      );
  final first = baiduMainIndicators.first;
  check(
    'subwindow_per_level_independent',
    [0, 1, 2].every((lv) =>
            baiduMainIndicators.every(drawnAt(lv, selOn, const {}).contains)) &&
        !drawnAt(1, selOn, {first}).contains(first) &&
        drawnAt(1, selOn, {first}).contains(baiduMainIndicators[1]) &&
        drawnAt(0, selOn, const {}).contains(first) &&
        drawnAt(2, selOn, const {}).contains(first),
    {'levels': [0, 1, 2]},
  );

  // ④ 面板层级：分窗 catalog 只有本层 + 百度跨层项 → 层级列表只列本层（无 K0 区块）
  final lv1Catalog = catalog
      .where((e) => e.displayLevel == 1 || e.kind.isBaiduLevel)
      .toList();
  final lv1Levels = pickerVisibleLevels<MainChartIndicator>(
    lv1Catalog,
    (e) => e.displayLevel,
    sharedLevelItem: (e) => e.kind.isBaiduLevel,
  );
  // 单图 catalog 不启用跨层并入：层级仍为 0..3
  final singleLevels = pickerVisibleLevels<MainChartIndicator>(
    catalog,
    (e) => e.displayLevel,
  );
  check(
    'panel_levels_shared_baidu',
    lv1Levels.length == 1 &&
        lv1Levels.single == 1 &&
        singleLevels.join(',') == '0,1,2,3' &&
        // K1 区块内确实能拿到百度六项（并入本层）
        baidu.every((b) => lv1Catalog.contains(b)),
    {'lv1Levels': lv1Levels, 'singleLevels': singleLevels},
  );

  // ⑤ 配色统一：支撑侧红、压力侧绿（两色）
  const red = Color(0xFFFF1744);
  const green = Color(0xFF00C853);
  final colorOk = BaiduLevelStyle.colorOf(BaiduLevelField.shortSupport) == red &&
      BaiduLevelStyle.colorOf(BaiduLevelField.longSupport) == red &&
      BaiduLevelStyle.colorOf(BaiduLevelField.stopLossBull) == red &&
      BaiduLevelStyle.colorOf(BaiduLevelField.shortResistance) == green &&
      BaiduLevelStyle.colorOf(BaiduLevelField.longResistance) == green &&
      BaiduLevelStyle.colorOf(BaiduLevelField.stopLossBear) == green;
  final colorCount = {
    for (final f in BaiduLevelField.values) BaiduLevelStyle.colorOf(f),
  }.length;
  check(
    'unified_red_green_colors',
    colorOk && colorCount == 2,
    {'distinctColors': colorCount},
  );

  // ⑥ 标记改版：短三角/长菱形/止损点 + 支撑朝上/压力朝下 + 顶点对齐价位线
  const r = 4.6;
  var anchorOk = true;
  for (final f in BaiduLevelField.values) {
    final b = baiduMarkerPath(f, 50, 100, r).getBounds();
    switch (BaiduLevelStyle.patternOf(f)) {
      case BaiduLinePattern.hollowTriangle:
      case BaiduLinePattern.hollowDiamond:
        if (BaiduLevelStyle.pointsUp(f)) {
          anchorOk = anchorOk && (b.top - 100).abs() < 1e-6;
        } else {
          anchorOk = anchorOk && (b.bottom - 100).abs() < 1e-6;
        }
      case BaiduLinePattern.hollowDot:
        anchorOk = anchorOk && (b.center.dy - 100).abs() < 1e-6;
    }
  }
  final diamondBounds =
      baiduMarkerPath(BaiduLevelField.longSupport, 0, 0, r).getBounds();
  check(
    'marker_shapes_direction_vertex_anchor',
    BaiduLevelStyle.patternOf(BaiduLevelField.shortSupport) ==
            BaiduLinePattern.hollowTriangle &&
        BaiduLevelStyle.patternOf(BaiduLevelField.shortResistance) ==
            BaiduLinePattern.hollowTriangle &&
        BaiduLevelStyle.patternOf(BaiduLevelField.longSupport) ==
            BaiduLinePattern.hollowDiamond &&
        BaiduLevelStyle.patternOf(BaiduLevelField.longResistance) ==
            BaiduLinePattern.hollowDiamond &&
        BaiduLevelStyle.patternOf(BaiduLevelField.stopLossBull) ==
            BaiduLinePattern.hollowDot &&
        BaiduLevelStyle.pointsUp(BaiduLevelField.shortSupport) &&
        BaiduLevelStyle.pointsUp(BaiduLevelField.longSupport) &&
        !BaiduLevelStyle.pointsUp(BaiduLevelField.shortResistance) &&
        !BaiduLevelStyle.pointsUp(BaiduLevelField.longResistance) &&
        anchorOk &&
        (diamondBounds.width - r * 2).abs() < 1e-6 &&
        (diamondBounds.height - r * 2).abs() < 1e-6,
    {'vertexAnchorOk': anchorOk},
  );

  // ⑦ 图例：组名「百度」，全选六行、只勾两项只列两项；只留名称+图形，不含数值，朝向随字段
  final allGroups = buildIndicatorLegends(
    mains: baiduMainIndicators.toSet(),
    subs: const {},
    mathConfig: const MathIndicatorConfig(),
  );
  final partialGroups = buildIndicatorLegends(
    mains: {
      const MainChartIndicator.baiduShortResistance(0),
      const MainChartIndicator.baiduLongSupport(0),
    },
    subs: const {},
    mathConfig: const MathIndicatorConfig(),
  );
  final allLines = allGroups.isEmpty
      ? const <LegendLine>[]
      : allGroups.single.lines;
  final pressureTri = allLines.where(
      (l) => l.baiduPattern == BaiduLinePattern.hollowTriangle && !l.baiduPointsUp);
  final supportTri = allLines
      .where((l) => l.baiduPattern == BaiduLinePattern.hollowTriangle && l.baiduPointsUp);
  final diamonds = allLines
      .where((l) => l.baiduPattern == BaiduLinePattern.hollowDiamond);
  check(
    'legend_baidu_selected_only_names_and_direction',
    allGroups.length == 1 &&
        allGroups.single.title == '百度' &&
        allLines.length == 6 &&
        allLines.every((l) => !RegExp(r'\d').hasMatch(l.label)) &&
        allLines.map((l) => l.label).join('|') ==
            '短期支撑|短期压力|长期支撑|长期压力|多头止损|空头止损' &&
        partialGroups.length == 1 &&
        partialGroups.single.lines.map((l) => l.label).join('|') ==
            '短期压力|长期支撑' &&
        supportTri.length == 1 &&
        pressureTri.length == 1 &&
        diamonds.length == 2 &&
        diamonds.any((l) => l.baiduPointsUp) &&
        diamonds.any((l) => !l.baiduPointsUp),
    {
      'allLines': allLines.map((l) => l.label).toList(),
      'diamonds': diamonds.length,
    },
  );

  // ⑧ 数值改在指标栏 / 十字信息：取当前步及之前最近一组已生效快照；生效日前为空
  const csv = '''
effective_date,crawl_date,short_support,short_resistance,long_support,long_resistance,stop_loss_bull,stop_loss_bear
2026-12-15,2026-12-14,1.10,1.27,1.10,1.91,1.21,1.02
2026-12-17,2026-12-16,1.09,1.27,1.09,1.91,1.28,0.97
''';
  final rows = parseBaiduLevelsCsv(csv);
  final bars = [
    for (var i = 0; i < 6; i++) DateTime(2026, 12, 14).add(Duration(days: i)),
  ];
  // 12/14 下标0：生效日前；12/15 下标1：第一组；12/16 下标2：沿用 12/15 组；
  // 12/17 下标3：第二组；12/19 下标5（最后一步）：沿用最近一组 12/17。
  final before = baiduLevelValuesAtBar(rows, bars, 0);
  final atFirst = baiduLevelValuesAtBar(rows, bars, 1);
  final carry = baiduLevelValuesAtBar(rows, bars, 2);
  final latest = baiduLevelValuesAtBar(rows, bars, 5);
  final chipTexts = baiduLevelValueTextsAtBar(rows, bars, 2);
  final crosshair = baiduCrosshairTooltipRows(
      rows: rows, barDates: bars, barIdx: 2);
  final crosshairBefore = baiduCrosshairTooltipRows(
      rows: rows, barDates: bars, barIdx: 0);
  check(
    'readout_values_and_crosshair_latest_snapshot',
    before.isEmpty &&
        atFirst[BaiduLevelField.shortSupport] == 1.10 &&
        carry[BaiduLevelField.stopLossBear] == 1.02 &&
        latest[BaiduLevelField.shortSupport] == 1.09 &&
        latest[BaiduLevelField.stopLossBear] == 0.97 &&
        latest.length == 6 &&
        chipTexts[BaiduLevelField.shortSupport] == '1.10' &&
        chipTexts[BaiduLevelField.stopLossBear] == '1.02' &&
        chipTexts.length == 6 &&
        crosshair.length == 6 &&
        crosshair.any((r) => r.label == '百度短期支撑' && r.value == '【1.10】') &&
        crosshair.any((r) => r.label == '百度空头止损' && r.value == '【1.02】') &&
        crosshairBefore.isEmpty,
    {
      'before': before.length,
      'latest': latest.length,
      'chipTexts': chipTexts.length,
      'crosshair': crosshair.length,
    },
  );

  // ⑨ 顺序：顶部名称条/图例与面板一致，分窗 K1 窗里百度排在 K1 连线之后（不前置）
  final k1List = <MainChartIndicator>[
    const MainChartIndicator.baiduStopLossBear(0),
    const MainChartIndicator.line(1),
    const MainChartIndicator.kn(1),
    const MainChartIndicator.baiduShortSupport(0),
    const MainChartIndicator.combine(1),
  ]..sort((a, b) =>
      compareMainIndicatorsByPanelOrder(a, b, windowLevel: 1));
  final k1Labels = k1List.map((e) => e.label).toList();
  final singleList = <MainChartIndicator>[
    const MainChartIndicator.baiduShortSupport(0),
    const MainChartIndicator.line(0),
    const MainChartIndicator.chipHistogram(0),
    const MainChartIndicator.kn(0),
  ]..sort(compareMainIndicatorsByPanelOrder);
  final singleLabels = singleList.map((e) => e.label).toList();
  check(
    'top_name_order_matches_panel',
    k1Labels.join('|') == 'K1|K1合并|K1连线|短期支撑|空头止损' &&
        singleLabels.join('|') == 'K0|K0连线|筹码分布直方图|短期支撑',
    {'k1': k1Labels, 'single': singleLabels},
  );

  final failed = <String>[
    for (final c in checks)
      if (c['ok'] != true) c['id'] as String,
  ];
  return RobotVerifyPhase(
    id: phaseId,
    ok: failed.isEmpty,
    details: {'checks': checks, 'failed': failed},
  );
}

Future<List<RobotVerifyPhase>> runBaiduPanel20261217Phases({
  required String klineRoot,
  bool skipFlutterTest = false,
}) async {
  return [
    if (!skipFlutterTest)
      await runBaiduPanelFlutterTestPhase(klineRoot: klineRoot),
    await runBaiduPanelInProcessPhase(),
  ];
}