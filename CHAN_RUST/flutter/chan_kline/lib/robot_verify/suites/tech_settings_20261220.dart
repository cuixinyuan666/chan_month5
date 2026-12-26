/// 安卓设置科技风专项套件（2026-12-20）。
///
/// 适配本轮改动：设置外壳去五色糖果轮换、青蓝渐变+灰阶、玻璃卡；
/// 共性组件安卓分支（底部玻璃选择器/滚轮时间/分段控制器/辉光开关），
/// v2 动态层：极光流光背景/液态分段/流体开关/3D滚轮/弹性抽屉。
/// 桌面分支保持原组件。widget 行为由 tech_settings_controls_test 覆盖，
/// in-process 断言科技风 token 与分流开关默认值。
import 'package:flutter/material.dart';

import 'package:chan_kline/ui/mobile/tech_controls.dart';
import 'package:chan_kline/ui/settings_panel_widgets.dart';

import '../robot_verify_flutter_test.dart';
import '../robot_verify_model.dart';

const String kTechSettings20261220SuiteId = 'tech_settings_20261220';

Future<RobotVerifyPhase> runTechSettingsFlutterTestPhase({
  required String klineRoot,
}) {
  return runFlutterTestJsonPhase(
    phaseId: 'flutter_test_tech_settings',
    workingDirectory: klineRoot,
    testPathArgs: [
      'test/tech_settings_controls_test.dart',
      'test/mobile_settings_nav_test.dart',
    ],
  );
}

Future<RobotVerifyPhase> runTechSettingsInProcessPhase() async {
  const phaseId = 'inprocess_tech_settings';
  final checks = <Map<String, Object?>>[];
  void check(String id, bool ok, Map<String, Object?> data) {
    checks.add({'id': id, 'ok': ok, ...data});
  }

  check(
    'gradient_cyan_blue',
    TechPalette.gradient.colors.first == const Color(0xFF2FE6D8) &&
        TechPalette.gradient.colors.last == const Color(0xFF6C8CFF),
    const {},
  );
  final glass = TechPalette.glassCard();
  check(
    'glass_card_decoration',
    glass.gradient != null && glass.border != null && glass.boxShadow != null,
    const {},
  );
  check('mono_font_token', TechPalette.mono == 'monospace', const {});
  check(
    'aurora_slow_period',
    TechMotion.auroraPeriod >= const Duration(seconds: 8),
    {'auroraPeriodMs': TechMotion.auroraPeriod.inMilliseconds},
  );
  check(
    'interaction_motion_bounded',
    TechMotion.entrance <= const Duration(milliseconds: 450) &&
        TechMotion.sheetEntrance <= const Duration(milliseconds: 450),
    const {},
  );
  check(
    'spring_underdamped_for_liquid',
    TechMotion.spring.damping * TechMotion.spring.damping <
        4 * TechMotion.spring.mass * TechMotion.spring.stiffness,
    const {},
  );
  // 分流开关默认关 = 桌面原组件；安卓抽屉打开时由 SettingsHomePanel 置 true。
  check(
    'android_native_default_off',
    SettingsPanelTheme.androidNative == false,
    {'androidNative': SettingsPanelTheme.androidNative},
  );

  final failed = <String>[
    for (final c in checks)
      if (c['ok'] != true) c['id'] as String,
  ];
  return RobotVerifyPhase(
    id: phaseId,
    ok: failed.isEmpty,
    details: {'checks': checks, 'failed': failed},
  );
}

Future<List<RobotVerifyPhase>> runTechSettings20261220Phases({
  required String klineRoot,
  bool skipFlutterTest = false,
}) async {
  return [
    if (!skipFlutterTest)
      await runTechSettingsFlutterTestPhase(klineRoot: klineRoot),
    await runTechSettingsInProcessPhase(),
  ];
}
