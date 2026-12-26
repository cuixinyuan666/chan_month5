import 'package:chan_kline/data/crawler_margin.dart';
import 'package:chan_kline/models/bar_feature_lookup.dart';
import 'package:chan_kline/models/chart_indicator.dart';
import 'package:chan_kline/models/math_indicator_config.dart';
import 'package:chan_kline/widgets/indicator_legend.dart';
import 'package:flutter_test/flutter_test.dart';

const _csv = '''
effective_date,trade_date,rzjme,rzyezb,rqye,rzye
2026-12-12,2026-12-11,2496242.0,2.51206376,0.0,65941085.0
2026-12-15,2026-12-14,111667.0,2.51631778,,66052752.0
2026-12-16,2026-12-15,-493966.0,2.56623839,120000.0,65558786.0
bad,row
2026-12-17,2026-12-16,,2.60,0.0,65000000.0
''';

// 2026-12-11 周五、12-14 周一、12-15 周二、12-16 周三、12-17 周四
final _bars = [
  DateTime(2026, 12, 11),
  DateTime(2026, 12, 14),
  DateTime(2026, 12, 15),
  DateTime(2026, 12, 16),
  DateTime(2026, 12, 17),
];

void main() {
  group('解析', () {
    test('坏行丢弃、空字段记 null、按生效日升序', () {
      final rows = parseMarginCsv(_csv);
      expect(rows.length, 4);
      expect(rows.first.tradeDate, DateTime(2026, 12, 11));
      expect(rows[1].shortBalance, isNull);
      expect(rows.last.netBuy, isNull);
      expect(rows.last.balanceRatio, 2.60);
    });
  });

  group('防未来对齐', () {
    test('T 日数据 T+1 生效：周五 trade 周六 effective 落到周一 K，不回画周五', () {
      final rows = parseMarginCsv(_csv);
      final byBar = marginRowsByBar(rows: rows, barDates: _bars, stepBarIdx: 4);
      // 周五(0) 无数据；周一(1)=12-11 行；周二(2)=12-14 行；
      // 周三(3)=12-15 行；周四(4)=12-16 行
      expect(byBar.keys.toList(), [1, 2, 3, 4]);
      expect(byBar[1]!.tradeDate, DateTime(2026, 12, 11));
      expect(byBar[2]!.tradeDate, DateTime(2026, 12, 14));
    });

    test('步进未到生效根不显示（回退步进看不到未来值）', () {
      final rows = parseMarginCsv(_csv);
      final byBar = marginRowsByBar(rows: rows, barDates: _bars, stepBarIdx: 1);
      expect(byBar.keys.toList(), [1]);
      final series = marginSeriesAtBars(
        rows: rows,
        barDates: _bars,
        stepBarIdx: 1,
        field: MarginField.netBuy,
      );
      expect(series, [null, 2496242.0, null, null, null]);
    });

    test('空值断线：字段为空的根序列为 null，不拿旧值填充', () {
      final rows = parseMarginCsv(_csv);
      final rq = marginSeriesAtBars(
        rows: rows,
        barDates: _bars,
        stepBarIdx: 4,
        field: MarginField.shortBalance,
      );
      expect(rq, [null, 0.0, null, 120000.0, 0.0]);
      final net = marginSeriesAtBars(
        rows: rows,
        barDates: _bars,
        stepBarIdx: 4,
        field: MarginField.netBuy,
      );
      expect(net.last, isNull);
    });
  });

  group('读数（最近已生效）', () {
    test('生效日前为空；当步取最近一行；空字段不入表', () {
      final rows = parseMarginCsv(_csv);
      expect(marginValuesAtBar(rows, _bars, 0), isEmpty);
      final atMon = marginValuesAtBar(rows, _bars, 1);
      expect(atMon[MarginField.netBuy], 2496242.0);
      final atTue = marginValuesAtBar(rows, _bars, 2);
      expect(atTue[MarginField.netBuy], 111667.0);
      expect(atTue.containsKey(MarginField.shortBalance), isFalse);
      final texts = marginValueTextsAtBar(rows, _bars, 3);
      expect(texts[MarginField.netBuy], '-49.4万');
      expect(texts[MarginField.balanceRatio], '2.57%');
      expect(texts[MarginField.shortBalance], '12.0万');
    });

    test('十字行与读数同源、生效日前为空', () {
      final rows = parseMarginCsv(_csv);
      expect(
        marginCrosshairTooltipRows(rows: rows, barDates: _bars, barIdx: 0),
        isEmpty,
      );
      final cross = marginCrosshairTooltipRows(
        rows: rows,
        barDates: _bars,
        barIdx: 3,
      );
      expect(cross.length, 3);
      expect(cross.any((r) => r.label == '两融融资净买入'), isTrue);
      expect(cross.any((r) => r.label == '两融融资余额占比'), isTrue);
    });
  });

  group('注册与开关模型', () {
    test('母类两融三项独立、只挂 K0、默认全关', () {
      final catalog = buildSubIndicatorCatalog(3);
      final margin = catalog.where((e) => e.kind.isMargin).toList();
      expect(margin.length, 3);
      expect(margin.every((e) => e.kn == 0), isTrue);
      expect(margin.every((e) => e.kind.categoryLabel == '两融'), isTrue);
      expect(margin.map((e) => e.label).join('|'), '融资净买入|融资余额占比|融券余额');
      expect(
        margin.map((e) => e.kind.marginField).toSet().length,
        MarginField.values.length,
      );
      final def = defaultSubIndicatorsK0();
      expect(def.any((e) => e.kind.isMargin), isFalse);
      expect(margin.every((e) => !isDefaultDrawnSub(e)), isTrue);
      // K0 层全选含两融三项
      final level0 = subIndicatorsForLevel(0, catalog);
      expect(margin.every(level0.contains), isTrue);
    });

    test('分窗每窗独立：本地开启集只画本窗，全局集里的两融不串窗', () {
      final sel = <SubChartIndicator>{
        const SubChartIndicator.volume(1),
        ...marginSubIndicators, // 全局集误含两融也不应画到分窗
      };
      final k1None = drawnSubIndicatorsForLevel(
        level: 1,
        selected: sel,
        muted: const {},
      );
      expect(k1None.any((e) => e.kind.isMargin), isFalse);
      expect(k1None, contains(const SubChartIndicator.volume(1)));

      final k1On = drawnSubIndicatorsForLevel(
        level: 1,
        selected: sel,
        muted: const {},
        localMarginOn: {const SubChartIndicator.marginNetBuy(0)},
      );
      expect(k1On, contains(const SubChartIndicator.marginNetBuy(0)));
      expect(
        k1On.contains(const SubChartIndicator.marginBalanceRatio(0)),
        isFalse,
      );

      final k0On = drawnSubIndicatorsForLevel(
        level: 0,
        selected: sel,
        muted: const {},
        localMarginOn: marginSubIndicators.toSet(),
      );
      expect(marginSubIndicators.every(k0On.contains), isTrue);
    });

    test('图例：合成一组两融、只列已勾选、只图形+名称；分窗取各窗并集', () {
      final groups = buildIndicatorLegends(
        mains: const {},
        subs: {
          const SubChartIndicator.marginNetBuy(0),
          const SubChartIndicator.marginBalanceRatio(0),
        },
        mathConfig: const MathIndicatorConfig(),
      );
      expect(groups.length, 1);
      expect(groups.single.title, '两融');
      expect(groups.single.lines.map((l) => l.label).join('|'), '融资净买入|融资余额占比');
      expect(groups.single.lines.first.bar, isTrue);
      expect(groups.single.lines.last.bar, isFalse);
      expect(
        groups.single.lines.every((l) => !RegExp(r'\d').hasMatch(l.label)),
        isTrue,
      );

      final union = captionLegendSubs(
        splitActive: true,
        singleSubs: const {},
        splitSubs: {const SubChartIndicator.volume(1)},
        splitWindowMarginOn: [
          {const SubChartIndicator.marginNetBuy(0)},
          {const SubChartIndicator.marginShortBalance(0)},
        ],
      );
      expect(union, contains(const SubChartIndicator.marginNetBuy(0)));
      expect(union, contains(const SubChartIndicator.marginShortBalance(0)));
      expect(union, contains(const SubChartIndicator.volume(1)));
    });
  });
}
