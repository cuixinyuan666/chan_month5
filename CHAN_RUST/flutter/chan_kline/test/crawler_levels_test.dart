import 'package:chan_kline/data/crawler_levels.dart';
import 'package:chan_kline/models/chart_indicator.dart';
import 'package:chan_kline/models/math_indicator_config.dart';
import 'package:chan_kline/widgets/indicator_legend.dart';
import 'package:flutter_test/flutter_test.dart';
import 'dart:ui' show Color;

const _csv = '''
effective_date,crawl_date,short_support,short_resistance,long_support,long_resistance,stop_loss_bull,stop_loss_bear
2026-09-04,2026-09-03,1.40,1.52,1.40,1.91,,
2026-09-13,2026-09-12,1.40,1.46,1.40,1.91,,
2026-12-16,2026-12-15,1.10,1.27,1.10,1.91,1.24,0.99
''';

// 2026-09-01 起连续自然日充当 K 线日期（对齐逻辑只看日期先后）。
List<DateTime> _bars(int n) =>
    [for (var i = 0; i < n; i++) DateTime(2026, 9, 1).add(Duration(days: i))];

void main() {
  group('parseBaiduLevelsCsv', () {
    test('解析行数、空值与排序', () {
      final rows = parseBaiduLevelsCsv(_csv);
      expect(rows.length, 3);
      expect(rows.first.shortResistance, 1.52);
      expect(rows.first.stopLossBull, isNull); // 9月无止损
      expect(rows.last.stopLossBull, 1.24);
      expect(rows.last.stopLossBear, 0.99);
      // 生效日恒晚于爬取日
      for (final r in rows) {
        expect(r.effectiveDate.isAfter(r.crawlDate), isTrue);
      }
    });
  });

  group('防未来对齐', () {
    final rows = parseBaiduLevelsCsv(_csv);
    final bars = _bars(120); // 2026-09-01 .. 2026-12-29

    test('生效日前不显示：步进在 9/3（爬取日）无任何线段', () {
      final segs = baiduLevelSegments(rows: rows, barDates: bars, stepBarIdx: 2);
      expect(segs, isEmpty);
    });

    test('生效日后显示：步进到 9/4 出现第一组，起点=9/4', () {
      final segs = baiduLevelSegments(rows: rows, barDates: bars, stepBarIdx: 3);
      expect(segs.length, 4); // 短支/短压/长支/长压，无止损
      expect(segs.every((s) => s.startBarIdx == 3 && s.endBarIdx == 3), isTrue);
      final res = segs.firstWhere((s) => s.field == BaiduLevelField.shortResistance);
      expect(res.price, 1.52);
    });

    test('有数据才画：每组只画一槽，空档不连线不延伸', () {
      // 步进到 9/20（下标19）：只有 9/4、9/13 两槽有线
      final segs = baiduLevelSegments(rows: rows, barDates: bars, stepBarIdx: 19);
      final res = segs
          .where((s) => s.field == BaiduLevelField.shortResistance)
          .toList();
      expect(res.length, 2);
      expect(res[0].price, 1.52);
      expect(res[0].startBarIdx, 3); // 9/4
      expect(res[0].endBarIdx, 3); // 只一槽，不拉到 9/12
      expect(res[1].price, 1.46);
      expect(res[1].startBarIdx, 12); // 9/13
      expect(res[1].endBarIdx, 12);
      // 空档（9/5..9/12、9/14..9/20）无任何线段
      expect(segs.every((e) => e.startBarIdx == 3 || e.startBarIdx == 12),
          isTrue);
      expect(segs.every((e) => e.startBarIdx == e.endBarIdx), isTrue);
    });

    test('相邻日连续爬取：相邻槽位相接成连续线', () {
      final daily = parseBaiduLevelsCsv('''
effective_date,crawl_date,short_support,short_resistance,long_support,long_resistance,stop_loss_bull,stop_loss_bear
2026-12-15,2026-12-14,1.10,1.27,1.10,1.91,1.21,1.02
2026-12-16,2026-12-15,1.10,1.27,1.10,1.91,1.24,0.99
2026-12-17,2026-12-16,1.09,1.27,1.09,1.91,1.28,0.97
''');
      final decBars = [
        for (var i = 0; i < 6; i++) DateTime(2026, 12, 14).add(Duration(days: i)),
      ];
      final segs =
          baiduLevelSegments(rows: daily, barDates: decBars, stepBarIdx: 5);
      final sup = segs
          .where((e) => e.field == BaiduLevelField.shortSupport)
          .map((e) => e.startBarIdx)
          .toList();
      expect(sup, [1, 2, 3]); // 12/15,16,17 三槽相接，12/14 与 12/18+ 无线
    });

    test('12月组含止损；步进未到12月时止损不出现', () {
      final sep = baiduLevelSegments(rows: rows, barDates: bars, stepBarIdx: 30);
      expect(sep.any((s) => s.field == BaiduLevelField.stopLossBull), isFalse);
      final dec = baiduLevelSegments(rows: rows, barDates: bars, stepBarIdx: 119);
      final bull = dec.firstWhere((s) => s.field == BaiduLevelField.stopLossBull);
      expect(bull.price, 1.24);
      expect(bars[bull.startBarIdx], DateTime(2026, 12, 16));
    });
  });

  group('验收修复（2026-12-16）', () {
    test('爬取12/1→12/2那根K起显示，12/1那根不显示，不延伸', () {
      final rows = parseBaiduLevelsCsv('''
effective_date,crawl_date,short_support,short_resistance,long_support,long_resistance,stop_loss_bull,stop_loss_bear
2026-12-02,2026-12-01,1.10,1.27,1.10,1.91,1.24,0.99
''');
      final bars = [
        DateTime(2026, 11, 30),
        DateTime(2026, 12, 1),
        DateTime(2026, 12, 2),
        DateTime(2026, 12, 3),
      ];
      // 步进到 12/1（爬取日）：无任何线段
      expect(baiduLevelSegments(rows: rows, barDates: bars, stepBarIdx: 1),
          isEmpty);
      // 步进到 12/2：六线齐，起点=12/2下标2，右端截到当步2（不延伸到12/3）
      final segs = baiduLevelSegments(rows: rows, barDates: bars, stepBarIdx: 2);
      expect(segs.length, 6);
      expect(segs.every((e) => e.startBarIdx == 2 && e.endBarIdx == 2), isTrue);
      // 步进到 12/3：仍只画 12/2 一槽，不延伸到 12/3（无数据不画）
      final segs3 = baiduLevelSegments(rows: rows, barDates: bars, stepBarIdx: 3);
      expect(segs3.every((e) => e.startBarIdx == 2 && e.endBarIdx == 2), isTrue);
    });

    test('任意步进下所有线段右端不超出当步（无未来延伸）', () {
      final rows = parseBaiduLevelsCsv(_csv);
      final bars = _bars(120);
      for (var step = 0; step < 120; step++) {
        final segs =
            baiduLevelSegments(rows: rows, barDates: bars, stepBarIdx: step);
        expect(segs.every((e) => e.endBarIdx <= step), isTrue,
            reason: 'step=$step');
        expect(
            segs.every((e) =>
                !bars[e.startBarIdx].isBefore(
                    rows.firstWhere((r) =>
                        r.valueOf(e.field) == e.price &&
                        !r.effectiveDate.isAfter(bars[e.startBarIdx]))
                        .effectiveDate)),
            isTrue,
            reason: 'step=$step start before effective');
      }
    });

    test('顶部图例：组名「百度」，只列已勾选项，颜色+线型+当步有数据才显数值', () {
      final rows = parseBaiduLevelsCsv(_csv);
      final bars = _bars(120);
      final dec16 = bars.indexOf(DateTime(2026, 12, 16));
      final values = baiduLevelValuesAtBar(rows, bars, dec16);
      expect(values.length, 6);
      expect(values[BaiduLevelField.shortResistance], 1.27);
      // 当步无数据（10月空档/生效日前）只显名称：数值为空
      expect(baiduLevelValuesAtBar(rows, bars, 40), isEmpty);
      expect(baiduLevelValuesAtBar(rows, bars, 2), isEmpty);
      // 六项全勾：一组六行
      final groups = buildIndicatorLegends(
        mains: baiduMainIndicators.toSet(),
        subs: const {},
        mathConfig: const MathIndicatorConfig(),
        baiduValues: values,
      );
      expect(groups.length, 1);
      expect(groups.single.title, '百度');
      expect(groups.single.lines.length, 6);
      final labels = groups.single.lines.map((l) => l.label).toList();
      expect(labels, contains('短期压力 1.27'));
      expect(labels, contains('多头止损 1.24'));
      // 线型：短期实线、长期实心点线、止损空心点线
      final byLabel = {for (final l in groups.single.lines) l.label: l};
      expect(byLabel['短期支撑 1.10']!.baiduPattern, BaiduLinePattern.hollowTriangle);
      expect(byLabel['长期压力 1.91']!.baiduPattern, BaiduLinePattern.hollowStar);
      expect(byLabel['空头止损 0.99']!.baiduPattern, BaiduLinePattern.hollowDot);
      // 颜色统一：支撑侧红、压力侧绿（短/长/止损同色）
      expect(byLabel['短期支撑 1.10']!.color, const Color(0xFFFF1744));
      expect(byLabel['长期支撑 1.10']!.color, const Color(0xFFFF1744));
      expect(byLabel['多头止损 1.24']!.color, const Color(0xFFFF1744));
      expect(byLabel['短期压力 1.27']!.color, const Color(0xFF00C853));
      expect(byLabel['长期压力 1.91']!.color, const Color(0xFF00C853));
      expect(byLabel['空头止损 0.99']!.color, const Color(0xFF00C853));
      // 只勾两项：图例只列那两项（顺序按字段序）
      final partial = buildIndicatorLegends(
        mains: {
          const MainChartIndicator.baiduShortResistance(0),
          const MainChartIndicator.baiduLongSupport(0),
        },
        subs: const {},
        mathConfig: const MathIndicatorConfig(),
        baiduValues: values,
      );
      expect(partial.length, 1);
      expect(partial.single.title, '百度');
      expect(partial.single.lines.map((l) => l.label).toList(),
          ['短期压力 1.27', '长期支撑 1.10']);
    });

    test('六项统一成两色：支撑侧红、压力侧绿；形状仍分短/长/止损', () {
      expect(BaiduLevelStyle.patternOf(BaiduLevelField.shortSupport),
          BaiduLinePattern.hollowTriangle);
      expect(BaiduLevelStyle.patternOf(BaiduLevelField.shortResistance),
          BaiduLinePattern.hollowTriangle);
      expect(BaiduLevelStyle.patternOf(BaiduLevelField.longSupport),
          BaiduLinePattern.hollowStar);
      expect(BaiduLevelStyle.patternOf(BaiduLevelField.longResistance),
          BaiduLinePattern.hollowStar);
      expect(BaiduLevelStyle.patternOf(BaiduLevelField.stopLossBull),
          BaiduLinePattern.hollowDot);
      expect(BaiduLevelStyle.patternOf(BaiduLevelField.stopLossBear),
          BaiduLinePattern.hollowDot);
      final colors = {
        for (final f in BaiduLevelField.values) BaiduLevelStyle.colorOf(f)
      };
      expect(colors.length, 2);
      const red = Color(0xFFFF1744);
      const green = Color(0xFF00C853);
      expect(BaiduLevelStyle.colorOf(BaiduLevelField.shortSupport), red);
      expect(BaiduLevelStyle.colorOf(BaiduLevelField.longSupport), red);
      expect(BaiduLevelStyle.colorOf(BaiduLevelField.stopLossBull), red);
      expect(BaiduLevelStyle.colorOf(BaiduLevelField.shortResistance), green);
      expect(BaiduLevelStyle.colorOf(BaiduLevelField.longResistance), green);
      expect(BaiduLevelStyle.colorOf(BaiduLevelField.stopLossBear), green);
    });

    test('同价重合错位：短/长支撑同为1.10时三角与五角星分列不遮挡', () {
      final rows = parseBaiduLevelsCsv(_csv);
      final bars = _bars(120);
      final dec16 = bars.indexOf(DateTime(2026, 12, 16));
      final segs = baiduLevelSegments(rows: rows, barDates: bars, stepBarIdx: dec16)
          .where((e) => e.startBarIdx == dec16)
          .toList();
      final layout = baiduMarkerLayout(segs, 11);
      final at110 = layout.where((m) => m.segment.price == 1.10).toList();
      expect(at110.length, 2); // 短期支撑三角 + 长期支撑五角星
      expect(at110.map((m) => m.segment.field).toSet(), {
        BaiduLevelField.shortSupport,
        BaiduLevelField.longSupport,
      });
      // 水平分列：中心位置不同且都在槽内
      final fracs = at110.map((m) => m.centerFraction).toList()..sort();
      expect(fracs[0], lessThan(fracs[1]));
      expect(fracs.every((f) => f > 0 && f < 1), isTrue);
      // 中心距足够：相邻轮廓不糊成一团
      final gapPx = (fracs[1] - fracs[0]) * 11;
      expect(gapPx,
          greaterThanOrEqualTo((at110[0].radius + at110[1].radius) * 0.8));
      // 单独价位居中
      final solo = layout
          .firstWhere((m) => m.segment.field == BaiduLevelField.shortResistance);
      expect(solo.centerFraction, 0.5);
    });

    test('子窗口同步：六项开关同步，开启时各层级窗都画，关闭时都不画', () {
      const baidu = MainChartIndicator.baiduShortSupport(0);
      final catalog = buildMainIndicatorCatalog(3);
      final selected = <MainChartIndicator>{
        MainChartIndicator.kn(0),
        MainChartIndicator.kn(1),
        MainChartIndicator.kn(2),
        ...baiduMainIndicators,
      };
      for (final lv in [0, 1, 2]) {
        final drawn = drawnMainIndicatorsForLevel(
          level: lv,
          selected: selected,
          muted: const {},
          catalog: catalog,
        );
        for (final b in baiduMainIndicators) {
          expect(drawn, contains(b), reason: 'level=$lv 应画 $b');
        }
      }
      // 关掉一项：各窗都不画该项、其余五项仍画
      final off = selected.difference({baidu});
      for (final lv in [0, 1, 2]) {
        final drawn = drawnMainIndicatorsForLevel(
          level: lv,
          selected: off,
          muted: const {},
          catalog: catalog,
        );
        expect(drawn, isNot(contains(baidu)), reason: 'level=$lv 不应画');
        expect(drawn, contains(const MainChartIndicator.baiduShortResistance(0)));
      }
      // 分窗默认集含百度六项开关
      final def = defaultLevelWindowMainIndicators([0, 1, 2]);
      for (final b in baiduMainIndicators) {
        expect(def, contains(b));
      }
    });
  });

  group('指标注册', () {
    test('百度母类六项在 catalog 内且默认全开，标签与分类名', () {
      final catalog = buildMainIndicatorCatalog(1);
      final def = defaultMainIndicatorsK0();
      for (final b in baiduMainIndicators) {
        expect(catalog, contains(b));
        expect(def, contains(b));
        expect(b.kind.categoryLabel, '百度');
        expect(b.kind.isBaiduLevel, isTrue);
      }
      expect(baiduMainIndicators.map((e) => e.label).toList(),
          ['短期支撑', '短期压力', '长期支撑', '长期压力', '多头止损', '空头止损']);
      expect(baiduMainIndicators.map((e) => e.kind.baiduField).toSet(),
          BaiduLevelField.values.toSet());
      // 与延伸/均线/筹码峰同级（同一 category 层）
      expect(catalog.any((e) => e.kind.categoryLabel == '延伸'), isTrue);
      expect(catalog.any((e) => e.kind.categoryLabel == '均线'), isTrue);
      expect(catalog.any((e) => e.kind.categoryLabel == '筹码峰'), isTrue);
    });
  });
}
