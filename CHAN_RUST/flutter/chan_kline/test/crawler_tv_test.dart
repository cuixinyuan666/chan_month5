import 'package:chan_kline/data/crawler_baidu.dart';
import 'package:chan_kline/data/crawler_eastmoney.dart';
import 'package:chan_kline/data/crawler_tv.dart';
import 'package:chan_kline/models/bar_feature_lookup.dart';
import 'package:chan_kline/models/chart_indicator.dart';
import 'package:chan_kline/models/math_indicator_config.dart';
import 'package:chan_kline/widgets/indicator_legend.dart';
import 'package:flutter_test/flutter_test.dart';

// 002269 试点三行（pachong q_tv_rating，effective=snapshot+1）
const _csv = '''
effective_date,snapshot_date,recommend,ma,osc,rec_15m,rec_1h,rec_4h,rec_1w,rec_1m
2026-12-16,2026-12-15,-0.4666666666666667,-0.9333333333333333,0.0,-0.4454545454545455,-0.603030303030303,-0.4666666666666667,-0.49090909090909096,-0.5121212121212121
2026-12-17,2026-12-16,-0.4666666666666667,-0.9333333333333333,0.0,-0.4666666666666667,-0.49090909090909096,-0.4666666666666667,-0.49090909090909096,-0.5121212121212121
2026-12-18,2026-12-17,-0.603030303030303,-0.9333333333333333,-0.2727272727272727,-0.4666666666666667,-0.5575757575757576,-0.603030303030303,-0.603030303030303,-0.5575757575757576
''';

List<DateTime> _bars(int fromDay, int toDay) => [
      for (var d = fromDay; d <= toDay; d++) DateTime(2026, 12, d),
    ];

