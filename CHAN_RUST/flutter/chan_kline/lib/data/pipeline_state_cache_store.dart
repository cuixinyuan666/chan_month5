import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:isolate';

import 'package:crypto/crypto.dart';

import '../bridge/chan_ffi_abi.dart';
import '../models/kline_bar.dart';

/// On-device cache for exact Rust pipeline prefixes.
///
/// The cache key includes every input bar and the structural options. Files only
/// contain a PipelineState that ends at the filename's bar count; callers must
/// choose a checkpoint at or before the requested as-of count.
class PipelineStateCacheStore {
  PipelineStateCacheStore._(this.rootDirectory, this.directory, this.dataKey);

  static const int formatVersion = 3;
  static const int targetCheckpointInterval = 200;
  static const int maxBytesPerDataset = 256 * 1024 * 1024;
  static const int maxBytesAcrossDatasets = 512 * 1024 * 1024;
  static const Duration _orphanTempAge = Duration(days: 1);
  static final Map<String, Timer> _pruneTimers = {};
  static final Set<String> _pruningRoots = {};

  final Directory rootDirectory;
  final Directory directory;
  final String dataKey;

  static PipelineStateCacheStore forDataset({
    required String dataRoot,
    required String code,
    required String period,
    required List<KlineBar> bars,
    required bool truncationCheck,
    required bool earlyDynamicUnit,
    required bool preFirstHighHigh,
  }) {
    final signature = <String, Object?>{
      'format_version': formatVersion,
      'ffi_abi': kChanFfiAbiVersion,
      'code': code,
      'period': period,
      'truncation_check': truncationCheck,
      'early_dynamic_unit': earlyDynamicUnit,
      'pre_first_high_high': preFirstHighHigh,
      'bars': bars
          .map(
            (bar) => <String, Object?>{
              'idx': bar.idx,
              'time_ms': bar.timeMs,
              'time_text': bar.timeText,
              'open': bar.open,
              'high': bar.high,
              'low': bar.low,
              'close': bar.close,
              'volume': bar.volume,
              'amount': bar.amount,
              // Rust's crosshair feature can consume tick-count/bin metrics.
              'metrics': bar.metrics,
            },
          )
          .toList(growable: false),
    };
    final key = sha256.convert(utf8.encode(jsonEncode(signature))).toString();
    final rootPath = <String>[
      dataRoot,
      '.chan_pipeline_cache',
    ].join(Platform.pathSeparator);
    final path = <String>[
      rootPath,
      'v$formatVersion',
      key,
    ].join(Platform.pathSeparator);
    final store = PipelineStateCacheStore._(
      Directory(rootPath),
      Directory(path),
      key,
    );
    store.schedulePrune();
    return store;
  }

  String pathForLength(int length) =>
      '${directory.path}${Platform.pathSeparator}state_${length.toString().padLeft(10, '0')}.json.gz';

  bool hasStateAtLength(int length) => File(pathForLength(length)).existsSync();

  /// 长历史加密检查点：按固定根数间距（上限 200 根）保存，避免按 8 等分
  /// 时万根日线一次重放上千根。短序列保持稀疏，仅留末态。
  int checkpointIntervalFor(int datasetLength) {
    final even = (datasetLength + 7) ~/ 8;
    if (even <= 0) return 1;
    return even < targetCheckpointInterval ? even : targetCheckpointInterval;
  }

  /// Keep an evenly spaced set across a full dataset plus the final state.
  /// Short series only keep the final state to avoid one disk write per bar.
  bool shouldCheckpoint(int length, int datasetLength) {
    if (length <= 0 || datasetLength <= 0 || length > datasetLength) {
      return false;
    }
    if (length == datasetLength) return true;
    if (datasetLength < 256) return false;
    final interval = checkpointIntervalFor(datasetLength);
    return length % interval == 0;
  }

  /// Next sparse checkpoint length strictly after [afterLen] and below [maxLen].
  /// Used by batched replay so intermediate checkpoints are still produced.
  int? nextCheckpointAfter(int afterLen, int maxLen, int datasetLength) {
    if (maxLen <= afterLen || datasetLength < 256) return null;
    final interval = checkpointIntervalFor(datasetLength);
    if (interval <= 0) return null;
    var next = ((afterLen ~/ interval) + 1) * interval;
    if (next <= afterLen) next += interval;
    if (next <= maxLen && next < datasetLength) return next;
    return null;
  }

  /// Candidate state files in descending length order, never later than [maxLen].
  List<File> stateFilesAtMost(int maxLen) {
    if (!directory.existsSync()) return const [];
    final candidates = <({File file, int len, DateTime modified})>[];
    try {
      for (final entity in directory.listSync(followLinks: false)) {
        if (entity is! File) continue;
        final name = entity.uri.pathSegments.last;
        final match = RegExp(r'^state_(\d+)\.json\.gz$').firstMatch(name);
        if (match == null) continue;
        final len = int.tryParse(match.group(1) ?? '');
        if (len == null || len <= 0 || len > maxLen) continue;
        candidates.add((
          file: entity,
          len: len,
          modified: entity.statSync().modified,
        ));
      }
    } catch (_) {
      return const [];
    }
    candidates.sort((a, b) {
      final byLen = b.len.compareTo(a.len);
      return byLen != 0 ? byLen : b.modified.compareTo(a.modified);
    });
    return candidates.map((item) => item.file).toList(growable: false);
  }

