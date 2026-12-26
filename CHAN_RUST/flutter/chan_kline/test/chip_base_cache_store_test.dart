import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import 'package:chan_kline/data/chip_base_cache_store.dart';
import 'package:chan_kline/data/kline_cache_store.dart';
import 'package:chan_kline/models/kline_bar.dart';

KlineBar _bar(int idx, String timeText, double close) => KlineBar(
      idx: idx,
      timeMs: KlineCacheStore.parseTimeMs(timeText)!.millisecondsSinceEpoch,
      timeText: timeText,
      open: close,
      high: close + 1,
      low: close - 1,
      close: close,
      volume: 100,
      amount: 0,
    );

void main() {
  test('筹码底座缓存写入 v2 + meta，校验通过才可读', () async {
    final root = await Directory.systemTemp.createTemp('chip_base_cache_');
    try {
      final bars = [
        _bar(0, '2024/01/02 15:00:00', 10),
        _bar(1, '2024/01/03 15:00:00', 11),
      ];
      await ChipBaseCacheStore.write(
        dataRoot: root.path,
        code: '002269',
        period: '1d',
        bars: bars,
      );
      final path = ChipBaseCacheStore.pathFor(
        dataRoot: root.path,
        code: '002269',
        period: '1d',
      );
      expect(path.replaceAll('\\', '/'), contains('/.kline_cache/v2/002269/chip_base_1d.csv'));
      expect(File('$path.meta.json').existsSync(), isTrue);

      final hit = await ChipBaseCacheStore.read(
        dataRoot: root.path,
        code: '002269',
        period: '1d',
      );
      expect(hit, isNotNull);
      expect(hit!.length, 2);
      expect(hit.last.close, 11);

      // 篡改 CSV 后哈希不匹配，必须判未命中。
      await File(path).writeAsString(
        await File(path).readAsString().then((s) => s.replaceAll(',11,', ',99,')),
      );
      final miss = await ChipBaseCacheStore.read(
        dataRoot: root.path,
        code: '002269',
        period: '1d',
      );
      expect(miss, isNull);
    } finally {
      await root.delete(recursive: true);
    }
  });
}