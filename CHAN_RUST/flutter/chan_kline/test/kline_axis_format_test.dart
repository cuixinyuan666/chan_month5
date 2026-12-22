import 'package:flutter_test/flutter_test.dart';

import 'package:chan_kline/widgets/kline_axis_format.dart';

void main() {
  test('日线：首刻度带完整年份，同年按月/日逐级省略重复部分', () {
    final labels = KlineAxisFormat.xAxisLabels([
      '2024/01/02 15:00',
      '2024/01/05 15:00',
      '2024/02/01 15:00',
      '2024/02/05 15:00',
      '2025/01/02 15:00',
    ], period: '1d');
    expect(labels, ['2024/01/02', '05', '02/01', '05', '2025/01/02']);
  });

  test('分钟周期：同日只展示时分，跨日/跨月/跨年逐级保留日期部分', () {
    final labels = KlineAxisFormat.xAxisLabels([
      '2024/01/02 09:30:00',
      '2024/01/02 09:35:00',
      '2024/01/03 09:30:00',
      '2024/02/01 09:30:00',
      '2025/01/02 09:30:00',
    ], period: '1m');
    expect(labels, [
      '2024/01/02 09:30',
      '09:35',
      '03 09:30',
      '02/01 09:30',
      '2025/01/02 09:30',
    ]);
  });

  test('秒级周期（tick/1s）保留秒位，同日仅展示时分秒', () {
    final labels = KlineAxisFormat.xAxisLabels([
      '2024/01/02 09:30:00',
      '2024/01/02 09:30:03',
      '2024/01/03 09:30:04',
    ], period: 'tick');
    expect(labels, ['2024/01/02 09:30:00', '09:30:03', '03 09:30:04']);
    expect(
      KlineAxisFormat.xAxisLabels([
        '2024/01/02 09:30:00',
        '2024/01/02 09:30:01',
      ], period: '1s'),
      ['2024/01/02 09:30:00', '09:30:01'],
    );
    expect(KlineAxisFormat.xAxisGranularity('5s'), KlineAxisGranularity.second);
  });

  test('周期决定粒度：日线 15:00 不冒充分钟，分钟 09:30:00 不冒充秒', () {
    expect(KlineAxisFormat.xAxisGranularity('1d'), KlineAxisGranularity.date);
    expect(KlineAxisFormat.xAxisGranularity('1m'), KlineAxisGranularity.minute);
    expect(KlineAxisFormat.xAxisGranularity('2h'), KlineAxisGranularity.minute);
    expect(KlineAxisFormat.xAxisGranularity('1mon'), KlineAxisGranularity.date);
    expect(
      KlineAxisFormat.xAxisLabels([
        '2024/01/02 09:30:00',
        '2024/01/02 09:31:00',
      ], period: '1m'),
      ['2024/01/02 09:30', '09:31'],
    );
  });
}
