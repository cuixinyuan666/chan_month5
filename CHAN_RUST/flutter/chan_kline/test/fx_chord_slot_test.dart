// 对弦平移线槽位（价 + 窗组标记）口径测试：
// 1) ab 斜率平移到 c 点，同版内线性；
// 2) 早于该版最小极点坐标时不出值（限定版区间，不向左回溯）；
// 3) 换窗组 tag 变化，跨版绘制断开；
// 4) chordTranslatedPriceReadout 与 slot 同源。
import 'package:chan_kline/compute/fx_extend_line_compute.dart';
import 'package:flutter_test/flutter_test.dart';

FxPole _p(int x, double price, String fx, {int? confirmX}) => FxPole(
      x: x,
      price: price,
      fx: fx,
      confirmX: confirmX ?? x + 1,
    );

void main() {
  group('calcAllChordTranslatedGroups / 槽位', () {
    test('窗长 3、tag = 窗起点下标、ab 斜率平移到 c', () {
      final poles = [
        _p(0, 10, 'TOP'),
        _p(5, 5, 'BOTTOM'),
        _p(10, 12, 'TOP'),
      ];
      final groups = calcAllChordTranslatedGroups(poles);
      expect(groups.length, 1);
      expect(groups[0].tag, 0);
      expect(groups[0].poleMinX, 0);
      expect(groups[0].poleMaxX, 10);
      // ab 斜率 = (5-10)/5 = -1；过 c(10,12) → x=10 → 12，x=12 → 10
      final at10 = chordTranslatedSlot(groups, atX: 10, focusX: 10);
      expect(at10.price, closeTo(12.0, 1e-9));
      expect(at10.span, 0);
      final at12 = chordTranslatedSlot(groups, atX: 12, focusX: 12);
      expect(at12.price, closeTo(10.0, 1e-9));
    });

    test('早于该版最小极点 → 不出值（不向左回溯）', () {
      final poles = [
        _p(40, 10, 'TOP'),
        _p(45, 5, 'BOTTOM'),
        _p(50, 12, 'TOP'),
      ];
      final groups = calcAllChordTranslatedGroups(poles);
      final before = chordTranslatedSlot(groups, atX: 30, focusX: 30);
      expect(before.price, isNull);
      expect(before.span, 0, reason: '即便不出值，仍应带归属标记');
      final atMin = chordTranslatedSlot(groups, atX: 40, focusX: 40);
      expect(atMin.price, isNotNull);
      final after = chordTranslatedSlot(groups, atX: 60, focusX: 60);
      expect(after.price, isNotNull, reason: '越过最大极点后继续向右外推');
    });

    test('换窗组 tag 变化（绘制跨版断开依据）', () {
      final poles = [
        _p(0, 10, 'TOP'),
        _p(5, 5, 'BOTTOM'),
        _p(10, 12, 'TOP'),
        _p(15, 4, 'BOTTOM'),
      ];
      final groups = calcAllChordTranslatedGroups(poles);
      expect(groups.length, 2);
      // 焦点落在各窗内
      final a = chordTranslatedSlot(groups, atX: 2, focusX: 2);
      final b = chordTranslatedSlot(groups, atX: 15, focusX: 15);
      expect(a.span, 0);
      expect(b.span, 1);
    });

    test('非交替极点不成窗（T-T-B 不画）', () {
      final poles = [
        _p(0, 10, 'TOP'),
        _p(5, 11, 'TOP'),
        _p(10, 12, 'TOP'),
      ];
      expect(calcAllChordTranslatedGroups(poles), isEmpty);
    });

    test('chordTranslatedPriceReadout 与 slot 同源', () {
      final poles = [
        _p(0, 10, 'TOP'),
        _p(5, 5, 'BOTTOM'),
        _p(10, 12, 'TOP'),
        _p(15, 4, 'BOTTOM'),
      ];
      final groups = calcAllChordTranslatedGroups(poles);
      for (var x = 0; x <= 30; x++) {
        final r = chordTranslatedPriceReadout(groups, atX: x, focusX: x);
        final s = chordTranslatedSlot(groups, atX: x, focusX: x).price;
        expect(r, s, reason: 'x=$x 读数不一致');
      }
    });
  });
}
