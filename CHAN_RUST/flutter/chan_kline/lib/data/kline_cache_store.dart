import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';

import '../models/kline_bar.dart';

/// 请求命中 v2 原始 K 线缓存后的结果。
///
/// [coversRequest] 为 true 时 [bars] 已覆盖请求区间，可直接使用；
/// 为 false 时 [bars] 是同一请求起点的已收盘前缀，需要补拉尾部再拼接。
class KlineCacheLookup {
  const KlineCacheLookup({
    required this.bars,
    required this.csvPath,
    required this.coversRequest,
    required this.actualBegin,
    required this.actualEnd,
    required this.requestedBegin,
    required this.requestedEnd,
  });

  final List<KlineBar> bars;
  final String csvPath;
  final bool coversRequest;
  final String actualBegin;
  final String actualEnd;
  final String requestedBegin;
  final String requestedEnd;
}

/// 行情加载结果的 CSV 缓存（随仓库提交，供多设备加载复用）。
///
/// v2 路径：`<dataRoot>/.kline_cache/v2/<code>/<identity>__<rangeToken>.csv`
/// 同目录同名 `.meta.json` 保存身份、实际数据首尾、根数、收盘状态与 SHA-256。
///
/// 口径（2026-12-22）：
/// - 缓存身份包含 code / period / tickSource / quoteMode / firstNTicks /
///   firstNBars / fullHistory；
/// - 普通区间按实际数据首尾记账；fullHistory 使用 `full` 标记；firstN 使用
///   `firstN` 标记；全量请求默认不读缓存，保证拉取到最新交易日；
/// - 读取必须校验元数据、参数与 CSV 校验值，未收盘尾部整份视为未命中；
/// - 写入走临时文件 + 原子 rename；任何失败静默降级为重新拉取。
abstract final class KlineCacheStore {
  static const int formatVersion = 2;
  static const String _rootName = '.kline_cache';

  static String _sep() => Platform.pathSeparator;

  static String v2RootFor(String dataRoot) =>
      '$dataRoot${_sep()}$_rootName${_sep()}v$formatVersion';

  static String v2CodeDirFor({
    required String dataRoot,
    required String code,
  }) => '${v2RootFor(dataRoot)}${_sep()}$code';

  static String identityPrefix({
    required String period,
    required String tickSource,
    required String quoteMode,
    required int firstNTicks,
    required int firstNBars,
  }) {
    final p = _token(period);
    final src = _token(tickSource);
    final mode = _token(quoteMode);
    return '${p}__src-${src}__mode-${mode}'
        '__ft-${firstNTicks}__fb-${firstNBars}';
  }

  /// 时间文本转纯数字戳：`2024/01/01 09:30:00` → `20240101093000`。
  static String stamp(String timeText) {
    final digits = timeText.replaceAll(RegExp(r'[^0-9]'), '');
    return digits.isEmpty ? 'unknown' : digits;
  }

  /// 全量 / firstN 使用语义 token，普通区间使用实际数据首尾 stamp。
  static String rangeTokenFor({
    required bool fullHistory,
    required int firstNTicks,
    required int firstNBars,
    required String actualBegin,
    required String actualEnd,
  }) {
    if (fullHistory) return 'full';
    if (firstNTicks > 0 || firstNBars > 0) return 'firstN';
    return '${stamp(actualBegin)}_${stamp(actualEnd)}';
  }

  static String pathFor({
    required String dataRoot,
    required String code,
    required String period,
    required String tickSource,
    required String quoteMode,
    required int firstNTicks,
    required int firstNBars,
    required String rangeToken,
  }) {
    final prefix = identityPrefix(
      period: period,
      tickSource: tickSource,
      quoteMode: quoteMode,
      firstNTicks: firstNTicks,
      firstNBars: firstNBars,
    );
    return '${v2CodeDirFor(dataRoot: dataRoot, code: code)}'
        '${_sep()}${prefix}__$rangeToken.csv';
  }

  static String metaPathFor(String csvPath) => '$csvPath.meta.json';

  static String _token(String raw) {
    final cleaned = raw.trim().replaceAll(RegExp(r'[^A-Za-z0-9._-]'), '_');
    return cleaned.isEmpty ? 'unknown' : cleaned;
  }

  /// 日线及更高周期按自然日判断；分笔与分钟/小时周期按精确时间判断。
  static bool _isIntradayPeriod(String period) =>
      period == 'tick' || RegExp(r'^\d+(m|h)$').hasMatch(period);

  static DateTime? parseTimeMs(String raw) {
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
    return dt;
  }

