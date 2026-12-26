import 'package:chan_kline/models/bar_feature_lookup.dart';
import 'package:chan_kline/widgets/crosshair_tooltip_panel.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

final _rows = <CrosshairTooltipRow>[
  CrosshairTooltipRow.kv('日期时间', '2024/07/19 周一'),
  const CrosshairTooltipRow.separator(),
  CrosshairTooltipRow.kv('K0 idx', '【3】'),
  CrosshairTooltipRow.kv('K0价', 'O【11.89】/H【11.90】'),
  const CrosshairTooltipRow.starSeparator(),
  CrosshairTooltipRow.kv('百度目标价', '【12.50】'),
  CrosshairTooltipRow.kv('百度评分', '【80】'),
  const CrosshairTooltipRow.starSeparator(),
  CrosshairTooltipRow.kv('两融余额', '【—】'),
];

Widget _panel(Axis axis, {List<CrosshairTooltipRow>? rows}) => MaterialApp(
      home: Scaffold(
        body: SizedBox(
          width: 380,
          height: 190,
          child: CrosshairTooltipPanel(
            rows: rows ?? _rows,
            scrollController: ScrollController(),
            maxWidth: 380,
            maxHeight: 190,
            axis: axis,
          ),
        ),
      ),
    );

void main() {
  testWidgets('安卓横向：每列是双列表格、数值去括号、列头自动分类', (tester) async {
    await tester.pumpWidget(_panel(Axis.horizontal));
    await tester.pump();

    // 4 个分类 => 4 张表格列卡，列头按内容自动推断。
    expect(find.byKey(const Key('tooltip-table-col-0')), findsOneWidget);
    expect(find.byKey(const Key('tooltip-table-col-3')), findsOneWidget);
    expect(find.byKey(const Key('tooltip-table-col-4')), findsNothing);
    expect(find.text('日期'), findsOneWidget);
    expect(find.text('索引'), findsOneWidget);
    expect(find.text('百度'), findsOneWidget);
    expect(find.text('两融'), findsOneWidget);
    // 层级降为副标签，不再用「K0 层」当列头。
    expect(find.text('K0 层'), findsNothing);
    expect(find.text('K0 · 2 项'), findsOneWidget);

    // 数值去掉【】：单个数字独立成 Text，复合串也已去框。
    expect(find.text('3'), findsOneWidget);
    // 复合读数：字母前缀（O/H）独立成列，数值（11.89/11.90）独立成 Text。
    expect(find.text('O'), findsOneWidget);
    expect(find.text('H'), findsOneWidget);
    expect(find.text('11.89'), findsOneWidget);
    expect(find.text('11.90'), findsOneWidget);
    expect(find.text('O11.89/H11.90'), findsNothing);
    expect(find.textContaining('【'), findsNothing, reason: '横向表格不应残留数字外框');
    // 占位行保持淡灰横线。
    expect(find.text('—'), findsOneWidget);

    // 名称与数值分列渲染：标签不再带冒号连排。
    expect(find.text('K0 idx'), findsOneWidget);
    expect(find.textContaining('K0 idx:'), findsNothing);

    // 毛玻璃 HUD 外壳 + 渐变描边画家。
    expect(find.byType(BackdropFilter), findsOneWidget);

    // 结构不变：1 个外层横向滚动 + 每列 1 个纵向滚动。
    expect(
      find.byWidgetPredicate(
        (w) => w is SingleChildScrollView && w.scrollDirection == Axis.horizontal,
      ),
      findsOneWidget,
    );
    expect(
      find.byWidgetPredicate(
        (w) => w is SingleChildScrollView && w.scrollDirection == Axis.vertical,
      ),
      findsNWidgets(4),
    );
  });

  testWidgets('语义分类：买卖点 / 分型确认 / 合并框 / 中枢聚为统一分类名', (tester) async {
    final semanticRows = <CrosshairTooltipRow>[
      CrosshairTooltipRow.kv('K0一类BS', '【1】'),
      CrosshairTooltipRow.kv('K0二类BS', '【0】'),
      const CrosshairTooltipRow.starSeparator(),
      CrosshairTooltipRow.kv('K0分型确认', '【1】'),
      const CrosshairTooltipRow.starSeparator(),
      CrosshairTooltipRow.kv('K0合并 idx', '【3】'),
      const CrosshairTooltipRow.starSeparator(),
      CrosshairTooltipRow.kv('K0中枢ZG', '【12.5】'),
      CrosshairTooltipRow.kv('K0中枢ZD', '【11.0】'),
    ];
    await tester.pumpWidget(_panel(Axis.horizontal, rows: semanticRows));
    await tester.pump();

    expect(find.text('买卖点'), findsOneWidget);
    expect(find.text('分型确认'), findsOneWidget);
    expect(find.text('合并框'), findsOneWidget);
    expect(find.text('中枢'), findsOneWidget);
    expect(find.text('K0 层'), findsNothing);
    // 买卖点、中枢两组各 2 行，层级 + 行数作为副标签出现。
    expect(find.text('K0 · 2 项'), findsNWidgets(2));
  });

  testWidgets('字母前缀独立成列、日期与星期分行', (tester) async {
    final splitRows = <CrosshairTooltipRow>[
      CrosshairTooltipRow.kv('K0成交量', 'B【30】/S【50】/G【20】'),
      CrosshairTooltipRow.kv('K0', 'O【11.89】/H【11.90】/L【9.80】/C【11.72】'),
      const CrosshairTooltipRow.starSeparator(),
      CrosshairTooltipRow.kv('K0背驰_1', 'in0.1000/out0.2000/r0.5000/d1'),
      const CrosshairTooltipRow.starSeparator(),
      CrosshairTooltipRow.kv('日期时间', '2024/07/19     周一'),
    ];
    await tester.pumpWidget(_panel(Axis.horizontal, rows: splitRows));
    await tester.pump();

    // 字母前缀各自独立成 Text（前缀列）。
    for (final tag in ['B', 'S', 'G', 'O', 'H', 'L', 'C', 'in', 'out', 'r', 'd']) {
      expect(find.text(tag), findsOneWidget, reason: '前缀 $tag 应独立成列');
    }
    // 数值各自独立成 Text（数值列），不再与字母粘连。
    expect(find.text('30'), findsOneWidget);
    expect(find.text('50'), findsOneWidget);
    expect(find.text('11.89'), findsOneWidget);
    expect(find.text('0.1000'), findsOneWidget);
    expect(find.text('B30'), findsNothing);
    expect(find.text('O11.89'), findsNothing);

    // 日期与星期分成两行。
    expect(find.text('2024/07/19'), findsOneWidget);
    expect(find.text('周一'), findsOneWidget);
    expect(find.text('2024/07/19     周一'), findsNothing);
  });

  testWidgets('桌面纵向：保持原样（仍带【】、无毛玻璃 HUD）', (tester) async {
    await tester.pumpWidget(_panel(Axis.vertical));
    await tester.pump();

    expect(find.text('【3】'), findsOneWidget);
    expect(find.text('K0 idx:'), findsOneWidget);
    expect(find.byType(BackdropFilter), findsNothing);
    expect(find.byKey(const Key('tooltip-table-col-0')), findsNothing);
  });
}
