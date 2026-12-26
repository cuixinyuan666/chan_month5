import 'dart:async';
import 'dart:convert';
import 'dart:ffi';
import 'dart:io';

import 'package:ffi/ffi.dart';

import '../models/kline_bar.dart';
import '../models/bar_crosshair_feature.dart';
import '../models/kline_combine_bundle.dart';
import '../models/kline_combine_frame.dart';
import '../models/pipeline_delta.dart';
import '../models/presentation_cache.dart';
import '../models/tick_quality.dart';
import '../widgets/kline_chip.dart';
import '../data/pipeline_state_cache_store.dart';
import 'chan_ffi_abi.dart';

export 'chan_ffi_abi.dart';

/// Rust `chan_ffi` 动态库桥接（纯 FFI：全部计算在 Rust，Dart 无回退实现）。
class ChanBridge {
  ChanBridge._();

  static final ChanBridge instance = ChanBridge._();

  late final DynamicLibrary _lib;
  bool _ready = false;
  int _abiVersion = -1;
  String _openedLibraryPath = '';

  /// 已加载库的协议号；未初始化为 -1。
  int get loadedFfiAbiVersion {
    ensureInitialized();
    return _abiVersion;
  }

  void ensureInitialized() {
    if (_ready) return;
    _lib = _openLibrary();
    _assertAbiVersion();
    _ready = true;
  }

  DynamicLibrary _openLibrary() {
    if (Platform.isWindows) {
      // 开发态优先用工程内绝对路径，避免误加载其它目录旧 DLL。
      final devAbs =
          '${Directory.current.path}${Platform.pathSeparator}windows${Platform.pathSeparator}native${Platform.pathSeparator}chan_ffi.dll';
      if (File(devAbs).existsSync()) {
        return _openNamed(devAbs);
      }
      final exeDir = File(Platform.resolvedExecutable).parent.path;
      final besideExe = '$exeDir${Platform.pathSeparator}chan_ffi.dll';
      if (File(besideExe).existsSync()) {
        return _openNamed(besideExe);
      }
      return _openNamed('chan_ffi.dll');
    }
    if (Platform.isAndroid) {
      // Android 由 jniLibs/<abi>/libchan_ffi.so 打包进 APK
      return _openNamed('libchan_ffi.so');
    }
    if (Platform.isLinux) {
      // 开发/测试态优先工程内产物：flutter test / flutter run 默认不带
      // LD_LIBRARY_PATH，dlopen 裸库名找不到 linux/native；与 Windows 对齐。
      final devAbs =
          '${Directory.current.path}${Platform.pathSeparator}linux${Platform.pathSeparator}native${Platform.pathSeparator}libchan_ffi.so';
      if (File(devAbs).existsSync()) {
        return _openNamed(devAbs);
      }
      // 运行态兜底：Flutter Linux bundle 的库位于 exe 同目录 lib/ 下。
      final exeDir = File(Platform.resolvedExecutable).parent.path;
      final besideExeLib =
          '$exeDir${Platform.pathSeparator}lib${Platform.pathSeparator}libchan_ffi.so';
      if (File(besideExeLib).existsSync()) {
        return _openNamed(besideExeLib);
      }
      return _openNamed('libchan_ffi.so');
    }
    if (Platform.isMacOS) {
      return _openNamed('libchan_ffi.dylib');
    }
    throw UnsupportedError('当前平台暂不支持 FFI: ${Platform.operatingSystem}');
  }

  DynamicLibrary _openNamed(String path) {
    _openedLibraryPath = path;
    try {
      return DynamicLibrary.open(path);
    } catch (e) {
      throw ChanFfiVersionException(
        chanFfiMissingLibraryMessage(triedPath: path, cause: e),
      );
    }
  }

  void _assertAbiVersion() {
    int got;
    try {
      got = _lib.lookupFunction<Uint32 Function(), int Function()>(
        'chan_ffi_abi_version',
      )();
    } catch (_) {
      throw ChanFfiVersionException(chanFfiMissingAbiSymbolMessage());
    }
    _abiVersion = got;
    if (got != kChanFfiAbiVersion) {
      throw ChanFfiVersionException(
        '${chanFfiAbiMismatchMessage(got: got, expected: kChanFfiAbiVersion)}'
        ' 当前库：$_openedLibraryPath',
      );
    }
  }

  Pointer<Utf8> _toNative(String? text) {
    if (text == null) return nullptr;
    return text.toNativeUtf8();
  }

  String _takeJson(Pointer<Utf8> ptr) {
    if (ptr == nullptr) {
      throw StateError('Rust 返回空指针');
    }
    try {
      return ptr.toDartString();
    } finally {
      _freeString(ptr);
    }
  }

  late final void Function(Pointer<Utf8>) _freeString = _lib
      .lookup<NativeFunction<Void Function(Pointer<Utf8>)>>(
        'chan_free_string',
      )
      .asFunction();

  late final Pointer<Utf8> Function() _defaultDataRoot = _lib
      .lookup<NativeFunction<Pointer<Utf8> Function()>>(
        'chan_default_data_root',
      )
      .asFunction();

  late final Pointer<Utf8> Function(Pointer<Utf8>) _listStockCodes = _lib
      .lookup<NativeFunction<Pointer<Utf8> Function(Pointer<Utf8>)>>(
        'chan_list_stock_codes',
      )
      .asFunction();

  late final Pointer<Utf8> Function(
    Pointer<Utf8>,
    Pointer<Utf8>,
    Pointer<Utf8>,
    Pointer<Utf8>,
    Pointer<Utf8>,
  ) _loadKlines = _lib
      .lookup<
          NativeFunction<
              Pointer<Utf8> Function(
                Pointer<Utf8>,
                Pointer<Utf8>,
                Pointer<Utf8>,
                Pointer<Utf8>,
                Pointer<Utf8>,
              )>>('chan_load_klines')
      .asFunction();

