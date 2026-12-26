import 'dart:math' as math;
import 'package:chan_kline/bridge/chan_bridge.dart';
import 'package:chan_kline/models/kline_bar.dart';
import 'package:chan_kline/models/level_models.dart';
import 'package:chan_kline/models/kline_combine_bundle.dart';
import 'package:flutter_test/flutter_test.dart';

List<KlineBar> genBars(int n, {int seed0 = 20261221}) {
  var seed = seed0;
  double rnd() { seed = (1103515245 * seed + 12345) & 0x7fffffff; return seed / 0x7fffffff; }
  var price = 10.0; final out = <KlineBar>[];
  for (var i = 0; i < n; i++) {
    final open = price;
    final mv = math.sin(i / 37.0) * 0.0025 + math.sin(i / 211.0) * 0.004 + (rnd() - 0.5) * 0.045;
    var close = open * (1.0 + mv); if (close < 0.8) close = 0.8;
    final hi = (open > close ? open : close) * (1.0 + rnd() * 0.012);
    final lo = (open < close ? open : close) * (1.0 - rnd() * 0.012);
    final vol = 10000.0 + rnd() * 90000.0 + (i % 17) * 1000.0;
    double r(double x) => (x * 1000.0).round() / 1000.0;
    out.add(KlineBar(idx: i, timeMs: 1704067200000 + i * 86400000, timeText: '2024/01/01 15:00', open: r(open), high: r(hi), low: r(lo), close: r(close), volume: vol.roundToDouble(), amount: (vol * close).roundToDouble(), metrics: const {}));
    price = close;
  }
  return out;
}
String lvSig(LevelBundle l) => '${l.level}|${l.confirms.length}|${l.segments.length}|${l.unitBars.length}|${l.combineFrames.length}|${l.zsFrames.length}|${l.buy1Frames.length}|${l.sell1Frames.length}|${l.buy2Frames.length}|${l.sell2Frames.length}|${l.buyNFrames.length}|${l.sellNFrames.length}|${l.bsVerdictFrames.length}|${l.firstDir}|${l.firstDirX}|${l.segmentPolicy}|${l.activeUnit?.idx},${l.activeUnit?.x1},${l.activeUnit?.x2},${l.activeUnit?.dir},${l.activeUnit?.open},${l.activeUnit?.high},${l.activeUnit?.low},${l.activeUnit?.close},${l.activeUnit?.volume},${l.activeUnit?.confirmX}|${l.pendingUnit?.idx}';
String featSig(dynamic f) => '${f.idx}|${f.weekday}|${f.mergeInnerSeq}|${f.mergeCount}|${f.mergeBoxSeq}|${f.combineFx}|${f.combineHigh}|${f.combineLow}|${f.fractalPeakDist}|${f.k1Idx}|${f.k1MergeInnerSeq}|${f.k1MergeCount}|${f.k1Open}|${f.k1High}|${f.k1Low}|${f.k1Close}|${f.k1Volume}|${f.k1CombineHigh}|${f.k1CombineLow}|${f.k1CombineFx}|${f.levels.length}|${f.zsHits.length}|${f.bs1Hits.length}';
String sig(KlineCombineBundle b) {
  final buf = StringBuffer();
  buf.write('n=${b.barFeatures.length}|fr=${b.frames.length}|k0c=${b.k0Confirms.length}|k0l=${b.k0Lines.length}|k1a=${b.k1Analysis.k1Confirms.length},${b.k1Analysis.k1Lines.length},${b.k1Analysis.barSubSnapshots.length},${b.k1Analysis.buildingSegDir},${b.k1Analysis.firstSegDir}|k1b=${b.k1Bars.length}|k1cf=${b.k1CombineFrames.length}|pol=${b.defaultK0Policy}|${b.defaultSegmentPolicies.join(",")}|ls=${b.levelSegments.map((x)=>x.length).join(",")}|vu=${b.levelVirtualUnits.map((x)=>x.length).join(",")}|zs=${b.zsK0Frames.length}|b1=${b.buy1K0Frames.length}|s1=${b.sell1K0Frames.length}|b2=${b.buy2K0Frames.length}|s2=${b.sell2K0Frames.length}|bn=${b.buyNK0Frames.length}|sn=${b.sellNK0Frames.length}|bs=${b.bsVerdictK0Frames.length}|');
  for (final l in b.levels) { buf.write('[${lvSig(l)}]'); }
  // full barFeatures string compare (all 120)
  if (b.barFeatures.isNotEmpty) {
    buf.write('|fl=${featSig(b.barFeatures.first)}|ll=${featSig(b.barFeatures.last)}');
    buf.write('|hs=${featSig(b.barFeatures[b.barFeatures.length ~/ 2])}');
  }
  return buf.toString();
}
void main() {
  test('sparse dart parity', () {
    final bars = genBars(120);
    final fullSess = ChanPipelineSession.create(preferDelta: false);
    final sparseSess = ChanPipelineSession.create(preferDelta: true);
    addTearDown(() { fullSess.dispose(); sparseSess.dispose(); });
    for (var i = 0; i < bars.length; i++) {
      final visible = bars.sublist(0, i + 1);
      final f = fullSess.syncTo(visible);
      final s = sparseSess.syncTo(visible);
      expect(sig(s), sig(f), reason: 'step $i mismatch\nS=${sig(s)}\nF=${sig(f)}');
      // all features from step 0..i compare via session cache as well
      expect(s.barFeatures.map(featSig).join('/'), f.barFeatures.map(featSig).join('/'), reason: 'step $i features');
    }
    print('SPARSE DART PARITY OK');
  }, timeout: const Timeout(Duration(minutes: 2)));
}
