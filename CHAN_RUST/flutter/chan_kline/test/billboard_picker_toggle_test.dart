import 'package:chan_kline/data/crawler_billboard.dart';
import 'package:chan_kline/models/chart_indicator.dart';
import 'package:chan_kline/models/k1_analysis.dart';
import 'package:chan_kline/models/kline_bar.dart';
import 'package:chan_kline/models/level_models.dart';
import 'package:chan_kline/widgets/kline_chart.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

KlineBar _bar(int idx, double close) => KlineBar(
  idx: idx,
  timeMs: DateTime(2025, 9, 3).millisecondsSinceEpoch + idx * 86400000,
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
  void Function(Set<MainChartIndicator>)? onLocalBillboardChanged,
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
    billboardRows: parseBillboardCsv('''
effective_date,trade_date,category,reason,buy_amt,sell_amt,net_amt,chg
2025-09-04,2025-09-03,涨幅偏离,日涨幅偏离值达到7%的前5只证券,188314585.0,133660859.0,54653726.0,10.0457
'''),
    onMainIndicatorsChanged: onMainIndicatorsChanged,
    onLocalBillboardChanged: onLocalBillboardChanged,
    indicatorsEnabled: true,
  );
}

Finder _inChart(Key key, Finder matching) =>
    find.descendant(of: find.byKey(key), matching: matching);

/// 只匹配本窗主图指标面板里的文字（避免 chip 条同名文字）。
Finder _overlayText(Key chartKey, String label) => find.descendant(
  of: find.descendant(
    of: find.byKey(chartKey),
    matching: find.byKey(const ValueKey('main-indicator-picker')),
  ),
  matching: find.textContaining(label),
);

Future<void> _openMainPicker(WidgetTester tester, Key key) async {
  // 主图/副图各一个展开钮：主图钮在前（主图左上）。
  final toggle = _inChart(key, find.byIcon(Icons.expand_more)).first;
  await tester.tap(toggle);
  await tester.pumpAndSettle();
}

Future<void> _expandBillboard(WidgetTester tester, Key key) async {
  final baidu = _overlayText(key, '百度');
  await tester.ensureVisible(baidu);
  await tester.pumpAndSettle();
  await tester.tap(baidu);
  await tester.pumpAndSettle();
  final bb = _overlayText(key, '龙虎榜');
  await tester.ensureVisible(bb);
  await tester.pumpAndSettle();
  await tester.tap(bb);
  await tester.pumpAndSettle();
}

TextDecoration? _itemDecoration(WidgetTester tester, Key key, String label) {
  final text = tester.widget<Text>(_overlayText(key, label));
  final root = text.textSpan! as TextSpan;
  final span = root.children!.first as TextSpan;
  return span.style?.decoration;
}

void main() {
  testWidgets('单图：龙虎榜五项默认全关，展开后点选涨幅偏离能选中（全局集）', (tester) async {
    const key = ValueKey('single');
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
    await _openMainPicker(tester, key);
    await _expandBillboard(tester, key);
    for (final label in ['涨幅偏离', '跌幅偏离', '振幅', '换手率', '其他']) {
      expect(
        _itemDecoration(tester, key, label),
        TextDecoration.lineThrough,
        reason: '$label 默认应关闭',
      );
    }
    await tester.ensureVisible(_overlayText(key, '涨幅偏离'));
    await tester.pumpAndSettle();
    await tester.tap(_overlayText(key, '涨幅偏离'));
    await tester.pumpAndSettle();
    expect(changed, isNotNull);
    expect(changed, contains(const MainChartIndicator.billboardRise(0)));
    expect(changed!.where((e) => e.kind.isBillboard).length, 1);
  });

  testWidgets('分窗：龙虎榜默认全关，K1 窗点选只开本窗，与 K0 窗互不影响', (tester) async {
    const k0Key = ValueKey('level-0');
    const k1Key = ValueKey('level-1');
    var globalChanged = 0;
    Set<MainChartIndicator>? k0Billboard;
    Set<MainChartIndicator>? k1Billboard;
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
                  onLocalBillboardChanged: (v) => k0Billboard = v,
                ),
              ),
              Expanded(
                child: _chart(
                  key: k1Key,
                  displayLevel: 1,
                  onMainIndicatorsChanged: (_) => globalChanged++,
                  onLocalBillboardChanged: (v) => k1Billboard = v,
                ),
              ),
            ],
          ),
        ),
      ),
    );
    await tester.pump();

    // K1 窗展开本层「龙虎榜」母类并点选「涨幅偏离」：本窗选中，不写全局集
    await _openMainPicker(tester, k1Key);
    await _expandBillboard(tester, k1Key);
    expect(_itemDecoration(tester, k1Key, '涨幅偏离'), TextDecoration.lineThrough);
    await tester.ensureVisible(_overlayText(k1Key, '涨幅偏离'));
    await tester.pumpAndSettle();
    await tester.tap(_overlayText(k1Key, '涨幅偏离'));
    await tester.pumpAndSettle();
    expect(
      _itemDecoration(tester, k1Key, '涨幅偏离'),
      TextDecoration.none,
      reason: '点击后本窗该龙虎榜指标应变为已勾选（不再删除线）',
    );
    expect(globalChanged, 0, reason: '分窗本地开关不应回调全局勾选集');
    expect(
      k1Billboard,
      contains(const MainChartIndicator.billboardRise(0)),
      reason: '本窗开关需上报父层汇总顶栏图例',
    );
    expect(k0Billboard, isNull);

    // 再点一次可取消
    await tester.tap(_overlayText(k1Key, '涨幅偏离'));
    await tester.pumpAndSettle();
    expect(_itemDecoration(tester, k1Key, '涨幅偏离'), TextDecoration.lineThrough);
    expect(k1Billboard, isEmpty);

    // 再次开启后，K0 窗同一项仍未勾选（各层级窗独立）
    await tester.tap(_overlayText(k1Key, '涨幅偏离'));
    await tester.pumpAndSettle();
    await _openMainPicker(tester, k0Key);
    await _expandBillboard(tester, k0Key);
    expect(
      _itemDecoration(tester, k0Key, '涨幅偏离'),
      TextDecoration.lineThrough,
      reason: 'K1 窗开启不应影响 K0 窗',
    );
    expect(globalChanged, 0);
  });
}
