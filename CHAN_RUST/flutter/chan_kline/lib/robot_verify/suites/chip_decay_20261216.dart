/// 筹码换手衰减 + 流通股本 + FFI 测试库路径专项套件（2026-12-16）。
///
/// 适配本轮代码改动：
/// 1. 筹码衰减：alpha = 换手率 × k（默认开启 k=1.0，可关可调 0~5），
///    C_t = C_{t-1} × (1 - clamp(alpha, 0, 0.999)) + 当根筹码，峰线与直方图共用；
/// 2. 流通股本时间线：按日期二分取当日流通股本（含历史除权变更）；
/// 3. 测试与配色修复：chart_level_line_style 基线断言主题化；Linux 开发/测试态
///    动态库查找兜底（flutter test 不设 LD_LIBRARY_PATH 也能加载 linux/native）。
import 'package:chan_kline/agent_api/agent_api_host.dart';
import 'package:chan_kline/agent_api/agent_config_key.dart';
import 'package:chan_kline/bridge/chan_bridge.dart';
import 'package:chan_kline/compute/chip_profile_compute.dart';
import 'package:chan_kline/models/chip_config.dart';
import 'package:chan_kline/models/float_shares.dart';
import 'package:chan_kline/models/kline_bar.dart';
import 'package:chan_kline/widgets/kline_chip.dart';

import '../robot_verify_flutter_test.dart';
import '../robot_verify_model.dart';

const String kChipDecay20261216SuiteId = 'chip_decay_20261216';

/// 阶段 1：本轮改动相关单测（含新增衰减单测、配色测试与 ABI 测试）。
Future<RobotVerifyPhase> runChipDecayFlutterTestPhase({
  required String klineRoot,
}) {
  return runFlutterTestJsonPhase(
    phaseId: 'flutter_test_chip_decay',
    workingDirectory: klineRoot,
    testPathArgs: [
      'test/chip_decay_test.dart',
      'test/chip_config_test.dart',
      'test/agent_api/agent_api_config_test.dart',
      'test/chart_level_line_style_test.dart',
      'test/chan_ffi_abi_test.dart',
    ],
  );
}

KlineBar _decayBar({
  required int idx,
  required double price,
  required double volume,
  required double turnover,
}) {
  return KlineBar(
    idx: idx,
    timeMs: idx * 86400000,
    timeText: '2024/01/0${idx + 1} 15:00',
    open: price,
    high: price,
    low: price,
    close: price,
    volume: 100,
    amount: 0,
    metrics: {
      'turnover_rate': turnover,
      'chip_tick_bins': {
        'p': [price],
        's': [volume],
        'b': [0.0],
        'w': [0.0],
      },
    },
  );
}

double _sAt(ChipProfileData p, double price) {
  final i = p.prices.indexWhere((e) => (e - price).abs() < 1e-9);
  return i < 0 ? 0.0 : p.s[i];
}

