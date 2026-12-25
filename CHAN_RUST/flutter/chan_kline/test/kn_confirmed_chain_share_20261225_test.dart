import 'package:chan_kline/compute/display_track_compute.dart';
import 'package:chan_kline/models/k1_bar.dart';
import 'package:flutter_test/flutter_test.dart';

/// 相邻已确认 K 线共享同侧极值（2026-12-25 用户硬规则）：
/// 首框 idx=0 无影线包络 / 边界零跨度极点被吸收后，相邻两单元会同向；
/// 展示轨把后一根的开盘贴到前一根同侧极值，保持收盘不变且下一根继续共享。
K1Bar _u(
  int idx,
  int dir,
  int x1,
  int x2,
  double o,
  double h,
  double l,
  double c,
  int cx,
) => K1Bar(
  idx: idx,
  dir: dir,
  x1: x1,
  x2: x2,
  open: o,
  high: h,
  low: l,
  close: c,
  confirmX: cx,
);

void main() {
  test('000735 日线 K2 idx0→idx1 同向：idx1 低端贴 idx0.low 并继续与 idx2 共享', () {
    final units = [
      _u(0, 1, 0, 17, 10.28, 13.75, 10.28, 13.75, 18),
      _u(1, 1, 17, 21, 10.41, 12.46, 10.41, 12.46, 28),
      _u(2, -1, 21, 32, 12.46, 12.46, 11.00, 11.00, 38),
    ];
    final out = repairConfirmedChainLinkSharing(units, 7066);
    expect(out[0].high, closeTo(13.75, 1e-9));
    expect(out[0].low, closeTo(10.28, 1e-9));
    expect(out[1].open, closeTo(10.28, 1e-9));
    expect(out[1].high, closeTo(12.46, 1e-9));
    expect(out[1].low, closeTo(10.28, 1e-9));
    expect(out[1].close, closeTo(12.46, 1e-9));
    expect(out[1].dir, 1);
    // 相邻同侧极值共享：idx0/idx1 共享 low；idx1/idx2 共享 high。
    expect(out[0].low, closeTo(out[1].low, 1e-9));
    expect(out[1].high, closeTo(out[2].high, 1e-9));
  });

  test('600157 日线 K2 idx208→idx209 同向：idx209 低端贴 idx208.low', () {
    final units = [
      _u(207, -1, 2994, 3010, 16.06, 16.06, 13.35, 13.35, 3016),
      _u(208, 1, 3010, 3016, 13.35, 15.15, 13.35, 15.15, 3018),
      _u(209, 1, 3016, 3040, 13.29, 16.55, 13.29, 16.55, 3048),
      _u(210, -1, 3040, 3045, 16.55, 16.55, 15.15, 15.15, 3052),
    ];
    final out = repairConfirmedChainLinkSharing(units, 6378);
    expect(out[2].low, closeTo(out[1].low, 1e-9));
    expect(out[2].open, closeTo(13.35, 1e-9));
    expect(out[2].high, closeTo(16.55, 1e-9));
    expect(out[2].close, closeTo(16.55, 1e-9));
    expect(out[2].dir, 1);
    expect(out[2].high, closeTo(out[3].high, 1e-9));
  });

  test('向下同向：后一根高端贴前一根 high，共享 high', () {
    final units = [
      _u(0, -1, 0, 5, 15.15, 15.15, 13.35, 13.35, 6),
      _u(1, -1, 5, 9, 16.55, 16.55, 13.00, 13.00, 10),
    ];
    final out = repairConfirmedChainLinkSharing(units, 20);
    expect(out[1].open, closeTo(15.15, 1e-9));
    expect(out[1].high, closeTo(15.15, 1e-9));
    expect(out[1].low, closeTo(13.00, 1e-9));
    expect(out[1].close, closeTo(13.00, 1e-9));
    expect(out[1].dir, -1);
    expect(out[0].high, closeTo(out[1].high, 1e-9));
  });

  test('sh603535 日线 K5 动态尾段：方向以实际开收为准，向下贴 a.high', () {
    // 动态尾段 dir 字段尚未同步（dir=1），但实际收 4.87 < 开 14.43 是下行；
    // 若按 dir 判断会贴 low 导致仍是跨侧共享。
    final units = [
      _u(0, 1, 0, 286, 17.55, 40.17, 17.55, 40.17, 446),
      _u(1, -1, 286, 603, 40.17, 40.17, 14.43, 14.43, 1177),
      _u(2, 1, 603, 2277, 14.43, 55.55, 4.53, 4.87, 2277),
    ];
    final out = repairConfirmedChainLinkSharing(units, 2277);
    expect(out[2].open, closeTo(40.17, 1e-9));
    expect(out[2].high, closeTo(40.17, 1e-9));
    expect(out[2].low, closeTo(4.87, 1e-9));
    expect(out[2].close, closeTo(4.87, 1e-9));
    expect(out[2].dir, -1);
    expect(out[1].high, closeTo(out[2].high, 1e-9));
  });

  test('sz300085 日线 K2 idx186→idx187：close 高于 a.high 时贴 a.low 并顺延下游共享', () {
    final units = [
      _u(185, 1, 2560, 2569, 12.87, 13.98, 12.87, 13.98, 2579),
      _u(186, -1, 2569, 2581, 13.98, 13.98, 13.10, 13.10, 2585),
      _u(187, -1, 2581, 2593, 15.50, 15.50, 14.42, 14.42, 2595),
      _u(188, 1, 2593, 2594, 14.42, 15.99, 14.42, 15.99, 2603),
      _u(189, -1, 2594, 2602, 15.99, 15.99, 14.16, 14.16, 2611),
    ];
    final out = repairConfirmedChainLinkSharing(units, 3812);
    // idx187 close 14.42 > idx186.high 13.98 → 只能 open=idx186.low 13.10。
    expect(out[2].open, closeTo(13.10, 1e-9));
    expect(out[2].high, closeTo(14.42, 1e-9));
    expect(out[2].low, closeTo(13.10, 1e-9));
    expect(out[2].close, closeTo(14.42, 1e-9));
    expect(out[2].dir, 1);
    // 下游 idx188 贴 idx187.low 13.10，idx189 贴 idx188.high 15.99。
    expect(out[3].open, closeTo(13.10, 1e-9));
    expect(out[3].high, closeTo(15.99, 1e-9));
    expect(out[3].low, closeTo(13.10, 1e-9));
    expect(out[4].open, closeTo(15.99, 1e-9));
    expect(out[4].high, closeTo(15.99, 1e-9));
    expect(out[4].low, closeTo(14.16, 1e-9));
    for (var i = 1; i < out.length; i++) {
      final shared = (out[i - 1].high - out[i].high).abs() <= 1e-9 ||
          (out[i - 1].low - out[i].low).abs() <= 1e-9;
      expect(shared, isTrue, reason: 'idx${i - 1}→idx$i');
    }
  });

  test('未确认单元不参与、已满足共享则原样返回、重复调用幂等', () {
    final ok = [
      _u(0, 1, 0, 5, 10, 12, 10, 12, 6),
      _u(1, -1, 5, 9, 12, 12, 11, 11, 10),
    ];
    expect(identical(repairConfirmedChainLinkSharing(ok, 20), ok), isTrue);

    final future = [
      _u(0, 1, 0, 5, 10, 12, 10, 12, 6),
      _u(1, 1, 5, 9, 11, 13, 11, 13, 15),
    ];
    final kept = repairConfirmedChainLinkSharing(future, 10);
    expect(identical(kept, future), isTrue);

    final once = repairConfirmedChainLinkSharing([
      _u(0, 1, 0, 17, 10.28, 13.75, 10.28, 13.75, 18),
      _u(1, 1, 17, 21, 10.41, 12.46, 10.41, 12.46, 28),
    ], 7066);
    final twice = repairConfirmedChainLinkSharing(once, 7066);
    expect(identical(twice, once), isTrue);
  });
}
