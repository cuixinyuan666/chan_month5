/// 两融副图专项套件（2026-12-17，第二个爬虫指标）。
///
/// 覆盖本轮改动（照百度正确模型接入）：
/// - 母类「两融」下融资净买入（柱）/融资余额占比（线）/融券余额（线）
///   三项独立指标，只挂 K0、默认全关；
/// - 防未来：effective_date = trade_date + 1 自然日写死导出，
///   每行只对齐到 >= effective_date 第一根 K，步进未到不显示；
/// - 空值断线：字段为空的根序列为 null，不填充旧值；
/// - 开关：单图全局集；分窗每窗本地开启集、互不影响，全局集两融不串窗；
/// - 面板每窗入口并入本层（sharedLevelItem）、母类折叠、项右侧数值；
/// - chip 已开启+数值；顶栏图例合成一组「两融」只图形+名称，
///   分窗取各窗本地开启集并集；
/// - 十字信息含两融三项读数（最近已生效，与指标栏同源、与开关解耦）。
import 'package:chan_kline/data/crawler_margin.dart';
import 'package:chan_kline/models/bar_feature_lookup.dart';
import 'package:chan_kline/models/chart_indicator.dart';
import 'package:chan_kline/models/math_indicator_config.dart';
import 'package:chan_kline/widgets/indicator_legend.dart';
import 'package:chan_kline/widgets/indicator_picker_overlay.dart';

import '../robot_verify_flutter_test.dart';
import '../robot_verify_model.dart';

const String kMargin20261217SuiteId = 'margin_20261217';

Future<RobotVerifyPhase> runMarginFlutterTestPhase({
  required String klineRoot,
}) {
  return runFlutterTestJsonPhase(
    phaseId: 'flutter_test_margin',
    workingDirectory: klineRoot,
    testPathArgs: [
      'test/crawler_margin_test.dart',
      'test/margin_picker_toggle_test.dart',
    ],
  );
}

