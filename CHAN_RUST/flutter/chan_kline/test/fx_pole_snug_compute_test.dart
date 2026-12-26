import 'package:flutter_test/flutter_test.dart';

import 'package:chan_kline/compute/fx_extend_line_compute.dart';
import 'package:chan_kline/compute/fx_pole_snug_compute.dart';
import 'package:chan_kline/compute/parent_span_collect.dart';
import 'package:chan_kline/compute/trend_line_compute.dart';
import 'package:chan_kline/models/chart_indicator.dart';
import 'package:chan_kline/models/k0_confirm_signal.dart';
import 'package:chan_kline/models/kline_bar.dart';
import 'package:chan_kline/models/level_models.dart';

KlineBar _bar(int idx, {required double high, required double low}) {
  final mid = (high + low) / 2;
  return KlineBar(
    idx: idx,
    timeMs: idx * 60000,
    timeText: 't$idx',
    open: mid,
    high: high,
    low: low,
    close: mid,
    volume: 1,
    amount: 1,
  );
}

K0ConfirmSignal _k0Conf({
  required int confirmX,
  required String fx,
  required int pole,
}) {
  return K0ConfirmSignal(
    x: confirmX,
    fx: fx,
    value: fx == 'TOP' ? -1 : 1,
    fractalX1: pole,
    fractalX2: pole,
  );
}

LevelConfirm _lvConf({
  required int confirmX,
  required String fx,
  required int pole,
  required double price,
}) {
  return LevelConfirm(
    x: confirmX,
    fx: fx,
    value: fx == 'TOP' ? -1 : 1,
    fractalX1: pole,
    fractalX2: pole,
    fractalHigh: price,
    fractalLow: price,
    poleX: pole,
  );
}

LevelSegmentN _seg({
  required int idx,
  required int dir,
  required int beginPoleX,
  required int endPoleX,
  required double beginVal,
  required double endVal,
  int? endConfirmX,
}) {
  final beginLow = dir > 0 ? beginVal : 0.0;
  final beginHigh = dir < 0 ? beginVal : 0.0;
  final endHigh = dir > 0 ? endVal : 0.0;
  final endLow = dir < 0 ? endVal : 0.0;
  return LevelSegmentN(
    idx: idx,
    dir: dir,
    beginConfirmX: beginPoleX,
    endConfirmX: endConfirmX ?? endPoleX,
    beginPoleX: beginPoleX,
    endPoleX: endPoleX,
    high: dir > 0 ? endVal : beginVal,
    low: dir > 0 ? beginVal : endVal,
    beginFractalHigh: beginHigh,
    beginFractalLow: beginLow,
    endFractalHigh: endHigh,
    endFractalLow: endLow,
  );
}

List<KlineBar> _bars0to10() {
  return [
    for (var i = 0; i <= 10; i++)
      _bar(i, high: 20.0 + i, low: 5.0 + i * 0.5),
  ];
}

