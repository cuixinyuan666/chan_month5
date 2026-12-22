import 'dart:async';
import 'dart:isolate';

import '../bridge/chan_bridge.dart';
import '../data/pipeline_state_cache_store.dart';
import '../models/bar_crosshair_feature.dart';
import '../models/kline_bar.dart';

/// 主 isolate 持有的异步 as-of 计算客户端。
///
/// 重放在后台 isolate 里跑，主线程只收结果；一次只允许一个在途请求，
/// 由调用方把连续移动折叠成"最新目标"（请求令牌去重）。
class AsOfWorkerClient {
  AsOfWorkerClient({required this.onResult});

  final void Function(Map<Object?, Object?> message) onResult;

  Isolate? _isolate;
  ReceivePort? _rx;
  SendPort? _tx;
  bool _disposed = false;

  bool get isReady => _tx != null && !_disposed;

  Future<void> start({
    required List<KlineBar> bars,
    required List<BarCrosshairFeature> features,
    required String dataRoot,
    required String code,
    required String period,
    required bool truncationCheck,
    required bool earlyDynamicUnit,
    required bool preFirstHighHigh,
  }) async {
    final rx = ReceivePort();
    _rx = rx;
    final ready = Completer<SendPort>();
    rx.listen((message) {
      if (_disposed) return;
      if (message is SendPort) {
        _tx = message;
        if (!ready.isCompleted) ready.complete(message);
        return;
      }
      if (message is Map) {
        onResult(Map<Object?, Object?>.from(message));
      }
    });
    final isolate = await Isolate.spawn<Map<String, Object?>>(
      _asOfWorkerMain,
      <String, Object?>{
        'port': rx.sendPort,
        'bars': bars,
        'features': features,
        'dataRoot': dataRoot,
        'code': code,
        'period': period,
        'truncationCheck': truncationCheck,
        'earlyDynamicUnit': earlyDynamicUnit,
        'preFirstHighHigh': preFirstHighHigh,
      },
      errorsAreFatal: false,
    );
    _isolate = isolate;
    await ready.future.timeout(const Duration(seconds: 10));
  }

  void request(int token, int asOf) {
    final tx = _tx;
    if (tx == null || _disposed) return;
    tx.send(<String, Object>{'token': token, 'asOf': asOf});
  }

  void dispose() {
    _disposed = true;
    _tx = null;
    _rx?.close();
    _rx = null;
    _isolate?.kill(priority: Isolate.immediate);
    _isolate = null;
  }
}

void _asOfWorkerMain(Map<String, Object?> init) {
  final port = init['port'] as SendPort;
  final bars = (init['bars'] as List).cast<KlineBar>();
  final features = (init['features'] as List).cast<BarCrosshairFeature>();
  final dataRoot = init['dataRoot'] as String;
  final code = init['code'] as String;
  final period = init['period'] as String;
  final truncationCheck = init['truncationCheck'] as bool;
  final earlyDynamicUnit = init['earlyDynamicUnit'] as bool;
  final preFirstHighHigh = init['preFirstHighHigh'] as bool;
  final store = PipelineStateCacheStore.forDataset(
    dataRoot: dataRoot,
    code: code,
    period: period,
    bars: bars,
    truncationCheck: truncationCheck,
    earlyDynamicUnit: earlyDynamicUnit,
    preFirstHighHigh: preFirstHighHigh,
  );
  final session = ChanPipelineSession.create(
    truncationCheck: truncationCheck,
    earlyDynamicUnit: earlyDynamicUnit,
    preFirstHighHigh: preFirstHighHigh,
    cacheStore: store,
    datasetLength: bars.length,
    useSlimSnapshots: true,
    featurePrefixProvider: (len) {
      if (len > features.length) return null;
      return len == features.length ? features : features.sublist(0, len);
    },
  );
  final commands = ReceivePort();
  port.send(commands.sendPort);
  commands.listen((raw) {
    final msg = Map<Object?, Object?>.from(raw as Map);
    final token = msg['token'] as int;
    final asOf = msg['asOf'] as int;
    try {
      final bundle = session.bundleAtAsOf(bars, asOf);
      // 图表 as-of 只消费结构字段；逐根特征主线程已有，避免把 8000+ 特征跨 isolate 拷贝。
      final slim = bundle?.withBarFeatures(const <Never>[]);
      port.send(<String, Object?>{
        'token': token,
        'asOf': asOf,
        'bundle': slim,
      });
    } catch (e) {
      port.send(<String, Object?>{
        'token': token,
        'asOf': asOf,
        'error': '$e',
      });
    }
  });
}