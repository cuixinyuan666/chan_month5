import 'package:chan_kline/models/chart_indicator.dart';
import 'package:chan_kline/models/k1_analysis.dart';
import 'package:chan_kline/models/kline_bar.dart';
import 'package:chan_kline/models/level_models.dart';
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

Widget _chart({
  Key? key,
  bool tapFlashEnabled = true,
  VoidCallback? onWheelSettings,
  bool emptyBars = false,
}) {
  final bars =
      emptyBars ? <KlineBar>[] : [for (var i = 0; i < 12; i++) _bar(i, 10 + i * 0.1)];
  return KlineChart(
    key: key,
    bars: bars,
    levels: const [LevelBundle(level: 0), LevelBundle(level: 1)],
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
      const MainChartIndicator.kn(1),
    },
    subIndicators: const <SubChartIndicator>{},
    indicatorsEnabled: true,
    mobileLayout: tapFlashEnabled,
    tapFlashEnabled: tapFlashEnabled,
    onWheelSettings: onWheelSettings,
  );
}

Future<TestGesture> _longPress(WidgetTester tester, Offset at) async {
  final gesture = await tester.startGesture(at);
  await tester.pump(const Duration(milliseconds: 600));
  await tester.pump();
  return gesture;
}

void main() {
  test('indexFromAngle 覆盖 10 个扇区中心', () {
    expect(GestureWheel.indexFromAngle(270), 0);
    expect(GestureWheel.indexFromAngle(306), 1);
    expect(GestureWheel.indexFromAngle(342), 2);
    expect(GestureWheel.indexFromAngle(18), 3);
    expect(GestureWheel.indexFromAngle(90), 5);
    expect(GestureWheel.indexFromAngle(180), 7);
    expect(GestureWheel.indexFromAngle(234), 9);
    expect(GestureWheel.indexFromAngle(-90), 0);
  });

  testWidgets('轮盘可在 Overlay 中正常绘制，十字线态可继续打开并显示关闭扇区', (tester) async {
    const key = ValueKey('chart');
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SizedBox(width: 400, height: 700, child: _chart(key: key)),
        ),
      ),
    );
    await tester.pump();
    final center = tester.getCenter(find.byKey(key));

    // 长按中区：轮盘出现在全屏 Overlay。
    var gesture = await _longPress(tester, center);
    expect(find.byType(GestureWheel), findsOneWidget);
    expect(find.text('十字线'), findsOneWidget);
    // 标签文字显式关闭下划线，不继承外层 TextStyle 的装饰线。
    final labelTexts = tester.widgetList<Text>(
      find.descendant(
        of: find.byType(GestureWheel),
        matching: find.byType(Text),
      ),
    );
    expect(labelTexts, isNotEmpty);
    for (final t in labelTexts) {
      expect(t.style?.decoration, TextDecoration.none);
    }

    // 滑向右偏上（342°）越过最外围虚线确认环（>130px）触发“十字线”：轮盘隐藏，十字线保持开启。
    await gesture.moveBy(const Offset(136, -44));
    await tester.pump();
    expect(find.byType(GestureWheel), findsNothing);
    await gesture.up();
    await tester.pumpAndSettle();

    // 十字线开启时长按中区仍能弹出轮盘，且该扇区文案变为“关闭十字线”。
    gesture = await _longPress(tester, center);
    expect(find.byType(GestureWheel), findsOneWidget);
    expect(find.text('关十字线'), findsOneWidget);

    // 再滑到该扇区（越过确认环）：关闭十字线，轮盘收起。
    await gesture.moveBy(const Offset(136, -44));
    await tester.pump();
    expect(find.byType(GestureWheel), findsNothing);
    await gesture.up();
    await tester.pumpAndSettle();

    // 关闭后再长按：扇区恢复“十字线”。
    gesture = await _longPress(tester, center);
    expect(find.byType(GestureWheel), findsOneWidget);
    expect(find.text('十字线'), findsOneWidget);
    expect(find.text('关十字线'), findsNothing);
    await gesture.up();
    await tester.pumpAndSettle();
    expect(find.byType(GestureWheel), findsNothing);
  });

  testWidgets('退回中心后可重新选择扇区（不永久锁死高亮/声音）', (tester) async {
    const key = ValueKey('chart-recenter');
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SizedBox(width: 400, height: 700, child: _chart(key: key)),
        ),
      ),
    );
    await tester.pump();
    final center = tester.getCenter(find.byKey(key));

    final gesture = await _longPress(tester, center);
    expect(find.byType(GestureWheel), findsOneWidget);

    // 滑到右偏上（342°=十字线扇区 index2），仍在扇区环内、未越过确认环：
    // 只高亮，轮盘保持。
    await gesture.moveBy(const Offset(78, -25));
    await tester.pump();
    var wheel = tester.widget<GestureWheel>(find.byType(GestureWheel));
    expect(wheel.selectedIndex, 2);
    expect(find.byType(GestureWheel), findsOneWidget);

    // 退回中心：高亮清除，但轮盘不消失、不锁死。
    await gesture.moveBy(const Offset(-78, 25));
    await tester.pump();
    wheel = tester.widget<GestureWheel>(find.byType(GestureWheel));
    expect(wheel.selectedIndex, -1);
    expect(find.byType(GestureWheel), findsOneWidget);

    // 再次滑出到另一扇区（正下方 90°=横向缩放 index5）：必须能重新高亮。
    await gesture.moveBy(const Offset(0, 82));
    await tester.pump();
    wheel = tester.widget<GestureWheel>(find.byType(GestureWheel));
    expect(wheel.selectedIndex, 5);

    await gesture.up();
    await tester.pumpAndSettle();
  });

  testWidgets('无 K 线时仍弹出轮盘，设置可用、依赖K线的扇区置灰', (tester) async {
    const key = ValueKey('chart-empty');
    var settingsTapped = false;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SizedBox(
            width: 400,
            height: 700,
            child: _chart(
              key: key,
              emptyBars: true,
              onWheelSettings: () => settingsTapped = true,
            ),
          ),
        ),
      ),
    );
    await tester.pump();
    final center = tester.getCenter(find.byKey(key));

    // 无 K 线：长按中区仍应弹出轮盘。
    final gesture = await _longPress(tester, center);
    expect(find.byType(GestureWheel), findsOneWidget);
    final wheel = tester.widget<GestureWheel>(find.byType(GestureWheel));
    // 设置扇区可用（未置灰）；缩放/十字线等依赖 K 线的扇区置灰。
    expect(
      wheel.disabledIndices.contains(WheelAction.openSettings.index),
      isFalse,
    );
    expect(
      wheel.disabledIndices.contains(WheelAction.verticalZoom.index),
      isTrue,
    );
    expect(
      wheel.disabledIndices.contains(WheelAction.crosshairOnly.index),
      isTrue,
    );

    // 滑到设置扇区（234°）越过确认环，应触发设置回调。
    await gesture.moveBy(const Offset(-110, -85));
    await tester.pump();
    expect(settingsTapped, isTrue);
    await gesture.up();
    await tester.pumpAndSettle();
  });

  testWidgets('不可用扇区置灰且不触发，长按取消会清理轮盘', (tester) async {
    const key = ValueKey('chart-disabled');
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SizedBox(
            width: 400,
            height: 700,
            child: _chart(key: key, onWheelSettings: null),
          ),
        ),
      ),
    );
    await tester.pump();
    final center = tester.getCenter(find.byKey(key));

    var gesture = await _longPress(tester, center);
    expect(find.byType(GestureWheel), findsOneWidget);
    // 设置扇区（234°）回调为 null：滑过去保持轮盘存在且不关轮盘。
    final wheel = tester.widget<GestureWheel>(find.byType(GestureWheel));
    expect(
      wheel.disabledIndices.contains(WheelAction.openSettings.index),
      isTrue,
    );
    await gesture.moveBy(const Offset(-110, -85));
    await tester.pump();
    expect(find.byType(GestureWheel), findsOneWidget);

    // 系统取消手势：轮盘与状态清理，不残留 Overlay。
    await gesture.cancel();
    await tester.pumpAndSettle();
    expect(find.byType(GestureWheel), findsNothing);
  });
}
