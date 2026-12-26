import 'package:chan_kline/data/crawler_margin.dart';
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
  void Function(Set<SubChartIndicator>)? onSubIndicatorsChanged,
  void Function(Set<SubChartIndicator>)? onLocalMarginChanged,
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
    mainIndicators: <MainChartIndicator>{
      const MainChartIndicator.kn(0),
      const MainChartIndicator.kn(1),
    },
    subIndicators: const <SubChartIndicator>{},
    marginRows: parseMarginCsv('''
effective_date,trade_date,rzjme,rzyezb,rqye,rzye
2024-01-03,2024-01-02,1000000.0,2.50,0.0,60000000.0
'''),
    onSubIndicatorsChanged: onSubIndicatorsChanged,
    onLocalMarginChanged: onLocalMarginChanged,
    indicatorsEnabled: true,
  );
}

Finder _inChart(Key key, Finder matching) =>
    find.descendant(of: find.byKey(key), matching: matching);

/// 只匹配本窗副图指标面板里的文字（避免 chip 条同名文字）。
Finder _overlayText(Key chartKey, String label) => find.descendant(
  of: find.descendant(
    of: find.byKey(chartKey),
    matching: find.byKey(const ValueKey('sub-indicator-picker')),
  ),
  matching: find.textContaining(label),
);

Future<void> _openSubPicker(WidgetTester tester, Key key) async {
  // 主图/副图各一个展开钮：副图钮在后（副图带左上）。
  final toggle = _inChart(key, find.byIcon(Icons.expand_more)).last;
  await tester.tap(toggle);
  await tester.pumpAndSettle();
}

Future<void> _expandMargin(WidgetTester tester, Key key) async {
  final margin = _overlayText(key, '两融');
  await tester.ensureVisible(margin);
  await tester.pumpAndSettle();
  await tester.tap(margin);
  await tester.pumpAndSettle();
}

TextDecoration? _itemDecoration(WidgetTester tester, Key key, String label) {
  final text = tester.widget<Text>(_overlayText(key, label));
  final root = text.textSpan! as TextSpan;
  final span = root.children!.first as TextSpan;
  return span.style?.decoration;
}

void main() {
  testWidgets('单图：展开两融后点选融资净买入能选中（回调勾选集含该项）', (tester) async {
    const key = ValueKey('single');
    Set<SubChartIndicator>? changed;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SizedBox(
            width: 1280,
            height: 800,
            child: _chart(key: key, onSubIndicatorsChanged: (v) => changed = v),
          ),
        ),
      ),
    );
    await tester.pump();
    await _openSubPicker(tester, key);
    await _expandMargin(tester, key);
    expect(_itemDecoration(tester, key, '融资净买入'), TextDecoration.lineThrough);
    await tester.ensureVisible(_overlayText(key, '融资净买入'));
    await tester.pumpAndSettle();
    await tester.tap(_overlayText(key, '融资净买入'));
    await tester.pumpAndSettle();
    expect(changed, isNotNull);
    expect(changed, contains(const SubChartIndicator.marginNetBuy(0)));
  });

  testWidgets('分窗：两融默认全关，K1 窗点选只开本窗，与 K0 窗互不影响', (tester) async {
    const k0Key = ValueKey('level-0');
    const k1Key = ValueKey('level-1');
    var globalChanged = 0;
    Set<SubChartIndicator>? k0Margin;
    Set<SubChartIndicator>? k1Margin;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Row(
            children: [
              Expanded(
                child: _chart(
                  key: k0Key,
                  displayLevel: 0,
                  onSubIndicatorsChanged: (_) => globalChanged++,
                  onLocalMarginChanged: (v) => k0Margin = v,
                ),
              ),
              Expanded(
                child: _chart(
                  key: k1Key,
                  displayLevel: 1,
                  onSubIndicatorsChanged: (_) => globalChanged++,
                  onLocalMarginChanged: (v) => k1Margin = v,
                ),
              ),
            ],
          ),
        ),
      ),
    );
    await tester.pump();

    // K1 窗展开本层「两融」母类并点选「融资净买入」：本窗选中，不写全局集
    await _openSubPicker(tester, k1Key);
    await _expandMargin(tester, k1Key);
    expect(_itemDecoration(tester, k1Key, '融资净买入'), TextDecoration.lineThrough);
    await tester.ensureVisible(_overlayText(k1Key, '融资净买入'));
    await tester.pumpAndSettle();
    await tester.tap(_overlayText(k1Key, '融资净买入'));
    await tester.pumpAndSettle();
    expect(
      _itemDecoration(tester, k1Key, '融资净买入'),
      TextDecoration.none,
      reason: '点击后本窗该两融指标应变为已勾选（不再删除线）',
    );
    expect(globalChanged, 0, reason: '分窗本地开关不应回调全局勾选集');
    expect(
      k1Margin,
      contains(const SubChartIndicator.marginNetBuy(0)),
      reason: '本窗开关需上报父层汇总顶栏图例',
    );
    expect(k0Margin, isNull);

    // 再点一次可取消
    await tester.tap(_overlayText(k1Key, '融资净买入'));
    await tester.pumpAndSettle();
    expect(_itemDecoration(tester, k1Key, '融资净买入'), TextDecoration.lineThrough);
    expect(k1Margin, isEmpty);

    // 再次开启后，K0 窗同一项仍未勾选（各层级窗独立）
    await tester.tap(_overlayText(k1Key, '融资净买入'));
    await tester.pumpAndSettle();
    await _openSubPicker(tester, k0Key);
    await _expandMargin(tester, k0Key);
    expect(
      _itemDecoration(tester, k0Key, '融资净买入'),
      TextDecoration.lineThrough,
      reason: 'K1 窗开启不应影响 K0 窗',
    );
    expect(globalChanged, 0);
  });
}
