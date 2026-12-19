import 'package:chan_kline/widgets/kline_chip.dart';
import 'package:chan_kline/compute/chip_profile_compute.dart';
import 'package:chan_kline/models/kline_bar.dart';
import 'package:flutter_test/flutter_test.dart';

KlineBar _bar(int idx, double price, double vol, double turnover) {
  return KlineBar(
    idx: idx,
    timeMs: idx * 86400000,
    timeText: '2024/01/0${idx + 1} 15:00',
    open: price,
    high: price,
    low: price,
    close: price,
    volume: 100,
    amount: 0,
    metrics: {
      'turnover_rate': turnover,
      'chip_tick_bins': {
        'p': [price],
        's': [vol],
        'b': [0.0],
        'w': [0.0],
      },
    },
  );
}

double _sAt(ChipProfileData p, double price) {
  final i = p.prices.indexWhere((e) => (e - price).abs() < 1e-9);
  return i < 0 ? 0.0 : p.s[i];
}

void main() {
  final bars = [
    _bar(0, 10.0, 100.0, 0.0),
    _bar(1, 20.0, 100.0, 0.5),
  ];

  test('关闭衰减：历史筹码全量累加', () {
    final p = ChipProfileCompute.compute(
      bars: bars,
      cutoffX: 1,
      bucketStep: 1,
      decayEnabled: false,
    );
    expect(_sAt(p, 10), closeTo(100.0, 1e-9));
    expect(_sAt(p, 20), closeTo(100.0, 1e-9));
  });

  test('开启衰减：先按换手率衰减旧筹码再叠加当根', () {
    final p = ChipProfileCompute.compute(
      bars: bars,
      cutoffX: 1,
      bucketStep: 1,
      decayEnabled: true,
      decayK: 1.0,
    );
    expect(_sAt(p, 10), closeTo(50.0, 1e-9));
    expect(_sAt(p, 20), closeTo(100.0, 1e-9));
  });

  test('衰减系数 k=2：衰减幅度加倍', () {
    final p = ChipProfileCompute.compute(
      bars: bars,
      cutoffX: 1,
      bucketStep: 1,
      decayEnabled: true,
      decayK: 2.0,
    );
    expect(_sAt(p, 10), closeTo(0.1, 1e-9));
    expect(_sAt(p, 20), closeTo(100.0, 1e-9));
  });

  test('衰减缓存键隔离：同数据不同配置不串结果', () {
    final off = ChipProfileCompute.compute(
      bars: bars,
      cutoffX: 1,
      bucketStep: 1,
      decayEnabled: false,
    );
    final on = ChipProfileCompute.compute(
      bars: bars,
      cutoffX: 1,
      bucketStep: 1,
      decayEnabled: true,
    );
    final off2 = ChipProfileCompute.compute(
      bars: bars,
      cutoffX: 1,
      bucketStep: 1,
      decayEnabled: false,
    );
    expect(_sAt(off, 10), 100.0);
    expect(_sAt(on, 10), 50.0);
    expect(_sAt(off2, 10), 100.0);
  });
}
