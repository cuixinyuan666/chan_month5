/// 百度母类面板与配色专项套件（2026-12-17）。
///
/// 适配本轮改动（用户确认的方案 A + 多红空绿）：
/// - 「百度价位」改名「百度」母类（与延伸/均线/筹码峰同级），下含六项独立指标：
///   短期支撑/短期压力/长期支撑/长期压力/多头止损/空头止损；
/// - 面板展开口径：点左侧展开箭头只展开 Kn 层级；延伸/均线/筹码峰/百度等母类
///   不再继续折叠（母类标题行与箭头图标保留），展开 K 后直接列出全部指标项；
/// - 分窗各层窗口面板：百度母类并入本层区块（不额外冒出 K0 区块），六项跨层同步；
/// - 默认六项全勾（无 CSV 不画）；
/// - 配色统一：支撑侧（短期支撑/长期支撑/多头止损）红、
///   压力侧（短期压力/长期压力/空头止损）绿。
import 'dart:ui' show Color;

import 'package:chan_kline/data/crawler_levels.dart';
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

  // ② 默认六项全勾（单图默认集 + 分窗默认集）
  final defK0 = defaultMainIndicatorsK0();
  final defSplit = defaultLevelWindowMainIndicators([0, 1, 2]);
  check(
    'default_all_six_on',
    baidu.every((b) => defK0.contains(b) && defSplit.contains(b)) &&
        baidu.every((b) => catalog.contains(b)),
    {'defaultMain': defK0.length, 'defaultSplit': defSplit.length},
  );

  // ③ 分窗跨层同步：勾选则各层窗口都画；单独关掉一项只少那一项
  final selOn = <MainChartIndicator>{
    MainChartIndicator.kn(0),
    MainChartIndicator.kn(1),
    MainChartIndicator.kn(2),
    ...baiduMainIndicators,
  };
  Set<MainChartIndicator> drawnAt(int lv, Set<MainChartIndicator> sel) =>
      drawnMainIndicatorsForLevel(
        level: lv,
        selected: sel,
        muted: const {},
        catalog: catalog,
      );
  final first = baiduMainIndicators.first;
  final selOffOne = selOn.difference({first});
  check(
    'subwindow_cross_level_sync',
    [0, 1, 2].every((lv) => baiduMainIndicators.every(drawnAt(lv, selOn).contains)) &&
        [0, 1, 2].every((lv) => !drawnAt(lv, selOffOne).contains(first)) &&
        [0, 1, 2]
            .every((lv) => drawnAt(lv, selOffOne).contains(baiduMainIndicators[1])),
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

  // ⑥ 图例：组名「百度」，全选六行、只勾两项只列两项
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
  check(
    'legend_baidu_selected_only',
    allGroups.length == 1 &&
        allGroups.single.title == '百度' &&
        allGroups.single.lines.length == 6 &&
        partialGroups.length == 1 &&
        partialGroups.single.lines.map((l) => l.label).join('|') ==
            '短期压力|长期支撑',
    {
      'allLines': allGroups.isEmpty
          ? 0
          : allGroups.single.lines.map((l) => l.label).toList(),
      'partialLines': partialGroups.isEmpty
          ? 0
          : partialGroups.single.lines.map((l) => l.label).toList(),
    },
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