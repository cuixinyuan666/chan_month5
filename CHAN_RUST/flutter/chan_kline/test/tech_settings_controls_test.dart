
import 'package:chan_kline/theme/app_palette.dart';
import 'package:chan_kline/ui/mobile/tech_controls.dart';
import 'package:chan_kline/ui/settings_panel_widgets.dart';
import 'package:chan_kline/widgets/datetime_picker_dialog.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

Widget _app(Widget child) => MaterialApp(
  theme: ThemeData(fontFamily: 'NotoSansCJK'),
  home: Scaffold(
    backgroundColor: AppPalette.canvasBg,
    body: SafeArea(child: child),
  ),
);

void main() {
  setUp(() {
    SettingsPanelTheme.androidNative = true;
    AppPalette.setMode(AppThemeMode.dark);
  });
  tearDown(() {
    SettingsPanelTheme.androidNative = false;
    AppPalette.setMode(AppThemeMode.light);
  });

  testWidgets('安卓下拉：点行弹底部选择器，选中回调新值', (tester) async {
    String? picked;
    await tester.pumpWidget(
      _app(
        Padding(
          padding: const EdgeInsets.all(16),
          child: SettingsChoiceDropdown<String>(
            label: '分窗显示方式',
            value: 'grid',
            items: const [
              DropdownMenuItem(value: 'grid', child: Text('宫格')),
              DropdownMenuItem(value: 'stack', child: Text('竖排')),
              DropdownMenuItem(value: 'card', child: Text('卡片翻页')),
            ],
            onChanged: (v) => picked = v,
          ),
        ),
      ),
    );
    expect(find.byType(DropdownButtonFormField<String>), findsNothing);
    await tester.tap(find.byKey(const Key('tech-dropdown-分窗显示方式')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('tech-choice-竖排')), findsOneWidget);
    await tester.tap(find.byKey(const Key('tech-choice-竖排')));
    await tester.pumpAndSettle();
    expect(picked, 'stack');
  });

  testWidgets('底部选择器 >8 项带搜索并可过滤选中', (tester) async {
    int? picked;
    await tester.pumpWidget(
      _app(
        Builder(
          builder: (context) => TextButton(
            onPressed: () async {
              picked = await showTechChoiceSheet<int>(
                context: context,
                title: '周期',
                value: 1,
                options: [
                  for (var i = 1; i <= 12; i++) (value: i, title: '选项$i'),
                ],
              );
            },
            child: const Text('打开'),
          ),
        ),
      ),
    );
    await tester.tap(find.text('打开'));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('tech-choice-search')), findsOneWidget);
    await tester.enterText(find.byKey(const Key('tech-choice-search')), '选项11');
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('tech-choice-选项11')));
    await tester.pumpAndSettle();
    expect(picked, 11);
  });

  testWidgets('分段控制器切换回调；开关点按只切换一次', (tester) async {
    String? seg;
    var toggles = 0;
    await tester.pumpWidget(
      _app(
        Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            children: [
              SettingsChoiceCards<String>(
                label: '首框',
                value: '高高',
                options: const [
                  SettingsChoiceOption(value: '高高', title: '高高'),
                  SettingsChoiceOption(value: '低低', title: '低低'),
                ],
                onChanged: (v) => seg = v,
              ),
              SettingsSwitchRow(
                label: '层级分窗',
                value: false,
                onChanged: (_) => toggles++,
              ),
            ],
          ),
        ),
      ),
    );
    await tester.tap(find.byKey(const Key('tech-segment-低低')));
    await tester.pumpAndSettle();
    expect(seg, '低低');
    await tester.tap(find.byKey(const Key('tech-switch')));
    await tester.pumpAndSettle();
    expect(toggles, 1);
  });

  testWidgets('滚轮时间：确认返回初始值，滚动分钟后返回新值', (tester) async {
    DateTime? result;
    await tester.pumpWidget(
      _app(
        Builder(
          builder: (context) => TextButton(
            onPressed: () async {
              result = await showDateTimePickerDialog(
                context: context,
                initial: DateTime(2026, 12, 18, 9, 30, 0),
                firstDate: DateTime(1990),
                lastDate: DateTime(2100, 12, 31, 23, 59, 59),
                title: '选择加载起始时间',
              );
            },
            child: const Text('选时间'),
          ),
        ),
      ),
    );
    await tester.tap(find.text('选时间'));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('tech-wheel-分')), findsOneWidget);
    expect(find.text('2026/12/18 09:30:00'), findsOneWidget);
    // 分钟滚轮上滑一格（40px 一项）
    await tester.drag(
      find.byKey(const Key('tech-wheel-分')),
      const Offset(0, -40),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('tech-datetime-confirm')));
    await tester.pumpAndSettle();
    expect(result, DateTime(2026, 12, 18, 9, 31, 0));
  });

  testWidgets('桌面分支下拉保持原组件', (tester) async {
    SettingsPanelTheme.androidNative = false;
    await tester.pumpWidget(
      _app(
        SettingsChoiceDropdown<String>(
          label: '分窗显示方式',
          value: 'grid',
          items: const [
            DropdownMenuItem(value: 'grid', child: Text('宫格')),
            DropdownMenuItem(value: 'stack', child: Text('竖排')),
          ],
          onChanged: (_) {},
        ),
      ),
    );
    expect(find.byType(DropdownButtonFormField<String>), findsOneWidget);
    expect(find.byKey(const Key('tech-dropdown-分窗显示方式')), findsNothing);
  });

  testWidgets('动态v2：极光背景在场，减少动态时静止可 settle', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context).copyWith(disableAnimations: true),
          child: child!,
        ),
        home: const Scaffold(
          body: Stack(
            children: [
              Positioned.fill(child: TechAuroraBackground()),
              Center(child: Text('设置')),
            ],
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('tech-aurora')), findsOneWidget);
    expect(find.text('设置'), findsOneWidget);
  });

  testWidgets('动态v2：液态分段动画中连点，回调不被动画阻塞', (tester) async {
    final picks = <String>[];
    await tester.pumpWidget(
      _app(
        StatefulBuilder(
          builder: (context, setState) => Padding(
            padding: const EdgeInsets.all(16),
            child: SettingsChoiceCards<String>(
              label: '模式',
              value: picks.isEmpty ? '甲' : picks.last,
              options: const [
                SettingsChoiceOption(value: '甲', title: '甲'),
                SettingsChoiceOption(value: '乙', title: '乙'),
                SettingsChoiceOption(value: '丙', title: '丙'),
              ],
              onChanged: (v) => setState(() => picks.add(v)),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.byKey(const Key('tech-segment-丙')));
    await tester.pump(const Duration(milliseconds: 60)); // 动画中途
    await tester.tap(find.byKey(const Key('tech-segment-乙')));
    await tester.pumpAndSettle();
    expect(picks, ['丙', '乙']);
    expect(find.byKey(const Key('tech-segment-indicator')), findsOneWidget);
  });

  testWidgets('动态v2：流体开关快速连点两次回到原值', (tester) async {
    var value = false;
    var toggles = 0;
    await tester.pumpWidget(
      _app(
        StatefulBuilder(
          builder: (context, setState) => SettingsSwitchRow(
            label: '层级分窗',
            value: value,
            onChanged: (v) => setState(() {
              value = v;
              toggles++;
            }),
          ),
        ),
      ),
    );
    await tester.tap(find.byKey(const Key('tech-switch')));
    await tester.pump(const Duration(milliseconds: 50));
    await tester.tap(find.byKey(const Key('tech-switch')));
    await tester.pumpAndSettle();
    expect(toggles, 2);
    expect(value, isFalse);
  });
}
