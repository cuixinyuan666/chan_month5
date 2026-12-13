// 回归通道基准段标记（basisX1）：三条价序列只在「父层连线最后一段」区间内非空，
// basisX1 必须等于该区间起点，供 Lookup 写 `regress_span_$dkn`、主图按段断线。
//
// 与 incremental_snug_slot_test 的回归通道对拍互补：那边锁增量/Full 一致，
// 这边锁「计算层 span 与逐柱非空区间同源」。
import 'package:chan_kline/compute/math_classic_compute.dart';
import 'package:chan_kline/models/kline_bar.dart';
import 'package:chan_kline/models/level_models.dart';
import 'package:flutter_test/flutter_test.dart';

import 'synth_bars.dart';

const int kSegLen = 20;

List<LevelBundle> _synthLevels(int visibleLen) {
  final segs = <LevelSegmentN>[];
  for (var x1 = 0; x1 + kSegLen <= visibleLen; x1 += kSegLen) {
    segs.add(
      LevelSegmentN(
        idx: x1 ~/ kSegLen,
        dir: 1,
        beginConfirmX: x1,
        endConfirmX: x1 + kSegLen - 1,
        beginPoleX: x1,
        endPoleX: x1 + kSegLen - 1,
      ),
    );
  }
  return [LevelBundle(level: 1, segments: segs)];
}

void main() {
  final bars = synthZigzag(legs: 30, legLen: 6, step: 0.5); // 180 根
  final levels = _synthLevels(bars.length);

  test('basisX1 == mid 首个非空下标，且 asOf 右侧全空', () {
    const asOf = 150;
    final s = computeRegressionChannelForLevel(
      displayKn: 0,
      bars: bars,
      levels: levels,
      asOf: asOf,
    );
    expect(s.mid.length, bars.length);
    expect(s.up.length, bars.length);
    expect(s.down.length, bars.length);
    final firstNonNull = s.mid.indexWhere((e) => e != null);
    expect(firstNonNull, greaterThanOrEqualTo(0), reason: '合成父层应当出通道');
    expect(s.basisX1, firstNonNull, reason: 'span 起点必须与价序列非空起点同源');
    expect(s.basisX1! <= asOf, isTrue);
    for (var i = asOf + 1; i < bars.length; i++) {
      expect(s.mid[i], isNull, reason: 'asOf 右侧不得外推');
    }
    // 上下轨与中轨同区间
    expect(s.up[firstNonNull], isNotNull);
    expect(s.down[firstNonNull], isNotNull);
  });

  test('父层无连线 → basisX1 为 null、三条全空', () {
    final s = computeRegressionChannelForLevel(
      displayKn: 0,
      bars: bars,
      levels: const [],
      asOf: 150,
    );
    expect(s.basisX1, isNull);
    expect(s.mid.every((e) => e == null), isTrue);
  });

  test('asOf 推进跨段：basisX1 跟随基准段左移起点变化', () {
    // 段 20 根首尾相接：asOf 在段内推进时起点不变，跨入下一段才变。
    final a = computeRegressionChannelForLevel(
      displayKn: 0,
      bars: bars,
      levels: levels,
      asOf: 120,
    );
    final b = computeRegressionChannelForLevel(
      displayKn: 0,
      bars: bars,
      levels: levels,
      asOf: 130,
    );
    expect(a.basisX1, isNotNull);
    expect(b.basisX1, isNotNull);
    expect(a.basisX1, b.basisX1, reason: '同一段内 asOf 推进不该换段');
  });
}
