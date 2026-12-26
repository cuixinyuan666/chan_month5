import 'package:chan_kline/data/crawler_tv.dart';
import 'package:chan_kline/models/chart_indicator.dart';
import 'package:chan_kline/models/k1_analysis.dart';
import 'package:chan_kline/models/kline_bar.dart';
import 'package:chan_kline/models/level_models.dart';
import 'package:chan_kline/widgets/kline_chart.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

KlineBar _bar(int idx, double close) => KlineBar(
      idx: idx,
      timeMs: DateTime(2026, 12, 8).millisecondsSinceEpoch + idx * 86400000,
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
  void Function(Set<SubChartIndicator>)? onLocalTvSubChanged,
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
    tvRows: parseTvRatingCsv('''
effective_date,snapshot_date,recommend,ma,osc,rec_15m,rec_1h,rec_4h,rec_1w,rec_1m
2026-12-16,2026-12-15,-0.47,-0.93,0.0,-0.45,-0.60,-0.47,-0.49,-0.51
'''),
    onSubIndicatorsChanged: onSubIndicatorsChanged,
    onLocalTvSubChanged: onLocalTvSubChanged,
    indicatorsEnabled: true,
  );
}

Finder _inChart(Key key, Finder matching) =>
    find.descendant(of: find.byKey(key), matching: matching);

Finder _overlayText(Key chartKey, String paneKey, String label) =>
    find.descendant(
      of: find.descendant(
        of: find.byKey(chartKey),
        matching: find.byKey(ValueKey(paneKey)),
      ),
      matching: find.textContaining(label),
    );

Future<void> _openSubPicker(WidgetTester tester, Key key) async {
  final toggles = _inChart(key, find.byIcon(Icons.expand_more));
  await tester.tap(toggles.last);
  await tester.pumpAndSettle();
}

Future<void> _expandGroup(WidgetTester tester, Key key, String group) async {
  final g = _overlayText(key, 'sub-indicator-picker', group);
  await tester.ensureVisible(g.first);
  await tester.pumpAndSettle();
  await tester.tap(g.first);
  await tester.pumpAndSettle();
}

TextDecoration? _itemDecoration(
    WidgetTester tester, Key key, String label) {
  final text =
      tester.widget<Text>(_overlayText(key, 'sub-indicator-picker', label).first);
  final root = text.textSpan! as TextSpan;
  final span = root.children!.first as TextSpan;
  return span.style?.decoration;
}

void main() {
  testWidgets('单图：TV评级默认全关，点选综合评级进全局集', (tester) async {
    const key = ValueKey('single-tv');
    Set<SubChartIndicator>? changed;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SizedBox(
            width: 1280,
            height: 800,
            child: _chart(
              key: key,
              onSubIndicatorsChanged: (v) => changed = v,
            ),
          ),
        ),
      ),
    );
    await tester.pump();
    await _openSubPicker(tester, key);
    await _expandGroup(tester, key, 'TV评级');
    for (final label in ['TV综合评级', 'TV均线评级', 'TV振荡器评级']) {
      await tester.ensureVisible(
          _overlayText(key, 'sub-indicator-picker', label).first);
      await tester.pumpAndSettle();
      expect(
        _itemDecoration(tester, key, label),
        TextDecoration.lineThrough,
        reason: '$label 默认应关闭',
      );
    }
    // 多周期子分组嵌套在母类下
    expect(_overlayText(key, 'sub-indicator-picker', '多周期'), findsWidgets);
    await tester.ensureVisible(
        _overlayText(key, 'sub-indicator-picker', 'TV综合评级').first);
    await tester.pumpAndSettle();
    await tester.tap(
        _overlayText(key, 'sub-indicator-picker', 'TV综合评级').first);
    await tester.pumpAndSettle();
    expect(changed, contains(const SubChartIndicator.tvRecommend(0)));
    expect(changed!.where((e) => e.kind.isTvSub).length, 1);
  });

  testWidgets('分窗：K1 窗点选 TV 综合只开本窗，与 K0 窗互不影响', (tester) async {
    const k0Key = ValueKey('level-0');
    const k1Key = ValueKey('level-1');
    var globalChanged = 0;
    Set<SubChartIndicator>? k0Tv;
    Set<SubChartIndicator>? k1Tv;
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
                  onLocalTvSubChanged: (v) => k0Tv = v,
                ),
              ),
              Expanded(
                child: _chart(
                  key: k1Key,
                  displayLevel: 1,
                  onSubIndicatorsChanged: (_) => globalChanged++,
                  onLocalTvSubChanged: (v) => k1Tv = v,
                ),
              ),
            ],
          ),
        ),
      ),
    );
    await tester.pump();
    await _openSubPicker(tester, k1Key);
    await _expandGroup(tester, k1Key, 'TV评级');
    await tester.ensureVisible(
        _overlayText(k1Key, 'sub-indicator-picker', 'TV综合评级').first);
    await tester.pumpAndSettle();
    await tester.tap(
        _overlayText(k1Key, 'sub-indicator-picker', 'TV综合评级').first);
    await tester.pumpAndSettle();
    expect(k1Tv, contains(const SubChartIndicator.tvRecommend(0)));
    expect(k0Tv, isNull);
    expect(globalChanged, 0, reason: '分窗本地开关不应回调全局勾选集');
    await tester.tap(find.byTooltip('关闭').last);
    await tester.pumpAndSettle();
    // K0 窗仍全关（每窗入口都在、互不影响）
    await _openSubPicker(tester, k0Key);
    await _expandGroup(tester, k0Key, 'TV评级');
    await tester.ensureVisible(
        _overlayText(k0Key, 'sub-indicator-picker', 'TV综合评级').first);
    await tester.pumpAndSettle();
    expect(
      _itemDecoration(tester, k0Key, 'TV综合评级'),
      TextDecoration.lineThrough,
      reason: 'K1 窗开启不应影响 K0 窗',
    );
    expect(globalChanged, 0);
  });

  testWidgets('选择面板：TV评级母类嵌套多周期，指标项不显示变量读数', (tester) async {
    const key = ValueKey('single-tv-nest');
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SizedBox(
            width: 1280,
            height: 800,
            child: _chart(key: key),
          ),
        ),
      ),
    );
    await tester.pump();
    await _openSubPicker(tester, key);
    await _expandGroup(tester, key, 'TV评级');
    await _expandGroup(tester, key, '多周期');
    for (final label in ['TV15分钟综合', 'TV周线综合', 'TV月线综合']) {
      expect(
        _overlayText(key, 'sub-indicator-picker', label),
        findsWidgets,
        reason: '多周期子分组下应有 $label',
      );
    }
    expect(
      find.descendant(
        of: find.byKey(const ValueKey('sub-indicator-picker')),
        matching: find.textContaining('-0.47'),
      ),
      findsNothing,
      reason: '选择面板项后不应显示变量值（数值在 chip/十字）',
    );
    final item = tester.widget<Text>(
        _overlayText(key, 'sub-indicator-picker', 'TV综合评级').first);
    final root = item.textSpan! as TextSpan;
    expect(root.children!.length, 1, reason: '指标项只渲染名称一个片段');
  });
}
