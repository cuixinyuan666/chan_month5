import 'dart:convert';
import 'dart:io';

/// GitHub 缓存云同步的本机设置（落盘 `.chan_cloud_cache_settings.json`）。
///
/// 只存开关、git proxy、上次结果这类界面状态；真正的上传/下载口径在
/// `lib/sync/cloud_cache_sync_service.dart`，仓库与分支固定为本工程当前分支。
class CloudCacheSettings {
  const CloudCacheSettings({
    this.enabled = true,
    this.proxy = '',
    this.lastSyncAt = '',
    this.lastSyncOk = false,
    this.lastSyncSummary = '',
  });

  /// 总开关：关则不自动上传、也不查云端。
  final bool enabled;

  /// git 走 GitHub 用的 HTTP proxy（如 `127.0.0.1:19828`）；空 = 用进程环境。
  final String proxy;

  final String lastSyncAt;
  final bool lastSyncOk;
  final String lastSyncSummary;

  bool get hasHistory => lastSyncAt.trim().isNotEmpty;

  CloudCacheSettings copyWith({
    bool? enabled,
    String? proxy,
    String? lastSyncAt,
    bool? lastSyncOk,
    String? lastSyncSummary,
  }) {
    return CloudCacheSettings(
      enabled: enabled ?? this.enabled,
      proxy: proxy ?? this.proxy,
      lastSyncAt: lastSyncAt ?? this.lastSyncAt,
      lastSyncOk: lastSyncOk ?? this.lastSyncOk,
      lastSyncSummary: lastSyncSummary ?? this.lastSyncSummary,
    );
  }

  factory CloudCacheSettings.fromJson(Map<String, dynamic>? json) {
    if (json == null) return const CloudCacheSettings();
    return CloudCacheSettings(
      enabled: json['enabled'] == true,
      proxy: (json['proxy'] as String?)?.trim() ?? '',
      lastSyncAt: (json['last_sync_at'] as String?)?.trim() ?? '',
      lastSyncOk: json['last_sync_ok'] == true,
      lastSyncSummary: (json['last_sync_summary'] as String?)?.trim() ?? '',
    );
  }

  Map<String, dynamic> toJson() => {
        'enabled': enabled,
        if (proxy.isNotEmpty) 'proxy': proxy,
        if (lastSyncAt.isNotEmpty) 'last_sync_at': lastSyncAt,
        'last_sync_ok': lastSyncOk,
        if (lastSyncSummary.isNotEmpty) 'last_sync_summary': lastSyncSummary,
      };
}

abstract final class CloudCacheSettingsStore {
  static String pathFor(String dataRoot) =>
      '$dataRoot${Platform.pathSeparator}.chan_cloud_cache_settings.json';

  static CloudCacheSettings load(String dataRoot) {
    try {
      final f = File(pathFor(dataRoot));
      if (!f.existsSync()) return const CloudCacheSettings();
      return CloudCacheSettings.fromJson(
        jsonDecode(f.readAsStringSync()) as Map<String, dynamic>,
      );
    } catch (_) {
      return const CloudCacheSettings();
    }
  }

  static Future<void> save(String dataRoot, CloudCacheSettings s) async {
    try {
      final f = File(pathFor(dataRoot));
      await f.parent.create(recursive: true);
      await f.writeAsString(jsonEncode(s.toJson()));
    } catch (_) {
      // 设置落盘失败不阻断主流程。
    }
  }
}
