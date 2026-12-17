// Ctrl + 十字线历史十字信息专项套件（2026-12-17）。
//
// 适配本轮改动：
// - 十字线开启（含十字信息）时按住 Ctrl 向左移动十字线，
//   必须动态读取当前十字线所在历史根的十字信息（K0 idx 0..9 等），
//   不得停在按下 Ctrl 那一刻的冻结快照；
// - 多窗口联动时主窗广播当前 barIdx / timeMs，各窗按各自层级与各自 bars
//   动态重算本窗历史 as-of 与面板行（K0/K1/K2/KN 各读各层）；
// - Ctrl 拖线仍只移线、不平移视口；松开 Ctrl 退出拖线态。
import 'dart:io';

import 'package:chan_kline/widgets/chart_sync_controller.dart';

import '../robot_verify_flutter_test.dart';
import '../robot_verify_model.dart';

const String kCrosshairHistory20261217SuiteId = 'crosshair_history_20261217';

Future<RobotVerifyPhase> runCrosshairHistoryFlutterTestPhase({
  required String klineRoot,
}) {
  return runFlutterTestJsonPhase(
    phaseId: 'flutter_test_crosshair_history',
    workingDirectory: klineRoot,
    testPathArgs: [
      'test/crosshair_ctrl_history_test.dart',
      'test/crosshair_level_rows_test.dart',
      'test/crosshair_time_align_test.dart',
    ],
  );
}

Future<RobotVerifyPhase> runCrosshairHistoryInProcessPhase({
  required String klineRoot,
}) async {
  const phaseId = 'inprocess_crosshair_history';
  final checks = <Map<String, Object?>>[];
  void check(String id, bool ok, Map<String, Object?> data) {
    checks.add({'id': id, 'ok': ok, ...data});
  }

  // ① 源码接线：历史 as-of 始终跟随十字线当前根，Ctrl 不再冻数据/面板。
  final chartFile =
      File('$klineRoot${Platform.pathSeparator}lib${Platform.pathSeparator}'
          'widgets${Platform.pathSeparator}kline_chart.dart');
  final syncFile =
      File('$klineRoot${Platform.pathSeparator}lib${Platform.pathSeparator}'
          'widgets${Platform.pathSeparator}chart_sync_controller.dart');
  final chartSrc = chartFile.existsSync() ? chartFile.readAsStringSync() : '';
  final syncSrc = syncFile.existsSync() ? syncFile.readAsStringSync() : '';
  check(
    'source_no_data_freeze_on_ctrl',
    chartSrc.isNotEmpty &&
        syncSrc.isNotEmpty &&
        chartSrc.contains(
            'int _crosshairPaintAsOfIdx() => _crosshairAsOfIdx();') &&
        !chartSrc.contains('_crosshairFrozen') &&
        !chartSrc.contains('_frozenAsOf') &&
        !chartSrc.contains('_frozenRows') &&
        !chartSrc.contains('frozenTimeMs') &&
        !chartSrc.contains('_applySyncedDataFreeze') &&
        !syncSrc.contains('crosshairDataFrozen') &&
        !syncSrc.contains('crosshairFrozenTimeMs'),
    {'chartExists': chartFile.existsSync(), 'syncExists': syncFile.existsSync()},
  );

  // ② 动态取数：tooltip 直接按传入 barIdx 重算；副图/百度读数取当前十字线根。
  check(
    'source_readouts_follow_current_crosshair_bar',
    chartSrc.contains('List<CrosshairTooltipRow> _tooltipRowsForBar(int barIdx)') &&
        chartSrc.contains('return _tooltipRowsAt(barIdx);') &&
        !chartSrc.contains('_syncCrosshairFreezeFromKeyboard') &&
        !chartSrc.contains('_endCrosshairFreeze'),
    {},
  );

  // ③ Ctrl 拖线仍不平移视口（只移线）。
  final panStartIdx = chartSrc.indexOf('void _onPanStart(');
  final end = panStartIdx + 1600 > chartSrc.length
      ? chartSrc.length
      : panStartIdx + 1600;
  final panSlice = panStartIdx < 0 ? '' : chartSrc.substring(panStartIdx, end);
  check(
    'ctrl_drag_moves_crosshair_without_panning',
    panSlice.contains('HardwareKeyboard.instance.isControlPressed') &&
        panSlice.contains('_crosshairCtrlDrag = true') &&
        panSlice.contains('_panning = false'),
    {},
  );

  // ④ 联动广播：多窗各自按广播的当前 barIdx / barTimeMs 对位，不再携带冻结时刻。
  final sync = ChartSyncController();
  sync.publishCrosshair(
    on: true,
    barIdx: 5,
    price: 10.5,
    ownerLevel: 0,
    ownerKey: 0,
    matchMode: CrosshairMatchMode.timeMs,
    barTimeMs: 5 * 60000,
    tooltip: true,
  );
  final firstOk = sync.crosshairOn &&
      sync.crosshairBarIdx == 5 &&
      sync.crosshairBarTimeMs == 5 * 60000 &&
      sync.crosshairTooltip;
  // 模拟主窗向左移动：广播新 barIdx/时刻，联动状态必须跟着更新（不冻在 5）。
  sync.publishCrosshair(
    on: true,
    barIdx: 2,
    price: 10.2,
    ownerLevel: 0,
    ownerKey: 0,
    matchMode: CrosshairMatchMode.timeMs,
    barTimeMs: 2 * 60000,
    tooltip: true,
  );
  final movedOk = sync.crosshairBarIdx == 2 &&
      sync.crosshairBarTimeMs == 2 * 60000 &&
      sync.crosshairTooltip;
  check(
    'sync_broadcast_follows_moved_crosshair_bar',
    firstOk && movedOk,
    {
      'firstOk': firstOk,
      'movedOk': movedOk,
      'barIdx': sync.crosshairBarIdx,
      'barTimeMs': sync.crosshairBarTimeMs,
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

Future<List<RobotVerifyPhase>> runCrosshairHistory20261217Phases({
  required String klineRoot,
  bool skipFlutterTest = false,
}) async {
  return [
    if (!skipFlutterTest)
      await runCrosshairHistoryFlutterTestPhase(klineRoot: klineRoot),
    await runCrosshairHistoryInProcessPhase(klineRoot: klineRoot),
  ];
}