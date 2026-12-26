import 'package:flutter/services.dart';

/// 金属质感提示音（原生 MethodChannel 合成，零音频文件、零第三方依赖）。
/// 切轮盘扇区 / 滑出执行时各响一次。
abstract final class MetalSfx {
  static const MethodChannel _ch = MethodChannel('com.chan.chan_kline/sfx');

  /// 切扇区：轻、短。
  static void tick() {
    _play('playMetalTick');
  }

  /// 滑出执行：亮、略长。
  static void confirm() {
    _play('playMetalConfirm');
  }

  static void _play(String method) {
    // 音效是反馈，失败静默即可，绝不影响手势逻辑。
    _ch.invokeMethod<void>(method).catchError((_) {});
  }
}
