import 'package:chan_kline/models/chart_indicator.dart';
import 'package:chan_kline/models/k1_analysis.dart';
import 'package:chan_kline/models/kline_bar.dart';
import 'package:chan_kline/widgets/kline_chart.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

KlineBar _bar(int idx, double close) {
  return KlineBar(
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
}

/// 14 个老筹码项 + 筹码分布直方图 + 浮筹率 + 博弈K线本体 + 锁定因子，全部勾上。
Set<SubChartIndicator> _allChenhaoSubs() {
  return {
    const SubChartIndicator.chipDist(0),
    const SubChartIndicator.chipHistogram(0),
    const SubChartIndicator.cyf(0),
    const SubChartIndicator.winner(0),
    const SubChartIndicator.trapped(0),
    const SubChartIndicator.cys(0),
    const SubChartIndicator.cyqk(0),
    const SubChartIndicator.cyqkBar(0),
    const SubChartIndicator.lockFactor(0),
    const SubChartIndicator.asr(0),
    const SubChartIndicator.ckdp(0),
    const SubChartIndicator.ckdw(0),
    const SubChartIndicator.cbw(0),
    const SubChartIndicator.rpy(0),
    const SubChartIndicator.myp(0),
    const SubChartIndicator.shiftDown(0),
    const SubChartIndicator.sideways(0),
    const SubChartIndicator.ninetyThree(0),
  };
}

void main() {
  testWidgets('18 个筹码副图项同勾时各自成面板，不抛异常', (tester) async {
    final bars = [for (var i = 0; i < 40; i++) _bar(i, 10 + (i % 7) * 0.3)];
    await tester.pumpWidget(
      MaterialApp(
        home: SizedBox(
          width: 1280,
          height: 800,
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
            mainIndicators: const <MainChartIndicator>{},
            subIndicators: _allChenhaoSubs(),
          ),
        ),
      ),
    );
    await tester.pump();
    expect(tester.takeException(), isNull);
  });

  testWidgets('只勾一项筹码时也正常绘制', (tester) async {
    final bars = [for (var i = 0; i < 20; i++) _bar(i, 10)];
    await tester.pumpWidget(
      MaterialApp(
        home: SizedBox(
          width: 1280,
          height: 800,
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
            mainIndicators: const <MainChartIndicator>{},
            subIndicators: {const SubChartIndicator.cyqk(0)},
          ),
        ),
      ),
    );
    await tester.pump();
    expect(tester.takeException(), isNull);
  });
}

