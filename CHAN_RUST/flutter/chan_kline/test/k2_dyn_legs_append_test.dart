import 'package:chan_kline/compute/chart_view_compute.dart';
import 'package:chan_kline/models/k1_bar.dart';
import 'package:flutter_test/flutter_test.dart';

/// 窗内已有 ≥2 根单元时用续接腿接管 idx≥2（引擎编号与腿编号不同套，不按 idx 混排），
/// 动态腿收盘随上一窗口最新一根 K
/// （2026-12-07 用户明确 · 全层同构）。
///
/// 复现 002003 1m K0 idx=134 起的 K2：idx=0 `0..104`、idx=1 `104..127`（K1 第二框盖底章后
/// 终点定在 127），续接腿 idx=2 = `127@11.98 → 当前最高`（136@12.11，虚线动态）。
/// 纯函数测试：不读文件、不走 FFI。
void main() {
  K1Bar bar(
    int idx,
    int x1,
    int x2,
    double o,
    double h,
    double l,
    double c,
    int confirmX, {
    int dir = 1,
  }) =>
      K1Bar(
        idx: idx,
        dir: dir,
        x1: x1,
        x2: x2,
        open: o,
        high: h,
        low: l,
        close: c,
        confirmX: confirmX,
      );

  final head = bar(0, 0, 104, 11.66, 12.33, 11.66, 12.08, 58, dir: 1);
  final second = bar(1, 104, 127, 12.33, 12.33, 11.98, 11.98, 127, dir: -1);
  final leg2Dyn = bar(2, 127, 136, 11.98, 12.11, 11.98, 12.11, 137);

  test('K0 idx=136：窗内 idx=0/1 → 追加 idx=2（127..136）', () {
    final out = appendDynamicLegs(units: [head, second], legs: [leg2Dyn]);
    expect(out.map((u) => u.idx).toList(), [0, 1, 2]);
    expect([out[2].x1, out[2].x2], [127, 136]);
    expect(out[2].low, closeTo(11.98, 1e-9));
    expect(out[2].high, closeTo(12.11, 1e-9));
  });

  // 002003 1m K0 idx=189 的真实形态：引擎 idx=2 是 162..189，腿 idx=2/3/4 = 127..136 / 136..162 / 162..179。
  final engine189 = bar(2, 162, 189, 11.86, 12.08, 11.86, 11.95, 189);
  final legA = bar(2, 127, 136, 11.98, 12.11, 11.98, 12.11, 136);
  final legB = bar(3, 136, 162, 12.11, 12.11, 11.86, 11.86, 162, dir: -1);
  final legC = bar(4, 162, 179, 11.86, 12.08, 11.86, 12.08, 190);

  test('K0 idx=189：引擎 idx=2（162..189）与腿编号冲突 → 以腿为准，时间单调、无重叠', () {
    final out = appendDynamicLegs(
      units: [head, second, engine189],
      legs: [legA, legB, legC],
    );
    expect(out.map((u) => u.idx).toList(), [0, 1, 2, 3, 4]);
    expect(out.map((u) => u.x1).toList(), [0, 104, 127, 136, 162],
        reason: 'x1 单调递增；引擎那根 162..189 被腿接管，不再排在 idx=2');
    expect(out.any((u) => u.x2 == 189), isFalse);
    expect([out[2].x1, out[2].x2], [127, 136]);
    expect([out[3].x1, out[3].x2], [136, 162]);
  });

  test('腿链提前中断：引擎 idx≥2 在整条腿链之后的单元保留（不丢后面）', () {
    final later = bar(5, 179, 185, 12.08, 12.10, 12.00, 12.05, 186);
    final out = appendDynamicLegs(
      units: [head, second, engine189, later],
      legs: [legA, legB],
    );
    // 腿链止于 162；引擎 162..189 起点不晚于链尾，丢弃；179..185 在链尾之后，保留。
    expect(out.map((u) => u.idx).toList(), [0, 1, 2, 3, 5]);
    expect(out.last.x1, 179);
  });

  test('链尾之后的引擎单元若 idx 与腿重复 → 丢弃，保证 idx 唯一', () {
    final dup = bar(3, 170, 175, 12.0, 12.05, 11.95, 12.0, 176);
    final out = appendDynamicLegs(
      units: [head, second, dup],
      legs: [legA, legB],
    );
    expect(out.map((u) => u.idx).toList(), [0, 1, 2, 3]);
    expect([out[3].x1, out[3].x2], [136, 162]);
  });

  test('没有可追加的腿：原样返回同一个列表', () {
    final units = [head, second];
    expect(identical(appendDynamicLegs(units: units, legs: const []), units),
        isTrue);
    final dup = bar(1, 104, 127, 12.33, 12.33, 11.98, 11.98, 127);
    expect(
        identical(appendDynamicLegs(units: units, legs: [dup]), units), isTrue,
        reason: '腿的 idx 不大于窗内最大 idx → 不追加');
    expect(appendDynamicLegs(units: const [], legs: [leg2Dyn]), isEmpty);
  });

  test('动态腿收盘随上一窗口最新一根 K，夹在高低内', () {
    final chain = [head, second, leg2Dyn];
    final out = followTailCloseOnLastLeg(chain, asOf: 136, tailClose: 12.07);
    expect(out.last.close, closeTo(12.07, 1e-9));
    expect(out.last.high, closeTo(12.11, 1e-9));
    expect(out.last.low, closeTo(11.98, 1e-9));
    expect([out.last.x1, out.last.x2], [127, 136]);
    expect(out.length, 3);
    expect(out[1].close, closeTo(11.98, 1e-9), reason: '其它单元不动');

    final up = followTailCloseOnLastLeg(chain, asOf: 136, tailClose: 13.0);
    expect(up.last.close, closeTo(12.11, 1e-9));
    final dn = followTailCloseOnLastLeg(chain, asOf: 136, tailClose: 11.0);
    expect(dn.last.close, closeTo(11.98, 1e-9));
  });

  test('定住的腿 / idx<2 / 没有 tailClose：不变', () {
    final fixedLeg = bar(2, 127, 136, 11.98, 12.11, 11.98, 12.11, 136);
    final chain = [head, second, fixedLeg];
    expect(identical(followTailCloseOnLastLeg(chain, asOf: 136, tailClose: 12.0), chain),
        isTrue,
        reason: 'confirmX<=asOf：已定住，收盘不随上层变');
    final dyn = [head, second, leg2Dyn];
    expect(identical(followTailCloseOnLastLeg(dyn, asOf: 136), dyn), isTrue);
    final onlyTwo = [head, bar(1, 104, 105, 12.33, 12.33, 12.08, 12.08, 106)];
    expect(identical(followTailCloseOnLastLeg(onlyTwo, asOf: 105, tailClose: 12.2), onlyTwo),
        isTrue,
        reason: 'idx=1 的收盘由 buildPreFirstSecondBar(close:) 处理，这里不碰');
    expect(followTailCloseOnLastLeg(const [], asOf: 1, tailClose: 1.0), isEmpty);
  });
}