  static int? _parseTimeMs(String raw) =>
      parseTimeMs(raw)?.millisecondsSinceEpoch;

  /// 最后一根 K 是否已经收盘。A 股按 15:05（留缓冲）视为收盘完成。
  static bool isLastBarClosed(
    DateTime lastBarTime, {
    DateTime? now,
    String period = '1d',
  }) {
    final n = now ?? DateTime.now();
    final lastDate = DateTime(lastBarTime.year, lastBarTime.month, lastBarTime.day);
    final today = DateTime(n.year, n.month, n.day);
    if (lastDate.isBefore(today)) return true;
    if (lastDate.isAfter(today)) return false;
    if (_isIntradayPeriod(period) && lastBarTime.isAfter(n)) return false;
    final close = DateTime(n.year, n.month, n.day, 15, 5);
    return !n.isBefore(close);
  }

  static String _buildCsv(List<KlineBar> bars) {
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
    return buf.toString();
  }

  /// 写 v2 缓存；成功返回 CSV 绝对路径，失败返回 null（不阻断主流程）。
  static Future<String?> write({
    required String dataRoot,
    required String code,
    required String period,
    required String tickSource,
    required String quoteMode,
    required int firstNTicks,
    required int firstNBars,
    required bool fullHistory,
    required String requestedBegin,
    required String requestedEnd,
    required List<KlineBar> bars,
    DateTime? now,
    bool? lastBarClosed,
  }) async {
    if (dataRoot.isEmpty || code.isEmpty || period.isEmpty || bars.isEmpty) {
      return null;
    }
    final actualBegin = bars.first.timeText;
    final actualEnd = bars.last.timeText;
    final token = rangeTokenFor(
      fullHistory: fullHistory,
      firstNTicks: firstNTicks,
      firstNBars: firstNBars,
      actualBegin: actualBegin,
      actualEnd: actualEnd,
    );
    final csvPath = pathFor(
      dataRoot: dataRoot,
      code: code,
      period: period,
      tickSource: tickSource,
      quoteMode: quoteMode,
      firstNTicks: firstNTicks,
      firstNBars: firstNBars,
      rangeToken: token,
    );
    final metaPath = metaPathFor(csvPath);
    final csvText = _buildCsv(bars);
    final csvBytes = utf8.encode(csvText);
    final digest = sha256.convert(csvBytes).toString();
    final lastDt = parseTimeMs(actualEnd);
    final closed = lastBarClosed ??
        (lastDt == null
            ? false
            : isLastBarClosed(lastDt, now: now, period: period));
    final meta = <String, Object?>{
      'format_version': formatVersion,
      'code': code,
      'period': period,
      'tick_source': tickSource,
      'quote_mode': quoteMode,
      'first_n_ticks': firstNTicks,
      'first_n_bars': firstNBars,
      'full_history': fullHistory,
      'requested_begin': requestedBegin,
      'requested_end': requestedEnd,
      'actual_begin': actualBegin,
      'actual_end': actualEnd,
      'bar_count': bars.length,
      'last_bar_closed': closed,
      'written_at': (now ?? DateTime.now()).toIso8601String(),
      'csv_sha256': digest,
    };
    final metaText = const JsonEncoder.withIndent('  ').convert(meta);

    final nonce =
        '$pid-${DateTime.now().microsecondsSinceEpoch}-${bars.length}';
    final csvTmp = File('$csvPath.tmp-$nonce');
    final metaTmp = File('$metaPath.tmp-$nonce');
    try {
      final csvFile = File(csvPath);
      final metaFile = File(metaPath);
      await csvFile.parent.create(recursive: true);
      await csvTmp.writeAsBytes(csvBytes, flush: true);
      await metaTmp.writeAsString(metaText, flush: true);
      // 先让旧 meta 失效，再替换 CSV，最后落 meta：读取方以 meta 存在且
      // SHA-256 匹配作为“数据完整落盘”的唯一信号。
      if (await metaFile.exists()) await metaFile.delete();
      if (await csvFile.exists()) await csvFile.delete();
      await csvTmp.rename(csvPath);
      await metaTmp.rename(metaPath);
      return _normalizePath(csvFile.absolute.path);
    } catch (_) {
      for (final f in [csvTmp, metaTmp]) {
        try {
          if (await f.exists()) await f.delete();
        } catch (_) {}
      }
      return null;
    }
  }

