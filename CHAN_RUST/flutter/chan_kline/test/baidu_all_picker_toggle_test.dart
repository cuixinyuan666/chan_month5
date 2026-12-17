import 'package:chan_kline/data/crawler_baidu.dart';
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
  void Function(Set<MainChartIndicator>)? onMainIndicatorsChanged,
  void Function(Set<SubChartIndicator>)? onSubIndicatorsChanged,
  void Function(Set<MainChartIndicator>)? onLocalBaiduChanged,
  void Function(Set<SubChartIndicator>)? onLocalBaiduSubChanged,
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
    baiduSeries: parseBaiduSeriesCsv("""
effective_date,crawl_date,field,value,extra
2026-12-15,2026-12-14,target_avg,11.46,185
2026-12-15,2026-12-14,score_technology,30,
"""),
    baiduEvents: parseBaiduEventsCsv("""
effective_date,event_date,category,direction,name,close_price
2026-12-09,2026-12-08,oscillator,L,短期KST,1.13
"""),
    onMainIndicatorsChanged: onMainIndicatorsChanged,
    onSubIndicatorsChanged: onSubIndicatorsChanged,
    onLocalBaiduChanged: onLocalBaiduChanged,
    onLocalBaiduSubChanged: onLocalBaiduSubChanged,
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

Future<void> _openPicker(WidgetTester tester, Key key, bool main) async {
  final toggles = _inChart(key, find.byIcon(Icons.expand_more));
  await tester.tap(main ? toggles.first : toggles.last);
  await tester.pumpAndSettle();
}

Future<void> _expandGroup(
    WidgetTester tester, Key key, String paneKey, String group) async {
  final g = _overlayText(key, paneKey, group);
  await tester.ensureVisible(g);
  await tester.pumpAndSettle();
  await tester.tap(g);
  await tester.pumpAndSettle();
}

TextDecoration? _itemDecoration(
    WidgetTester tester, Key key, String paneKey, String label) {
  final text = tester.widget<Text>(_overlayText(key, paneKey, label));
  final root = text.textSpan! as TextSpan;
  final span = root.children!.first as TextSpan;
  return span.style?.decoration;
}

