import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import 'package:chan_kline/data/kline_cache_store.dart';
import 'package:chan_kline/models/kline_bar.dart';

KlineBar _bar(
  int idx,
  String time, {
  required double open,
  required double high,
  required double low,
  required double close,
  double volume = 100,
}) {
  return KlineBar(
    idx: idx,
    timeMs: idx * 60000,
    timeText: time,
    open: open,
    high: high,
    low: low,
    close: close,
    volume: volume,
    amount: volume * close,
  );
}

/// K 线 CSV 缓存副本（2026-12-12）：路径命名、格式、写入与失败降级。
void main() {
  test('stamp 只保留数字', () {
    expect(KlineCacheStore.stamp('2024/01/01 09:30:00'), '20240101093000');
    expect(KlineCacheStore.stamp('2024-12-31 15:00'), '202412311500');
    expect(KlineCacheStore.stamp(''), 'unknown');
  });

  test('pathFor 落在 .kline_cache/<code>/<period>_<起>_<止>.csv', () {
    final p = KlineCacheStore.pathFor(
      dataRoot: 'D:/x/a_Data',
      code: '002269',
      period: '1d',
      begin: '2024/01/01 09:30:00',
      end: '2024/12/31 15:00:00',
    );
    expect(
      p.replaceAll('\\', '/'),
      'D:/x/a_Data/.kline_cache/002269/1d_20240101093000_20241231150000.csv',
    );
  });

  test('write 生成 CSV：首行表头、逐根一根一行、数值去尾零', () async {
    final root = await Directory.systemTemp.createTemp('kline_cache_');
    try {
      final bars = [
        _bar(
          0,
          '2024/01/01 09:30:00',
          open: 10.0,
          high: 10.5,
          low: 9.8,
          close: 10.1234,
          volume: 1000,
        ),
        _bar(
          1,
          '2024/01/01 09:31:00',
          open: 10.1234,
          high: 10.2,
          low: 10.0,
          close: 10.2,
          volume: 1200,
        ),
      ];
      final path = await KlineCacheStore.write(
        dataRoot: root.path,
        code: '002269',
        period: '1m',
        begin: '2024/01/01 09:30:00',
        end: '2024/01/01 09:31:00',
        bars: bars,
      );
      expect(path, isNotNull);
      final lines = File(path!).readAsLinesSync();
      expect(lines.first, 'time,open,high,low,close,volume');
      expect(lines.length, 3);
      expect(lines[1], '2024/01/01 09:30:00,10,10.5,9.8,10.1234,1000');
      expect(lines[2], '2024/01/01 09:31:00,10.1234,10.2,10,10.2,1200');
    } finally {
      await root.delete(recursive: true);
    }
  });

  test('空 bars / 空 dataRoot 不写盘', () async {
    final root = await Directory.systemTemp.createTemp('kline_cache_empty_');
    try {
      expect(
        await KlineCacheStore.write(
          dataRoot: root.path,
          code: '002269',
          period: '1d',
          begin: '2024/01/01 09:30:00',
          end: '2024/12/31 15:00:00',
          bars: const [],
        ),
        isNull,
      );
      expect(
        await KlineCacheStore.write(
          dataRoot: '',
          code: '002269',
          period: '1d',
          begin: '2024/01/01 09:30:00',
          end: '2024/12/31 15:00:00',
          bars: [
            _bar(
              0,
              '2024/01/01 09:30:00',
              open: 1,
              high: 1,
              low: 1,
              close: 1,
            ),
          ],
        ),
        isNull,
      );
      expect(Directory('${root.path}/.kline_cache').existsSync(), isFalse);
    } finally {
      await root.delete(recursive: true);
    }
  });
}
