import 'bs_verdict_frame.dart';
import 'buy1_frame.dart';
import 'buy2_frame.dart';
import 'buy_n_frame.dart';
import 'k0_confirm_signal.dart';
import 'k1_bar.dart';
import 'k0_line.dart';
import 'k1_analysis.dart';
import 'kline_combine_bundle.dart';
import 'kline_combine_frame.dart';
import 'level_models.dart';
import 'sell1_frame.dart';
import 'sell2_frame.dart';
import 'sell_n_frame.dart';
import 'zs_frame.dart';

typedef _JsonMap = Map<String, dynamic>;

_JsonMap _m(dynamic raw) => Map<String, dynamic>.from(raw as Map);

List<T> _applySparseList<T>(
  List<T> old,
  dynamic raw,
  T Function(_JsonMap) parse,
) {
  if (raw is! Map) return old;
  final keep = (raw['keep'] as num?)?.toInt() ?? 0;
  if (keep < 0 || keep > old.length) {
    throw StateError('sparse patch keep=$keep 超过旧数组长度 ${old.length}');
  }
  final items = raw['items'] as List? ?? const [];
  final out = <T>[...old.sublist(0, keep)];
  for (final e in items) {
    out.add(parse(_m(e)));
  }
  return out;
}

List<List<T>> _applySparseNestedList<T>(
  List<List<T>> old,
  dynamic raw,
  T Function(_JsonMap) parse,
) {
  if (raw is! Map) return old;
  final keep = (raw['keep'] as num?)?.toInt() ?? 0;
  if (keep < 0 || keep > old.length) {
    throw StateError('sparse nested keep=$keep 超过旧层数 ${old.length}');
  }
  final items = raw['items'] as List? ?? const [];
  final out = <List<T>>[...old.sublist(0, keep)];
  for (final e in items) {
    final idx = out.length;
    final base = idx < old.length ? old[idx] : <T>[];
    out.add(_applySparseList<T>(base, e, parse));
  }
  return out;
}

LevelBundle _applyLevelDelta(LevelBundle base, _JsonMap d) {
  final activeRaw = d.containsKey('active_unit') ? d['active_unit'] : null;
  final pendingRaw = d.containsKey('pending_unit') ? d['pending_unit'] : null;
  return LevelBundle(
    level: (d['level'] as num?)?.toInt() ?? base.level,
    confirms: _applySparseList(
      base.confirms,
      d['confirms'],
      (m) => LevelConfirm.fromJson(m),
    ),
    segments: _applySparseList(
      base.segments,
      d['segments'],
      (m) => LevelSegmentN.fromJson(m),
    ),
    unitBars: _applySparseList(
      base.unitBars,
      d['unit_bars'],
      (m) => LevelUnitBar.fromJson(m),
    ),
    combineFrames: _applySparseList(
      base.combineFrames,
      d['combine_frames'],
      (m) => KlineCombineFrame.fromJson(m),
    ),
    zsFrames: _applySparseList(
      base.zsFrames,
      d['zs_frames'],
      (m) => ZSFrame.fromJson(m),
    ),
    buy1Frames: _applySparseList(
      base.buy1Frames,
      d['buy1_frames'],
      (m) => Buy1Frame.fromJson(m),
    ),
    sell1Frames: _applySparseList(
      base.sell1Frames,
      d['sell1_frames'],
      (m) => Sell1Frame.fromJson(m),
    ),
    buy2Frames: _applySparseList(
      base.buy2Frames,
      d['buy2_frames'],
      (m) => Buy2Frame.fromJson(m),
    ),
    sell2Frames: _applySparseList(
      base.sell2Frames,
      d['sell2_frames'],
      (m) => Sell2Frame.fromJson(m),
    ),
    buyNFrames: _applySparseList(
      base.buyNFrames,
      d['buy_n_frames'],
      (m) => BuyNFrame.fromJson(m),
    ),
    sellNFrames: _applySparseList(
      base.sellNFrames,
      d['sell_n_frames'],
      (m) => SellNFrame.fromJson(m),
    ),
    bsVerdictFrames: _applySparseList(
      base.bsVerdictFrames,
      d['bs_verdict_frames'],
      (m) => BsVerdictFrame.fromJson(m),
    ),
    firstDir: (d['first_dir'] as num?)?.toInt() ?? base.firstDir,
    firstDirX: (d['first_dir_x'] as num?)?.toInt() ?? base.firstDirX,
    activeUnit: activeRaw is Map ? LevelUnitBar.fromJson(_m(activeRaw)) : null,
    segmentPolicy: d['segment_policy'] as String? ?? base.segmentPolicy,
    pendingUnit: pendingRaw is Map ? LevelUnitBar.fromJson(_m(pendingRaw)) : null,
  );
}

