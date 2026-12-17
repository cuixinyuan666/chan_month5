import 'package:chan_kline/models/chart_indicator.dart';
import 'package:chan_kline/models/k1_analysis.dart';
import 'package:chan_kline/models/kline_bar.dart';
import 'package:chan_kline/models/kline_combine_bundle.dart';
import 'package:chan_kline/widgets/chart_sync_controller.dart';
import 'package:chan_kline/widgets/crosshair_tooltip_bridge.dart';
import 'package:chan_kline/widgets/kline_chart.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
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

void main() {
  testWidgets('Ctrl+向左移动十字线：历史读数随当前根动态更新，不停在起始根',
      (tester) async {
    final bars = [for (var i = 0; i < 30; i++) _bar(i, 10 + i * 0.1)];
    final sync = ChartSyncController();
    final bridge = CrosshairTooltipBridge();
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: SizedBox(
          width: 900,
          height: 600,
          child: KlineChart(
            bars: bars,
            period: '1d',
            chipOnlyMode: true,
            combineFrames: const [],
            k0ConfirmSignals: const [],
            barFeatures: const [],
            k0Lines: const [],
            k1BarViews: const [],
            k1CombineFrames: const [],
            k1Analysis: const K1AnalysisBundle(),
            mainIndicators: <MainChartIndicator>{const MainChartIndicator.kn(0)},
            subIndicators: const <SubChartIndicator>{},
            sync: sync,
            viewportKey: 0,
            tooltipBridge: bridge,
            dockTooltipPanel: true,
          ),
        ),
      ),
    ));
    await tester.pump();

    // 先由联动开启「十字线+十字信息」，再把鼠标移入窗口让本窗接管。
    sync.publishCrosshair(
      on: true,
      barIdx: 20,
      price: 11.5,
      ownerLevel: 0,
      tooltip: true,
    );
    await tester.pump();

    final chartBox = tester.renderObject<RenderBox>(find.byType(KlineChart));
    final origin = tester.getTopLeft(find.byType(KlineChart));
    final start = origin + Offset(chartBox.size.width * 0.8, chartBox.size.height * 0.4);
    final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
    await mouse.moveTo(start);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));
    final before = int.parse(_k0IdxValue(bridge)!);
    expect(before, greaterThan(10), reason: '起始应在右侧较新的 K 上');

    // 按住 Ctrl 向左拖动：应动态读取更早的历史根，而不是停在起始快照。
    await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    final drag = await tester.startGesture(start, kind: PointerDeviceKind.mouse);
    await tester.pump();
    await drag.moveTo(
      origin + Offset(chartBox.size.width * 0.1, chartBox.size.height * 0.4),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));
    await drag.up();
    await tester.pump();
    await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    await tester.pump();

    final after = int.parse(_k0IdxValue(bridge)!);
    expect(after, lessThan(before),
        reason: 'Ctrl 向左移动后十字信息应切到更早的 K0 idx');
  });

  testWidgets('Ctrl+向左移动：图表 as-of 冻结在起始根，十字信息按当前历史根重算',
      (tester) async {
    final bars = [for (var i = 0; i < 30; i++) _bar(i, 10 + i * 0.1)];
    final sync = ChartSyncController();
    final bridge = CrosshairTooltipBridge();
    final requestedAsOf = <int>[];
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: SizedBox(
          width: 900,
          height: 600,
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
            mainIndicators: <MainChartIndicator>{const MainChartIndicator.kn(0)},
            subIndicators: const <SubChartIndicator>{},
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

    sync.publishCrosshair(
      on: true,
      barIdx: 20,
      price: 11.5,
      ownerLevel: 0,
      tooltip: true,
    );
    await tester.pump();

    final chartBox = tester.renderObject<RenderBox>(find.byType(KlineChart));
    final origin = tester.getTopLeft(find.byType(KlineChart));
    final start =
        origin + Offset(chartBox.size.width * 0.8, chartBox.size.height * 0.35);
    final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
    await mouse.moveTo(start);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));
    final frozenIdx = int.parse(_k0IdxValue(bridge)!);
    expect(frozenIdx, greaterThan(10));

    requestedAsOf.clear();
    await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    final drag = await tester.startGesture(start, kind: PointerDeviceKind.mouse);
    await tester.pump();
    await drag.moveTo(
      origin + Offset(chartBox.size.width * 0.1, chartBox.size.height * 0.35),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));
    await drag.up();
    await tester.pump();

    final after = int.parse(_k0IdxValue(bridge)!);
    expect(after, lessThan(frozenIdx),
        reason: '十字信息窗口应随十字线读取更早的历史根');
    expect(requestedAsOf, contains(frozenIdx),
        reason: 'K 线图绘制必须仍用冻结在按下 Ctrl 时的 as-of（图表保持不变）');
    expect(requestedAsOf, contains(after),
        reason: '十字信息窗口必须按当前历史根重算，不能复用冻结 as-of');

    await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    await tester.pump();
  });
}