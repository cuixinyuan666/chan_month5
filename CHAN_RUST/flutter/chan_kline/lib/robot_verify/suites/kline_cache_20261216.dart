/// K 线缓存本地化专项套件（2026-12-16）。
///
/// 适配本轮代码改动：
/// 1. 移除 APP 内 GitHub 缓存云同步（工作台开关/代理/状态、后台自动 commit+push、
///    加载时 git pull）——相关文件、脚本与界面入口已删除；
/// 2. 加载成功照旧把 CSV 缓存写进仓库目录 `a_Data/.kline_cache/<代码>/<周期>_<起>_<止>.csv`，
///    不做任何 git 网络操作，随下次正常 commit + push 上传；
/// 3. 加载时优先读本地仓库缓存（同代码+周期+起止时间），其它机器 pull 后直接命中加载。
import 'dart:io';

import 'package:chan_kline/data/kline_cache_store.dart';
import 'package:chan_kline/models/kline_bar.dart';

import '../robot_verify_flutter_test.dart';
import '../robot_verify_model.dart';
import '../robot_verify_paths.dart';

const String kKlineCache20261216SuiteId = 'kline_cache_20261216';

/// 阶段 1：本轮改动相关单测。
Future<RobotVerifyPhase> runKlineCacheFlutterTestPhase({
  required String klineRoot,
}) {
  return runFlutterTestJsonPhase(
    phaseId: 'flutter_test_kline_cache',
    workingDirectory: klineRoot,
    testPathArgs: [
      'test/kline_cache_store_test.dart',
    ],
  );
}

KlineBar _cacheBar(int idx, String timeText, double close) {
  return KlineBar(
    idx: idx,
    timeMs: idx * 86400000,
    timeText: timeText,
    open: close,
    high: close,
    low: close,
    close: close,
    volume: 100,
    amount: 0,
  );
}

