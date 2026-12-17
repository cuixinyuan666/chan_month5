/// 百度价位爬虫指标专项套件（2026-12-16，ANDROID_RUST_爬虫 分支一期）。
///
/// 适配本轮改动：主图指标「百度价位」（支撑/压力短长 + 多空止损阶梯线），
/// 数据 a_Data/crawler/<code>/baidu_levels.csv。
/// 硬断言针对防未来与有数据才画：effective_date=crawl_date+1，
/// 生效日前不显示、每组只画一槽、空档不连线、步进未到不出现止损。
import 'package:chan_kline/data/crawler_levels.dart';
import 'package:chan_kline/models/chart_indicator.dart';
import 'package:chan_kline/models/math_indicator_config.dart';
import 'package:chan_kline/widgets/indicator_legend.dart';

import '../robot_verify_flutter_test.dart';
import '../robot_verify_model.dart';

const String kCrawlerLevels20261216SuiteId = 'crawler_levels_20261216';

Future<RobotVerifyPhase> runCrawlerLevelsFlutterTestPhase({
  required String klineRoot,
}) {
  return runFlutterTestJsonPhase(
    phaseId: 'flutter_test_crawler_levels',
    workingDirectory: klineRoot,
    testPathArgs: ['test/crawler_levels_test.dart'],
  );
}

