import 'package:chan_kline/models/chart_indicator.dart';
import 'package:chan_kline/widgets/indicator_picker_overlay.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

/// 三级树形分组口径：层级 → 类别 → 指标。
void main() {
  test('主图 catalog 可按 displayLevel 与 category 分组', () {
    final cat = buildMainIndicatorCatalog(2);
    final levels = mainDisplayLevels(cat);
    expect(levels, [0, 1, 2]);

    final k0 = cat.where((e) => e.displayLevel == 0).toList();
    final cats = k0.map((e) => e.kind.categoryLabel).toSet();
    expect(cats, containsAll(['K线', '合并', '中枢', '连线', '延伸', '均线']));
    expect(k0.any((e) => e.kind == MainIndicatorKind.boll), isTrue);
  });

  test('副图 catalog 可按 displayLevel 与 category 分组', () {
    final cat = buildSubIndicatorCatalog(2);
    final levels = subDisplayLevels(cat);
    expect(levels, containsAll([0, 1]));

    final k0 = cat.where((e) => e.displayLevel == 0).toList();
    final cats = k0.map((e) => e.kind.categoryLabel).toSet();
    expect(cats, contains('成交量'));
    expect(cats, contains('分型确认'));
    expect(cats, contains('KnN类BS'));
    expect(cats, contains('背驰'));
    expect(k0.any((e) => e.kind == SubIndicatorKind.macd), isTrue);
  });

  test('K0 的 K线类别只有一项，应直接勾选而不展开子列表', () {
    final cat = buildMainIndicatorCatalog(2);
    final kLine = cat
        .where((e) => e.displayLevel == 0 && e.kind.categoryLabel == 'K线')
        .toList();
    expect(kLine, hasLength(1));
    expect(kLine.single.kind, MainIndicatorKind.kn);
    expect(pickerHasUniqueChild(kLine), isTrue);

    final extend = cat
        .where((e) => e.displayLevel == 0 && e.kind.categoryLabel == '延伸')
        .toList();
    expect(extend.length, greaterThan(1));
    expect(pickerHasUniqueChild(extend), isFalse);

    final vol = buildSubIndicatorCatalog(2)
        .where((e) => e.displayLevel == 0 && e.kind.categoryLabel == '成交量')
        .toList();
    expect(pickerHasUniqueChild(vol), isTrue);
    final knNbs = buildSubIndicatorCatalog(2)
        .where((e) => e.displayLevel == 0 && e.kind.categoryLabel == 'KnN类BS')
        .toList();
    expect(knNbs.length, greaterThan(2));
    expect(knNbs.any((e) => e.kind == SubIndicatorKind.buy1), isTrue);
    expect(knNbs.any((e) => e.kind == SubIndicatorKind.buy2), isTrue);
    expect(knNbs.any((e) => e.kind == SubIndicatorKind.buyN), isTrue);
    expect(pickerHasUniqueChild(knNbs), isFalse);
  });

  // 2026-12-17 用户明确（最新口径）：左侧箭头展开主图/副图指标后，
// 直接展示 Kn 层级及其下延伸、均线、筹码峰、百度等母类标题行，
// 无需额外点击 Kn；母类内部默认全部不展开，点母类左侧箭头才展开其下指标项。
  Widget wrapPicker(Widget child) => MaterialApp(
        home: Scaffold(body: Stack(children: [child])),
      );

  testWidgets('展开即直出 K0 与各母类标题行；母类默认不展开，点母类才展开指标项', (tester) async {
    final cat = buildMainIndicatorCatalog(1)
        .where((e) => e.displayLevel == 0)
        .toList();
    await tester.pumpWidget(wrapPicker(IndicatorPickerOverlay<MainChartIndicator>(
      title: '主图指标',
      catalog: cat,
      selected: const {},
      onToggle: (_) {},
      labelOf: (e) => e.label,
      displayLevelOf: (e) => e.displayLevel,
      categoryLabelOf: (e) => e.kind.categoryLabel,
      categoryOrderOf: (e) => e.kind.categoryOrder,
      itemOrderOf: (e) => e.kindOrderInLevel,
      onClose: () {},
    )));
    // 无需点击 K0：K0 已展开，直接出延伸/均线/筹码峰/百度等母类标题行
    // （K0 区块标题与 K0 本身那一行都叫 K0，共两处）
    expect(find.text('K0'), findsNWidgets(2));
    expect(find.text('延伸'), findsOneWidget);
    expect(find.text('均线'), findsOneWidget);
    expect(find.text('筹码峰'), findsOneWidget);
    expect(find.text('百度'), findsOneWidget);
    // 母类内部默认不展开：各母类下指标项不可见
    for (final label in ['短期支撑', '短期压力', '长期支撑', '长期压力', '多头止损', '空头止损']) {
      expect(find.text(label), findsNothing, reason: label);
    }
    expect(find.text('K0三极平行线'), findsNothing);
    // 点母类「百度」才展开其六项
    await tester.ensureVisible(find.text('百度'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('百度'));
    await tester.pumpAndSettle();
    for (final label in ['短期支撑', '短期压力', '长期支撑', '长期压力', '多头止损', '空头止损']) {
      expect(find.text(label), findsOneWidget, reason: label);
    }
    expect(find.text('K0三极平行线'), findsNothing);
    // 再点母类收起
    await tester.ensureVisible(find.text('百度'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('百度'));
    await tester.pumpAndSettle();
    expect(find.text('短期支撑'), findsNothing);
    // 其它母类各自独立展开：点延伸只展开延伸项
    await tester.ensureVisible(find.text('延伸'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('延伸'));
    await tester.pumpAndSettle();
    expect(find.text('K0三极平行线'), findsOneWidget);
    expect(find.text('短期支撑'), findsNothing);
    // 点 K0 标题可收起整层，再点恢复
    await tester.ensureVisible(find.text('K0').first);
    await tester.pumpAndSettle();
    await tester.tap(find.text('K0').first);
    await tester.pumpAndSettle();
    expect(find.text('延伸'), findsNothing);
    // 收起后只剩区块标题一处 K0；点标题重新展开
    expect(find.text('K0'), findsOneWidget);
    await tester.tap(find.text('K0').first);
    await tester.pumpAndSettle();
    expect(find.text('延伸'), findsOneWidget);
  });

  testWidgets('分窗：展开即直出 K1 与百度母类，不额外冒出 K0 区块，母类默认折叠', (tester) async {
    const lv = 1;
    final cat = buildMainIndicatorCatalog(3)
        .where((e) => e.displayLevel == lv || e.kind.isBaiduLevel)
        .toList();
    await tester.pumpWidget(wrapPicker(IndicatorPickerOverlay<MainChartIndicator>(
      title: '主图指标（K1）',
      catalog: cat,
      selected: const {},
      onToggle: (_) {},
      labelOf: (e) => e.label,
      displayLevelOf: (e) => e.displayLevel,
      categoryLabelOf: (e) => e.kind.categoryLabel,
      categoryOrderOf: (e) => e.kind.categoryOrder,
      itemOrderOf: (e) => e.kindOrderInLevel,
      sharedLevelItem: (e) => e.kind.isBaiduLevel,
      onClose: () {},
    )));
    expect(find.text('K1'), findsNWidgets(2));
    expect(find.text('K0'), findsNothing);
    // 无需点击 K1：直接展示百度母类标题行，但母类内部默认收起
    expect(find.text('百度'), findsOneWidget);
    expect(find.text('短期支撑'), findsNothing);
    await tester.tap(find.text('百度'));
    await tester.pump();
    for (final label in ['短期支撑', '短期压力', '长期支撑', '长期压力', '多头止损', '空头止损']) {
      expect(find.text(label), findsOneWidget, reason: label);
    }
  });

  test('KnN类BS 内排序：一类→二类→三类', () {
    final cat = buildSubIndicatorCatalog(1);
    final knN = cat
        .where((e) => e.displayLevel == 0 && e.kind.categoryLabel == 'KnN类BS')
        .toList()
      ..sort((a, b) => subIndicatorPickerOrder(a).compareTo(subIndicatorPickerOrder(b)));
    expect(knN.first.kind, SubIndicatorKind.buy1);
    expect(knN[1].kind, SubIndicatorKind.buy2);
    expect(knN[2].kind, SubIndicatorKind.buyN);
    expect(knN[2].bsClass, 3);
  });
}