/// 阶段 2：本轮核心——本地缓存读写、默认股票命中、未被 gitignore、云同步已移除。
Future<RobotVerifyPhase> runKlineCacheInProcessPhase({
  required String klineRoot,
}) async {
  const phaseId = 'inprocess_kline_cache_local';
  final checks = <Map<String, Object?>>[];

  void check(String id, bool ok, Map<String, Object?> data) {
    checks.add({'id': id, 'ok': ok, ...data});
  }

  final repo = RobotVerifyPaths.resolveRepoRoot(klineRoot: klineRoot) ?? '';
  final dataRoot = repo.isEmpty
      ? ''
      : '$repo${Platform.pathSeparator}a_Data';

  // 1) CSV 解析：乱序按时间升序、idx 重排、跳过表头与坏行。
  const csvText = 'time,open,high,low,close,volume\n'
      '2024/01/03 10:00,10,11,9,10.5,100\n'
      'not-a-row\n'
      '2024/01/02 10:00,9,10,8,9.5,80\n';
  final parsed = KlineCacheStore.parseCsv(csvText);
  check(
    'cache_csv_parse_sorted_reindexed',
    parsed.length == 2 &&
        parsed[0].idx == 0 &&
        parsed[1].idx == 1 &&
        parsed[0].timeMs < parsed[1].timeMs &&
        (parsed[0].close - 9.5).abs() < 1e-9 &&
        (parsed[1].volume - 100).abs() < 1e-9,
    {
      'bars': parsed.length,
      'firstIdx': parsed.isEmpty ? null : parsed[0].idx,
      'firstClose': parsed.isEmpty ? null : parsed[0].close,
    },
  );

  // 2) 写盘 + 读回：路径规则与内容一致（模拟其它机器拿到缓存文件后的读取）。
  var roundtripOk = false;
  String roundtripErr = '';
  String? writtenPath;
  try {
    final tmp = await Directory.systemTemp.createTemp('kline_cache_verify_');
    try {
      writtenPath = await KlineCacheStore.write(
        dataRoot: tmp.path,
        code: '002269',
        period: '1d',
        tickSource: 'file',
        quoteMode: 'native',
        firstNTicks: 0,
        firstNBars: 0,
        fullHistory: false,
        requestedBegin: '2024/01/01 09:30:00',
        requestedEnd: '2024/12/31 15:00:00',
        bars: [
          _cacheBar(0, '2024/01/02 15:00:00', 9.5),
          _cacheBar(1, '2024/01/03 15:00:00', 10.5),
        ],
      );
      final read = writtenPath == null
          ? null
          : await KlineCacheStore.readBars(writtenPath);
      final verified = writtenPath == null
          ? null
          : await KlineCacheStore.readVerified(writtenPath);
      final missing =
          await KlineCacheStore.readBars('${tmp.path}/no_such_cache.csv');
      roundtripOk = writtenPath != null &&
          writtenPath.replaceAll('\\', '/').endsWith(
                '/.kline_cache/v2/002269/'
                '1d__src-file__mode-native__ft-0__fb-0__'
                '20240102150000_20240103150000.csv',
              ) &&
          read != null &&
          read.length == 2 &&
          read[0].idx == 0 &&
          (read[0].close - 9.5).abs() < 1e-9 &&
          (read[1].close - 10.5).abs() < 1e-9 &&
          verified != null &&
          verified.bars.length == 2 &&
          missing == null;
    } finally {
      await tmp.delete(recursive: true);
    }
  } catch (e) {
    roundtripErr = '$e';
  }
  check(
    'cache_write_read_roundtrip',
    roundtripOk,
    {
      'written': writtenPath,
      if (roundtripErr.isNotEmpty) 'error': roundtripErr,
    },
  );

  // 3) 仓库内默认股票缓存命中：002269 / 1d / 2024-01-01~2024-12-31 的缓存文件
  //    已在仓库里，其它机器 pull 后按默认参数加载即可直接读出数据。
  final defaultPath = dataRoot.isEmpty
      ? ''
      : '$dataRoot${Platform.pathSeparator}.kline_cache'
          '${Platform.pathSeparator}002269'
          '${Platform.pathSeparator}1d_20240101093000_20241231150000.csv';
  final defaultBars =
      defaultPath.isEmpty ? null : await KlineCacheStore.readBars(defaultPath);
  check(
    'cache_repo_default_hit',
    defaultBars != null && defaultBars.isNotEmpty,
    {
      'path': defaultPath,
      'bars': defaultBars?.length ?? 0,
      'firstTime': defaultBars?.first.timeText,
      'lastTime': defaultBars?.last.timeText,
    },
  );

  // 4) 缓存目录不被 git 忽略：下次正常 commit + push 会把缓存文件一起带到远端。
  var ignoredOk = false;
  String ignoreDetail = '';
  if (repo.isNotEmpty) {
    try {
      final r = await Process.run(
        'git',
        ['check-ignore', '-q', 'a_Data/.kline_cache/002269/1d_20240101093000_20241231150000.csv'],
        workingDirectory: repo,
      );
      // git check-ignore：0 = 被忽略；1 = 未被忽略。
      ignoredOk = r.exitCode == 1;
      ignoreDetail = 'exit=${r.exitCode}';
    } catch (e) {
      ignoreDetail = '$e';
    }
  }
  check(
    'cache_not_gitignored',
    ignoredOk,
    {'repo': repo, 'detail': ignoreDetail},
  );

  // 5) APP 内 GitHub 云同步已彻底移除：脚本/服务/设置文件不存在，
  //    主界面与设置面板不再出现云同步入口或调用。
  final removedFiles = <String>[
    '$klineRoot/lib/sync/cloud_cache_sync_service.dart',
    '$klineRoot/lib/settings/cloud_cache_settings_store.dart',
    '$repo/CHAN_RUST/scripts/cloud_cache_sync.py',
  ];
  final stillExists = <String>[
    for (final p in removedFiles)
      if (p.isNotEmpty && File(p).existsSync()) p,
  ];
  var uiLeft = <String>[];
  try {
    for (final entry in <String, List<String>>{
      '$klineRoot/lib/main.dart': [
        'CloudCacheSyncService',
        'CloudCacheSettings',
        '_syncCacheToCloud',
        '_tryLoadBarsFromCloud',
      ],
      '$klineRoot/lib/ui/settings_home_panel.dart': [
        '自动同步缓存到 GitHub',
        'cloudSyncEnabled',
        'cloudProxy',
      ],
    }.entries) {
      final text = File(entry.key).readAsStringSync();
      for (final token in entry.value) {
        if (text.contains(token)) uiLeft.add('${entry.key}:$token');
      }
    }
  } catch (e) {
    uiLeft = ['read_error:$e'];
  }
  check(
    'cloud_sync_removed',
    stillExists.isEmpty && uiLeft.isEmpty,
    {
      'stillExists': stillExists,
      'uiLeft': uiLeft,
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

/// 本轮套件：2026-12-16 K 线缓存改为纯本地仓库缓存（移除 GitHub 云端同步）。
Future<List<RobotVerifyPhase>> runKlineCache20261216Phases({
  required String klineRoot,
  bool skipFlutterTest = false,
}) async {
  return [
    if (!skipFlutterTest)
      await runKlineCacheFlutterTestPhase(klineRoot: klineRoot),
    await runKlineCacheInProcessPhase(klineRoot: klineRoot),
  ];
}