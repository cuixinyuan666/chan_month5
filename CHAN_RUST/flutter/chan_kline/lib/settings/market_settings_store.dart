import 'dart:convert';
import 'dart:io';

// MARKET_PATCH_20261208

/// 行情获取模式。
enum QuoteFetchMode {
  /// 默认：分笔聚合出各周期（分笔 → 1m → 日 / 周 / 月…）。
  tick,

  /// 直拉通达信原生 K 线（日 / 周 / 月 / 季 / 年 / 分钟）；分笔周期仍走分笔。
  native,
}

/// 「行情」页的获取设置（落盘 `.chan_market_settings.json`）。
class MarketSettings {
  const MarketSettings({
    this.mode = QuoteFetchMode.native,
    this.firstNTicks = 0,
    this.firstNBars = 0,
    this.fullHistory = true,
  });

  final QuoteFetchMode mode;

  /// 0 = 关闭；>0 = 忽略起止时间，从标的上市日起只取前 N 根分笔。
  final int firstNTicks;

  /// 0 = 关闭；>0 = 忽略起止时间，从标的上市日起只取前 N 根原生 K 线。
  final int firstNBars;

  /// 原生直拉 + 日线：一次性拉取上市日至最新的全部日 K。
  final bool fullHistory;

  MarketSettings copyWith({
    QuoteFetchMode? mode,
    int? firstNTicks,
    int? firstNBars,
    bool? fullHistory,
  }) {
    return MarketSettings(
      mode: mode ?? this.mode,
      firstNTicks: firstNTicks ?? this.firstNTicks,
      firstNBars: firstNBars ?? this.firstNBars,
      fullHistory: fullHistory ?? this.fullHistory,
    );
  }

  factory MarketSettings.fromJson(Map<String, dynamic>? json) {
    if (json == null) return const MarketSettings();
    final n = json['first_n_ticks'];
    final b = json['first_n_bars'];
    final full = json['full_history'];
    return MarketSettings(
      mode: json['mode'] == 'tick' ? QuoteFetchMode.tick : QuoteFetchMode.native,
      firstNTicks: n is num && n >= 0 ? n.toInt() : 0,
      firstNBars: b is num && b >= 0 ? b.toInt() : 0,
      fullHistory: full is bool ? full : true,
    );
  }

  Map<String, dynamic> toJson() => {
        'mode': mode == QuoteFetchMode.native ? 'native' : 'tick',
        'first_n_ticks': firstNTicks,
        'first_n_bars': firstNBars,
        'full_history': fullHistory,
      };
}

abstract final class MarketSettingsStore {
  static String get _path {
    final base = Directory.current.path;
    return '$base${Platform.pathSeparator}.chan_market_settings.json';
  }

  static Future<MarketSettings> load() async {
    try {
      final f = File(_path);
      if (!await f.exists()) return const MarketSettings();
      final obj = jsonDecode(await f.readAsString());
      if (obj is Map) {
        return MarketSettings.fromJson(Map<String, dynamic>.from(obj));
      }
    } catch (_) {}
    return const MarketSettings();
  }

  static Future<void> save(MarketSettings cfg) async {
    try {
      await File(_path).writeAsString(
        const JsonEncoder.withIndent('  ').convert(cfg.toJson()),
      );
    } catch (_) {}
  }
}