  /// Schedule global cache maintenance outside the UI isolate. The root has a
  /// total byte budget across data fingerprints, and stale temporary files are
  /// removed after one day so an interrupted write cannot accumulate forever.
  void schedulePrune() {
    final rootPath = rootDirectory.absolute.path;
    _pruneTimers.remove(rootPath)?.cancel();
    _pruneTimers[rootPath] = Timer(const Duration(seconds: 2), () async {
      _pruneTimers.remove(rootPath);
      if (_pruningRoots.contains(rootPath)) {
        schedulePrune();
        return;
      }
      _pruningRoots.add(rootPath);
      try {
        await Isolate.run(
          () => _prunePipelineCacheRoot(
            rootPath,
            maxBytesPerDataset,
            maxBytesAcrossDatasets,
            formatVersion,
            _orphanTempAge.inMilliseconds,
          ),
        );
      } catch (_) {
        // Pruning is best effort; cache read/write failures are non-fatal.
      } finally {
        _pruningRoots.remove(rootPath);
      }
    });
  }

  void remove(File file) {
    try {
      final root = directory.absolute.path;
      final candidate = file.absolute.path;
      if ((candidate == root ||
              candidate.startsWith('$root${Platform.pathSeparator}')) &&
          file.existsSync()) {
        file.deleteSync();
      }
    } catch (_) {}
  }
}

void _prunePipelineCacheRoot(
  String rootPath,
  int perDatasetLimit,
  int globalLimit,
  int currentVersion,
  int orphanTempAgeMs,
) {
  final root = Directory(rootPath);
  if (!root.existsSync()) return;
  final now = DateTime.now();

  // Old format directories can no longer be restored; remove only versioned
  // cache directories directly under this app-owned root.
  try {
    for (final entity in root.listSync(followLinks: false)) {
      if (entity is! Directory) continue;
      final name = entity.path
          .split(Platform.pathSeparator)
          .where((part) => part.isNotEmpty)
          .last;
      final match = RegExp(r'^v(\d+)$').firstMatch(name);
      final version = int.tryParse(match?.group(1) ?? '');
      if (version != null && version < currentVersion) {
        entity.deleteSync(recursive: true);
      }
    }
  } catch (_) {}

  final files = <({File file, int size, DateTime modified, String group})>[];
  try {
    for (final entity in root.listSync(recursive: true, followLinks: false)) {
      if (entity is! File) continue;
      final stat = entity.statSync();
      final name = entity.uri.pathSegments.last;
      if (name.contains('.tmp-')) {
        if (now.difference(stat.modified).inMilliseconds >= orphanTempAgeMs) {
          try {
            entity.deleteSync();
          } catch (_) {}
        }
        continue;
      }
      if (!RegExp(r'^state_\d+\.json\.gz$').hasMatch(name)) continue;
      files.add((
        file: entity,
        size: stat.size,
        modified: stat.modified,
        group: entity.parent.path,
      ));
    }
  } catch (_) {
    return;
  }

  final byDataset = <String, List<int>>{};
  for (var i = 0; i < files.length; i++) {
    byDataset.putIfAbsent(files[i].group, () => <int>[]).add(i);
  }
  final deleted = <String>{};
  for (final indices in byDataset.values) {
    indices.sort((a, b) => files[a].modified.compareTo(files[b].modified));
    var total = indices.fold<int>(0, (sum, i) => sum + files[i].size);
    while (total > perDatasetLimit && indices.length > 1) {
      final index = indices.removeAt(0);
      final entry = files[index];
      try {
        entry.file.deleteSync();
        deleted.add(entry.file.path);
        total -= entry.size;
      } catch (_) {}
    }
  }

  final remaining = <int>[];
  for (var i = 0; i < files.length; i++) {
    if (!deleted.contains(files[i].file.path) && files[i].file.existsSync()) {
      remaining.add(i);
    }
  }
  remaining.sort((a, b) => files[a].modified.compareTo(files[b].modified));
  var total = remaining.fold<int>(0, (sum, i) => sum + files[i].size);
  while (total > globalLimit && remaining.isNotEmpty) {
    final index = remaining.removeAt(0);
    final entry = files[index];
    try {
      entry.file.deleteSync();
      total -= entry.size;
    } catch (_) {}
  }

  // Remove empty hash/version directories left behind by LRU eviction.
  try {
    final dirs =
        root
            .listSync(recursive: true, followLinks: false)
            .whereType<Directory>()
            .toList()
          ..sort((a, b) => b.path.length.compareTo(a.path.length));
    for (final dir in dirs) {
      try {
        if (dir.existsSync() && dir.listSync(followLinks: false).isEmpty) {
          dir.deleteSync();
        }
      } catch (_) {}
    }
  } catch (_) {}
}
