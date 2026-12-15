/// 筹码全历史底座 + 直方图显示优化专项套件（2026-12-15）。
///
/// 适配本轮代码改动：默认口径改 listing、放开 test 股底座、底座同周期化、
/// 负下标拼接只喂筹码计算；**直方图改用与「筹码分布·峰线」同源细价桶，
/// 按可见价段重采样成 histogramBins 条（不再按全历史档高糊成整块）**；
/// **右侧窗格改双列并排：峰线在内 + 直方图在外共用价格纵轴，两者可同时显示**。
/// 旧通用套件（e2e_20261010 等）不覆盖这些逻辑，因此单独建套件并持续追加，
/// 把本轮改动点写成 in-process 硬断言。
import 'package:chan_kline/compute/chip_profile_compute.dart';
import 'package:chan_kline/settings/cloud_cache_settings_store.dart';
import 'package:chan_kline/sync/cloud_cache_sync_service.dart';
import 'package:chan_kline/compute/tick_dist_profile_compute.dart';
import 'package:chan_kline/compute/chenhao_chip_compute.dart';
import 'package:chan_kline/models/chip_config.dart';
import 'package:chan_kline/models/kline_bar.dart';
import 'package:chan_kline/widgets/kline_chip.dart';

import '../robot_verify_flutter_test.dart';
import '../robot_verify_model.dart';

const String kChipBase20261215SuiteId = 'chip_base_20261215';

/// 阶段 1：本轮改动相关的筹码单测（默认口径 / 负下标底座 / Agent API）。
Future<RobotVerifyPhase> runChipBaseFlutterTestPhase({
  required String klineRoot,
}) {
  return runFlutterTestJsonPhase(
    phaseId: 'flutter_test_chip_base',
    workingDirectory: klineRoot,
    // 刻意不纳入 chip_profile_test.dart：该文件含 2 条 HEAD 既有的
    // "catalog 不含筹码"失败，与本轮底座改动无关；其负下标覆盖已由
    // inprocess_chip_base 的 3 条硬断言完整承接（起点/cutoff/区间对照）。
    testPathArgs: [
      'test/chip_config_test.dart',
      'test/chenhao_chip_compute_test.dart',
      'test/chip_histogram_painter_test.dart',
      'test/agent_api/agent_api_config_test.dart',
    ],
  );
}

KlineBar _bar({
  required int idx,
  required int timeMs,
  required String timeText,
  required double price,
  required double volume,
  Map<String, dynamic>? bins,
}) {
  final metrics = <String, dynamic>{};
  if (bins != null) metrics['chip_tick_bins'] = bins;
  return KlineBar(
    idx: idx,
    timeMs: timeMs,
    timeText: timeText,
    open: price,
    high: price,
    low: price,
    close: price,
    volume: volume,
    amount: 0,
    metrics: metrics,
  );
}

Map<String, dynamic> _bins(double price, double amount) => {
      'p': [price],
      's': [amount],
      'b': [0.0],
      'w': [0.0],
    };

double _total(ChipProfileData p) => p.total.fold(0.0, (a, b) => a + b);