void main() {
  testWidgets('单图：百度目标价/技术事件默认全关，点选目标价均值进全局集', (tester) async {
    const key = ValueKey('single-main');
    Set<MainChartIndicator>? changed;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SizedBox(
            width: 1280,
            height: 800,
            child: _chart(
              key: key,
              onMainIndicatorsChanged: (v) => changed = v,
            ),
          ),
        ),
      ),
    );
    await tester.pump();
    await _openPicker(tester, key, true);
    await _expandGroup(tester, key, 'main-indicator-picker', '百度');
    await _expandGroup(tester, key, 'main-indicator-picker', '目标价');
    for (final label in ['目标价均值', '目标价最高', '目标价最低']) {
      await tester.ensureVisible(
          _overlayText(key, 'main-indicator-picker', label));
      await tester.pumpAndSettle();
      expect(
        _itemDecoration(tester, key, 'main-indicator-picker', label),
        TextDecoration.lineThrough,
        reason: '$label 默认应关闭',
      );
    }
    await tester.ensureVisible(
        _overlayText(key, 'main-indicator-picker', '目标价均值'));
    await tester.pumpAndSettle();
    await tester.tap(_overlayText(key, 'main-indicator-picker', '目标价均值'));
    await tester.pumpAndSettle();
    expect(changed, contains(const MainChartIndicator.baiduTargetAvg(0)));
    expect(
      changed!.where((e) => e.kind.isBaiduTarget || e.kind.isBaiduEvent).length,
      1,
    );
    await _expandGroup(tester, key, 'main-indicator-picker', '技术事件');
    for (final label in ['经典形态', '摆动事件']) {
      await tester.ensureVisible(
          _overlayText(key, 'main-indicator-picker', label));
      await tester.pumpAndSettle();
      expect(
        _itemDecoration(tester, key, 'main-indicator-picker', label),
        TextDecoration.lineThrough,
        reason: '$label 默认应关闭',
      );
    }
  });

  testWidgets('单图：百度评分默认全关，点选技术评分进全局集', (tester) async {
    const key = ValueKey('single-sub');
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
    await _openPicker(tester, key, false);
    await _expandGroup(tester, key, 'sub-indicator-picker', '百度');
    await _expandGroup(tester, key, 'sub-indicator-picker', '评分');
    expect(
      _itemDecoration(tester, key, 'sub-indicator-picker', '技术评分'),
      TextDecoration.lineThrough,
    );
    await tester.ensureVisible(
        _overlayText(key, 'sub-indicator-picker', '技术评分'));
    await tester.pumpAndSettle();
    await tester.tap(_overlayText(key, 'sub-indicator-picker', '技术评分'));
    await tester.pumpAndSettle();
    expect(changed, contains(const SubChartIndicator.baiduScoreTechnology(0)));
  });

  testWidgets('分窗：K1 窗点选百度副图只开本窗，与 K0 窗互不影响', (tester) async {
    const k0Key = ValueKey('level-0');
    const k1Key = ValueKey('level-1');
    var globalChanged = 0;
    Set<SubChartIndicator>? k0BaiduSub;
    Set<SubChartIndicator>? k1BaiduSub;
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
                  onLocalBaiduSubChanged: (v) => k0BaiduSub = v,
                ),
              ),
              Expanded(
                child: _chart(
                  key: k1Key,
                  displayLevel: 1,
                  onSubIndicatorsChanged: (_) => globalChanged++,
                  onLocalBaiduSubChanged: (v) => k1BaiduSub = v,
                ),
              ),
            ],
          ),
        ),
      ),
    );
    await tester.pump();
    await _openPicker(tester, k1Key, false);
    await _expandGroup(tester, k1Key, 'sub-indicator-picker', '百度');
    await _expandGroup(tester, k1Key, 'sub-indicator-picker', '评分');
    expect(
      _itemDecoration(tester, k1Key, 'sub-indicator-picker', '技术评分'),
      TextDecoration.lineThrough,
    );
    await tester.ensureVisible(
        _overlayText(k1Key, 'sub-indicator-picker', '技术评分'));
    await tester.pumpAndSettle();
    await tester.tap(_overlayText(k1Key, 'sub-indicator-picker', '技术评分'));
    await tester.pumpAndSettle();
    expect(
      _itemDecoration(tester, k1Key, 'sub-indicator-picker', '技术评分'),
      TextDecoration.none,
    );
    expect(globalChanged, 0, reason: '分窗本地开关不应回调全局勾选集');
    expect(
      k1BaiduSub,
      contains(const SubChartIndicator.baiduScoreTechnology(0)),
    );
    expect(k0BaiduSub, isNull);
    await _openPicker(tester, k0Key, false);
    await _expandGroup(tester, k0Key, 'sub-indicator-picker', '百度');
    await _expandGroup(tester, k0Key, 'sub-indicator-picker', '评分');
    expect(
      _itemDecoration(tester, k0Key, 'sub-indicator-picker', '技术评分'),
      TextDecoration.lineThrough,
      reason: 'K1 窗开启不应影响 K0 窗',
    );
    expect(globalChanged, 0);
  });

  testWidgets('选择面板：百度母类嵌套子分组，指标项不显示变量读数', (tester) async {
    const key = ValueKey('single-nest');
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
    await _openPicker(tester, key, true);
    await _expandGroup(tester, key, 'main-indicator-picker', '百度');
    for (final sub in ['价位', '目标价', '技术事件', '龙虎榜']) {
      expect(
        _overlayText(key, 'main-indicator-picker', sub),
        findsWidgets,
        reason: '主图百度母类下应有子分组 $sub',
      );
    }
    await _expandGroup(tester, key, 'main-indicator-picker', '目标价');
    expect(
      _overlayText(key, 'main-indicator-picker', '目标价均值'),
      findsOneWidget,
    );
    expect(
      find.descendant(
        of: find.byKey(const ValueKey('main-indicator-picker')),
        matching: find.textContaining('11.46'),
      ),
      findsNothing,
      reason: '选择面板项后不应显示变量值',
    );
    final item = tester.widget<Text>(
        _overlayText(key, 'main-indicator-picker', '目标价均值'));
    final root = item.textSpan! as TextSpan;
    expect(root.children!.length, 1, reason: '指标项只渲染名称一个片段');
    await tester.tap(find.byTooltip('关闭'));
    await tester.pumpAndSettle();

    await _openPicker(tester, key, false);
    await _expandGroup(tester, key, 'sub-indicator-picker', '百度');
    for (final sub in ['评分', '分析', '资金', '情绪', '股东']) {
      expect(
        _overlayText(key, 'sub-indicator-picker', sub),
        findsWidgets,
        reason: '副图百度母类下应有子分组 $sub',
      );
    }
    expect(
      _overlayText(key, 'sub-indicator-picker', '百度评分'),
      findsNothing,
      reason: '不再另起「百度评分」等并列母类',
    );
    await _expandGroup(tester, key, 'sub-indicator-picker', '评分');
    expect(
      _overlayText(key, 'sub-indicator-picker', '技术评分'),
      findsOneWidget,
    );
    expect(
      find.descendant(
        of: find.byKey(const ValueKey('sub-indicator-picker')),
        matching: find.textContaining('30'),
      ),
      findsNothing,
      reason: '副图选择面板项后也不显示变量值',
    );
  });
}