  late final Pointer<Utf8> Function(
    Pointer<Utf8>,
    Pointer<Utf8>,
    Pointer<Utf8>,
    Pointer<Utf8>,
    Pointer<Utf8>,
    Pointer<Utf8>,
  ) _loadKlinesEx = _lib
      .lookup<
          NativeFunction<
              Pointer<Utf8> Function(
                Pointer<Utf8>,
                Pointer<Utf8>,
                Pointer<Utf8>,
                Pointer<Utf8>,
                Pointer<Utf8>,
                Pointer<Utf8>,
              )>>('chan_load_klines_ex')
      .asFunction();

  // MARKET_PATCH_20261208：带行情选项（原生 K 线 / 上市日起前 N 笔）
  late final Pointer<Utf8> Function(
    Pointer<Utf8>,
    Pointer<Utf8>,
    Pointer<Utf8>,
    Pointer<Utf8>,
    Pointer<Utf8>,
    Pointer<Utf8>,
    Pointer<Utf8>,
  ) _loadKlinesEx2 = _lib
      .lookup<
          NativeFunction<
              Pointer<Utf8> Function(
                Pointer<Utf8>,
                Pointer<Utf8>,
                Pointer<Utf8>,
                Pointer<Utf8>,
                Pointer<Utf8>,
                Pointer<Utf8>,
                Pointer<Utf8>,
              )>>('chan_load_klines_ex2')
      .asFunction();

  late final Pointer<Utf8> Function(Pointer<Utf8>) _saveTestOhlc = _lib
      .lookup<NativeFunction<Pointer<Utf8> Function(Pointer<Utf8>)>>(
        'chan_save_test_ohlc',
      )
      .asFunction();

  late final Pointer<Utf8> Function(Pointer<Utf8>) _saveTestMinute = _lib
      .lookup<NativeFunction<Pointer<Utf8> Function(Pointer<Utf8>)>>(
        'chan_save_test_minute',
      )
      .asFunction();

  late final Pointer<Utf8> Function(Pointer<Utf8>) _loadTestCsv = _lib
      .lookup<NativeFunction<Pointer<Utf8> Function(Pointer<Utf8>)>>(
        'chan_load_test_csv',
      )
      .asFunction();

  late final Pointer<Utf8> Function(Pointer<Utf8>) _testDefaultData = _lib
      .lookup<NativeFunction<Pointer<Utf8> Function(Pointer<Utf8>)>>(
        'chan_test_default_data',
      )
      .asFunction();

  late final Pointer<Utf8> Function(Pointer<Utf8>) _klineCombineFrames = _lib
      .lookup<NativeFunction<Pointer<Utf8> Function(Pointer<Utf8>)>>(
        'chan_kline_combine_frames',
      )
      .asFunction();

  late final Pointer<Utf8> Function(Pointer<Utf8>) _pipelineCreate = _lib
      .lookup<NativeFunction<Pointer<Utf8> Function(Pointer<Utf8>)>>(
        'chan_pipeline_create',
      )
      .asFunction();

  late final Pointer<Utf8> Function(int, Pointer<Utf8>) _pipelineAppend = _lib
      .lookup<NativeFunction<Pointer<Utf8> Function(Uint64, Pointer<Utf8>)>>(
        'chan_pipeline_append',
      )
      .asFunction();

  Pointer<Utf8> Function(int, Pointer<Utf8>)? _pipelineAppendDeltaFn;
  bool _appendDeltaLookupDone = false;

  void _ensureAppendDeltaLookup() {
    if (_appendDeltaLookupDone) return;
    _appendDeltaLookupDone = true;
    try {
      _pipelineAppendDeltaFn = _lib
          .lookup<NativeFunction<Pointer<Utf8> Function(Uint64, Pointer<Utf8>)>>(
            'chan_pipeline_append_delta',
          )
          .asFunction();
    } catch (_) {
      _pipelineAppendDeltaFn = null;
    }
  }

  /// 当前 DLL 是否导出 `chan_pipeline_append_delta`（旧 DLL 回退 Full）。
  bool get supportsAppendDelta {
    ensureInitialized();
    _ensureAppendDeltaLookup();
    return _pipelineAppendDeltaFn != null;
  }

  Pointer<Utf8> Function(int, Pointer<Utf8>)? _pipelineAppendSparseFn;
  bool _appendSparseLookupDone = false;

  void _ensureAppendSparseLookup() {
    if (_appendSparseLookupDone) return;
    _appendSparseLookupDone = true;
    try {
      _pipelineAppendSparseFn = _lib
          .lookup<NativeFunction<Pointer<Utf8> Function(Uint64, Pointer<Utf8>)>>(
            'chan_pipeline_append_sparse',
          )
          .asFunction();
    } catch (_) {
      _pipelineAppendSparseFn = null;
    }
  }

  bool get supportsAppendSparse {
    ensureInitialized();
    _ensureAppendSparseLookup();
    return _pipelineAppendSparseFn != null;
  }

  Pointer<Utf8> Function(int, Pointer<Utf8>)? _pipelineAppendBatchFn;
  bool _appendBatchLookupDone = false;

  void _ensureAppendBatchLookup() {
    if (_appendBatchLookupDone) return;
    _appendBatchLookupDone = true;
    try {
      _pipelineAppendBatchFn = _lib
          .lookup<NativeFunction<Pointer<Utf8> Function(Uint64, Pointer<Utf8>)>>(
            'chan_pipeline_append_batch',
          )
          .asFunction();
    } catch (_) {
      _pipelineAppendBatchFn = null;
    }
  }

  bool get supportsAppendBatch {
    ensureInitialized();
    _ensureAppendBatchLookup();
    return _pipelineAppendBatchFn != null;
  }

  Pointer<Utf8> Function(int)? _pipelineSnapshotSlimFn;
  bool _snapshotSlimLookedUp = false;