  /// 读取并校验 v2 缓存：[csvPath] 必须存在同名 `.meta.json` 且 SHA-256、
  /// 根数、首尾时间全部一致；未收盘尾部按未命中处理。
  static Future<({List<KlineBar> bars, Map<String, dynamic> meta})?>
      readVerified(String csvPath, {bool requireClosed = true}) async {
    try {
      final metaFile = File(metaPathFor(csvPath));
      if (!await metaFile.exists()) return null;
      final rawMeta = jsonDecode(await metaFile.readAsString());
      if (rawMeta is! Map) return null;
      final meta = Map<String, dynamic>.from(rawMeta);
      if ((meta['format_version'] as num?)?.toInt() != formatVersion) {
        return null;
      }
      if (requireClosed && meta['last_bar_closed'] != true) return null;
      final csv = File(csvPath);
      if (!await csv.exists()) return null;
      final bytes = await csv.readAsBytes();
      final digest = sha256.convert(bytes).toString();
      if (meta['csv_sha256'] != digest) return null;
      final bars = parseCsv(utf8.decode(bytes));
      if (bars.isEmpty) return null;
      final expectedCount = (meta['bar_count'] as num?)?.toInt();
      if (expectedCount != bars.length) return null;
      if (meta['actual_begin'] != bars.first.timeText ||
          meta['actual_end'] != bars.last.timeText) {
        return null;
      }
      return (bars: bars, meta: meta);
    } catch (_) {
      return null;
    }
  }

  static bool _identityMatches(
    Map<String, dynamic> meta, {
    required String code,
    required String period,
    required String tickSource,
    required String quoteMode,
    required int firstNTicks,
    required int firstNBars,
    required bool fullHistory,
  }) {
    return meta['code'] == code &&
        meta['period'] == period &&
        meta['tick_source'] == tickSource &&
        meta['quote_mode'] == quoteMode &&
        (meta['first_n_ticks'] as num?)?.toInt() == firstNTicks &&
        (meta['first_n_bars'] as num?)?.toInt() == firstNBars &&
        meta['full_history'] == fullHistory;
  }

  static bool _sameRequestedBegin(
    String cachedBegin,
    String requestBegin,
    String period,
  ) {
    final a = parseTimeMs(cachedBegin);
    final b = parseTimeMs(requestBegin);
    if (a == null || b == null) return cachedBegin.trim() == requestBegin.trim();
    if (_isIntradayPeriod(period)) {
      return a.millisecondsSinceEpoch == b.millisecondsSinceEpoch;
    }
    return a.year == b.year && a.month == b.month && a.day == b.day;
  }

  static int _endCompare(String cachedEnd, String requestEnd, String period) {
    final a = parseTimeMs(cachedEnd);
    final b = parseTimeMs(requestEnd);
    if (a == null || b == null) return cachedEnd.compareTo(requestEnd);
    if (_isIntradayPeriod(period)) {
      return a.compareTo(b);
    }
    final da = DateTime(a.year, a.month, a.day);
    final db = DateTime(b.year, b.month, b.day);
    return da.compareTo(db);
  }

