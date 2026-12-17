import 'package:chan_kline/data/crawler_levels.dart';
import 'package:chan_kline/models/bar_feature_lookup.dart';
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

    test('顶部图例：组名「百度」，只列已勾选项，只保留图形+名称；数值改在指标栏读数', () {
      final rows = parseBaiduLevelsCsv(_csv);
      final bars = _bars(120);
      final dec16 = bars.indexOf(DateTime(2026, 12, 16));
      final values = baiduLevelValuesAtBar(rows, bars, dec16);
      expect(values.length, 6);
      expect(values[BaiduLevelField.shortResistance], 1.27);
      // 2026-12-17 修正：不再只在快照对齐那一根才给值——
      // 生效日之后任意一步都显示最近一组已生效快照的数值（防未来：生效日前仍为空）。
      final afterDec16 = baiduLevelValuesAtBar(rows, bars, dec16 + 5);
      expect(afterDec16.length, 6);
      expect(afterDec16[BaiduLevelField.shortResistance], 1.27);
      final texts = baiduLevelValueTextsAtBar(rows, bars, dec16 + 5);
      expect(texts[BaiduLevelField.shortSupport], '1.10');
      expect(texts[BaiduLevelField.shortResistance], '1.27');
      expect(texts[BaiduLevelField.stopLossBear], '0.99');
      // 9月快照只有四个支撑/压力字段（无止损）
      final sepGap = baiduLevelValuesAtBar(rows, bars, 40);
      expect(sepGap.length, 4);
      expect(sepGap[BaiduLevelField.shortSupport], 1.40);
      expect(sepGap.containsKey(BaiduLevelField.stopLossBull), isFalse);
      // 生效日前一步：空（不偷看未来）
      expect(baiduLevelValuesAtBar(rows, bars, 2), isEmpty);
      // 六项全勾：一组六行，图例标签只有名称（数值不在图例）
      final groups = buildIndicatorLegends(
        mains: baiduMainIndicators.toSet(),
        subs: const {},
        mathConfig: const MathIndicatorConfig(),
      );
      expect(groups.length, 1);
      expect(groups.single.title, '百度');
      expect(groups.single.lines.length, 6);
      final labels = groups.single.lines.map((l) => l.label).toList();
      expect(labels, ['短期支撑', '短期压力', '长期支撑', '长期压力', '多头止损', '空头止损']);
      expect(labels.any((l) => RegExp(r'\d').hasMatch(l)), isFalse,
          reason: '数值不应放进顶栏图例');
      // 线型：短期空心三角、长期空心菱形、止损空心点；朝向：支撑朝上/压力朝下（顶点对齐价位）
      final byLabel = {for (final l in groups.single.lines) l.label: l};
      expect(byLabel['短期支撑']!.baiduPattern, BaiduLinePattern.hollowTriangle);
      expect(byLabel['短期支撑']!.baiduPointsUp, isTrue);
      expect(byLabel['短期压力']!.baiduPattern, BaiduLinePattern.hollowTriangle);
      expect(byLabel['短期压力']!.baiduPointsUp, isFalse);
      expect(byLabel['长期压力']!.baiduPattern, BaiduLinePattern.hollowDiamond);
      expect(byLabel['长期压力']!.baiduPointsUp, isFalse);
      expect(byLabel['空头止损']!.baiduPattern, BaiduLinePattern.hollowDot);
      // 颜色统一：支撑侧红、压力侧绿（短/长/止损同色）
      expect(byLabel['短期支撑']!.color, const Color(0xFFFF1744));
      expect(byLabel['长期支撑']!.color, const Color(0xFFFF1744));
      expect(byLabel['多头止损']!.color, const Color(0xFFFF1744));
      expect(byLabel['短期压力']!.color, const Color(0xFF00C853));
      expect(byLabel['长期压力']!.color, const Color(0xFF00C853));
      expect(byLabel['空头止损']!.color, const Color(0xFF00C853));
      // 只勾两项：图例只列那两项（顺序按字段序）
      final partial = buildIndicatorLegends(
        mains: {
          const MainChartIndicator.baiduShortResistance(0),
          const MainChartIndicator.baiduLongSupport(0),
        },
        subs: const {},
        mathConfig: const MathIndicatorConfig(),
      );
      expect(partial.length, 1);
      expect(partial.single.title, '百度');
      expect(partial.single.lines.map((l) => l.label).toList(),
          ['短期压力', '长期支撑']);
    });

    test('分窗顶栏图例：任一层窗本地开启百度项，图例仍保留「百度」组（只图形+名称、无数字）', () {
      final mains = captionLegendMains(
        splitActive: true,
        singleMains: const <MainChartIndicator>{},
        splitMains: <MainChartIndicator>{
          MainChartIndicator.kn(0),
          MainChartIndicator.kn(1),
        },
        splitWindowBaiduOn: <Set<MainChartIndicator>>[
          {const MainChartIndicator.baiduShortSupport(0)},
          {const MainChartIndicator.baiduLongResistance(0)},
        ],
      );
      final groups = buildIndicatorLegends(
        mains: mains,
        subs: const {},
        mathConfig: const MathIndicatorConfig(),
      );
      expect(groups.length, 1);
      expect(groups.single.title, '百度');
      expect(groups.single.lines.map((l) => l.label).toList(),
          ['短期支撑', '长期压力']);
      expect(
          groups.single.lines.any((l) => RegExp(r'\d').hasMatch(l.label)),
          isFalse,
          reason: '顶栏图例只保留图形+名称，数值不在图例');
    });

    test('十字信息含百度六项读数，取值与指标栏同源（最近已生效快照，生效日前无行）', () {
      final rows = parseBaiduLevelsCsv(_csv);
      final bars = _bars(120);
      final dec16 = bars.indexOf(DateTime(2026, 12, 16));
      final atDec16 = baiduCrosshairTooltipRows(
          rows: rows, barDates: bars, barIdx: dec16);
      expect(atDec16.length, 6);
      final flat = atDec16.map((e) => e.flat).toList();
      expect(flat, contains('百度短期支撑:【1.10】'));
      expect(flat, contains('百度短期压力:【1.27】'));
      expect(flat, contains('百度长期支撑:【1.10】'));
      expect(flat, contains('百度长期压力:【1.91】'));
      expect(flat, contains('百度多头止损:【1.24】'));
      expect(flat, contains('百度空头止损:【0.99】'));
      // 同源：十字读数文本 = 指标栏读数文本
      final chipTexts = baiduLevelValueTextsAtBar(rows, bars, dec16);
      expect(atDec16.every((r) {
        final label = r.label.substring(2);
        final field = BaiduLevelField.values.firstWhere((f) => f.label == label);
        return r.value == '【${chipTexts[field]}】';
      }), isTrue);
      // 生效日前无行（不偷看未来）
      expect(
          baiduCrosshairTooltipRows(rows: rows, barDates: bars, barIdx: 2),
          isEmpty);
    });

    test('六项统一成两色：支撑侧红、压力侧绿；形状分短三角/长菱形/止损点', () {
      expect(BaiduLevelStyle.patternOf(BaiduLevelField.shortSupport),
          BaiduLinePattern.hollowTriangle);
      expect(BaiduLevelStyle.patternOf(BaiduLevelField.shortResistance),
          BaiduLinePattern.hollowTriangle);
      expect(BaiduLevelStyle.patternOf(BaiduLevelField.longSupport),
          BaiduLinePattern.hollowDiamond);
      expect(BaiduLevelStyle.patternOf(BaiduLevelField.longResistance),
          BaiduLinePattern.hollowDiamond);
      expect(BaiduLevelStyle.patternOf(BaiduLevelField.stopLossBull),
          BaiduLinePattern.hollowDot);
      expect(BaiduLevelStyle.patternOf(BaiduLevelField.stopLossBear),
          BaiduLinePattern.hollowDot);
      // 方向：支撑朝上、压力朝下
      expect(BaiduLevelStyle.pointsUp(BaiduLevelField.shortSupport), isTrue);
      expect(BaiduLevelStyle.pointsUp(BaiduLevelField.longSupport), isTrue);
      expect(BaiduLevelStyle.pointsUp(BaiduLevelField.shortResistance), isFalse);
      expect(BaiduLevelStyle.pointsUp(BaiduLevelField.longResistance), isFalse);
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

    test('同价重合错位：短/长支撑同为1.10时三角与菱形分列不遮挡', () {
      final rows = parseBaiduLevelsCsv(_csv);
      final bars = _bars(120);
      final dec16 = bars.indexOf(DateTime(2026, 12, 16));
      final segs = baiduLevelSegments(rows: rows, barDates: bars, stepBarIdx: dec16)
          .where((e) => e.startBarIdx == dec16)
          .toList();
      final layout = baiduMarkerLayout(segs, 11);
      final at110 = layout.where((m) => m.segment.price == 1.10).toList();
      expect(at110.length, 2); // 短期支撑三角 + 长期支撑菱形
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

    test('分窗：各层级百度开关互相独立（本地静音只影响本窗），绘制默认含六项', () {
      final catalog = buildMainIndicatorCatalog(3);
      final selected = <MainChartIndicator>{
        MainChartIndicator.kn(0),
        MainChartIndicator.kn(1),
        MainChartIndicator.kn(2),
        ...baiduMainIndicators,
      };
      Set<MainChartIndicator> drawn(int lv, Set<MainChartIndicator> muted) =>
          drawnMainIndicatorsForLevel(
            level: lv,
            selected: selected,
            muted: muted,
            catalog: catalog,
          );
      for (final lv in [0, 1, 2]) {
        for (final b in baiduMainIndicators) {
          expect(drawn(lv, const {}), contains(b), reason: 'level=$lv 应画 $b');
        }
      }
      // 只在 K1 窗本地关掉短期支撑：K1 不画；K0/K2 照画，其余五项照画
      const off = MainChartIndicator.baiduShortSupport(0);
      expect(drawn(1, {off}), isNot(contains(off)));
      expect(drawn(1, {off}), contains(const MainChartIndicator.baiduShortResistance(0)));
      expect(drawn(0, const {}), contains(off));
      expect(drawn(2, const {}), contains(off));
      // 只勾两项：图例只列那两项（顺序按字段序）
      final partial = buildIndicatorLegends(
        mains: {
          const MainChartIndicator.baiduShortResistance(0),
          const MainChartIndicator.baiduLongSupport(0),
        },
        subs: const {},
        mathConfig: const MathIndicatorConfig(),
      );
      expect(partial.single.lines.map((l) => l.label).toList(),
          ['短期压力', '长期支撑']);
    });

    test('标记顶点对齐价位：支撑三角/菱形上顶点贴价、压力下顶点贴价，空心点圆心贴价', () {
      const r = 4.6;
      for (final f in BaiduLevelField.values) {
        final b = baiduMarkerPath(f, 50, 100, r).getBounds();
        switch (BaiduLevelStyle.patternOf(f)) {
          case BaiduLinePattern.hollowTriangle:
          case BaiduLinePattern.hollowDiamond:
            if (BaiduLevelStyle.pointsUp(f)) {
              expect(b.top, closeTo(100, 1e-6), reason: '$f 上顶点应贴价位');
              expect(b.bottom, greaterThan(100), reason: '$f 图形应在价位下方');
            } else {
              expect(b.bottom, closeTo(100, 1e-6), reason: '$f 下顶点应贴价位');
              expect(b.top, lessThan(100), reason: '$f 图形应在价位上方');
            }
          case BaiduLinePattern.hollowDot:
            expect(b.center.dy, closeTo(100, 1e-6), reason: '空心点圆心贴价位');
        }
      }
      // 菱形 = 正方形旋转 45°：左右顶点间距 = 上下顶点间距
      final d = baiduMarkerPath(BaiduLevelField.longSupport, 0, 0, r).getBounds();
      expect(d.width, closeTo(r * 2, 1e-6));
      expect(d.height, closeTo(r * 2, 1e-6));
    });
  });

  group('指标注册', () {
    test('百度母类六项在 catalog 内且默认全关，标签与分类名', () {
      final catalog = buildMainIndicatorCatalog(1);
      final def = defaultMainIndicatorsK0();
      final defSplit = defaultLevelWindowMainIndicators([0, 1, 2]);
      for (final b in baiduMainIndicators) {
        expect(catalog, contains(b));
        // 2026-12-17 用户明确：百度分类下所有指标默认关闭。
        expect(def, isNot(contains(b)));
        expect(defSplit, isNot(contains(b)));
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
