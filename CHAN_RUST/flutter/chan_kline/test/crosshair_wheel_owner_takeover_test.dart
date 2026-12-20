import 'package:chan_kline/models/chart_indicator.dart';
import 'package:chan_kline/models/k1_analysis.dart';
import 'package:chan_kline/models/kline_bar.dart';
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

Widget _pane({
  required int level,
  required ChartSyncController sync,
  required CrosshairTooltipBridge bridge,
  required List<KlineBar> bars,
}) {
  return SizedBox(
    width: 400,
    height: 420,
    child: KlineChart(
      key: ValueKey('level-$level'),
      bars: bars,
      period: '1d',
      combineFrames: const [],
      k0ConfirmSignals: const [],
      barFeatures: const [],
      k0Lines: const [],
      k1BarViews: const [],
      k1CombineFrames: const [],
      k1Analysis: const K1AnalysisBundle(),
      mainIndicators: <MainChartIndicator>{const MainChartIndicator.kn(0)},
      subIndicators: const <SubChartIndicator>{},
      indicatorsEnabled: true,
      mobileLayout: true,
      tapFlashEnabled: true,
      sync: sync,
      displayLevel: level,
      forceSubPane: true,
      ownsKeyboard: level == 0,
      tooltipBridge: bridge,
      dockTooltipPanel: true,
    ),
  );
}

Finder _paneFinder(int level) => find.byWidgetPredicate(
      (w) => w is KlineChart && w.displayLevel == level,
    );

Future<TestGesture> _longPress(WidgetTester tester, Offset at) async {
  final gesture = await tester.startGesture(at);
  await tester.pump(const Duration(milliseconds: 600));
  await tester.pump();
  return gesture;
}

void main() {
  testWidgets(
      '分窗安卓交互：K0 向后移动冻结后点击 K1，冻结不被抹掉且 owner 切到 K1',
      (tester) async {
    final bars = [for (var i = 0; i < 30; i++) _bar(i, 10 + i * 0.1)];
    final sync = ChartSyncController();
    final bridge = CrosshairTooltipBridge();
    sync.viewportFor(0).resetForBarCount(bars.length);
    sync.viewportFor(1).resetForBarCount(bars.length);

    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: Column(
          children: [
            Expanded(
                child: _pane(level: 0, sync: sync, bridge: bridge, bars: bars)),
            Expanded(
                child: _pane(level: 1, sync: sync, bridge: bridge, bars: bars)),
          ],
        ),
      ),
    ));
    await tester.pump();

    // 1) K0 轮盘向后移动（18°，右下 (136,44) 越过确认环），松手冻结。
    final k0Box = tester.renderObject<RenderBox>(_paneFinder(0));
    final k0Origin = tester.getTopLeft(_paneFinder(0));
    final k0Center =
        k0Origin + Offset(k0Box.size.width / 2, k0Box.size.height / 2);
    final g0 = await _longPress(tester, k0Center);
    await g0.moveBy(const Offset(136, 44));
    await tester.pump();
    await g0.up();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));
    expect(sync.crosshairDataFrozen, isTrue, reason: 'K0 向后移动后应处于冻结态');
    expect(sync.crosshairOwnerKey, 0);

    // 2) 点击 K1 窗口（中区 tap 跟线，安卓交互路径）。
    final k1Box = tester.renderObject<RenderBox>(_paneFinder(1));
    final k1Origin = tester.getTopLeft(_paneFinder(1));
    final k1Center =
        k1Origin + Offset(k1Box.size.width / 2, k1Box.size.height / 2);
    await tester.tapAt(k1Center);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));

    // 关键断言：切到 K1 后 owner 换成 K1，且 K0 留下的冻结不被抹掉。
    // 未修复时，_syncCrosshairFreezeFromKeyboard 会因「本窗没按 Ctrl」
    // 把跨窗同步来的冻结当成局部 Ctrl 冻结清掉，广播 dataFrozen=false，
    // 表现为「切到 K1 后向后移动失效、看不到 K1 层级冻结时点的信息」。
    expect(sync.crosshairOwnerKey, 1, reason: '点击 K1 后 owner 应切到 K1');
    expect(sync.crosshairDataFrozen, isTrue,
        reason: '切到 K1 后冻结必须保持，否则向后移动读历史失效');

    // K1 本窗的冻结态（as-of 起点）也应保持，才能按 K1 层级读冻结时点。
    final k1State = tester.state(_paneFinder(1));
    final ws = debugCrosshairWheelStateOf(k1State);
    expect(ws.frozen, isTrue, reason: 'K1 接手后本窗仍应冻结在起点');
    expect(ws.anchorBarIdx, isNotNull,
        reason: 'K1 接手后冻结起点竖线应保留');
  });
}
