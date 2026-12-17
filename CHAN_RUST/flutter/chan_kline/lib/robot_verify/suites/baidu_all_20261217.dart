/// 百度全部指标批量接入专项套件（2026-12-17，用户指令「将百度爬取的
/// 全部指标按合适的展示方式统一添加至主图或副图，后续再统一调整」）。
///
/// 覆盖本轮改动（照百度价位/两融/龙虎榜正确模型）：
/// - 主图母类「百度」新增目标价均/高/低（空心五角星价格标记）+
///   技术事件四类（经典三角/蜡烛体/指标菱形/摆动圆点，颜色分方向
///   看涨红贴最低价下方/看跌绿贴最高价上方/其他灰）七项；
/// - 副图五母类四十项：百度评分 12/百度分析 4/百度资金 13（净额柱）/
///   百度情绪 7/百度股东 4，每字段独立开关、默认全关、只挂 K0；
/// - 防未来：快照 effective=crawl+1、事件 effective=event+1 写死导出，
///   只对齐生效日首根 K，步进未到不显示不读数，快照孤立点断线；
/// - 单图全局集、分窗每窗本地开启集互不影响、全局集不串窗；
/// - chip/面板数值取最近已生效，顶栏图例只图形+名称（分窗并集），
///   十字读数分组汇总纳入全部字段、与开关解耦。
import 'package:chan_kline/data/crawler_baidu.dart';
import 'package:chan_kline/models/bar_feature_lookup.dart';
import 'package:chan_kline/models/chart_indicator.dart';
import 'package:chan_kline/models/math_indicator_config.dart';
import 'package:chan_kline/widgets/indicator_legend.dart';
import 'package:chan_kline/widgets/indicator_picker_overlay.dart';

import '../robot_verify_flutter_test.dart';
import '../robot_verify_model.dart';

const String kBaiduAll20261217SuiteId = 'baidu_all_20261217';

Future<RobotVerifyPhase> runBaiduAllFlutterTestPhase({
  required String klineRoot,
}) {
  return runFlutterTestJsonPhase(
    phaseId: 'flutter_test_baidu_all',
    workingDirectory: klineRoot,
    testPathArgs: [
      'test/crawler_baidu_test.dart',
      'test/baidu_all_picker_toggle_test.dart',
    ],
  );
}

