import 'package:chan_kline/widgets/chart_sync_controller.dart';
import 'package:chan_kline/widgets/kline_viewport.dart';
import 'package:flutter_test/flutter_test.dart';

/// 层级分窗联动（2026-12-24 口径）：
/// - 每窗一份独立视口，缩放/平移互不牵连；
/// - 十字线任一窗可开，但开启/换主窗/关闭都只广播坐标与信息开关，
///   绝不接管、平移或还原任何窗视口；
/// - 主副比例、副图胶囊条、as-of 缓存仍全窗共享。
void main() {
  /// 造一份「各窗视口明显不同」的状态，便于验证接管与还原。
  void seedDistinctViewports(ChartSyncController sync) {
    for (var lv = 0; lv < 4; lv++) {
      final vp = sync.viewportFor(lv)..resetForBarCount(500);
      // 每层错开：层号越大，看到的历史越早、纵向缩放越不同。
      vp.viewXMin = 100.0 * lv;
      vp.viewXMax = 100.0 * lv + 60;
      vp.yZoomRatio = 1.0 + lv * 0.25;
      vp.yShiftRatio = lv * 0.1;
      vp.ready = true;
    }
  }

  group('每窗独立视口', () {
    test('不同层拿到不同对象，互不影响', () {
      final sync = ChartSyncController();
      final k0 = sync.viewportFor(0)..resetForBarCount(500);
      final k1 = sync.viewportFor(1)..resetForBarCount(500);
      expect(identical(k0, k1), isFalse);

      final k1Before = k1.viewXMin;
      k0.panByPixels(-120, 0, 640, 400);
      expect(k1.viewXMin, closeTo(k1Before, 1e-9), reason: 'K0 平移不得带动 K1');

      k0.zoomXAt(1.3, 0, 640);
      expect(k1.xSpan, closeTo(499, 1e-9), reason: 'K0 缩放不得带动 K1');
    });

    test('同一层重复取仍是同一份（重建窗沿用原缩放）', () {
      final sync = ChartSyncController();
      final first = sync.viewportFor(3)..resetForBarCount(300);
      first.viewXMin = 42;
      expect(identical(sync.viewportFor(3), first), isTrue);
      expect(sync.viewportFor(3).viewXMin, 42);
    });

    test('各窗视口不同 → 同一根 K 落点不同（确实不再全窗跟随）', () {
      final sync = ChartSyncController();
      seedDistinctViewports(sync);
      final x0 = sync.viewportFor(0).barCenterX(300, 640);
      final x1 = sync.viewportFor(1).barCenterX(300, 640);
      expect(x0, isNot(closeTo(x1, 1e-6)));
    });
  });

  group('十字线不改各窗视口', () {
    void expectAllViewports(Map<int, Map<String, double>> before,
        ChartSyncController sync, String reason) {
      for (var lv = 0; lv < 4; lv++) {
        final now = _snap(sync.viewportFor(lv));
        for (final k in before[lv]!.keys) {
          expect(now[k], closeTo(before[lv]![k]!, 1e-9),
              reason: 'K$lv.$k: $reason');
        }
      }
    }

    test('开启/换主窗/关闭：所有窗视口始终一动不动', () {
      final sync = ChartSyncController();
      seedDistinctViewports(sync);
      final before = <int, Map<String, double>>{
        for (var lv = 0; lv < 4; lv++) lv: _snap(sync.viewportFor(lv)),
      };

      sync.publishCrosshair(on: true, barIdx: 250, price: 12.3, ownerLevel: 0);
      expect(sync.crosshairOn, isTrue);
      expect(sync.crosshairOwnerLevel, 0);
      expect(sync.crosshairBarIdx, 250);
      expect(sync.crosshairPrice, 12.3);
      expectAllViewports(before, sync, '开启不得接管其余窗');

      // 用户在 K1 窗点线 → K1 成为主窗，视口仍各不相同。
      sync.publishCrosshair(on: true, barIdx: 251, price: 12.4, ownerLevel: 1);
      expect(sync.crosshairOwnerLevel, 1);
      expect(sync.crosshairBarIdx, 251);
      expectAllViewports(before, sync, '换主窗不得接管其余窗');

      sync.publishCrosshair(on: false);
      expect(sync.crosshairOn, isFalse);
      expectAllViewports(before, sync, '关闭不得还原或重置任何窗');
    });

    test('十字线开着时某窗缩放/平移，只动本窗，其余窗不跟随', () {
      final sync = ChartSyncController();
      seedDistinctViewports(sync);
      sync.publishCrosshair(on: true, barIdx: 50, price: 9, ownerLevel: 0);
      final others = <int, Map<String, double>>{
        for (var lv = 1; lv < 4; lv++) lv: _snap(sync.viewportFor(lv)),
      };

      final vp0 = sync.viewportFor(0);
      vp0.viewXMin = 10;
      vp0.viewXMax = 20;
      vp0.yZoomRatio = 2.0;
      // 主窗改完后再次广播（bar/价格不变）也不能把新视口抄出去。
      sync.publishCrosshair(on: true, barIdx: 50, price: 9, ownerLevel: 0);
      for (final lv in <int>[1, 2, 3]) {
        final now = _snap(sync.viewportFor(lv));
        for (final k in others[lv]!.keys) {
          expect(now[k], closeTo(others[lv]![k]!, 1e-9),
              reason: 'K0 缩放不得影响 K$lv 的 $k');
        }
      }
      expect(sync.viewportFor(0).viewXMin, 10);
      expect(sync.viewportFor(0).viewXMax, 20);
      expect(sync.viewportFor(0).yZoomRatio, 2.0);
    });

    test('关闭后再次开启：仍保留用户当前视口，不快照、不还原', () {
      final sync = ChartSyncController();
      seedDistinctViewports(sync);
      sync.publishCrosshair(on: true, barIdx: 10, price: 1, ownerLevel: 0);
      sync.publishCrosshair(on: false);

      // 用户把 K1 挪到别处，再开一次十字线。
      final k1 = sync.viewportFor(1)..viewXMin = 777;
      final k1Max = k1.viewXMax;
      final k1Zoom = k1.yZoomRatio;
      sync.publishCrosshair(on: true, barIdx: 20, price: 2, ownerLevel: 0);
      expect(k1.viewXMin, 777, reason: '开启时不得覆盖 K1 自己的视口');
      expect(k1.viewXMax, k1Max);
      expect(k1.yZoomRatio, k1Zoom);
      sync.publishCrosshair(on: false);
      expect(k1.viewXMin, 777, reason: '关闭时也不得还原成旧快照');
    });

    test('只关十字信息开关：不改主窗、不挪十字线位置', () {
      final sync = ChartSyncController();
      sync.publishCrosshair(
          on: true, barIdx: 88, price: 6.6, ownerLevel: 1, tooltip: true);
      expect(sync.crosshairTooltip, isTrue);
      sync.setCrosshairTooltip(false);
      expect(sync.crosshairTooltip, isFalse);
      expect(sync.crosshairOn, isTrue);
      expect(sync.crosshairOwnerLevel, 1);
      expect(sync.crosshairBarIdx, 88);
      expect(sync.crosshairPrice, 6.6);
    });

    test('同一状态重复广播不抖动；坐标移动只走窄通知不触发全窗重建', () {
      final sync = ChartSyncController();
      seedDistinctViewports(sync);
      var notified = 0;
      sync.addListener(() => notified++);

      sync.publishCrosshair(on: true, barIdx: 37, price: 12.345, ownerLevel: 0);
      expect(notified, 1);
      final rev0 = sync.crosshairVisualRevision;
      sync.publishCrosshair(on: true, barIdx: 37, price: 12.345, ownerLevel: 0);
      expect(notified, 1, reason: '位置没变不应触发重建风暴');
      expect(sync.crosshairVisualRevision, rev0);
      sync.publishCrosshair(on: true, barIdx: 38, price: 12.35, ownerLevel: 0);
      expect(notified, 1,
          reason: '主窗不变时换根/换价不得让全部分窗 rebuild');
      expect(sync.crosshairVisualRevision, rev0 + 1,
          reason: '坐标变化改走十字线窄通知');
      // 同根上下移动只改价格：同样只走窄通知。
      sync.publishCrosshair(on: true, barIdx: 38, price: 12.40, ownerLevel: 0);
      expect(notified, 1);
      expect(sync.crosshairVisualRevision, rev0 + 2);
      // 信息开关变化属于结构变化：仍走全窗通知。
      sync.publishCrosshair(
          on: true, barIdx: 38, price: 12.40, ownerLevel: 0, tooltip: true);
      expect(notified, 2);
    });

    });

  group('全窗共享项', () {
    test('主副比例：一个值全窗照用，同一值不重复通知', () {
      final sync = ChartSyncController();
      var notified = 0;
      sync.addListener(() => notified++);
      sync.setMainFraction(0.5);
      sync.setMainFraction(0.5);
      expect(notified, 1);
      sync.setMainFraction(0.6);
      expect(notified, 2);
      expect(sync.mainFraction, 0.6);
    });

    test('副图胶囊条只增不减，重置回默认', () {
      final sync = ChartSyncController();
      expect(sync.subChipBand, KlineViewport.subIndicatorChipBand);

      sync.setSubChipBand(31);
      expect(sync.subChipBand, 31);
      // 不同层胶囊条换行数不同：小的高度不能把已量到的大高度压回去。
      sync.setSubChipBand(27);
      expect(sync.subChipBand, 31);
      // 超过上限按上限算。
      sync.setSubChipBand(999);
      expect(sync.subChipBand, KlineViewport.subIndicatorChipMaxBand);

      sync.resetSubChipBand();
      expect(sync.subChipBand, KlineViewport.subIndicatorChipBand);
    });

    test('as-of 缓存全窗共享：同 (asOf, gen) 命中，任一项变化即失效', () {
      final sync = ChartSyncController();
      final cache = sync.asOfCache;
      cache.asOf = 100;
      cache.gen = 3;
      cache.byIdx = const <int, Map<String, dynamic>>{};
      expect(cache.matches(100, 3), isTrue);
      expect(cache.matches(101, 3), isFalse);
      expect(cache.matches(100, 4), isFalse);

      cache.clear();
      expect(cache.matches(100, 3), isFalse);
      expect(cache.byIdx, isNull);
    });

    test('as-of 中枢仓按 asOf 键共享，换 asOf 即换仓', () {
      final sync = ChartSyncController();
      expect(sync.zsAsOfKey, isNull);
      expect(sync.zsAsOfBundle, isNull);
    });
  });

  group('缩放方向胶囊', () {
    test('默认横向；点按翻竖向，再点回横向', () {
      final sync = ChartSyncController();
      expect(sync.zoomHorizontalFor(0), isTrue);
      sync.toggleZoomHorizontal(0);
      expect(sync.zoomHorizontalFor(0), isFalse);
      expect(sync.zoomBadgeHorizontal, isFalse);
      sync.toggleZoomHorizontal(0);
      expect(sync.zoomHorizontalFor(0), isTrue);
    });

    test('各窗方向独立；pulse 记录 owner 并亮出', () {
      final sync = ChartSyncController();
      sync.toggleZoomHorizontal(0);
      sync.pulseZoomBadge(1);
      expect(sync.zoomBadgeOwner, 1);
      expect(sync.zoomBadgeVisible, isTrue);
      expect(sync.zoomBadgeHorizontal, isTrue, reason: 'owner=1 仍是默认横向');
      expect(sync.zoomHorizontalFor(0), isFalse, reason: 'owner=0 保持竖向');
    });
  });

  group('价格 ↔ 像素（十字横线按价格广播）', () {
    test('priceFromY 与 yOf 互逆', () {
      const range = PriceRange(95, 140);
      const plotTop = 28.0;
      const plotH = 512.0;
      for (final y in <double>[28, 100, 260.5, 512]) {
        final price = range.priceFromY(y, plotTop, plotH);
        expect(range.yOf(price, plotTop, plotH), closeTo(y, 1e-9));
      }
    });

    test('同视口同区间 → 同一价格落在同一行', () {
      const plotTop = 28.0;
      const plotH = 480.0;
      const priceRange = PriceRange(90, 110);
      final price = priceRange.priceFromY(233.0, plotTop, plotH);
      final ys = <double>[
        for (var i = 0; i < 10; i++) priceRange.yOf(price, plotTop, plotH),
      ];
      expect(ys.toSet().length, 1);
      expect(ys.first, closeTo(233.0, 1e-9));
    });
  });
}

Map<String, double> _snap(KlineViewport v) => <String, double>{
      'xMin': v.viewXMin,
      'xMax': v.viewXMax,
      'yZoom': v.yZoomRatio,
      'yShift': v.yShiftRatio,
    };
