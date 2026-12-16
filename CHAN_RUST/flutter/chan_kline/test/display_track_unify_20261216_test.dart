import 'package:flutter_test/flutter_test.dart';

import 'package:chan_kline/compute/adjacent_ratio_compute.dart';
import 'package:chan_kline/compute/chart_view_compute.dart';
import 'package:chan_kline/compute/display_track_compute.dart';
import 'package:chan_kline/compute/line_slope_compute.dart';
import 'package:chan_kline/compute/math_classic_compute.dart';
import 'package:chan_kline/compute/step_rhythm_compute.dart';
import 'package:chan_kline/models/bar_crosshair_feature.dart';
import 'package:chan_kline/models/k1_bar.dart';
import 'package:chan_kline/models/kline_bar.dart';
import 'package:chan_kline/models/kline_combine_frame.dart';
import 'package:chan_kline/models/level_models.dart';
import 'package:chan_kline/step_freeze/step_freeze_session_state.dart';

KlineBar _bar(int idx, double high, double low) => KlineBar(
      idx: idx,
      timeMs: idx,
      timeText: 't$idx',
      open: low,
      high: high,
      low: low,
      close: high,
      volume: 1,
      amount: 1,
    );

KlineCombineFrame _frame({
  required int x1,
  required int x2,
  required double high,
  required double low,
  required String fx,
}) =>
    KlineCombineFrame(
      x1: x1,
      x2: x2,
      t1: 't$x1',
      t2: 't$x2',
      high: high,
      low: low,
      fx: fx,
      count: x2 - x1 + 1,
    );

K1Bar _unit({
  required int idx,
  required int x1,
  required int x2,
  required int dir,
  required double high,
  required double low,
}) =>
    K1Bar(
      idx: idx,
      dir: dir,
      x1: x1,
      x2: x2,
      open: dir > 0 ? low : high,
      high: high,
      low: low,
      close: dir > 0 ? high : low,
      confirmX: x2,
    );

