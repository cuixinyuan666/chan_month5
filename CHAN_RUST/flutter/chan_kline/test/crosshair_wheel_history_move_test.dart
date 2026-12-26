import 'package:chan_kline/models/chart_indicator.dart';
import 'package:chan_kline/models/k1_analysis.dart';
import 'package:chan_kline/models/kline_bar.dart';
import 'package:chan_kline/models/kline_combine_bundle.dart';
import 'package:chan_kline/widgets/chart_sync_controller.dart';
import 'package:chan_kline/widgets/crosshair_tooltip_bridge.dart';
import 'package:chan_kline/widgets/gesture_wheel.dart';
import 'package:chan_kline/widgets/kline_chart.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

KlineBar _bar(int idx, double close) => KlineBar(
      idx: idx,
      timeMs: DateTime(2024, 1, 2).millisecondsSinceEpoch + idx * 86400000,
      timeText: 'd$idx',
      open: close - 0.02,
      high: close + 0.05,
      low: close - 0.05,
      close: close,
      volume: 100.0 + idx,
      amount: (100.0 + idx) * close,
    );

String? _k0IdxValue(CrosshairTooltipBridge bridge) {
  for (final r in bridge.rows.value) {
    if (!r.isSeparator && !r.isStar && r.label == 'K0 idx') {
      final m = RegExp(r'\d+').firstMatch(r.value);
      return m?.group(0);
    }
  }
  return null;
}

Future<TestGesture> _longPress(WidgetTester tester, Offset at) async {
  final gesture = await tester.startGesture(at);
  await tester.pump(const Duration(milliseconds: 600));
  await tester.pump();
  return gesture;
}

