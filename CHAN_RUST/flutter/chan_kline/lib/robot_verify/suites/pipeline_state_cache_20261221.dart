import 'dart:convert';
import 'dart:io';

import 'package:chan_kline/bridge/chan_bridge.dart';
import 'package:chan_kline/data/pipeline_state_cache_store.dart';
import 'package:chan_kline/models/kline_bar.dart';
import 'package:chan_kline/models/kline_combine_bundle.dart';

import '../robot_verify_flutter_test.dart';
import '../robot_verify_model.dart';
import '../robot_verify_paths.dart';

const String kPipelineStateCache20261221SuiteId =
    'pipeline_state_cache_20261221';

Future<List<RobotVerifyPhase>> runPipelineStateCache20261221Phases({
  required String klineRoot,
  bool skipFlutterTest = false,
}) async {
  return [
    if (!skipFlutterTest)
      await runFlutterTestJsonPhase(
        phaseId: 'flutter_test_pipeline_state_cache',
        workingDirectory: klineRoot,
        testPathArgs: ['test/pipeline_state_cache_store_test.dart'],
      ),
    await runPipelineStateCache20261221InProcess(klineRoot: klineRoot),
  ];
}

KlineBar _cacheVerifyBar(
  int idx,
  double open,
  double high,
  double low,
  double close,
) => KlineBar(
  idx: idx,
  timeMs: 1760000000000 + idx * 60000,
  timeText: '2026/12/21 09:${(30 + idx).toString().padLeft(2, '0')}:00',
  open: open,
  high: high,
  low: low,
  close: close,
  volume: (100 + idx).toDouble(),
  amount: (1000 + idx).toDouble(),
);

Object _bundleSignature(KlineCombineBundle bundle) => {
  'features': bundle.barFeatures
      .map(
        (feature) => [
          feature.idx,
          feature.mergeInnerSeq,
          feature.mergeCount,
          feature.combineFx,
        ],
      )
      .toList(),
  'frames': bundle.frames
      .map((frame) => [frame.x1, frame.x2, frame.high, frame.low, frame.fx])
      .toList(),
  'confirms': bundle.k0Confirms
      .map((item) => [item.x, item.fx, item.fractalX1, item.fractalX2])
      .toList(),
  'k0Lines': bundle.k0Lines
      .map(
        (line) => [
          line.idx,
          line.dir,
          line.beginConfirmX,
          line.endConfirmX,
          line.beginFractalX1,
          line.beginFractalX2,
          line.endFractalX1,
          line.endFractalX2,
        ],
      )
      .toList(),
  'levels': bundle.levels
      .map(
        (level) => {
          'level': level.level,
          'confirms': level.confirms
              .map(
                (item) => [
                  item.x,
                  item.fx,
                  item.fractalX1,
                  item.fractalX2,
                  item.poleX,
                  item.used,
                ],
              )
              .toList(),
          'segments': level.segments
              .map(
                (item) => [
                  item.idx,
                  item.dir,
                  item.beginPoleX,
                  item.endPoleX,
                  item.high,
                  item.low,
                ],
              )
              .toList(),
          'frames': level.combineFrames
              .map((item) => [item.x1, item.x2, item.high, item.low, item.fx])
              .toList(),
          'zs': level.zsFrames
              .map((item) => [item.seq, item.x1, item.x2, item.high, item.low])
              .toList(),
          'buy1': level.buy1Frames.map((item) => [item.x, item.price]).toList(),
          'sell1': level.sell1Frames
              .map((item) => [item.x, item.price])
              .toList(),
        },
      )
      .toList(),
};

Future<bool> _waitForCacheFile(File file) async {
  for (var attempt = 0; attempt < 80; attempt++) {
    if (file.existsSync() && file.lengthSync() > 0) return true;
    await Future<void>.delayed(const Duration(milliseconds: 25));
  }
  return false;
}

