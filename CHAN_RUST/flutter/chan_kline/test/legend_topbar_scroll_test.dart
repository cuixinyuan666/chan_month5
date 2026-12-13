// 顶栏图例横条：内容超宽时，普通鼠标滚轮（垂直 delta）应横向滚动。
import 'package:chan_kline/widgets/kline_chart.dart' show HorizontalWheelScroll;
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('顶栏图例横条：内容超宽时滚轮横向滚动', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Center(
            child: SizedBox(
              width: 240,
              height: 40,
              child: HorizontalWheelScroll(
                children: [for (var i = 0; i < 40; i++) Text('项目$i')],
              ),
            ),
          ),
        ),
      ),
    );

    final scrollable = find.byType(Scrollable);
    expect(scrollable, findsOneWidget);
    var pos = tester.state<ScrollableState>(scrollable).position;
    expect(pos.maxScrollExtent, greaterThan(0), reason: '内容未超宽，测试无意义');
    expect(pos.pixels, 0);

    final center = tester.getCenter(find.byType(HorizontalWheelScroll));
    await tester.sendEventToBinding(
      PointerScrollEvent(position: center, scrollDelta: const Offset(0, 120)),
    );
    await tester.pump();

    pos = tester.state<ScrollableState>(scrollable).position;
    expect(pos.pixels, greaterThan(0), reason: '垂直滚轮应转为横向滚动');
  });

  testWidgets('顶栏图例横条：内容不超宽时滚轮不改变位置', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Center(
            child: SizedBox(
              width: 240,
              height: 40,
              child: HorizontalWheelScroll(
                children: [for (var i = 0; i < 3; i++) Text('项目$i')],
              ),
            ),
          ),
        ),
      ),
    );

    final scrollable = find.byType(Scrollable);
    final pos = tester.state<ScrollableState>(scrollable).position;
    expect(pos.maxScrollExtent, 0);

    final center = tester.getCenter(find.byType(HorizontalWheelScroll));
    await tester.sendEventToBinding(
      PointerScrollEvent(position: center, scrollDelta: const Offset(0, 120)),
    );
    await tester.pump();

    expect(
      tester.state<ScrollableState>(scrollable).position.pixels,
      0,
      reason: '无可滚空间时不应移动',
    );
  });
}