void main() {
  testWidgets(
      '轮盘向后移动：滑出确认区后实时选点、松手锁定冻结起点竖线、后续十字线更新信息窗',
      (tester) async {
    final bars = [for (var i = 0; i < 30; i++) _bar(i, 10 + i * 0.1)];
    final sync = ChartSyncController();
    final bridge = CrosshairTooltipBridge();
    final requestedAsOf = <int>[];
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: SizedBox(
          width: 400,
          height: 700,
          child: KlineChart(
            bars: bars,
            period: '1d',
            combineFrames: const [],
            k0ConfirmSignals: const [],
            barFeatures: const [],
            k0Lines: const [],
            k1BarViews: const [],
            k1CombineFrames: const [],
            k1Analysis: const K1AnalysisBundle(),
            mainIndicators: <MainChartIndicator>{
              const MainChartIndicator.kn(0),
            },
            subIndicators: const <SubChartIndicator>{},
            indicatorsEnabled: true,
            mobileLayout: true,
            tapFlashEnabled: true,
            sync: sync,
            viewportKey: 0,
            tooltipBridge: bridge,
            dockTooltipPanel: true,
            sessionAsOfBundle: (asOf) {
              requestedAsOf.add(asOf);
              return KlineCombineBundle.empty();
            },
          ),
        ),
      ),
    ));
    await tester.pump();

    final chartBox = tester.renderObject<RenderBox>(find.byType(KlineChart));
    final origin = tester.getTopLeft(find.byType(KlineChart));
    final center = origin + Offset(chartBox.size.width / 2, chartBox.size.height / 2);

    // 十字线原本关闭，长按中区弹出轮盘，滑向右下 18°（向后移动）越过确认环。
    final gesture = await _longPress(tester, center);
    expect(find.byType(GestureWheel), findsOneWidget);
    await gesture.moveBy(const Offset(136, 44));
    await tester.pump();
    expect(find.byType(GestureWheel), findsNothing);

    final state = tester.state(find.byType(KlineChart));
    var wheelState = debugCrosshairWheelStateOf(state);
    expect(wheelState.crosshairBarIdx, isNotNull);
    expect(wheelState.frozen, isFalse,
        reason: '选起点阶段不冻结，图表应实时跟随手指');
    expect(wheelState.anchorBarIdx, isNull);
    expect(bridge.shown.value, isTrue,
        reason: '向后移动应自动开启十字信息窗口供选点时读数');
    final triggerIdx = int.parse(_k0IdxValue(bridge)!);
    expect(triggerIdx, greaterThan(5));

    // 滑出绿色确认区后继续向左自由移动：图表实时按当前手指根重算（不冻结）。
    requestedAsOf.clear();
    await gesture.moveTo(origin + Offset(70, 340));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));
    wheelState = debugCrosshairWheelStateOf(state);
    expect(wheelState.frozen, isFalse);
    expect(wheelState.anchorBarIdx, isNull);
    expect(bridge.shown.value, isTrue);
    final pickedIdx = int.parse(_k0IdxValue(bridge)!);
    expect(pickedIdx, lessThan(triggerIdx),
        reason: '手指滑到左侧更早的 K，信息窗和图表 as-of 都应实时跟随');
    expect(requestedAsOf, contains(pickedIdx),
        reason: '选点阶段图表应按手指所在根实时重算 as-of');

    // 松手：锁定松手这根为冻结起点，并留下起点竖线（锚点）。
    await gesture.up();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));
    wheelState = debugCrosshairWheelStateOf(state);
    expect(wheelState.frozen, isTrue);
    expect(wheelState.wheelFreeze, isTrue);
    expect(wheelState.anchorBarIdx, wheelState.crosshairBarIdx);
    expect(wheelState.frozenBarIdx, wheelState.anchorBarIdx);
    expect(wheelState.frozenAsOf, pickedIdx);
    final anchorIdx = wheelState.anchorBarIdx!;
    expect(pickedIdx, bars[anchorIdx].idx);
    expect(bridge.shown.value, isTrue);

    // 松手后再移动活动十字线：信息窗显示最新位置，锚点竖线和冻结 as-of 不动。
    requestedAsOf.clear();
    final move = await tester.startGesture(origin + Offset(70, 340));
    await tester.pump(const Duration(milliseconds: 50));
    await move.moveTo(origin + Offset(330, 340));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));
    await move.up();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));

    wheelState = debugCrosshairWheelStateOf(state);
    final activeIdx = wheelState.crosshairBarIdx!;
    expect(activeIdx, isNot(anchorIdx));
    expect(activeIdx, greaterThan(anchorIdx));
    expect(wheelState.anchorBarIdx, anchorIdx,
        reason: '首次松手留下的挂点竖线必须留在原处');
    expect(wheelState.frozenAsOf, pickedIdx,
        reason: '图表冻结端点保持在松手那根，不随活动十字线移动');
    final latestTooltipIdx = int.parse(_k0IdxValue(bridge)!);
    expect(latestTooltipIdx, isNot(pickedIdx),
        reason: '十字信息窗口应显示最新活动十字线所在根');
    expect(requestedAsOf, contains(pickedIdx),
        reason: '活动十字线移动后图表仍按冻结起点 as-of 绘制');
    expect(requestedAsOf, contains(latestTooltipIdx),
        reason: '十字信息窗口按最新活动十字线所在根重算');

    // 关闭十字线：锚点竖线与冻结一并清除（长按轮盘滑向右上 342° 扇区）。
    final closeGesture = await _longPress(tester, center);
    expect(find.byType(GestureWheel), findsOneWidget);
    expect(find.text('关十字线'), findsOneWidget);
    await closeGesture.moveBy(const Offset(136, -44));
    await tester.pump();
    await closeGesture.up();
    await tester.pumpAndSettle();
    wheelState = debugCrosshairWheelStateOf(state);
    expect(wheelState.crosshairBarIdx, isNull);
    expect(wheelState.anchorBarIdx, isNull);
    expect(wheelState.frozen, isFalse);
    expect(wheelState.wheelFreeze, isFalse);
    expect(bridge.shown.value, isFalse);
  });

  test('跨窗同步广播带上轮盘冻结起点时间戳并在关闭时清空', () {
    final sync = ChartSyncController();
    sync.publishCrosshair(
      on: true,
      barIdx: 5,
      price: 10.5,
      dataFrozen: true,
      frozenTimeMs: 123456,
      anchorTimeMs: 123456,
    );
    expect(sync.crosshairDataFrozen, isTrue);
    expect(sync.crosshairFrozenTimeMs, 123456);
    expect(sync.crosshairAnchorTimeMs, 123456);
    sync.publishCrosshair(on: false);
    expect(sync.crosshairAnchorTimeMs, isNull);
  });
}
