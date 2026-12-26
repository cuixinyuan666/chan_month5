import 'package:chan_kline/data/crawler_baidu.dart';
import 'package:chan_kline/models/bar_feature_lookup.dart';
import 'package:chan_kline/models/chart_indicator.dart';
import 'package:chan_kline/models/math_indicator_config.dart';
import 'package:chan_kline/widgets/indicator_legend.dart';
import 'package:flutter_test/flutter_test.dart';

const _seriesCsv = '''
effective_date,crawl_date,field,value,extra
2026-09-04,2026-09-03,score_synthesis,45,
2026-09-13,2026-09-12,score_synthesis,47,
2026-12-15,2026-12-14,score_synthesis,51,
2026-12-15,2026-12-14,fund_main_net,-680.49,
2026-12-16,2026-12-15,fund_main_net,-635.88,
2026-12-15,2026-12-14,fund_main_rank,5980,6441
2026-12-15,2026-12-14,target_avg,11.46,185
2026-12-15,2026-12-14,target_max,13.92,185
2026-12-15,2026-12-14,target_min,9.0,185
2026-12-15,2026-12-14,holder_count,9.64,
2026-12-15,2026-12-14,unknown_field,1,
bad,row,score_synthesis,1,
''';

const _eventsCsv = '''
effective_date,event_date,category,direction,name,close_price
2026-03-20,2026-03-19,classic,S,顶部三角形,1.74
2026-12-09,2026-12-08,oscillator,L,短期KST,1.13
2026-12-09,2026-12-08,oscillator,U,顺势指标（CCI）,1.13
2026-12-10,2026-12-09,oscillator,S,动量指标（Momentum）,1.1
2026-12-11,2026-12-10,oscillator,L,异同移动平均线（MACD）,1.11
''';

