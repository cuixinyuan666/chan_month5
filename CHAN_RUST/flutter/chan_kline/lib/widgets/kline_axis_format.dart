import 'dart:math' as math;

import '../models/kline_bar.dart';

/// X 轴时间标签精度：日线及以上只看日期，分钟级到时分，秒级到时分秒。
enum KlineAxisGranularity { date, minute, second }

class _AxisTimeParts {
  const _AxisTimeParts(
    this.year,
    this.month,
    this.day,
    this.hour,
    this.minute,
    this.second,
  );

  final int year;
  final int month;
  final int day;
  final int hour;
  final int minute;
  final int second;
}

/// X 轴时间标签格式化。
class KlineAxisFormat {
  static final RegExp _timePattern = RegExp(
    r'^(\d{4})[/-](\d{1,2})[/-](\d{1,2})(?:[ T](\d{1,2}):(\d{1,2})(?::(\d{1,2}))?)?',
  );

  /// 是否分钟级行情（time_text 含时分）。
  static bool isMinuteLike(Iterable<KlineBar> bars) {
    for (final b in bars) {
      if (b.timeText.contains(':')) return true;
    }
    return false;
  }

  /// 是否含秒（分笔 tick 合成时间）。
  static bool isSecondLike(Iterable<KlineBar> bars) {
    for (final b in bars) {
      final t = b.timeText.trim();
      // YYYY/MM/DD HH:MM:SS → 至少两处冒号
      if (':'.allMatches(t).length >= 2) return true;
    }
    return false;
  }

  /// 对齐 a_replay toDateLabel：分笔→到秒；分钟→到分；日线→日期。
  static String xLabel(
    String timeText, {
    required bool minuteLike,
    bool secondLike = false,
  }) {
    final text = timeText.trim();
    if (text.isEmpty) return '-';
    if (secondLike || (minuteLike && ':'.allMatches(text).length >= 2)) {
      return text.length >= 19 ? text.substring(0, 19) : text;
    }
    if (minuteLike) {
      return text.length >= 16 ? text.substring(0, 16) : text;
    }
    return text.length >= 10 ? text.substring(0, 10) : text;
  }

  /// X 轴展示粒度跟随当前周期：分笔/秒周期到秒，分钟/小时周期到分，其余到日。
  static KlineAxisGranularity xAxisGranularity(
    String period, {
    Iterable<KlineBar>? bars,
  }) {
    final p = period.trim().toLowerCase();
    if (p == 'tick' || RegExp(r'^\d+(s|sec|secs)$').hasMatch(p)) {
      return KlineAxisGranularity.second;
    }
    if (RegExp(r'^\d+(m|min|mins|h)$').hasMatch(p)) {
      return KlineAxisGranularity.minute;
    }
    if (RegExp(r'^\d+(d|w|wk|mon|y)$').hasMatch(p)) {
      return KlineAxisGranularity.date;
    }
    // 未知周期兜底：按 timeText 是否含时间/秒判断（仅兜底，不让日线 15:00 冒充分钟）。
    if (bars != null) {
      if (isSecondLike(bars)) return KlineAxisGranularity.second;
      if (isMinuteLike(bars)) return KlineAxisGranularity.minute;
    }
    return KlineAxisGranularity.date;
  }

  static _AxisTimeParts? _parseAxisTime(String timeText) {
    final m = _timePattern.firstMatch(timeText.trim());
    if (m == null) return null;
    final y = int.tryParse(m.group(1) ?? '');
    final mo = int.tryParse(m.group(2) ?? '');
    final d = int.tryParse(m.group(3) ?? '');
    if (y == null || mo == null || d == null) return null;
    return _AxisTimeParts(
      y,
      mo,
      d,
      int.tryParse(m.group(4) ?? '') ?? 0,
      int.tryParse(m.group(5) ?? '') ?? 0,
      int.tryParse(m.group(6) ?? '') ?? 0,
    );
  }

  static String _p2(int v) => v.toString().padLeft(2, '0');

  static String _timePart(_AxisTimeParts p, KlineAxisGranularity g) {
    if (g == KlineAxisGranularity.date) return '';
    final hm = '${_p2(p.hour)}:${_p2(p.minute)}';
    return g == KlineAxisGranularity.second ? '$hm:${_p2(p.second)}' : hm;
  }

  static String _fullAxisLabel(_AxisTimeParts p, KlineAxisGranularity g) {
    final date =
        '${p.year.toString().padLeft(4, '0')}/${_p2(p.month)}/${_p2(p.day)}';
    final time = _timePart(p, g);
    return time.isEmpty ? date : '$date $time';
  }

  /// X 轴刻度标签：仅展示与上一个刻度不同的时间部分。
  ///
  /// - 首个刻度：按周期展示完整日期（分钟/秒周期附带时分/秒）；
  /// - 跨年：`YYYY/MM/DD`；同年跨月：`MM/DD`；同月跨日：`DD`；
  /// - 同日：只展示时间部分（分钟周期 `HH:mm`，秒级周期 `HH:mm:ss`）。
  static List<String> xAxisLabels(
    List<String> timeTexts, {
    required String period,
    Iterable<KlineBar>? bars,
  }) {
    final g = xAxisGranularity(period, bars: bars);
    final out = <String>[];
    _AxisTimeParts? prev;
    for (final raw in timeTexts) {
      final text = raw.trim();
      final cur = _parseAxisTime(text);
      if (cur == null) {
        out.add(
          xLabel(
            text,
            minuteLike: g != KlineAxisGranularity.date,
            secondLike: g == KlineAxisGranularity.second,
          ),
        );
        continue;
      }
      final String label;
      if (prev == null) {
        label = _fullAxisLabel(cur, g);
      } else if (cur.year != prev.year) {
        label = _fullAxisLabel(cur, g);
      } else {
        final time = _timePart(cur, g);
        String date;
        if (cur.month != prev.month) {
          date = '${_p2(cur.month)}/${_p2(cur.day)}';
        } else if (cur.day != prev.day) {
          date = _p2(cur.day);
        } else if (g == KlineAxisGranularity.date) {
          date = _p2(cur.day);
        } else {
          date = '';
        }
        if (date.isEmpty) {
          label = time;
        } else if (time.isEmpty) {
          label = date;
        } else {
          label = '$date $time';
        }
      }
      out.add(label);
      prev = cur;
    }
    return out;
  }

  /// 视窗内 X 轴刻度间隔（根数），随缩放自动疏密。
  static int xTickInterval(double plotW, double span, String sampleLabel) {
    final approxW = math.max(36.0, sampleLabel.length * 6.2 + 8);
    final perBarPx = plotW / math.max(1, span);
    return math.max(1, (approxW / math.max(1, perBarPx)).ceil());
  }
}
