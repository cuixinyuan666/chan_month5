import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';

import '../bridge/chan_ffi_abi.dart';
import '../models/kline_bar.dart';

/// On-device cache for exact Rust pipeline prefixes.
///
/// The cache key includes every input bar and the structural options. Files only
/// contain a PipelineState that ends at the filename's bar count; callers must
/// choose a checkpoint at or before the requested as-of count.
class PipelineStateCacheStore {
  PipelineStateCacheStore._(this.directory, this.dataKey);

  static const int formatVersion = 1;
  static const int maxBytesPerDataset = 256 * 1024 * 1024;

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
    final path = <String>[
      dataRoot,
      '.chan_pipeline_cache',
      'v$formatVersion',
      key,
    ].join(Platform.pathSeparator);
    return PipelineStateCacheStore._(Directory(path), key);
  }

  String pathForLength(int length) =>
      '${directory.path}${Platform.pathSeparator}state_${length.toString().padLeft(10, '0')}.json.gz';

  bool hasStateAtLength(int length) => File(pathForLength(length)).existsSync();

  /// Keep a small, evenly spaced set across a full dataset plus the final state.
  /// Short series only keep the final state to avoid one disk write per bar.
  bool shouldCheckpoint(int length, int datasetLength) {
    if (length <= 0 || datasetLength <= 0 || length > datasetLength) {
      return false;
    }
    if (length == datasetLength) return true;
    if (datasetLength < 256) return false;
    final interval = (datasetLength + 7) ~/ 8;
    return length % interval == 0;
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

  /// Prune only files in this cache directory, keeping the newest state when it
  /// alone exceeds the per-dataset budget.
  void prune() {
    if (!directory.existsSync()) return;
    final files = <({File file, int size, DateTime modified})>[];
    try {
      for (final entity in directory.listSync(followLinks: false)) {
        if (entity is! File ||
            !entity.uri.pathSegments.last.startsWith('state_')) {
          continue;
        }
        final stat = entity.statSync();
        files.add((file: entity, size: stat.size, modified: stat.modified));
      }
      files.sort((a, b) => a.modified.compareTo(b.modified));
      var total = files.fold<int>(0, (sum, item) => sum + item.size);
      while (total > maxBytesPerDataset && files.length > 1) {
        final oldest = files.removeAt(0);
        oldest.file.deleteSync();
        total -= oldest.size;
      }
    } catch (_) {
      // A cache failure must never prevent the chart from calculating normally.
    }
  }

  void remove(File file) {
    try {
      if (file.absolute.path.startsWith(directory.absolute.path) &&
          file.existsSync()) {
        file.deleteSync();
      }
    } catch (_) {}
  }
}
