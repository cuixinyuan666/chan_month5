/// 龙虎榜主图事件标记专项套件（2026-12-17，第三个爬虫指标）。
///
/// 覆盖本轮改动（照百度正确模型接入）：
/// - 母类「龙虎榜」下涨幅偏离/跌幅偏离/振幅/换手率/其他五项独立指标，
///   只挂 K0、默认全关；分类在导出脚本写死 category 列，APP 不猜；
/// - 防未来：龙虎榜 T 日盘后公布，effective_date = trade_date + 1
///   自然日写死导出，事件只对齐到 >= effective_date 第一根 K，
///   不出现在 trade_date 当日，步进未到不显示、不读数；
/// - 同日/同根多事件全部保留，布局横向错开/纵向叠层；
/// - 颜色分方向（净买红在最低价下方/净卖绿在最高价上方/净额零灰），
///   形状分类型（三角/倒三角/菱形/圆点/方块）；
/// - 开关：单图全局集；分窗每窗本地开启集、互不影响，全局集不串窗；
/// - 面板每窗入口并入本层（sharedLevelItem）、母类折叠、项右侧数值；
/// - chip 已开启+数值；顶栏图例合成一组「龙虎榜」只图形+名称，
///   分窗取各窗本地开启集并集；
/// - 十字信息含龙虎榜读数（最近已生效事件日期/类型/净额，
///   与指标栏同源、与开关解耦、防未来管读数）。
import 'package:chan_kline/data/crawler_billboard.dart';
import 'package:chan_kline/models/bar_feature_lookup.dart';
import 'package:chan_kline/models/chart_indicator.dart';
import 'package:chan_kline/models/math_indicator_config.dart';
import 'package:chan_kline/widgets/indicator_legend.dart';
import 'package:chan_kline/widgets/indicator_picker_overlay.dart';

import '../robot_verify_flutter_test.dart';
import '../robot_verify_model.dart';

const String kBillboard20261217SuiteId = 'billboard_20261217';

Future<RobotVerifyPhase> runBillboardFlutterTestPhase({
  required String klineRoot,
}) {
  return runFlutterTestJsonPhase(
    phaseId: 'flutter_test_billboard',
    workingDirectory: klineRoot,
    testPathArgs: [
      'test/crawler_billboard_test.dart',
      'test/billboard_picker_toggle_test.dart',
    ],
  );
}

