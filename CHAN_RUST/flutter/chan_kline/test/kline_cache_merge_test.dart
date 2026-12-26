import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import 'package:chan_kline/data/kline_cache_merge.dart';
import 'package:chan_kline/data/kline_cache_store.dart';
import 'package:chan_kline/models/kline_bar.dart';

KlineBar _bar(
  String timeText,
  double close, {
  double amount = 1000,
  Map<String, dynamic> metrics = const {},
}) => KlineBar(
  idx: 0,
  timeMs: KlineCacheStore.parseTimeMs(timeText)!.millisecondsSinceEpoch,
  timeText: timeText,
  open: close,
  high: close + 1,
  low: close - 1,
  close: close,
  volume: 100,
  amount: amount,
  metrics: metrics,
);

void main() {
  test('普通日线：先缓存小区间，再扩大区间可识别前缀、续拉合并并写出新缓存', () async {
    final root = await Directory.systemTemp.createTemp('kline_cache_extend_');
    try {
      const begin = '2024/01/01 09:30:00';
      const oldEnd = '2024/01/05 15:00:00';
      const newEnd = '2024/01/09 15:00:00';
      const code = '000009';
      const period = '1d';
      const tickSource = 'protocol';
      const quoteMode = 'native';

      final prefix = [
        _bar('2024/01/02 15:00', 10),
        _bar('2024/01/03 15:00', 11),
        _bar('2024/01/04 15:00', 12),
        _bar('2024/01/05 15:00', 13),
      ];
      final oldPath = await KlineCacheStore.write(
        dataRoot: root.path,
        code: code,
        period: period,
        tickSource: tickSource,
        quoteMode: quoteMode,
        firstNTicks: 0,
        firstNBars: 0,
        fullHistory: false,
        requestedBegin: begin,
        requestedEnd: oldEnd,
        bars: prefix,
        lastBarClosed: true,
      );
      expect(oldPath, isNotNull);

      // 1) 同起点向后扩大：只返回前缀，coversRequest=false，触发增量续拉。
      final prefixHit = await KlineCacheStore.lookup(
        dataRoot: root.path,
        code: code,
        period: period,
        tickSource: tickSource,
        quoteMode: quoteMode,
        firstNTicks: 0,
        firstNBars: 0,
        fullHistory: false,
        requestedBegin: begin,
        requestedEnd: newEnd,
      );
      expect(prefixHit, isNotNull);
      expect(prefixHit!.coversRequest, isFalse);
      expect(prefixHit.actualEnd, '2024/01/05 15:00');
      expect(prefixHit.bars.length, 4);

      // 2) 模拟从 actualEnd 开始补拉尾部：含重叠边界日（收盘修订）、新日线及区间外一根。
      final tail = [
        _bar('2024/01/05 15:00', 13.5, amount: 2222, metrics: {'tag': 'new'}),
        _bar('2024/01/08 15:00', 14),
        _bar('2024/01/09 15:00', 15),
        _bar('2024/01/10 15:00', 16),
      ];
      final merged = mergeCachePrefixWithTail(
        prefixHit.bars,
        tail,
        begin,
        newEnd,
        period,
      );
      expect(merged.map((b) => b.timeText).toList(), [
        '2024/01/02 15:00',
        '2024/01/03 15:00',
        '2024/01/04 15:00',
        '2024/01/05 15:00',
        '2024/01/08 15:00',
        '2024/01/09 15:00',
      ]);
      expect(merged.map((b) => b.idx).toList(), [0, 1, 2, 3, 4, 5]);
      // 重叠边界日以新拉数据为准，指标槽与成交额一起保留。
      expect(merged[3].close, 13.5);
      expect(merged[3].amount, 2222);
      expect(merged[3].metrics['tag'], 'new');

      // 3) 续拉结果按新实际首尾写缓存；再次查询直接整段命中。
      final newPath = await KlineCacheStore.write(
        dataRoot: root.path,
        code: code,
        period: period,
        tickSource: tickSource,
        quoteMode: quoteMode,
        firstNTicks: 0,
        firstNBars: 0,
        fullHistory: false,
        requestedBegin: begin,
        requestedEnd: newEnd,
        bars: merged,
        lastBarClosed: true,
      );
      expect(newPath, isNotNull);
      expect(newPath, isNot(oldPath));
      final meta =
          jsonDecode(await File('$newPath.meta.json').readAsString())
              as Map<String, dynamic>;
      expect(meta['actual_begin'], '2024/01/02 15:00');
      expect(meta['actual_end'], '2024/01/09 15:00');
      expect(meta['bar_count'], 6);

      final fullHit = await KlineCacheStore.lookup(
        dataRoot: root.path,
        code: code,
        period: period,
        tickSource: tickSource,
        quoteMode: quoteMode,
        firstNTicks: 0,
        firstNBars: 0,
        fullHistory: false,
        requestedBegin: begin,
        requestedEnd: newEnd,
      );
      expect(fullHit, isNotNull);
      expect(fullHit!.coversRequest, isTrue);
      expect(fullHit.bars.length, 6);
      expect(fullHit.bars.last.close, 15);

      // 4) 起点不同不复用。
      final otherBegin = await KlineCacheStore.lookup(
        dataRoot: root.path,
        code: code,
        period: period,
        tickSource: tickSource,
        quoteMode: quoteMode,
        firstNTicks: 0,
        firstNBars: 0,
        fullHistory: false,
        requestedBegin: '2024/01/02 09:30:00',
        requestedEnd: newEnd,
      );
      expect(otherBegin, isNull);
    } finally {
      await root.delete(recursive: true);
    }
  });

  test('非日线不支持向后前缀续拉；分钟合并按精确时间过滤并保留新边界', () async {
    final root = await Directory.systemTemp.createTemp(
      'kline_cache_min_extend_',
    );
    try {
      const begin = '2024/01/01 09:30:00';
      const oldEnd = '2024/01/01 09:31:00';
      final oldPath = await KlineCacheStore.write(
        dataRoot: root.path,
        code: '000009',
        period: '1m',
        tickSource: 'protocol',
        quoteMode: 'native',
        firstNTicks: 0,
        firstNBars: 0,
        fullHistory: false,
        requestedBegin: begin,
        requestedEnd: oldEnd,
        bars: [
          _bar('2024/01/01 09:30:00', 10),
          _bar('2024/01/01 09:31:00', 11),
        ],
        lastBarClosed: true,
      );
      expect(oldPath, isNotNull);
      final miss = await KlineCacheStore.lookup(
        dataRoot: root.path,
        code: '000009',
        period: '1m',
        tickSource: 'protocol',
        quoteMode: 'native',
        firstNTicks: 0,
        firstNBars: 0,
        fullHistory: false,
        requestedBegin: begin,
        requestedEnd: '2024/01/01 09:32:00',
      );
      expect(miss, isNull);

      final merged = mergeCachePrefixWithTail(
        [_bar('2024/01/01 09:30:00', 10), _bar('2024/01/01 09:31:00', 11)],
        [
          _bar('2024/01/01 09:31:00', 11.5),
          _bar('2024/01/01 09:32:00', 12),
          _bar('2024/01/01 09:33:00', 13),
        ],
        begin,
        '2024/01/01 09:32:00',
        '1m',
      );
      expect(merged.map((b) => b.timeText).toList(), [
        '2024/01/01 09:30:00',
        '2024/01/01 09:31:00',
        '2024/01/01 09:32:00',
      ]);
      expect(merged[1].close, 11.5);
      expect(merged.map((b) => b.idx).toList(), [0, 1, 2]);
    } finally {
      await root.delete(recursive: true);
    }
  });
}
