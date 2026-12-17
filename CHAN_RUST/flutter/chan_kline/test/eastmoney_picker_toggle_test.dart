import 'package:chan_kline/data/crawler_eastmoney.dart';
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
  void Function(Set<MainChartIndicator>)? onLocalEastmoneyChanged,
  void Function(Set<SubChartIndicator>)? onLocalEastmoneySubChanged,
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
    eastmoneySeries: parseEastmoneySeriesCsv('''
effective_date,source_date,field,value,extra
2026-12-15,2026-12-14,prime_cost,1.49,
2026-12-15,2026-12-14,emc_score,56.6,
'''),
    eastmoneyEvents: parseEastmoneyEventsCsv('''
effective_date,event_date,category,direction,name,price,extra
2026-12-09,2026-12-08,earn_forecast,S,首亏,,
'''),
    onMainIndicatorsChanged: onMainIndicatorsChanged,
    onSubIndicatorsChanged: onSubIndicatorsChanged,
    onLocalEastmoneyChanged: onLocalEastmoneyChanged,
    onLocalEastmoneySubChanged: onLocalEastmoneySubChanged,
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
  await tester.ensureVisible(g.first);
  await tester.pumpAndSettle();
  await tester.tap(g.first);
  await tester.pumpAndSettle();
}

TextDecoration? _itemDecoration(
    WidgetTester tester, Key key, String paneKey, String label) {
  final text = tester.widget<Text>(_overlayText(key, paneKey, label).first);
  final root = text.textSpan! as TextSpan;
  final span = root.children!.first as TextSpan;
  return span.style?.decoration;
}

