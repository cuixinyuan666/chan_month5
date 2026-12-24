import 'package:chan_kline/models/chart_indicator.dart';
import 'package:chan_kline/models/k1_analysis.dart';
import 'package:chan_kline/models/kline_bar.dart';
import 'package:chan_kline/widgets/chart_sync_controller.dart';
import 'package:chan_kline/widgets/crosshair_tooltip_panel.dart';
import 'package:chan_kline/widgets/kline_chart.dart';
import 'package:chan_kline/widgets/kline_viewport.dart';
import 'package:flutter/gestures.dart';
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
  required List<KlineBar> bars,
}) {
  return SizedBox(
    width: 390,
    height: 420,
    child: KlineChart(
      key: ValueKey('pane-$level'),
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
      tapFlashEnabled: false,
      sync: sync,
      displayLevel: level,
      forceSubPane: true,
      ownsKeyboard: level == 0,
      // 分窗口径：信息窗留在本窗内部，不用共享停靠面板。
      tooltipBridge: null,
      dockTooltipPanel: false,
    ),
  );
}

Map<String, double> _snap(KlineViewport v) => <String, double>{
      'xMin': v.viewXMin,
      'xMax': v.viewXMax,
      'yZoom': v.yZoomRatio,
      'yShift': v.yShiftRatio,
    };

Future<void> _middleClick(WidgetTester tester, Offset at) async {
  final g = await tester.startGesture(
    at,
    kind: PointerDeviceKind.mouse,
    buttons: kMiddleMouseButton,
  );
  await g.up();
  await tester.pump();
}

void main() {
  testWidgets(
      '分窗十字信息窗留在开启窗内部，不推挤布局，不改任何窗视口',
      (tester) async {
    final bars = [for (var i = 0; i < 120; i++) _bar(i, 10 + i * 0.05)];
    final sync = ChartSyncController();
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: Row(
          children: [
            _pane(level: 0, sync: sync, bars: bars),
            _pane(level: 1, sync: sync, bars: bars),
          ],
        ),
      ),
    ));
    await tester.pump();

    // 给两窗设明显不同的视口，验证开启/关闭十字线都不动它们。
    final vp0 = sync.viewportFor(0);
    final vp1 = sync.viewportFor(1);
    vp0
      ..viewXMin = 5
      ..viewXMax = 45
      ..yZoomRatio = 1.2
      ..yShiftRatio = 0.05;
    vp1
      ..viewXMin = 50
      ..viewXMax = 110
      ..yZoomRatio = 0.8
      ..yShiftRatio = -0.04;
    final before0 = _snap(vp0);
    final before1 = _snap(vp1);
    final k0Finder = find.byKey(const ValueKey('pane-0'));
    final k1Finder = find.byKey(const ValueKey('pane-1'));
    final k0RectBefore = tester.getRect(k0Finder);
    final k1RectBefore = tester.getRect(k1Finder);

    final center = k0RectBefore.center;
    // 第一次：仅十字线。
    await _middleClick(tester, center);
    expect(sync.crosshairOn, isTrue);
    expect(sync.crosshairTooltip, isFalse);
    expect(sync.crosshairOwnerLevel, 0);
    expect(find.byType(CrosshairTooltipPanel), findsNothing);

    // 第二次：打开十字信息窗（应在本窗内部悬浮）。
    await _middleClick(tester, center);
    expect(sync.crosshairTooltip, isTrue);
    expect(sync.crosshairOwnerLevel, 0);
    expect(
      find.descendant(
        of: k0Finder,
        matching: find.byType(CrosshairTooltipPanel),
      ),
      findsOneWidget,
      reason: '十字信息窗应留在开启它的 K0 窗内',
    );
    expect(
      find.descendant(
        of: k1Finder,
        matching: find.byType(CrosshairTooltipPanel),
      ),
      findsNothing,
      reason: '被动窗不得跟着长出信息窗',
    );
    expect(tester.getRect(k0Finder), k0RectBefore,
        reason: '开信息窗不得改变 K0 窗几何');
    expect(tester.getRect(k1Finder), k1RectBefore,
        reason: '开信息窗不得改变 K1 窗几何');
    expect(_snap(vp0), before0, reason: '开信息窗不得改 K0 视口');
    expect(_snap(vp1), before1, reason: '开信息窗不得改 K1 视口');

    // 关闭十字线：两窗视口仍保持原样，不 showAllBars 还原。
    await _middleClick(tester, center);
    expect(sync.crosshairOn, isFalse);
    expect(_snap(vp0), before0, reason: '关十字线不得还原 K0 视口');
    expect(_snap(vp1), before1, reason: '关十字线不得还原 K1 视口');
  });
}