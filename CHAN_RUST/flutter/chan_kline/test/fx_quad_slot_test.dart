// 顶底对弦线槽位（价 + 窗组标记）口径测试：
// 1) 同一版内线性外推，价 = 射线在该点的价格；
// 2) 早于该版最小极点坐标时**不回溯出值**（限定版区间）；
// 3) 换窗组 tag 变化，跨版绘制应断开；
// 4) quadPriceReadout 与 slot 同源。
import 'package:chan_kline/compute/fx_extend_line_compute.dart';
import 'package:flutter_test/flutter_test.dart';

FxPole _p(int x, double price, String fx, {int? confirmX}) => FxPole(
      x: x,
      price: price,
      fx: fx,
      confirmX: confirmX ?? x + 1,
    );

void main() {
  group('calcAllQuadGroups / quad 槽位', () {
    test('窗组长 4、tag = 窗起点下标', () {
      final poles = [
        _p(0, 10, 'TOP'),
        _p(5, 5, 'BOTTOM'),
        _p(10, 12, 'TOP'),
        _p(15, 6, 'BOTTOM'),
        _p(20, 14, 'TOP'),
      ];
      final groups = calcAllQuadGroups(poles);
      expect(groups.length, 2); // [0..3] 与 [1..4]
      expect(groups[0].tag, 0);
      expect(groups[1].tag, 1);
      expect(groups[0].poleMinX, 0);
      expect(groups[0].poleMaxX, 15);
    });

    test('同一版内：顶/底弦各自线性，价=射线在该点', () {
      final poles = [
        _p(0, 10, 'TOP'),
        _p(5, 5, 'BOTTOM'),
        _p(10, 12, 'TOP'),
        _p(15, 6, 'BOTTOM'),
      ];
      final groups = calcAllQuadGroups(poles); // 唯一一窗
      // 顶弦：x0=10,y0=12,slope=(12-10)/10=0.2 → x=10 → 12；x=14 → 12.8
      final t10 = quadTopSlot(groups, atX: 10, focusX: 10);
      expect(t10.price, closeTo(12.0, 1e-9));
      expect(t10.span, 0);
      final t14 = quadTopSlot(groups, atX: 14, focusX: 14);
      expect(t14.price, closeTo(12.8, 1e-9));
      // 底弦：x0=15,y0=6,slope=(6-5)/10=0.1 → x=15 → 6；x=18 → 6.3
      final b15 = quadBottomSlot(groups, atX: 15, focusX: 15);
      expect(b15.price, closeTo(6.0, 1e-9));
      expect(b15.span, 0);
      final b18 = quadBottomSlot(groups, atX: 18, focusX: 18);
      expect(b18.price, closeTo(6.3, 1e-9));
    });

    test('早于该版最小极点 → 不出值（不向左回溯）', () {
      final poles = [
        _p(40, 10, 'TOP'),
        _p(45, 5, 'BOTTOM'),
        _p(50, 12, 'TOP'),
        _p(55, 6, 'BOTTOM'),
      ];
      final groups = calcAllQuadGroups(poles);
      final before = quadTopSlot(groups, atX: 30, focusX: 30);
      expect(before.price, isNull);
      expect(before.span, 0, reason: '即便不出值，仍应带归属标记');
      final atMin = quadTopSlot(groups, atX: 40, focusX: 40);
      expect(atMin.price, isNotNull);
      final after = quadTopSlot(groups, atX: 60, focusX: 60);
      expect(after.price, isNotNull, reason: '越过最大极点后继续向右外推');
    });

    test('换窗组 tag 变化（绘制跨版断开依据）', () {
      final poles = [
        _p(0, 10, 'TOP'),
        _p(5, 5, 'BOTTOM'),
        _p(10, 12, 'TOP'),
        _p(15, 6, 'BOTTOM'),
        _p(20, 14, 'TOP'),
      ];
      final groups = calcAllQuadGroups(poles);
      // 焦点 2 → 落在窗 0（0..15）内
      final a = quadTopSlot(groups, atX: 2, focusX: 2);
      // 焦点 20 → 落在窗 1（5..20）内
      final b = quadTopSlot(groups, atX: 20, focusX: 20);
      expect(a.span, isNot(b.span));
    });

    test('quadPriceReadout 与 slot 同源', () {
      final poles = [
        _p(0, 10, 'TOP'),
        _p(5, 5, 'BOTTOM'),
        _p(10, 12, 'TOP'),
        _p(15, 6, 'BOTTOM'),
      ];
      final groups = calcAllQuadGroups(poles);
      for (var x = 0; x <= 25; x++) {
        final q = quadPriceReadout(groups, atX: x, focusX: x);
        expect(q.top, quadTopSlot(groups, atX: x, focusX: x).price,
            reason: 'x=$x 顶弦价不一致');
        expect(q.bottom, quadBottomSlot(groups, atX: x, focusX: x).price,
            reason: 'x=$x 底弦价不一致');
      }
    });
  });
}
