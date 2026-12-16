import 'dart:io';

import '../models/kline_bar.dart';

/// 行情加载结果的 CSV 缓存（随仓库提交，供多设备加载复用）。
///
/// 路径：`<dataRoot>/.kline_cache/<code>/<period>_<beginStamp>_<endStamp>.csv`
/// 例：`a_Data/.kline_cache/002269/1d_20240101093000_20241231150000.csv`
///
/// 口径（2026-12-16）：
/// - 本机加载成功后自动写入仓库目录；APP 不自动 commit/push，随下次正常提交上传；
/// - 其它机器 pull 后，加载同 代码+周期+起止时间 时直接读这份本地缓存；
/// - 文件格式与 `a_Data/test/custom.1m.csv` 一致：`time,open,high,low,close,volume`。
abstract final class KlineCacheStore {
  static String dirFor(String dataRoot, String code) =>
      '$dataRoot${Platform.pathSeparator}.kline_cache'
      '${Platform.pathSeparator}$code';

  /// 时间文本转纯数字戳：`2024/01/01 09:30:00` → `20240101093000`。
  static String stamp(String timeText) {
    final digits = timeText.replaceAll(RegExp(r'[^0-9]'), '');
    return digits.isEmpty ? 'unknown' : digits;
  }

  static String pathFor({
    required String dataRoot,
    required String code,
    required String period,
    required String begin,
    required String end,
  }) =>
      '${dirFor(dataRoot, code)}${Platform.pathSeparator}'
      '${period}_${stamp(begin)}_${stamp(end)}.csv';

  /// 写缓存副本；成功返回绝对路径，失败返回 null（缓存只是副本，不阻断加载）。
  static Future<String?> write({
    required String dataRoot,
    required String code,
    required String period,
    required String begin,
    required String end,
    required List<KlineBar> bars,
  }) async {
    if (dataRoot.isEmpty || code.isEmpty || bars.isEmpty) return null;
    final path = pathFor(
      dataRoot: dataRoot,
      code: code,
      period: period,
      begin: begin,
      end: end,
    );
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
      final f = File(path);
      await f.parent.create(recursive: true);
      await f.writeAsString(buf.toString());
      return _normalizePath(f.absolute.path);
    } catch (_) {
      return null;
    }
  }

  /// 读一份本地缓存 CSV；文件不存在/读取失败/解析为空一律返回 null（不抛错）。
  static Future<List<KlineBar>?> readBars(String path) async {
    try {
      final f = File(path);
      if (!await f.exists()) return null;
      final bars = parseCsv(await f.readAsString());
      return bars.isEmpty ? null : bars;
    } catch (_) {
      return null;
    }
  }

  /// 解析 6 列缓存 CSV（time,open,high,low,close,volume）：
  /// 跳过表头与不合法行，按时间升序重排并重设 idx。
  static List<KlineBar> parseCsv(String text) {
    final out = <KlineBar>[];
    final lines = text.split('\n');
    for (var i = 0; i < lines.length; i++) {
      final line = lines[i].trim();
      if (line.isEmpty || line.toLowerCase().startsWith('time,')) continue;
      final parts = line.split(',');
      if (parts.length < 6) continue;
      final timeText = parts[0].trim();
      final o = double.tryParse(parts[1].trim());
      final h = double.tryParse(parts[2].trim());
      final l = double.tryParse(parts[3].trim());
      final c = double.tryParse(parts[4].trim());
      final v = double.tryParse(parts[5].trim());
      if (o == null || h == null || l == null || c == null || v == null) {
        continue;
      }
      final ms = _parseTimeMs(timeText);
      if (ms == null) continue;
      out.add(KlineBar(
        idx: 0,
        timeMs: ms,
        timeText: timeText,
        open: o,
        high: h,
        low: l,
        close: c,
        volume: v,
        amount: 0,
      ));
    }
    out.sort((a, b) => a.timeMs.compareTo(b.timeMs));
    for (var i = 0; i < out.length; i++) {
      final b = out[i];
      out[i] = KlineBar(
        idx: i,
        timeMs: b.timeMs,
        timeText: b.timeText,
        open: b.open,
        high: b.high,
        low: b.low,
        close: b.close,
        volume: b.volume,
        amount: b.amount,
      );
    }
    return out;
  }

  static int? _parseTimeMs(String raw) {
    final m = RegExp(
      r'^(\d{4})[/-](\d{1,2})[/-](\d{1,2})(?:[ T](\d{1,2}):(\d{1,2})(?::(\d{1,2}))?)?',
    ).firstMatch(raw.trim());
    if (m == null) return null;
    final y = int.tryParse(m.group(1) ?? '');
    final mo = int.tryParse(m.group(2) ?? '');
    final d = int.tryParse(m.group(3) ?? '');
    if (y == null || mo == null || d == null) return null;
    final h = int.tryParse(m.group(4) ?? '') ?? 0;
    final mi = int.tryParse(m.group(5) ?? '') ?? 0;
    final s = int.tryParse(m.group(6) ?? '') ?? 0;
    final dt = DateTime(y, mo, d, h, mi, s);
    if (dt.year != y || dt.month != mo || dt.day != d) return null;
    return dt.millisecondsSinceEpoch;
  }

  /// Windows 下 `File.absolute` 会带 `\\?\` 长路径前缀：去掉，便于展示与
  /// 交给资源管理器打开。
  static String _normalizePath(String p) {
    if (Platform.isWindows && p.startsWith(r'\\?\')) {
      return p.substring(4);
    }
    return p;
  }

  /// 数字文本：最多 4 位小数并去掉尾零（与 custom.csv 观感一致）。
  static String _num(double v) {
    if (v.isNaN || v.isInfinite) return '0';
    if (v == v.roundToDouble() && v.abs() < 1e15) return v.toInt().toString();
    var s = v.toStringAsFixed(4);
    s = s.replaceFirst(RegExp(r'0+$'), '');
    if (s.endsWith('.')) s = s.substring(0, s.length - 1);
    return s;
  }
}