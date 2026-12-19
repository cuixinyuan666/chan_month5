import 'dart:convert';
import 'dart:io';

import '../models/stock_name_map.dart';

/// 股票代码 → 中文名称：实时查询 + 本地缓存 + 内置兜底。
///
/// 实时接口用腾讯行情 JSON（UTF-8），只取名称字段；
/// 查不到或断网时由调用方回退缓存/内置表，不影响 K 线加载。
abstract final class StockNameService {
  static const cacheFileName = '.stock_name_cache.json';
  static const _timeout = Duration(seconds: 4);
  static const _quoteHost = 'web.ifzq.gtimg.cn';

  static String cachePath(String dataRoot) =>
      '$dataRoot${Platform.pathSeparator}$cacheFileName';

  /// 统一成纯 6 位代码；非 6 位（如 test）或非数字代码返回 null。
  static String? normalizeCode(String? code) {
    if (code == null) return null;
    var c = code.trim().toLowerCase();
    for (final p in ['sh', 'sz', 'bj']) {
      if (c.startsWith(p)) {
        c = c.substring(p.length);
        break;
      }
    }
    return RegExp(r'^\d{6}$').hasMatch(c) ? c : null;
  }

  /// 6 位 A 股代码 → 腾讯行情代码（带交易所前缀）。
  static String? quoteSymbol(String rawCode) {
    final code = normalizeCode(rawCode);
    if (code == null) return null;
    if (code.startsWith('92')) return 'bj$code';
    if (code.startsWith('6')) return 'sh$code';
    if (code.startsWith('0') || code.startsWith('3')) return 'sz$code';
    if (code.startsWith('4') || code.startsWith('8')) return 'bj$code';
    if (code.startsWith('9')) return 'sh$code';
    return null;
  }

  /// 内置兜底（老映射表）。
  static String? fallbackName(String? code) => StockNameMap.nameOf(code);

  /// 从腾讯行情 JSON 文本提取代码对应中文名。
  static String? parseNameFromJson(String body, String symbol) {
    try {
      return parseQuoteName(jsonDecode(body), symbol);
    } catch (_) {
      return null;
    }
  }

  /// 从已解析的腾讯行情 JSON 提取 `data[symbol].qt[symbol][1]`。
  static String? parseQuoteName(Object? decoded, String symbol) {
    if (decoded is! Map) return null;
    final data = decoded['data'];
    if (data is! Map) return null;
    final node = data[symbol];
    if (node is! Map) return null;
    final qt = node['qt'];
    if (qt is! Map) return null;
    final row = qt[symbol];
    if (row is! List || row.length < 2) return null;
    final raw = row[1];
    if (raw is! String) return null;
    final name = raw.trim();
    return name.isEmpty ? null : name;
  }

  /// 实时查询中文名；失败返回 null，不抛异常。
  static Future<String?> fetchName(String rawCode, {HttpClient? client}) async {
    final code = normalizeCode(rawCode);
    final symbol = code == null ? null : quoteSymbol(code);
    if (symbol == null) return null;
    final ownClient = client == null;
    final http = client ?? (HttpClient()..connectionTimeout = _timeout);
    try {
      final uri = Uri.https(_quoteHost, '/appstock/app/kline/kline', {
        'param': '$symbol,day,,,1',
      });
      final req = await http.getUrl(uri).timeout(_timeout);
      req.headers.set(HttpHeaders.userAgentHeader, 'Mozilla/5.0');
      final resp = await req.close().timeout(_timeout);
      if (resp.statusCode != 200) return null;
      final body = await utf8.decoder.bind(resp).join().timeout(_timeout);
      return parseNameFromJson(body, symbol);
    } catch (_) {
      return null;
    } finally {
      if (ownClient) http.close(force: true);
    }
  }

  /// 读取本地名称缓存；文件不存在或损坏返回空表。
  static Future<Map<String, String>> loadCache(String dataRoot) async {
    if (dataRoot.trim().isEmpty) return {};
    try {
      final f = File(cachePath(dataRoot));
      if (!await f.exists()) return {};
      final obj = jsonDecode(await f.readAsString());
      if (obj is! Map) return {};
      final out = <String, String>{};
      obj.forEach((k, v) {
        final code = normalizeCode('$k');
        final name = v is String ? v.trim() : '';
        if (code != null && name.isNotEmpty) out[code] = name;
      });
      return out;
    } catch (_) {
      return {};
    }
  }

  /// 写入本地名称缓存；失败不影响主流程。
  static Future<void> saveCache(
    String dataRoot,
    Map<String, String> names,
  ) async {
    if (dataRoot.trim().isEmpty || names.isEmpty) return;
    try {
      final dir = Directory(dataRoot);
      if (!await dir.exists()) await dir.create(recursive: true);
      final clean = <String, String>{};
      names.forEach((k, v) {
        final code = normalizeCode(k);
        final name = v.trim();
        if (code != null && name.isNotEmpty) clean[code] = name;
      });
      if (clean.isEmpty) return;
      await File(cachePath(dataRoot)).writeAsString(jsonEncode(clean));
    } catch (_) {}
  }
}
