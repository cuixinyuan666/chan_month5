import 'dart:async';
import 'dart:convert';
import 'dart:io';

import '../settings/cloud_cache_settings_store.dart';
import '../models/kline_bar.dart';

/// K 线缓存 GitHub 云同步的编排层：只负责「跑 python 脚本 + 解析单行 JSON」。
/// 真正的 git 口径在 `CHAN_RUST/scripts/cloud_cache_sync.py`，不在这里重写。
///
/// 设计要点：
/// - 上传失败静默：返回 outcome 给调用方写消息历史，绝不抛错阻断加载主流程。
/// - 取用端先 has 再 pull；本地已有且哈希一致时脚本返回 already_current，不重复写盘。
/// - proxy 来自设置页（本机 git 凭据复用），不硬编码端口。
abstract final class CloudCacheSyncService {
  static String? _repoRootCache;

  static String get repoRoot {
    if (_repoRootCache != null) return _repoRootCache!;
    final env = Platform.environment['CHAN_REPO_ROOT']?.trim() ?? '';
    if (env.isNotEmpty && Directory(env).existsSync()) {
      return _repoRootCache = env;
    }
    final dataEnv = Platform.environment['CHAN_DATA_ROOT']?.trim() ?? '';
    if (dataEnv.isNotEmpty) {
      final p = Directory(dataEnv).parent.path;
      if (p.isNotEmpty && p != dataEnv) return _repoRootCache = p;
    }
    var dir = Directory.current;
    for (var i = 0; i < 12; i++) {
      final sep = Platform.pathSeparator;
      if (Directory('${dir.path}${sep}CHAN_RUST').existsSync() &&
          Directory('${dir.path}${sep}a_Data').existsSync()) {
        return _repoRootCache = dir.path;
      }
      final parent = dir.parent;
      if (parent.path == dir.path) break;
      dir = parent;
    }
    return _repoRootCache = Directory.current.path;
  }

  static String get _sep => Platform.pathSeparator;
  static String get scriptPath =>
      '$repoRoot${_sep}CHAN_RUST${_sep}scripts${_sep}cloud_cache_sync.py';

  static List<String> _pythonCandidates() => [
        'python',
        'python3',
        r'C:\Python313\python.exe',
        r'C:\Python312\python.exe',
        r'C:\Python311\python.exe',
      ];

  static bool get available => File(scriptPath).existsSync();

  static Future<CloudCacheOutcome> _run({
    required String action,
    required String filePath,
    required CloudCacheSettings settings,
  }) async {
    if (!available) {
      return CloudCacheOutcome(
        ok: false,
        state: 'script_missing',
        message: '找不到云同步脚本：$scriptPath',
      );
    }
    final args = <String>[
      scriptPath,
      action,
      '--repo', repoRoot,
      '--file', filePath,
      '--proxy', settings.proxy.trim(),
    ];
    Exception? lastErr;
    for (final exe in _pythonCandidates()) {
      try {
        final result = await Process.run(exe, args,
            workingDirectory: repoRoot, runInShell: false);
        final out = result.stdout.toString().trim();
        if (out.isNotEmpty) {
          final line = out.split('\n').lastWhere(
                (l) => l.trim().startsWith('{'),
                orElse: () => '',
              );
          if (line.isNotEmpty) {
            final m = jsonDecode(line) as Map<String, dynamic>;
            return CloudCacheOutcome(
              ok: m['ok'] == true,
              state: (m['state'] as String?) ?? '',
              rel: (m['rel'] as String?) ?? '',
              sha256: (m['sha256'] as String?) ?? '',
              message: (m['error'] as String?) ?? '',
            );
          }
        }
        return CloudCacheOutcome(
          ok: false,
          state: 'bad_output',
          message: result.stderr.toString().trim().isEmpty
              ? '云同步脚本无有效输出'
              : result.stderr.toString().trim().substring(
                    0,
                    result.stderr.toString().trim().length.clamp(0, 300),
                  ),
        );
      } catch (e) {
        lastErr = e is Exception ? e : Exception('$e');
        continue;
      }
    }
    return CloudCacheOutcome(
      ok: false,
      state: 'spawn_failed',
      message: '无法启动 python：${lastErr ?? '未知错误'}',
    );
  }

  /// 上传一份缓存（去重由脚本负责）。
  static Future<CloudCacheOutcome> push({
    required String filePath,
    required CloudCacheSettings settings,
  }) =>
      _run(action: 'push', filePath: filePath, settings: settings);

  /// 下载一份缓存到本地（若远端不存在返回 state=absent）。
  static Future<CloudCacheOutcome> pull({
    required String filePath,
    required CloudCacheSettings settings,
  }) =>
      _run(action: 'pull', filePath: filePath, settings: settings);

  /// 仅查询远端是否存在该缓存。
  static Future<CloudCacheOutcome> has({
    required String filePath,
    required CloudCacheSettings settings,
  }) =>
      _run(action: 'has', filePath: filePath, settings: settings);

  /// 读取一份云同步下来的 6 列 CSV 缓存（time,open,high,low,close,volume）。
  /// 与 KlineCacheStore 写出的格式完全对应；返回按时间升序、idx 重排的 bars。
  static List<KlineBar> parseCacheCsv(String text) {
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
}

class CloudCacheOutcome {
  const CloudCacheOutcome({
    required this.ok,
    required this.state,
    this.rel = '',
    this.sha256 = '',
    this.message = '',
  });

  final bool ok;
  final String state;
  final String rel;
  final String sha256;
  final String message;

  bool get uploaded => ok && state == 'uploaded';
  bool get skipped => ok && state == 'skipped';
  bool get downloaded => ok && state == 'downloaded';
  bool get absent => ok && state == 'absent';
  bool get alreadyCurrent => ok && state == 'already_current';
}
