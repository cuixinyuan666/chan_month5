// 底/顶极贴合线槽位对拍：增量 Lookup 的 `fx_bottom_snug_price_k{n}` /
// `fx_top_snug_price_k{n}` 必须与 Full build 完全一致。
//
// 背景：十字信息面板这两行直接读 Lookup，增量通道（applyStep）若漏写槽位，
// 面板与主图就会双双是 0，但一次性 Full build 却正常 —— 本测试锁死这条口径。
//
// 与 incremental_regress_slot_test 同法：synth 折线只到「笔」，长期不出「线段」，
// 因此手工注入父层（level==1）合成段，让贴合线确定性出线。
import 'package:chan_kline/bridge/chan_bridge.dart';
import 'package:chan_kline/models/bar_feature_lookup.dart';
import 'package:chan_kline/models/chart_indicator.dart';
import 'package:chan_kline/models/incremental_lookup.dart';
import 'package:chan_kline/models/kline_bar.dart';
import 'package:chan_kline/models/kline_combine_bundle.dart';
import 'package:chan_kline/models/level_models.dart';
import 'package:flutter_test/flutter_test.dart';

import 'synth_bars.dart';

const int kSegLen = 20;
const List<int> _dknList = [0, 1, 2, 3];
const List<String> _snugKeys = [
  'fx_bottom_snug_price',
  'fx_top_snug_price',
  // span = 父段标记，主图断线判据；必须与价同源写入
  'fx_bottom_snug_span',
  'fx_top_snug_span',
];

/// 顶底对弦槽位（价 + 窗组标记），同样必须增量/Full 逐格一致。
const List<String> _quadKeys = [
  'fx_quad_top_price',
  'fx_quad_top_span',
  'fx_quad_bottom_price',
  'fx_quad_bottom_span',
];

/// 对弦平移线槽位（价 + 窗组标记）。
const List<String> _chordKeys = [
  'fx_chord_translated_price',
  'fx_chord_translated_span',
];

/// 回归通道槽位（三条价 + 基准段标记），主图三条线全部读这里。
const List<String> _regressKeys = [
  'regress_mid',
  'regress_up',
  'regress_down',
  'regress_span',
];

/// 回归通道历史轨迹槽位（逐柱「当时那一段」）：只在末态全量 build 写，
/// asOf 视图不写（由引擎仓保留历史格），因此只参与全量对拍。
const List<String> _regressHistKeys = [
  'regress_hist_mid',
  'regress_hist_up',
  'regress_hist_down',
  'regress_hist_span',
];

/// 把 [base] 的父层（level==1 = K1连线）替换为按 [kSegLen] 首尾相接的合成段
/// （全为上升段：底极贴合出线，顶极贴合不出线）。
KlineCombineBundle _withSynthParent(KlineCombineBundle base, int visibleLen) {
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
  final levels = <LevelBundle>[];
  var replaced = false;
  for (final lv in base.levels) {
    if (lv.level == 1) {
      levels.add(LevelBundle(level: 1, segments: segs));
      replaced = true;
    } else {
      levels.add(lv);
    }
  }
  if (!replaced) levels.add(LevelBundle(level: 1, segments: segs));
  return KlineCombineBundle(
    frames: base.frames,
    k0Confirms: base.k0Confirms,
    barFeatures: base.barFeatures,
    k0Lines: base.k0Lines,
    k1Analysis: base.k1Analysis,
    k1Bars: base.k1Bars,
    k1CombineFrames: base.k1CombineFrames,
    defaultK0Policy: base.defaultK0Policy,
    defaultSegmentPolicies: base.defaultSegmentPolicies,
    levelSegments: base.levelSegments,
    levelVirtualUnits: base.levelVirtualUnits,
    levels: levels,
    zsK0Frames: base.zsK0Frames,
    buy1K0Frames: base.buy1K0Frames,
    sell1K0Frames: base.sell1K0Frames,
    buy2K0Frames: base.buy2K0Frames,
    sell2K0Frames: base.sell2K0Frames,
    buyNK0Frames: base.buyNK0Frames,
    sellNK0Frames: base.sellNK0Frames,
    bsVerdictK0Frames: base.bsVerdictK0Frames,
  );
}

Set<SubChartIndicator> _subs(KlineCombineBundle b) => buildSubIndicatorCatalog(
      chartMaxKn(levels: b.levels, k0Lines: b.k0Lines),
    ).toSet();

BarFeatureLookup _full(
  List<KlineBar> bars,
  KlineCombineBundle b, {
  int? asOf,
}) {
  return BarFeatureLookup.build(
    bars: bars,
    combineFrames: b.frames,
    k0Confirms: b.k0Confirms,
    barFeatures: b.barFeatures,
    k0Lines: b.k0Lines,
    k1Analysis: b.k1Analysis,
    levels: b.levels,
    k1CombineFrames: b.k1CombineFrames,
    buy1K0Frames: b.buy1K0Frames,
    sell1K0Frames: b.sell1K0Frames,
    buy2K0Frames: b.buy2K0Frames,
    sell2K0Frames: b.sell2K0Frames,
    buyNK0Frames: b.buyNK0Frames,
    sellNK0Frames: b.sellNK0Frames,
    subIndicators: _subs(b),
    asOf: asOf ?? (bars.isEmpty ? null : bars.last.idx),
    zsK0Frames: b.zsK0Frames,
  );
}

