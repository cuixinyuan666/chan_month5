import 'package:chan_kline/data/crawler_baidu.dart';
import 'package:chan_kline/data/crawler_eastmoney.dart';
import 'package:chan_kline/models/bar_feature_lookup.dart';
import 'package:chan_kline/models/chart_indicator.dart';
import 'package:chan_kline/widgets/indicator_legend.dart';
import 'package:chan_kline/models/math_indicator_config.dart';
import 'package:flutter_test/flutter_test.dart';

const _seriesCsv = '''
effective_date,source_date,field,value,extra
2026-01-05,2026-01-04,prime_cost,1.49,20日1.46/60日1.40
2026-01-05,2026-01-04,emc_score,56.6,
2026-01-05,2026-01-04,emc_prime_inflow,-925.5,
2026-01-06,2026-01-05,emc_score,50.5,
2026-01-05,2026-01-04,pe_ttm,-9.72,
2026-01-05,2026-01-04,popularity_rank,5187,5223
2026-01-05,2026-01-04,consensus_eps,1.23,2026
2026-01-06,2026-01-05,holder_num,96390,2025-12-31
2026-01-06,2026-01-05,holder_ratio,-4.10,
2026-01-06,2026-01-05,avg_hold,24315,
''';

const _eventsCsv = '''
effective_date,event_date,category,direction,name,price,extra
2026-01-05,2026-01-04,block_trade,S,"溢价-1.78%, 额2320万",2.21,
2026-01-05,2026-01-04,research,L,买入 华安证券,3.50,标题
2026-01-06,2026-01-05,earn_forecast,S,首亏 归母-0.10~-0.05亿,,
2026-01-05,2026-01-04,concept,U,低价股、跨境电商,,
2026-01-05,2026-01-04,diag_text,U,股价趋势短期震荡。,,
2027-03-01,2027-03-01,unlock,U,定向增发 占比1.20%,,
''';

