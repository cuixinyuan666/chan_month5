import 'dart:io';

import '../models/kline_bar.dart';

/// 行情加载结果的 CSV 缓存副本（可查、可手工核对，不参与加载命中）。
///
/// 路径：`<dataRoot>/.kline_cache/<code>/<period>_<beginStamp>_<endStamp>.csv`
/// 例：`a_Data/.kline_cache/002269/1d_20240101093000_20241231150000.csv`
///
/// 文件格式与 `a_Data/test/custom.1m.csv` 一致：`time,open,high,low,close,volume`。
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
