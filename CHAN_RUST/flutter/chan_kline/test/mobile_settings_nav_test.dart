import 'package:chan_kline/ui/mobile/mobile_settings_nav.dart';
import 'package:chan_kline/ui/settings_home_panel.dart';
import 'package:chan_kline/ui/settings_panel_widgets.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('移动端设置三级导航：搜索、逐级进入与返回，390 宽无溢出', (tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    SettingsPanelTheme.androidNative = true;
    addTearDown(() => SettingsPanelTheme.androidNative = false);

    var index = 0;
    await tester.pumpWidget(
      MaterialApp(
        // 减少动态：极光背景静止，pumpAndSettle 不被无限动画拖住，
        // 同时覆盖系统减少动态路径。
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context).copyWith(disableAnimations: true),
          child: child!,
        ),
        home: Scaffold(
          body: StatefulBuilder(
            builder: (context, setState) => MobileSettingsDrillDown(
              index: index,
              onChanged: (i) => setState(() => index = i),
              sections: [
                SettingsDeskSection(
                  title: '行情',
                  railLabel: '行情',
                  icon: Icons.show_chart,
                  summary: '股票 000001 · 日线',
                  searchTerms: '股票 周期',
                  children: [
                    const SettingsGroupLabel('标的'),
                    SettingsSwitchRow(
                      label: '全量历史',
                      subtitle: '原生日线拉取全部历史',
                      value: true,
                      onChanged: (_) {},
                    ),
                    const SettingsLinkRow(
                      title: '数据与加载',
                      subtitle: '周期、股票与缓存',
                      icon: Icons.storage_rounded,
                      onTap: null,
                    ),
                    const SettingsCommitField(
                      label: '代码输入',
                      value: '000001',
                      hint: '6 位代码',
                      helper: '输入后回车确认',
                      enabled: true,
                      onSubmit: _noop,
                    ),
                  ],
                ),
                SettingsDeskSection(
                  title: '结构',
                  railLabel: '结构',
                  icon: Icons.account_tree_outlined,
                  summary: '首框 高高',
                  searchTerms: '截断 首框',
                  children: [
                    const SettingsGroupLabel('首框'),
                    SettingsChoiceCards<String>(
                      label: '首框',
                      value: '高高',
                      layout: SettingsChoiceLayout.grid,
                      onChanged: (_) {},
                      options: const [
                        SettingsChoiceOption(value: '高高', title: '高高'),
                        SettingsChoiceOption(value: '低低', title: '低低'),
                      ],
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('tech-aurora')), findsOneWidget);
    expect(find.byKey(const Key('mobile-settings-row-行情')), findsOneWidget);
    expect(find.byKey(const Key('mobile-settings-row-结构')), findsOneWidget);

    await tester.enterText(
      find.byKey(const Key('mobile-settings-search')),
      '结构',
    );
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('mobile-settings-row-行情')), findsNothing);
    expect(find.byKey(const Key('mobile-settings-row-结构')), findsOneWidget);
    await tester.tap(find.byTooltip('清除搜索'));
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const Key('mobile-settings-row-行情')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('mobile-settings-group-行情-0')), findsOneWidget);

    await tester.tap(find.byKey(const Key('mobile-settings-group-行情-0')));
    await tester.pumpAndSettle();
    expect(
      find.byKey(const Key('mobile-settings-sub-scroll-0')),
      findsOneWidget,
    );
    expect(find.text('全量历史'), findsOneWidget);

    await tester.tap(find.byKey(const Key('mobile-settings-back')));
    await tester.pumpAndSettle();
    expect(
      find.byKey(const Key('mobile-settings-group-scroll')),
      findsOneWidget,
    );

    await tester.tap(find.byKey(const Key('mobile-settings-back')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('mobile-settings-search')), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}

void _noop(String _) {}