  void _ensureSnapshotSlimLookup() {
    if (_snapshotSlimLookedUp) return;
    _snapshotSlimLookedUp = true;
    try {
      _pipelineSnapshotSlimFn = _lib
          .lookup<NativeFunction<Pointer<Utf8> Function(Uint64)>>(
            'chan_pipeline_snapshot_slim',
          )
          .asFunction();
    } catch (_) {
      _pipelineSnapshotSlimFn = null;
    }
  }

  /// 新库支持不含整段 bar_features 的结构快照（十字 asOf 加速路径）。
  bool get supportsSlimSnapshot {
    ensureInitialized();
    _ensureSnapshotSlimLookup();
    return _pipelineSnapshotSlimFn != null;
  }

  late final Pointer<Utf8> Function(int) _pipelineSnapshot = _lib
      .lookup<NativeFunction<Pointer<Utf8> Function(Uint64)>>(
        'chan_pipeline_snapshot',
      )
      .asFunction();

  late final Pointer<Utf8> Function(int) _pipelineReset = _lib
      .lookup<NativeFunction<Pointer<Utf8> Function(Uint64)>>(
        'chan_pipeline_reset',
      )
      .asFunction();

  late final Pointer<Utf8> Function(int) _pipelineLen = _lib
      .lookup<NativeFunction<Pointer<Utf8> Function(Uint64)>>(
        'chan_pipeline_len',
      )
      .asFunction();

  late final Pointer<Utf8> Function(int) _pipelineFree = _lib
      .lookup<NativeFunction<Pointer<Utf8> Function(Uint64)>>(
        'chan_pipeline_free',
      )
      .asFunction();

  late final Pointer<Utf8> Function(int, Pointer<Utf8>) _pipelineSaveCache =
      _lib
          .lookup<
              NativeFunction<
                  Pointer<Utf8> Function(Uint64, Pointer<Utf8>)>>(
            'chan_pipeline_save_cache',
          )
          .asFunction();

  late final Pointer<Utf8> Function(int, Pointer<Utf8>)
  _pipelineSaveCacheAsync = _lib
      .lookup<NativeFunction<Pointer<Utf8> Function(Uint64, Pointer<Utf8>)>>(
        'chan_pipeline_save_cache_async',
      )
      .asFunction();

  late final Pointer<Utf8> Function(int, Pointer<Utf8>) _pipelineRestoreCache =
      _lib
          .lookup<
              NativeFunction<
                  Pointer<Utf8> Function(Uint64, Pointer<Utf8>)>>(
            'chan_pipeline_restore_cache',
          )
          .asFunction();

  late final Pointer<Utf8> Function(Pointer<Utf8>) _chipProfile = _lib
      .lookup<NativeFunction<Pointer<Utf8> Function(Pointer<Utf8>)>>(
        'chan_chip_profile',
      )
      .asFunction();

  late final Pointer<Utf8> Function(Pointer<Utf8>) _mlPredict = _lib
      .lookup<NativeFunction<Pointer<Utf8> Function(Pointer<Utf8>)>>(
        'chan_ml_predict',
      )
      .asFunction();

  late final Pointer<Utf8> Function(Pointer<Utf8>) _loadFloatShares = _lib
      .lookup<NativeFunction<Pointer<Utf8> Function(Pointer<Utf8>)>>(
        'chan_load_float_shares',
      )
      .asFunction();

  dynamic _decode(String jsonText) {
    final obj = jsonDecode(jsonText);
    if (obj is! Map<String, dynamic>) {
      throw FormatException('无效 JSON 响应');
    }
    if (obj['ok'] == true) {
      return obj['data'];
    }
    throw StateError(obj['error']?.toString() ?? 'Rust 调用失败');
  }

  String defaultDataRoot() {
    ensureInitialized();
    return _decode(_takeJson(_defaultDataRoot())) as String;
  }

  List<String> listStockCodes({String? dataRoot}) {
    ensureInitialized();
    final ptr = _toNative(dataRoot);
    try {
      final data = _decode(_takeJson(_listStockCodes(ptr)));
      return (data as List).map((e) => e.toString()).toList();
    } finally {
      if (ptr != nullptr) calloc.free(ptr);
    }
  }

  List<KlineBar> loadKlines({
    String? dataRoot,
    required String code,
    required String beginDate,
    required String endDate,
    String period = 'day',
  }) {
    ensureInitialized();
    final pRoot = _toNative(dataRoot);
    final pCode = _toNative(code);
    final pBegin = _toNative(beginDate);
    final pEnd = _toNative(endDate);
    final pPeriod = _toNative(period);
    try {
      final data = _decode(
        _takeJson(
          _loadKlines(pRoot, pCode, pBegin, pEnd, pPeriod),
        ),
      );
      return (data as List)
          .map((e) => KlineBar.fromJson(Map<String, dynamic>.from(e as Map)))
          .toList();
    } finally {
      for (final p in [pRoot, pCode, pBegin, pEnd, pPeriod]) {
        if (p != nullptr) calloc.free(p);
      }
    }
  }

