import 'package:chan_kline/models/chart_indicator.dart';
import 'package:chan_kline/models/k1_analysis.dart';
import 'package:chan_kline/models/kline_bar.dart';
import 'package:chan_kline/models/level_models.dart';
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
  int? displayLevel,
  Set<MainChartIndicator>? mainIndicators,
  void Function(Set<MainChartIndicator>)? onMainIndicatorsChanged,
  Set<MainChartIndicator>? localBaiduOn,
  void Function(Set<MainChartIndicator>)? onLocalBaiduChanged,
}) {
  final bars = [for (var i = 0; i < 8; i++) _bar(i, 10 + i * 0.1)];
  return KlineChart(
    key: key,
    displayLevel: displayLevel,
    forceSubPane: displayLevel != null,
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
    mainIndicators: mainIndicators ??
        <MainChartIndicator>{
          const MainChartIndicator.kn(0),
          const MainChartIndicator.kn(1),
        },
    subIndicators: const <SubChartIndicator>{},
    onMainIndicatorsChanged: onMainIndicatorsChanged,
    localBaiduOn: localBaiduOn,
    onLocalBaiduChanged: onLocalBaiduChanged,
    indicatorsEnabled: true,
  );
}

Finder _inChart(Key key, Finder matching) =>
    find.descendant(of: find.byKey(key), matching: matching);

/// 只匹配本窗指标面板里的文字（避免选中后窗内 chip 条出现同名文字）。
Finder _overlayText(Key chartKey, String label) => find.descendant(
      of: find.descendant(
        of: find.byKey(chartKey),
        matching: find.byKey(const ValueKey('main-indicator-picker')),
      ),
      matching: find.text(label),
    );

Future<void> _openMainPicker(WidgetTester tester, Key key) async {
  final toggle = _inChart(key, find.byIcon(Icons.expand_more)).first;
  await tester.tap(toggle);
  await tester.pumpAndSettle();
}

Future<void> _expandBaidu(WidgetTester tester, Key key) async {
  final baidu = _overlayText(key, '百度');
  await tester.ensureVisible(baidu);
  await tester.pumpAndSettle();
  await tester.tap(baidu);
  await tester.pumpAndSettle();
  // 百度母类下嵌套二级子分组：价位（短期支撑/压力等六项）。
  final levels = _overlayText(key, '价位');
  await tester.ensureVisible(levels);
  await tester.pumpAndSettle();
  await tester.tap(levels);
  await tester.pumpAndSettle();
}

TextDecoration? _itemDecoration(WidgetTester tester, Key key, String label) {
  final text = tester.widget<Text>(_overlayText(key, label));
  final root = text.textSpan! as TextSpan;
  final span = root.children!.first as TextSpan;
  return span.style?.decoration;
}

void main() {
  testWidgets('单图：展开百度后点选指标项能选中（回调勾选集含该项）', (tester) async {
    const key = ValueKey('single');
    Set<MainChartIndicator>? changed;
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: SizedBox(
          width: 1280,
          height: 800,
          child: _chart(
            key: key,
            mainIndicators: defaultMainIndicatorsK0(),
            onMainIndicatorsChanged: (v) => changed = v,
          ),
        ),
      ),
    ));
    await tester.pump();
    await _openMainPicker(tester, key);
    await _expandBaidu(tester, key);
    expect(_itemDecoration(tester, key, '短期支撑'), TextDecoration.lineThrough);
    await tester.ensureVisible(_overlayText(key, '短期支撑'));
    await tester.pumpAndSettle();
    await tester.tap(_overlayText(key, '短期支撑'));
    await tester.pumpAndSettle();
    expect(changed, isNotNull);
    expect(changed, contains(const MainChartIndicator.baiduShortSupport(0)));
  });

  testWidgets('分窗：百度默认全关，点击任一指标项可在本窗开启；与其它层窗口互不影响',
      (tester) async {
    const k0Key = ValueKey('level-0');
    const k1Key = ValueKey('level-1');
    var k0Changed = 0;
    var k1Changed = 0;
    Set<MainChartIndicator>? k0Baidu;
    Set<MainChartIndicator>? k1Baidu;
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: Row(
          children: [
            Expanded(
              child: _chart(
                key: k0Key,
                displayLevel: 0,
                mainIndicators: defaultLevelWindowMainIndicators(const [0, 1]),
                onMainIndicatorsChanged: (_) => k0Changed++,
                onLocalBaiduChanged: (v) => k0Baidu = v,
              ),
            ),
            Expanded(
              child: _chart(
                key: k1Key,
                displayLevel: 1,
                mainIndicators: defaultLevelWindowMainIndicators(const [0, 1]),
                onMainIndicatorsChanged: (_) => k1Changed++,
                onLocalBaiduChanged: (v) => k1Baidu = v,
              ),
            ),
          ],
        ),
      ),
    ));
    await tester.pump();

    // K1 窗展开 K1 层级下的「百度」母类并点选「短期支撑」：本窗变选中，不写全局勾选集
    await _openMainPicker(tester, k1Key);
    await _expandBaidu(tester, k1Key);
    expect(_itemDecoration(tester, k1Key, '短期支撑'), TextDecoration.lineThrough);
    await tester.ensureVisible(_overlayText(k1Key, '短期支撑'));
    await tester.pumpAndSettle();
    await tester.tap(_overlayText(k1Key, '短期支撑'));
    await tester.pumpAndSettle();
    expect(_itemDecoration(tester, k1Key, '短期支撑'), TextDecoration.none,
        reason: '点击后本窗该百度指标应变为已勾选（不再删除线）');
    expect(k1Changed, 0, reason: '分窗本地开关不应回调全局勾选集');
    expect(k1Baidu, contains(const MainChartIndicator.baiduShortSupport(0)),
        reason: '本窗开关需上报父层汇总顶栏图例');
    expect(k0Baidu, isNull);

    // 再点一次可取消：回到未勾选
    await tester.tap(_overlayText(k1Key, '短期支撑'));
    await tester.pumpAndSettle();
    expect(_itemDecoration(tester, k1Key, '短期支撑'), TextDecoration.lineThrough);
    expect(k1Baidu, isEmpty);

    // 再次开启后，K0 窗同一项仍是未勾选（各层级窗独立）
    await tester.tap(_overlayText(k1Key, '短期支撑'));
    await tester.pumpAndSettle();
    await _openMainPicker(tester, k0Key);
    await _expandBaidu(tester, k0Key);
    expect(_itemDecoration(tester, k0Key, '短期支撑'), TextDecoration.lineThrough,
        reason: 'K1 窗开启不应影响 K0 窗');
    expect(_itemDecoration(tester, k0Key, '短期压力'), TextDecoration.lineThrough);
    expect(k0Changed, 0);
  });
}