Future<RobotVerifyPhase> runBaiduAllInProcessPhase() async {
  const phaseId = 'inprocess_baidu_all';
  final checks = <Map<String, Object?>>[];
  void check(String id, bool ok, Map<String, Object?> data) {
    checks.add({'id': id, 'ok': ok, ...data});
  }

  // ① 目录：主图七项归百度、副图四十项五母类，只挂 K0
  final mainCat = buildMainIndicatorCatalog(3);
  final subCat = buildSubIndicatorCatalog(3);
  final mains = mainCat
      .where((e) => e.kind.isBaiduTarget || e.kind.isBaiduEvent)
      .toList();
  final subs = subCat.where((e) => e.kind.isBaiduSub).toList();
  final byGroup = <String, int>{};
  for (final e in subs) {
    final sub = e.kind.subCategoryLabel ?? '';
    byGroup[sub] = (byGroup[sub] ?? 0) + 1;
  }
  check(
    'catalog_main7_sub40_groups',
    mains.length == 7 &&
        mains.every((e) => e.kind.categoryLabel == '百度' && e.kn == 0) &&
        subs.length == 40 &&
        subs.every((e) => e.kind.categoryLabel == '百度' && e.kn == 0) &&
        byGroup['评分'] == 5 &&
        byGroup['分析'] == 11 &&
        byGroup['资金'] == 13 &&
        byGroup['情绪'] == 7 &&
        byGroup['股东'] == 4 &&
        subs.map((e) => e.kind.baiduSubField).toSet().length == 40,
    {'byGroup': byGroup},
  );

  // ② 默认全关（单图默认集不含，catalog/层全选含全部）
  final defM = defaultMainIndicatorsK0();
  final defS = defaultSubIndicatorsK0();
  check(
    'default_all_off',
    !defM.any((e) => e.kind.isBaiduTarget || e.kind.isBaiduEvent) &&
        !defS.any((e) => e.kind.isBaiduSub) &&
        mains.every(mainIndicatorsForLevel(0, mainCat).contains) &&
        subs.every(subIndicatorsForLevel(0, subCat).contains),
    {'defaultMain': defM.length, 'defaultSub': defS.length},
  );

  // ③ 防未来 + 孤立点断线 + 读数
  const seriesCsv = '''
effective_date,crawl_date,field,value,extra
2026-09-04,2026-09-03,score_synthesis,45,
2026-12-15,2026-12-14,score_synthesis,51,
2026-12-15,2026-12-14,target_avg,11.46,185
2026-12-15,2026-12-14,fund_main_net,-680.49,
''';
  final series = parseBaiduSeriesCsv(seriesCsv);
  final bars = [
    DateTime(2026, 9, 3),
    DateTime(2026, 9, 4),
    DateTime(2026, 12, 14),
    DateTime(2026, 12, 15),
  ];
  final vals = baiduSeriesAtBars(
    rows: series,
    barDates: bars,
    stepBarIdx: 3,
    field: BaiduField.scoreSynthesis,
  );
  final texts = baiduValueTextsAtBar(series, bars, 3);
  check(
    'no_lookahead_isolated_points_readout',
    vals.toString() == '[null, 45.0, null, 51.0]' &&
        baiduValueTextsAtBar(series, bars, 0).isEmpty &&
        texts[BaiduField.targetAvg] == '11.46(185家)' &&
        texts[BaiduField.fundMainNet] == '-680万',
    {'vals': vals.toString(), 'texts': texts.values.toList()},
  );

  // ④ 技术事件：分类/方向/防未来/同日多事件/布局
  const eventsCsv = '''
effective_date,event_date,category,direction,name,close_price
2026-03-20,2026-03-19,classic,S,顶部三角形,1.74
2026-12-09,2026-12-08,oscillator,L,短期KST,1.13
2026-12-09,2026-12-08,oscillator,U,顺势指标（CCI）,1.13
2026-12-10,2026-12-09,oscillator,S,动量指标（Momentum）,1.1
''';
  final events = parseBaiduEventsCsv(eventsCsv);
  final evBars = [
    DateTime(2026, 12, 8),
    DateTime(2026, 12, 9),
    DateTime(2026, 12, 10),
  ];
  final byBar = baiduEventsByBar(rows: events, barDates: evBars, stepBarIdx: 2);
  final narrow = baiduEventLayout(byBar, 8);
  final step0 = baiduEventsByBar(rows: events, barDates: evBars, stepBarIdx: 0);
  check(
    'events_category_direction_layout',
    events.length == 4 &&
        byBar.keys.join(',') == '0,1,2' &&
        byBar[1]!.length == 2 &&
        step0.keys.join(',') == '0' &&
        narrow.where((m) => m.barIdx == 1).map((m) => m.layer).join(',') ==
            '0,1' &&
        BaiduStyle.eventBelowCandle(BaiduEventDirection.long) &&
        !BaiduStyle.eventBelowCandle(BaiduEventDirection.short),
    {'byBar': byBar.keys.toList()},
  );

  // ⑤ 分窗每窗独立 + 面板并层
  final k1Main = drawnMainIndicatorsForLevel(
    level: 1,
    selected: {
      const MainChartIndicator.kn(1),
      const MainChartIndicator.baiduTargetAvg(0),
    },
    muted: const {},
    catalog: mainCat,
  );
  final k1Sub = drawnSubIndicatorsForLevel(
    level: 1,
    selected: {const SubChartIndicator.baiduScoreSynthesis(0)},
    muted: const {},
    localBaiduOn: {const SubChartIndicator.baiduFundMainNet(0)},
  );
  final lv1Catalog =
      subCat.where((e) => e.displayLevel == 1 || e.kind.isBaiduSub).toList();
  final lv1Levels = pickerVisibleLevels<SubChartIndicator>(
    lv1Catalog,
    (e) => e.displayLevel,
    sharedLevelItem: (e) => e.kind.isBaiduSub,
  );
  check(
    'subwindow_per_level_independent',
    k1Main.contains(const MainChartIndicator.baiduTargetAvg(0)) &&
        k1Sub.contains(const SubChartIndicator.baiduFundMainNet(0)) &&
        !k1Sub.contains(const SubChartIndicator.baiduScoreSynthesis(0)) &&
        lv1Levels.length == 1 &&
        lv1Levels.single == 1 &&
        subs.every(lv1Catalog.contains),
    {'lv1Levels': lv1Levels},
  );

  // ⑥ 图例分组 + 分窗并集 + 十字汇总
  final groups = buildIndicatorLegends(
    mains: {
      const MainChartIndicator.baiduTargetAvg(0),
      const MainChartIndicator.baiduEventClassic(0),
    },
    subs: {
      const SubChartIndicator.baiduScoreSynthesis(0),
      const SubChartIndicator.baiduFundMainNet(0),
    },
    mathConfig: const MathIndicatorConfig(),
  );
  final union = captionLegendSubs(
    splitActive: true,
    singleSubs: const {},
    splitSubs: {const SubChartIndicator.baiduScoreSynthesis(0)},
    splitWindowBaiduSubOn: [
      {const SubChartIndicator.baiduFundMainNet(0)},
    ],
  );
  final cross = baiduAllCrosshairTooltipRows(
    series: series,
    events: events,
    barDates: bars,
    barIdx: 3,
  );
  check(
    'legend_union_crosshair',
    groups.map((g) => g.title).join('|') == '百度|百度评分|百度资金' &&
        union.contains(const SubChartIndicator.baiduFundMainNet(0)) &&
        !union.contains(const SubChartIndicator.baiduScoreSynthesis(0)) &&
        cross.map((r) => r.label).contains('百度目标价') &&
        cross.map((r) => r.label).contains('百度技术事件'),
    {'groups': groups.map((g) => g.title).toList()},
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

Future<List<RobotVerifyPhase>> runBaiduAll20261217Phases({
  required String klineRoot,
  bool skipFlutterTest = false,
}) async {
  return [
    if (!skipFlutterTest)
      await runBaiduAllFlutterTestPhase(klineRoot: klineRoot),
    await runBaiduAllInProcessPhase(),
  ];
}
