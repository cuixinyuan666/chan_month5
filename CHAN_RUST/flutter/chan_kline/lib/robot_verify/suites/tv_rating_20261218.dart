/// TV 技术评级爬虫指标接入专项套件（2026-12-18）。
///
/// 适配本轮改动（照百度/东财正确模型，lessons_learned 第 41 条）：
/// - 母类「TV评级」直属综合/均线/振荡器三项 + 嵌套子分组「多周期」
///   五项（15分钟/1小时/4小时/周线/月线综合），选择面板无变量值；
/// - 防未来 effective=snapshot+1：12-15 快照 12-16 根才出现，步进截断；
/// - 孤立点不连线（无快照根为 null）、等级映射五档边界；
/// - 字段唯一色与百度/东财跨源不撞；图例只图形+名称、caption 并集；
/// - 十字分组读数与开关解耦；分窗每窗本地集隔离（picker toggle 测试）。
/// q_tv_rating 的 rsi/macd 与原生指标重复，不接入。
import 'package:chan_kline/data/crawler_baidu.dart';
import 'package:chan_kline/data/crawler_eastmoney.dart';
import 'package:chan_kline/data/crawler_tv.dart';
import 'package:chan_kline/models/bar_feature_lookup.dart';
import 'package:chan_kline/models/chart_indicator.dart';
import 'package:chan_kline/models/math_indicator_config.dart';
import 'package:chan_kline/widgets/indicator_legend.dart';

import '../robot_verify_flutter_test.dart';
import '../robot_verify_model.dart';

const String kTvRating20261218SuiteId = 'tv_rating_20261218';

Future<RobotVerifyPhase> runTvRatingFlutterTestPhase({
  required String klineRoot,
}) {
  return runFlutterTestJsonPhase(
    phaseId: 'flutter_test_tv_rating',
    workingDirectory: klineRoot,
    testPathArgs: [
      'test/crawler_tv_test.dart',
      'test/tv_picker_toggle_test.dart',
    ],
  );
}

