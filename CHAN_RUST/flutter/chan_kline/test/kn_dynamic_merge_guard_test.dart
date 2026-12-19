import 'package:chan_kline/compute/chart_view_compute.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('Kn>0 动态 K 参与本层合并（2026-12-02 用户确认）', () {
    test('本层只有 1 根单元：允许首分型前动态链替换', () {
      expect(
        preFirstDynChainAllowed(
          ownUnitCount: 1,
          earlyDynamicUnit: true,
          unifiedApplied: false,
        ),
        isTrue,
      );
    });

    test('本层已有 2 根及以上单元：禁止动态链替换（动态 K 当普通 K 合并）', () {
      for (final n in [2, 3, 19, 100]) {
        expect(
          preFirstDynChainAllowed(
            ownUnitCount: n,
            earlyDynamicUnit: true,
            unifiedApplied: false,
          ),
          isFalse,
          reason: '本层 $n 根单元时展示轨必须由本层单元正常合并',
        );
      }
    });

    test('总闸关闭或统一取轨已接管：不走动态链', () {
      expect(
        preFirstDynChainAllowed(
          ownUnitCount: 1,
          earlyDynamicUnit: false,
          unifiedApplied: false,
        ),
        isFalse,
      );
      expect(
        preFirstDynChainAllowed(
          ownUnitCount: 1,
          earlyDynamicUnit: true,
          unifiedApplied: true,
        ),
        isFalse,
      );
    });
  });
}
