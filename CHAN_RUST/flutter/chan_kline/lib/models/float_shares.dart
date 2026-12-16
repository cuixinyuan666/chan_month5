/// 流通股本时间线（Rust `chan_load_float_shares` 返回的 JSON 映射）。
class FloatSharePoint {
  const FloatSharePoint({required this.date, required this.floatShares});

  /// YYYYMMDD（当日生效）
  final int date;
  /// 流通股本（股）
  final double floatShares;

  factory FloatSharePoint.fromJson(Map<String, dynamic> json) {
    return FloatSharePoint(
      date: (json['date'] as num?)?.toInt() ?? 0,
      floatShares: (json['float_shares'] as num?)?.toDouble() ?? 0.0,
    );
  }
}

class FloatSharesTimeline {
  const FloatSharesTimeline({
    required this.code,
    required this.fetchedAt,
    required this.latestFloatShares,
    required this.latestTotalShares,
    required this.initialFloatShares,
    required this.timeline,
  });

  final String code;
  final int fetchedAt;
  final double latestFloatShares;
  final double latestTotalShares;
  final double initialFloatShares;
  final List<FloatSharePoint> timeline;

  factory FloatSharesTimeline.fromJson(Map<String, dynamic> json) {
    final raw = json['timeline'];
    return FloatSharesTimeline(
      code: json['code']?.toString() ?? '',
      fetchedAt: (json['fetched_at'] as num?)?.toInt() ?? 0,
      latestFloatShares:
          (json['latest_float_shares'] as num?)?.toDouble() ?? 0.0,
      latestTotalShares:
          (json['latest_total_shares'] as num?)?.toDouble() ?? 0.0,
      initialFloatShares:
          (json['initial_float_shares'] as num?)?.toDouble() ?? 0.0,
      timeline: raw is List
          ? raw
              .whereType<Map>()
              .map((e) =>
                  FloatSharePoint.fromJson(Map<String, dynamic>.from(e)))
              .toList()
          : const [],
    );
  }

  /// 某交易日（YYYYMMDD）生效的流通股本（股）。
  double floatSharesAt(int date8) {
    if (timeline.isEmpty) return latestFloatShares;
    if (date8 < timeline.first.date) {
      return initialFloatShares > 0
          ? initialFloatShares
          : timeline.first.floatShares;
    }
    var lo = 0;
    var hi = timeline.length;
    while (lo < hi) {
      final mid = (lo + hi) >> 1;
      if (timeline[mid].date <= date8) {
        lo = mid + 1;
      } else {
        hi = mid;
      }
    }
    final v = timeline[(lo - 1).clamp(0, timeline.length - 1)].floatShares;
    return v > 0 ? v : latestFloatShares;
  }
}
