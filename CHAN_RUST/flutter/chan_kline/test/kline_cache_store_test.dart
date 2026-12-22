import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import 'package:chan_kline/data/kline_cache_store.dart';
import 'package:chan_kline/models/kline_bar.dart';

KlineBar _bar(
  int idx,
  String time, {
  double open = 10,
  double high = 11,
  double low = 9,
  double close = 10,
  double volume = 100,
}) {
  final ms = KlineCacheStore.parseTimeMs(time)!.millisecondsSinceEpoch;
  return KlineBar(
    idx: idx,
    timeMs: ms,
    timeText: time,
    open: open,
    high: high,
    low: low,
    close: close,
    volume: volume,
    amount: volume * close,
  );
}

Future<String?> _write(
  Directory root,
  List<KlineBar> bars, {
  String code = '002269',
  String period = '1d',
  String tickSource = 'file',
  String quoteMode = 'native',
  int firstNTicks = 0,
  int firstNBars = 0,
  bool fullHistory = false,
  String requestedBegin = '2024/01/01 09:30:00',
  String requestedEnd = '2024/12/31 15:00:00',
  bool? lastBarClosed,
  DateTime? now,
}) {
  return KlineCacheStore.write(
    dataRoot: root.path,
    code: code,
    period: period,
    tickSource: tickSource,
    quoteMode: quoteMode,
    firstNTicks: firstNTicks,
    firstNBars: firstNBars,
    fullHistory: fullHistory,
    requestedBegin: requestedBegin,
    requestedEnd: requestedEnd,
    bars: bars,
    lastBarClosed: lastBarClosed,
    now: now,
  );
}