Object? _snugOf(BarFeatureLookup lk, int x, int dkn, String key) =>
    lk.at(x)?['sub']?['${key}_$dkn'];

void main() {
  final bars = synthZigzag(legs: 30, legLen: 6, step: 0.5); // 180 根

  KlineCombineBundle bundleAt(int n) => _withSynthParent(
        ChanBridge.instance.buildKlineCombineBundle(bars.sublist(0, n)),
        n,
      );

  test('逐格步进：增量贴合线槽位 == Full（含十字 asOf 视图）', () {
    final seedN = 110;
    final inc = IncrementalBarFeatureLookup();
    inc.seedFromFull(
      bars: bars.sublist(0, seedN),
      bundle: bundleAt(seedN),
      subIndicators: _subs(bundleAt(seedN)),
    );

    var sawValue = false;
    var sawStepValue = false;
    final mismatches = <String>[];

    for (var n = seedN + 1; n <= 170; n++) {
      final visible = bars.sublist(0, n);
      final bundle = bundleAt(n);
      inc.applyStep(bars: visible, bundle: bundle, subIndicators: _subs(bundle));

      final full = _full(visible, bundle);
      final incLookup = inc.toLookup();
      for (var x = 0; x < n; x++) {
        for (final dkn in _dknList) {
          for (final key in _snugKeys) {
            final want = _snugOf(full, x, dkn, key);
            final got = _snugOf(incLookup, x, dkn, key);
            if (want != null) {
              sawValue = true;
              if (x == n - 1) sawStepValue = true;
            }
            if (want != got) {
              mismatches.add('n=$n x=$x ${key}_$dkn want=$want got=$got');
            }
          }
        }
      }

      // 十字视图：当前柱必须与「按 asOf 重算的 Full」同源。
      final asOf = n - 1;
      final view = inc.asOfView(
        asOf: asOf,
        asOfBundle: bundle,
        prefixBars: visible,
      );
      final fullAsOf = _full(visible, bundle, asOf: asOf);
      for (final dkn in _dknList) {
        for (final key in _snugKeys) {
          final want = _snugOf(fullAsOf, asOf, dkn, key);
          final got = _snugOf(view, asOf, dkn, key);
          if (want != got) {
            mismatches.add(
              'asOf=$asOf ${key}_$dkn want=$want got=$got',
            );
          }
        }
      }
    }

    expect(
      mismatches.take(12).toList(),
      isEmpty,
      reason: '增量与 Full 贴合线槽位不一致（共 ${mismatches.length} 处）',
    );
    expect(sawValue, isTrue, reason: '整轮步进中贴合线从未出现，测试将失去意义');
    expect(
      sawStepValue,
      isTrue,
      reason: '步进新增行（applyStep 写的当根）从未出现贴合线，未覆盖本 bug',
    );
  });

  test('逐格步进：增量顶底对弦槽位 == Full（含十字 asOf 视图）', () {
    final seedN = 110;
    final inc = IncrementalBarFeatureLookup();
    inc.seedFromFull(
      bars: bars.sublist(0, seedN),
      bundle: bundleAt(seedN),
      subIndicators: _subs(bundleAt(seedN)),
    );

    var sawValue = false;
    var sawStepValue = false;
    final mismatches = <String>[];

    for (var n = seedN + 1; n <= 170; n++) {
      final visible = bars.sublist(0, n);
      final bundle = bundleAt(n);
      inc.applyStep(bars: visible, bundle: bundle, subIndicators: _subs(bundle));

      final full = _full(visible, bundle);
      final incLookup = inc.toLookup();
      for (var x = 0; x < n; x++) {
        for (final dkn in _dknList) {
          for (final key in _quadKeys) {
            final want = _snugOf(full, x, dkn, key);
            final got = _snugOf(incLookup, x, dkn, key);
            if (want != null) {
              sawValue = true;
              if (x == n - 1) sawStepValue = true;
            }
            if (want != got) {
              mismatches.add('n=$n x=$x ${key}_$dkn want=$want got=$got');
            }
          }
        }
      }

      final asOf = n - 1;
      final view = inc.asOfView(
        asOf: asOf,
        asOfBundle: bundle,
        prefixBars: visible,
      );
      final fullAsOf = _full(visible, bundle, asOf: asOf);
      for (final dkn in _dknList) {
        for (final key in _quadKeys) {
          final want = _snugOf(fullAsOf, asOf, dkn, key);
          final got = _snugOf(view, asOf, dkn, key);
          if (want != got) {
            mismatches.add('asOf=$asOf ${key}_$dkn want=$want got=$got');
          }
        }
      }
    }

    expect(
      mismatches.take(12).toList(),
      isEmpty,
      reason: '增量与 Full 对弦槽位不一致（共 ${mismatches.length} 处）',
    );
    expect(sawValue, isTrue, reason: '整轮步进中对弦线从未出现，测试将失去意义');
    expect(
      sawStepValue,
      isTrue,
      reason: '步进新增行从未出现对弦线，未覆盖增量写入',
    );
  });

  test('逐格步进：增量对弦平移槽位 == Full（含十字 asOf 视图）', () {
    final seedN = 110;
    final inc = IncrementalBarFeatureLookup();
    inc.seedFromFull(
      bars: bars.sublist(0, seedN),
      bundle: bundleAt(seedN),
      subIndicators: _subs(bundleAt(seedN)),
    );

    var sawValue = false;
    var sawStepValue = false;
    final mismatches = <String>[];

    for (var n = seedN + 1; n <= 170; n++) {
      final visible = bars.sublist(0, n);
      final bundle = bundleAt(n);
      inc.applyStep(bars: visible, bundle: bundle, subIndicators: _subs(bundle));

      final full = _full(visible, bundle);
      final incLookup = inc.toLookup();
      for (var x = 0; x < n; x++) {
        for (final dkn in _dknList) {
          for (final key in _chordKeys) {
            final want = _snugOf(full, x, dkn, key);
            final got = _snugOf(incLookup, x, dkn, key);
            if (want != null) {
              sawValue = true;
              if (x == n - 1) sawStepValue = true;
            }
            if (want != got) {
              mismatches.add('n=$n x=$x ${key}_$dkn want=$want got=$got');
            }
          }
        }
      }

      final asOf = n - 1;
      final view = inc.asOfView(
        asOf: asOf,
        asOfBundle: bundle,
        prefixBars: visible,
      );
      final fullAsOf = _full(visible, bundle, asOf: asOf);
      for (final dkn in _dknList) {
        for (final key in _chordKeys) {
          final want = _snugOf(fullAsOf, asOf, dkn, key);
          final got = _snugOf(view, asOf, dkn, key);
          if (want != got) {
            mismatches.add('asOf=$asOf ${key}_$dkn want=$want got=$got');
          }
        }
      }
    }

    expect(
      mismatches.take(12).toList(),
      isEmpty,
      reason: '增量与 Full 对弦平移槽位不一致（共 ${mismatches.length} 处）',
    );
    expect(sawValue, isTrue, reason: '整轮步进中对弦平移从未出现，测试将失去意义');
    expect(
      sawStepValue,
      isTrue,
      reason: '步进新增行从未出现对弦平移，未覆盖增量写入',
    );
  });

  test('逐格步进：增量回归通道槽位 == Full（含十字 asOf 视图）', () {
    final seedN = 110;
    final inc = IncrementalBarFeatureLookup();
    inc.seedFromFull(
      bars: bars.sublist(0, seedN),
      bundle: bundleAt(seedN),
      subIndicators: _subs(bundleAt(seedN)),
    );

    var sawValue = false;
    var sawStepValue = false;
    final mismatches = <String>[];

    for (var n = seedN + 1; n <= 170; n++) {
      final visible = bars.sublist(0, n);
      final bundle = bundleAt(n);
      inc.applyStep(bars: visible, bundle: bundle, subIndicators: _subs(bundle));

      final full = _full(visible, bundle);
      final incLookup = inc.toLookup();
      for (var x = 0; x < n; x++) {
        for (final dkn in _dknList) {
          for (final key in [..._regressKeys, ..._regressHistKeys]) {
            final want = _snugOf(full, x, dkn, key);
            final got = _snugOf(incLookup, x, dkn, key);
            if (want != null) {
              sawValue = true;
              if (x == n - 1) sawStepValue = true;
            }
            if (want != got) {
              mismatches.add('n=$n x=$x ${key}_$dkn want=$want got=$got');
            }
          }
        }
      }

      final asOf = n - 1;
      final view = inc.asOfView(
        asOf: asOf,
        asOfBundle: bundle,
        prefixBars: visible,
      );
      final fullAsOf = _full(visible, bundle, asOf: asOf);
      for (final dkn in _dknList) {
        for (final key in _regressKeys) {
          final want = _snugOf(fullAsOf, asOf, dkn, key);
          final got = _snugOf(view, asOf, dkn, key);
          if (want != got) {
            mismatches.add('asOf=$asOf ${key}_$dkn want=$want got=$got');
          }
        }
      }
    }

    expect(
      mismatches.take(12).toList(),
      isEmpty,
      reason: '增量与 Full 回归通道槽位不一致（共 ${mismatches.length} 处）',
    );
    expect(sawValue, isTrue, reason: '整轮步进中回归通道从未出现，测试将失去意义');
    expect(
      sawStepValue,
      isTrue,
      reason: '步进新增行从未出现回归通道，未覆盖增量写入',
    );
  });
}
