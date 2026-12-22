import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import 'package:chan_kline/settings/default_quote_store.dart';

/// 默认数据记录（2026-12-12）：JSON 往返、可判可用、按 dataRoot 落盘。
void main() {
  test('toJson/fromJson 往返不丢字段', () {
    const q = DefaultQuote(
      code: '002269',
      period: '1d',
      begin: '2024/01/01 09:30:00',
      end: '2024/12/31 15:00:00',
      mode: 'native',
      firstNTicks: 0,
      firstNBars: 120,
      fullHistory: false,
      cachePath: 'D:/x/a_Data/.kline_cache/002269/1d_a_b.csv',
      updatedAt: '2026-12-12T18:00:00.000',
      actualBegin: '2024/01/02 15:00:00',
      actualEnd: '2024/12/31 15:00:00',
    );
    final back = DefaultQuote.fromJson(q.toJson());
    expect(back.code, q.code);
    expect(back.period, q.period);
    expect(back.begin, q.begin);
    expect(back.end, q.end);
    expect(back.mode, q.mode);
    expect(back.firstNTicks, q.firstNTicks);
    expect(back.firstNBars, q.firstNBars);
    expect(back.fullHistory, q.fullHistory);
    expect(back.cachePath, q.cachePath);
    expect(back.updatedAt, q.updatedAt);
    expect(back.actualBegin, q.actualBegin);
    expect(back.actualEnd, q.actualEnd);
  });

  test('缺字段/脏字段回落默认值，且不可用记录 isUsable=false', () {
    final q = DefaultQuote.fromJson(const {'code': '  ', 'period': '1d'});
    expect(q.code, '');
    expect(q.mode, 'native');
    expect(q.firstNTicks, 0);
    expect(q.fullHistory, isFalse);
    expect(q.cachePath, isNull);
    expect(q.isUsable, isFalse);
  });

  test('旧版 2024 全年默认区间能被识别迁移', () {
    const legacyOff = DefaultQuote(
      code: '002269',
      period: '1d',
      begin: '2024/01/01 09:30:00',
      end: '2024/12/31 15:00:00',
      fullHistory: false,
    );
    const legacyOn = DefaultQuote(
      code: '002269',
      period: '1d',
      begin: '2024/01/01 09:30:00',
      end: '2024/12/31 15:00:00',
      fullHistory: true,
    );
    const custom = DefaultQuote(
      code: '002269',
      period: '1d',
      begin: '2025/01/02 09:30:00',
      end: '2025/12/31 15:00:00',
      fullHistory: false,
    );
    expect(legacyOff.isLegacy2024DefaultRange, isTrue);
    expect(legacyOn.isLegacy2024DefaultRange, isTrue);
    expect(custom.isLegacy2024DefaultRange, isFalse);
  });

  test('save → load → clear 全链路（临时 dataRoot）', () async {
    final root = await Directory.systemTemp.createTemp('default_quote_');
    try {
      await DefaultQuoteStore.save(
        root.path,
        const DefaultQuote(
          code: '688687',
          period: '1m',
          begin: '2025/01/02 09:30:00',
          end: '2025/01/03 15:00:00',
          mode: 'tick',
          fullHistory: false,
        ),
      );
      final file = File(DefaultQuoteStore.pathFor(root.path));
      expect(file.existsSync(), isTrue, reason: '记录必须落在 dataRoot 下');

      final q = await DefaultQuoteStore.load(root.path);
      expect(q, isNotNull);
      expect(q!.code, '688687');
      expect(q.period, '1m');
      expect(q.mode, 'tick');

      await DefaultQuoteStore.clear(root.path);
      expect(file.existsSync(), isFalse);
      expect(await DefaultQuoteStore.load(root.path), isNull);
    } finally {
      await root.delete(recursive: true);
    }
  });

  test('不可用记录不写盘', () async {
    final root = await Directory.systemTemp.createTemp('default_quote_bad_');
    try {
      final ok = await DefaultQuoteStore.save(
        root.path,
        const DefaultQuote(code: '', period: '', begin: '', end: ''),
      );
      expect(ok, isFalse);
      expect(File(DefaultQuoteStore.pathFor(root.path)).existsSync(), isFalse);
    } finally {
      await root.delete(recursive: true);
    }
  });
}
