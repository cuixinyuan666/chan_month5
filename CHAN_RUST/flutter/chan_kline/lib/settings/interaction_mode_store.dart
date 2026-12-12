import 'dart:convert';
import 'dart:io';

import 'package:path_provider/path_provider.dart';

/// 安卓/Windows 交互模式：默认跟随系统，可手动覆盖。
abstract final class InteractionModeStore {
  static const _fileName = '.chan_interaction_mode.json';

  /// null = 自动（Android 用安卓逻辑，其它用桌面逻辑）
  static bool? _manualAndroidLogic;

  /// 播放间隔（毫秒/根）：越小越快、越大越慢。
  /// 最快 240ms/根（即旧版 0.5× 那档），最慢 10000ms/根（约 10 秒一根）。
  static double _playIntervalMs = 1000;

  static const double playIntervalMsMin = 240;
  static const double playIntervalMsMax = 10000;

  static bool? get manualOverride => _manualAndroidLogic;

  static double get playIntervalMs => _playIntervalMs;

  static double clampPlayIntervalMs(double v) =>
      v.clamp(playIntervalMsMin, playIntervalMsMax).toDouble();

  static Future<void> load() async {
    try {
      final f = await _file();
      if (!await f.exists()) return;
      final obj = jsonDecode(await f.readAsString());
      if (obj is! Map) return;
      final v = obj['useAndroidLogic'];
      if (v == null) {
        _manualAndroidLogic = null;
      } else {
        _manualAndroidLogic = v == true;
      }
      final iv = obj['play_interval_ms'];
      if (iv is num) {
        _playIntervalMs = clampPlayIntervalMs(iv.toDouble());
      }
    } catch (_) {}
  }

  static Future<void> savePlayIntervalMs(double intervalMs) async {
    _playIntervalMs = clampPlayIntervalMs(intervalMs);
    try {
      final f = await _file();
      final map = <String, dynamic>{
        if (_manualAndroidLogic != null) 'useAndroidLogic': _manualAndroidLogic,
        'play_interval_ms': _playIntervalMs,
      };
      await f.writeAsString(
        const JsonEncoder.withIndent('  ').convert(map),
      );
    } catch (_) {}
  }

  static Future<void> saveManualOverride(bool? useAndroidLogic) async {
    _manualAndroidLogic = useAndroidLogic;
    try {
      final f = await _file();
      final map = <String, dynamic>{
        if (useAndroidLogic != null) 'useAndroidLogic': useAndroidLogic,
        'play_interval_ms': _playIntervalMs,
      };
      await f.writeAsString(
        const JsonEncoder.withIndent('  ').convert(map),
      );
    } catch (_) {}
  }

  /// 是否走安卓交互壳层与手势（mobileLayout）。
  static bool resolveUseAndroidLogic() {
    final manual = _manualAndroidLogic;
    if (manual != null) return manual;
    return Platform.isAndroid;
  }

  static Future<File> _file() async {
    final base = await getApplicationSupportDirectory();
    return File('${base.path}${Platform.pathSeparator}$_fileName');
  }
}
