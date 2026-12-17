/// 东财爬虫指标接入专项套件（2026-12-18）。
///
/// 适配本轮改动（照百度正确模型，lessons_learned 第 41 条）：
/// - 母类「东财」嵌套二级子分组（主图价位3/事件7，副图千股千评5/
///   估值5/诊断5/财务7/股东户数3/质押1/一致预期3），选择面板无变量值；
/// - 每字段唯一色且与百度 40 色跨源不撞；
/// - 主图价格/事件标记并入共享列（eastmoneyPrices/eastmoneyEvents），
///   价格出图贴边+箭头（箭头 y 加 plotTop 修复一并验 placement 口径）；
/// - 首根口径统一、步进未到不画不读、未来解禁不提前；
/// - 十字分组短名 + 概念/诊断文本，图例只图形+名称，caption 并集；
/// - 分窗每窗本地集隔离（picker toggle 测试）。
import 'package:chan_kline/data/crawler_baidu.dart';
import 'package:chan_kline/data/crawler_eastmoney.dart';
import 'package:chan_kline/data/crawler_marker_columns.dart';
import 'package:chan_kline/models/bar_feature_lookup.dart';
import 'package:chan_kline/models/chart_indicator.dart';
import 'package:chan_kline/models/math_indicator_config.dart';
import 'package:chan_kline/widgets/indicator_legend.dart';

import '../robot_verify_flutter_test.dart';
import '../robot_verify_model.dart';

const String kEastmoney20261218SuiteId = 'eastmoney_20261218';

Future<RobotVerifyPhase> runEastmoneyFlutterTestPhase({
  required String klineRoot,
}) {
  return runFlutterTestJsonPhase(
    phaseId: 'flutter_test_eastmoney',
    workingDirectory: klineRoot,
    testPathArgs: [
      'test/crawler_eastmoney_test.dart',
      'test/eastmoney_picker_toggle_test.dart',
      'test/crawler_marker_columns_test.dart',
    ],
  );
}

