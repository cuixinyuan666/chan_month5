// 展示框与承载单元公共入口抽取（步骤 A）专项套件（2026-12-16）。
//
// 验收：主图私有展示轨逻辑原样抽进 DisplayTrackComputer，kline_chart 只做委托；
// 默认 002269 日线 70 步 × 单图/分窗 × 5 层新入口输出与旧逻辑快照逐字节一致。
import 'dart:io';

import '../robot_verify_flutter_test.dart';
import '../robot_verify_model.dart';

const String kDisplayTrackExtract20261216SuiteId =
    'display_track_extract_20261216';

Future<RobotVerifyPhase> runDisplayTrackExtractFlutterTestPhase({
  required String klineRoot,
}) {
  return runFlutterTestJsonPhase(
    phaseId: 'flutter_test_display_track_extract',
    workingDirectory: klineRoot,
    testPathArgs: [
      'test/display_track_extract_20261216_test.dart',
    ],
  );
}

Future<RobotVerifyPhase> runDisplayTrackExtractInProcessPhase({
  required String klineRoot,
}) async {
  const phaseId = 'inprocess_display_track_extract';
  final checks = <Map<String, Object?>>[];
  void check(String id, bool ok, Map<String, Object?> data) {
    checks.add({'id': id, 'ok': ok, ...data});
  }

  var wiringOk = false;
  var detail = '';
  try {
    final trackSrc =
        File('$klineRoot/lib/compute/display_track_compute.dart')
            .readAsStringSync();
    final chartSrc =
        File('$klineRoot/lib/widgets/kline_chart.dart').readAsStringSync();
    final hasClass = trackSrc.contains('class DisplayTrackComputer');
    final hasApi = trackSrc.contains('List<KlineCombineFrame> displayFrames(int displayKn)') &&
        trackSrc.contains('List<LevelUnitBarView> unitViewsForLevel(int unitLevel)') &&
        trackSrc.contains('List<K1Bar> poleUnitsOfLevel(int displayKn)');
    final delegates = chartSrc.contains('late final DisplayTrackComputer _displayTrack =') &&
        chartSrc.contains('_displayTrack.displayFrames(') &&
        chartSrc.contains('_displayTrack.unitViewsForLevel(') &&
        chartSrc.contains('_displayTrack.poleUnitsOfLevel(') &&
        chartSrc.contains('_displayTrack.preFirstUnits(');
    final oldDuplicatesRemoved =
        !chartSrc.contains('_mergePreFractalFrames(') &&
        !chartSrc.contains('_displayFramesMemo') &&
        !chartSrc.contains('_preFirstUnborn') &&
        !chartSrc.contains('debugComputeAllLevelsForVerify') &&
        !trackSrc.contains('debugComputeAllLevelsForVerify');
    wiringOk = hasClass && hasApi && delegates && oldDuplicatesRemoved;
    detail = 'hasClass=$hasClass hasApi=$hasApi delegates=$delegates '
        'oldDuplicatesRemoved=$oldDuplicatesRemoved';
  } catch (e) {
    detail = '$e';
  }
  check('source_wiring_display_track_computer', wiringOk, {'detail': detail});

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

Future<List<RobotVerifyPhase>> runDisplayTrackExtract20261216Phases({
  required String klineRoot,
  bool skipFlutterTest = false,
}) async {
  return [
    if (!skipFlutterTest)
      await runDisplayTrackExtractFlutterTestPhase(klineRoot: klineRoot),
    await runDisplayTrackExtractInProcessPhase(klineRoot: klineRoot),
  ];
}