void main() {
  group('东财字段/目录模型（2026-12-18）', () {
    test('母类东财+子分组：主图10项(价位3/事件7) 副图29项七子分组', () {
      final mainCat = buildMainIndicatorCatalog(3);
      final subCat = buildSubIndicatorCatalog(3);
      final mains = mainCat.where((e) => e.kind.isEastmoneyLocal).toList();
      expect(mains.length, 10);
      expect(mains.every((e) => e.kind.categoryLabel == '东财'), isTrue);
      expect(mains.every((e) => e.kind.categoryOrder == 11), isTrue);
      expect(mains.every((e) => e.kn == 0), isTrue);
      expect(
          mains.where((e) => e.kind.subCategoryLabel == '价位').length, 3);
      expect(
          mains.where((e) => e.kind.subCategoryLabel == '事件').length, 7);
      final subs = subCat.where((e) => e.kind.isEastmoneySub).toList();
      expect(subs.length, 29);
      expect(subs.every((e) => e.kind.categoryLabel == '东财'), isTrue);
      expect(subs.every((e) => e.kind.categoryOrder == 41), isTrue);
      final counts = <String, int>{};
      for (final e in subs) {
        counts[e.kind.subCategoryLabel!] =
            (counts[e.kind.subCategoryLabel!] ?? 0) + 1;
      }
      expect(counts, {
        '千股千评': 5,
        '估值': 5,
        '诊断': 5,
        '财务': 7,
        '股东户数': 3,
        '质押': 1,
        '一致预期': 3,
      });
      // 默认全关
      expect(mains.every((e) => !isDefaultDrawnMain(e)), isTrue);
      expect(subs.every((e) => !isDefaultDrawnSub(e)), isTrue);
      // 组内字段序（不靠 label tie-break）
      final ordered = subs.toList()
        ..sort((a, b) =>
            subIndicatorPickerOrder(a).compareTo(subIndicatorPickerOrder(b)));
      expect(ordered.first.label, '综合分');
      expect(ordered[5].label, 'PE(TTM)');
    });

    test('每字段唯一色且与百度40色跨源不撞；柱正负同色相', () {
      final emColors = {
        for (final f in EastmoneyField.values) EastmoneyStyle.colorOf(f),
        EastmoneyStyle.priceColorOf(EastmoneyPriceKind.researchAim),
        EastmoneyStyle.priceColorOf(EastmoneyPriceKind.blockTrade),
      };
      expect(emColors.length, EastmoneyField.values.length + 2);
      final baiduColors = {
        for (final f in BaiduField.values)
          if (!f.isTarget) BaiduStyle.colorOf(f),
      };
      expect(emColors.intersection(baiduColors), isEmpty);
      for (final f in EastmoneyField.values.where((f) => f.isBar)) {
        expect(EastmoneyStyle.barPositiveOf(f), EastmoneyStyle.colorOf(f));
        expect(EastmoneyStyle.barNegativeOf(f).a,
            lessThan(EastmoneyStyle.barPositiveOf(f).a));
      }
      expect(EastmoneyField.values.every((f) => f.shortLabel.isNotEmpty),
          isTrue);
    });
  });

  group('东财解析/对齐/读数', () {
    test('parse 引号字段 + 稳定排序', () {
      final events = parseEastmoneyEventsCsv(_eventsCsv);
      expect(events.length, 6);
      final block = events
          .firstWhere((e) => e.category == EastmoneyEventCategory.blockTrade);
      expect(block.name, '溢价-1.78%, 额2320万');
      expect(block.price, 2.21);
      expect(block.direction, EastmoneyEventDirection.short);
    });

    test('首根口径统一 + 步进未到不画不读', () {
      final series = parseEastmoneySeriesCsv(_seriesCsv);
      final events = parseEastmoneyEventsCsv(_eventsCsv);
      // bars 首根在 effective 之后：对齐首根
      final bars = [DateTime(2026, 2, 2), DateTime(2026, 2, 3)];
      final seq = eastmoneySeriesAtBars(
        rows: series,
        barDates: bars,
        stepBarIdx: 0,
        field: EastmoneyField.emcScore,
      );
      // 两行快照都对齐首根，同槽后行覆盖
      expect(seq[0], 50.5);
      expect(seq[1], isNull);
      final texts = eastmoneyValueTextsAtBar(series, bars, 0);
      expect(texts[EastmoneyField.primeCost], '1.49(20日1.46/60日1.40)');
      expect(texts[EastmoneyField.popularityRank], '5187/5223');
      expect(texts[EastmoneyField.consensusEps], '1.23(2026年)');
      expect(texts[EastmoneyField.emcPrimeInflow], '-926万');
      // 股东户数 effective=公告日+1（2026-01-06）：首根对齐读数
      expect(texts[EastmoneyField.holderNum], '96390');
      expect(texts[EastmoneyField.holderRatio], '-4.10%');
      expect(texts[EastmoneyField.avgHold], '24315');
      final marks = eastmoneyPriceMarks(
        series: series,
        events: events,
        barDates: bars,
        stepBarIdx: 0,
        kinds: EastmoneyPriceKind.values.toSet(),
      );
      expect(marks.length, 3);
      expect(marks.every((m) => m.barIdx == 0), isTrue);
      final evByBar = eastmoneyEventsByBar(
        rows: events,
        barDates: bars,
        stepBarIdx: 0,
        categories: {EastmoneyEventCategory.earnForecast},
      );
      expect(evByBar.keys, [0]);
      // 未来解禁步进未到不画不读
      final unlockByBar = eastmoneyEventsByBar(
        rows: events,
        barDates: bars,
        stepBarIdx: 1,
        categories: {EastmoneyEventCategory.unlock},
      );
      expect(unlockByBar, isEmpty);
      // 步进在 effective 之前：无读数
      final earlyBars = [DateTime(2026, 1, 4), DateTime(2026, 1, 5)];
      expect(eastmoneyValueTextsAtBar(series, earlyBars, 0), isEmpty);
      // 公告日 2026-01-05 当根不读股东户数（防未来），次根才读
      final atNotice = eastmoneyValueTextsAtBar(series, earlyBars, 1);
      expect(atNotice.containsKey(EastmoneyField.holderNum), isFalse);
      final seqEarly = eastmoneySeriesAtBars(
        rows: series,
        barDates: earlyBars,
        stepBarIdx: 1,
        field: EastmoneyField.emcScore,
      );
      expect(seqEarly, [null, 56.6]);
    });

    test('价格/事件读数文本', () {
      final series = parseEastmoneySeriesCsv(_seriesCsv);
      final events = parseEastmoneyEventsCsv(_eventsCsv);
      final bars = [DateTime(2026, 1, 5), DateTime(2026, 1, 6)];
      final priceTexts =
          eastmoneyPriceValueTextsAtBar(series, events, bars, 1);
      expect(priceTexts[EastmoneyPriceKind.researchAim],
          '3.50(买入 华安证券)');
      expect(priceTexts[EastmoneyPriceKind.blockTrade],
          contains('2.21'));
      final eventTexts = eastmoneyEventValueTextsAtBar(events, bars, 1);
      expect(eventTexts[EastmoneyEventCategory.earnForecast],
          contains('首亏'));
      expect(eventTexts[EastmoneyEventCategory.concept], '低价股、跨境电商');
    });

    test('十字分组行+短名+概念/诊断文本，与开关解耦', () {
      final series = parseEastmoneySeriesCsv(_seriesCsv);
      final events = parseEastmoneyEventsCsv(_eventsCsv);
      final bars = [DateTime(2026, 1, 6)];
      final rows = eastmoneyCrosshairTooltipRows(
        series: series,
        events: events,
        barDates: bars,
        barIdx: 0,
      );
      final labels = rows.map((r) => r.label).toList();
      expect(labels, containsAll(['东财价位', '东财千股千评', '东财估值', '东财股东户数', '东财概念', '东财诊断']));
      final qian = rows.firstWhere((r) => r.label == '东财千股千评');
      expect(qian.value, contains('综合'));
      expect(qian.value, contains('50.5'));
    });

    test('图例东财组只图形+名称、颜色同源；caption 并集', () {
      final groups = buildIndicatorLegends(
        mains: {
          const MainChartIndicator.eastmoneyPrimeCost(0),
          const MainChartIndicator.eastmoneyEarnForecast(0),
        },
        subs: {
          const SubChartIndicator.eastmoneyEmcScore(0),
          const SubChartIndicator.eastmoneyEmcPrimeInflow(0),
        },
        mathConfig: const MathIndicatorConfig(),
      );
      final titles = groups.map((g) => g.title).toList();
      expect(titles, containsAll(['东财', '东财·千股千评']));
      final main = groups.firstWhere((g) => g.title == '东财');
      expect(main.lines.map((l) => l.label), ['主力成本', '业绩预告']);
      expect(main.lines.first.color,
          EastmoneyStyle.priceColorOf(EastmoneyPriceKind.primeCost));
      final sub = groups.firstWhere((g) => g.title == '东财·千股千评');
      final inflow = sub.lines.firstWhere((l) => l.label == '主力净流入');
      expect(inflow.bar, isTrue);
      expect(inflow.color,
          EastmoneyStyle.barPositiveOf(EastmoneyField.emcPrimeInflow));
      expect(inflow.color2,
          EastmoneyStyle.barNegativeOf(EastmoneyField.emcPrimeInflow));

      final legendMains = captionLegendMains(
        splitActive: true,
        singleMains: const {},
        splitMains: {const MainChartIndicator.eastmoneyPrimeCost(0)},
        splitWindowEastmoneyOn: [
          {const MainChartIndicator.eastmoneyUnlock(0)},
        ],
      );
      expect(legendMains, {const MainChartIndicator.eastmoneyUnlock(0)});
      final legendSubs = captionLegendSubs(
        splitActive: true,
        singleSubs: const {},
        splitSubs: {const SubChartIndicator.eastmoneyEmcScore(0)},
        splitWindowEastmoneySubOn: [
          {const SubChartIndicator.eastmoneyFinEps(0)},
        ],
      );
      expect(legendSubs, {const SubChartIndicator.eastmoneyFinEps(0)});
    });

    test('drawn*ForLevel 分窗本地集隔离', () {
      final catalog = buildMainIndicatorCatalog(2);
      final drawn0 = drawnMainIndicatorsForLevel(
        level: 1,
        selected: {
          const MainChartIndicator.kn(1),
          const MainChartIndicator.eastmoneyPrimeCost(0),
        },
        muted: const {},
        catalog: catalog,
      );
      expect(drawn0, contains(const MainChartIndicator.eastmoneyPrimeCost(0)));
      final drawnSubs = drawnSubIndicatorsForLevel(
        level: 1,
        selected: {const SubChartIndicator.eastmoneyEmcScore(0)},
        muted: const {},
        localEastmoneyOn: const {},
      );
      expect(drawnSubs, isEmpty);
      final drawnSubs2 = drawnSubIndicatorsForLevel(
        level: 1,
        selected: const {},
        muted: const {},
        localEastmoneyOn: {const SubChartIndicator.eastmoneyEmcScore(0)},
      );
      expect(drawnSubs2, {const SubChartIndicator.eastmoneyEmcScore(0)});
    });
  });
}
