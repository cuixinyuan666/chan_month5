import 'package:chan_kline/compute/chart_view_compute.dart';
import 'package:flutter_test/flutter_test.dart';

/// 首分型前「能否用动态链整链替换」与「引擎已有 ≥2 根改走首根重算 + 续接腿」的闸门：
/// 只看**本窗自己那一层**的引擎单元数，K1/K2/…/Kn 同一个判据，
/// 与其它层无关（2026-12-07 用户明确 · 全层同构）。
///
/// 复现：002003 1m K0 idx=105 起的 K2——本层引擎单元 2 根，而 K3 层只有 1 根。
/// 旧写法拿 K3 层的数做闸门 → 判成「允许整链替换」，框轨与蜡烛轨不同源。
void main() {
  bool dynAllowed(int n, {bool early = true, bool unified = false}) =>
      preFirstDynChainAllowed(
        ownUnitCount: n,
        earlyDynamicUnit: early,
        unifiedApplied: unified,
      );

  bool useHead(
    int n, {
    int unitLevel = 1,
    bool early = true,
    bool unified = false,
  }) =>
      preFirstEngineUnitsUseParentHead(
        unitLevel: unitLevel,
        engineUnitCount: n,
        earlyDynamicUnit: early,
        unifiedApplied: unified,
      );

  test('K2（unitLevel=1）本层引擎 2 根 → 走首根重算 + 续接腿，不走动态链整链', () {
    expect(useHead(2), isTrue);
    expect(dynAllowed(2), isFalse);
  });

  test('互补：同一层同一个单元数，两条路恰有一条成立（0..6 根）', () {
    for (var n = 0; n <= 6; n++) {
      for (final lv in [1, 2, 3, 4]) {
        expect(dynAllowed(n) != useHead(n, unitLevel: lv), isTrue,
            reason: 'unitLevel=$lv engineUnitCount=$n');
      }
    }
  });

  test('各层同一个判据：K2/K3/K4 的结论只取决于自己的单元数', () {
    for (final lv in [1, 2, 3, 4]) {
      expect(useHead(1, unitLevel: lv), isFalse);
      expect(useHead(2, unitLevel: lv), isTrue);
      expect(useHead(5, unitLevel: lv), isTrue);
    }
  });

  test('统一取轨已接管 / 层级早生成关闭：两条路都不走', () {
    expect(useHead(3, unified: true), isFalse);
    expect(dynAllowed(1, unified: true), isFalse);
    expect(useHead(3, early: false), isFalse);
    expect(dynAllowed(1, early: false), isFalse);
  });

  test('K1 窗口（unitLevel=0）沿用自己的分支，本闸门恒为假', () {
    for (var n = 0; n <= 4; n++) {
      expect(useHead(n, unitLevel: 0), isFalse);
    }
  });
}
