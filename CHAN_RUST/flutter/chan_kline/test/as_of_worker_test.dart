import 'dart:async';
import 'dart:io';
import 'dart:math' as math;

import 'package:chan_kline/bridge/as_of_worker.dart';
import 'package:chan_kline/bridge/chan_bridge.dart';
import 'package:chan_kline/data/pipeline_state_cache_store.dart';
import 'package:chan_kline/models/kline_bar.dart';
import 'package:chan_kline/models/kline_combine_bundle.dart';
import 'package:flutter_test/flutter_test.dart';

KlineBar _bar(int idx) {
  final base = 10 + math.sin(idx / 3.1) * 1.3 + math.cos(idx / 7.3) * 0.6;
  final high = base + 0.4 + (idx % 5) * 0.05;
  final low = base - 0.4 - (idx % 3) * 0.04;
  return KlineBar(
    idx: idx,
    timeMs: 1760000000000 + idx * 60000,
    timeText: '2026/12/21 10:${(idx % 60).toString().padLeft(2, '0')}:00',
    open: base,
    high: high,
    low: low,
    close: base + ((idx % 2 == 0) ? 0.12 : -0.08),
    volume: 1000 + idx.toDouble(),
    amount: 10000 + idx.toDouble(),
  );
}

void main() {
  test('background as-of worker replays slim bundle and strips features', () async {
    final bars = List<KlineBar>.generate(320, _bar);
    final temp = await Directory.systemTemp.createTemp('as_of_worker_test_');
    ChanPipelineSession? primary;
    ChanPipelineSession? full;
    AsOfWorkerClient? client;
    try {
      final store = PipelineStateCacheStore.forDataset(
        dataRoot: temp.path,
        code: 'TEST',
        period: '1m',
        bars: bars,
        truncationCheck: true,
        earlyDynamicUnit: true,
        preFirstHighHigh: true,
      );
      primary = ChanPipelineSession.create(
        cacheStore: store,
        datasetLength: bars.length,
      );
      final primaryBundle = primary.syncTo(bars);
      expect(primaryBundle.barFeatures.length, bars.length);
      final wait = Stopwatch()..start();
      while (!store.hasStateAtLength(240) &&
          wait.elapsed < const Duration(seconds: 5)) {
        await Future<void>.delayed(const Duration(milliseconds: 50));
      }
      expect(store.hasStateAtLength(240), isTrue);

      final results = <int, Completer<Map<Object?, Object?>>>{};
      client = AsOfWorkerClient(onResult: (msg) {
        results[msg['token'] as int]?.complete(msg);
      });
      await client.start(
        bars: bars,
        features: primaryBundle.barFeatures,
        dataRoot: temp.path,
        code: 'TEST',
        period: '1m',
        truncationCheck: true,
        earlyDynamicUnit: true,
        preFirstHighHigh: true,
      );
      final completer = Completer<Map<Object?, Object?>>();
      results[7] = completer;
      client.request(7, 260);
      final msg = await completer.future.timeout(const Duration(seconds: 20));
      expect(msg['error'], isNull);
      final workerBundle = msg['bundle'] as KlineCombineBundle?;
      expect(workerBundle, isNotNull);
      expect(workerBundle!.barFeatures, isEmpty);

      full = ChanPipelineSession.create(
        cacheStore: store,
        datasetLength: bars.length,
        preferDelta: false,
      );
      final expected = full.bundleAtAsOf(bars, 260)!;
      expect(workerBundle.frames.length, expected.frames.length);
      expect(workerBundle.k0Confirms.length, expected.k0Confirms.length);
      expect(
        workerBundle.levels.map((e) => e.combineFrames.length).toList(),
        expected.levels.map((e) => e.combineFrames.length).toList(),
      );
      expect(workerBundle.k1CombineFrames.length, expected.k1CombineFrames.length);
    } finally {
      client?.dispose();
      full?.dispose();
      primary?.dispose();
      await temp.delete(recursive: true);
    }
  }, timeout: const Timeout(Duration(minutes: 2)));
}