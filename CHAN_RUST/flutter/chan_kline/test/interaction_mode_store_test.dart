import 'package:chan_kline/settings/interaction_mode_store.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('播放间隔范围钳制', () {
    test('低于最快档钳到 240ms，高于最慢档钳到 10000ms，区间内原样保留', () {
      expect(InteractionModeStore.clampPlayIntervalMs(0.1), 240);
      expect(InteractionModeStore.clampPlayIntervalMs(99999), 10000);
      expect(InteractionModeStore.clampPlayIntervalMs(1500), 1500);
      expect(
        InteractionModeStore.clampPlayIntervalMs(
          InteractionModeStore.playIntervalMsMin,
        ),
        InteractionModeStore.playIntervalMsMin,
      );
      expect(
        InteractionModeStore.clampPlayIntervalMs(
          InteractionModeStore.playIntervalMsMax,
        ),
        InteractionModeStore.playIntervalMsMax,
      );
    });

    test('默认间隔为 1000ms（1 秒/根）', () {
      expect(InteractionModeStore.playIntervalMs, 1000);
    });
  });
}
