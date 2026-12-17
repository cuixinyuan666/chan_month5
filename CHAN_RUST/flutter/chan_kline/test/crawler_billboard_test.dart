import 'package:chan_kline/data/crawler_billboard.dart';
import 'package:chan_kline/models/bar_feature_lookup.dart';
import 'package:chan_kline/models/chart_indicator.dart';
import 'package:chan_kline/models/math_indicator_config.dart';
import 'package:chan_kline/widgets/indicator_legend.dart';
import 'package:flutter_test/flutter_test.dart';

// 2025-09-03 周三涨幅偏离两条（同日多事件）、09-05 周五振幅+换手率两条、
// 09-08 周一跌幅偏离净卖出、09-09 周二其他净额为零；
// reason 含 ASCII 逗号一行走引号字段。
const _csv = '''
effective_date,trade_date,category,reason,buy_amt,sell_amt,net_amt,chg
2025-09-04,2025-09-03,涨幅偏离,日涨幅偏离值达到7%的前5只证券,188314585.0,133660859.0,54653726.0,10.0457
2025-09-04,2025-09-03,涨幅偏离,"连续三个交易日内,涨幅偏离值累计达到20%的证券",383744290.75,275267588.6,108476702.15,10.0457
2025-09-06,2025-09-05,振幅,日振幅值达到15%的前5只证券,474100942.6,213080596.95,261020345.65,3.0189
2025-09-06,2025-09-05,换手率,日换手率达到20%的前5只证券,474100942.6,213080596.95,261020345.65,3.0189
2025-09-09,2025-09-08,跌幅偏离,日跌幅偏离值达到7%的前5只证券,10000000.0,62000000.0,-52000000.0,-9.5
2025-09-10,2025-09-09,其他,其他上榜原因,5000000.0,5000000.0,0.0,1.0
bad,row
''';

// 2025-09-03 周三、09-04 周四、09-05 周五、09-08 周一、09-09 周二、09-10 周三
final _bars = [
  DateTime(2025, 9, 3),
  DateTime(2025, 9, 4),
  DateTime(2025, 9, 5),
  DateTime(2025, 9, 8),
  DateTime(2025, 9, 9),
  DateTime(2025, 9, 10),
];

