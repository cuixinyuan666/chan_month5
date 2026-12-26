import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import 'package:chan_kline/data/stock_name_service.dart';

void main() {
  test('代码规范化与交易所前缀映射', () {
    expect(StockNameService.normalizeCode('sz002269'), '002269');
    expect(StockNameService.normalizeCode(' 002003 '), '002003');
    expect(StockNameService.normalizeCode('test'), isNull);

    expect(StockNameService.quoteSymbol('002269'), 'sz002269');
    expect(StockNameService.quoteSymbol('300750'), 'sz300750');
    expect(StockNameService.quoteSymbol('600519'), 'sh600519');
    expect(StockNameService.quoteSymbol('688687'), 'sh688687');
    expect(StockNameService.quoteSymbol('920992'), 'bj920992');
    expect(StockNameService.quoteSymbol('430047'), 'bj430047');
    expect(StockNameService.quoteSymbol('830799'), 'bj830799');
    expect(StockNameService.quoteSymbol('test'), isNull);
  });

  test('腾讯行情 JSON 解析名称字段', () {
    final body = jsonEncode({
      'code': 0,
      'data': {
        'sz002269': {
          'qt': {
            'sz002269': ['51', '美邦服饰', '002269'],
          },
        },
      },
    });
    expect(StockNameService.parseNameFromJson(body, 'sz002269'), '美邦服饰');

    final escaped =
        '{"data":{"bj920992":{"qt":{"bj920992":["51","\\u4e2d\\u79d1\\u7f8e\\u83f1"]}}}}';
    expect(StockNameService.parseNameFromJson(escaped, 'bj920992'), '中科美菱');

    expect(StockNameService.parseNameFromJson('not-json', 'sz002269'), isNull);
    expect(
      StockNameService.parseNameFromJson('{"data":{}}', 'sz002269'),
      isNull,
    );
  });

  test('动态名称缓存读写与损坏兜底（临时 dataRoot）', () async {
    final root = await Directory.systemTemp.createTemp('stock_names_');
    try {
      await StockNameService.saveCache(root.path, {
        'sz002269': '美邦服饰',
        '002003': ' 伟星股份 ',
      });
      final loaded = await StockNameService.loadCache(root.path);
      expect(loaded['002269'], '美邦服饰');
      expect(loaded['002003'], '伟星股份');

      await File(
        StockNameService.cachePath(root.path),
      ).writeAsString('{broken');
      final fallback = await StockNameService.loadCache(root.path);
      expect(fallback, isEmpty);
    } finally {
      await root.delete(recursive: true);
    }
  });

  test('老内置映射仍作为兜底', () {
    expect(StockNameService.fallbackName('002268'), '电科网安');
    expect(StockNameService.fallbackName('999999'), isNull);
  });
}
