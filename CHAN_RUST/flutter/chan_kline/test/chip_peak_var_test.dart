import 'package:chan_kline/backtest/catalog_lookup.dart';
import 'package:chan_kline/backtest/chip_peak_store.dart';
import 'package:chan_kline/backtest/signal_data_catalog.dart';
import 'package:chan_kline/backtest/trade_operand.dart';
import 'package:chan_kline/compute/profile_peak_classify.dart';
import 'package:chan_kline/models/chip_config.dart';
import 'package:chan_kline/models/kline_bar.dart';
import 'package:chan_kline/models/peak_rank_config.dart';
import 'package:flutter_test/flutter_test.dart';

KlineBar _bar(int idx, double close) {
  return KlineBar(
    idx: idx,
    timeMs: idx * 60000,
    timeText: 't$idx',
    open: close,
    high: close + 1,
    low: close - 1,
    close: close,
    volume: 1,
    amount: 1,
  );
}

void main() {
  test('K0筹码峰/笔数峰已登记；可与收盘比；K1仍只盘点', () {
    expect(lookupTradeVariable('SUB.K0.CHIP.PEAK.M1')!.expressionReady, isTrue);
    expect(lookupTradeVariable('SUB.K0.TICK.PEAK.P1')!.expressionReady, isTrue);
    expect(lookupTradeVariable('SUB.K0.CHIP.PEAK')!.clockFamily,
        lookupTradeVariable('RAW.K0.CLOSE')!.clockFamily);
    expect(lookupTradeVariable('SUB.K1.CHIP.PEAK')!.expressionReady, isFalse);
    expect(
      compileBinaryOp(
        leftId: 'RAW.K0.LOW',
        rightId: 'SUB.K0.TICK.PEAK.M1',
        op: TradeBinaryOp.gt,
      ),
      isA<TradeExprOk>(),
    );
  });

  test('框内 IN1 离收盘更近；没有对应编号就是空', () {
    const rows = [
      ProfilePeakRow(nameSuffix: '-1', price: 9, b: 0, s: 0, g: 0),
      ProfilePeakRow(nameSuffix: 'IN1', price: 10.2, b: 0, s: 0, g: 0),
      ProfilePeakRow(nameSuffix: 'IN2', price: 11.8, b: 0, s: 0, g: 0),
      ProfilePeakRow(nameSuffix: '+1', price: 13, b: 0, s: 0, g: 0),
    ];
    expect(pickProfilePeakPrice(rows: rows, suffix: '-1', close: 11), 9);
    expect(pickProfilePeakPrice(rows: rows, suffix: '', close: 11),
        closeTo(10.2, 1e-12));
    expect(pickProfilePeakPrice(rows: rows, suffix: 'IN2', close: 11),
        closeTo(11.8, 1e-12));
    expect(pickProfilePeakPrice(rows: rows, suffix: '+2', close: 11), isNull);
  });

  test('EXISTS 衍生为 1/0；DIST 为收盘减峰价', () {
    const rows = [
      ProfilePeakRow(nameSuffix: '-1', price: 9, b: 2, s: 1, g: 0),
    ];
    expect(
      peakScalarAt(rows: rows, suffix: '-1', field: 'EXISTS', close: 10),
      1,
    );
    expect(
      peakScalarAt(rows: rows, suffix: '-1', field: 'DIST', close: 10),
      1,
    );
    expect(
      peakScalarAt(rows: rows, suffix: '-1', field: 'BS', close: 10),
      2,
    );
    expect(
      peakScalarAt(rows: rows, suffix: 'P1', field: 'EXISTS', close: 10),
      0,
    );
    expect(lookupTradeVariable('SUB.K0.CHIP.PEAK.M1.EXISTS')!.expressionReady,
        isTrue);
  });

  test('冻结后不沿用、不回写', () {
    final store = ChipPeakFreezeStore();
    final scheme = PeakRankConfig.defaults.schemeId;
    store.ingestClassified(
      asOf: 4,
      kind: 'chip',
      rows: const [
        ProfilePeakRow(nameSuffix: '-1', price: 9.5, b: 0, s: 0, g: 0),
      ],
      close: 10,
      scheme: scheme,
    );
    store.ingestClassified(
      asOf: 5,
      kind: 'chip',
      rows: const [],
      close: 10,
      scheme: scheme,
    );
    final bars = [_bar(4, 10), _bar(5, 10)];
    final at4 = lookupTradeNumeric(
      variableId: 'SUB.K0.CHIP.PEAK.M1',
      asOf: 4,
      bars: bars,
      chipPeaks: store,
    );
    final at5 = lookupTradeNumeric(
      variableId: 'SUB.K0.CHIP.PEAK.M1',
      asOf: 5,
      bars: bars,
      chipPeaks: store,
    );
    expect(at4.value, closeTo(9.5, 1e-12));
    expect(at5.isUnavailable, isTrue);
    store.ingestClassified(
      asOf: 4,
      kind: 'chip',
      rows: const [
        ProfilePeakRow(nameSuffix: '-1', price: 1, b: 0, s: 0, g: 0),
      ],
      close: 10,
      scheme: scheme,
    );
    final at4again = lookupTradeNumeric(
      variableId: 'SUB.K0.CHIP.PEAK.M1',
      asOf: 4,
      bars: bars,
      chipPeaks: store,
    );
    expect(at4again.value, closeTo(9.5, 1e-12));
  });

  test('三方案合批与分批 fromX 补齐结果和逐方案 ingestThrough 一致', () {
    final bars = <KlineBar>[
      for (var i = 0; i < 24; i++)
        KlineBar(
          idx: i,
          timeMs: i * 60000,
          timeText: 't$i',
          open: 10 + i * 0.1,
          high: 10.6 + i * 0.1,
          low: 9.4 + i * 0.1,
          close: 10.2 + i * 0.1,
          volume: 100 + i * 7,
          amount: 1000 + i * 50,
          metrics: const {'tick_count': 4, 'buy_tick_count': 2},
        ),
    ];
    const cfg = ChipConfig(enabled: true, bucketStep: 0.5);
    final ranks = [
      cfg.peakRankSpatialConfig,
      cfg.peakRankVolumeConfig,
      cfg.peakRankPureConfig,
    ];
    final oneByOne = ChipPeakFreezeStore();
    for (final rank in ranks) {
      oneByOne.ingestThrough(
        asOf: bars.length - 1,
        bars: bars,
        bucketStep: cfg.bucketStep,
        rank: rank,
        decayEnabled: cfg.decayEnabled,
        decayK: cfg.decayK,
      );
    }
    final batched = ChipPeakFreezeStore();
    for (var start = 0; start < bars.length; start += 5) {
      final end = start + 4 < bars.length ? start + 4 : bars.length - 1;
      batched.ingestSchemesThrough(
        asOf: end,
        bars: bars,
        bucketStep: cfg.bucketStep,
        ranks: ranks,
        decayEnabled: cfg.decayEnabled,
        decayK: cfg.decayK,
        fromX: start,
      );
    }
    expect(batched.ingestedBarCount, bars.length);
    expect(
      batched.stepFreezeParityDigest(),
      oneByOne.stepFreezeParityDigest(),
    );
  });
}
