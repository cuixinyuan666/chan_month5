import 'package:chan_kline/compute/chart_view_compute.dart';
import 'package:flutter_test/flutter_test.dart';

/// 蜡烛展示轨 `_withK2Dynamic` 的闸门（2026-12-16）：
/// K1 窗口（unitLevel=0）与关闭档（earlyDynamicUnit=false）不得再追加父层续接腿；
/// 窗内 ≥2 根与 1 根分别复用合并框轨的同一对互补判据。
void main() {
  PreFirstCandleDynamicGate gate({
    required int unitLevel,
    required int engineUnitCount,
    required int viewCount,
    bool early = true,
    bool unified = false,
  }) =>
      preFirstCandleDynamicGate(
        unitLevel: unitLevel,
        engineUnitCount: engineUnitCount,
        viewCount: viewCount,
        earlyDynamicUnit: early,
        unifiedApplied: unified,
      );

  test('K1 窗口（unitLevel=0）无论根数多少都不走父层续接腿 / 第二根动态 K', () {
    expect(
      gate(unitLevel: 0, engineUnitCount: 25, viewCount: 25),
      PreFirstCandleDynamicGate.none,
    );
    expect(
      gate(unitLevel: 0, engineUnitCount: 1, viewCount: 1),
      PreFirstCandleDynamicGate.none,
    );
    expect(
      gate(unitLevel: 0, engineUnitCount: 2, viewCount: 2),
      PreFirstCandleDynamicGate.none,
    );
  });

  test('关闭档（earlyDynamicUnit=false）：K2 及以上也不追加续接腿或动态 K', () {
    for (final lv in [1, 2, 3]) {
      expect(
        gate(unitLevel: lv, engineUnitCount: 3, viewCount: 3, early: false),
        PreFirstCandleDynamicGate.none,
      );
      expect(
        gate(unitLevel: lv, engineUnitCount: 1, viewCount: 1, early: false),
        PreFirstCandleDynamicGate.none,
      );
    }
  });

  test('统一取轨已接管（unifiedApplied=true）：两条路都不走', () {
    expect(
      gate(unitLevel: 1, engineUnitCount: 3, viewCount: 3, unified: true),
      PreFirstCandleDynamicGate.none,
    );
    expect(
      gate(unitLevel: 1, engineUnitCount: 1, viewCount: 1, unified: true),
      PreFirstCandleDynamicGate.none,
    );
  });

  test('K2 及以上：窗内 ≥2 根且引擎单元 ≥2 → appendLegs（与合并框轨同判据）', () {
    for (final lv in [1, 2, 3]) {
      expect(
        gate(unitLevel: lv, engineUnitCount: 2, viewCount: 2),
        PreFirstCandleDynamicGate.appendLegs,
      );
      expect(
        gate(unitLevel: lv, engineUnitCount: 5, viewCount: 5),
        PreFirstCandleDynamicGate.appendLegs,
      );
    }
  });

  test('窗内 ≥2 根但引擎单元 ≤1（动态链撑出来的根数）→ 不追加续接腿', () {
    expect(
      gate(unitLevel: 1, engineUnitCount: 1, viewCount: 2),
      PreFirstCandleDynamicGate.none,
    );
  });

  test('窗内 1 根：引擎单元 ≤1 才补第二根动态 K；引擎单元 ≥2 不补', () {
    expect(
      gate(unitLevel: 1, engineUnitCount: 1, viewCount: 1),
      PreFirstCandleDynamicGate.dynamicSecond,
    );
    expect(
      gate(unitLevel: 2, engineUnitCount: 0, viewCount: 1),
      PreFirstCandleDynamicGate.dynamicSecond,
    );
    expect(
      gate(unitLevel: 1, engineUnitCount: 2, viewCount: 1),
      PreFirstCandleDynamicGate.none,
    );
  });
}