Future<RobotVerifyPhase> runMarginInProcessPhase() async {
  const phaseId = 'inprocess_margin';
  final checks = <Map<String, Object?>>[];
  void check(String id, bool ok, Map<String, Object?> data) {
    checks.add({'id': id, 'ok': ok, ...data});
  }

  final catalog = buildSubIndicatorCatalog(3);
  final margin = catalog.where((e) => e.kind.isMargin).toList();

  // ① 母类与三项：分类「两融」、只挂 K0、标签与字段映射
  check(
    'margin_category_and_three_items',
    margin.length == 3 &&
        margin.every((e) => e.kind.categoryLabel == '两融') &&
        margin.every((e) => e.kn == 0) &&
        margin.map((e) => e.label).join('|') == '融资净买入|融资余额占比|融券余额' &&
        margin.map((e) => e.kind.marginField).toSet().length ==
            MarginField.values.length,
    {'labels': margin.map((e) => e.label).toList()},
  );

  // ② 默认全关（单图默认集不含两融，catalog 仍在，K0 层全选含三项）
  final def = defaultSubIndicatorsK0();
  check(
    'default_all_three_off',
    margin.every((m) => !def.contains(m) && catalog.contains(m)) &&
        !def.any((e) => e.kind.isMargin) &&
        margin.every(subIndicatorsForLevel(0, catalog).contains),
    {'defaultSub': def.length},
  );

  // ③ 防未来对齐 + 步进截断 + 空值断线
  const csv = '''
effective_date,trade_date,rzjme,rzyezb,rqye,rzye
2026-12-12,2026-12-11,2496242.0,2.51206376,0.0,65941085.0
2026-12-15,2026-12-14,111667.0,2.51631778,,66052752.0
2026-12-16,2026-12-15,-493966.0,2.56623839,120000.0,65558786.0
''';
  final rows = parseMarginCsv(csv);
  final bars = [
    DateTime(2026, 12, 11),
    DateTime(2026, 12, 14),
    DateTime(2026, 12, 15),
    DateTime(2026, 12, 16),
  ];
  final byBar = marginRowsByBar(rows: rows, barDates: bars, stepBarIdx: 3);
  final stepped = marginRowsByBar(rows: rows, barDates: bars, stepBarIdx: 1);
  final rq = marginSeriesAtBars(
    rows: rows,
    barDates: bars,
    stepBarIdx: 3,
    field: MarginField.shortBalance,
  );
  check(
    'no_lookahead_step_cutoff_null_break',
    byBar.keys.join(',') == '1,2,3' &&
        byBar[1]!.tradeDate == DateTime(2026, 12, 11) &&
        stepped.keys.join(',') == '1' &&
        rq[0] == null &&
        rq[1] == 0.0 &&
        rq[2] == null &&
        rq[3] == 120000.0,
    {'byBar': byBar.keys.toList(), 'stepped': stepped.keys.toList()},
  );

  // ④ 读数与十字：最近已生效、生效日前为空、文本档位
  final before = marginValuesAtBar(rows, bars, 0);
  final texts = marginValueTextsAtBar(rows, bars, 3);
  final cross = marginCrosshairTooltipRows(
    rows: rows,
    barDates: bars,
    barIdx: 3,
  );
  final crossBefore = marginCrosshairTooltipRows(
    rows: rows,
    barDates: bars,
    barIdx: 0,
  );
  check(
    'readout_and_crosshair_latest_effective',
    before.isEmpty &&
        texts[MarginField.netBuy] == '-49.4万' &&
        texts[MarginField.balanceRatio] == '2.57%' &&
        texts[MarginField.shortBalance] == '12.0万' &&
        cross.length == 3 &&
        cross.any((r) => r.label == '两融融资净买入') &&
        crossBefore.isEmpty,
    {'texts': texts.values.toList(), 'crosshair': cross.length},
  );

  // ⑤ 分窗每窗独立：本地开启集只画本窗，全局集两融不串窗
  final sel = <SubChartIndicator>{
    const SubChartIndicator.volume(1),
    ...marginSubIndicators,
  };
  final k1None = drawnSubIndicatorsForLevel(
    level: 1,
    selected: sel,
    muted: const {},
  );
  final k1On = drawnSubIndicatorsForLevel(
    level: 1,
    selected: sel,
    muted: const {},
    localMarginOn: {const SubChartIndicator.marginNetBuy(0)},
  );
  check(
    'subwindow_per_level_independent',
    !k1None.any((e) => e.kind.isMargin) &&
        k1None.contains(const SubChartIndicator.volume(1)) &&
        k1On.contains(const SubChartIndicator.marginNetBuy(0)) &&
        !k1On.contains(const SubChartIndicator.marginBalanceRatio(0)),
    {'k1None': k1None.length, 'k1On': k1On.length},
  );

  // ⑥ 面板层级：分窗 catalog 只有本层 + 两融跨层项 → 只列本层（无 K0 区块）
  final lv1Catalog = catalog
      .where((e) => e.displayLevel == 1 || e.kind.isMargin)
      .toList();
  final lv1Levels = pickerVisibleLevels<SubChartIndicator>(
    lv1Catalog,
    (e) => e.displayLevel,
    sharedLevelItem: (e) => e.kind.isMargin,
  );
  check(
    'panel_levels_shared_margin',
    lv1Levels.length == 1 &&
        lv1Levels.single == 1 &&
        margin.every(lv1Catalog.contains),
    {'lv1Levels': lv1Levels},
  );

  // ⑦ 图例：合成一组「两融」、只列已勾选、只图形+名称；分窗并集
  final groups = buildIndicatorLegends(
    mains: const {},
    subs: {
      const SubChartIndicator.marginNetBuy(0),
      const SubChartIndicator.marginBalanceRatio(0),
    },
    mathConfig: const MathIndicatorConfig(),
  );
  final union = captionLegendSubs(
    splitActive: true,
    singleSubs: const {},
    splitSubs: {const SubChartIndicator.volume(1)},
    splitWindowMarginOn: [
      {const SubChartIndicator.marginNetBuy(0)},
      {const SubChartIndicator.marginShortBalance(0)},
    ],
  );
  check(
    'legend_margin_selected_only_and_union',
    groups.length == 1 &&
        groups.single.title == '两融' &&
        groups.single.lines.map((l) => l.label).join('|') == '融资净买入|融资余额占比' &&
        groups.single.lines.first.bar &&
        !groups.single.lines.last.bar &&
        union.contains(const SubChartIndicator.marginNetBuy(0)) &&
        union.contains(const SubChartIndicator.marginShortBalance(0)) &&
        union.contains(const SubChartIndicator.volume(1)),
    {
      'lines': groups.isEmpty
          ? const <String>[]
          : groups.single.lines.map((l) => l.label).toList(),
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

Future<List<RobotVerifyPhase>> runMargin20261217Phases({
  required String klineRoot,
  bool skipFlutterTest = false,
}) async {
  return [
    if (!skipFlutterTest) await runMarginFlutterTestPhase(klineRoot: klineRoot),
    await runMarginInProcessPhase(),
  ];
}