  static List<KlineBar> _sliceBars(
    List<KlineBar> bars,
    String requestBegin,
    String requestEnd,
    String period,
  ) {
    final reqB = parseTimeMs(requestBegin);
    final reqE = parseTimeMs(requestEnd);
    if (reqB == null || reqE == null) return const [];
    final intraday = _isIntradayPeriod(period);
    final out = <KlineBar>[];
    for (final b in bars) {
      final t = DateTime.fromMillisecondsSinceEpoch(b.timeMs);
      final bool afterBegin;
      final bool beforeEnd;
      if (intraday) {
        afterBegin = !t.isBefore(reqB);
        beforeEnd = !t.isAfter(reqE);
      } else {
        final d = DateTime(t.year, t.month, t.day);
        afterBegin = !d.isBefore(DateTime(reqB.year, reqB.month, reqB.day));
        beforeEnd = !d.isAfter(DateTime(reqE.year, reqE.month, reqE.day));
      }
      if (afterBegin && beforeEnd) out.add(b);
    }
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
        metrics: b.metrics,
      );
    }
    return out;
  }

  static Future<void> _touch(String csvPath) async {
    try {
      final now = DateTime.now();
      await File(csvPath).setLastModified(now);
      final meta = File(metaPathFor(csvPath));
      if (await meta.exists()) await meta.setLastModified(now);
    } catch (_) {}
  }

  /// 按本次请求身份查找可复用缓存。
  ///
  /// - fullHistory 永远返回 null（全量必须重新拉取最新交易日）；
  /// - firstN 精确命中 canonical token；
  /// - 普通区间只复用“请求起点相同”的缓存：覆盖请求终点则切片返回；
  ///   若为日线且缓存终点更早，则返回已收盘前缀供调用方补拉尾部。
  static Future<KlineCacheLookup?> lookup({
    required String dataRoot,
    required String code,
    required String period,
    required String tickSource,
    required String quoteMode,
    required int firstNTicks,
    required int firstNBars,
    required bool fullHistory,
    required String requestedBegin,
    required String requestedEnd,
  }) async {
    if (dataRoot.isEmpty || code.isEmpty || period.isEmpty) return null;
    // 全量固定 token 会跨交易日陈旧；全量请求始终走在线拉取。
    if (fullHistory) return null;
    try {
      if (firstNTicks > 0 || firstNBars > 0) {
        final path = pathFor(
          dataRoot: dataRoot,
          code: code,
          period: period,
          tickSource: tickSource,
          quoteMode: quoteMode,
          firstNTicks: firstNTicks,
          firstNBars: firstNBars,
          rangeToken: 'firstN',
        );
        final entry = await readVerified(path);
        if (entry == null) return null;
        if (!_identityMatches(
          entry.meta,
          code: code,
          period: period,
          tickSource: tickSource,
          quoteMode: quoteMode,
          firstNTicks: firstNTicks,
          firstNBars: firstNBars,
          fullHistory: fullHistory,
        )) {
          return null;
        }
        await _touch(path);
        return KlineCacheLookup(
          bars: entry.bars,
          csvPath: _normalizePath(File(path).absolute.path),
          coversRequest: true,
          actualBegin: entry.meta['actual_begin'] as String? ?? '',
          actualEnd: entry.meta['actual_end'] as String? ?? '',
          requestedBegin: requestedBegin,
          requestedEnd: requestedEnd,
        );
      }

      final dir = Directory(v2CodeDirFor(dataRoot: dataRoot, code: code));
      if (!await dir.exists()) return null;
      final prefix = identityPrefix(
        period: period,
        tickSource: tickSource,
        quoteMode: quoteMode,
        firstNTicks: firstNTicks,
        firstNBars: firstNBars,
      );
      KlineCacheLookup? extensionBest;
      int? extensionBestMs;
      final entities = await dir.list(followLinks: false).toList();
      for (final entity in entities) {
        if (entity is! File) continue;
        final name = entity.uri.pathSegments.last;
        if (!name.startsWith('${prefix}__') || !name.endsWith('.csv')) {
          continue;
        }
        final entry = await readVerified(entity.path);
        if (entry == null) continue;
        final meta = entry.meta;
        if (!_identityMatches(
          meta,
          code: code,
          period: period,
          tickSource: tickSource,
          quoteMode: quoteMode,
          firstNTicks: firstNTicks,
          firstNBars: firstNBars,
          fullHistory: fullHistory,
        )) {
          continue;
        }
        final cachedReqBegin = meta['requested_begin'] as String? ?? '';
        final actualEnd = meta['actual_end'] as String? ?? '';
        if (!_sameRequestedBegin(cachedReqBegin, requestedBegin, period)) {
          continue;
        }
        final cmp = _endCompare(actualEnd, requestedEnd, period);
        if (cmp >= 0) {
          final sliced = _sliceBars(
            entry.bars,
            requestedBegin,
            requestedEnd,
            period,
          );
          if (sliced.isEmpty) continue;
          await _touch(entity.path);
          return KlineCacheLookup(
            bars: sliced,
            csvPath: _normalizePath(entity.absolute.path),
            coversRequest: true,
            actualBegin: sliced.first.timeText,
            actualEnd: sliced.last.timeText,
            requestedBegin: requestedBegin,
            requestedEnd: requestedEnd,
          );
        }
        // 只有日线做向后增量续拉；其它周期直接回退完整拉取，避免聚合边界失真。
        if (period != '1d') continue;
        final endMs = _parseTimeMs(actualEnd);
        if (endMs == null) continue;
        if (extensionBestMs == null || endMs > extensionBestMs) {
          extensionBestMs = endMs;
          extensionBest = KlineCacheLookup(
            bars: entry.bars,
            csvPath: _normalizePath(entity.absolute.path),
            coversRequest: false,
            actualBegin: meta['actual_begin'] as String? ?? '',
            actualEnd: actualEnd,
            requestedBegin: requestedBegin,
            requestedEnd: requestedEnd,
          );
        }
      }
      if (extensionBest != null) await _touch(extensionBest.csvPath);
      return extensionBest;
    } catch (_) {
      return null;
    }
  }

  /// 读取任意 CSV 文件（测试/fixture 兼容入口）。不校验 sidecar；
  /// 业务缓存读取必须走 [lookup] 或 [readVerified]。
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