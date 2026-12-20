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

const _cats = ['百度', '东财', '两融', '龙虎榜', 'TV'];

int _countLabel(CrosshairTooltipBridge b, String label) => b.rows.value
    .where((r) => !r.isSeparator && !r.isStar && r.label == label)
    .length;

void main() {
  testWidgets('安卓横向十字信息：无第三方数据时补 5 类占位横线，桌面不补',
      (tester) async {
    final bars = [for (var i = 0; i < 30; i++) _bar(i, 10 + i * 0.1)];
    final sync = ChartSyncController();
    final bridge = CrosshairTooltipBridge();

    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: SizedBox(
          width: 400,
          height: 500,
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
            indicatorsEnabled: true,
            mobileLayout: false,
            tapFlashEnabled: true, // 安卓交互
            sync: sync,
            tooltipBridge: bridge,
            dockTooltipPanel: true,
          ),
        ),
      ),
    ));
    await tester.pump();

    // 长按中区弹轮盘，滑向「十字信息」扇区（162° 左下）激活信息窗。
    final origin = tester.getTopLeft(find.byType(KlineChart));
    final center = origin + const Offset(200, 250);
    final g = await tester.startGesture(center);
    await tester.pump(const Duration(milliseconds: 600));
    await tester.pump();
    expect(find.byType(GestureWheel), findsOneWidget);
    await g.moveBy(const Offset(-136, 44));
    await tester.pump();
    await g.up();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));

    // 无第三方数据：5 类各补一条占位横线（value 为【—】）。
    for (final c in _cats) {
      expect(_countLabel(bridge, c), 1, reason: '$c 应有一条占位行');
    }
    final placeholders = bridge.rows.value.where(
      (r) => !r.isSeparator && !r.isStar && r.value == '【—】',
    );
    expect(placeholders.length, 5, reason: '共 5 类占位横线');
  });

  testWidgets('桌面模式（tapFlashEnabled=false）不补占位横线', (tester) async {
    final bars = [for (var i = 0; i < 30; i++) _bar(i, 10 + i * 0.1)];
    final sync = ChartSyncController();
    final bridge = CrosshairTooltipBridge();

    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: SizedBox(
          width: 400,
          height: 500,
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
            indicatorsEnabled: true,
            mobileLayout: false,
            tapFlashEnabled: false, // 桌面
            sync: sync,
            tooltipBridge: bridge,
            dockTooltipPanel: true,
          ),
        ),
      ),
    ));
    await tester.pump();

    // 桌面双击中区开十字信息（走 _cycleCrosshair → 桥发布）。
    final origin = tester.getTopLeft(find.byType(KlineChart));
    final center = origin + const Offset(200, 250);
    await tester.tapAt(center);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 40));
    await tester.tapAt(center);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 40));

    final placeholders = bridge.rows.value.where(
      (r) => !r.isSeparator && !r.isStar && r.value == '【—】',
    );
    expect(placeholders.length, 0, reason: '桌面不应补占位横线');
  });
}