void main() {
  group('解析', () {
    test('引号 reason（含 ASCII 逗号）不拆列、坏行丢弃、同日多事件不丢', () {
      final rows = parseBillboardCsv(_csv);
      expect(rows.length, 6);
      expect(rows[1].reason, '连续三个交易日内,涨幅偏离值累计达到20%的证券');
      expect(rows[1].netAmt, 108476702.15);
      expect(rows[1].category, BillboardCategory.rise);
      expect(
        rows.map((r) => r.category).toSet(),
        BillboardCategory.values.toSet(),
      );
    });

    test('未知 category 归其他、不丢事件', () {
      final rows = parseBillboardCsv('''
effective_date,trade_date,category,reason,buy_amt,sell_amt,net_amt,chg
2025-09-04,2025-09-03,未知类,某原因,1.0,2.0,-1.0,0.5
''');
      expect(rows.single.category, BillboardCategory.other);
    });
  });

  group('防未来对齐', () {
    test('事件不出现在 trade_date 当日 K、出现在下一交易日 K', () {
      final rows = parseBillboardCsv(_csv);
      final byBar = billboardEventsByBar(
        rows: rows,
        barDates: _bars,
        stepBarIdx: 5,
      );
      // 周三(0)=09-03 当日无事件；周四(1)=09-03 两条；周五(2) 无；
      // 周一(3)=09-05 两条（周六 effective 落周一）；周二(4)=09-08 一条；
      // 周三(5)=09-09 一条
      expect(byBar.keys.toList(), [1, 3, 4, 5]);
      expect(byBar[1]!.length, 2);
      expect(
        byBar[1]!.every((r) => r.tradeDate == DateTime(2025, 9, 3)),
        isTrue,
      );
      expect(byBar[3]!.map((r) => r.category), [
        BillboardCategory.amplitude,
        BillboardCategory.turnover,
      ]);
    });

    test('步进未到生效根不显示（回退步进看不到未来事件）', () {
      final rows = parseBillboardCsv(_csv);
      expect(
        billboardEventsByBar(rows: rows, barDates: _bars, stepBarIdx: 0),
        isEmpty,
      );
      final stepped = billboardEventsByBar(
        rows: rows,
        barDates: _bars,
        stepBarIdx: 1,
      );
      expect(stepped.keys.toList(), [1]);
    });

    test('区间前事件统一对齐首根 K（读数仍取最近已生效）', () {
      final rows = parseBillboardCsv('''
effective_date,trade_date,category,reason,buy_amt,sell_amt,net_amt,chg
2025-08-02,2025-08-01,跌幅偏离,日跌幅偏离值达到7%的前5只证券,1.0,2.0,-52000000.0,-9.5
2025-09-03,2025-09-02,涨幅偏离,日涨幅偏离值达到7%的前5只证券,2.0,1.0,54653726.0,10.0
''');
      // 可见区间自 2025-09-03 起：08-01 事件生效日在区间前，与快照序列
      // 同一口径对齐首根（不再丢事件）；09-02 事件 effective=09-03 恰为首根。
      final byBar =
          billboardEventsByBar(rows: rows, barDates: _bars, stepBarIdx: 5);
      expect(byBar.keys.toList(), [0]);
      expect(byBar[0]!.length, 2);
      expect(
        byBar[0]!.map((e) => e.category).toSet(),
        {BillboardCategory.rise, BillboardCategory.fall},
      );
      // 读数不受影响：首根时跌幅偏离最近已生效仍是区间外那条。
      expect(
        billboardValueTextsAtBar(rows, _bars, 0)[BillboardCategory.fall],
        '净卖-0.52亿',
      );
    });

    test('类别过滤：只开涨幅偏离时其余事件不画', () {
      final rows = parseBillboardCsv(_csv);
      final byBar = billboardEventsByBar(
        rows: rows,
        barDates: _bars,
        stepBarIdx: 5,
        categories: {BillboardCategory.rise},
      );
      expect(byBar.keys.toList(), [1]);
      expect(byBar[1]!.length, 2);
    });
  });

  group('读数（最近已生效）', () {
    test('生效日前为空；每类取该类最近已生效净额；步进未到不读数', () {
      final rows = parseBillboardCsv(_csv);
      expect(billboardValueTextsAtBar(rows, _bars, 0), isEmpty);
      expect(billboardLatestEventAtBar(rows, _bars, 0), isNull);

      final atThu = billboardValueTextsAtBar(rows, _bars, 1);
      expect(atThu, {BillboardCategory.rise: '净买+1.08亿'});

      final atMon = billboardValueTextsAtBar(rows, _bars, 3);
      expect(atMon[BillboardCategory.rise], '净买+1.08亿');
      expect(atMon[BillboardCategory.amplitude], '净买+2.61亿');
      expect(atMon[BillboardCategory.turnover], '净买+2.61亿');
      expect(atMon.containsKey(BillboardCategory.fall), isFalse);

      final atEnd = billboardValueTextsAtBar(rows, _bars, 5);
      expect(atEnd[BillboardCategory.fall], '净卖-0.52亿');
      expect(atEnd[BillboardCategory.other], '净额0');
    });

    test('十字行：最近已生效事件日期/类型/净额，生效日前为空', () {
      final rows = parseBillboardCsv(_csv);
      expect(
        billboardCrosshairTooltipRows(rows: rows, barDates: _bars, barIdx: 0),
        isEmpty,
      );
      final cross = billboardCrosshairTooltipRows(
        rows: rows,
        barDates: _bars,
        barIdx: 3,
      );
      expect(cross.length, 1);
      expect(cross.single.label, '龙虎榜');
      expect(cross.single.value, contains('2025-09-05'));
      expect(cross.single.value, contains('换手率'));
      expect(cross.single.value, contains('净买+2.61亿'));
      // 步进/十字停在 09-05 当日（bar 2）：09-05 事件盘后才公布，不得读出
      final sameDay = billboardCrosshairTooltipRows(
        rows: rows,
        barDates: _bars,
        barIdx: 2,
      );
      expect(sameDay.single.value, contains('2025-09-03'));
    });
  });

  group('标记布局与样式', () {
    test('颜色分方向、上下侧分方向', () {
      expect(BillboardStyle.colorOfNet(1), BillboardStyle.netBuyColor);
      expect(BillboardStyle.colorOfNet(-1), BillboardStyle.netSellColor);
      expect(BillboardStyle.colorOfNet(0), BillboardStyle.flatColor);
      expect(BillboardStyle.colorOfNet(null), BillboardStyle.flatColor);
      expect(BillboardStyle.belowCandle(1), isTrue);
      expect(BillboardStyle.belowCandle(-1), isFalse);
      expect(BillboardStyle.belowCandle(0), isTrue);
    });

    test('同根多事件横向错开；槽窄时纵向叠层；上下两侧互不影响', () {
      final rows = parseBillboardCsv(_csv);
      final byBar = billboardEventsByBar(
        rows: rows,
        barDates: _bars,
        stepBarIdx: 5,
      );
      final wide = billboardMarkerLayout(byBar, 24);
      final thu = wide.where((m) => m.barIdx == 1).toList();
      expect(thu.length, 2);
      expect(thu.map((m) => m.centerFraction).toSet().length, 2);
      expect(thu.every((m) => m.layer == 0 && m.below), isTrue);

      final narrow = billboardMarkerLayout(byBar, 8);
      final thuN = narrow.where((m) => m.barIdx == 1).toList();
      expect(thuN.map((m) => m.layer).toList(), [0, 1]);
      expect(thuN[1].layerOffset, greaterThan(0));

      final fall = wide.singleWhere(
        (m) => m.row.category == BillboardCategory.fall,
      );
      expect(fall.below, isFalse);
      final other = wide.singleWhere(
        (m) => m.row.category == BillboardCategory.other,
      );
      expect(other.below, isTrue);
    });
  });

  group('注册与开关模型', () {
    test('龙虎榜五项嵌入百度母类（子分组龙虎榜）、只挂 K0、默认全关', () {
      final catalog = buildMainIndicatorCatalog(3);
      final bb = catalog.where((e) => e.kind.isBillboard).toList();
      expect(bb.length, 5);
      expect(bb.every((e) => e.kn == 0), isTrue);
      expect(bb.every((e) => e.kind.categoryLabel == '百度'), isTrue);
      expect(bb.every((e) => e.kind.subCategoryLabel == '龙虎榜'), isTrue);
      expect(bb.map((e) => e.label).join('|'), '涨幅偏离|跌幅偏离|振幅|换手率|其他');
      expect(
        bb.map((e) => e.kind.billboardCategory).toSet().length,
        BillboardCategory.values.length,
      );
      final def = defaultMainIndicatorsK0();
      expect(def.any((e) => e.kind.isBillboard), isFalse);
      expect(bb.every((e) => !isDefaultDrawnMain(e)), isTrue);
      expect(bb.every(mainIndicatorsForLevel(0, catalog).contains), isTrue);
    });

    test('分窗绘制：本窗本地开启集才画，别的层窗不串', () {
      final catalog = buildMainIndicatorCatalog(3);
      // 模拟 kline_chart _effectiveSelectedMains：全局集龙虎榜被剔除，
      // 只剩本窗本地开启集进入 selected。
      final k1On = drawnMainIndicatorsForLevel(
        level: 1,
        selected: {
          const MainChartIndicator.kn(1),
          const MainChartIndicator.billboardRise(0),
        },
        muted: const {},
        catalog: catalog,
      );
      expect(k1On, contains(const MainChartIndicator.billboardRise(0)));
      expect(k1On.contains(const MainChartIndicator.billboardFall(0)), isFalse);

      final k0None = drawnMainIndicatorsForLevel(
        level: 0,
        selected: {const MainChartIndicator.kn(0)},
        muted: const {},
        catalog: catalog,
      );
      expect(k0None.any((e) => e.kind.isBillboard), isFalse);
    });

    test('图例：合成一组龙虎榜、只列已勾选、只图形+名称；分窗取各窗并集', () {
      final groups = buildIndicatorLegends(
        mains: {
          const MainChartIndicator.billboardRise(0),
          const MainChartIndicator.billboardAmplitude(0),
        },
        subs: const {},
        mathConfig: const MathIndicatorConfig(),
      );
      expect(groups.length, 1);
      expect(groups.single.title, '龙虎榜');
      expect(groups.single.lines.map((l) => l.label).join('|'), '涨幅偏离|振幅');
      expect(groups.single.lines.map((l) => l.billboardCategory), [
        BillboardCategory.rise,
        BillboardCategory.amplitude,
      ]);
      expect(
        groups.single.lines.every((l) => !RegExp(r'\d').hasMatch(l.label)),
        isTrue,
      );

      final union = captionLegendMains(
        splitActive: true,
        singleMains: const {},
        splitMains: {
          const MainChartIndicator.kn(1),
          const MainChartIndicator.billboardFall(0), // 全局集龙虎榜不串窗
        },
        splitWindowBillboardOn: [
          {const MainChartIndicator.billboardRise(0)},
          {const MainChartIndicator.billboardTurnover(0)},
        ],
      );
      expect(union, contains(const MainChartIndicator.billboardRise(0)));
      expect(union, contains(const MainChartIndicator.billboardTurnover(0)));
      expect(
        union.contains(const MainChartIndicator.billboardFall(0)),
        isFalse,
      );
      expect(union, contains(const MainChartIndicator.kn(1)));
    });
  });
}