  /// 加载 K 线并带回分笔质量。tickSource：`file`（单测/test）或 `protocol`（通达信）。
  ({List<KlineBar> bars, TickQuality quality}) loadKlinesEx({
    String? dataRoot,
    required String code,
    required String beginDate,
    required String endDate,
    String period = 'day',
    String tickSource = 'file',
    // 行情获取模式 tick|native；firstNTicks>0 = 上市日起前 N 笔；
    // firstNBars>0 = 上市日起前 N 根原生 K；fullHistory = 原生日线全量。
    String quoteMode = 'tick',
    int firstNTicks = 0,
    int firstNBars = 0,
    bool fullHistory = false,
  }) {
    ensureInitialized();
    final pRoot = _toNative(dataRoot);
    final pCode = _toNative(code);
    final pBegin = _toNative(beginDate);
    final pEnd = _toNative(endDate);
    final pPeriod = _toNative(period);
    final pSource = _toNative(tickSource);
    final useOpts = quoteMode != 'tick' ||
        firstNTicks > 0 ||
        firstNBars > 0 ||
        fullHistory;
    final Pointer<Utf8> pOpts = useOpts
        ? _toNative(jsonEncode({
            'mode': quoteMode,
            'first_n_ticks': firstNTicks,
            'first_n_bars': firstNBars,
            'full_history': fullHistory,
          }))
        : nullptr;
    try {
      final data = _decode(
        _takeJson(
          useOpts
              ? _loadKlinesEx2(
                  pRoot, pCode, pBegin, pEnd, pPeriod, pSource, pOpts)
              : _loadKlinesEx(pRoot, pCode, pBegin, pEnd, pPeriod, pSource),
        ),
      );
      final map = Map<String, dynamic>.from(data as Map);
      final bars = (map['bars'] as List? ?? const [])
          .map((e) => KlineBar.fromJson(Map<String, dynamic>.from(e as Map)))
          .toList();
      return (
        bars: bars,
        quality: TickQuality.fromJson(
          map['quality'] is Map
              ? Map<String, dynamic>.from(map['quality'] as Map)
              : null,
        ),
      );
    } finally {
      for (final p in [pRoot, pCode, pBegin, pEnd, pPeriod, pSource, pOpts]) {
        if (p != nullptr) calloc.free(p);
      }
    }
  }

  /// 保存 test 自定义 OHLC → `a_Data/test/custom.ohlc.csv`。
  ({String path, int count}) saveTestOhlc({
    String? dataRoot,
    required List<KlineBar> bars,
  }) {
    ensureInitialized();
    final payload = <String, dynamic>{
      if (dataRoot != null) 'data_root': dataRoot,
      'bars': bars.map((b) => b.toJson()).toList(),
    };
    final ptr = _toNative(jsonEncode(payload));
    try {
      final data = _decode(_takeJson(_saveTestOhlc(ptr)));
      final map = Map<String, dynamic>.from(data as Map);
      return (
        path: map['path']?.toString() ?? '',
        count: (map['count'] as num?)?.toInt() ?? bars.length,
      );
    } finally {
      if (ptr != nullptr) calloc.free(ptr);
    }
  }

  /// 保存 K 线画板源文件 → `a_Data/test/custom.1m.csv`。
  ({String path, int count}) saveTestMinute({
    String? dataRoot,
    required List<KlineBar> bars,
  }) {
    ensureInitialized();
    final payload = <String, dynamic>{
      if (dataRoot != null) 'data_root': dataRoot,
      'bars': bars.map((b) => b.toJson()).toList(),
    };
    final ptr = _toNative(jsonEncode(payload));
    try {
      final data = _decode(_takeJson(_saveTestMinute(ptr)));
      final map = Map<String, dynamic>.from(data as Map);
      return (
        path: map['path']?.toString() ?? '',
        count: (map['count'] as num?)?.toInt() ?? bars.length,
      );
    } finally {
      if (ptr != nullptr) calloc.free(ptr);
    }
  }

  /// 读 test 股某一份自定义数据文件（不聚合、不受默认数据影响）。
  /// [kind]：`minute`=custom.1m.csv（K线画板）；`tick`=custom.ohlc.csv（分笔画板）。
  /// 文件不存在返回空列表；旧 DLL 没有该接口时也返回空列表。
  List<KlineBar> loadTestCsv({String? dataRoot, required String kind}) {
    ensureInitialized();
    final payload = <String, dynamic>{
      if (dataRoot != null) 'data_root': dataRoot,
      'kind': kind,
    };
    final ptr = _toNative(jsonEncode(payload));
    try {
      final data = _decode(_takeJson(_loadTestCsv(ptr)));
      return (data as List)
          .map((e) => KlineBar.fromJson(Map<String, dynamic>.from(e as Map)))
          .toList();
    } on ArgumentError {
      return <KlineBar>[];
    } finally {
      if (ptr != nullptr) calloc.free(ptr);
    }
  }

  /// 读 / 写 test 股「默认数据」：返回 `minute` / `tick` / 空串（未设置=旧规则）。
  /// [set] 为 null 只读；传 `minute` / `tick` 写入；传空串清除。旧 DLL 没有该接口时返回空串。
  String testDefaultData({String? dataRoot, String? set}) {
    ensureInitialized();
    final payload = <String, dynamic>{
      if (dataRoot != null) 'data_root': dataRoot,
      if (set != null) 'set': set,
    };
    final ptr = _toNative(jsonEncode(payload));
    try {
      final data = _decode(_takeJson(_testDefaultData(ptr)));
      return (data as Map)['value']?.toString() ?? '';
    } on ArgumentError {
      return '';
    } finally {
      if (ptr != nullptr) calloc.free(ptr);
    }
  }

  /// 对当前已喂入 K 线跑 Rust Kn 流水线（逐K：传入前缀 bars 即可）。
  /// [truncationCheck]：截断监察开关；关=添加截断机制前的旧吸收行为。
  /// [earlyDynamicUnit]：层级预锚动态单元开关；开=每层首个单元在父层首确认当根以动态态出现。
  /// [preFirstHighHigh]：首分型前首框包含取价口径；true=高高（默认），false=低低。
  /// 纯 FFI：旧 DLL 只返回 frames 数组时直接报错，提示重新构建。
  /// 保留为黄金对照 / 十字 asOf 无状态路径；主步进请用 [ChanPipelineSession]。
  KlineCombineBundle buildKlineCombineBundle(
    List<KlineBar> bars, {
    bool truncationCheck = true,
    bool earlyDynamicUnit = true,
    bool preFirstHighHigh = true,
  }) {
    ensureInitialized();
    final payload = <String, dynamic>{
      'bars': bars.map((b) => b.toJson()).toList(),
      'truncation_check': truncationCheck,
      'early_dynamic_unit': earlyDynamicUnit,
      'pre_first_high_high': preFirstHighHigh,
    };
    final ptr = _toNative(jsonEncode(payload));
    try {
      final data = _decode(_takeJson(_klineCombineFrames(ptr)));
      if (data is! Map) {
        throw StateError(
          'chan_ffi.dll 版本过旧（缺少 N 段流水线输出），请重新构建并替换 windows/native/chan_ffi.dll',
        );
      }
      return KlineCombineBundle.fromJson(Map<String, dynamic>.from(data));
    } finally {
      if (ptr != nullptr) calloc.free(ptr);
    }
  }

