import '../bridge/chan_bridge.dart';
import '../models/float_shares.dart';
import '../models/kline_bar.dart';

/// 流通股本/换手率：按股票代码向 Rust 取「日期 → 流通股本」时间线，
/// 再给每根 K 线打上 `metrics['turnover_rate'] = 成交量(股) / 流通股本`。
///
/// * 成交量在股票口径统一为「手」，换手率 = volume × 100 / 流通股本；
/// * 日线直接按当日流通股本；分钟/多日线用当根成交量占股本的比例（同一日内相加
///   正好等于当日换手率，等价于把当日换手按成交量拆到各根）；
/// * `test` 股、分笔周期、无股本数据的代码不打标（筹码按无衰减处理）。
abstract final class FloatShareStore {
  static final Map<String, FloatSharesTimeline?> _memCache = {};

  static void clearMemory() => _memCache.clear();

  static FloatSharesTimeline? _timeline({
    required String dataRoot,
    required String code,
    bool refresh = false,
  }) {
    final key = '$dataRoot|$code';
    if (!refresh && _memCache.containsKey(key)) return _memCache[key];
    try {
      final raw = ChanBridge.instance.loadFloatShares(
        dataRoot: dataRoot.isEmpty ? null : dataRoot,
        code: code,
        refresh: refresh,
      );
      final tl = raw == null ? null : FloatSharesTimeline.fromJson(raw);
      _memCache[key] = (tl != null && tl.latestFloatShares > 0) ? tl : null;
      return _memCache[key];
    } catch (_) {
      _memCache[key] = null;
      return null;
    }
  }

  /// 给 K 线补 `metrics['turnover_rate']`。失败/无数据时原样返回。
  static List<KlineBar> attachTurnover(
    List<KlineBar> bars, {
    required String code,
    required String dataRoot,
    required String period,
    bool refresh = false,
  }) {
    if (bars.isEmpty || code == 'test' || period == 'tick') return bars;
    if (!RegExp(r'^\d{6}$').hasMatch(code)) return bars;
    final tl = _timeline(dataRoot: dataRoot, code: code, refresh: refresh);
    if (tl == null) return bars;

    final out = <KlineBar>[];
    for (final b in bars) {
      final date8 = _date8Of(b);
      if (date8 == null) {
        out.add(b);
        continue;
      }
      final shares = tl.floatSharesAt(date8);
      if (!(shares > 0)) {
        out.add(b);
        continue;
      }
      var tr = (b.volume * 100.0) / shares;
      if (!tr.isFinite || tr < 0) {
        out.add(b);
        continue;
      }
      // 防止脏数据把衰减系数推到负值；真实日换手极少接近 100%。
      if (tr > 0.999) tr = 0.999;
      final metrics = Map<String, dynamic>.from(b.metrics);
      metrics['turnover_rate'] = tr;
      out.add(KlineBar(
        idx: b.idx,
        timeMs: b.timeMs,
        timeText: b.timeText,
        open: b.open,
        high: b.high,
        low: b.low,
        close: b.close,
        volume: b.volume,
        amount: b.amount,
        metrics: metrics,
      ));
    }
    return out;
  }

  static int? _date8Of(KlineBar b) {
    final m = RegExp(r'^\s*(\d{4})[/-](\d{1,2})[/-](\d{1,2})')
        .firstMatch(b.timeText);
    if (m != null) {
      final y = int.parse(m.group(1)!);
      final mo = int.parse(m.group(2)!);
      final d = int.parse(m.group(3)!);
      if (mo >= 1 && mo <= 12 && d >= 1 && d <= 31) {
        return y * 10000 + mo * 100 + d;
      }
    }
    if (b.timeMs > 0) {
      final dt = DateTime.fromMillisecondsSinceEpoch(b.timeMs);
      return dt.year * 10000 + dt.month * 100 + dt.day;
    }
    return null;
  }
}
