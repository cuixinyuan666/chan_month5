import 'package:chan_kline/models/bar_feature_lookup.dart';
import 'package:chan_kline/widgets/crosshair_tooltip_panel.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('横向十字信息面板：外层横向滚动 + 每列独立纵向滚动，信息完整不截断',
      (tester) async {
    // 3 个分类，其中第 2 个有 12 条（超出面板高度，需要列内滚动）。
    final rows = <CrosshairTooltipRow>[
      CrosshairTooltipRow.kv('日期时间', '2024/07/19 周一'),
      const CrosshairTooltipRow.starSeparator(),
      CrosshairTooltipRow.kv('K0 idx', '3'),
      CrosshairTooltipRow.kv('K0', 'O10.00 H10.50 L9.80 C10.20'),
      for (var i = 0; i < 10; i++)
        CrosshairTooltipRow.kv('K0字段$i', '值$i 详细内容很长很长很长'),
      const CrosshairTooltipRow.starSeparator(),
      CrosshairTooltipRow.kv('K1 idx', '2'),
      CrosshairTooltipRow.kv('K1中枢ZG', '11.20'),
    ];

    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: SizedBox(
          width: 380,
          height: 190,
          child: CrosshairTooltipPanel(
            rows: rows,
            scrollController: ScrollController(),
            maxWidth: 380,
            maxHeight: 190,
            axis: Axis.horizontal,
          ),
        ),
      ),
    ));
    await tester.pump();

    // 外层横向滚动存在。
    final horizontals = find.byWidgetPredicate(
      (w) => w is SingleChildScrollView && w.scrollDirection == Axis.horizontal,
    );
    expect(horizontals, findsOneWidget, reason: '应有且仅有一个外层横向滚动');

    // 每列各有独立纵向滚动（3 个分类 = 3 个纵向 SingleChildScrollView）。
    final verticals = find.byWidgetPredicate(
      (w) => w is SingleChildScrollView && w.scrollDirection == Axis.vertical,
    );
    expect(verticals, findsNWidgets(3), reason: '每个分类列应各有一个纵向滚动');

    // 超长列的内容完整存在（无省略号截断）：最后一条字段应能找到。
    expect(find.textContaining('K0字段9'), findsOneWidget,
        reason: '列内第 10 条信息应完整渲染，不因高度被截断');
  });
}
