import 'dart:io';

import '../models/kline_bar.dart';

/// 筹码全历史底座缓存（不参与主图加载命中，只给筹码口径当底座）。
///
/// 路径：`<dataRoot>/.kline_cache/<code>/chip_base_<period>.csv`
/// 按周期分别缓存，底座与当前周期同源，避免成交量量纲混算。
/// 内容与普通 K 线缓存一致：`time,open,high,low,close,volume`。
/// 底座只保留 OHLCV；原生 K 线本来就没有 `chip_tick_bins`，
/// 筹码分桶按三角分布兜底，与区间段的分笔口径可以并存。
abstract final class ChipBaseCacheStore {
  static String pathFor({
    required String dataRoot,
    required String code,
    required String period,
  }) =>
      '$dataRoot${Platform.pathSeparator}.kline_cache'
      '${Platform.pathSeparator}$code${Platform.pathSeparator}'
      'chip_base_$period.csv';

  /// [requireFresh]=true 时超过 [maxAge] 直接当没有；false 时拿旧缓存兜底。
  static Future<List<KlineBar>?> read({
    required String dataRoot,
    required String code,
    required String period,
    bool requireFresh = true,
    Duration maxAge = const Duration(hours: 12),
  }) async {
    if (dataRoot.isEmpty || code.isEmpty || period.isEmpty) return null;
    try {
      final f = File(pathFor(dataRoot: dataRoot, code: code, period: period));
      if (!await f.exists()) return null;
      if (requireFresh) {
        final st = await f.stat();
        if (DateTime.now().difference(st.modified) > maxAge) return null;
      }
      final text = await f.readAsString();
      final bars = <KlineBar>[];
      for (final rawLine in text.split('\n')) {
        final line = rawLine.trim();
        if (line.isEmpty) continue;
        if (line.toLowerCase().startsWith('time,')) continue;
        final cols = line.split(',');
        if (cols.length < 6) continue;
        final dt = _parseTime(cols[0]);
        if (dt == null) continue;
        final o = double.tryParse(cols[1]);
        final h = double.tryParse(cols[2]);
        final l = double.tryParse(cols[3]);
        final c = double.tryParse(cols[4]);
        final v = double.tryParse(cols[5]);
        if (o == null || h == null || l == null || c == null || v == null) {
          continue;
        }
        bars.add(KlineBar(
          idx: bars.length,
          timeMs: dt.millisecondsSinceEpoch,
          timeText: _timeText(dt),
          open: o,
          high: h,
          low: l,
          close: c,
          volume: v,
          amount: 0,
        ));
      }
      return bars.isEmpty ? null : bars;
    } catch (_) {
      return null;
    }
  }

  static Future<void> write({
    required String dataRoot,
    required String code,
    required String period,
    required List<KlineBar> bars,
  }) async {
    if (dataRoot.isEmpty || code.isEmpty || period.isEmpty || bars.isEmpty) {
      return;
    }
    final buf = StringBuffer('time,open,high,low,close,volume\n');
    for (final b in bars) {
      buf
        ..write(b.timeText)
        ..write(',')
        ..write(_num(b.open))
        ..write(',')
        ..write(_num(b.high))
        ..write(',')
        ..write(_num(b.low))
        ..write(',')
        ..write(_num(b.close))
        ..write(',')
        ..write(_num(b.volume))
        ..write('\n');
    }
    try {
      final f = File(pathFor(dataRoot: dataRoot, code: code, period: period));
      await f.parent.create(recursive: true);
      await f.writeAsString(buf.toString());
    } catch (_) {
      // 缓存只是加速；失败静默，下一次重新拉。
    }
  }

  static DateTime? _parseTime(String raw) {
    final m = RegExp(
      r'^(\d{4})[/-](\d{1,2})[/-](\d{1,2})(?:[ T](\d{1,2}):(\d{1,2})(?::(\d{1,2}))?)?',
    ).firstMatch(raw.trim());
    if (m == null) return null;
    final y = int.parse(m.group(1)!);
    final mo = int.parse(m.group(2)!);
    final d = int.parse(m.group(3)!);
    final h = int.tryParse(m.group(4) ?? '') ?? 0;
    final mi = int.tryParse(m.group(5) ?? '') ?? 0;
    final s = int.tryParse(m.group(6) ?? '') ?? 0;
    if (mo < 1 || mo > 12 || d < 1 || d > 31 || h > 23 || mi > 59 || s > 59) {
      return null;
    }
    final dt = DateTime(y, mo, d, h, mi, s);
    if (dt.year != y || dt.month != mo || dt.day != d) return null;
    return dt;
  }

  static String _timeText(DateTime dt) {
    String two(int n) => n.toString().padLeft(2, '0');
    return '${dt.year}/${two(dt.month)}/${two(dt.day)} '
        '${two(dt.hour)}:${two(dt.minute)}';
  }

  static String _num(double v) {
    if (v.isNaN || v.isInfinite) return '0';
    if (v == v.roundToDouble() && v.abs() < 1e15) return v.toInt().toString();
    var s = v.toStringAsFixed(4);
    s = s.replaceFirst(RegExp(r'0+$'), '');
    if (s.endsWith('.')) s = s.substring(0, s.length - 1);
    return s;
  }
}