Future<RobotVerifyPhase> runPipelineStateCache20261221InProcess({
  required String klineRoot,
}) async {
  const phaseId = 'inprocess_pipeline_state_cache';
  final checks = <Map<String, Object?>>[];
  void check(String id, bool ok, Map<String, Object?> data) {
    checks.add({'id': id, 'ok': ok, ...data});
  }

  final repo = RobotVerifyPaths.resolveRepoRoot(klineRoot: klineRoot) ?? '';
  final bars = <KlineBar>[
    _cacheVerifyBar(0, 10.0, 10.2, 9.8, 10.1),
    _cacheVerifyBar(1, 10.1, 10.4, 10.0, 10.3),
    _cacheVerifyBar(2, 10.3, 10.35, 9.9, 10.0),
    _cacheVerifyBar(3, 10.0, 10.5, 9.95, 10.4),
  ];
  final temp = await Directory.systemTemp.createTemp('pipeline_cache_verify_');
  ChanPipelineSession? first;
  ChanPipelineSession? restored;
  ChanPipelineSession? historical;
  try {
    final store = PipelineStateCacheStore.forDataset(
      dataRoot: temp.path,
      code: 'test',
      period: '1m',
      bars: bars,
      truncationCheck: true,
      earlyDynamicUnit: true,
      preFirstHighHigh: true,
    );
    final bridge = ChanBridge.instance;
    first = ChanPipelineSession.create(
      truncationCheck: true,
      earlyDynamicUnit: true,
      preFirstHighHigh: true,
      cacheStore: store,
      datasetLength: bars.length,
      initialMaxLen: 2,
      bridge: bridge,
    );
    first.syncTo(bars, visibleCount: 2);
    final saveQueued = bridge.pipelineSaveCacheAsync(
      first.handle,
      path: store.pathForLength(2),
      dataKey: store.dataKey,
      expectedLen: 2,
    );
    final asyncWriteFinished =
        saveQueued && await _waitForCacheFile(File(store.pathForLength(2)));
    check('cache_save_runs_on_bounded_native_worker', asyncWriteFinished, {
      'queued': saveQueued,
      'fileExists': File(store.pathForLength(2)).existsSync(),
    });
    first.dispose();
    first = null;

    restored = ChanPipelineSession.create(
      truncationCheck: true,
      earlyDynamicUnit: true,
      preFirstHighHigh: true,
      cacheStore: store,
      datasetLength: bars.length,
      initialMaxLen: 3,
      bridge: bridge,
    );
    final restoredPrefix = restored.cachedBundle;
    final noFuture =
        restored.len == 2 &&
        restored.len <= 3 &&
        restoredPrefix.barFeatures.length == 2 &&
        restoredPrefix.barFeatures.last.idx < bars[2].idx;
    check('restore_checkpoint_before_asof_without_future', noFuture, {
      'asOfIdx': bars[2].idx,
      'restoredLen': restored.len,
      'featureCount': restoredPrefix.barFeatures.length,
      'lastFeatureIdx': restoredPrefix.barFeatures.isEmpty
          ? null
          : restoredPrefix.barFeatures.last.idx,
      'savedLen': asyncWriteFinished ? 2 : 0,
    });

    final asOf = restored.syncTo(bars, visibleCount: 3);
    final fullAsOf = bridge.buildKlineCombineBundle(
      bars.take(3).toList(growable: false),
      truncationCheck: true,
      earlyDynamicUnit: true,
      preFirstHighHigh: true,
    );
    final sameAsOf =
        restored.len == 3 &&
        jsonEncode(_bundleSignature(asOf)) ==
            jsonEncode(_bundleSignature(fullAsOf));
    check('asof_checkpoint_suffix_matches_full_prefix_all_layers', sameAsOf, {
      'asOfLen': restored.len,
      'levels': asOf.levels.length,
    });

    final resumed = restored.syncTo(bars);
    final full = bridge.buildKlineCombineBundle(
      bars,
      truncationCheck: true,
      earlyDynamicUnit: true,
      preFirstHighHigh: true,
    );
    final sameAllLayers =
        restored.len == bars.length &&
        jsonEncode(_bundleSignature(resumed)) ==
            jsonEncode(_bundleSignature(full));
    check('restored_suffix_matches_full_pipeline_all_layers', sameAllLayers, {
      'resumedLen': restored.len,
      'barCount': bars.length,
      'restoredLevels': resumed.levels.length,
      'fullLevels': full.levels.length,
    });

    final primaryBeforeAsOf = _bundleSignature(restored.cachedBundle);
    historical = ChanPipelineSession.create(
      truncationCheck: true,
      earlyDynamicUnit: true,
      preFirstHighHigh: true,
      cacheStore: store,
      datasetLength: bars.length,
      bridge: bridge,
    );
    final historicalBundle = historical.bundleAtAsOf(bars, bars[2].idx);
    final independentAsOf =
        historicalBundle != null &&
        historical.len == 3 &&
        restored.len == bars.length &&
        jsonEncode(_bundleSignature(restored.cachedBundle)) ==
            jsonEncode(primaryBeforeAsOf);
    check('historical_asof_does_not_rewind_primary_session', independentAsOf, {
      'primaryLen': restored.len,
      'historicalLen': historical.len,
      'historicalLastIdx': historicalBundle?.barFeatures.last.idx,
    });
  } catch (e) {
    check('pipeline_cache_inprocess_exception', false, {'error': '$e'});
  } finally {
    first?.dispose();
    restored?.dispose();
    historical?.dispose();
    await Future<void>.delayed(const Duration(milliseconds: 250));
    try {
      await temp.delete(recursive: true);
    } catch (_) {}
  }

  return RobotVerifyPhase(
    id: phaseId,
    ok: checks.every((item) => item['ok'] == true),
    details: {
      'suiteId': kPipelineStateCache20261221SuiteId,
      'repo': repo,
      'checks': checks,
    },
  );
}
