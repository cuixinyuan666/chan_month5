import 'dart:convert';
import 'dart:io';

import 'package:path_provider/path_provider.dart';

import '../chart/level_window_layout.dart';
import '../models/pre_first_fractal_mode.dart';
import '../models/pre_first_fractal_unit_mode.dart';

/// 层级分窗本机偏好（落盘 `.chan_level_windows.json`）。
///
/// 只存「开不开 / 几窗 / 每窗哪一层」，不存任何行情或缠论结果。
/// 总开关默认关闭：关掉时主界面与分窗功能上线前完全一致。
abstract final class LevelWindowSettingsStore {
  static const _fileName = '.chan_level_windows.json';

  // 2026-12-03 用户明确：启动即「子窗口」形态 → 无落盘文件时默认开启（原默认关闭）。
  static bool _enabled = true;
  static int _count = kLevelWindowDefaultCount;
  static List<int> _slots = defaultLevelWindowSlots();

  /// 「层级早生成动态单元 + 首分型前合并框」合并后的四档口径（2026-11-17 起）。
  /// 默认「开启 · 高高」，与合并前的默认组合一致。
  static PreFirstFractalUnitMode _unitMode = PreFirstFractalUnitMode.defaultMode;

  /// 安卓交互模式下的分窗显示方式：宫格(grid) / 竖排(stack) / 卡片(card)。
  /// 仅安卓设置面板暴露该选项；桌面恒走宫格，不受影响。
  static const String layoutGrid = 'grid';
  static const String layoutStack = 'stack';
  static const String layoutCard = 'card';
  static const Set<String> layoutModes = {layoutGrid, layoutStack, layoutCard};
  static String _layoutMode = layoutGrid;

  /// 分窗显示方式（三选一，落盘）。
  static String get layoutMode => _layoutMode;

  // 安卓分窗：可拖拽分隔条的各窗 flex 比例（连续值，落盘）。
  // - stackFlex：竖排 N 格的高度权重
  // - rowFlex：宫格上下两行的高度权重（长度 2）
  // - colFlexTop / colFlexBottom：宫格上排/下排各列的宽度权重（每行独立）
  // 默认值全 1（均等）；长度不符或含非法值时回落到均等，避免坏态。
  static List<double> _stackFlex = <double>[];
  static List<double> _rowFlex = <double>[1, 1];
  static List<double> _colFlexTop = <double>[];
  static List<double> _colFlexBottom = <double>[];

  static const double minPaneFlex = 0.3;

  /// 按期望长度返回一份安全副本：长度不符/含非法值 → 全 1。
  static List<double> _fitFlex(List<double> raw, int length) {
    if (length <= 0) return <double>[];
    if (raw.length == length &&
        raw.every((v) => v.isFinite && v >= minPaneFlex)) {
      return List<double>.from(raw);
    }
    return List<double>.filled(length, 1.0);
  }

  static List<double> stackFlex(int n) => _fitFlex(_stackFlex, n);
  static List<double> rowFlex() => _fitFlex(_rowFlex, 2);
  static List<double> colFlexTop(int c) => _fitFlex(_colFlexTop, c);
  static List<double> colFlexBottom(int c) => _fitFlex(_colFlexBottom, c);

  static bool get enabled => _enabled;

  /// 四档合并口径（设置面板唯一控件读这份）。
  static PreFirstFractalUnitMode get unitMode => _unitMode;

  /// 总闸：每层首个单元是否提前出现（派生，不再是独立落盘项）。
  static bool get earlyDynamicUnit => _unitMode.earlyDynamicUnit;

  /// 闸下口径：首分型前合并框（派生）。
  static PreFirstFractalMode get preFirstFractalMode =>
      _unitMode.preFirstFractalMode;

  static int get count => _count;

  /// 全部 10 个槽位（超出当前窗口数的部分只做记忆）。
  static List<int> get slots => List<int>.unmodifiable(_slots);

  /// 当前生效的层级：前 [count] 个槽位，按左→右、上→下排列。
  static List<int> get activeLevels =>
      List<int>.unmodifiable(_slots.take(_count));

