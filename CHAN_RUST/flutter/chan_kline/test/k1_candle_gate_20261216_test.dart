import 'package:chan_kline/compute/chart_view_compute.dart';
import 'package:chan_kline/models/pre_first_fractal_mode.dart';
import 'package:flutter_test/flutter_test.dart';

/// 蜡烛展示轨 `_withK2Dynamic` 的闸门（2026-12-16）：
/// K1 窗口（unitLevel=0）与关闭档（earlyDynamicUnit=false）不得再追加父层续接腿；
/// 窗内 ≥2 根与 1 根分别复用合并框轨的同一对互补判据；
/// 种子框档下只有 appendLegs 与合并框轨同口径，dynamicSecond 必须关闭。
void main() {
  PreFirstCandleDynamicGate gate({
    required int unitLevel,
    required int engineUnitCount,
    required int viewCount,
    bool early = true,
    PreFirstFractalMode mode = PreFirstFractalMode.highHigh,
  }) =>
      preFirstCandleDynamicGate(
        unitLevel: unitLevel,
        engineUnitCount: engineUnitCount,
        viewCount: viewCount,
        earlyDynamicUnit: early,
        preFirstFractalMode: mode,
      );

  test('K1 窗口（unitLevel=0）无论根数多少都不走父层续接腿 / 第二根动态 K', () {
    for (final mode in PreFirstFractalMode.values) {
      expect(
        gate(unitLevel: 0, engineUnitCount: 25, viewCount: 25, mode: mode),
        PreFirstCandleDynamicGate.none,
      );
      expect(
        gate(unitLevel: 0, engineUnitCount: 1, viewCount: 1, mode: mode),
        PreFirstCandleDynamicGate.none,
      );
      expect(
        gate(unitLevel: 0, engineUnitCount: 2, viewCount: 2, mode: mode),
        PreFirstCandleDynamicGate.none,
      );
    }
  });

  test('关闭档（earlyDynamicUnit=false）：K2 及以上也不追加续接腿或动态 K', () {
    for (final lv in [1, 2, 3]) {
      for (final mode in PreFirstFractalMode.values) {
        expect(
          gate(
            unitLevel: lv,
            engineUnitCount: 3,
            viewCount: 3,
            early: false,
            mode: mode,
          ),
          PreFirstCandleDynamicGate.none,
        );
        expect(
          gate(
            unitLevel: lv,
            engineUnitCount: 1,
            viewCount: 1,
            early: false,
            mode: mode,
          ),
          PreFirstCandleDynamicGate.none,
        );
      }
    }
  });

  test('K2 及以上：窗内 ≥2 根且引擎单元 ≥2 → appendLegs（与合并框轨同判据，种子框同）', () {
    for (final lv in [1, 2, 3]) {
      for (final mode in PreFirstFractalMode.values) {
        expect(
          gate(
            unitLevel: lv,
            engineUnitCount: 2,
            viewCount: 2,
            mode: mode,
          ),
          PreFirstCandleDynamicGate.appendLegs,
        );
        expect(
          gate(
            unitLevel: lv,
            engineUnitCount: 5,
            viewCount: 5,
            mode: mode,
          ),
          PreFirstCandleDynamicGate.appendLegs,
        );
      }
    }
  });

  test('窗内 ≥2 根但引擎单元 ≤1（动态链撑出来的根数）→ 不追加续接腿', () {
    expect(
      gate(unitLevel: 1, engineUnitCount: 1, viewCount: 2),
      PreFirstCandleDynamicGate.none,
    );
  });

  test('窗内 1 根：高高/低低且引擎单元 ≤1 才补第二根动态 K；种子框不补', () {
    for (final mode in [
      PreFirstFractalMode.highHigh,
      PreFirstFractalMode.lowLow,
    ]) {
      expect(
        gate(
          unitLevel: 1,
          engineUnitCount: 1,
          viewCount: 1,
          mode: mode,
        ),
        PreFirstCandleDynamicGate.dynamicSecond,
      );
      expect(
        gate(
          unitLevel: 2,
          engineUnitCount: 0,
          viewCount: 1,
          mode: mode,
        ),
        PreFirstCandleDynamicGate.dynamicSecond,
      );
    }
    expect(
      gate(
        unitLevel: 1,
        engineUnitCount: 1,
        viewCount: 1,
        mode: PreFirstFractalMode.seedBox,
      ),
      PreFirstCandleDynamicGate.none,
      reason: '合并框轨在种子框档不生成动态链，蜡烛轨不得多出第二根',
    );
    expect(
      gate(unitLevel: 1, engineUnitCount: 2, viewCount: 1),
      PreFirstCandleDynamicGate.none,
    );
  });

  test('动态链档位闸门只认高高/低低，种子框为假', () {
    expect(
      preFirstDynamicChainModeAllowed(PreFirstFractalMode.highHigh),
      isTrue,
    );
    expect(
      preFirstDynamicChainModeAllowed(PreFirstFractalMode.lowLow),
      isTrue,
    );
    expect(
      preFirstDynamicChainModeAllowed(PreFirstFractalMode.seedBox),
      isFalse,
    );
  });
}