void main() {
  group('calcMinDistFitLine', () {
    test('2 点唯一确定斜率', () {
      final line = calcMinDistFitLine(
        const [FitPoint(0, 10), FitPoint(4, 14)],
        dir: 1,
        side: TrendLineSide.inside,
      );
      expect(line, isNotNull);
      expect(line!.slope, closeTo(1.0, 1e-12));
    });

    test('≥3 点距离和最小', () {
      final line = calcMinDistFitLine(
        const [
          FitPoint(0, 10),
          FitPoint(2, 11),
          FitPoint(4, 12),
          FitPoint(6, 13),
        ],
        dir: 1,
        side: TrendLineSide.inside,
      );
      expect(line, isNotNull);
      expect(line!.slope, closeTo(0.5, 1e-12));
    });
  });

  group('collectPolesInParentSpan', () {
    test('只收父段内同型极点', () {
      const parent = ParentSpan(
        beginX: 0,
        endX: 10,
        confirmMax: 10,
        idx: 0,
        dir: 1,
      );
      final poles = [
        const FxPole(x: 2, price: 8, fx: 'BOTTOM', confirmX: 3),
        const FxPole(x: 12, price: 9, fx: 'BOTTOM', confirmX: 13),
        const FxPole(x: 6, price: 10, fx: 'TOP', confirmX: 7),
      ];
      final out = collectPolesInParentSpan(
        poles: poles,
        parent: parent,
        fx: 'BOTTOM',
      );
      expect(out.length, 1);
      expect(out.first.x, 2);
    });
  });

  group('calcBottomSnugGroupsForLevel', () {
    test('父段内 1 个底极点 → 空', () {
      final bars = _bars0to10();
      final levels = [
        LevelBundle(
          level: 1,
          segments: [
            _seg(
              idx: 0,
              dir: 1,
              beginPoleX: 0,
              endPoleX: 10,
              beginVal: 10,
              endVal: 18,
              endConfirmX: 10,
            ),
          ],
        ),
      ];
      final k0 = [
        _k0Conf(confirmX: 3, fx: 'BOTTOM', pole: 2),
      ];
      expect(
        calcBottomSnugGroupsForLevel(
          displayKn: 0,
          bars: bars,
          k0Confirms: k0,
          levels: levels,
        ),
        isEmpty,
      );
    });

    test('上升父段内 ≥2 底极点 → 1 组 bottomSnug 射线', () {
      final bars = [
        for (var i = 0; i <= 10; i++)
          _bar(
            i,
            high: 20.0 + i,
            low: i == 2
                ? 8.0
                : i == 6
                    ? 10.0
                    : 5.0 + i * 0.5,
          ),
      ];
      final levels = [
        LevelBundle(
          level: 1,
          segments: [
            _seg(
              idx: 0,
              dir: 1,
              beginPoleX: 0,
              endPoleX: 10,
              beginVal: 10,
              endVal: 18,
              endConfirmX: 10,
            ),
          ],
        ),
      ];
      final k0 = [
        _k0Conf(confirmX: 3, fx: 'BOTTOM', pole: 2),
        _k0Conf(confirmX: 7, fx: 'BOTTOM', pole: 6),
      ];
      final groups = calcBottomSnugGroupsForLevel(
        displayKn: 0,
        bars: bars,
        k0Confirms: k0,
        levels: levels,
      );
      expect(groups.length, 1);
      expect(groups.first.rays.length, 1);
      final r = groups.first.rays.first;
      expect(r.kind, 'bottomSnug');
      expect(r.slope, closeTo(0.5, 1e-12));
      expect(r.x0, 2);
      expect(r.x1, isNull);

      final px = bottomSnugPriceReadout(groups, atX: 8, focusX: 5);
      expect(px, closeTo(11.0, 1e-9));
    });

    test('下降父段跳过底极贴合', () {
      final bars = _bars0to10();
      final levels = [
        LevelBundle(
          level: 1,
          segments: [
            _seg(
              idx: 0,
              dir: -1,
              beginPoleX: 0,
              endPoleX: 10,
              beginVal: 18,
              endVal: 10,
              endConfirmX: 10,
            ),
          ],
        ),
      ];
      final k0 = [
        _k0Conf(confirmX: 3, fx: 'BOTTOM', pole: 2),
        _k0Conf(confirmX: 7, fx: 'BOTTOM', pole: 6),
      ];
      expect(
        calcBottomSnugGroupsForLevel(
          displayKn: 0,
          bars: bars,
          k0Confirms: k0,
          levels: levels,
        ),
        isEmpty,
      );
    });

    test('两个父段 → 两组独立', () {
      final bars = [
        for (var i = 0; i <= 20; i++)
          _bar(
            i,
            high: 30.0 + i,
            low: i == 2
                ? 8.0
                : i == 6
                    ? 10.0
                    : i == 10
                        ? 12.0
                        : i == 14
                            ? 14.0
                            : 5.0 + i * 0.3,
          ),
      ];
      final levels = [
        LevelBundle(
          level: 1,
          segments: [
            _seg(
              idx: 0,
              dir: 1,
              beginPoleX: 0,
              endPoleX: 8,
              beginVal: 10,
              endVal: 14,
              endConfirmX: 8,
            ),
            _seg(
              idx: 1,
              dir: 1,
              beginPoleX: 8,
              endPoleX: 18,
              beginVal: 14,
              endVal: 20,
              endConfirmX: 18,
            ),
          ],
        ),
      ];
      final k0 = [
        _k0Conf(confirmX: 3, fx: 'BOTTOM', pole: 2),
        _k0Conf(confirmX: 7, fx: 'BOTTOM', pole: 6),
        _k0Conf(confirmX: 11, fx: 'BOTTOM', pole: 10),
        _k0Conf(confirmX: 15, fx: 'BOTTOM', pole: 14),
      ];
      final groups = calcBottomSnugGroupsForLevel(
        displayKn: 0,
        bars: bars,
        k0Confirms: k0,
        levels: levels,
      );
      expect(groups.length, 2);
    });

    test('asOf 截断父段', () {
      final bars = _bars0to10();
      final levels = [
        LevelBundle(
          level: 1,
          segments: [
            _seg(
              idx: 0,
              dir: 1,
              beginPoleX: 0,
              endPoleX: 10,
              beginVal: 10,
              endVal: 18,
              endConfirmX: 10,
            ),
          ],
        ),
      ];
      final k0 = [
        _k0Conf(confirmX: 3, fx: 'BOTTOM', pole: 2),
        _k0Conf(confirmX: 7, fx: 'BOTTOM', pole: 6),
      ];
      expect(
        calcBottomSnugGroupsForLevel(
          displayKn: 0,
          bars: bars,
          k0Confirms: k0,
          levels: levels,
          asOf: 5,
        ),
        isEmpty,
      );
      expect(
        calcBottomSnugGroupsForLevel(
          displayKn: 0,
          bars: bars,
          k0Confirms: k0,
          levels: levels,
          asOf: 10,
        ),
        isNotEmpty,
      );
    });
  });

  group('calcTopSnugGroupsForLevel', () {
    test('下降父段内 ≥2 顶极点 → topSnug', () {
      final bars = [
        for (var i = 0; i <= 10; i++)
          _bar(
            i,
            high: i == 2
                ? 18.0
                : i == 6
                    ? 16.0
                    : 20.0 + i,
            low: 5.0 + i * 0.5,
          ),
      ];
      final levels = [
        LevelBundle(
          level: 1,
          confirms: [
            _lvConf(confirmX: 3, fx: 'TOP', pole: 2, price: 18),
            _lvConf(confirmX: 7, fx: 'TOP', pole: 6, price: 16),
          ],
          segments: [],
        ),
        LevelBundle(
          level: 2,
          segments: [
            _seg(
              idx: 0,
              dir: -1,
              beginPoleX: 0,
              endPoleX: 10,
              beginVal: 20,
              endVal: 12,
              endConfirmX: 10,
            ),
          ],
        ),
      ];
      final groups = calcTopSnugGroupsForLevel(
        displayKn: 1,
        bars: bars,
        levels: levels,
      );
      expect(groups.length, 1);
      expect(groups.first.rays.first.kind, 'topSnug');
      expect(groups.first.rays.first.slope, closeTo(-0.5, 1e-12));

      final px = topSnugPriceReadout(groups, atX: 8, focusX: 5);
      expect(px, closeTo(15.0, 1e-9));
    });
  });

  group('calcSnugTrajectorySeries', () {
    test('底极贴合：逐柱与 bottomSnugPriceReadout 完全同源，切段换 groupId', () {
      final bars = [
        for (var i = 0; i <= 20; i++)
          _bar(
            i,
            high: 30.0 + i,
            low: i == 2
                ? 8.0
                : i == 6
                    ? 10.0
                    : i == 10
                        ? 12.0
                        : i == 14
                            ? 14.0
                            : 5.0 + i * 0.3,
          ),
      ];
      final levels = [
        LevelBundle(
          level: 1,
          segments: [
            _seg(
              idx: 0,
              dir: 1,
              beginPoleX: 0,
              endPoleX: 8,
              beginVal: 10,
              endVal: 14,
              endConfirmX: 8,
            ),
            _seg(
              idx: 1,
              dir: 1,
              beginPoleX: 8,
              endPoleX: 18,
              beginVal: 14,
              endVal: 20,
              endConfirmX: 18,
            ),
          ],
        ),
      ];
      final k0 = [
        _k0Conf(confirmX: 3, fx: 'BOTTOM', pole: 2),
        _k0Conf(confirmX: 7, fx: 'BOTTOM', pole: 6),
        _k0Conf(confirmX: 11, fx: 'BOTTOM', pole: 10),
        _k0Conf(confirmX: 15, fx: 'BOTTOM', pole: 14),
      ];

      final traj = calcBottomSnugTrajectorySeries(
        displayKn: 0,
        bars: bars,
        k0Confirms: k0,
        levels: levels,
      );
      expect(traj.length, bars.length);

      // 逐柱对拍：每根柱必须与按 asOf=b.idx 现算的 readout 一致
      for (var i = 0; i < bars.length; i++) {
        final x = bars[i].idx;
        final groups = calcBottomSnugGroupsForLevel(
          displayKn: 0,
          bars: bars,
          k0Confirms: k0,
          levels: levels,
          asOf: x,
        );
        final want = bottomSnugPriceReadout(groups, atX: x, focusX: x);
        if (want == null) {
          expect(traj[i], isNull, reason: 'bar $x 尚无贴合组，应为 null');
        } else {
          expect(traj[i], isNotNull, reason: 'bar $x 应有轨迹值');
          expect(traj[i]!.price, closeTo(want, 1e-12), reason: 'bar $x 价位不一致');
        }
      }

      // 两段父段各占一个 groupId：出现过的轨迹点 groupId 必须落在 {0,1}
      final groupIds =
          traj.where((e) => e != null).map((e) => e!.groupId).toSet();
      expect(groupIds, isNotEmpty);
      expect(groupIds.every((g) => g == 0 || g == 1), isTrue);

      // 主图绘图入口（slot）与轨迹同源：价一致、span == 该柱轨迹 groupId
      for (var i = 0; i < bars.length; i++) {
        final x = bars[i].idx;
        final slot = bottomSnugSlot(
          calcBottomSnugGroupsForLevel(
            displayKn: 0,
            bars: bars,
            k0Confirms: k0,
            levels: levels,
            asOf: x,
          ),
          atX: x,
          focusX: x,
        );
        final sample = traj[i];
        if (sample == null) {
          expect(slot.price, isNull, reason: 'bar $x 轨迹空，slot 价也必须空');
          expect(slot.span, -1, reason: 'bar $x 轨迹空，slot span 必须为 -1');
        } else {
          expect(slot.price, isNotNull, reason: 'bar $x 有轨迹值，slot 必须出价');
          expect(slot.price!, closeTo(sample.price, 1e-12), reason: 'bar $x 价不一致');
          expect(slot.span, sample.groupId, reason: 'bar $x span 与 groupId 不一致');
        }
      }

      // asOf 截断：右侧必须为 null
      final trajAsOf = calcBottomSnugTrajectorySeries(
        displayKn: 0,
        bars: bars,
        k0Confirms: k0,
        levels: levels,
        asOf: 8,
      );
      expect(trajAsOf[8], isNotNull);
      expect(trajAsOf[9], isNull);
      expect(trajAsOf[20], isNull);
    });

    test('同父段内逐个确认 → 版本化：同版直线、历史不回填、换版断开', () {
      // 上升活跃父段 [0,20]；底极点 x=2/6/10，分别 confirm 于 3/7/11。
      final bars = [
        for (var i = 0; i <= 20; i++)
          _bar(
            i,
            high: 30.0 + i,
            low: i == 2
                ? 8.0
                : i == 6
                    ? 10.0
                    : i == 10
                        ? 14.0
                        : 5.0 + i * 0.3,
          ),
      ];
      final levels = [
        LevelBundle(
          level: 1,
          segments: const [],
          activeUnit: const LevelUnitBar(idx: 0, dir: 1, x1: 0, x2: 20),
        ),
      ];
      final k0 = [
        _k0Conf(confirmX: 3, fx: 'BOTTOM', pole: 2),
        _k0Conf(confirmX: 7, fx: 'BOTTOM', pole: 6),
        _k0Conf(confirmX: 11, fx: 'BOTTOM', pole: 10),
      ];

      final groups = calcBottomSnugGroupsForLevel(
        displayKn: 0,
        bars: bars,
        k0Confirms: k0,
        levels: levels,
      );
      expect(groups.length, 2, reason: '2 点版 + 3 点版两个版本');
      expect(groups[0].confirmMax, 7, reason: '第 1 版在第 2 个底极点确认时可用');
      expect(groups[1].confirmMax, 11, reason: '第 2 版在第 3 个底极点确认时可用');

      final trajAll = calcBottomSnugTrajectorySeries(
        displayKn: 0,
        bars: bars,
        k0Confirms: k0,
        levels: levels,
      );
      // 同版本内必须是同一条直线：x=7..10 相邻差分相等。
      for (var x = 8; x <= 9; x++) {
        final dPrev = trajAll[x]!.price - trajAll[x - 1]!.price;
        final dNow = trajAll[x + 1]!.price - trajAll[x]!.price;
        expect(
          dNow,
          closeTo(dPrev, 1e-12),
          reason: 'x=$x 同版本内价格不是直线（斜率变了）',
        );
      }
      // 历史不回填：第 3 个极点确认前（asOf=10）与全量下 x=7..10 完全一致。
      final trajAsOf10 = calcBottomSnugTrajectorySeries(
        displayKn: 0,
        bars: bars,
        k0Confirms: k0,
        levels: levels,
        asOf: 10,
      );
      for (var x = 7; x <= 10; x++) {
        expect(trajAsOf10[x], isNotNull, reason: 'x=$x 当时应已有贴合线');
        expect(
          trajAsOf10[x]!.price,
          closeTo(trajAll[x]!.price, 1e-12),
          reason: 'x=$x 历史被后来确认的极点回填了',
        );
      }
      // 换版断开：x=10 与 x=11 必须落在不同 groupId，且斜率发生变化。
      expect(
        trajAll[10]!.groupId,
        isNot(trajAll[11]!.groupId),
        reason: '第 3 个极点确认后应换到新版本',
      );
      final dOld = trajAll[8]!.price - trajAll[7]!.price;
      final dNew = trajAll[12]!.price - trajAll[11]!.price;
      expect(
        dNew,
        isNot(closeTo(dOld, 1e-9)),
        reason: '新版本斜率应与旧版本不同（否则测不出换版）',
      );
    });

    test('顶极贴合：逐柱与 topSnugPriceReadout 完全同源', () {
      final bars = [
        for (var i = 0; i <= 10; i++)
          _bar(
            i,
            high: i == 2
                ? 18.0
                : i == 6
                    ? 16.0
                    : 20.0 + i,
            low: 5.0 + i * 0.5,
          ),
      ];
      final levels = [
        LevelBundle(
          level: 1,
          confirms: [
            _lvConf(confirmX: 3, fx: 'TOP', pole: 2, price: 18),
            _lvConf(confirmX: 7, fx: 'TOP', pole: 6, price: 16),
          ],
          segments: [],
        ),
        LevelBundle(
          level: 2,
          segments: [
            _seg(
              idx: 0,
              dir: -1,
              beginPoleX: 0,
              endPoleX: 10,
              beginVal: 20,
              endVal: 12,
              endConfirmX: 10,
            ),
          ],
        ),
      ];

      final traj = calcTopSnugTrajectorySeries(
        displayKn: 1,
        bars: bars,
        levels: levels,
      );
      expect(traj.length, bars.length);

      for (var i = 0; i < bars.length; i++) {
        final x = bars[i].idx;
        final groups = calcTopSnugGroupsForLevel(
          displayKn: 1,
          bars: bars,
          levels: levels,
          asOf: x,
        );
        final want = topSnugPriceReadout(groups, atX: x, focusX: x);
        if (want == null) {
          expect(traj[i], isNull, reason: 'bar $x 尚无贴合组，应为 null');
        } else {
          expect(traj[i], isNotNull, reason: 'bar $x 应有轨迹值');
          expect(traj[i]!.price, closeTo(want, 1e-12), reason: 'bar $x 价位不一致');
        }
      }
    });
  });

  group('selectFxExtendGroups', () {
    test('无焦点=最新组', () {
      final groups = [
        FxExtendGroup(
          poleMinX: 0,
          poleMaxX: 8,
          confirmMax: 8,
          rays: const [
            FxExtendRay(x0: 6, y0: 10, slope: 0.5, kind: 'bottomSnug'),
          ],
        ),
        FxExtendGroup(
          poleMinX: 8,
          poleMaxX: 18,
          confirmMax: 18,
          rays: const [
            FxExtendRay(x0: 14, y0: 14, slope: 0.5, kind: 'bottomSnug'),
          ],
        ),
      ];
      final sel = selectFxExtendGroups(groups);
      expect(sel.first.confirmMax, 18);
    });
  });

  group('catalog', () {
    test('maxKn≥2 时含 K0/K1 底顶极贴合', () {
      final cat = buildMainIndicatorCatalog(3);
      expect(
        cat.any((e) =>
            e.kind == MainIndicatorKind.fxBottomSnug &&
            e.kn == 0 &&
            e.label == 'K0底极贴合线'),
        isTrue,
      );
      expect(
        cat.any((e) =>
            e.kind == MainIndicatorKind.fxTopSnug &&
            e.kn == 1 &&
            e.label == 'K1顶极贴合线'),
        isTrue,
      );
    });

    test('maxKn<2 仅 K0 占位', () {
      final cat = buildMainIndicatorCatalog(1);
      expect(cat.where((e) => e.kind == MainIndicatorKind.fxBottomSnug).length,
          1);
      expect(cat.where((e) => e.kind == MainIndicatorKind.fxTopSnug).length, 1);
    });
  });
}
