import 'dart:convert';
import 'dart:io';

/// App「行情」页最后一次**成功加载**的 股票 + 周期 + 区间（含模式/前N/全量）。
/// 一旦落盘即视为「默认数据」：下次启动优先按它加载，缺失才回落到硬编码默认。
///
/// 落盘：`<dataRoot>/.default_quote.json`（与 a_Data 同目录，跨平台稳定）。
class DefaultQuote {
  const DefaultQuote({
    required this.code,
    required this.period,
    required this.begin,
    required this.end,
    this.mode = 'native',
    this.firstNTicks = 0,
    this.firstNBars = 0,
    this.fullHistory = false,
    this.cachePath,
    this.updatedAt,
    this.actualBegin,
    this.actualEnd,
  });

  /// 标的代码（含 `test`）。
  final String code;

  /// 周期键：tick / 1m / 5m / 1d / 1w …（与 `_periods` 一致）。
  final String period;

  /// 加载起始时间，格式 `YYYY/MM/DD HH:mm:ss`。
  final String begin;

  /// 加载截止时间，格式 `YYYY/MM/DD HH:mm:ss`。
  final String end;

  /// 行情获取模式：tick / native。
  final String mode;

  /// 上市日起前 N 根分笔（0 = 关闭）。
  final int firstNTicks;

  /// 上市日起前 N 根原生 K 线（0 = 关闭）。
  final int firstNBars;

  /// 原生直拉 + 日线的全量模式。
  final bool fullHistory;

  /// 最近一次缓存副本的绝对路径；`test` 不写缓存时为 null。
  final String? cachePath;

  /// 记录更新时间（ISO8601 文本）。
  final String? updatedAt;

  /// 本次实际加载到的首根/末根 K 线时间（用于一致性核对；旧记录可能为空）。
  final String? actualBegin;
  final String? actualEnd;

  DefaultQuote copyWith({
    String? code,
    String? period,
    String? begin,
    String? end,
    String? mode,
    int? firstNTicks,
    int? firstNBars,
    bool? fullHistory,
    String? cachePath,
    String? updatedAt,
    String? actualBegin,
    String? actualEnd,
  }) {
    return DefaultQuote(
      code: code ?? this.code,
      period: period ?? this.period,
      begin: begin ?? this.begin,
      end: end ?? this.end,
      mode: mode ?? this.mode,
      firstNTicks: firstNTicks ?? this.firstNTicks,
      firstNBars: firstNBars ?? this.firstNBars,
      fullHistory: fullHistory ?? this.fullHistory,
      cachePath: cachePath ?? this.cachePath,
      updatedAt: updatedAt ?? this.updatedAt,
      actualBegin: actualBegin ?? this.actualBegin,
      actualEnd: actualEnd ?? this.actualEnd,
    );
  }

  factory DefaultQuote.fromJson(Map<String, dynamic> json) {
    final n = json['first_n_ticks'];
    final b = json['first_n_bars'];
    final full = json['full_history'];
    return DefaultQuote(
      code: (json['code'] as String? ?? '').trim(),
      period: (json['period'] as String? ?? '').trim(),
      begin: (json['begin'] as String? ?? '').trim(),
      end: (json['end'] as String? ?? '').trim(),
      mode: json['mode'] == 'tick' ? 'tick' : 'native',
      firstNTicks: n is num && n >= 0 ? n.toInt() : 0,
      firstNBars: b is num && b >= 0 ? b.toInt() : 0,
      fullHistory: full is bool ? full : false,
      cachePath: (json['cache_path'] as String?)?.trim().isEmpty ?? true
          ? null
          : _cleanCachePath((json['cache_path'] as String).trim()),
      updatedAt: (json['updated_at'] as String?)?.trim().isEmpty ?? true
          ? null
          : (json['updated_at'] as String).trim(),
      actualBegin: (json['actual_begin'] as String?)?.trim().isEmpty ?? true
          ? null
          : (json['actual_begin'] as String).trim(),
      actualEnd: (json['actual_end'] as String?)?.trim().isEmpty ?? true
          ? null
          : (json['actual_end'] as String).trim(),
    );
  }

  Map<String, dynamic> toJson() => {
        'code': code,
        'period': period,
        'begin': begin,
        'end': end,
        'mode': mode,
        'first_n_ticks': firstNTicks,
        'first_n_bars': firstNBars,
        'full_history': fullHistory,
        if (cachePath != null) 'cache_path': cachePath,
        if (updatedAt != null) 'updated_at': updatedAt,
        if (actualBegin != null) 'actual_begin': actualBegin,
        if (actualEnd != null) 'actual_end': actualEnd,
      };

  /// 是否可用于启动加载（code/period/起止都齐全）。
  bool get isUsable =>
      code.isNotEmpty &&
      period.isNotEmpty &&
      begin.isNotEmpty &&
      end.isNotEmpty;

  /// 旧版默认区间（2024 全年）快照识别：用于启动时迁移历史默认配置。
  bool get isLegacy2024DefaultRange =>
      begin.startsWith('2024/01/01 09:30') &&
      (end.startsWith('2024/12/31 15:00') || !fullHistory);

  /// 旧记录可能残留 Windows `\\?\` 长路径前缀：读入即去掉。
  static String _cleanCachePath(String p) {
    if (Platform.isWindows && p.startsWith(r'\\?\')) return p.substring(4);
    return p;
  }
}

abstract final class DefaultQuoteStore {
  static String pathFor(String dataRoot) =>
      '$dataRoot${Platform.pathSeparator}.default_quote.json';

  static Future<DefaultQuote?> load(String dataRoot) async {
    if (dataRoot.isEmpty) return null;
    try {
      final f = File(pathFor(dataRoot));
      if (!await f.exists()) return null;
      final obj = jsonDecode(await f.readAsString());
      if (obj is! Map) return null;
      final q = DefaultQuote.fromJson(Map<String, dynamic>.from(obj));
      return q.isUsable ? q : null;
    } catch (_) {
      return null;
    }
  }

  static Future<bool> save(String dataRoot, DefaultQuote q) async {
    if (dataRoot.isEmpty || !q.isUsable) return false;
    try {
      final f = File(pathFor(dataRoot));
      await f.parent.create(recursive: true);
      await f.writeAsString(
        const JsonEncoder.withIndent('  ').convert(q.toJson()),
      );
      return true;
    } catch (_) {
      return false;
    }
  }

  static Future<void> clear(String dataRoot) async {
    if (dataRoot.isEmpty) return;
    try {
      final f = File(pathFor(dataRoot));
      if (await f.exists()) await f.delete();
    } catch (_) {}
  }
}
