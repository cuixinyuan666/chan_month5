import 'package:chan_kline/models/chart_indicator.dart';
import 'package:chan_kline/models/k1_analysis.dart';
import 'package:chan_kline/models/kline_bar.dart';
import 'package:chan_kline/widgets/chart_sync_controller.dart';
import 'package:chan_kline/widgets/crosshair_tooltip_bridge.dart';
import 'package:chan_kline/widgets/kline_chart.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

KlineBar _bar(int idx) => KlineBar(
      idx: idx,
      timeMs: DateTime(2024, 1, 2).millisecondsSinceEpoch + idx * 86400000,
      timeText: 'd$idx',
      open: 10 + idx * 0.1 - 0.02,
      high: 10 + idx * 0.1 + 0.05,
      low: 10 + idx * 0.1 - 0.05,
      close: 10 + idx * 0.1,
      volume: 100.0 + idx,
      amount: 100.0,
    );

int? _k0IdxValue(CrosshairTooltipBridge bridge) {
  for (final r in bridge.rows.value) {
    if (!r.isSeparator && !r.isStar && r.label == 'K0 idx') {
      final m = RegExp(r'\d+').firstMatch(r.value);
      return m == null ? null : int.parse(m.group(0)!);
    }
  }
  return null;
}

void main() {
  testWidgets('十字线连续快速移动多根后停下：防抖刷新结果与直接停在该根一致',
      (tester) async {
    final bars = [for (var i = 0; i < 40; i++) _bar(i)];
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

    sync.publishCrosshair(
      on: true,
      barIdx: 30,
      price: 12.0,
      ownerLevel: 0,
      tooltip: true,
    );
    await tester.pump();

    final chartBox = tester.renderObject<RenderBox>(find.byType(KlineChart));
    final origin = tester.getTopLeft(find.byType(KlineChart));
    final y = origin.dy + chartBox.size.height * 0.4;
    final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
    await mouse.moveTo(Offset(origin.dx + chartBox.size.width * 0.80, y));
    await tester.pump(const Duration(milliseconds: 50));
    final before = _k0IdxValue(bridge)!;

    // 连续快速划过：中间不等待防抖定时器触发。
    for (final f in [0.70, 0.60, 0.50, 0.40, 0.30, 0.20]) {
      await mouse.moveTo(Offset(origin.dx + chartBox.size.width * f, y));
      await tester.pump();
    }
    final state = tester.state(find.byType(KlineChart));
    final finalBarIdx = debugCrosshairWheelStateOf(state).crosshairBarIdx!;
    // 停稳后防抖触发一次刷新。
    await tester.pump(const Duration(milliseconds: 60));
    final after = _k0IdxValue(bridge)!;
    expect(after, bars[finalBarIdx].idx,
        reason: '防抖结束后的信息面板根号必须等于最终停留根');
    expect(after, lessThan(before), reason: '快速左移后应落到更早的 K');

    // 直接跳到同一根（重新广播到同一位置）得到相同结果。
    sync.publishCrosshair(
      on: true,
      barIdx: finalBarIdx,
      price: 12.0,
      ownerLevel: 0,
      tooltip: true,
    );
    await tester.pump(const Duration(milliseconds: 60));
    expect(_k0IdxValue(bridge), after);
  });
}