void main() {
  test('stamp 只保留数字', () {
    expect(KlineCacheStore.stamp('2024/01/01 09:30:00'), '20240101093000');
    expect(KlineCacheStore.stamp('2024-12-31 15:00'), '202412311500');
    expect(KlineCacheStore.stamp(''), 'unknown');
  });

  test('pathFor 落在 .kline_cache/v2/<code>/<identity>__<range>.csv', () {
    final p = KlineCacheStore.pathFor(
      dataRoot: 'D:/x/a_Data',
      code: '002269',
      period: '1d',
      tickSource: 'protocol',
      quoteMode: 'native',
      firstNTicks: 0,
      firstNBars: 0,
      rangeToken: 'full',
    );
    expect(
      p.replaceAll('\\', '/'),
      'D:/x/a_Data/.kline_cache/v2/002269/'
      '1d__src-protocol__mode-native__ft-0__fb-0__full.csv',
    );
  });

  test('缓存键随 tickSource/quoteMode/firstN/fullHistory 变化', () {
    String key({
      String src = 'file',
      String mode = 'tick',
      int ft = 0,
      int fb = 0,
      String token = '20240101093000_20241231150000',
    }) =>
        KlineCacheStore.pathFor(
          dataRoot: 'D:/x/a_Data',
          code: '002269',
          period: '1d',
          tickSource: src,
          quoteMode: mode,
          firstNTicks: ft,
          firstNBars: fb,
          rangeToken: token,
        );
    final base = key();
    expect(key(src: 'protocol'), isNot(base));
    expect(key(mode: 'native'), isNot(base));
    expect(key(ft: 100), isNot(base));
    expect(key(fb: 100), isNot(base));
    expect(key(token: 'full'), isNot(base));
  });

  test('write 生成 CSV + meta，readVerified 校验通过', () async {
    final root = await Directory.systemTemp.createTemp('kline_cache_');
    try {
      final bars = [
        _bar(0, '2024/01/02 15:00:00', open: 10, high: 10.5, low: 9.8, close: 10.1234, volume: 1000),
        _bar(1, '2024/01/03 15:00:00', open: 10.1234, high: 10.2, low: 10, close: 10.2, volume: 1200),
      ];
      final path = await _write(root, bars, requestedEnd: '2024/01/03 15:00:00');
      expect(path, isNotNull);
      final lines = File(path!).readAsLinesSync();
      expect(lines.first, 'time,open,high,low,close,volume');
      expect(lines.length, 3);
      expect(lines[1], '2024/01/02 15:00:00,10,10.5,9.8,10.1234,1000');
      final meta = jsonDecode(File(KlineCacheStore.metaPathFor(path)).readAsStringSync())
          as Map<String, dynamic>;
      expect(meta['format_version'], 2);
      expect(meta['code'], '002269');
      expect(meta['actual_begin'], '2024/01/02 15:00:00');
      expect(meta['actual_end'], '2024/01/03 15:00:00');
      expect(meta['bar_count'], 2);
      expect(meta['last_bar_closed'], isTrue);
      expect(meta['csv_sha256'], isA<String>());
      final verified = await KlineCacheStore.readVerified(path);
      expect(verified, isNotNull);
      expect(verified!.bars.length, 2);
      expect(verified.bars[0].idx, 0);
      expect((verified.bars[1].close - 10.2).abs() < 1e-9, isTrue);
      // 兼容入口仍可读取显式路径。
      expect((await KlineCacheStore.readBars(path))?.length, 2);
      expect(await KlineCacheStore.readBars('${root.path}/missing.csv'), isNull);
      // 写入不得留下临时文件。
      final leftovers = Directory(KlineCacheStore.v2CodeDirFor(dataRoot: root.path, code: '002269'))
          .listSync()
          .where((e) => e.path.contains('.tmp-'))
          .toList();
      expect(leftovers, isEmpty);
    } finally {
      await root.delete(recursive: true);
    }
  });

  test('全量按实际首尾记账，不按请求区间', () async {
    final root = await Directory.systemTemp.createTemp('kline_cache_full_');
    try {
      final bars = [
        _bar(0, '1991/06/25 15:00:00'),
        _bar(1, '2026/12/21 15:00:00'),
      ];
      final path = await _write(
        root,
        bars,
        fullHistory: true,
        requestedBegin: '1991/06/25 15:00:00',
        requestedEnd: '1996/12/31 15:00:00',
        lastBarClosed: true,
      );
      expect(path, isNotNull);
      expect(path!.replaceAll('\\', '/'), endsWith('__full.csv'));
      final meta = jsonDecode(File(KlineCacheStore.metaPathFor(path)).readAsStringSync())
          as Map<String, dynamic>;
      expect(meta['actual_begin'], '1991/06/25 15:00:00');
      expect(meta['actual_end'], '2026/12/21 15:00:00');
      expect(meta['requested_end'], '1996/12/31 15:00:00');
      expect(meta['full_history'], isTrue);
    } finally {
      await root.delete(recursive: true);
    }
  });

  test('全量请求不读全量缓存；普通区间不命中全量缓存', () async {
    final root = await Directory.systemTemp.createTemp('kline_cache_iso_');
    try {
      final bars = [
        _bar(0, '2024/01/02 15:00:00'),
        _bar(1, '2024/01/03 15:00:00'),
      ];
      await _write(
        root,
        bars,
        fullHistory: true,
        requestedBegin: '2024/01/01 09:30:00',
        requestedEnd: '2024/01/03 15:00:00',
        lastBarClosed: true,
      );
      final ordinary = await KlineCacheStore.lookup(
        dataRoot: root.path,
        code: '002269',
        period: '1d',
        tickSource: 'file',
        quoteMode: 'native',
        firstNTicks: 0,
        firstNBars: 0,
        fullHistory: false,
        requestedBegin: '2024/01/01 09:30:00',
        requestedEnd: '2024/01/03 15:00:00',
      );
      expect(ordinary, isNull);
      final full = await KlineCacheStore.lookup(
        dataRoot: root.path,
        code: '002269',
        period: '1d',
        tickSource: 'file',
        quoteMode: 'native',
        firstNTicks: 0,
        firstNBars: 0,
        fullHistory: true,
        requestedBegin: '2024/01/01 09:30:00',
        requestedEnd: '2026/12/21 15:00:00',
      );
      expect(full, isNull, reason: '全量请求必须重新拉取最新');
    } finally {
      await root.delete(recursive: true);
    }
  });

  test('元数据缺失/字段不匹配/CSV 损坏/未收盘尾部均判未命中', () async {
    final root = await Directory.systemTemp.createTemp('kline_cache_verify_');
    try {
      final bars = [_bar(0, '2024/01/02 15:00:00')];
      final path = (await _write(
        root,
        bars,
        requestedBegin: '2024/01/02 09:30:00',
        requestedEnd: '2024/01/02 15:00:00',
      ))!;
      final metaFile = File(KlineCacheStore.metaPathFor(path));
      final originalMeta = metaFile.readAsStringSync();
      Future<KlineCacheLookup?> find() => KlineCacheStore.lookup(
            dataRoot: root.path,
            code: '002269',
            period: '1d',
            tickSource: 'file',
            quoteMode: 'native',
            firstNTicks: 0,
            firstNBars: 0,
            fullHistory: false,
            requestedBegin: '2024/01/02 09:30:00',
            requestedEnd: '2024/01/02 15:00:00',
          );
      // 截断 CSV → 校验失败
      final originalCsv = File(path).readAsStringSync();
      File(path).writeAsStringSync(originalCsv.substring(0, originalCsv.length ~/ 2));
      expect(await KlineCacheStore.readVerified(path), isNull);
      expect(await find(), isNull);
      File(path).writeAsStringSync(originalCsv);
      // meta 字段不匹配 → lookup 未命中
      final changed = originalMeta.replaceFirst('"period": "1d"', '"period": "1m"');
      metaFile.writeAsStringSync(changed);
      expect(await find(), isNull);
      metaFile.writeAsStringSync(originalMeta);
      // meta 缺失 → 未命中
      metaFile.deleteSync();
      expect(await find(), isNull);
      metaFile.writeAsStringSync(originalMeta);
      expect(await KlineCacheStore.readVerified(path), isNotNull);
      // 未收盘尾部 → lookup 未命中（删除已收盘旧缓存后重写为未收盘）
      File(path).deleteSync();
      metaFile.deleteSync();
      final openPath = await _write(
        root,
        bars,
        requestedBegin: '2024/01/02 09:30:00',
        requestedEnd: '2024/01/02 15:00:00',
        lastBarClosed: false,
      );
      expect(openPath, isNotNull);
      expect(await KlineCacheStore.readVerified(openPath!), isNull);
      expect(await find(), isNull);
    } finally {
      await root.delete(recursive: true);
    }
  });

  test('同起点前缀切片与日线向后扩展，不同起点不复用', () async {
    final root = await Directory.systemTemp.createTemp('kline_cache_range_');
    try {
      final bars = [
        _bar(0, '2024/01/02 15:00:00'),
        _bar(1, '2024/01/03 15:00:00'),
        _bar(2, '2024/01/04 15:00:00'),
        _bar(3, '2024/01/05 15:00:00'),
      ];
      final path = await _write(
        root,
        bars,
        requestedBegin: '2024/01/02 09:30:00',
        requestedEnd: '2024/01/05 15:00:00',
        lastBarClosed: true,
      );
      expect(path, isNotNull);
      Future<KlineCacheLookup?> find(String b, String e) =>
          KlineCacheStore.lookup(
            dataRoot: root.path,
            code: '002269',
            period: '1d',
            tickSource: 'file',
            quoteMode: 'native',
            firstNTicks: 0,
            firstNBars: 0,
            fullHistory: false,
            requestedBegin: b,
            requestedEnd: e,
          );
      final slice = await find('2024/01/02 09:30:00', '2024/01/04 15:00:00');
      expect(slice, isNotNull);
      expect(slice!.coversRequest, isTrue);
      expect(slice.bars.length, 3);
      expect(slice.bars.last.timeText, '2024/01/04 15:00:00');

      final prefix = await find('2024/01/02 09:30:00', '2024/01/10 15:00:00');
      expect(prefix, isNotNull);
      expect(prefix!.coversRequest, isFalse);
      expect(prefix.bars.length, 4);
      expect(prefix.actualEnd, '2024/01/05 15:00:00');

      final otherStart = await find('2024/01/03 09:30:00', '2024/01/05 15:00:00');
      expect(otherStart, isNull, reason: '不同起点不复用派生结果');
    } finally {
      await root.delete(recursive: true);
    }
  });

  test('isLastBarClosed：历史已收盘、当日盘中未收盘', () {
    final day = DateTime(2026, 12, 22, 15, 0);
    expect(
      KlineCacheStore.isLastBarClosed(day, now: DateTime(2026, 12, 22, 14, 0)),
      isFalse,
    );
    expect(
      KlineCacheStore.isLastBarClosed(day, now: DateTime(2026, 12, 22, 15, 10)),
      isTrue,
    );
    expect(
      KlineCacheStore.isLastBarClosed(day, now: DateTime(2026, 12, 23, 9, 0)),
      isTrue,
    );
  });

  test('parseCsv 跳过表头/坏行，乱序按时间升序并重排 idx', () {
    const text = 'time,open,high,low,close,volume\n'
        '2024/01/03 10:00,10,11,9,10.5,100\n'
        'bad-line\n'
        '2024/01/02 10:00,9,10,8,9.5,80\n';
    final bars = KlineCacheStore.parseCsv(text);
    expect(bars.length, 2);
    expect(bars[0].idx, 0);
    expect(bars[1].idx, 1);
    expect(bars[0].timeText, '2024/01/02 10:00');
    expect(bars[0].timeMs < bars[1].timeMs, isTrue);
    expect((bars[0].close - 9.5).abs() < 1e-9, isTrue);
    expect((bars[1].volume - 100).abs() < 1e-9, isTrue);
  });

  test('空 bars / 空 dataRoot 不写盘', () async {
    final root = await Directory.systemTemp.createTemp('kline_cache_empty_');
    try {
      expect(
        await _write(root, const []),
        isNull,
      );
      expect(
        await KlineCacheStore.write(
          dataRoot: '',
          code: '002269',
          period: '1d',
          tickSource: 'file',
          quoteMode: 'native',
          firstNTicks: 0,
          firstNBars: 0,
          fullHistory: false,
          requestedBegin: '2024/01/01 09:30:00',
          requestedEnd: '2024/12/31 15:00:00',
          bars: [_bar(0, '2024/01/02 15:00:00')],
        ),
        isNull,
      );
      expect(Directory('${root.path}/.kline_cache').existsSync(), isFalse);
    } finally {
      await root.delete(recursive: true);
    }
  });
}