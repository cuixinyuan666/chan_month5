import 'dart:io';

import 'package:chan_kline/data/pipeline_state_cache_store.dart';
import 'package:chan_kline/models/kline_bar.dart';
import 'package:flutter_test/flutter_test.dart';

KlineBar _bar(
  int idx,
  double close, {
  Map<String, dynamic> metrics = const {},
}) => KlineBar(
  idx: idx,
  timeMs: 1760000000000 + idx * 60000,
  timeText: '2026/12/21 09:${(30 + idx).toString().padLeft(2, '0')}:00',
  open: close,
  high: close + 0.2,
  low: close - 0.2,
  close: close,
  volume: (100 + idx).toDouble(),
  amount: (1000 + idx).toDouble(),
  metrics: metrics,
);

void main() {
  test('dataset identity changes with bars and structural options', () {
    final root = Directory.systemTemp.path;
    final bars = [_bar(0, 10), _bar(1, 11)];
    final base = PipelineStateCacheStore.forDataset(
      dataRoot: root,
      code: '002269',
      period: '1d',
      bars: bars,
      truncationCheck: true,
      earlyDynamicUnit: true,
      preFirstHighHigh: true,
    );
    final changedBar = PipelineStateCacheStore.forDataset(
      dataRoot: root,
      code: '002269',
      period: '1d',
      bars: [_bar(0, 10), _bar(1, 12)],
      truncationCheck: true,
      earlyDynamicUnit: true,
      preFirstHighHigh: true,
    );
    final changedOption = PipelineStateCacheStore.forDataset(
      dataRoot: root,
      code: '002269',
      period: '1d',
      bars: bars,
      truncationCheck: false,
      earlyDynamicUnit: true,
      preFirstHighHigh: true,
    );
    final changedMetrics = PipelineStateCacheStore.forDataset(
      dataRoot: root,
      code: '002269',
      period: '1d',
      bars: [
        _bar(0, 10),
        _bar(1, 11, metrics: {'tick_count': 2}),
      ],
      truncationCheck: true,
      earlyDynamicUnit: true,
      preFirstHighHigh: true,
    );
    expect(changedBar.dataKey, isNot(base.dataKey));
    expect(changedOption.dataKey, isNot(base.dataKey));
    expect(changedMetrics.dataKey, isNot(base.dataKey));
  });

  test('checkpoint search only returns prefixes at or before as-of', () async {
    final temp = await Directory.systemTemp.createTemp('pipeline_state_cache_');
    try {
      final store = PipelineStateCacheStore.forDataset(
        dataRoot: temp.path,
        code: 'test',
        period: '1m',
        bars: [_bar(0, 10), _bar(1, 11), _bar(2, 12), _bar(3, 13)],
        truncationCheck: true,
        earlyDynamicUnit: true,
        preFirstHighHigh: true,
      );
      await store.directory.create(recursive: true);
      for (final len in [2, 3, 4]) {
        File(store.pathForLength(len)).writeAsBytesSync([len]);
      }
      final candidates = store.stateFilesAtMost(3);
      expect(candidates.map((f) => f.uri.pathSegments.last), [
        'state_0000000003.json.gz',
        'state_0000000002.json.gz',
      ]);
    } finally {
      await temp.delete(recursive: true);
    }
  });

  test('large datasets keep a dense 200-bar grid and the final prefix', () {
    final store = PipelineStateCacheStore.forDataset(
      dataRoot: Directory.systemTemp.path,
      code: 'test',
      period: '1m',
      bars: [_bar(0, 10)],
      truncationCheck: true,
      earlyDynamicUnit: true,
      preFirstHighHigh: true,
    );
    expect(store.checkpointIntervalFor(26000), 200);
    expect(store.shouldCheckpoint(3200, 26000), isTrue);
    expect(store.shouldCheckpoint(6400, 26000), isTrue);
    expect(store.shouldCheckpoint(6399, 26000), isFalse);
    expect(store.shouldCheckpoint(26000, 26000), isTrue);
    expect(store.shouldCheckpoint(3, 4), isFalse);
    expect(store.nextCheckpointAfter(0, 26000, 26000), 200);
    expect(store.nextCheckpointAfter(3200, 26000, 26000), 3400);
    expect(store.nextCheckpointAfter(24375, 26000, 26000), 24400);
    expect(store.nextCheckpointAfter(25999, 26000, 26000), isNull);
    expect(store.nextCheckpointAfter(0, 4, 4), isNull);
  });

  test('global prune clears old versions and stale temporary files', () async {
    final temp = await Directory.systemTemp.createTemp(
      'pipeline_state_cache_prune_',
    );
    try {
      final staleVersion = Directory(
        '${temp.path}${Platform.pathSeparator}.chan_pipeline_cache'
        '${Platform.pathSeparator}v0${Platform.pathSeparator}old-key',
      );
      await staleVersion.create(recursive: true);
      final oldVersionFile = File(
        '${staleVersion.path}${Platform.pathSeparator}state_0000000002.json.gz',
      );
      await oldVersionFile.writeAsBytes([1, 2, 3]);

      final store = PipelineStateCacheStore.forDataset(
        dataRoot: temp.path,
        code: 'test',
        period: '1m',
        bars: [_bar(0, 10)],
        truncationCheck: true,
        earlyDynamicUnit: true,
        preFirstHighHigh: true,
      );
      await store.directory.create(recursive: true);
      final staleTemp = File(
        '${store.directory.path}${Platform.pathSeparator}'
        'state_0000000003.json.tmp-old-process',
      );
      await staleTemp.writeAsBytes([4, 5, 6]);
      await staleTemp.setLastModified(
        DateTime.now().subtract(const Duration(days: 2)),
      );

      await Future<void>.delayed(const Duration(seconds: 3));
      expect(staleVersion.existsSync(), isFalse);
      expect(staleTemp.existsSync(), isFalse);
    } finally {
      await temp.delete(recursive: true);
    }
  });
}
