import 'dart:io';

import 'package:chan_kline/bridge/chan_bridge.dart';
import 'package:chan_kline/compute/k1_bar_view_compute.dart';
import 'package:chan_kline/models/chart_indicator.dart';
import 'package:chan_kline/models/kline_bar.dart';
import 'package:chan_kline/models/level_models.dart';
import 'package:chan_kline/models/presentation_cache.dart';
import 'package:flutter_test/flutter_test.dart';

/// lookup 全历史一次性建表 → 最近可见窗口 + 按块补建：窗口内行必须与全量逐键一致。
List<KlineBar> _loadBars(int n) {
  final bridge = ChanBridge.instance;
  try {
    final real = bridge.loadKlines(
      dataRoot: bridge.defaultDataRoot(),
      code: '002003',
      beginDate: '2004/07/19 10:47:00',
      endDate: '2005/07/19 15:00:00',
      period: '1m',
    );
    if (real.length >= n) return real.sublist(0, n);
  } catch (_) {}
  return List.generate(n, (i) {
    final base = 10.0 + (i % 7) * 0.3;
    final up = (i ~/ 5).isEven;
    final h = up ? base + 0.8 : base + 0.5;
    final l = up ? base - 0.5 : base - 0.8;
    return KlineBar(
      idx: i,
      timeMs: 1700000000000 + i * 86400000,
      timeText: 't$i',
      open: base,
      high: h,
      low: l,
      close: up ? h - 0.1 : l + 0.1,
      volume: 100.0 + i,
      amount: 1000.0 + i,
    );
  });
}

Object? _norm(Object? v) {
  if (v is Map) {
    return {for (final e in v.entries) '${e.key}': _norm(e.value)};
  }
  if (v is List) return v.map(_norm).toList();
  if (v is LevelSnap) {
    return {
      'level': v.level,
      'unitIdx': v.unitIdx,
      'unitDir': v.unitDir,
      'unitX1': v.unitX1,
      'unitX2': v.unitX2,
      'unitOpen': v.unitOpen,
      'unitHigh': v.unitHigh,
      'unitLow': v.unitLow,
      'unitClose': v.unitClose,
      'unitVolume': v.unitVolume,
      'mergeInnerSeq': v.mergeInnerSeq,
      'mergeCount': v.mergeCount,
      'combineHigh': v.combineHigh,
      'combineLow': v.combineLow,
      'combineFx': v.combineFx,
      'combineX1': v.combineX1,
      'mergeBoxSeq': v.mergeBoxSeq,
      'seedConfirmed': v.seedConfirmed,
      'seedBoxSeq': v.seedBoxSeq,
      'seedBoxX1': v.seedBoxX1,
      'seedBoxX2': v.seedBoxX2,
      'seedBoxHigh': v.seedBoxHigh,
      'seedBoxLow': v.seedBoxLow,
      'seedFx': v.seedFx,
      'drawAX': v.drawAX,
      'drawBX': v.drawBX,
      'drawCX': v.drawCX,
      'firstFxState': v.firstFxState,
      'seedLeaveDir': v.seedLeaveDir,
    };
  }
  if (v is num || v is String || v is bool || v == null) return v;
  return '${v.runtimeType}:$v';
}

void _expectRowsEqual(
  Map<int, Map<String, dynamic>> actual,
  Map<int, Map<String, dynamic>> full,
  Iterable<int> xs,
  String tag,
) {
  for (final x in xs) {
    expect(full.containsKey(x), isTrue, reason: '$tag 全量缺行 x=$x');
    expect(actual.containsKey(x), isTrue, reason: '$tag 窗口缺行 x=$x');
    expect(_norm(actual[x]), equals(_norm(full[x])),
        reason: '$tag 行不一致 x=$x');
  }
}

void main() {
  test('窗口 lookup 与全量逐行一致，按块补建/ensureFull 后覆盖全表', () {
    final bars = _loadBars(320);
    final fullSess = ChanPipelineSession.create(preferDelta: false);
    addTearDown(fullSess.dispose);
    fullSess.syncTo(bars);
    final b = fullSess.cache.bundle;
    final subs = buildSubIndicatorCatalog(
      chartMaxKn(levels: b.levels, k0Lines: b.k0Lines),
    ).toSet();
    fullSess.cache.syncLookup(bars: bars, subIndicators: subs);
    final full = Map<int, Map<String, dynamic>>.from(fullSess.cache.lookup.byIdx);
    expect(full.length, bars.length);

    final winSess = ChanPipelineSession.create(preferDelta: false);
    addTearDown(winSess.dispose);
    winSess.syncTo(bars);
    winSess.cache.syncLookup(
      bars: bars,
      subIndicators: subs,
      lookupWindowStart: 80,
      lookupWindowEnd: 240,
    );
    final engine = winSess.cache.lookupEngine;
    expect(engine.isFull, isFalse);
    expect(
      winSess.cache.lookupEngine.toLookup().byIdx.keys.toSet(),
      {for (var x = 80; x <= 240; x++) x},
    );
    _expectRowsEqual(
      winSess.cache.lookup.byIdx,
      full,
      [for (var x = 80; x <= 240; x++) x],
      '初始窗口',
    );

    // 十字线落到窗口外：按 256 块懒补 0..255。
    expect(engine.ensureRow(20), isTrue);
    _expectRowsEqual(
      winSess.cache.lookup.byIdx,
      full,
      [for (var x = 0; x <= 255; x++) x],
      '懒补块',
    );

    // 全历史消费者：ensureFull 后整表与全量一致。
    winSess.cache.ensureFullLookup();
    expect(engine.isFull, isTrue);
    _expectRowsEqual(
      winSess.cache.lookup.byIdx,
      full,
      [for (var x = 0; x < bars.length; x++) x],
      'ensureFull',
    );
  }, skip: !Platform.isWindows);
}