  /// Phase 1.5：创建持久 PipelineState 会话（Flutter 只持 handle）。
  int pipelineCreate({
    bool truncationCheck = true,
    bool earlyDynamicUnit = true,
    bool preFirstHighHigh = true,
  }) {
    ensureInitialized();
    final payload = <String, dynamic>{
      'truncation_check': truncationCheck,
      'early_dynamic_unit': earlyDynamicUnit,
      'pre_first_high_high': preFirstHighHigh,
    };
    final ptr = _toNative(jsonEncode(payload));
    try {
      final data = _decode(_takeJson(_pipelineCreate(ptr)));
      final map = Map<String, dynamic>.from(data as Map);
      return (map['handle'] as num).toInt();
    } finally {
      if (ptr != nullptr) calloc.free(ptr);
    }
  }

  /// 逐根 append，返回完整 bundle（Full Snapshot；首包/回退/asOf 对照）。
  KlineCombineBundle pipelineAppend(int handle, KlineBar bar) {
    ensureInitialized();
    final ptr = _toNative(jsonEncode(bar.toJson()));
    try {
      final data = _decode(_takeJson(_pipelineAppend(handle, ptr)));
      return KlineCombineBundle.fromJson(
        Map<String, dynamic>.from(data as Map),
      );
    } finally {
      if (ptr != nullptr) calloc.free(ptr);
    }
  }

  /// 逐根 append，返回 PipelineDelta（历史 bar_features 不重复）。
  PipelineDelta pipelineAppendDelta(
    int handle,
    KlineBar bar, {
    bool slim = false,
  }) {
    ensureInitialized();
    _ensureAppendDeltaLookup();
    final fn = _pipelineAppendDeltaFn;
    if (fn == null) {
      throw StateError('chan_ffi.dll 无 chan_pipeline_append_delta，请重编 DLL');
    }
    final ptr = _toNative(jsonEncode(bar.toJson()));
    try {
      final raw = _takeJson(fn(handle, ptr));
      final data = _decode(raw);
      return PipelineDelta.fromJson(
        Map<String, dynamic>.from(data as Map),
        slim: slim,
      );
    } finally {
      if (ptr != nullptr) calloc.free(ptr);
    }
  }

  /// 稀疏步进 append：返回 bar_feature + 变化字段后缀补丁。
  PipelineDelta pipelineAppendSparseDelta(int handle, KlineBar bar) {
    ensureInitialized();
    _ensureAppendSparseLookup();
    final fn = _pipelineAppendSparseFn;
    if (fn == null) {
      throw StateError('chan_ffi 无 chan_pipeline_append_sparse，请重编动态库');
    }
    final ptr = _toNative(jsonEncode(bar.toJson()));
    try {
      final data = _decode(_takeJson(fn(handle, ptr)));
      return PipelineDelta.fromJson(Map<String, dynamic>.from(data as Map));
    } finally {
      if (ptr != nullptr) calloc.free(ptr);
    }
  }

  /// 批量 append 历史前缀：一次 FFI 喂入多根，返回 {len, bundle?}。
  ({int len, KlineCombineBundle? bundle}) pipelineAppendBatch(
    int handle,
    List<KlineBar> bars, {
    bool withBundle = false,
    bool slim = false,
  }) {
    ensureInitialized();
    _ensureAppendBatchLookup();
    final fn = _pipelineAppendBatchFn;
    if (fn == null) {
      throw StateError('chan_ffi 无 chan_pipeline_append_batch，请重编动态库');
    }
    final payload = <String, dynamic>{
      'bars': bars.map((b) => b.toJson()).toList(growable: false),
      'with_bundle': withBundle,
      if (slim) 'slim': true,
    };
    final ptr = _toNative(jsonEncode(payload));
    try {
      final data = _decode(_takeJson(fn(handle, ptr)));
      final map = Map<String, dynamic>.from(data as Map);
      final rawBundle = map['bundle'];
      return (
        len: (map['len'] as num?)?.toInt() ?? 0,
        bundle: rawBundle is Map
            ? KlineCombineBundle.fromJson(Map<String, dynamic>.from(rawBundle))
            : null,
      );
    } finally {
      if (ptr != nullptr) calloc.free(ptr);
    }
  }

  KlineCombineBundle pipelineSnapshot(int handle) {
    ensureInitialized();
    final data = _decode(_takeJson(_pipelineSnapshot(handle)));
    return KlineCombineBundle.fromJson(Map<String, dynamic>.from(data as Map));
  }

  /// 不含历史 bar_features 的结构快照（旧库缺失该符号时返回 null）。
  KlineCombineBundle? pipelineSnapshotSlim(int handle) {
    ensureInitialized();
    _ensureSnapshotSlimLookup();
    final fn = _pipelineSnapshotSlimFn;
    if (fn == null) return null;
    final data = _decode(_takeJson(fn(handle)));
    return KlineCombineBundle.fromJson(Map<String, dynamic>.from(data as Map));
  }

  void pipelineReset(int handle) {
    ensureInitialized();
    _decode(_takeJson(_pipelineReset(handle)));
  }

  int pipelineLen(int handle) {
    ensureInitialized();
    final data = _decode(_takeJson(_pipelineLen(handle)));
    final map = Map<String, dynamic>.from(data as Map);
    return (map['len'] as num).toInt();
  }

