/// 百度爬虫指标统一整理专项套件（2026-12-18）。
///
/// 适配本轮改动（用户「都改」+ 两项追加要求）：
/// - 主图四类标记共享同根槽位列布局（crawler_marker_columns）；
/// - 目标价图外贴边 + 外指箭头 + 价位文字（baiduTargetMarkerPlacement）；
/// - 40 副图字段独立配色（barPositiveOf/barNegativeOf）+ 短标签十字；
/// - 首根前快照/事件四处统一对齐首根（series/readout/target/event/billboard）；
/// - 指标选择面板：新增指标全部嵌入百度母类 + 嵌套二级子分组、
///   选择列表不显示变量读数；副图爬虫项独立面板绘制；
/// - main.dart 单次 load、过期注释清理、热路径缓存与单遍序列。
import 'package:chan_kline/data/crawler_baidu.dart';
import 'package:chan_kline/data/crawler_billboard.dart';
import 'package:chan_kline/data/crawler_marker_columns.dart';
import 'package:chan_kline/models/bar_feature_lookup.dart';
import 'package:chan_kline/models/chart_indicator.dart';

import '../robot_verify_flutter_test.dart';
import '../robot_verify_model.dart';

const String kBaiduEmbed20261218SuiteId = 'baidu_embed_20261218';

Future<RobotVerifyPhase> runBaiduEmbedFlutterTestPhase({
  required String klineRoot,
}) {
  return runFlutterTestJsonPhase(
    phaseId: 'flutter_test_baidu_embed',
    workingDirectory: klineRoot,
    testPathArgs: [
      'test/crawler_marker_columns_test.dart',
      'test/crawler_baidu_test.dart',
      'test/crawler_billboard_test.dart',
      'test/baidu_all_picker_toggle_test.dart',
      'test/billboard_picker_toggle_test.dart',
      'test/indicator_picker_hierarchy_test.dart',
    ],
  );
}

