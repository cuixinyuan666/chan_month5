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

/// 「行情」页的两项获取设置（落盘 `.chan_market_settings.json`）。
class MarketSettings {
  const MarketSettings({
    this.mode = QuoteFetchMode.tick,
    this.firstNTicks = 0,
  });

  final QuoteFetchMode mode;

  /// 0 = 关闭；>0 = 忽略起止时间，从标的上市日起只取前 N 根分笔。
  final int firstNTicks;

  MarketSettings copyWith({QuoteFetchMode? mode, int? firstNTicks}) {
    return MarketSettings(
      mode: mode ?? this.mode,
      firstNTicks: firstNTicks ?? this.firstNTicks,
    );
  }

  factory MarketSettings.fromJson(Map<String, dynamic>? json) {
    if (json == null) return const MarketSettings();
    final n = json['first_n_ticks'];
    return MarketSettings(
      mode: json['mode'] == 'native'
          ? QuoteFetchMode.native
          : QuoteFetchMode.tick,
      firstNTicks: n is num && n >= 0 ? n.toInt() : 0,
    );
  }

  Map<String, dynamic> toJson() => {
        'mode': mode == QuoteFetchMode.native ? 'native' : 'tick',
        'first_n_ticks': firstNTicks,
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