  /// Write the current exact prefix to an app-owned compressed cache file.
  int pipelineSaveCache(
    int handle, {
    required String path,
    required String dataKey,
  }) {
    ensureInitialized();
    final ptr = _toNative(jsonEncode({'path': path, 'data_key': dataKey}));
    try {
      final data = _decode(_takeJson(_pipelineSaveCache(handle, ptr)));
      final map = Map<String, dynamic>.from(data as Map);
      return (map['len'] as num?)?.toInt() ?? 0;
    } finally {
      if (ptr != nullptr) calloc.free(ptr);
    }
  }

  /// Queue an exact state snapshot for native background serialization and I/O.
  /// Returns false when another bounded cache write is already running.
  bool pipelineSaveCacheAsync(
    int handle, {
    required String path,
    required String dataKey,
    required int expectedLen,
  }) {
    ensureInitialized();
    final ptr = _toNative(
      jsonEncode({
        'path': path,
        'data_key': dataKey,
        'expected_len': expectedLen,
      }),
    );
    try {
      final data = _decode(_takeJson(_pipelineSaveCacheAsync(handle, ptr)));
      final map = Map<String, dynamic>.from(data as Map);
      return map['queued'] as bool? ?? false;
    } finally {
      if (ptr != nullptr) calloc.free(ptr);
    }
  }

  /// Restore only a state ending at or before [maxLen].
  ({bool restored, int len}) pipelineRestoreCache(
    int handle, {
    required String path,
    required String dataKey,
    required int maxLen,
  }) {
    ensureInitialized();
    final ptr = _toNative(
      jsonEncode({'path': path, 'data_key': dataKey, 'max_len': maxLen}),
    );
    try {
      final data = _decode(_takeJson(_pipelineRestoreCache(handle, ptr)));
      final map = Map<String, dynamic>.from(data as Map);
      return (
        restored: map['restored'] as bool? ?? false,
        len: (map['len'] as num?)?.toInt() ?? 0,
      );
    } finally {
      if (ptr != nullptr) calloc.free(ptr);
    }
  }

  void pipelineFree(int handle) {
    ensureInitialized();
    try {
      _decode(_takeJson(_pipelineFree(handle)));
    } catch (_) {
      // 重复 free / 旧 DLL：忽略
    }
  }

  /// 筹码分桶：截止到 [cutoffX]（含）累加 chip_tick_bins / 三角兜底。
  ChipProfileData chipProfile({
    required List<KlineBar> bars,
    int? cutoffX,
    double bucketStep = 0.1,
  }) {
    ensureInitialized();
    final payload = <String, dynamic>{
      'bars': bars.map((b) => b.toJson()).toList(),
      if (cutoffX != null) 'cutoff_x': cutoffX,
      'bucket_step': bucketStep,
    };
    final ptr = _toNative(jsonEncode(payload));
    try {
      final data = _decode(_takeJson(_chipProfile(ptr)));
      return ChipProfileData.fromJson(Map<String, dynamic>.from(data as Map));
    } finally {
      if (ptr != nullptr) calloc.free(ptr);
    }
  }

  /// 流通股本时间线（通达信财务+除权除息，Rust 侧落盘缓存）。
  /// 返回 null 表示该代码无数据/取数失败（调用方按无衰减处理）。
  Map<String, dynamic>? loadFloatShares({
    String? dataRoot,
    required String code,
    bool refresh = false,
  }) {
    ensureInitialized();
    final payload = <String, dynamic>{
      if (dataRoot != null) 'data_root': dataRoot,
      'code': code,
      'refresh': refresh,
    };
    final ptr = _toNative(jsonEncode(payload));
    try {
      final data = _decode(_takeJson(_loadFloatShares(ptr)));
      if (data is Map) return Map<String, dynamic>.from(data);
      return null;
    } finally {
      if (ptr != nullptr) calloc.free(ptr);
    }
  }

  /// 兼容旧调用：仅返回合并线框。
  List<KlineCombineFrame> buildKlineCombineFrames(
    List<KlineBar> bars, {
    bool truncationCheck = true,
    bool earlyDynamicUnit = true,
  }) {
    return buildKlineCombineBundle(
      bars,
      truncationCheck: truncationCheck,
      earlyDynamicUnit: earlyDynamicUnit,
    ).frames;
  }

  /// ML：按稠密向量 + 外部模型打分（chan_ml_v1 / 简化 XGB JSON）。
  double mlPredict({
    required String modelPath,
    required List<double> dense,
  }) {
    ensureInitialized();
    final payload = <String, dynamic>{
      'model_path': modelPath,
      'dense': dense,
    };
    final ptr = _toNative(jsonEncode(payload));
    try {
      final data = _decode(_takeJson(_mlPredict(ptr)));
      final map = Map<String, dynamic>.from(data as Map);
      return (map['score'] as num?)?.toDouble() ?? 0;
    } finally {
      if (ptr != nullptr) calloc.free(ptr);
    }
  }
}

/// Phase 1.5：图表会话 = 一个 Rust PipelineState；Flutter 只存 handle + presentation cache。
/// 前进：首包 Full Snapshot，其后 append_delta + mergeDelta；失败回退 snapshot。
/// 步退：有当步仓则直接返回快照（Rust 仓保持最长前缀），禁止整段 reset+replay。
/// 无当步仓才 reset + replay。换股/换周期/截断开关仍 dispose 后重建。
class ChanPipelineSession {
  ChanPipelineSession._(
    this._bridge,
    this.handle,
    this.truncationCheck,
    this.earlyDynamicUnit, {
    this.preFirstHighHigh = true,
    this.preferDelta = true,
    this.cacheStore,
    this.datasetLength = 0,
    this.useSlimSnapshots = false,
    this.featurePrefixProvider,
  });

