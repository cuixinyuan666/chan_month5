import 'dart:io';

import 'package:chan_kline/bridge/chan_bridge.dart';
import 'package:chan_kline/models/kline_bar.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/level_probe.dart';

/// 2026-11-25「展示轨首框已盖二元素章、但仍处首分型前」时的极点来源回归。
///
/// 当时的现场记录（K3 asOf=47、首框 0..30、框内极值 (4,10.47)，引擎确认链却把
/// 起点拖到 (30,10.41)）依赖那一版 `a_Data/test` 样本；仓库现在的三份默认样本
/// （custom.1m.csv 35 根、custom.ohlc.csv 5 根、20260710_test.txt 13 笔）都够不到
/// asOf=47 的该结构，那份样本已被替换，无法按原数值复现。
///
/// 这里改用入库 fixture 锁定同一机理，数据不再随 a_Data 变化：
/// `test/fixtures/002003_20040719_tick_320.csv`（002003 2004-07-19 分笔前 320 笔）。
///
/// 断言的事实：
///   - asOf=284：K3 首框 0..139 已盖 TOP 二元素章、仍在首分型前（beforeFirstStandardFx）；
///     框内最高 11.87 落在 bar139、最低 11.69 落在 bar8；
///   - 展示轨重放事件 TOP@230 的结构区间正是 0..139，与首框同源；
///   - 引擎确认链同一步只有 BOTTOM@137（结构区间 8..35），跟首框极值不是一回事，
///     说明连线极点必须取展示轨那条，不能被确认链改写成 8..35 的极点；
///   - asOf=47：K3 首框 0..47 仍是 UNKNOWN（未盖章），根本进不了该相位。
///
/// 说明：原注释里的 (4,10.47)/(30,10.41) 若要逐字钉死，需要找回那一版样本；
/// 拿到后把 fixture 换掉、把下面 asOf 与坐标改成对应值即可，断言结构不用动。
void main() {
  late List<KlineBar> bars;

  setUpAll(() {
    ChanBridge.instance.ensureInitialized();
    final raw = File('test/fixtures/002003_20040719_tick_320.csv').readAsStringSync();
    final rows = raw.trim().split('\n');
    bars = <KlineBar>[];
    for (var i = 1; i < rows.length; i++) {
      final p = rows[i].trim().split(',');
      if (p.length < 6) continue;
      bars.add(KlineBar(
        idx: bars.length,
        timeMs: 0,
        timeText: p[0],
        open: double.parse(p[1]),
        high: double.parse(p[2]),
        low: double.parse(p[3]),
        close: double.parse(p[4]),
        volume: double.parse(p[5]),
        amount: 0,
      ));
    }
  });

  LevelProbe probeAt(int asOf) {
    final bundle = ChanBridge.instance.buildKlineCombineBundle(
      bars.sublist(0, asOf + 1),
      truncationCheck: true,
      earlyDynamicUnit: true,
      preFirstHighHigh: true,
    );
    return LevelProbe(bars, bundle, asOf: asOf);
  }

  test('固定样本：K3 asOf=284 首框极值取展示轨（不是引擎确认链）', () {
    final probe = probeAt(284);
    final frames = probe.displayCombineFrames(3);
    expect(frames.length, 2, reason: 'K3 在 asOf=284 应是「首框 + 首框后的组」两帧');

    final head = frames.first;
    expect(head.x1, 0);
    expect(head.x2, 139);
    expect(head.fx, 'TOP', reason: '首框要已盖二元素章才进这条相位');
    expect(head.beforeFirstStandardFx, isTrue, reason: '仍处首分型前');

    // 首框极值：高点 11.87@139、低点 11.69@8
    expect(head.high, closeTo(11.87, 1e-9));
    expect(probe.poleIdxInFrame(head.x1, head.x2, useHigh: true), 139);
    expect(head.low, closeTo(11.69, 1e-9));
    expect(probe.poleIdxInFrame(head.x1, head.x2, useHigh: false), 8);

    // 展示轨重放事件与首框同源（结构区间 0..139）
    final disp = probe.displayJudgmentEvents[3] ?? const [];
    expect(disp, isNotEmpty, reason: '展示轨必须发射判断事件，否则极点会掉回确认链');
    final top = disp.firstWhere((e) => e.fx == 'TOP');
    expect(top.fractalX1, 0);
    expect(top.fractalX2, 139);

    // 引擎确认链这条在别的结构位置，取它就会把起点换成 8..35 一带
    final level = probe.bundle.levels.firstWhere((l) => l.level == 3);
    final used = level.confirms.where((c) => c.used).toList();
    expect(used, isNotEmpty);
    final firstUsed = used.first;
    expect(firstUsed.fx, 'BOTTOM');
    // 路线 A 包络口径（2026-12-25）：确认链结构区间右端与首框同到 139，
    // 但左端/极值仍不同（确认链 BOTTOM 8..139 极值 11.85/11.59 vs 首框 TOP 0..139 极值 11.87/11.69），
    // 不能用确认链极值替代展示轨首框极值。
    expect(firstUsed.fractalX2, head.x2,
        reason: '包络口径后确认链右端与首框同到 139');
    expect(firstUsed.fractalX1, 8);
    expect(firstUsed.fractalHigh, lessThan(head.high),
        reason: '确认链极值 11.85 不同于首框极值 11.87，两者不能混用');
    expect(firstUsed.fractalLow, lessThan(head.low));
  });

  test('固定样本：K3 asOf=47 首框仍未盖章，进不了展示轨极点相位', () {
    final probe = probeAt(47);
    final frames = probe.displayCombineFrames(3);
    expect(frames, hasLength(1));
    final head = frames.first;
    expect(head.x1, 0);
    expect(head.x2, 47);
    expect(head.fx, 'UNKNOWN');
    expect(head.beforeFirstStandardFx, isTrue);
    expect(probe.displayJudgmentEvents[3] ?? const [], isEmpty);
  });
}
