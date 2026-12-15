import 'package:chan_kline/backtest/catalog_lookup.dart';
import 'package:chan_kline/backtest/signal_data_catalog.dart';
import 'package:chan_kline/compute/chenhao_chip_compute.dart';
import 'package:chan_kline/ml/ml_feature_label.dart';
import 'package:chan_kline/models/kline_bar.dart';
import 'package:flutter_test/flutter_test.dart';

KlineBar _bar(
  int idx,
  double close, {
  double? open,
  double? high,
  double? low,
  double volume = 100,
  double? amount,
}) {
  final h = high ?? close;
  final l = low ?? close;
  return KlineBar(
    idx: idx,
    timeMs: DateTime(2024, 1, 2, 9, 30).millisecondsSinceEpoch + idx * 60000,
    timeText: 't$idx',
    open: open ?? close,
    high: h,
    low: l,
    close: close,
    volume: volume,
    amount: amount ?? close * volume,
  );
}

void main() {
  setUp(ChenhaoSeriesCache.clear);

  test('获利盘和套牢盘加起来是 1', () {
    final series = computeChenhaoSeries([
      _bar(0, 10, high: 10.2, low: 9.8),
      _bar(1, 12, high: 12.2, low: 11.8),
    ]);
    final snap = series.atIdx(1)!;
    expect(snap.winner, isNotNull);
    expect(snap.trapped, isNotNull);
    expect(snap.winner! + snap.trapped!, closeTo(1, 1e-9));
    expect(snap.winner!, greaterThan(0.5));
  });

  test('无穷成本均线按换手替身递推，不用后面的 K', () {
    final first = computeChenhaoSeries([
      _bar(0, 10),
      _bar(1, 20),
    ]);
    final longer = computeChenhaoSeries([
      _bar(0, 10),
      _bar(1, 20),
      _bar(2, 40),
    ]);
    expect(first.atIdx(0)!.cycInf, closeTo(10, 1e-9));
    expect(first.atIdx(1)!.cycInf, closeTo(15, 1e-9));
    expect(longer.atIdx(1)!.cycInf, closeTo(15, 1e-9));
    expect(longer.atIdx(1)!.cysInf, closeTo((20 - 15) / 15, 1e-9));
  });

  test('负下标全历史底座参与陈浩筹码，未来根不改历史快照', () {
    final base = [
      _bar(-2, 10, volume: 1000),
      _bar(-1, 10, volume: 1000),
    ];
    final range = [
      _bar(0, 20, volume: 10),
      _bar(1, 30, volume: 10),
    ];
    final rangeOnly = computeChenhaoSeries(range);
    final withBase = computeChenhaoSeries([...base, ...range]);
    expect(withBase.atIdx(0), isNotNull);
    expect(
      withBase.atIdx(0)!.cycInf!,
      lessThan(rangeOnly.atIdx(0)!.cycInf!),
    );

    // 缓存也吃负下标；后面再推未来根，不能回头改 idx=0 的快照。
    final cached = ChenhaoSeriesCache.of([
      ...base,
      ...range,
      _bar(2, 100, volume: 1),
    ]);
    expect(
      cached.atIdx(0)!.cycInf,
      closeTo(withBase.atIdx(0)!.cycInf!, 1e-9),
    );
  });

  test('价抬上去且量很安静时，90比3 为 1', () {
    final series = computeChenhaoSeries([
      _bar(0, 10, high: 10.2, low: 9.8, volume: 1000),
      _bar(1, 12, high: 12.2, low: 11.8, volume: 10),
    ]);
    final snap = series.atIdx(1)!;
    expect(snap.winner!, greaterThan(0.9));
    expect(snap.ninety3, 1);
  });

  test('回测能读到 K0 成本均线，读不到 K1', () {
    expect(lookupTradeVariable('MAIN.K0.CYC.5')!.expressionReady, isTrue);
    expect(lookupTradeVariable('SUB.K0.WINNER')!.displayName, 'K0获利盘');
    expect(lookupTradeVariable('SUB.K0.MYP')!.description, contains('近似'));
    expect(lookupTradeVariable('SUB.K1.WINNER'), isNull);
    final bars = [_bar(0, 10), _bar(1, 12)];
    final v = lookupTradeNumeric(
      variableId: 'MAIN.K0.CYC.5',
      asOf: 0,
      bars: bars,
    );
    expect(v.isAvailable, isTrue);
    expect(v.value, closeTo(10, 1e-9));
  });

  test('机器学习中文名能对上筹码字段', () {
    expect(MlFeatureLabel.toChinese('sub.chip_winner'), '获利盘');
    expect(MlFeatureLabel.toChinese('sub.cyc_inf'), '成本均线无穷');
    expect(MlFeatureLabel.toChinese('sub.chip_ninety3'), '90比3');
  });

  test('博弈K线四价落在 0～1，且低≤开/收≤高', () {
    final series = computeChenhaoSeries([
      _bar(0, 10, high: 10.3, low: 9.8, volume: 1000),
      _bar(1, 11, open: 10.1, high: 11.4, low: 10.0, volume: 800),
      _bar(2, 11.6, open: 11.1, high: 11.9, low: 10.9, volume: 600),
    ]);
    for (final i in [1, 2]) {
      final s = series.atIdx(i)!;
      expect(s.cyqkOpen, isNotNull);
      expect(s.cyqkHigh, isNotNull);
      expect(s.cyqkLow, isNotNull);
      expect(s.cyqkClose, isNotNull);
      expect(s.cyqkLow!, lessThanOrEqualTo(s.cyqkOpen!));
      expect(s.cyqkOpen!, lessThanOrEqualTo(s.cyqkHigh!));
      expect(s.cyqkLow!, lessThanOrEqualTo(s.cyqkClose!));
      expect(s.cyqkClose!, lessThanOrEqualTo(s.cyqkHigh!));
      for (final v in [s.cyqkOpen!, s.cyqkHigh!, s.cyqkLow!, s.cyqkClose!]) {
        expect(v, inInclusiveRange(0, 1));
      }
    }
  });

  test('锁定因子落在 0～100，放量那根低于缩量那根', () {    final quiet = computeChenhaoSeries([
      _bar(0, 10, volume: 100),
      _bar(1, 10.2, volume: 100),
      _bar(2, 10.1, volume: 100),
      _bar(3, 10.3, volume: 10),
    ]);
    final loud = computeChenhaoSeries([
      _bar(0, 10, volume: 100),
      _bar(1, 10.2, volume: 100),
      _bar(2, 10.1, volume: 100),
      _bar(3, 10.3, volume: 900),
    ]);
    final q = quiet.atIdx(3)!.lockFactor;
    final l = loud.atIdx(3)!.lockFactor;
    expect(q, isNotNull);
    expect(l, isNotNull);
    expect(q!, inInclusiveRange(0, 100));
    expect(l!, inInclusiveRange(0, 100));
    expect(q, greaterThan(l));
  });

  test('筹码按三角分布铺，峰值落在均价，不是平均分布', () {
    // 一根 K：低 1.00 高 1.40，额/量 = 1.20 当均价，收盘 1.10。
    // 三角分布下 1.10 以下的比例 = 0.1² / (0.4 × 0.2) = 0.125；平均分布会是 0.25。
    final series = computeChenhaoSeries([
      _bar(0, 1.10, open: 1.10, high: 1.40, low: 1.00, volume: 1000, amount: 1200),
    ]);
    final snap = series.atIdx(0)!;
    expect(snap.winner, isNotNull);
    expect(snap.winner!, closeTo(0.125, 0.02));
    expect(snap.winner!, lessThan(0.20));
  });

  test('最低成本、最高成本取有筹码区间的边缘价', () {
    // 同上：全区间 1.00～1.40 都有筹码 → 成本带宽 = (1.40 - 1.00) / 1.00 = 0.40。
    // 若仍按档中点取上下缘，会各窄半档，带宽小于 0.40。
    final series = computeChenhaoSeries([
      _bar(0, 1.20, open: 1.20, high: 1.40, low: 1.00, volume: 1000, amount: 1200),
    ]);
    final snap = series.atIdx(0)!;
    expect(snap.cbw, isNotNull);
    expect(snap.cbw!, closeTo(0.40, 0.02));
  });

  test('博弈K线长是博弈K线坐标里的收-开，单位百分点', () {
    final series = computeChenhaoSeries([
      _bar(0, 10, high: 10.3, low: 9.8, volume: 1000),
      _bar(1, 11, open: 10.1, high: 11.4, low: 10.0, volume: 800),
    ]);
    final s = series.atIdx(1)!;
    expect(s.cyqkLen, isNotNull);
    expect(s.cyqkLen!, closeTo((s.cyqkClose! - s.cyqkOpen!) * 100, 1e-9));
    expect(s.cyqkLen!, inInclusiveRange(-100, 100));
  });

  test('下移法从近一年最高价下移 25% 读筹码，不是靠下 30% 分位', () {
    // 一根 K：低 1.0 高 2.0，均价 1.5 是三角峰，收盘 1.9。
    // 近一年最高 2.0 ×0.75 = 1.5，1.5 以下筹码应约一半；旧口径（低 + 0.30 跨度 = 1.3）会明显更小。
    final series = computeChenhaoSeries([
      _bar(0, 1.9, open: 1.5, high: 2.0, low: 1.0, volume: 1000, amount: 1500),
    ]);
    final snap = series.atIdx(0)!;
    expect(snap.shiftDown, isNotNull);
    expect(snap.shiftDown!, closeTo(0.5, 0.03));
  });

  test('横盘法读箱底以下的筹码，不是箱体区间里的筹码', () {
    final tight = <KlineBar>[
      for (var i = 0; i < 40; i++)
        _bar(i, 10.15, open: 10.1, high: 10.3, low: 10.0, volume: 1000),
    ];
    final wide = <KlineBar>[
      for (var i = 0; i < 39; i++)
        _bar(i, 10.15, open: 10.1, high: 10.3, low: 10.0, volume: 1000),
      _bar(39, 12, open: 11.8, high: 12.0, low: 11.7, volume: 1000),
    ];
    final tightSnap = computeChenhaoSeries(tight).atIdx(39)!;
    final wideSnap = computeChenhaoSeries(wide).atIdx(39)!;
    expect(tightSnap.sideways, isNotNull);
    // 箱底就是全区间最低 10.0，箱底以下几乎没有筹码；若还取「区间内筹码」会接近 1。
    expect(tightSnap.sideways!, lessThan(0.05));
    // 振幅 16% 不算横盘。
    expect(wideSnap.sideways, 0);
  });

  test('浮筹率随换手抬升：放量那根高于一直安静时', () {
    final calm = <KlineBar>[
      for (var i = 0; i < 20; i++) _bar(i, 10, volume: 1000),
    ];
    final loud = <KlineBar>[
      for (var i = 0; i < 19; i++) _bar(i, 10, volume: 1000),
      _bar(19, 10, volume: 20000),
    ];
    final calmSnap = computeChenhaoSeries(calm).atIdx(19)!;
    final loudSnap = computeChenhaoSeries(loud).atIdx(19)!;
    expect(calmSnap.cyf13, isNotNull);
    expect(loudSnap.cyf13, isNotNull);
    expect(calmSnap.cyf13!, inInclusiveRange(0, 100));
    expect(loudSnap.cyf13!, inInclusiveRange(0, 100));
    expect(loudSnap.cyf13!, greaterThan(calmSnap.cyf13!));
  });
}