/// 阶段 2：本轮核心——衰减公式、配置开关/系数、流通股本时间线、
/// Linux 库加载兜底后的 ABI 与新 FFI 符号可用性。
Future<RobotVerifyPhase> runChipDecayInProcessPhase() async {
  const phaseId = 'inprocess_chip_decay';
  final checks = <Map<String, Object?>>[];

  void check(String id, bool ok, Map<String, Object?> data) {
    checks.add({'id': id, 'ok': ok, ...data});
  }

  // 1) 配置默认值与 JSON 往返：默认开启、k=1.0；缺失键回退；越界夹取。
  final cfg = const ChipConfig();
  final legacy = ChipConfig.fromJson(const {'enabled': true});
  final jsonOn = ChipConfig.fromJson(const {
    'enabled': true,
    'decayEnabled': true,
    'decayK': 2.5,
  });
  final jsonOff = ChipConfig.fromJson(const {
    'enabled': true,
    'decayEnabled': false,
    'decayK': 0.0,
  });
  final clampedHigh = ChipConfig.fromJson(const {'decayK': 9.0});
  final clampedLow = ChipConfig.fromJson(const {'decayK': -3.0});
  final roundtrip = ChipConfig.fromJson(
    const ChipConfig(decayEnabled: false, decayK: 1.75).toJson(),
  );
  check(
    'decay_config_defaults_and_roundtrip',
    cfg.decayEnabled == true &&
        (cfg.decayK - 1.0).abs() < 1e-9 &&
        legacy.decayEnabled == true &&
        (legacy.decayK - 1.0).abs() < 1e-9 &&
        jsonOn.decayEnabled == true &&
        (jsonOn.decayK - 2.5).abs() < 1e-9 &&
        jsonOff.decayEnabled == false &&
        jsonOff.decayK == 0.0 &&
        (clampedHigh.decayK - 5.0).abs() < 1e-9 &&
        clampedLow.decayK == 0.0 &&
        roundtrip.decayEnabled == false &&
        (roundtrip.decayK - 1.75).abs() < 1e-9,
    {
      'defaultEnabled': cfg.decayEnabled,
      'defaultK': cfg.decayK,
      'clampedHigh': clampedHigh.decayK,
      'clampedLow': clampedLow.decayK,
    },
  );

  // 2) Agent API 键：chip_decay / chip_decay_k 合法值解析与越界拒绝。
  var apiOk = false;
  String apiDetail = '';
  try {
    final d1 = parseAgentConfigChange('chip_decay', '0');
    final d2 = parseAgentConfigChange('chip_decay', '开');
    final k1 = parseAgentConfigChange('chip_decay_k', '0.5');
    var rejected = false;
    try {
      parseAgentConfigChange('chip_decay_k', '6');
    } on AgentApiError {
      rejected = true;
    }
    apiOk = d1.key == AgentConfigKey.chipDecay &&
        d1.asBool == false &&
        d2.asBool == true &&
        k1.key == AgentConfigKey.chipDecayK &&
        (k1.asNum! - 0.5).abs() < 1e-9 &&
        rejected;
  } catch (e) {
    apiDetail = '$e';
  }
  check(
    'agent_config_decay_keys',
    apiOk,
    {'ok': apiOk, if (apiDetail.isNotEmpty) 'error': apiDetail},
  );

  // 3) 衰减公式：当根先按换手率×k衰减旧筹码，再加当根新筹码。
  final bars = [
    _decayBar(idx: 0, price: 10.0, volume: 100.0, turnover: 0.0),
    _decayBar(idx: 1, price: 20.0, volume: 100.0, turnover: 0.5),
  ];
  ChipProfileCompute.clearCache();
  final off = ChipProfileCompute.compute(
    bars: bars,
    cutoffX: 1,
    bucketStep: 1,
    decayEnabled: false,
  );
  final on = ChipProfileCompute.compute(
    bars: bars,
    cutoffX: 1,
    bucketStep: 1,
    decayEnabled: true,
    decayK: 1.0,
  );
  final k2 = ChipProfileCompute.compute(
    bars: bars,
    cutoffX: 1,
    bucketStep: 1,
    decayEnabled: true,
    decayK: 2.0,
  );
  final offAgain = ChipProfileCompute.compute(
    bars: bars,
    cutoffX: 1,
    bucketStep: 1,
    decayEnabled: false,
  );
  check(
    'decay_formula_and_cache_isolation',
    (_sAt(off, 10.0) - 100.0).abs() < 1e-9 &&
        (_sAt(off, 20.0) - 100.0).abs() < 1e-9 &&
        (_sAt(on, 10.0) - 50.0).abs() < 1e-9 &&
        (_sAt(on, 20.0) - 100.0).abs() < 1e-9 &&
        (_sAt(k2, 10.0) - 0.1).abs() < 1e-9 &&
        (_sAt(k2, 20.0) - 100.0).abs() < 1e-9 &&
        (_sAt(offAgain, 10.0) - 100.0).abs() < 1e-9,
    {
      'off10': _sAt(off, 10.0),
      'on10': _sAt(on, 10.0),
      'k2_10': _sAt(k2, 10.0),
      'newBar20': _sAt(on, 20.0),
      'offAgain10': _sAt(offAgain, 10.0),
    },
  );
  // cutoff 当下性：首根 cutoff=0 时仅含首根，不能把未来根衰减/筹码带进来。
  final p0 = ChipProfileCompute.compute(
    bars: bars,
    cutoffX: 0,
    bucketStep: 1,
    decayEnabled: true,
  );
  final total0 = p0.total.fold<double>(0.0, (a, b) => a + b);
  check(
    'decay_cutoff_no_future',
    (total0 - 100.0).abs() < 1e-9,
    {'total0': total0, 'expected': 100.0},
  );

  // 4) 流通股本时间线：日期二分命中当日/历史变更/上市前回退。
  final tl = FloatSharesTimeline.fromJson(const {
    'code': '002269',
    'fetched_at': 1,
    'latest_float_shares': 1500.0,
    'latest_total_shares': 2000.0,
    'initial_float_shares': 1000.0,
    'timeline': [
      {'date': 20080828, 'float_shares': 1000.0},
      {'date': 20150512, 'float_shares': 2500.0},
      {'date': 20251231, 'float_shares': 1500.0},
    ],
  });
  final before = tl.floatSharesAt(20080827);
  final first = tl.floatSharesAt(20080828);
  final mid = tl.floatSharesAt(20150512);
  final between = tl.floatSharesAt(20200101);
  final latest = tl.floatSharesAt(20251231);
  final after = tl.floatSharesAt(20261216);
  check(
    'float_shares_timeline_lookup',
    before == 1000.0 &&
        first == 1000.0 &&
        mid == 2500.0 &&
        between == 2500.0 &&
        latest == 1500.0 &&
        after == 1500.0,
    {
      'before': before,
      'first': first,
      'mid': mid,
      'between': between,
      'latest': latest,
      'after': after,
    },
  );

  // 5) FFI 加载与新增符号：ABI 6 + chan_load_float_shares 可调用（非法代码报业务错）。
  var abi = -1;
  var symbolOk = false;
  String ffiErr = '';
  try {
    abi = ChanBridge.instance.loadedFfiAbiVersion;
    try {
      ChanBridge.instance.loadFloatShares(code: 'bad');
    } on StateError catch (e) {
      symbolOk = e.toString().contains('流通股本只支持 6 位数字');
    }
  } catch (e) {
    ffiErr = '$e';
  }
  check(
    'ffi_abi6_and_float_share_symbol',
    abi == kChanFfiAbiVersion && symbolOk,
    {
      'abi': abi,
      'expectedAbi': kChanFfiAbiVersion,
      'symbolOk': symbolOk,
      if (ffiErr.isNotEmpty) 'error': ffiErr,
    },
  );

  final failed = <String>[
    for (final c in checks)
      if (c['ok'] != true) c['id'] as String,
  ];
  return RobotVerifyPhase(
    id: phaseId,
    ok: failed.isEmpty,
    details: {
      'checks': checks,
      'failed': failed,
    },
  );
}

/// 本轮套件：2026-12-16 筹码衰减 + 流通股本 + FFI 测试路径与配色测试修复。
Future<List<RobotVerifyPhase>> runChipDecay20261216Phases({
  required String klineRoot,
  bool skipFlutterTest = false,
}) async {
  return [
    if (!skipFlutterTest)
      await runChipDecayFlutterTestPhase(klineRoot: klineRoot),
    await runChipDecayInProcessPhase(),
  ];
}
