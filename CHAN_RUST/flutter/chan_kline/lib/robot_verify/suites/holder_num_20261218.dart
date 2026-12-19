// 东财股东户数接入专项套件（2026-12-18）。
//
// 本轮改动：pachong q_holder_num 字段映射修复后回填，App 东财母类
// 新增「股东户数」子分组三项（股东户数/户数变化率/户均持股），
// 副图独立开关默认全关；防未来 effective=公告日+1（严禁用报告期
// end_date 提前），chip/十字读数含三项。
import 'package:chan_kline/data/crawler_eastmoney.dart';
import 'package:chan_kline/models/bar_feature_lookup.dart';
import 'package:chan_kline/models/chart_indicator.dart';
import 'package:chan_kline/models/math_indicator_config.dart';
import 'package:chan_kline/widgets/indicator_legend.dart';

import '../robot_verify_flutter_test.dart';
import '../robot_verify_model.dart';

const String kHolderNum20261218SuiteId = 'holder_num_20261218';

Future<List<RobotVerifyPhase>> runHolderNum20261218Phases({
  required String klineRoot,
  bool skipFlutterTest = false,
}) async {
  return [
    if (!skipFlutterTest)
      await runFlutterTestJsonPhase(
        phaseId: 'flutter_test_holder_num',
        workingDirectory: klineRoot,
        testPathArgs: [
          'test/crawler_eastmoney_test.dart',
          'test/eastmoney_picker_toggle_test.dart',
        ],
      ),
    await runHolderNumInProcessPhase(),
  ];
}

Future<RobotVerifyPhase> runHolderNumInProcessPhase() async {
  const phaseId = 'inprocess_holder_num';
  final checks = <Map<String, Object?>>[];
  void check(String id, bool ok, Map<String, Object?> data) {
    checks.add({'id': id, 'ok': ok, ...data});
  }

  // ① 目录：东财副图 29 项，股东户数子分组 3 项，默认全关、只挂 K0
  final subCat = buildSubIndicatorCatalog(3);
  final subs = subCat.where((e) => e.kind.isEastmoneySub).toList();
  final holder = subs.where((e) => e.kind.subCategoryLabel == '股东户数').toList();
  check(
    'catalog_holder_num',
    subs.length == 29 &&
        holder.length == 3 &&
        holder.every((e) => e.kn == 0) &&
        holder.every((e) => e.kind.categoryLabel == '东财') &&
        holder.every((e) => !isDefaultDrawnSub(e)) &&
        holder.map((e) => e.label).toSet().containsAll({
          '股东户数',
          '户数变化率',
          '户均持股',
        }),
    {'holderLabels': holder.map((e) => e.label).toList()},
  );

  // ② 防未来：公告日 2026-10-28，effective 2026-10-29；公告日当根
  // 不读，次根读；报告期 2026-09-30 不提前
  final series = parseEastmoneySeriesCsv('''
effective_date,source_date,field,value,extra
2026-10-29,2026-10-28,holder_num,96390,2026-09-30
2026-10-29,2026-10-28,holder_ratio,-4.10,
2026-10-29,2026-10-28,avg_hold,24315,
''');
  final bars = [
    DateTime(2026, 9, 30),
    DateTime(2026, 10, 28),
    DateTime(2026, 10, 29),
  ];
  final atReport = eastmoneyValueTextsAtBar(series, bars, 0);
  final atNotice = eastmoneyValueTextsAtBar(series, bars, 1);
  final atEff = eastmoneyValueTextsAtBar(series, bars, 2);
  final seq = eastmoneySeriesAtBars(
    rows: series,
    barDates: bars,
    stepBarIdx: 2,
    field: EastmoneyField.holderNum,
  );
  check(
    'holder_num_no_future',
    !atReport.containsKey(EastmoneyField.holderNum) &&
        !atNotice.containsKey(EastmoneyField.holderNum) &&
        atEff[EastmoneyField.holderNum] == '96390' &&
        atEff[EastmoneyField.holderRatio] == '-4.10%' &&
        atEff[EastmoneyField.avgHold] == '24315' &&
        seq[0] == null &&
        seq[1] == null &&
        seq[2] == 96390,
    {'atEff': atEff.map((k, v) => MapEntry(k.key, v))},
  );

  // ③ 十字分组 + 图例组
  final cross = eastmoneyCrosshairTooltipRows(
    series: series,
    events: const [],
    barDates: bars,
    barIdx: 2,
  );
  final groups = buildIndicatorLegends(
    mains: const {},
    subs: {const SubChartIndicator.eastmoneyHolderNum(0)},
    mathConfig: const MathIndicatorConfig(),
  );
  check(
    'holder_num_crosshair_legend',
    cross.any(
          (r) =>
              r.label == '东财股东户数' &&
              r.value.contains('户数') &&
              r.value.contains('96390'),
        ) &&
        groups.any((g) => g.title == '东财·股东户数'),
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