void main() {
  testWidgets('单图：东财价位/事件默认全关，点选主力成本进全局集', (tester) async {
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
    await _expandGroup(tester, key, 'main-indicator-picker', '东财');
    await _expandGroup(tester, key, 'main-indicator-picker', '价位');
    for (final label in ['主力成本', '研报目标价', '大宗成交价']) {
      await tester.ensureVisible(
          _overlayText(key, 'main-indicator-picker', label).first);
      await tester.pumpAndSettle();
      expect(
        _itemDecoration(tester, key, 'main-indicator-picker', label),
        TextDecoration.lineThrough,
        reason: '$label 默认应关闭',
      );
    }
    await tester.ensureVisible(
        _overlayText(key, 'main-indicator-picker', '主力成本').first);
    await tester.pumpAndSettle();
    await tester.tap(
        _overlayText(key, 'main-indicator-picker', '主力成本').first);
    await tester.pumpAndSettle();
    expect(changed, contains(const MainChartIndicator.eastmoneyPrimeCost(0)));
    expect(
      changed!.where((e) => e.kind.isEastmoneyLocal).length,
      1,
    );
  });

  testWidgets('单图：东财千股千评默认全关，点选综合分进全局集', (tester) async {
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
    await _expandGroup(tester, key, 'sub-indicator-picker', '东财');
    await _expandGroup(tester, key, 'sub-indicator-picker', '千股千评');
    expect(
      _itemDecoration(tester, key, 'sub-indicator-picker', '综合分'),
      TextDecoration.lineThrough,
    );
    await tester.ensureVisible(
        _overlayText(key, 'sub-indicator-picker', '综合分').first);
    await tester.pumpAndSettle();
    await tester.tap(_overlayText(key, 'sub-indicator-picker', '综合分').first);
    await tester.pumpAndSettle();
    expect(changed, contains(const SubChartIndicator.eastmoneyEmcScore(0)));
  });

  testWidgets('分窗：K1 窗点选东财主图/副图只开本窗，与 K0 窗互不影响', (tester) async {
    const k0Key = ValueKey('level-0');
    const k1Key = ValueKey('level-1');
    var globalChanged = 0;
    Set<MainChartIndicator>? k0Main;
    Set<MainChartIndicator>? k1Main;
    Set<SubChartIndicator>? k0Sub;
    Set<SubChartIndicator>? k1Sub;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Row(
            children: [
              Expanded(
                child: _chart(
                  key: k0Key,
                  displayLevel: 0,
                  onMainIndicatorsChanged: (_) => globalChanged++,
                  onSubIndicatorsChanged: (_) => globalChanged++,
                  onLocalEastmoneyChanged: (v) => k0Main = v,
                  onLocalEastmoneySubChanged: (v) => k0Sub = v,
                ),
              ),
              Expanded(
                child: _chart(
                  key: k1Key,
                  displayLevel: 1,
                  onMainIndicatorsChanged: (_) => globalChanged++,
                  onSubIndicatorsChanged: (_) => globalChanged++,
                  onLocalEastmoneyChanged: (v) => k1Main = v,
                  onLocalEastmoneySubChanged: (v) => k1Sub = v,
                ),
              ),
            ],
          ),
        ),
      ),
    );
    await tester.pump();
    // K1 主图开主力成本
    await _openPicker(tester, k1Key, true);
    await _expandGroup(tester, k1Key, 'main-indicator-picker', '东财');
    await _expandGroup(tester, k1Key, 'main-indicator-picker', '价位');
    await tester.ensureVisible(
        _overlayText(k1Key, 'main-indicator-picker', '主力成本').first);
    await tester.pumpAndSettle();
    await tester.tap(
        _overlayText(k1Key, 'main-indicator-picker', '主力成本').first);
    await tester.pumpAndSettle();
    expect(k1Main, contains(const MainChartIndicator.eastmoneyPrimeCost(0)));
    expect(k0Main, isNull);
    expect(globalChanged, 0, reason: '分窗本地开关不应回调全局勾选集');
    await tester.tap(find.byTooltip('关闭').last);
    await tester.pumpAndSettle();
    // K1 副图开综合分
    await _openPicker(tester, k1Key, false);
    await _expandGroup(tester, k1Key, 'sub-indicator-picker', '东财');
    await _expandGroup(tester, k1Key, 'sub-indicator-picker', '千股千评');
    await tester.ensureVisible(
        _overlayText(k1Key, 'sub-indicator-picker', '综合分').first);
    await tester.pumpAndSettle();
    await tester.tap(_overlayText(k1Key, 'sub-indicator-picker', '综合分').first);
    await tester.pumpAndSettle();
    expect(k1Sub, contains(const SubChartIndicator.eastmoneyEmcScore(0)));
    expect(k0Sub, isNull);
    expect(globalChanged, 0);
    await tester.tap(find.byTooltip('关闭').last);
    await tester.pumpAndSettle();
    // K0 窗仍全关
    await _openPicker(tester, k0Key, true);
    await _expandGroup(tester, k0Key, 'main-indicator-picker', '东财');
    await _expandGroup(tester, k0Key, 'main-indicator-picker', '价位');
    await tester.ensureVisible(
        _overlayText(k0Key, 'main-indicator-picker', '主力成本').first);
    await tester.pumpAndSettle();
    expect(
      _itemDecoration(tester, k0Key, 'main-indicator-picker', '主力成本'),
      TextDecoration.lineThrough,
      reason: 'K1 窗开启不应影响 K0 窗',
    );
    expect(globalChanged, 0);
  });

  testWidgets('选择面板：东财母类嵌套子分组，指标项不显示变量读数', (tester) async {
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
    await _expandGroup(tester, key, 'main-indicator-picker', '东财');
    for (final sub in ['价位', '事件']) {
      expect(
        _overlayText(key, 'main-indicator-picker', sub),
        findsWidgets,
        reason: '主图东财母类下应有子分组 $sub',
      );
    }
    await _expandGroup(tester, key, 'main-indicator-picker', '价位');
    expect(
      find.descendant(
        of: find.byKey(const ValueKey('main-indicator-picker')),
        matching: find.textContaining('1.49'),
      ),
      findsNothing,
      reason: '选择面板项后不应显示变量值',
    );
    final item = tester.widget<Text>(
        _overlayText(key, 'main-indicator-picker', '主力成本').first);
    final root = item.textSpan! as TextSpan;
    expect(root.children!.length, 1, reason: '指标项只渲染名称一个片段');
    await tester.tap(find.byTooltip('关闭'));
    await tester.pumpAndSettle();

    await _openPicker(tester, key, false);
    await _expandGroup(tester, key, 'sub-indicator-picker', '东财');
    for (final sub in ['千股千评', '估值', '诊断', '财务', '质押', '一致预期']) {
      expect(
        _overlayText(key, 'sub-indicator-picker', sub),
        findsWidgets,
        reason: '副图东财母类下应有子分组 $sub',
      );
    }
    expect(
      _overlayText(key, 'sub-indicator-picker', '东财千股千评'),
      findsNothing,
      reason: '不再另起并列母类（子分组名不带源前缀）',
    );
    await _expandGroup(tester, key, 'sub-indicator-picker', '千股千评');
    expect(
      find.descendant(
        of: find.byKey(const ValueKey('sub-indicator-picker')),
        matching: find.textContaining('56.6'),
      ),
      findsNothing,
      reason: '副图选择面板项后也不显示变量值',
    );
  });
}
