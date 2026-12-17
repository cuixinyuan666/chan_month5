import 'package:chan_kline/data/crawler_baidu.dart';
import 'package:chan_kline/data/crawler_billboard.dart';
import 'package:chan_kline/data/crawler_levels.dart';
import 'package:chan_kline/data/crawler_marker_columns.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('爬虫标记共享列布局（2026-12-18）', () {
    test('单类占满整槽；同类多标记与多类共根按数量等分且不越界', () {
      final single = buildCrawlerMarkerColumns(
        baiduLevels: {0: 2},
      );
      final only = single.spanOf(0, CrawlerMarkerFamily.baiduLevels);
      expect(only.start, 0);
      expect(only.width, 1);

      final mixed = buildCrawlerMarkerColumns(
        baiduLevels: {0: 1},
        billboard: {0: 2},
        baiduTargets: {0: 1},
        baiduEvents: {0: 1},
      );
      final spans = [
        mixed.spanOf(0, CrawlerMarkerFamily.baiduLevels),
        mixed.spanOf(0, CrawlerMarkerFamily.billboard),
        mixed.spanOf(0, CrawlerMarkerFamily.baiduTargets),
        mixed.spanOf(0, CrawlerMarkerFamily.baiduEvents),
      ];
      expect(spans.map((s) => s.width).toList(), [0.2, 0.4, 0.2, 0.2]);
      expect(spans.first.start, 0);
      for (var i = 1; i < spans.length; i++) {
        expect(
          (spans[i].start - (spans[i - 1].start + spans[i - 1].width)).abs(),
          lessThan(1e-9),
        );
      }
      expect(spans.last.end, closeTo(1.0, 1e-9));
      // 未登记标记的根/类退回整槽。
      final fallback = mixed.spanOf(9, CrawlerMarkerFamily.baiduLevels);
      expect(fallback.start, 0);
      expect(fallback.width, 1);
    });

    test('东财价格/事件两类并入共享列（与百度四类同根等分）', () {
      final mixed = buildCrawlerMarkerColumns(
        baiduLevels: {0: 1},
        eastmoneyPrices: {0: 2},
        eastmoneyEvents: {0: 1},
      );
      final spans = [
        mixed.spanOf(0, CrawlerMarkerFamily.baiduLevels),
        mixed.spanOf(0, CrawlerMarkerFamily.eastmoneyPrices),
        mixed.spanOf(0, CrawlerMarkerFamily.eastmoneyEvents),
      ];
      expect(spans.map((s) => s.width).toList(), [0.25, 0.5, 0.25]);
      expect(spans.first.start, 0);
      expect(spans.last.end, closeTo(1.0, 1e-9));
      // 只开东财一类占满整槽。
      final single = buildCrawlerMarkerColumns(eastmoneyEvents: {2: 3});
      expect(
          single.spanOf(2, CrawlerMarkerFamily.eastmoneyEvents).width, 1);
    });

    test('共享列宽参与类内半径/分列计算', () {
      final layouts = baiduTargetLayout(
        const [
          BaiduTargetMark(0, BaiduField.targetAvg, 10),
          BaiduTargetMark(0, BaiduField.targetMax, 10),
          BaiduTargetMark(0, BaiduField.targetMin, 9),
        ],
        30,
        slotWAt: (_) => 12,
      );
      expect(layouts.length, 3);
      // 半径按分到的 12px 列宽收窄（下限 2.6），不再用整槽算出的 7px。
      expect(layouts.every((m) => m.radius <= 2.6 + 1e-9), isTrue);
      expect(layouts.every((m) => m.radius < 7), isTrue);
      expect(layouts.map((m) => m.centerFraction).toSet().length, 3);
    });
  });

  group('百度副图样式与首根口径（2026-12-18）', () {
    test('40 字段颜色互不相同；柱正负同色相不同透明度；短标签都有', () {
      final subFields = [
        for (final f in BaiduField.values)
          if (!f.isTarget) f,
      ];
      expect(subFields.length, 40);
      expect(subFields.map(BaiduStyle.colorOf).toSet().length, 40);
      expect(subFields.every((f) => f.shortLabel.isNotEmpty), isTrue);
      for (final f in subFields.where((f) => f.isBar)) {
        expect(BaiduStyle.barPositiveOf(f), BaiduStyle.colorOf(f));
        expect(
          BaiduStyle.barNegativeOf(f).a,
          lessThan(BaiduStyle.barPositiveOf(f).a),
        );
      }
    });

    test('首根前快照/事件统一对齐首根（序列/读数/目标价/事件一致）', () {
      final rows = parseBaiduSeriesCsv('''
effective_date,crawl_date,field,value,extra
2026-01-05,2026-01-04,target_avg,11.46,185
2026-01-05,2026-01-04,score_synthesis,51,
''');
      final events = parseBaiduEventsCsv('''
effective_date,event_date,category,direction,name,close_price
2026-01-05,2026-01-04,classic,S,顶部三角形,1.74
''');
      final bars = [DateTime(2026, 2, 2), DateTime(2026, 2, 3)];
      final series = baiduSeriesAtBars(
        rows: rows,
        barDates: bars,
        stepBarIdx: 0,
        field: BaiduField.scoreSynthesis,
      );
      expect(series[0], 51);
      expect(series[1], isNull);
      final texts = baiduValueTextsAtBar(rows, bars, 0);
      expect(texts[BaiduField.targetAvg], '11.46(185家)');
      final marks = baiduTargetMarks(
        rows: rows,
        barDates: bars,
        stepBarIdx: 0,
        fields: {BaiduField.targetAvg},
      );
      expect(marks.single.barIdx, 0);
      final byBar =
          baiduEventsByBar(rows: events, barDates: bars, stepBarIdx: 0);
      expect(byBar.keys.toList(), [0]);
      expect(
        baiduEventValueTextsAtBar(events, bars, 0)[BaiduEventCategory.classic],
        '看跌 顶部三角形',
      );
      final billboard = parseBillboardCsv('''
effective_date,trade_date,category,reason,buy_amt,sell_amt,net_amt,chg
2026-01-05,2026-01-04,涨幅偏离,说明,2.0,1.0,54653726.0,10.0
''');
      final bbByBar =
          billboardEventsByBar(rows: billboard, barDates: bars, stepBarIdx: 0);
      expect(bbByBar.keys.toList(), [0]);
    });

    test('单遍多字段序列与逐字段调用逐点一致', () {
      final rows = parseBaiduSeriesCsv('''
effective_date,crawl_date,field,value,extra
2026-12-14,2026-12-13,score_synthesis,45,
2026-12-15,2026-12-14,score_synthesis,51,
2026-12-15,2026-12-14,fund_main_net,-680.49,
2026-12-16,2026-12-15,fund_main_net,-635.88,
''');
      final bars = [
        DateTime(2026, 12, 14),
        DateTime(2026, 12, 15),
        DateTime(2026, 12, 16),
      ];
      final fields = {
        BaiduField.scoreSynthesis,
        BaiduField.fundMainNet,
        BaiduField.holderCount,
      };
      final batch = baiduSeriesAtBarsForFields(
        rows: rows,
        barDates: bars,
        stepBarIdx: 2,
        fields: fields,
      );
      for (final f in fields) {
        expect(
          batch[f],
          baiduSeriesAtBars(
            rows: rows,
            barDates: bars,
            stepBarIdx: 2,
            field: f,
          ),
        );
      }
    });
  });
}