  final ChanBridge _bridge;
  final int handle;
  final bool truncationCheck;
  final bool earlyDynamicUnit;
  /// 首分型前首框包含口径：true=高高（默认），false=低低；全层同构。
  final bool preFirstHighHigh;

  /// false=全程 Full Snapshot（对照路径）；true=首包 Full + 后续 Delta。
  final bool preferDelta;
  final PipelineStateCacheStore? cacheStore;
  final int datasetLength;

  /// 十字线 asOf 会话专用：Rust 只回结构快照，逐根特征从主会话前缀补回。
  final bool useSlimSnapshots;
  final List<BarCrosshairFeature>? Function(int len)? featurePrefixProvider;
  /// 走完循环可跳过 k1 分析等纯展示表；冻段/合并框仍解析（比例/节奏与单步同口径）。
  /// 末根关掉，补齐 k1 展示字段。
  bool slimDeltaStructure = false;
  final PresentationCache cache = PresentationCache();
  int _len = 0;
  bool _alive = true;
  Timer? _cacheSaveTimer;
  Timer? _cacheRetryTimer;
  int? _pendingCacheSaveLen;

  /// 创建会话（Rust 侧 new PipelineState）
  factory ChanPipelineSession.create({
    bool truncationCheck = true,
    bool earlyDynamicUnit = true,
    bool preFirstHighHigh = true,
    bool preferDelta = true,
    PipelineStateCacheStore? cacheStore,
    int datasetLength = 0,
    int initialMaxLen = 0,
    bool useSlimSnapshots = false,
    List<BarCrosshairFeature>? Function(int len)? featurePrefixProvider,
    ChanBridge? bridge,
  }) {
    final b = bridge ?? ChanBridge.instance;
    final h = b.pipelineCreate(
      truncationCheck: truncationCheck,
      earlyDynamicUnit: earlyDynamicUnit,
      preFirstHighHigh: preFirstHighHigh,
    );
    final session = ChanPipelineSession._(
      b,
      h,
      truncationCheck,
      earlyDynamicUnit,
      preFirstHighHigh: preFirstHighHigh,
      preferDelta: preferDelta,
      cacheStore: cacheStore,
      datasetLength: datasetLength,
      useSlimSnapshots: useSlimSnapshots,
      featurePrefixProvider: featurePrefixProvider,
    );
    if (cacheStore != null && initialMaxLen > 0) {
      for (final file in cacheStore.stateFilesAtMost(initialMaxLen)) {
        try {
          final restored = b.pipelineRestoreCache(
            h,
            path: file.path,
            dataKey: cacheStore.dataKey,
            maxLen: initialMaxLen,
          );
          if (restored.restored) {
            session._len = restored.len;
            session.cache.seedFromFull(b.pipelineSnapshot(h));
            break;
          }
          cacheStore.remove(file);
        } catch (_) {
          cacheStore.remove(file);
        }
      }
    }
    return session;
  }

  int get len => _len;
  bool get isAlive => _alive;
  KlineCombineBundle get cachedBundle => cache.bundle;

  bool get _slimActive => useSlimSnapshots && _bridge.supportsSlimSnapshot;

  KlineCombineBundle _hydrateFeatures(KlineCombineBundle bundle, int len) {
    if (bundle.barFeatures.isNotEmpty || len <= 0) return bundle;
    final feats = featurePrefixProvider?.call(len);
    if (feats == null || feats.length < len) return bundle;
    return bundle.withBarFeatures(
      feats.length == len ? feats : feats.sublist(0, len),
    );
  }

  KlineCombineBundle _hydrateOrFull(KlineCombineBundle bundle, int len) {
    final hydrated = _hydrateFeatures(bundle, len);
    if (hydrated.barFeatures.length >= len) return hydrated;
    // 旧库忽略 slim 参数时 bundle 本身带特征；这里兜底只在缺前缀时走满量快照。
    return _bridge.pipelineSnapshot(handle);
  }

  KlineCombineBundle _currentSnapshotForCache() {
    if (!_slimActive) return _bridge.pipelineSnapshot(handle);
    final slim = _bridge.pipelineSnapshotSlim(handle);
    if (slim == null) return _bridge.pipelineSnapshot(handle);
    return _hydrateOrFull(slim, _len);
  }

  void _resetLocal() {
    _bridge.pipelineReset(handle);
    _len = 0;
    cache.reset();
  }

  /// 同步到可见前缀：短则优先当步仓，无仓才 reset+replay；长则继续 append。
  KlineCombineBundle syncTo(
    List<KlineBar> visible, {
    int? visibleCount,
  }) {
    if (!_alive) {
      throw StateError('PipelineSession 已 dispose');
    }
    final targetLen = visibleCount ?? visible.length;
    if (targetLen < 0 || targetLen > visible.length) {
      throw RangeError.range(targetLen, 0, visible.length, 'visibleCount');
    }
    if (targetLen == 0) {
      if (_len > 0) {
        _resetLocal();
      }
      return KlineCombineBundle.empty();
    }
    if (_len > targetLen) {
      final asOf = visible[targetLen - 1].idx;
      final snap = cache.snapshotAt(asOf, withBarFeatures: true);
      if (snap != null) {
        return snap;
      }
      final restored = _restoreClosestCheckpoint(targetLen);
      if (!restored) _resetLocal();
    } else if (_slimActive && targetLen - _len > 400) {
      // 大跨度前跳（如从早期检查点跳回末端）：直接从最近检查点重放，别逐根补几千根。
      _restoreClosestCheckpoint(targetLen);
    }
    final store = cacheStore;
    if ((_slimActive || targetLen - _len >= 64) &&
        _bridge.supportsAppendBatch) {
      try {
        while (_len < targetLen) {
          var chunkEnd = targetLen;
          if (store != null) {
            final nextCp = store.nextCheckpointAfter(
              _len,
              targetLen,
              datasetLength > 0 ? datasetLength : targetLen,
            );
            if (nextCp != null && nextCp < targetLen) chunkEnd = nextCp;
          }
          final wantBundle = chunkEnd == targetLen;
          final res = _bridge.pipelineAppendBatch(
            handle,
            visible.sublist(_len, chunkEnd),
            withBundle: wantBundle,
            slim: wantBundle && _slimActive,
          );
          _len = res.len;
          if (wantBundle) {
            final raw = res.bundle!;
            cache.seedFromFull(
              _slimActive ? _hydrateOrFull(raw, _len) : raw,
            );
          }
          if (store != null &&
              store.shouldCheckpoint(_len, datasetLength) &&
              !store.hasStateAtLength(_len)) {
            _writeCacheState(store, _len);
          }
        }
      } catch (_) {
        // 批量接口异常：重置后走兼容逐根链路，保证状态一致。
        _resetLocal();
      }
    }
    while (_len < targetLen) {
      _appendOne(visible[_len]);
      if (store != null &&
          store.shouldCheckpoint(_len, datasetLength) &&
          !store.hasStateAtLength(_len)) {
        _writeCacheState(store, _len);
      }
    }
    if (_len == targetLen && !(store?.hasStateAtLength(_len) ?? false)) {
      _scheduleCacheSave();
    }
    return cache.bundle;
  }

