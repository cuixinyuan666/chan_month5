import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';

import '../models/kline_bar.dart';
import 'kline_cache_store.dart';

/// 筹码全历史底座缓存（不参与主图加载命中，只给筹码口径当底座）。
///
/// v2 路径：`<dataRoot>/.kline_cache/v2/<code>/chip_base_<period>.csv`
/// 同目录同名 `.meta.json` 保存口径标识、根数、首尾时间与 SHA-256；
/// 写入走临时文件 + 原子 rename，读取校验失败按未命中处理。
/// 内容与普通 K 线缓存一致：`time,open,high,low,close,volume`。
abstract final class ChipBaseCacheStore {
  static const int formatVersion = 2;

  static String pathFor({
    required String dataRoot,
    required String code,
    required String period,
  }) =>
      '$dataRoot${Platform.pathSeparator}.kline_cache${Platform.pathSeparator}v2'
      '${Platform.pathSeparator}$code${Platform.pathSeparator}'
      'chip_base_$period.csv';

  static String metaPathFor(String csvPath) => '$csvPath.meta.json';

  /// [requireFresh]=true 时超过 [maxAge]、未收盘尾部或元数据不合法都当没有；
  /// false 时允许拿旧的已校验缓存兜底。
  static Future<List<KlineBar>?> read({
    required String dataRoot,
    required String code,
    required String period,
    bool requireFresh = true,
    Duration maxAge = const Duration(hours: 12),
  }) async {
    if (dataRoot.isEmpty || code.isEmpty || period.isEmpty) return null;
    try {
      final path = pathFor(dataRoot: dataRoot, code: code, period: period);
      final metaFile = File(metaPathFor(path));
      if (!await metaFile.exists()) return null;
      final rawMeta = jsonDecode(await metaFile.readAsString());
      if (rawMeta is! Map) return null;
      final meta = Map<String, dynamic>.from(rawMeta);
      if ((meta['format_version'] as num?)?.toInt() != formatVersion) {
        return null;
      }
      if (meta['code'] != code || meta['period'] != period) return null;
      final csv = File(path);
      if (!await csv.exists()) return null;
      if (requireFresh) {
        final st = await csv.stat();
        if (DateTime.now().difference(st.modified) > maxAge) return null;
        if (meta['last_bar_closed'] != true) return null;
      }
      final bytes = await csv.readAsBytes();
      if (sha256.convert(bytes).toString() != meta['csv_sha256']) return null;
      final bars = KlineCacheStore.parseCsv(utf8.decode(bytes));
      if (bars.isEmpty) return null;
      if ((meta['bar_count'] as num?)?.toInt() != bars.length) return null;
      if (meta['actual_begin'] != bars.first.timeText ||
          meta['actual_end'] != bars.last.timeText) {
        return null;
      }
      return bars;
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
    final path = pathFor(dataRoot: dataRoot, code: code, period: period);
    final metaPath = metaPathFor(path);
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
    final csvText = buf.toString();
    final bytes = utf8.encode(csvText);
    final lastDt = KlineCacheStore.parseTimeMs(bars.last.timeText);
    final closed =
        lastDt == null ? false : KlineCacheStore.isLastBarClosed(lastDt, period: period);
    final metaText = const JsonEncoder.withIndent('  ').convert(<String, Object?>{
      'format_version': formatVersion,
      'code': code,
      'period': period,
      'actual_begin': bars.first.timeText,
      'actual_end': bars.last.timeText,
      'bar_count': bars.length,
      'last_bar_closed': closed,
      'written_at': DateTime.now().toIso8601String(),
      'csv_sha256': sha256.convert(bytes).toString(),
    });
    final nonce = '$pid-${DateTime.now().microsecondsSinceEpoch}';
    final csvTmp = File('$path.tmp-$nonce');
    final metaTmp = File('$metaPath.tmp-$nonce');
    try {
      final csvFile = File(path);
      final metaFile = File(metaPath);
      await csvFile.parent.create(recursive: true);
      await csvTmp.writeAsBytes(bytes, flush: true);
      await metaTmp.writeAsString(metaText, flush: true);
      if (await metaFile.exists()) await metaFile.delete();
      if (await csvFile.exists()) await csvFile.delete();
      await csvTmp.rename(path);
      await metaTmp.rename(metaPath);
    } catch (_) {
      for (final f in [csvTmp, metaTmp]) {
        try {
          if (await f.exists()) await f.delete();
        } catch (_) {}
      }
    }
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