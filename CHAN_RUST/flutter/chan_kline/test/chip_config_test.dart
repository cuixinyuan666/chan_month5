import 'package:chan_kline/models/chip_config.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('筹码累计口径默认 listing，JSON 往返保留两种值', () {
    expect(const ChipConfig().baseMode, ChipBaseMode.listing);

    for (final mode in ChipBaseMode.values) {
      final c = const ChipConfig().copyWith(baseMode: mode);
      expect(c.toJson()['baseMode'], mode.name);
      expect(ChipConfig.fromJson(c.toJson()).baseMode, mode);
    }
  });

  test('旧配置没有 baseMode 时回退默认 listing', () {
    final json = const ChipConfig()
        .copyWith(baseMode: ChipBaseMode.range)
        .toJson()
      ..remove('baseMode');
    expect(ChipConfig.fromJson(json).baseMode, ChipBaseMode.listing);
    expect(ChipConfig.fromJson(const {}).baseMode, ChipBaseMode.listing);
  });

  test('显式 range 不被默认值覆盖', () {
    final json =
        const ChipConfig().copyWith(baseMode: ChipBaseMode.range).toJson();
    expect(ChipConfig.fromJson(json).baseMode, ChipBaseMode.range);
  });

  test('直方图档数默认 200、JSON 往返、越界夹取 32..200', () {
    expect(const ChipConfig().histogramBins, 200);
    final c = const ChipConfig().copyWith(histogramBins: 96);
    expect(ChipConfig.fromJson(c.toJson()).histogramBins, 96);
    expect(ChipConfig.fromJson({'histogramBins': 10}).histogramBins, 32);
    expect(ChipConfig.fromJson({'histogramBins': 999}).histogramBins, 200);
  });
}