void main() {
  group('百度全部指标解析与防未来', () {
    test('长表解析：未知字段/坏行丢弃，extra 保留', () {
      final rows = parseBaiduSeriesCsv(_seriesCsv);
      expect(rows.length, 10);
      final target = rows.firstWhere((r) => r.field == BaiduField.targetAvg);
      expect(target.value, 11.46);
      expect(target.extra, '185');
      expect(baiduValueText(target), '11.46(185家)');
      final rank = rows.firstWhere((r) => r.field == BaiduField.fundMainRank);
      expect(baiduValueText(rank), '5980/6441');
    });

    test('快照孤立点：只占对齐根，空档 null 断线，步进未到不显示', () {
      final rows = parseBaiduSeriesCsv(_seriesCsv);
      final bars = [
        DateTime(2026, 9, 3),
        DateTime(2026, 9, 4),
        DateTime(2026, 9, 7),
        DateTime(2026, 9, 14),
        DateTime(2026, 12, 14),
        DateTime(2026, 12, 15),
      ];
      final vals = baiduSeriesAtBars(
        rows: rows,
        barDates: bars,
        stepBarIdx: 5,
        field: BaiduField.scoreSynthesis,
      );
      // 9/3 爬取 -> 9/4 生效落第 1 根；9/12 爬取 -> 9/13 生效落 9/14 根；
      // 12/14 爬取 -> 12/15 生效落末根；其余 null（不连假曲线）。
      expect(vals, [null, 45, null, 47, null, 51]);
      final stepped = baiduSeriesAtBars(
        rows: rows,
        barDates: bars,
        stepBarIdx: 0,
        field: BaiduField.scoreSynthesis,
      );
      expect(stepped.every((v) => v == null), isTrue);
    });

    test('读数取最近已生效，生效日前为空', () {
      final rows = parseBaiduSeriesCsv(_seriesCsv);
      final bars = [DateTime(2026, 9, 3), DateTime(2026, 12, 15)];
      expect(baiduValueTextsAtBar(rows, bars, 0), isEmpty);
      final texts = baiduValueTextsAtBar(rows, bars, 1);
      expect(texts[BaiduField.scoreSynthesis], '51');
      expect(texts[BaiduField.fundMainNet], '-680万');
      expect(texts[BaiduField.targetAvg], '11.46(185家)');
      expect(texts[BaiduField.holderCount], '9.64万');
    });

    test('目标价标记：同槽保留、首根前快照对齐首根、同价分列', () {
      final rows = parseBaiduSeriesCsv(_seriesCsv);
      final bars = [DateTime(2026, 12, 15), DateTime(2026, 12, 16)];
      final marks = baiduTargetMarks(
        rows: rows,
        barDates: bars,
        stepBarIdx: 1,
        fields: {BaiduField.targetAvg, BaiduField.targetMax},
      );
      expect(marks.length, 2);
      expect(marks.every((m) => m.barIdx == 0), isTrue);
      // 统一口径（与快照序列/读数一致）：区间前快照对齐首根，不再静默丢弃。
      final lateBars = [DateTime(2026, 12, 20)];
      final lateMarks = baiduTargetMarks(
        rows: rows,
        barDates: lateBars,
        stepBarIdx: 0,
        fields: {BaiduField.targetAvg},
      );
      expect(lateMarks.length, 1);
      expect(lateMarks.single.barIdx, 0);
      expect(lateMarks.single.price, 11.46);
      // 目标价超出绘图区：贴边 + 方向标记（above/below），不再无声钳边。
      final above = baiduTargetMarkerPlacement(
          rawY: -20, plotTop: 0, plotH: 100, radius: 6);
      expect(above.edge, BaiduTargetEdge.above);
      expect(above.offscreen, isTrue);
      expect(above.y, greaterThanOrEqualTo(0));
      final below = baiduTargetMarkerPlacement(
          rawY: 140, plotTop: 0, plotH: 100, radius: 6);
      expect(below.edge, BaiduTargetEdge.below);
      expect(below.y, lessThanOrEqualTo(100));
      final inside = baiduTargetMarkerPlacement(
          rawY: 50, plotTop: 0, plotH: 100, radius: 6);
      expect(inside.edge, BaiduTargetEdge.none);
      expect(inside.y, 50);
      final samePrice = baiduTargetLayout(const [
        BaiduTargetMark(0, BaiduField.targetAvg, 10),
        BaiduTargetMark(0, BaiduField.targetMax, 10),
      ], 24);
      expect(samePrice.map((m) => m.centerFraction).toSet().length, 2);
    });

    test('技术事件：分类/方向/防未来/同日多事件/布局叠层', () {
      final rows = parseBaiduEventsCsv(_eventsCsv);
      expect(rows.length, 5);
      expect(rows.first.category, BaiduEventCategory.classic);
      expect(rows.first.direction, BaiduEventDirection.short);
      final bars = [
        DateTime(2026, 12, 8),
        DateTime(2026, 12, 9),
        DateTime(2026, 12, 10),
        DateTime(2026, 12, 11),
      ];
      final byBar = baiduEventsByBar(rows: rows, barDates: bars, stepBarIdx: 3);
      // 12/8 事件 12/9 生效落第 1 根（不回画事件当日），同日两条不丢；
      // 统一口径：3 月区间前事件对齐首根（与快照序列/读数的「首根前仍可见」一致）。
      expect(byBar.keys.toList(), [0, 1, 2, 3]);
      expect(byBar[0]!.length, 1);
      expect(byBar[0]!.single.category, BaiduEventCategory.classic);
      expect(byBar[0]!.single.direction, BaiduEventDirection.short);
      expect(byBar[1]!.length, 2);
      final atStep0 = baiduEventsByBar(rows: rows, barDates: bars, stepBarIdx: 0);
      expect(atStep0.keys.toList(), [0]);
      expect(atStep0[0]!.single.category, BaiduEventCategory.classic);
      final texts = baiduEventValueTextsAtBar(rows, bars, 3);
      expect(texts[BaiduEventCategory.oscillator], '看涨 异同移动平均线（MACD）');
      expect(texts[BaiduEventCategory.classic], '看跌 顶部三角形');
      final wide = baiduEventLayout(byBar, 24);
      final day1 = wide.where((m) => m.barIdx == 1).toList();
      expect(day1.length, 2);
      expect(day1.map((m) => m.centerFraction).toSet().length, 2);
      expect(day1.every((m) => m.below), isTrue); // L/U 在下方
      final narrow = baiduEventLayout(byBar, 8);
      expect(
        narrow.where((m) => m.barIdx == 1).map((m) => m.layer).toList(),
        [0, 1],
      );
      expect(BaiduStyle.eventColorOf(BaiduEventDirection.long),
          BaiduStyle.eventLongColor);
      expect(BaiduStyle.eventBelowCandle(BaiduEventDirection.short), isFalse);
    });

    test('十字读数分组汇总且防未来', () {
      final series = parseBaiduSeriesCsv(_seriesCsv);
      final events = parseBaiduEventsCsv(_eventsCsv);
      final bars = [DateTime(2026, 9, 3), DateTime(2026, 12, 15)];
      // 9/3：系列未生效（9/4 生效），但 3 月技术事件已生效应有事件行。
      final before = baiduAllCrosshairTooltipRows(
        series: series,
        events: events,
        barDates: bars,
        barIdx: 0,
      );
      expect(before.map((r) => r.label), ['百度技术事件']);
      final rows = baiduAllCrosshairTooltipRows(
        series: series,
        events: events,
        barDates: bars,
        barIdx: 1,
      );
      final labels = rows.map((r) => r.label).toList();
      expect(labels, containsAll(['百度目标价', '百度评分', '百度资金净额', '百度股东']));
      expect(
        rows.firstWhere((r) => r.label == '百度目标价').value,
        contains('11.46'),
      );
    });
  });

  group('百度全部指标目录与默认全关', () {
    test('主图七项归百度母类、副图四十项归百度母类 + 五个子分组，只挂 K0', () {
      final mains = buildMainIndicatorCatalog(3)
          .where((e) => e.kind.isBaiduTarget || e.kind.isBaiduEvent)
          .toList();
      expect(mains.length, 7);
      expect(mains.every((e) => e.kind.categoryLabel == '百度'), isTrue);
      expect(mains.every((e) => e.kn == 0), isTrue);
      // 百度母类下二级分组：目标价 3 项、技术事件 4 项。
      expect(
        mains.where((e) => e.kind.subCategoryLabel == '目标价').length,
        3,
      );
      expect(
        mains.where((e) => e.kind.subCategoryLabel == '技术事件').length,
        4,
      );
      final subs = buildSubIndicatorCatalog(3)
          .where((e) => e.kind.isBaiduSub)
          .toList();
      expect(subs.length, 40);
      expect(subs.every((e) => e.kn == 0), isTrue);
      expect(subs.every((e) => e.kind.categoryLabel == '百度'), isTrue);
      final byGroup = <String, int>{};
      for (final e in subs) {
        final sub = e.kind.subCategoryLabel ?? '';
        byGroup[sub] = (byGroup[sub] ?? 0) + 1;
      }
      expect(byGroup, {
        '评分': 5,
        '分析': 11,
        '资金': 13,
        '情绪': 7,
        '股东': 4,
      });
      expect(
        subs.map((e) => e.kind.baiduSubField).toSet().length,
        40,
      );
      expect(baiduSubIndicators.length, 40);
      expect(baiduTargetMainIndicators.length, 3);
      expect(baiduEventMainIndicators.length, 4);
    });

    test('默认全关且层全选含全部', () {
      final defM = defaultMainIndicatorsK0();
      expect(
        defM.any((e) => e.kind.isBaiduTarget || e.kind.isBaiduEvent),
        isFalse,
      );
      final defS = defaultSubIndicatorsK0();
      expect(defS.any((e) => e.kind.isBaiduSub), isFalse);
      final mainCat = buildMainIndicatorCatalog(1);
      expect(
        [...baiduTargetMainIndicators, ...baiduEventMainIndicators]
            .every(mainIndicatorsForLevel(0, mainCat).contains),
        isTrue,
      );
      final subCat = buildSubIndicatorCatalog(1);
      expect(
        baiduSubIndicators.every(subIndicatorsForLevel(0, subCat).contains),
        isTrue,
      );
    });

    test('分窗每窗独立：本地集只画本窗，全局集不串窗', () {
      final mainCat = buildMainIndicatorCatalog(3);
      final k1On = drawnMainIndicatorsForLevel(
        level: 1,
        selected: {
          const MainChartIndicator.kn(1),
          const MainChartIndicator.baiduTargetAvg(0),
          const MainChartIndicator.baiduEventOscillator(0),
        },
        muted: const {},
        catalog: mainCat,
      );
      expect(k1On, contains(const MainChartIndicator.baiduTargetAvg(0)));
      expect(k1On, contains(const MainChartIndicator.baiduEventOscillator(0)));
      final k0None = drawnMainIndicatorsForLevel(
        level: 0,
        selected: {const MainChartIndicator.kn(0)},
        muted: const {},
        catalog: mainCat,
      );
      expect(
        k0None.any((e) => e.kind.isBaiduTarget || e.kind.isBaiduEvent),
        isFalse,
      );
      final subK1 = drawnSubIndicatorsForLevel(
        level: 1,
        selected: {
          const SubChartIndicator.volume(1),
          const SubChartIndicator.baiduScoreSynthesis(0), // 全局集误含不串窗
        },
        muted: const {},
        localBaiduOn: {const SubChartIndicator.baiduFundMainNet(0)},
      );
      expect(subK1, contains(const SubChartIndicator.baiduFundMainNet(0)));
      expect(
        subK1,
        isNot(contains(const SubChartIndicator.baiduScoreSynthesis(0))),
      );
    });

    test('图例：百度组合成、副图五母类分组、只图形+名称', () {
      final groups = buildIndicatorLegends(
        mains: {
          const MainChartIndicator.baiduTargetAvg(0),
          const MainChartIndicator.baiduEventClassic(0),
        },
        subs: {
          const SubChartIndicator.baiduScoreSynthesis(0),
          const SubChartIndicator.baiduFundMainNet(0),
          const SubChartIndicator.baiduVoteUpRate(0),
        },
        mathConfig: const MathIndicatorConfig(),
      );
      final titles = groups.map((g) => g.title).toList();
      expect(titles, containsAll(['百度', '百度评分', '百度资金', '百度情绪']));
      final baidu = groups.firstWhere((g) => g.title == '百度');
      expect(baidu.lines.map((l) => l.label), ['目标价均值', '经典形态']);
      expect(baidu.lines.first.baiduTargetField, BaiduField.targetAvg);
      expect(baidu.lines.last.baiduEventCategory, BaiduEventCategory.classic);
      final fund = groups.firstWhere((g) => g.title == '百度资金');
      expect(fund.lines.single.bar, isTrue);
      // 分窗并集：全局集百度副图不串窗，本地集并入
      final union = captionLegendSubs(
        splitActive: true,
        singleSubs: const {},
        splitSubs: {const SubChartIndicator.baiduScoreSynthesis(0)},
        splitWindowBaiduSubOn: [
          {const SubChartIndicator.baiduFundMainNet(0)},
        ],
      );
      expect(union, contains(const SubChartIndicator.baiduFundMainNet(0)));
      expect(
        union,
        isNot(contains(const SubChartIndicator.baiduScoreSynthesis(0))),
      );
    });
  });
}