void main() {
  group('display_track_unify', () {
    test('buildRatioChildren 透传 displayFrames + poleUnits（端点取承载单元）', () {
      final bars = [
        for (var i = 0; i <= 6; i++) _bar(i, 10.0 - i, 5.0 + i * 0.1),
      ];
      // K0 原始 K 的框内极值故意与承载单元端点不同，证明取的是单元口径。
      final frames = [
        _frame(x1: 0, x2: 2, high: 8.0, low: 5.0, fx: 'BOTTOM'),
        _frame(x1: 2, x2: 4, high: 10.0, low: 6.0, fx: 'TOP'),
      ];
      final units = [
        _unit(idx: 0, x1: 0, x2: 2, dir: 1, high: 8.0, low: 5.0),
        _unit(idx: 1, x1: 2, x2: 4, dir: -1, high: 10.0, low: 6.0),
      ];
      final levels = [LevelBundle(level: 0, segments: const [])];
      final children = buildRatioChildren(
        levels: levels,
        displayKn: 0,
        bars: bars,
        barFeatures: const <BarCrosshairFeature>[],
        displayX: 6,
        displayFrames: frames,
        poleUnits: units,
      );
      expect(children, isNotEmpty);
      final head = children.first;
      // 底分型框 low=5 由升单元 idx=0 的 x1=0 承载；顶分型框 high=10 由降单元 idx=1 的 x1=2 承载。
      expect(head.beginX, 0);
      expect(head.beginVal, 5.0);
      expect(head.endConfirmX, 2);
      expect(head.endVal, 10.0);
      // 斜率/节奏同入口：传入同一套框和单元时，斜率与子线首段一致。
      final slope = calcLineSlopeForStep(
        levels: levels,
        displayKn: 0,
        displayX: 6,
        bars: bars,
        displayFrames: frames,
        poleUnits: units,
      );
      expect(slope, isNotNull);
      final last = children.last;
      expect(slope!.dir, last.dir > 0 ? 'up' : 'down');
      expect(
        slope.slope,
        closeTo((last.endVal - last.beginVal) / (last.endConfirmX - last.beginX),
            1e-9),
      );
    });

    test('lastLevelLineSpanAtAsOf 与回归通道共用 displayFrames + poleUnits', () {
      final bars = [
        for (var i = 0; i <= 6; i++) _bar(i, 10.0 + i * 0.5, 5.0 + i * 0.5),
      ];
      final frames = [
        _frame(x1: 0, x2: 2, high: 8.0, low: 5.0, fx: 'BOTTOM'),
        _frame(x1: 2, x2: 4, high: 10.0, low: 6.0, fx: 'TOP'),
        _frame(x1: 4, x2: 6, high: 9.0, low: 6.5, fx: 'UNKNOWN'),
      ];
      final units = [
        _unit(idx: 0, x1: 0, x2: 2, dir: 1, high: 8.0, low: 5.0),
        _unit(idx: 1, x1: 2, x2: 4, dir: -1, high: 10.0, low: 6.0),
        _unit(idx: 2, x1: 4, x2: 6, dir: 1, high: 9.0, low: 6.5),
      ];
      final levels = [LevelBundle(level: 1, segments: const [])];
      final span = lastLevelLineSpanAtAsOf(
        bars: bars,
        levels: levels,
        barFeatures: const <BarCrosshairFeature>[],
        level: 1,
        asOf: 6,
        displayFrames: frames,
        poleUnits: units,
      );
      expect(span, isNotNull);
      expect(span!.x1, 0);
      expect(span.x2, 2);
      // 回归通道接同一套 displayFrames/poleUnits：能产出有限通道值。
      final reg = computeRegressionChannelForLevel(
        displayKn: 0,
        bars: bars,
        levels: levels,
        barFeatures: const <BarCrosshairFeature>[],
        k: 2.0,
        asOf: 6,
        displayFrames: frames,
        poleUnits: units,
      );
      expect(reg.basisX1, isNotNull);
      expect(reg.mid.where((v) => v != null), isNotEmpty);
    });

    test('冻结缓存版本不一致时整仓失效重算', () {
      final state = StepFreezeSessionState();
      state.adjacentRatioHistoryByKn[0] = [];
      state.lineSlopeHistoryByKn[0] = [];
      state.stepRhythmHistoryByKn[0] = [];
      state.stepRhythmStateByKn[0] = StepRhythmState();
      state.ratioRhythmCacheVersion = 0;
      state.ensureRatioRhythmCacheVersion();
      expect(state.adjacentRatioHistoryByKn, isEmpty);
      expect(state.lineSlopeHistoryByKn, isEmpty);
      expect(state.stepRhythmHistoryByKn, isEmpty);
      expect(state.stepRhythmStateByKn, isEmpty);
      expect(
        state.ratioRhythmCacheVersion,
        StepFreezeSessionState.currentRatioRhythmCacheVersion,
      );
      state.adjacentRatioHistoryByKn[0] = [];
      state.ensureRatioRhythmCacheVersion();
      expect(state.adjacentRatioHistoryByKn, isNotEmpty);
    });

    test('DisplayTrackComputer 同一步多层结果稳定（缓存同源）', () {
      final bars = [
        for (var i = 0; i <= 6; i++) _bar(i, 10.0 - i * 0.5, 5.0 + i * 0.5),
      ];
      final track = DisplayTrackComputer(
        bars: bars,
        levels: const [],
        barFeatures: const [],
        combineFrames: [
          _frame(x1: 0, x2: 6, high: 10.0, low: 5.0, fx: 'UNKNOWN'),
        ],
        k1CombineFrames: const [],
        segAsOf: 6,
      );
      final a = track.displayFrames(0);
      final b = track.displayFrames(0);
      expect(identical(a, b), isTrue);
      expect(a, isNotEmpty);
    });
  });
}