import 'dart:async';
import 'dart:io';
import 'dart:isolate';

/// `.kline_cache/v2` 的容量预算与清理（仅管控 v2 派生缓存，不触碰用户数据）。
///
/// - 单 code / 全局按 CSV+meta 总大小做 LRU（按 mtime，命中读取会 touch mtime）；
/// - 清理超过 1 天的 `.tmp-*` 孤儿临时文件；
/// - 旧版本 `v{n}` 目录仅在 `.kline_cache` 下按版本号清理，不扫描外部目录。
abstract final class KlineCachePrune {
  static const int defaultPerCodeLimit = 64 * 1024 * 1024;
  static const int defaultGlobalLimit = 512 * 1024 * 1024;
  static const Duration orphanTempAge = Duration(days: 1);

  static final Map<String, Timer> _timers = {};
  static final Set<String> _running = {};

  static void schedulePrune(String dataRoot) {
    if (dataRoot.isEmpty) return;
    final rootPath = KlineCacheStoreV2Paths.cacheRoot(dataRoot);
    _timers.remove(rootPath)?.cancel();
    _timers[rootPath] = Timer(const Duration(seconds: 2), () async {
      _timers.remove(rootPath);
      if (_running.contains(rootPath)) return;
      _running.add(rootPath);
      try {
        await Isolate.run(
          () => pruneSync(
            dataRoot: dataRoot,
            perCodeLimit: defaultPerCodeLimit,
            globalLimit: defaultGlobalLimit,
            orphanTempAgeMs: orphanTempAge.inMilliseconds,
          ),
        );
      } catch (_) {
        // 清理是尽力而为，失败不影响主流程。
      } finally {
        _running.remove(rootPath);
      }
    });
  }

  static Future<void> prune({
    required String dataRoot,
    int perCodeLimit = defaultPerCodeLimit,
    int globalLimit = defaultGlobalLimit,
    DateTime? now,
  }) async {
    await Isolate.run(
      () => pruneSync(
        dataRoot: dataRoot,
        perCodeLimit: perCodeLimit,
        globalLimit: globalLimit,
        orphanTempAgeMs: orphanTempAge.inMilliseconds,
        nowMs: now?.millisecondsSinceEpoch,
      ),
    );
  }

  static void pruneSync({
    required String dataRoot,
    int perCodeLimit = defaultPerCodeLimit,
    int globalLimit = defaultGlobalLimit,
    int orphanTempAgeMs = 86400000,
    int? nowMs,
  }) {
    if (dataRoot.isEmpty) return;
    final sep = Platform.pathSeparator;
    final cacheRoot = '${dataRoot}${sep}.kline_cache';
    final cacheRootAbs = _abs(cacheRoot);
    if (!Directory(cacheRootAbs).existsSync()) return;
    final now = nowMs == null
        ? DateTime.now()
        : DateTime.fromMillisecondsSinceEpoch(nowMs);

    // 只清理 .kline_cache 下明确版本化的 v{n} 旧目录；不碰旧格式 <code> 目录。
    try {
      for (final entity in Directory(cacheRootAbs).listSync(followLinks: false)) {
        if (entity is! Directory) continue;
        final name = _baseName(entity.path);
        final match = RegExp(r'^v(\d+)$').firstMatch(name);
        final version = int.tryParse(match?.group(1) ?? '');
        if (version != null && version < 2) {
          _safeDeleteDir(entity, cacheRootAbs);
        }
      }
    } catch (_) {}

    final v2 = Directory('$cacheRootAbs${sep}v2');
    if (!v2.existsSync()) return;
    final v2Abs = _abs(v2.path);

    final entries = <_FileEntry>[];
    final tmpFiles = <File>[];
    try {
      for (final entity in v2.listSync(recursive: true, followLinks: false)) {
        if (entity is! File) continue;
        final st = entity.statSync();
        final name = _baseName(entity.path);
        if (name.contains('.tmp-')) {
          if (now.difference(st.modified).inMilliseconds >= orphanTempAgeMs) {
            tmpFiles.add(entity);
          }
          continue;
        }
        if (!name.endsWith('.csv')) continue;
        final meta = File('${entity.path}.meta.json');
        final metaSize = meta.existsSync() ? meta.statSync().size : 0;
        entries.add(_FileEntry(
          csv: entity,
          meta: meta,
          size: st.size + metaSize,
          modified: st.modified,
          group: entity.parent.path,
        ));
      }
    } catch (_) {
      return;
    }

    for (final f in tmpFiles) {
      _safeDeleteFile(f, v2Abs);
    }

    // 单 code 预算。
    final byGroup = <String, List<_FileEntry>>{};
    for (final e in entries) {
      byGroup.putIfAbsent(e.group, () => <_FileEntry>[]).add(e);
    }
    final removed = <String>{};
    for (final group in byGroup.values) {
      group.sort((a, b) => a.modified.compareTo(b.modified));
      var total = group.fold<int>(0, (s, e) => s + e.size);
      for (final e in group) {
        if (total <= perCodeLimit) break;
        if (_deleteEntry(e, v2Abs)) {
          removed.add(e.csv.path);
          total -= e.size;
        }
      }
    }

    // 全局预算。
    final remaining = entries
        .where((e) => !removed.contains(e.csv.path) && e.csv.existsSync())
        .toList()
      ..sort((a, b) => a.modified.compareTo(b.modified));
    var total = remaining.fold<int>(0, (s, e) => s + e.size);
    for (final e in remaining) {
      if (total <= globalLimit) break;
      if (_deleteEntry(e, v2Abs)) total -= e.size;
    }
  }

  static bool _deleteEntry(_FileEntry e, String rootAbs) {
    var ok = true;
    if (e.csv.existsSync()) {
      ok = _safeDeleteFile(e.csv, rootAbs) && ok;
    }
    if (e.meta.existsSync()) {
      ok = _safeDeleteFile(e.meta, rootAbs) && ok;
    }
    return ok;
  }

  static bool _safeDeleteFile(File f, String rootAbs) {
    try {
      final p = _abs(f.path);
      if (!_isInside(p, rootAbs)) return false;
      if (f.existsSync()) f.deleteSync();
      return true;
    } catch (_) {
      return false;
    }
  }

  static bool _safeDeleteDir(Directory d, String rootAbs) {
    try {
      final p = _abs(d.path);
      if (!_isInside(p, rootAbs)) return false;
      if (d.existsSync()) d.deleteSync(recursive: true);
      return true;
    } catch (_) {
      return false;
    }
  }

  static bool _isInside(String path, String rootAbs) {
    final sep = Platform.pathSeparator;
    final root = rootAbs.endsWith(sep) ? rootAbs : '$rootAbs$sep';
    return path != rootAbs && path.startsWith(root);
  }

  static String _abs(String p) {
    final abs = File(p).absolute.path;
    if (Platform.isWindows && abs.startsWith(r'\\?\')) {
      return abs.substring(4);
    }
    return abs;
  }

  static String _baseName(String path) =>
      path.split(Platform.pathSeparator).where((p) => p.isNotEmpty).last;
}

class _FileEntry {
  const _FileEntry({
    required this.csv,
    required this.meta,
    required this.size,
    required this.modified,
    required this.group,
  });

  final File csv;
  final File meta;
  final int size;
  final DateTime modified;
  final String group;
}

/// 只暴露路径计算，避免 prune 模块依赖 KlineCacheStore 的完整 API。
abstract final class KlineCacheStoreV2Paths {
  static String cacheRoot(String dataRoot) =>
      '$dataRoot${Platform.pathSeparator}.kline_cache';
}