Future<RobotVerifyPhase> runCrawlerLevelsInProcessPhase() async {
  const phaseId = 'inprocess_crawler_levels';
  final checks = <Map<String, Object?>>[];
  void check(String id, bool ok, Map<String, Object?> data) {
    checks.add({'id': id, 'ok': ok, ...data});
  }

  final rows = parseBaiduLevelsCsv('''
effective_date,crawl_date,short_support,short_resistance,long_support,long_resistance,stop_loss_bull,stop_loss_bear
2026-09-04,2026-09-03,1.40,1.52,1.40,1.91,,
2026-09-13,2026-09-12,1.40,1.46,1.40,1.91,,
2026-12-16,2026-12-15,1.10,1.27,1.10,1.91,1.24,0.99
''');
  final bars = [
    for (var i = 0; i < 120; i++) DateTime(2026, 9, 1).add(Duration(days: i)),
  ];

  check(
    'effective_after_crawl',
    rows.length == 3 &&
        rows.every((r) => r.effectiveDate.isAfter(r.crawlDate)),
    {'rows': rows.length},
  );
  final atCrawlDay =
      baiduLevelSegments(rows: rows, barDates: bars, stepBarIdx: 2);
  check('hidden_on_crawl_day', atCrawlDay.isEmpty, {'segs': atCrawlDay.length});
  final atEffective =
      baiduLevelSegments(rows: rows, barDates: bars, stepBarIdx: 3);
  check(
    'visible_from_effective_day',
    atEffective.length == 4 &&
        atEffective.every((s) => s.startBarIdx == 3),
    {'segs': atEffective.length},
  );
  final stepped =
      baiduLevelSegments(rows: rows, barDates: bars, stepBarIdx: 19);
  final res = stepped
      .where((s) => s.field == BaiduLevelField.shortResistance)
      .toList();
  check(
    'one_slot_per_snapshot_gap_no_line',
    res.length == 2 &&
        res[0].price == 1.52 &&
        res[0].startBarIdx == 3 &&
        res[0].endBarIdx == 3 &&
        res[1].price == 1.46 &&
        res[1].startBarIdx == 12 &&
        res[1].endBarIdx == 12 &&
        stepped.every((e) => e.startBarIdx == e.endBarIdx),
    {'resSegs': res.length},
  );
  final sep = baiduLevelSegments(rows: rows, barDates: bars, stepBarIdx: 30);
  final dec = baiduLevelSegments(rows: rows, barDates: bars, stepBarIdx: 119);
  check(
    'stop_loss_only_after_its_crawl',
    !sep.any((s) => s.field == BaiduLevelField.stopLossBull) &&
        dec.any((s) =>
            s.field == BaiduLevelField.stopLossBull && s.price == 1.24),
    {'sepSegs': sep.length, 'decSegs': dec.length},
  );
  // 验收修复：爬取12/1→12/2起显示、12/1不显示、右端不延伸
  final decRows = parseBaiduLevelsCsv('''
effective_date,crawl_date,short_support,short_resistance,long_support,long_resistance,stop_loss_bull,stop_loss_bear
2026-12-02,2026-12-01,1.10,1.27,1.10,1.91,1.24,0.99
''');
  final decBars = [
    DateTime(2026, 11, 30),
    DateTime(2026, 12, 1),
    DateTime(2026, 12, 2),
    DateTime(2026, 12, 3),
  ];
  final decAt1 =
      baiduLevelSegments(rows: decRows, barDates: decBars, stepBarIdx: 1);
  final decAt2 =
      baiduLevelSegments(rows: decRows, barDates: decBars, stepBarIdx: 2);
  check(
    'crawl_dec1_shows_from_dec2_no_extension',
    decAt1.isEmpty &&
        decAt2.length == 6 &&
        decAt2.every((e) => e.startBarIdx == 2 && e.endBarIdx == 2),
    {'atDec1': decAt1.length, 'atDec2': decAt2.length},
  );
  final legendGroups = buildIndicatorLegends(
    mains: baiduMainIndicators.toSet(),
    subs: const {},
    mathConfig: const MathIndicatorConfig(),
    baiduValues: baiduLevelValuesAtBar(rows, bars, bars.indexOf(DateTime(2026, 12, 16))),
  );
  check(
    'legend_six_lines_with_values',
    legendGroups.length == 1 &&
        legendGroups.single.title == '百度' &&
        legendGroups.single.lines.length == 6 &&
        legendGroups.single.lines.any((l) => l.label == '短期压力 1.27') &&
        legendGroups.single.lines.any((l) => l.label == '多头止损 1.24'),
    {
      'lines': legendGroups.isEmpty
          ? 0
          : legendGroups.single.lines.map((l) => l.label).toList(),
    },
  );
  // 2026-12-17：标记样式（空心三角短期/空心菱形长期/空心点止损；
  // 支撑朝上、压力朝下，顶点对齐价位）+ 同价重合分列错位 + 分窗各层级本地静音独立。
  final decSegs = dec.where((e) => e.price == 1.10).toList();
  final layout = baiduMarkerLayout(dec, 11);
  final at110 = layout.where((m) => m.segment.price == 1.10).toList();
  check(
    'marker_styles_and_overlap_offset',
    BaiduLevelStyle.patternOf(BaiduLevelField.shortSupport) ==
            BaiduLinePattern.hollowTriangle &&
        BaiduLevelStyle.patternOf(BaiduLevelField.longSupport) ==
            BaiduLinePattern.hollowDiamond &&
        BaiduLevelStyle.patternOf(BaiduLevelField.stopLossBull) ==
            BaiduLinePattern.hollowDot &&
        decSegs.length >= 2 &&
        at110.length == 2 &&
        at110[0].centerFraction != at110[1].centerFraction,
    {'at110': at110.length},
  );
  final catalog3 = buildMainIndicatorCatalog(3);
  final selOn = <MainChartIndicator>{
    MainChartIndicator.kn(0),
    MainChartIndicator.kn(1),
    MainChartIndicator.kn(2),
    ...baiduMainIndicators,
  };
  Set<MainChartIndicator> drawnAt(int lv, Set<MainChartIndicator> muted) =>
      drawnMainIndicatorsForLevel(
        level: lv,
        selected: selOn,
        muted: muted,
        catalog: catalog3,
      );
  final firstBaidu = baiduMainIndicators.first;
  check(
    'subwindow_mute_independent_per_level',
    [0, 1, 2].every((lv) => baiduMainIndicators.every(drawnAt(lv, const {}).contains)) &&
        !drawnAt(1, {firstBaidu}).contains(firstBaidu) &&
        drawnAt(1, {firstBaidu}).contains(baiduMainIndicators[1]) &&
        drawnAt(0, const {}).contains(firstBaidu) &&
        drawnAt(2, const {}).contains(firstBaidu),
    {'levels': [0, 1, 2]},
  );
  check(
    'catalog_and_default_on',
    baiduMainIndicators.every((b) =>
        buildMainIndicatorCatalog(1).contains(b) &&
        defaultMainIndicatorsK0().contains(b)),
    {'labels': baiduMainIndicators.map((e) => e.label).toList()},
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

Future<List<RobotVerifyPhase>> runCrawlerLevels20261216Phases({
  required String klineRoot,
  bool skipFlutterTest = false,
}) async {
  return [
    if (!skipFlutterTest)
      await runCrawlerLevelsFlutterTestPhase(klineRoot: klineRoot),
    await runCrawlerLevelsInProcessPhase(),
  ];
}