Future<RobotVerifyPhase> runBaiduEmbedInProcessPhase() async {
  const phaseId = 'inprocess_baidu_embed';
  final checks = <Map<String, Object?>>[];
  void check(String id, bool ok, Map<String, Object?> data) {
    checks.add({'id': id, 'ok': ok, ...data});
  }

  // ① 目录统一：主图百度母类 18 项（价位/目标价/技术事件/龙虎榜），
  // 副图百度母类 40 项（评分/分析/资金/情绪/股东）；两融仍独立母类。
  final mainCat = buildMainIndicatorCatalog(3);
  final subCat = buildSubIndicatorCatalog(3);
  final mainBaidu = mainCat
      .where((e) =>
          e.kind.isBaiduLocal || e.kind.isBillboard)
      .toList();
  final mainSubCounts = <String, int>{};
  for (final e in mainBaidu) {
    final s = e.kind.subCategoryLabel ?? '';
    mainSubCounts[s] = (mainSubCounts[s] ?? 0) + 1;
  }
  final subs = subCat.where((e) => e.kind.isBaiduSub).toList();
  final subSubCounts = <String, int>{};
  for (final e in subs) {
    final s = e.kind.subCategoryLabel ?? '';
    subSubCounts[s] = (subSubCounts[s] ?? 0) + 1;
  }
  final margin = subCat.where((e) => e.kind.isMargin).toList();
  check(
    'catalog_embedded_under_baidu',
    mainBaidu.length == 18 &&
        mainBaidu.every((e) => e.kind.categoryLabel == '百度') &&
        mainSubCounts['价位'] == 6 &&
        mainSubCounts['目标价'] == 3 &&
        mainSubCounts['技术事件'] == 4 &&
        mainSubCounts['龙虎榜'] == 5 &&
        subs.length == 40 &&
        subs.every((e) => e.kind.categoryLabel == '百度') &&
        subSubCounts['评分'] == 5 &&
        subSubCounts['分析'] == 11 &&
        subSubCounts['资金'] == 13 &&
        subSubCounts['情绪'] == 7 &&
        subSubCounts['股东'] == 4 &&
        margin.length == 3 &&
        margin.every((e) => e.kind.categoryLabel == '两融'),
    {'mainSubCounts': mainSubCounts, 'subSubCounts': subSubCounts},
  );

  // ② 40 字段独立配色 + 柱正负同色相不同透明度 + 短标签齐全
  final subFields = [
    for (final f in BaiduField.values)
      if (!f.isTarget) f,
  ];
  final barFields = subFields.where((f) => f.isBar).toList();
  check(
    'forty_fields_unique_colors_short_labels',
    subFields.length == 40 &&
        subFields.map(BaiduStyle.colorOf).toSet().length == 40 &&
        barFields.isNotEmpty &&
        barFields.every((f) =>
            BaiduStyle.barPositiveOf(f) == BaiduStyle.colorOf(f) &&
            BaiduStyle.barNegativeOf(f).a <
                BaiduStyle.barPositiveOf(f).a) &&
        subFields.every((f) => f.shortLabel.isNotEmpty),
    {
      'uniqueColors': subFields.map(BaiduStyle.colorOf).toSet().length,
      'barFields': barFields.length,
    },
  );

  // ③ 首根前快照/事件四处统一对齐首根
  final series = parseBaiduSeriesCsv('''
effective_date,crawl_date,field,value,extra
2026-01-05,2026-01-04,target_avg,11.46,185
2026-01-05,2026-01-04,score_synthesis,51,
''');
  final events = parseBaiduEventsCsv('''
effective_date,event_date,category,direction,name,close_price
2026-01-05,2026-01-04,classic,S,顶部三角形,1.74
''');
  final billboard = parseBillboardCsv('''
effective_date,trade_date,category,reason,buy_amt,sell_amt,net_amt,chg
2026-01-05,2026-01-04,涨幅偏离,说明,2.0,1.0,54653726.0,10.0
''');
  final bars = [DateTime(2026, 2, 2), DateTime(2026, 2, 3)];
  final seq = baiduSeriesAtBars(
    rows: series,
    barDates: bars,
    stepBarIdx: 0,
    field: BaiduField.scoreSynthesis,
  );
  final texts = baiduValueTextsAtBar(series, bars, 0);
  final marks = baiduTargetMarks(
    rows: series,
    barDates: bars,
    stepBarIdx: 0,
    fields: {BaiduField.targetAvg},
  );
  final evAt0 = baiduEventsByBar(rows: events, barDates: bars, stepBarIdx: 0);
  final bbAt0 =
      billboardEventsByBar(rows: billboard, barDates: bars, stepBarIdx: 0);
  check(
    'pre_first_bar_unified_alignment',
    seq[0] == 51 &&
        seq[1] == null &&
        texts[BaiduField.targetAvg] == '11.46(185家)' &&
        marks.length == 1 &&
        marks.single.barIdx == 0 &&
        evAt0.keys.join(',') == '0' &&
        bbAt0.keys.join(',') == '0' &&
        baiduEventValueTextsAtBar(events, bars, 0)[
                BaiduEventCategory.classic] ==
            '看跌 顶部三角形',
    {'seq': seq.toString(), 'marks': marks.length},
  );

  // ④ 目标价图外贴边 + 方向（above/below）+ 图内原样
  final above = baiduTargetMarkerPlacement(
      rawY: -20, plotTop: 0, plotH: 100, radius: 6);
  final below = baiduTargetMarkerPlacement(
      rawY: 140, plotTop: 0, plotH: 100, radius: 6);
  final inside = baiduTargetMarkerPlacement(
      rawY: 50, plotTop: 0, plotH: 100, radius: 6);
  check(
    'target_edge_arrow_direction',
    above.edge == BaiduTargetEdge.above &&
        above.offscreen &&
        above.y >= 0 &&
        below.edge == BaiduTargetEdge.below &&
        below.offscreen &&
        below.y <= 100 &&
        inside.edge == BaiduTargetEdge.none &&
        inside.y == 50 &&
        baiduTargetLayout(const [
          BaiduTargetMark(0, BaiduField.targetAvg, 10),
          BaiduTargetMark(0, BaiduField.targetMax, 12),
        ], 30, slotWAt: (_) => 12).every((m) => m.radius <= 2.6 + 1e-9),
    {'aboveY': above.y, 'belowY': below.y},
  );

  // ⑤ 主图四类标记共享同根槽位列布局
  final cols = buildCrawlerMarkerColumns(
    baiduLevels: {0: 1},
    billboard: {0: 2},
    baiduTargets: {0: 1},
    baiduEvents: {0: 1},
  );
  final spans = [
    cols.spanOf(0, CrawlerMarkerFamily.baiduLevels),
    cols.spanOf(0, CrawlerMarkerFamily.billboard),
    cols.spanOf(0, CrawlerMarkerFamily.baiduTargets),
    cols.spanOf(0, CrawlerMarkerFamily.baiduEvents),
  ];
  check(
    'main_markers_shared_columns',
    spans.map((s) => s.width).join(',') == '0.2,0.4,0.2,0.2' &&
        spans.first.start == 0 &&
        spans.last.end == 1.0 &&
        cols.spanOf(3, CrawlerMarkerFamily.baiduLevels).width == 1.0,
    {'widths': spans.map((s) => s.width).toList()},
  );

  // ⑥ 十字短标签 + 单遍序列一致性
  final cross = baiduAllCrosshairTooltipRows(
    series: series,
    events: events,
    barDates: bars,
    barIdx: 0,
  );
  final targetRow = cross.firstWhere((r) => r.label == '百度目标价');
  final batch = baiduSeriesAtBarsForFields(
    rows: series,
    barDates: bars,
    stepBarIdx: 0,
    fields: {BaiduField.targetAvg, BaiduField.scoreSynthesis},
  );
  check(
    'crosshair_short_label_single_pass_consistency',
    targetRow.value.contains(BaiduField.targetAvg.shortLabel) &&
        targetRow.value.contains('11.46') &&
        batch[BaiduField.targetAvg]![0] == 11.46 &&
        batch[BaiduField.targetAvg]![1] == null &&
        batch[BaiduField.scoreSynthesis]![0] == 51 &&
        batch[BaiduField.scoreSynthesis]![1] == null,
    {'targetRow': targetRow.value},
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

Future<List<RobotVerifyPhase>> runBaiduEmbed20261218Phases({
  required String klineRoot,
  bool skipFlutterTest = false,
}) async {
  return [
    if (!skipFlutterTest)
      await runBaiduEmbedFlutterTestPhase(klineRoot: klineRoot),
    await runBaiduEmbedInProcessPhase(),
  ];
}