List<LevelBundle> _applyLevelsPatch(List<LevelBundle> old, dynamic raw) {
  if (raw is! Map) return old;
  final keep = (raw['keep'] as num?)?.toInt() ?? 0;
  if (keep < 0 || keep > old.length) {
    throw StateError('sparse levels keep=$keep 超过旧层数 ${old.length}');
  }
  final items = raw['items'] as List? ?? const [];
  final out = <LevelBundle>[...old.sublist(0, keep)];
  for (final rawItem in items) {
    final idx = out.length;
    final item = _m(rawItem);
    final full = item['full'];
    if (full is Map) {
      out.add(LevelBundle.fromJson(_m(full)));
      continue;
    }
    if (idx >= old.length) {
      throw StateError('sparse level[$idx] 缺少旧层基线');
    }
    final delta = item['delta'];
    if (delta is Map) {
      out.add(_applyLevelDelta(old[idx], _m(delta)));
    } else {
      out.add(old[idx]);
    }
  }
  return out;
}

/// 把 Rust 稀疏结构补丁应用到旧 bundle（历史 bar_features 保持原引用）。
KlineCombineBundle applySparseDeltaStructure(
  KlineCombineBundle acc,
  Map<String, dynamic> patch,
) {
  return KlineCombineBundle(
    frames: _applySparseList(
      acc.frames,
      patch['frames'],
      (m) => KlineCombineFrame.fromJson(m),
    ),
    k0Confirms: _applySparseList(
      acc.k0Confirms,
      patch['k0_confirms'],
      (m) => K0ConfirmSignal.fromJson(m),
    ),
    barFeatures: acc.barFeatures,
    k0Lines: _applySparseList(
      acc.k0Lines,
      patch['k0_lines'],
      (m) => K0Line.fromJson(m),
    ),
    k1Analysis: patch['k1_analysis'] is Map
        ? K1AnalysisBundle.fromJson(_m(patch['k1_analysis']))
        : acc.k1Analysis,
    k1Bars: _applySparseList(
      acc.k1Bars,
      patch['k1_bars'],
      (m) => K1Bar.fromJson(m),
    ),
    k1CombineFrames: _applySparseList(
      acc.k1CombineFrames,
      patch['k1_combine_frames'],
      (m) => KlineCombineFrame.fromJson(m),
    ),
    defaultK0Policy: patch['default_k0_policy'] as String? ?? acc.defaultK0Policy,
    defaultSegmentPolicies: patch['default_segment_policies'] is List
        ? (patch['default_segment_policies'] as List)
              .map((e) => e.toString())
              .toList()
        : acc.defaultSegmentPolicies,
    levelSegments: _applySparseNestedList(
      acc.levelSegments,
      patch['level_segments'],
      (m) => K0Line.fromJson(m),
    ),
    levelVirtualUnits: _applySparseNestedList(
      acc.levelVirtualUnits,
      patch['level_virtual_units'],
      (m) => K1Bar.fromJson(m),
    ),
    levels: _applyLevelsPatch(acc.levels, patch['levels']),
    zsK0Frames: _applySparseList(
      acc.zsK0Frames,
      patch['zs_k0_frames'],
      (m) => ZSFrame.fromJson(m),
    ),
    buy1K0Frames: _applySparseList(
      acc.buy1K0Frames,
      patch['buy1_k0_frames'],
      (m) => Buy1Frame.fromJson(m),
    ),
    sell1K0Frames: _applySparseList(
      acc.sell1K0Frames,
      patch['sell1_k0_frames'],
      (m) => Sell1Frame.fromJson(m),
    ),
    buy2K0Frames: _applySparseList(
      acc.buy2K0Frames,
      patch['buy2_k0_frames'],
      (m) => Buy2Frame.fromJson(m),
    ),
    sell2K0Frames: _applySparseList(
      acc.sell2K0Frames,
      patch['sell2_k0_frames'],
      (m) => Sell2Frame.fromJson(m),
    ),
    buyNK0Frames: _applySparseList(
      acc.buyNK0Frames,
      patch['buy_n_k0_frames'],
      (m) => BuyNFrame.fromJson(m),
    ),
    sellNK0Frames: _applySparseList(
      acc.sellNK0Frames,
      patch['sell_n_k0_frames'],
      (m) => SellNFrame.fromJson(m),
    ),
    bsVerdictK0Frames: _applySparseList(
      acc.bsVerdictK0Frames,
      patch['bs_verdict_k0_frames'],
      (m) => BsVerdictFrame.fromJson(m),
    ),
  );
}