Future<RobotVerifyPhase> runTvRatingInProcessPhase() async {
  const phaseId = 'inprocess_tv_rating';
  final checks = <Map<String, Object?>>[];
  void check(String id, bool ok, Map<String, Object?> data) {
    checks.add({'id': id, 'ok': ok, ...data});
  }

  // ① 目录：母类「TV评级」副图八项，直属三项+多周期五项，默认全关
  final subCat = buildSubIndicatorCatalog(3);
  final subs = subCat.where((e) => e.kind.isTvSub).toList();
  check(
    'catalog_tv_embedded',
    subs.length == 8 &&
        subs.every((e) => e.kn == 0) &&
        subs.every((e) => e.kind.categoryLabel == 'TV评级') &&
        subs.every((e) => e.kind.categoryOrder == 42) &&
        subs.where((e) => e.kind.subCategoryLabel == null).length == 3 &&
        subs.where((e) => e.kind.subCategoryLabel == '多周期').length == 5 &&
        subs.every((e) => !isDefaultDrawnSub(e)) &&
        !defaultSubIndicatorsK0().any((e) => e.kind.isTvSub),
    {'subs': subs.length},
  );

  // ② 防未来 + 孤立点 + 步进截断（002269 试点三行）
  final rows = parseTvRatingCsv('''
effective_date,snapshot_date,recommend,ma,osc,rec_15m,rec_1h,rec_4h,rec_1w,rec_1m
2026-12-16,2026-12-15,-0.4667,-0.9333,0.0,-0.4455,-0.6030,-0.4667,-0.4909,-0.5121
2026-12-17,2026-12-16,-0.4667,-0.9333,0.0,-0.4667,-0.4909,-0.4667,-0.4909,-0.5121
2026-12-18,2026-12-17,-0.6030,-0.9333,-0.2727,-0.4667,-0.5576,-0.6030,-0.6030,-0.5576
''');
  final bars = [for (var d = 14; d <= 18; d++) DateTime(2026, 12, d)];
  final seq = tvSeriesAtBars(
    rows: rows,
    barDates: bars,
    stepBarIdx: 4,
    field: TvField.recommend,
  );
  final stepped = tvSeriesAtBars(
    rows: rows,
    barDates: bars,
    stepBarIdx: 2,
    field: TvField.recommend,
  );
  check(
    'no_future_isolated_points',
    seq[0] == null &&
        seq[1] == null &&
        (seq[2]! + 0.4667).abs() < 0.001 &&
        (seq[4]! + 0.6030).abs() < 0.001 &&
        stepped[3] == null &&
        stepped[4] == null &&
        tvValueTextsAtBar(rows, bars, 1).isEmpty &&
        tvValueTextsAtBar(rows, bars, 4)[TvField.recommend] == '-0.60 强卖',
    {'seq': seq.map((v) => v?.toStringAsFixed(2)).toList()},
  );

  // ③ 等级映射五档边界
  check(
    'grade_mapping',
    tvGradeOf(0.51) == TvGrade.strongBuy &&
        tvGradeOf(0.5) == TvGrade.buy &&
        tvGradeOf(0.1) == TvGrade.neutral &&
        tvGradeOf(-0.1) == TvGrade.neutral &&
        tvGradeOf(-0.5) == TvGrade.sell &&
        tvGradeOf(-0.51) == TvGrade.strongSell &&
        tvValueText(-0.603) == '-0.60 强卖',
    const {},
  );

  // ④ 唯一色跨源不撞 + 图例/caption/十字
  final tvColors = {for (final f in TvField.values) TvStyle.colorOf(f)};
  final baiduColors = {
    for (final f in BaiduField.values)
      if (!f.isTarget) BaiduStyle.colorOf(f),
  };
  final emColors = {
    for (final f in EastmoneyField.values) EastmoneyStyle.colorOf(f),
  };
  final groups = buildIndicatorLegends(
    mains: const {},
    subs: {
      const SubChartIndicator.tvRecommend(0),
      const SubChartIndicator.tvRec1w(0),
    },
    mathConfig: const MathIndicatorConfig(),
  );
  final legendSubs = captionLegendSubs(
    splitActive: true,
    singleSubs: const {},
    splitSubs: const {},
    splitWindowTvSubOn: [
      {const SubChartIndicator.tvOsc(0)},
    ],
  );
  final cross = tvCrosshairTooltipRows(rows: rows, barDates: bars, barIdx: 4);
  check(
    'colors_legend_crosshair',
    tvColors.length == TvField.values.length &&
        tvColors.intersection(baiduColors).isEmpty &&
        tvColors.intersection(emColors).isEmpty &&
        groups.any((g) => g.title == 'TV评级') &&
        groups.any((g) => g.title == 'TV评级·多周期') &&
        legendSubs.contains(const SubChartIndicator.tvOsc(0)) &&
        cross.any((r) => r.label == 'TV评级') &&
        cross.any((r) => r.label == 'TV多周期'),
    {'crossLabels': cross.map((r) => r.label).toList()},
  );

  // ⑤ 分窗绘制集隔离：全局集 TV 项不串窗，本地集只开本窗
  const rec = SubChartIndicator.tvRecommend(0);
  const ma = SubChartIndicator.tvMa(0);
  final drawn = drawnSubIndicatorsForLevel(
    level: 1,
    selected: {rec},
    muted: const {},
    localTvOn: {ma},
  );
  check(
    'split_window_isolation',
    drawn.contains(ma) && !drawn.contains(rec),
    const {},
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

Future<List<RobotVerifyPhase>> runTvRating20261218Phases({
  required String klineRoot,
  bool skipFlutterTest = false,
}) async {
  return [
    if (!skipFlutterTest)
      await runTvRatingFlutterTestPhase(klineRoot: klineRoot),
    await runTvRatingInProcessPhase(),
  ];
}