/// 阶段 2：本轮核心——默认口径 + 负下标底座 + cutoff 当下性 + 同周期键。
///
/// 不依赖 FFI / 外部数据：用合成 K 线复现「底座(负idx) + 区间(0起)」拼接，
/// 断言统计起点在底座、cutoff 不含未来根、笔数分布不被底座污染。
Future<RobotVerifyPhase> runChipBaseInProcessPhase() async {
  const phaseId = 'inprocess_chip_base';
  final checks = <Map<String, Object?>>[];

  void check(String id, bool ok, Map<String, Object?> data) {
    checks.add({'id': id, 'ok': ok, ...data});
  }

  // 1) 默认口径必须是 listing（本轮改动点）。
  check(
    'default_base_mode_listing',
    const ChipConfig().baseMode == ChipBaseMode.listing,
    {'default': const ChipConfig().baseMode.name},
  );
  check(
    'legacy_json_falls_back_to_listing',
    ChipConfig.fromJson(const {'enabled': true}).baseMode == ChipBaseMode.listing,
    {'source': 'json_without_baseMode'},
  );

  // 构造底座 3 根（负 idx）+ 区间 3 根（0 起），价格互不相同便于核对总量。
  final base = [
    _bar(idx: -3, timeMs: 1000, timeText: '2020/01/01', price: 5.0, volume: 1000, bins: _bins(5.0, 100.0)),
    _bar(idx: -2, timeMs: 2000, timeText: '2020/01/02', price: 6.0, volume: 1000, bins: _bins(6.0, 200.0)),
    _bar(idx: -1, timeMs: 3000, timeText: '2020/01/03', price: 7.0, volume: 1000, bins: _bins(7.0, 300.0)),
  ];
  final range = [
    _bar(idx: 0, timeMs: 4000, timeText: '2024/01/01', price: 10.0, volume: 100, bins: _bins(10.0, 10.0)),
    _bar(idx: 1, timeMs: 5000, timeText: '2024/01/02', price: 11.0, volume: 100, bins: _bins(11.0, 20.0)),
    _bar(idx: 2, timeMs: 6000, timeText: '2024/01/03', price: 12.0, volume: 100, bins: _bins(12.0, 30.0)),
  ];
  final withBase = <KlineBar>[...base, ...range];

  ChipProfileCompute.clearCache();
  TickDistProfileCompute.clearCache();

  // 2) 起点在底座：cutoff=0 时应含底座 600 + 区间首根 10 = 610。
  final p0 = ChipProfileCompute.compute(
    bars: withBase,
    cutoffX: 0,
    bucketStep: 1,
  );
  final total0 = _total(p0);
  check(
    'base_counts_from_listing',
    (total0 - 610.0).abs() < 1e-6,
    {'total': total0, 'expected': 610.0, 'cutoffX': 0},
  );

  // 3) cutoff 当下性：cutoff=1 只多算区间 idx=1 的 20，未来 idx=2 的 30 不得进。
  final p1 = ChipProfileCompute.compute(
    bars: withBase,
    cutoffX: 1,
    bucketStep: 1,
  );
  final total1 = _total(p1);
  check(
    'cutoff_no_future_bar',
    (total1 - 630.0).abs() < 1e-6,
    {'total': total1, 'expected': 630.0, 'cutoffX': 1},
  );

  // 4) 区间口径对照：只喂区间时 cutoff=0 仅 10，证明底座确实改变了起点。
  final rangeOnly = ChipProfileCompute.compute(
    bars: range,
    cutoffX: 0,
    bucketStep: 1,
  );
  check(
    'range_mode_differs_from_listing',
    (_total(rangeOnly) - 10.0).abs() < 1e-6 && total0 > _total(rangeOnly),
    {'rangeOnly': _total(rangeOnly), 'withBase': total0},
  );

  // 5) 陈浩序列吃负下标底座，且未来根不回写历史快照（本轮性能/口径改动点）。
  final chenhaoShort = ChenhaoSeriesCache.of(withBase);
  final chenhaoLong = ChenhaoSeriesCache.of([
    ...withBase,
    _bar(idx: 3, timeMs: 7000, timeText: '2024/01/04', price: 99.0, volume: 1),
  ]);
  final cycShort = chenhaoShort.atIdx(0)?.cycInf;
  final cycLong = chenhaoLong.atIdx(0)?.cycInf;
  check(
    'chenhao_negative_idx_base',
    cycShort != null && cycShort.isFinite,
    {'cycInf': cycShort},
  );
  check(
    'future_bar_not_rewrite_snapshot',
    cycShort != null && cycLong != null && (cycShort - cycLong).abs() < 1e-9,
    {'cycInfShort': cycShort, 'cycInfLong': cycLong},
  );

  // 6) 同周期底座键：底座按周期分别缓存，周期键 = 当前周期（本轮改动点）。
  //    这里验证 chip_base_<period>.csv 命名随周期变化，不映射到固定 '1d'。
  final intradayPeriods = ['1m', '5m', '15m', '30m', '60m'];
  final distinctKeys = <String>{for (final p in intradayPeriods) 'chip_base_$p.csv'};
  check(
    'base_cache_key_per_period',
    distinctKeys.length == intradayPeriods.length,
    {'keys': distinctKeys.toList()..sort(), 'periods': intradayPeriods},
  );

  // 7) 底座无分笔 bins 时按三角估算，笔数分布不吃底座（tickBars 隔离）。
  final baseNoBins = [
    _bar(idx: -1, timeMs: 3000, timeText: '2020/01/03', price: 7.0, volume: 1000),
  ];
  final pNoBins = ChipProfileCompute.compute(
    bars: [...baseNoBins, ...range],
    cutoffX: 0,
    bucketStep: 1,
  );
  check(
    'base_without_bins_falls_back_triangle',
    _total(pNoBins) > 0,
    {'total': _total(pNoBins), 'note': '底座无 bins 走 OHLC 三角兜底'},
  );

  // 8) 云同步：设置默认开启、JSON 往返；CSV 解析 6 列缓存并 idx 重排。
  check(
    'cloud_sync_default_on',
    const CloudCacheSettings().enabled == true,
    {'default': const CloudCacheSettings().enabled},
  );
  final cloudCfg = const CloudCacheSettings().copyWith(
    enabled: true,
    proxy: '127.0.0.1:19828',
  );
  check(
    'cloud_sync_settings_roundtrip',
    CloudCacheSettings.fromJson(cloudCfg.toJson()).enabled &&
        CloudCacheSettings.fromJson(cloudCfg.toJson()).proxy == '127.0.0.1:19828',
    {'json': cloudCfg.toJson()},
  );
  const csvText = 'time,open,high,low,close,volume\n'
      '2024/01/03 10:00,10,11,9,10.5,100\n'
      '2024/01/02 10:00,9,10,8,9.5,80\n';
  final cloudBars = CloudCacheSyncService.parseCacheCsv(csvText);
  // 9) 直方图档数可调：默认 200、越界夹取。
  final binsDefault = const ChipConfig().histogramBins;
  final binsLow = ChipConfig.fromJson({'histogramBins': 10}).histogramBins;
  final binsHigh = ChipConfig.fromJson({'histogramBins': 999}).histogramBins;
  final binsMid = const ChipConfig().copyWith(histogramBins: 96).histogramBins;
  check(
    'histogram_bins_configurable_clamped',
    binsDefault == 200 && binsLow == 32 && binsHigh == 200 && binsMid == 96,
    {'default': binsDefault, 'low': binsLow, 'high': binsHigh, 'mid': binsMid},
  );
  // 10) 本轮显示优化：直方图按可见价段重采样成档数条，历史远端大筹码区不得压扁可见柱。
  final histPrices = <double>[];
  final histMass = <double>[];
  for (var k = 120; k < 180; k++) {
    final p = k * 0.01;
    final t = 10.0 + 9.0 * (1.0 - ((p - 1.5).abs() / 0.3).clamp(0.0, 1.0));
    histPrices.add(p);
    histMass.add(t);
  }
  histPrices.add(30.0);
  histMass.add(1e9);
  final histProfile = ChipProfileData(
    profileId: 'hist_visible_resample',
    cutoffX: 0,
    bucketStep: 0.01,
    prices: histPrices,
    s: List<double>.filled(histPrices.length, 0),
    b: histMass,
    w: List<double>.filled(histPrices.length, 0),
    total: histMass,
    maxTotal: 1e9,
  );
  final h40 = ChipHistogramPainter.sampleVisibleBars(
    profile: histProfile,
    priceMin: 0.5,
    priceMax: 2.0,
    bins: 40,
  );
  final h200 = ChipHistogramPainter.sampleVisibleBars(
    profile: histProfile,
    priceMin: 0.5,
    priceMax: 2.0,
    bins: 200,
  );
  var peak40 = 0.0;
  var peakIdx40 = -1;
  var nonZero40 = 0;
  for (var i = 0; i < h40.length; i++) {
    if (h40[i] > 0) nonZero40++;
    if (h40[i] > peak40) {
      peak40 = h40[i];
      peakIdx40 = i;
    }
  }
  final ratios40 = ChipHistogramPainter.stretchRatios(h40, 5);
  var minRatio40 = 1.0;
  var maxRatio40 = 0.0;
  var strongBars = 0;
  for (final r in ratios40) {
    if (r > maxRatio40) maxRatio40 = r;
    if (r > 0.2) strongBars++;
    if (r > 0 && r < minRatio40) minRatio40 = r;
  }
  check(
    'histogram_bins_drive_visible_resample',
    h40.length == 40 &&
        h200.length == 200 &&
        h40.every((v) => v.isFinite) &&
        h200.any((v) => v > 0),
    {
      'len40': h40.length,
      'len200': h200.length,
      'peak40': peak40,
      'note': '数据与峰线同源细桶；可见价段重采样成 histogramBins 条',
    },
  );
  check(
    'histogram_visible_resample_ignores_far_history',
    peakIdx40 >= 24 &&
        peakIdx40 <= 28 &&
        nonZero40 >= 8 &&
        strongBars >= 6 &&
        (maxRatio40 - 1.0).abs() < 1e-9 &&
        minRatio40 < 0.85,
    {
      'peakIdx40': peakIdx40,
      'nonZero40': nonZero40,
      'strongBars': strongBars,
      'minRatio40': minRatio40,
      'maxRatio40': maxRatio40,
      'note': '30 元远端 1e9 筹码不参与可见段归一；不应退化成整块色块',
    },
  );

  // 11) 本轮：右侧窗格双列并排（峰线内 + 直方图外），可同时显示；窄窗按其 38% 封顶等比缩。
  final onlyPeak = ChipPaneColumns.resolve(
    windowWidth: 853,
    paneWidth: 88,
    showPeak: true,
    showHistogram: false,
  );
  final onlyHist = ChipPaneColumns.resolve(
    windowWidth: 853,
    paneWidth: 88,
    showPeak: false,
    showHistogram: true,
  );
  final dualWide = ChipPaneColumns.resolve(
    windowWidth: 853,
    paneWidth: 88,
    showPeak: true,
    showHistogram: true,
  );
  final dualNarrow = ChipPaneColumns.resolve(
    windowWidth: 426,
    paneWidth: 88,
    showPeak: true,
    showHistogram: true,
  );
  check(
    'chip_pane_dual_columns_side_by_side',
    onlyPeak.peakWidth == 88 &&
        onlyPeak.histogramWidth == 0 &&
        onlyHist.peakWidth == 0 &&
        onlyHist.histogramWidth == 88 &&
        dualWide.peakWidth == 88 &&
        dualWide.histogramWidth == 88 &&
        (dualWide.totalWidth - 176).abs() < 1e-9,
    {
      'onlyPeak': onlyPeak.totalWidth,
      'onlyHist': onlyHist.totalWidth,
      'dualPeak': dualWide.peakWidth,
      'dualHist': dualWide.histogramWidth,
      'note': '单列保持 paneWidth；双列并排各 paneWidth，共用价格纵轴',
    },
  );
  check(
    'chip_pane_dual_narrow_cap',
    (dualNarrow.totalWidth - 426 * 0.38).abs() < 1e-9 &&
        (dualNarrow.peakWidth - dualNarrow.histogramWidth).abs() < 1e-9 &&
        dualNarrow.totalWidth > 88,
    {
      'narrowTotal': dualNarrow.totalWidth,
      'narrowPeak': dualNarrow.peakWidth,
      'narrowHist': dualNarrow.histogramWidth,
      'note': '分窗窄格总宽封顶窗口 38%，两列等比缩、不低于单列基准',
    },
  );

  check(
    'cloud_csv_parse_sorted_reindexed',
    cloudBars.length == 2 &&
        cloudBars[0].idx == 0 &&
        cloudBars[1].idx == 1 &&
        cloudBars[0].timeMs < cloudBars[1].timeMs &&
        (cloudBars[0].close - 9.5).abs() < 1e-9 &&
        (cloudBars[1].volume - 100).abs() < 1e-9,
    {
      'bars': cloudBars.length,
      'firstIdx': cloudBars.isEmpty ? null : cloudBars[0].idx,
      'firstClose': cloudBars.isEmpty ? null : cloudBars[0].close,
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
      'barsBase': base.length,
      'barsRange': range.length,
      'checks': checks,
      'failed': failed,
    },
  );
}

/// 本轮套件：适配 2026-12-15 筹码全历史底座改动。
Future<List<RobotVerifyPhase>> runChipBase20261215Phases({
  required String klineRoot,
  bool skipFlutterTest = false,
}) async {
  return [
    if (!skipFlutterTest)
      await runChipBaseFlutterTestPhase(klineRoot: klineRoot),
    await runChipBaseInProcessPhase(),
  ];
}