Future<RobotVerifyPhase> runBillboardInProcessPhase() async {
  const phaseId = 'inprocess_billboard';
  final checks = <Map<String, Object?>>[];
  void check(String id, bool ok, Map<String, Object?> data) {
    checks.add({'id': id, 'ok': ok, ...data});
  }

  final catalog = buildMainIndicatorCatalog(3);
  final bb = catalog.where((e) => e.kind.isBillboard).toList();

  // ① 母类与五项：嵌入百度母类、子分组「龙虎榜」、只挂 K0、标签与类别映射
  check(
    'billboard_category_and_five_items',
    bb.length == 5 &&
        bb.every((e) => e.kind.categoryLabel == '百度') &&
        bb.every((e) => e.kind.subCategoryLabel == '龙虎榜') &&
        bb.every((e) => e.kn == 0) &&
        bb.map((e) => e.label).join('|') == '涨幅偏离|跌幅偏离|振幅|换手率|其他' &&
        bb.map((e) => e.kind.billboardCategory).toSet().length ==
            BillboardCategory.values.length,
    {'labels': bb.map((e) => e.label).toList()},
  );

  // ② 默认全关（单图默认集不含龙虎榜，catalog 仍在，K0 层全选含五项）
  final def = defaultMainIndicatorsK0();
  check(
    'default_all_five_off',
    bb.every((m) => !def.contains(m) && catalog.contains(m)) &&
        !def.any((e) => e.kind.isBillboard) &&
        bb.every(mainIndicatorsForLevel(0, catalog).contains),
    {'defaultMain': def.length},
  );

  // ③ 防未来对齐 + 同日多事件不丢 + 步进截断 + 引号 reason
  const csv = '''
effective_date,trade_date,category,reason,buy_amt,sell_amt,net_amt,chg
2025-09-04,2025-09-03,涨幅偏离,日涨幅偏离值达到7%的前5只证券,188314585.0,133660859.0,54653726.0,10.0457
2025-09-04,2025-09-03,涨幅偏离,"连续三个交易日内,涨幅偏离值累计达到20%的证券",383744290.75,275267588.6,108476702.15,10.0457
2025-09-06,2025-09-05,振幅,日振幅值达到15%的前5只证券,474100942.6,213080596.95,261020345.65,3.0189
2025-09-06,2025-09-05,换手率,日换手率达到20%的前5只证券,474100942.6,213080596.95,261020345.65,3.0189
2025-09-09,2025-09-08,跌幅偏离,日跌幅偏离值达到7%的前5只证券,10000000.0,62000000.0,-52000000.0,-9.5
''';
  final rows = parseBillboardCsv(csv);
  final bars = [
    DateTime(2025, 9, 3),
    DateTime(2025, 9, 4),
    DateTime(2025, 9, 5),
    DateTime(2025, 9, 8),
    DateTime(2025, 9, 9),
  ];
  final byBar = billboardEventsByBar(rows: rows, barDates: bars, stepBarIdx: 4);
  final stepped = billboardEventsByBar(
    rows: rows,
    barDates: bars,
    stepBarIdx: 0,
  );
  check(
    'no_lookahead_same_day_multi_step_cutoff',
    rows.length == 5 &&
        rows[1].reason.contains(',') &&
        byBar.keys.join(',') == '1,3,4' &&
        byBar[1]!.length == 2 &&
        byBar[3]!.length == 2 &&
        stepped.isEmpty,
    {'byBar': byBar.keys.toList(), 'rows': rows.length},
  );

  // ④ 读数与十字：最近已生效、生效日前为空、文本档位
  final before = billboardValueTextsAtBar(rows, bars, 0);
  final texts = billboardValueTextsAtBar(rows, bars, 4);
  final cross = billboardCrosshairTooltipRows(
    rows: rows,
    barDates: bars,
    barIdx: 4,
  );
  final crossBefore = billboardCrosshairTooltipRows(
    rows: rows,
    barDates: bars,
    barIdx: 0,
  );
  check(
    'readout_and_crosshair_latest_effective',
    before.isEmpty &&
        texts[BillboardCategory.rise] == '净买+1.08亿' &&
        texts[BillboardCategory.amplitude] == '净买+2.61亿' &&
        texts[BillboardCategory.fall] == '净卖-0.52亿' &&
        cross.length == 1 &&
        cross.single.label == '龙虎榜' &&
        cross.single.value.contains('2025-09-08') &&
        cross.single.value.contains('跌幅偏离') &&
        crossBefore.isEmpty,
    {'texts': texts.values.toList(), 'crosshair': cross.length},
  );

  // ⑤ 标记布局：颜色/上下侧分方向，同根横向错开、槽窄纵向叠层
  final wide = billboardMarkerLayout(byBar, 24);
  final narrow = billboardMarkerLayout(byBar, 8);
  final thuWide = wide.where((m) => m.barIdx == 1).toList();
  final thuNarrow = narrow.where((m) => m.barIdx == 1).toList();
  final fall = wide.singleWhere(
    (m) => m.row.category == BillboardCategory.fall,
  );
  check(
    'marker_layout_direction_and_stacking',
    BillboardStyle.colorOfNet(1) == BillboardStyle.netBuyColor &&
        BillboardStyle.colorOfNet(-1) == BillboardStyle.netSellColor &&
        BillboardStyle.colorOfNet(0) == BillboardStyle.flatColor &&
        thuWide.length == 2 &&
        thuWide.map((m) => m.centerFraction).toSet().length == 2 &&
        thuWide.every((m) => m.layer == 0 && m.below) &&
        thuNarrow.map((m) => m.layer).join(',') == '0,1' &&
        !fall.below,
    {'wide': thuWide.length, 'narrowLayers': thuNarrow.length},
  );

  // ⑥ 分窗每窗独立：本地开启集只画本窗（selected 已换成本窗集）
  final k1On = drawnMainIndicatorsForLevel(
    level: 1,
    selected: {
      const MainChartIndicator.kn(1),
      const MainChartIndicator.billboardRise(0),
    },
    muted: const {},
    catalog: catalog,
  );
  final k0None = drawnMainIndicatorsForLevel(
    level: 0,
    selected: {const MainChartIndicator.kn(0)},
    muted: const {},
    catalog: catalog,
  );
  check(
    'subwindow_per_level_independent',
    k1On.contains(const MainChartIndicator.billboardRise(0)) &&
        !k1On.contains(const MainChartIndicator.billboardFall(0)) &&
        !k0None.any((e) => e.kind.isBillboard),
    {'k1On': k1On.length, 'k0None': k0None.length},
  );

  // ⑦ 面板层级：分窗 catalog 只有本层 + 龙虎榜跨层项 → 只列本层（无 K0 区块）
  final lv1Catalog = catalog
      .where((e) => e.displayLevel == 1 || e.kind.isBillboard)
      .toList();
  final lv1Levels = pickerVisibleLevels<MainChartIndicator>(
    lv1Catalog,
    (e) => e.displayLevel,
    sharedLevelItem: (e) => e.kind.isBillboard,
  );
  check(
    'panel_levels_shared_billboard',
    lv1Levels.length == 1 &&
        lv1Levels.single == 1 &&
        bb.every(lv1Catalog.contains),
    {'lv1Levels': lv1Levels},
  );

  // ⑧ 图例：合成一组「龙虎榜」、只列已勾选、只图形+名称；分窗并集不串窗
  final groups = buildIndicatorLegends(
    mains: {
      const MainChartIndicator.billboardRise(0),
      const MainChartIndicator.billboardAmplitude(0),
    },
    subs: const {},
    mathConfig: const MathIndicatorConfig(),
  );
  final union = captionLegendMains(
    splitActive: true,
    singleMains: const {},
    splitMains: {
      const MainChartIndicator.kn(1),
      const MainChartIndicator.billboardFall(0),
    },
    splitWindowBillboardOn: [
      {const MainChartIndicator.billboardRise(0)},
      {const MainChartIndicator.billboardTurnover(0)},
    ],
  );
  check(
    'legend_billboard_selected_only_and_union',
    groups.length == 1 &&
        groups.single.title == '龙虎榜' &&
        groups.single.lines.map((l) => l.label).join('|') == '涨幅偏离|振幅' &&
        groups.single.lines.first.billboardCategory == BillboardCategory.rise &&
        union.contains(const MainChartIndicator.billboardRise(0)) &&
        union.contains(const MainChartIndicator.billboardTurnover(0)) &&
        !union.contains(const MainChartIndicator.billboardFall(0)) &&
        union.contains(const MainChartIndicator.kn(1)),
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

Future<List<RobotVerifyPhase>> runBillboard20261217Phases({
  required String klineRoot,
  bool skipFlutterTest = false,
}) async {
  return [
    if (!skipFlutterTest)
      await runBillboardFlutterTestPhase(klineRoot: klineRoot),
    await runBillboardInProcessPhase(),
  ];
}