  static Future<void> load() async {
    try {
      final f = await _file();
      if (!await f.exists()) return;
      final obj = jsonDecode(await f.readAsString());
      if (obj is! Map) return;
      _enabled = obj['enabled'] == true;
      final rawLayout = obj['layout_mode'];
      _layoutMode = rawLayout is String && layoutModes.contains(rawLayout)
          ? rawLayout
          : layoutGrid;
      _stackFlex = _parseFlex(obj['stack_flex']);
      _rowFlex = _parseFlex(obj['row_flex']);
      _colFlexTop = _parseFlex(obj['col_flex_top']);
      _colFlexBottom = _parseFlex(obj['col_flex_bottom']);
      // 新键优先；老设置文件只有旧两键时按它们推导（early_dynamic_unit=false → 关闭档）。
      final rawUnit = obj['pre_first_fractal_unit_mode'];
      _unitMode = rawUnit is String
          ? PreFirstFractalUnitMode.fromStorage(rawUnit)
          : PreFirstFractalUnitMode.fromLegacy(
              earlyDynamicUnit: obj['early_dynamic_unit'] != false,
              mode: PreFirstFractalMode.fromStorage(
                obj['pre_first_fractal_mode'],
              ),
            );
      _count = normalizeLevelWindowCount(
        obj['count'] is int ? obj['count'] as int : null,
      );
      final rawSlots = obj['slots'];
      final parsed = <int>[];
      if (rawSlots is List) {
        for (final e in rawSlots) {
          if (e is int && e >= 0 && e <= kLevelWindowMaxLevel) {
            parsed.add(e);
          }
        }
      }
      _slots = parsed.isEmpty
          ? defaultLevelWindowSlots()
          : fillLevelWindowSlots(count: kLevelWindowSlotCount, slots: parsed);
      // 落盘内容若已不合法（缺 K0 / 重复），按默认补齐，避免启动即进坏态。
      if (!checkLevelWindowSlots(count: _count, slots: _slots).ok) {
        _slots = fillLevelWindowSlots(
          count: kLevelWindowSlotCount,
          slots: defaultLevelWindowSlots(),
        );
      }
    } catch (_) {}
  }

  static Future<void> save({
    bool? enabled,
    PreFirstFractalUnitMode? unitMode,
    int? count,
    List<int>? slots,
    String? layoutMode,
  }) async {
    if (enabled != null) _enabled = enabled;
    if (unitMode != null) _unitMode = unitMode;
    if (layoutMode != null && layoutModes.contains(layoutMode)) {
      _layoutMode = layoutMode;
    }
    if (count != null) _count = normalizeLevelWindowCount(count);
    if (slots != null) {
      _slots = fillLevelWindowSlots(
        count: kLevelWindowSlotCount,
        slots: slots,
      );
    }
    try {
      final f = await _file();
      await f.writeAsString(
        const JsonEncoder.withIndent('  ').convert(<String, dynamic>{
          'enabled': _enabled,
          'layout_mode': _layoutMode,
          'stack_flex': _stackFlex,
          'row_flex': _rowFlex,
          'col_flex_top': _colFlexTop,
          'col_flex_bottom': _colFlexBottom,
          // 新键是权威；旧两键继续双写，保证旧版 App / 外部读盘脚本可回滚。
          'pre_first_fractal_unit_mode': _unitMode.storageValue,
          'early_dynamic_unit': _unitMode.earlyDynamicUnit,
          'pre_first_fractal_mode': _unitMode.preFirstFractalMode.storageValue,
          'count': _count,
          'slots': _slots,
        }),
      );
    } catch (_) {}
  }

  /// 从落盘 json 解析一组 flex：只接受 >= minPaneFlex 的有限数，否则整组作废。
  static List<double> _parseFlex(Object? raw) {
    if (raw is! List) return <double>[];
    final out = <double>[];
    for (final e in raw) {
      final v = e is num ? e.toDouble() : double.nan;
      if (!v.isFinite || v < minPaneFlex) return <double>[];
      out.add(v);
    }
    return out;
  }

  /// 保存一组 flex（拖拽松手时调用）。长度会在 _fitFlex 里校验。
  static Future<void> saveFlex({
    List<double>? stackFlex,
    List<double>? rowFlex,
    List<double>? colFlexTop,
    List<double>? colFlexBottom,
  }) async {
    if (stackFlex != null) _stackFlex = List<double>.from(stackFlex);
    if (rowFlex != null) _rowFlex = List<double>.from(rowFlex);
    if (colFlexTop != null) _colFlexTop = List<double>.from(colFlexTop);
    if (colFlexBottom != null) {
      _colFlexBottom = List<double>.from(colFlexBottom);
    }
    // 复用 save 走同一份落盘逻辑（不传其它字段 → 保持原值）。
    await save();
  }

  static Future<File> _file() async {
    final base = await getApplicationSupportDirectory();
    return File('${base.path}${Platform.pathSeparator}$_fileName');
  }
}
