// Ctrl + 十字线历史十字信息专项套件（2026-12-17，二次修正版）。
//
// 适配本轮改动（用户口径：图表不变、仅十字信息窗随线读历史）：
// - 十字线开启（含十字信息）时按住 Ctrl 向左移动十字线：
//   K 线图数据（asOf 结构、合并框、展示轨、指标）保持在按下 Ctrl 时的 as-of 不变；
//   仅十字信息窗口随十字线当前所在历史根动态更新（K0 idx 0..9、K1/K2/KN 各层各自读取）；
// - 多窗口联动时主窗广播当前 barIdx / timeMs 与冻结时刻：
//   各窗图表按冻结时刻固定，十字信息面板由当前主窗按本窗当前十字线根动态重算；
// - Ctrl 拖线仍只移线、不平移视口；松开 Ctrl 退出冻结并恢复随线绘制。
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

  final chartFile =
      File('$klineRoot${Platform.pathSeparator}lib${Platform.pathSeparator}'
          'widgets${Platform.pathSeparator}kline_chart.dart');
  final syncFile =
      File('$klineRoot${Platform.pathSeparator}lib${Platform.pathSeparator}'
          'widgets${Platform.pathSeparator}chart_sync_controller.dart');
  final chartSrc = chartFile.existsSync() ? chartFile.readAsStringSync() : '';
  final syncSrc = syncFile.existsSync() ? syncFile.readAsStringSync() : '';

  // ① 图表冻结：绘制入口 _crosshairPaintAsOfIdx 在 Ctrl 冻结点返回 _frozenAsOf，
  //    联动控制器恢复 dataFrozen/frozenTimeMs 广播（各窗图表按冻结时刻固定）。
  check(
    'chart_paint_frozen_on_ctrl',
    chartSrc.isNotEmpty &&
        syncSrc.isNotEmpty &&
        chartSrc.contains('if (_crosshairFrozen && _frozenAsOf != null) '
            'return _frozenAsOf!;') &&
        chartSrc.contains('int? _frozenAsOf;') &&
        chartSrc.contains('dataFrozen: _crosshairFrozen') &&
        chartSrc.contains('frozenTimeMs: _frozenBarTimeMs()') &&
        chartSrc.contains('void _applySyncedDataFreeze()') &&
        syncSrc.contains('bool get crosshairDataFrozen') &&
        syncSrc.contains('int? get crosshairFrozenTimeMs'),
    {'chartExists': chartFile.existsSync(), 'syncExists': syncFile.existsSync()},
  );

  // ② 十字信息窗动态：面板不再读冻结行快照，按传入 barIdx 重算；
  //    _tooltipRowsAllLevels 用当前 bar.idx 取历史 as-of，不复用冻结图表 as-of。
  final tooltipRowsIdx = chartSrc.indexOf('List<CrosshairTooltipRow> _tooltipRowsAllLevels(');
  final tooltipRowsEnd = tooltipRowsIdx < 0
      ? 0
      : (tooltipRowsIdx + 1800 > chartSrc.length
          ? chartSrc.length
          : tooltipRowsIdx + 1800);
  final tooltipRowsSlice = tooltipRowsIdx < 0
      ? ''
      : chartSrc.substring(tooltipRowsIdx, tooltipRowsEnd);
  check(
    'tooltip_panel_follows_current_history_bar',
    chartSrc.contains('List<CrosshairTooltipRow> _tooltipRowsForBar(int barIdx)') &&
        chartSrc.contains('return _tooltipRowsAt(barIdx);') &&
        !chartSrc.contains('_frozenRows') &&
        tooltipRowsSlice.contains('? bar.idx') &&
        tooltipRowsSlice.contains('final asOfBundle = _bundleForZsAsOf(asOf);') &&
        chartSrc.contains('void _syncCrosshairFreezeFromKeyboard({bool rebuild = true})') &&
        chartSrc.contains('_crosshairFrozen = true;'),
    {
      'tooltipUsesBarIdxAsOf': tooltipRowsSlice.contains('? bar.idx'),
      'noFrozenRowsSnapshot': !chartSrc.contains('_frozenRows'),
    },
  );

  // ③ 窗内指标栏读数（百度/副图 chip）仍属于图表侧：Ctrl 冻结时锚在冻结根。
  check(
    'chart_readouts_stay_frozen_with_chart',
    chartSrc.contains('final frozenBar = _crosshairFrozen ? _frozenBarIdx : null;'),
    {},
  );

  // ④ Ctrl 拖线仍不平移视口（只移线），且拖线前先锁图表冻结点。
  final panStartIdx = chartSrc.indexOf('void _onPanStart(');
  final panEnd = panStartIdx < 0
      ? 0
      : (panStartIdx + 1600 > chartSrc.length
          ? chartSrc.length
          : panStartIdx + 1600);
  final panSlice = panStartIdx < 0 ? '' : chartSrc.substring(panStartIdx, panEnd);
  check(
    'ctrl_drag_freezes_chart_and_moves_line_without_panning',
    panSlice.contains('HardwareKeyboard.instance.isControlPressed') &&
        panSlice.contains('_syncCrosshairFreezeFromKeyboard();') &&
        panSlice.contains('_crosshairCtrlDrag = true') &&
        panSlice.contains('_panning = false'),
    {},
  );

  // ⑤ 联动广播：冻结时刻保持不变，但十字线 barIdx/timeMs 照常随移动更新。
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
    dataFrozen: true,
    frozenTimeMs: 5 * 60000,
  );
  final frozenOk = sync.crosshairOn &&
      sync.crosshairBarIdx == 5 &&
      sync.crosshairDataFrozen &&
      sync.crosshairFrozenTimeMs == 5 * 60000 &&
      sync.crosshairTooltip;
  // 模拟主窗向左移动：冻结时刻不变（图表不动），联动 barIdx/时刻更新（信息窗跟线）。
  sync.publishCrosshair(
    on: true,
    barIdx: 2,
    price: 10.2,
    ownerLevel: 0,
    ownerKey: 0,
    matchMode: CrosshairMatchMode.timeMs,
    barTimeMs: 2 * 60000,
    tooltip: true,
    dataFrozen: true,
    frozenTimeMs: 5 * 60000,
  );
  final movedOk = sync.crosshairBarIdx == 2 &&
      sync.crosshairBarTimeMs == 2 * 60000 &&
      sync.crosshairFrozenTimeMs == 5 * 60000 &&
      sync.crosshairDataFrozen;
  // 松开 Ctrl：冻结解除，线继续跟手。
  sync.publishCrosshair(
    on: true,
    barIdx: 2,
    price: 10.2,
    ownerLevel: 0,
    ownerKey: 0,
    matchMode: CrosshairMatchMode.timeMs,
    barTimeMs: 2 * 60000,
    tooltip: true,
    dataFrozen: false,
    frozenTimeMs: null,
  );
  final releasedOk = !sync.crosshairDataFrozen &&
      sync.crosshairFrozenTimeMs == null &&
      sync.crosshairBarIdx == 2;
  check(
    'sync_keeps_frozen_time_while_line_moves',
    frozenOk && movedOk && releasedOk,
    {
      'frozenOk': frozenOk,
      'movedOk': movedOk,
      'releasedOk': releasedOk,
      'barIdx': sync.crosshairBarIdx,
      'frozenTimeMs': sync.crosshairFrozenTimeMs,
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