  /// Resolve an exact as-of prefix without copying the full bar list. A restored
  /// checkpoint always ends at or before the target, then only the suffix replays.
  KlineCombineBundle? bundleAtAsOf(List<KlineBar> bars, int asOf) {
    if (asOf < 0 || bars.isEmpty) return null;
    var low = 0;
    var high = bars.length;
    while (low < high) {
      final mid = low + ((high - low) >> 1);
      if (bars[mid].idx < asOf) {
        low = mid + 1;
      } else {
        high = mid;
      }
    }
    if (low >= bars.length || bars[low].idx != asOf) return null;
    final targetLen = low + 1;
    if (_len == 0) _restoreClosestCheckpoint(targetLen);
    return syncTo(bars, visibleCount: targetLen);
  }

  bool _restoreClosestCheckpoint(int maxLen) {
    final store = cacheStore;
    if (store == null) return false;
    for (final file in store.stateFilesAtMost(maxLen)) {
      try {
        final restored = _bridge.pipelineRestoreCache(
          handle,
          path: file.path,
          dataKey: store.dataKey,
          maxLen: maxLen,
        );
        if (restored.restored && restored.len <= maxLen) {
          _len = restored.len;
          if (_slimActive) {
            cache.reset();
            // 恰好停在检查点上：立即补一份当前快照；还需向前重放时等最终 bundle 再落仓。
            if (_len == maxLen) {
              cache.seedFromFull(_currentSnapshotForCache());
            }
          } else {
            cache.seedFromFull(_bridge.pipelineSnapshot(handle));
          }
          return true;
        }
        store.remove(file);
      } catch (_) {
        store.remove(file);
      }
    }
    return false;
  }

  void _scheduleCacheSave() {
    final store = cacheStore;
    if (store == null || _len <= 0) return;
    final lenAtSchedule = _len;
    _pendingCacheSaveLen = lenAtSchedule;
    _cacheSaveTimer?.cancel();
    _cacheSaveTimer = Timer(const Duration(milliseconds: 900), () {
      if (!_alive || _len != lenAtSchedule) return;
      _writeCacheState(store, lenAtSchedule);
    });
  }

  void _writeCacheState(
    PipelineStateCacheStore store,
    int len, {
    bool retryIfBusy = true,
  }) {
    if (!_alive || len <= 0 || _len != len) return;
    try {
      final queued = _bridge.pipelineSaveCacheAsync(
        handle,
        path: store.pathForLength(len),
        dataKey: store.dataKey,
        expectedLen: len,
      );
      if (queued) {
        _pendingCacheSaveLen = null;
        store.schedulePrune();
        return;
      }
    } catch (_) {
      // Persistence is an optimization; normal in-memory calculation remains valid.
      return;
    }
    if (retryIfBusy && _alive && _len == len) {
      _pendingCacheSaveLen = len;
      _cacheRetryTimer?.cancel();
      _cacheRetryTimer = Timer(const Duration(milliseconds: 300), () {
        _writeCacheState(store, len);
      });
    }
  }

  void _appendOne(KlineBar bar) {
    final canDelta = preferDelta &&
        _bridge.supportsAppendDelta &&
        !cache.isEmpty &&
        cache.len == _len;
    if (canDelta) {
      try {
        final d = _bridge.supportsAppendSparse
            ? _bridge.pipelineAppendSparseDelta(handle, bar)
            : _bridge.pipelineAppendDelta(
                handle,
                bar,
                slim: slimDeltaStructure,
              );
        cache.mergeDelta(d);
        _len += 1;
        return;
      } catch (_) {
        // Rust 若已 append，snapshot 根数=_len+1 → Full 回填，禁止再 append
      }
    }
    // Delta 半成功或旧 DLL：Rust 已吃进这根则只回填 Full
    try {
      if (_bridge.pipelineLen(handle) == _len + 1) {
        cache.seedFromFull(_bridge.pipelineSnapshot(handle));
        _len += 1;
        return;
      }
    } catch (_) {}
    final full = _bridge.pipelineAppend(handle, bar);
    cache.seedFromFull(full);
    _len += 1;
  }

  void dispose() {
    if (!_alive) return;
    _cacheSaveTimer?.cancel();
    _cacheRetryTimer?.cancel();
    final pendingLen = _pendingCacheSaveLen;
    final store = cacheStore;
    if (pendingLen != null && store != null) {
      _writeCacheState(store, pendingLen, retryIfBusy: false);
    }
    _alive = false;
    _bridge.pipelineFree(handle);
    _len = 0;
    cache.reset();
  }
}