void main() {
  group('TV评级解析与防未来', () {
    test('解析三行，字段齐全', () {
      final rows = parseTvRatingCsv(_csv);
      expect(rows.length, 3);
      expect(rows.first.snapshotDate, DateTime(2026, 12, 15));
      expect(rows.first.effectiveDate, DateTime(2026, 12, 16));
      expect(rows.last.valueOf(TvField.recommend), closeTo(-0.603, 0.001));
      expect(rows.last.valueOf(TvField.osc), closeTo(-0.273, 0.001));
    });

    test('12-15 快照 12-16 根才出现，12-15 根不画不读', () {
      final rows = parseTvRatingCsv(_csv);
      final bars = _bars(14, 18); // 14,15,16,17,18
      final seq = tvSeriesAtBars(
        rows: rows,
        barDates: bars,
        stepBarIdx: 4,
        field: TvField.recommend,
      );
      expect(seq[0], isNull);
      expect(seq[1], isNull, reason: 'snapshot 当日（12-15）不得出现');
      expect(seq[2], closeTo(-0.467, 0.001));
      expect(seq[3], closeTo(-0.467, 0.001));
      expect(seq[4], closeTo(-0.603, 0.001));
      // 读数：12-15 根无已生效，12-16 根读第一行
      expect(tvValueTextsAtBar(rows, bars, 1), isEmpty);
      expect(tvValueTextsAtBar(rows, bars, 2)[TvField.recommend],
          '-0.47 卖出');
      expect(tvValueTextsAtBar(rows, bars, 4)[TvField.recommend],
          '-0.60 强卖');
    });

    test('步进截断：步进停在 12-16，后续快照不出现', () {
      final rows = parseTvRatingCsv(_csv);
      final bars = _bars(14, 18);
      final seq = tvSeriesAtBars(
        rows: rows,
        barDates: bars,
        stepBarIdx: 2,
        field: TvField.recommend,
      );
      expect(seq[2], isNotNull);
      expect(seq[3], isNull);
      expect(seq[4], isNull);
    });

    test('孤立点不连线：无快照的根为 null，相邻快照之间不填充', () {
      final rows = parseTvRatingCsv('''
effective_date,snapshot_date,recommend,ma,osc,rec_15m,rec_1h,rec_4h,rec_1w,rec_1m
2026-12-16,2026-12-15,-0.47,-0.93,0,,,,,
2026-12-18,2026-12-17,-0.60,-0.93,-0.27,,,,,
''');
      final bars = _bars(15, 19);
      final seq = tvSeriesAtBars(
        rows: rows,
        barDates: bars,
        stepBarIdx: 4,
        field: TvField.recommend,
      );
      // 只有对齐根有值，其余全 null（绘制只画点+槽宽短段，无连线数据）
      expect(seq.where((v) => v != null).length, 2);
      expect(seq[0], isNull);
      expect(seq[2], isNull, reason: '两快照之间的根不得被连线填充');
      expect(seq[4], isNull);
      // 空字段不入读数
      final texts = tvValueTextsAtBar(rows, bars, 3);
      expect(texts.containsKey(TvField.rec15m), isFalse);
    });

    test('首根口径：effective 在区间首根之前对齐首根', () {
      final rows = parseTvRatingCsv(_csv);
      final bars = _bars(17, 18);
      final seq = tvSeriesAtBars(
        rows: rows,
        barDates: bars,
        stepBarIdx: 1,
        field: TvField.recommend,
      );
      // 12-16/12-17 两行同槽对齐首根，后行覆盖
      expect(seq[0], closeTo(-0.467, 0.001));
      expect(seq[1], closeTo(-0.603, 0.001));
    });
  });

  group('等级映射（TradingView 口径）', () {
    test('五档与边界归属', () {
      expect(tvGradeOf(0.69), TvGrade.strongBuy);
      expect(tvGradeOf(0.51), TvGrade.strongBuy);
      expect(tvGradeOf(0.5), TvGrade.buy);
      expect(tvGradeOf(0.11), TvGrade.buy);
      expect(tvGradeOf(0.1), TvGrade.neutral);
      expect(tvGradeOf(0.0), TvGrade.neutral);
      expect(tvGradeOf(-0.1), TvGrade.neutral);
      expect(tvGradeOf(-0.11), TvGrade.sell);
      expect(tvGradeOf(-0.5), TvGrade.sell);
      expect(tvGradeOf(-0.51), TvGrade.strongSell);
      expect(tvGradeOf(-0.93), TvGrade.strongSell);
    });

    test('读数文本评分+等级', () {
      expect(tvValueText(-0.603), '-0.60 强卖');
      expect(tvValueText(0.0), '0.00 中性');
      expect(tvValueText(0.62), '0.62 强买');
    });
  });

  group('目录与开关模型', () {
    test('母类 TV评级八项：直属三项+多周期五项，默认全关，只挂 K0', () {
      final cat = buildSubIndicatorCatalog(3);
      final tv = cat.where((e) => e.kind.isTvSub).toList();
      expect(tv.length, 8);
      expect(tv.every((e) => e.kn == 0), isTrue);
      expect(tv.every((e) => e.kind.categoryLabel == 'TV评级'), isTrue);
      expect(tv.every((e) => e.kind.categoryOrder == 42), isTrue);
      expect(
          tv.where((e) => e.kind.subCategoryLabel == null).length, 3);
      expect(
          tv.where((e) => e.kind.subCategoryLabel == '多周期').length, 5);
      expect(tv.every((e) => !isDefaultDrawnSub(e)), isTrue);
      expect(defaultSubIndicatorsK0().any((e) => e.kind.isTvSub), isFalse);
      // label 全目录唯一（Agent API 反查）
      final labels = cat.map((e) => e.label).toList();
      for (final e in tv) {
        expect(labels.where((l) => l == e.label).length, 1,
            reason: '${e.label} 应唯一');
      }
      // 层全选 K0 含 TV 八项
      final level0 = subIndicatorsForLevel(0, cat);
      expect(level0.where((e) => e.kind.isTvSub).length, 8);
    });

    test('分窗绘制集：本地集隔离，全局集 TV 项不串窗', () {
      const rec = SubChartIndicator.tvRecommend(0);
      const ma = SubChartIndicator.tvMa(0);
      // 全局集开了 rec，分窗本地集为空 → 本窗不画
      expect(
        drawnSubIndicatorsForLevel(
          level: 1,
          selected: {rec},
          muted: const {},
        ),
        isNot(contains(rec)),
      );
      // 本窗本地开 ma → 只画 ma
      final drawn = drawnSubIndicatorsForLevel(
        level: 1,
        selected: {rec},
        muted: const {},
        localTvOn: {ma},
      );
      expect(drawn, contains(ma));
      expect(drawn, isNot(contains(rec)));
    });

    test('字段色唯一且与百度/东财跨源不撞', () {
      final tvColors = {for (final f in TvField.values) TvStyle.colorOf(f)};
      expect(tvColors.length, TvField.values.length);
      final baiduColors = {
        for (final f in BaiduField.values)
          if (!f.isTarget) BaiduStyle.colorOf(f),
      };
      final emColors = {
        for (final f in EastmoneyField.values) EastmoneyStyle.colorOf(f),
      };
      expect(tvColors.intersection(baiduColors), isEmpty);
      expect(tvColors.intersection(emColors), isEmpty);
    });
  });

  group('图例与十字', () {
    test('图例 TV评级组只图形+名称，caption 并集', () {
      final groups = buildIndicatorLegends(
        mains: const {},
        subs: {
          const SubChartIndicator.tvRecommend(0),
          const SubChartIndicator.tvRec1w(0),
        },
        mathConfig: const MathIndicatorConfig(),
      );
      expect(groups.any((g) => g.title == 'TV评级'), isTrue);
      expect(groups.any((g) => g.title == 'TV评级·多周期'), isTrue);
      for (final g in groups) {
        for (final l in g.lines) {
          expect(l.label.contains(RegExp(r'-?\d\.\d')), isFalse,
              reason: '图例不带数值');
        }
      }
      final legendSubs = captionLegendSubs(
        splitActive: true,
        singleSubs: const {},
        splitSubs: const {},
        splitWindowTvSubOn: [
          {const SubChartIndicator.tvOsc(0)},
        ],
      );
      expect(legendSubs, contains(const SubChartIndicator.tvOsc(0)));
    });

    test('十字读数与开关解耦、防未来', () {
      final rows = parseTvRatingCsv(_csv);
      final bars = _bars(14, 18);
      expect(tvCrosshairTooltipRows(rows: rows, barDates: bars, barIdx: 1),
          isEmpty);
      final cross =
          tvCrosshairTooltipRows(rows: rows, barDates: bars, barIdx: 4);
      expect(cross.any((r) => r.label == 'TV评级'), isTrue);
      expect(cross.any((r) => r.label == 'TV多周期'), isTrue);
      final main = cross.firstWhere((r) => r.label == 'TV评级');
      expect(main.value, contains('综合'));
      expect(main.value, contains('均线'));
      expect(main.value, contains('振荡器'));
      expect(main.value, contains('强卖'));
      expect(main.value, contains('卖出'));
    });
  });
}