Future<RobotVerifyPhase> runEastmoneyInProcessPhase() async {
  const phaseId = 'inprocess_eastmoney';
  final checks = <Map<String, Object?>>[];
  void check(String id, bool ok, Map<String, Object?> data) {
    checks.add({'id': id, 'ok': ok, ...data});
  }

  // ① 目录：母类「东财」主图 10 项 + 副图 29 项，子分组计数，默认全关
  final mainCat = buildMainIndicatorCatalog(3);
  final subCat = buildSubIndicatorCatalog(3);
  final mains = mainCat.where((e) => e.kind.isEastmoneyLocal).toList();
  final subs = subCat.where((e) => e.kind.isEastmoneySub).toList();
  final mainSubCounts = <String, int>{};
  for (final e in mains) {
    final s = e.kind.subCategoryLabel ?? '';
    mainSubCounts[s] = (mainSubCounts[s] ?? 0) + 1;
  }
  final subSubCounts = <String, int>{};
  for (final e in subs) {
    final s = e.kind.subCategoryLabel ?? '';
    subSubCounts[s] = (subSubCounts[s] ?? 0) + 1;
  }
  check(
    'catalog_eastmoney_embedded',
    mains.length == 10 &&
        mains.every((e) => e.kind.categoryLabel == '东财') &&
        mains.every((e) => e.kind.categoryOrder == 11) &&
        mainSubCounts['价位'] == 3 &&
        mainSubCounts['事件'] == 7 &&
        subs.length == 29 &&
        subs.every((e) => e.kind.categoryLabel == '东财') &&
        subs.every((e) => e.kind.categoryOrder == 41) &&
        subSubCounts['千股千评'] == 5 &&
        subSubCounts['估值'] == 5 &&
        subSubCounts['诊断'] == 5 &&
        subSubCounts['财务'] == 7 &&
        subSubCounts['股东户数'] == 3 &&
        subSubCounts['质押'] == 1 &&
        subSubCounts['一致预期'] == 3 &&
        mains.every((e) => !isDefaultDrawnMain(e)) &&
        subs.every((e) => !isDefaultDrawnSub(e)),
    {'mainSubCounts': mainSubCounts, 'subSubCounts': subSubCounts},
  );

  // ② 唯一色 + 跨源不撞百度
  final emColors = {
    for (final f in EastmoneyField.values) EastmoneyStyle.colorOf(f),
    EastmoneyStyle.priceColorOf(EastmoneyPriceKind.researchAim),
    EastmoneyStyle.priceColorOf(EastmoneyPriceKind.blockTrade),
  };
  final baiduColors = {
    for (final f in BaiduField.values)
      if (!f.isTarget) BaiduStyle.colorOf(f),
  };
  check(
    'unique_colors_cross_source',
    emColors.length == EastmoneyField.values.length + 2 &&
        emColors.intersection(baiduColors).isEmpty &&
        EastmoneyField.values.every((f) => f.shortLabel.isNotEmpty),
    {'emColors': emColors.length},
  );

  // ③ 首根统一 + 步进未到 + 未来解禁不提前
  final series = parseEastmoneySeriesCsv('''
effective_date,source_date,field,value,extra
2026-01-05,2026-01-04,prime_cost,1.49,
2026-01-05,2026-01-04,emc_score,56.6,
''');
  final events = parseEastmoneyEventsCsv('''
effective_date,event_date,category,direction,name,price,extra
2026-01-05,2026-01-04,research,L,买入 华安证券,3.50,
2027-03-01,2027-03-01,unlock,U,定向增发 占比1.20%,,
2026-01-05,2026-01-04,concept,U,低价股、跨境电商,,
''');
  final bars = [DateTime(2026, 2, 2), DateTime(2026, 2, 3)];
  final seq = eastmoneySeriesAtBars(
    rows: series,
    barDates: bars,
    stepBarIdx: 0,
    field: EastmoneyField.emcScore,
  );
  final marks = eastmoneyPriceMarks(
    series: series,
    events: events,
    barDates: bars,
    stepBarIdx: 0,
    kinds: EastmoneyPriceKind.values.toSet(),
  );
  final unlock = eastmoneyEventsByBar(
    rows: events,
    barDates: bars,
    stepBarIdx: 1,
    categories: {EastmoneyEventCategory.unlock},
  );
  final early = [DateTime(2026, 1, 4)];
  check(
    'pre_first_bar_and_no_future',
    seq[0] == 56.6 &&
        seq[1] == null &&
        marks.length == 2 &&
        marks.every((m) => m.barIdx == 0) &&
        unlock.isEmpty &&
        eastmoneyValueTextsAtBar(series, early, 0).isEmpty,
    {'marks': marks.length},
  );

  // ④ 共享列含东财两类 + 价格贴边 placement（箭头 y 加 plotTop 的口径）
  final cols = buildCrawlerMarkerColumns(
    baiduLevels: {0: 1},
    eastmoneyPrices: {0: 2},
    eastmoneyEvents: {0: 1},
  );
  final above = baiduTargetMarkerPlacement(
      rawY: 10, plotTop: 40, plotH: 100, radius: 6);
  check(
    'shared_columns_and_edge_placement',
    cols.spanOf(0, CrawlerMarkerFamily.eastmoneyPrices).width == 0.5 &&
        cols.spanOf(0, CrawlerMarkerFamily.eastmoneyEvents).end == 1.0 &&
        above.edge == BaiduTargetEdge.above &&
        above.y == 46,
    {'aboveY': above.y},
  );

  // ⑤ 十字分组短名 + 概念；图例东财组；caption 并集
  final cross = eastmoneyCrosshairTooltipRows(
    series: series,
    events: events,
    barDates: bars,
    barIdx: 0,
  );
  final groups = buildIndicatorLegends(
    mains: {const MainChartIndicator.eastmoneyPrimeCost(0)},
    subs: {const SubChartIndicator.eastmoneyEmcScore(0)},
    mathConfig: const MathIndicatorConfig(),
  );
  final legendMains = captionLegendMains(
    splitActive: true,
    singleMains: const {},
    splitMains: const {},
    splitWindowEastmoneyOn: [
      {const MainChartIndicator.eastmoneyUnlock(0)},
    ],
  );
  check(
    'crosshair_legend_caption',
    cross.any((r) => r.label == '东财千股千评' && r.value.contains('综合')) &&
        cross.any((r) => r.label == '东财概念') &&
        groups.any((g) => g.title == '东财') &&
        groups.any((g) => g.title == '东财·千股千评') &&
        legendMains.contains(const MainChartIndicator.eastmoneyUnlock(0)),
    {'crossLabels': cross.map((r) => r.label).toList()},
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

Future<List<RobotVerifyPhase>> runEastmoney20261218Phases({
  required String klineRoot,
  bool skipFlutterTest = false,
}) async {
  return [
    if (!skipFlutterTest)
      await runEastmoneyFlutterTestPhase(klineRoot: klineRoot),
    await runEastmoneyInProcessPhase(),
  ];
}
