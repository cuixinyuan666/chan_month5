import 'package:chan_kline/compute/chart_view_compute.dart';
import 'package:chan_kline/models/kline_bar.dart';
import 'package:chan_kline/models/kline_combine_frame.dart';
import 'package:flutter_test/flutter_test.dart';

/// 2026-12-21 回归：标准首分型下 K1 末根动态 K 的时间跨度与价位必须跟随步进。
///
/// 背景（000009 日线原生直拉，K0 idx≈7..12）：
/// - 引擎已把 K1 给出 2 根单元（首单元 0..5 已冻结 + 尾单元 5..asOf 进行中）；
/// - K0 首框 `0..5 TOP` 是标准首分型（`beforeFirstStandardFx=false`），右侧是一串
///   独立未盖章小框（`6..6`、`7..8`、`9..9`…），不是「首分型前二元素章 + 右组」；
/// - 旧实现把 2 根单元也套统一取轨，右端取 `parentFrames[1].x2`（恒为 6），尾端被钉死。
///
/// 全层同构口径：
/// 1) 标准首分型 + 引擎 ≥2 根 → 不套统一取轨（走引擎单元）；
/// 2) 统一取轨的 `buildPreFirstSecondBar` 动态右组仍要盖到 `asOf`，价位按整段重算；
/// 3) 首框只有 1 根的分支末根右端同样跟到 `asOf`。
void main() {
  KlineBar bar(int idx, double o, double h, double l, double c) => KlineBar(
        idx: idx,
        timeMs: idx,
        timeText: 't$idx',
        open: o,
        high: h,
        low: l,
        close: c,
        volume: 1,
        amount: 1,
      );

  KlineCombineFrame frame(
    int x1,
    int x2, {
    String fx = 'UNKNOWN',
    double high = 10,
    double low = 9,
    int count = 1,
    bool beforeFirstStandardFx = false,
  }) =>
      KlineCombineFrame(
        x1: x1,
        x2: x2,
        t1: 't$x1',
        t2: 't$x2',
        high: high,
        low: low,
        fx: fx,
        count: count,
        beforeFirstStandardFx: beforeFirstStandardFx,
      );

  // 000009 日线前 14 根真实数据（a_Data/.kline_cache/000009）。
  final bars000009 = <KlineBar>[
    bar(0, 4.3, 5.0, 4.3, 4.3),
    bar(1, 4.6, 4.8, 4.5, 4.6),
    bar(2, 4.7, 4.8, 4.55, 4.7),
    bar(3, 4.8, 4.8, 4.6, 4.8),
    bar(4, 4.8, 4.8, 4.6, 4.8),
    bar(5, 4.7, 4.7, 4.6, 4.65),
    bar(6, 4.6, 4.7, 4.3, 4.35),
    bar(7, 4.4, 4.45, 4.2, 4.35),
    bar(8, 4.35, 4.35, 4.25, 4.25),
    bar(9, 4.3, 4.3, 3.9, 4.0),
    bar(10, 3.9, 3.9, 3.6, 3.75),
    bar(11, 3.75, 3.75, 3.4, 3.5),
    bar(12, 3.6, 3.6, 3.2, 3.3),
    bar(13, 3.3, 3.35, 3.2, 3.3),
  ];

  // K0 展示轨：0..5 TOP 标准首分型，右侧一串独立未盖章小框（第二框右端恒为 6）。
  final k0Frames = <KlineCombineFrame>[
    frame(0, 5, fx: 'TOP', high: 5.0, low: 4.6, count: 6),
    frame(6, 6, high: 4.7, low: 4.3),
    frame(7, 8, high: 4.45, low: 4.2, count: 2),
    frame(9, 9, high: 4.3, low: 3.9),
    frame(10, 10, high: 3.9, low: 3.6),
    frame(11, 11, high: 3.75, low: 3.4),
    frame(12, 13, high: 3.35, low: 3.2, count: 2),
  ];

  test('闸门：标准首分型 + 引擎 2 根不套统一取轨；首分型前二元素章仍套', () {
    expect(
      preFirstUnifiedAllowed(
        engineUnitCount: 2,
        headBeforeFirstStandardFx: false,
      ),
      isFalse,
      reason: '标准首分型下 2 根 = 首单元 + 进行中尾单元，必须走引擎单元',
    );
    expect(
      preFirstUnifiedAllowed(
        engineUnitCount: 2,
        headBeforeFirstStandardFx: true,
      ),
      isTrue,
      reason: '首分型前二元素章（002269 K3 场景）仍保留统一取轨口径',
    );
    expect(
      preFirstUnifiedAllowed(
        engineUnitCount: 1,
        headBeforeFirstStandardFx: false,
      ),
      isTrue,
    );
    expect(
      preFirstUnifiedAllowed(
        engineUnitCount: 3,
        headBeforeFirstStandardFx: true,
      ),
      isFalse,
    );
  });

  test('动态右组右端跟到 asOf，价位按首框右侧整段重算（不钉死在第二框）', () {
    for (final asOf in [8, 11, 13]) {
      final b = buildPreFirstSecondBar(
        bars: bars000009,
        parentFrames: k0Frames,
        asOf: asOf,
      );
      expect(b, isNotNull, reason: 'asOf=$asOf');
      expect(b!.x1, 5);
      expect(b.x2, asOf, reason: '右端必须跟到当前步进位置 asOf=$asOf');
      expect(b.confirmX, asOf + 1);
      expect(b.high, closeTo(5.0, 1e-9));
      final expectedLow = asOf >= 13
          ? 3.2
          : asOf >= 11
              ? 3.4
              : asOf >= 8
                  ? 4.2
                  : 4.3;
      expect(b.low, closeTo(expectedLow, 1e-9), reason: 'asOf=$asOf 低价随整段更新');
    }
  });

  test('统一取轨（首分型前口径）第二根同口径：x2=asOf、价位跟随', () {
    final out = buildPreFirstUnifiedUnits(
      bars: bars000009,
      parentFrames: k0Frames,
      asOf: 13,
    );
    expect(out.length, 2);
    expect(out[0].x1, 0);
    expect(out[0].x2, 5);
    expect(out[1].x1, 5);
    expect(out[1].x2, 13);
    expect(out[1].low, closeTo(3.2, 1e-9));
    expect(out[1].confirmX, 14);
  });

  test('首框只有 1 根的分支：末根动态 K 右端跟到 asOf，不取极值那根', () {
    final singleFrames = <KlineCombineFrame>[
      frame(0, 0, fx: 'TOP', high: 5.0, low: 4.3, count: 1),
      frame(1, 13, high: 4.8, low: 3.2, count: 13),
    ];
    final out = buildPreFirstDynamicK1Bars(
      bars: bars000009,
      parentFrames: singleFrames,
      asOf: 13,
    );
    expect(out.length, 1);
    expect(out.first.x1, 0);
    expect(out.first.x2, 13, reason: '极值在 12，但末根进行中 K 右端必须到 asOf=13');
    expect(out.first.low, closeTo(3.2, 1e-9));
    // 首根 idx=0 无影线包络口径（2026-12-25）：单根首框开口射线收盘取反向极值 3.2，不取最新收盘 3.3。
    expect(out.first.close, closeTo(3.2, 1e-9));
  });
}