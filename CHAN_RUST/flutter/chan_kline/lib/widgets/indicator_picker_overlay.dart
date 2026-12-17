import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:chan_kline/theme/app_palette.dart';

/// 分类下只有一项时，点击分类直接勾选，不再展开子列表。
bool pickerHasUniqueChild<T>(List<T> items) => items.length == 1;

/// 母类展开态键：同一分类在不同层级下各自记忆展开/收起。
String pickerCategoryKey(int level, String category) => '$level|$category';

/// 二级分组（嵌套下拉）展开态键：同层级同母类下各自记忆。
String pickerSubCategoryKey(int level, String category, String subCategory) =>
    '$level|$category|$subCategory';

/// 面板默认展开：不预展开任何母类（2026-12-17 用户明确：仅展开到母类，
/// 母类内部默认不展开；延伸、均线、筹码峰、百度等同口径）。

/// 面板要列出的层级列表（升序）。
/// [sharedLevelItem] 返回 true 的条目（如分窗里的百度母类六项）是跨层共用项，
/// 不参与层级划分——只并入每个层级区块，不会单独撑出一个层级（如 K0 区块）。
List<int> pickerVisibleLevels<T>(
  List<T> catalog,
  int Function(T) displayLevelOf, {
  bool Function(T item)? sharedLevelItem,
}) {
  final s = <int>{};
  for (final e in catalog) {
    if (sharedLevelItem?.call(e) ?? false) continue;
    s.add(displayLevelOf(e));
  }
  return s.toList()..sort();
}

/// 主/副图指标选择面板：层级 → 类别（母类）→ 指标。
///
/// 展开口径（2026-12-17 用户明确 · 单图/子窗口/多窗口统一）：
/// - 点击左侧展开箭头只展开到 Kn 层级，列出该层的延伸、均线、筹码峰、百度等母类标题行；
/// - 母类内部默认全部不展开，点母类左侧箭头才展开其下指标项；再点收起。
/// 只有一项的类别仍直接勾选、不展开子列表。
class IndicatorPickerOverlay<T> extends StatefulWidget {
  const IndicatorPickerOverlay({
    super.key,
    required this.title,
    required this.catalog,
    required this.selected,
    required this.onToggle,
    required this.labelOf,
    required this.displayLevelOf,
    required this.categoryLabelOf,
    required this.categoryOrderOf,
    required this.onClose,
    this.subCategoryLabelOf,
    this.subCategoryOrderOf,
    this.itemOrderOf,
    this.sharedLevelItem,
  });

  final String title;
  final List<T> catalog;
  final Set<T> selected;
  final void Function(T item) onToggle;
  final String Function(T) labelOf;
  final int Function(T) displayLevelOf;
  final String Function(T) categoryLabelOf;
  final int Function(T) categoryOrderOf;

  /// 母类下的二级分组（可选）：返回非空时，同母类的指标按子分组再套一层
  /// 可展开/收起的分组头（如 百度 → 价位/目标价/技术事件/龙虎榜）。
  final String? Function(T)? subCategoryLabelOf;
  final int Function(T)? subCategoryOrderOf;
  final int Function(T)? itemOrderOf;
  final VoidCallback onClose;

  /// 跨层共用项判定（如分窗里的百度母类六项）：返回 true 的条目不参与层级划分，
  /// 直接并入每个层级区块（各层窗口面板结构一致；六项开关各窗独立）。
  final bool Function(T item)? sharedLevelItem;

  @override
  State<IndicatorPickerOverlay<T>> createState() =>
      _IndicatorPickerOverlayState<T>();
}

class _IndicatorPickerOverlayState<T> extends State<IndicatorPickerOverlay<T>> {
  static Color get _activeColor => AppPalette.textPrimary;
  static Color get _inactiveColor => AppPalette.textMuted;
  static Color get _hintColor => AppPalette.textSecondary;
  static Color get _sectionColor => AppPalette.textPrimary;

  late Set<int> _expandedLevels;
  late Set<String> _expandedCategories;
  late Set<String> _expandedSubCategories;

  @override
  void initState() {
    super.initState();
    _seedExpanded();
  }

  @override
  void didUpdateWidget(covariant IndicatorPickerOverlay<T> oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.catalog != widget.catalog) {
      // 取消「勾选指标即缩回父目录」：保留用户已展开的层级/母类，
      // 仅同步层级集合（丢弃已消失的层级及其母类展开态）；新增层级自动展开到母类标题行
      //（与首次打开一致：左侧箭头展开后直接展示 Kn 与各母类标题，母类内部仍默认折叠）。
      final oldLevels = pickerVisibleLevels<T>(
        oldWidget.catalog,
        oldWidget.displayLevelOf,
        sharedLevelItem: oldWidget.sharedLevelItem,
      ).toSet();
      final newLevels = _levels.toSet();
      _expandedLevels.removeWhere((l) => !newLevels.contains(l));
      for (final lv in newLevels) {
        if (!oldLevels.contains(lv)) _expandedLevels.add(lv);
      }
      _expandedCategories.removeWhere((key) {
        final lv = int.tryParse(key.split('|').first) ?? -1;
        return !newLevels.contains(lv);
      });
      _expandedSubCategories.removeWhere((key) {
        final lv = int.tryParse(key.split('|').first) ?? -1;
        return !newLevels.contains(lv);
      });
    }
  }

  void _seedExpanded() {
    // 左侧箭头展开主图/副图指标后，直接展示 Kn 层级及其下各母类标题行
    //（延伸/均线/筹码峰/百度等），无需再点一次 Kn（2026-12-17 用户明确）；
    // 母类内部默认全部折叠，点母类箭头才展开指标项（有子分组再展开到子分组）。
    _expandedLevels = _levels.toSet();
    _expandedCategories = {};
    _expandedSubCategories = {};
  }

  bool _isSharedLevelItem(T e) => widget.sharedLevelItem?.call(e) ?? false;

  List<int> get _levels => pickerVisibleLevels<T>(
        widget.catalog,
        widget.displayLevelOf,
        sharedLevelItem: widget.sharedLevelItem,
      );

  List<T> _itemsAtLevel(int lv) => widget.catalog
      .where((e) =>
          widget.displayLevelOf(e) == lv || _isSharedLevelItem(e))
      .toList();

  List<({String label, int order})> _categoriesAtLevel(int lv) {
    final orderMap = <String, int>{};
    final firstIdx = <String, int>{};
    var idx = 0;
    for (final e in _itemsAtLevel(lv)) {
      final label = widget.categoryLabelOf(e);
      final order = widget.categoryOrderOf(e);
      firstIdx.putIfAbsent(label, () => idx++);
      final prev = orderMap[label];
      if (prev == null || order < prev) {
        orderMap[label] = order;
      }
    }
    final out = orderMap.entries
        .map((e) => (
              label: e.key,
              order: e.value,
              first: firstIdx[e.key] ?? 0,
            ))
        .toList()
      // 同 order 的母类（如均线 5 与筹码峰 5）按目录出现先后定序，
      // 与顶部名称条/图例的「层级→母类→层内序」保持同一顺序。
      ..sort((a, b) {
        final c = a.order.compareTo(b.order);
        return c != 0 ? c : a.first.compareTo(b.first);
      });
    return [for (final e in out) (label: e.label, order: e.order)];
  }

  List<T> _itemsInCategory(int lv, String category) {
    final orderOf = widget.itemOrderOf ?? widget.categoryOrderOf;
    return _itemsAtLevel(lv)
        .where((e) => widget.categoryLabelOf(e) == category)
        .toList()
      ..sort((a, b) {
        final c = orderOf(a).compareTo(orderOf(b));
        if (c != 0) return c;
        return widget.labelOf(a).compareTo(widget.labelOf(b));
      });
  }

  int _selectedCount(Iterable<T> items) =>
      items.where(widget.selected.contains).length;

  void _toggleLevel(int lv) {
    setState(() {
      if (_expandedLevels.contains(lv)) {
        _expandedLevels.remove(lv);
      } else {
        _expandedLevels.add(lv);
      }
    });
  }

  void _toggleCategory(int lv, String category) {
    final key = pickerCategoryKey(lv, category);
    setState(() {
      if (_expandedCategories.contains(key)) {
        _expandedCategories.remove(key);
      } else {
        _expandedCategories.add(key);
      }
    });
  }

  void _toggleSubCategory(int lv, String category, String sub) {
    final key = pickerSubCategoryKey(lv, category, sub);
    setState(() {
      if (_expandedSubCategories.contains(key)) {
        _expandedSubCategories.remove(key);
      } else {
        _expandedSubCategories.add(key);
      }
    });
  }

  String? _subLabelOf(T e) {
    final label = widget.subCategoryLabelOf?.call(e);
    return (label == null || label.isEmpty) ? null : label;
  }

  /// 母类下的二级分组（按出现/排序）：仅当该母类存在带子分组标签的条目时才启用。
  /// 返回每组的标签、排序值与条目；无子分组时不调用（退回平铺指标项）。
  List<({String label, int order, int first, List<T> items})>
      _subGroupsInCategory(int lv, String category) {
    final items = _itemsInCategory(lv, category);
    final orderOf = widget.subCategoryOrderOf ?? (_) => 0;
    final orderMap = <String, int>{};
    final firstIdx = <String, int>{};
    final grouped = <String, List<T>>{};
    var idx = 0;
    for (final e in items) {
      final label = _subLabelOf(e);
      if (label == null) continue;
      grouped.putIfAbsent(label, () => []).add(e);
      firstIdx.putIfAbsent(label, () => idx++);
      final o = orderOf(e);
      final prev = orderMap[label];
      if (prev == null || o < prev) orderMap[label] = o;
    }
    final out = orderMap.entries
        .map((e) => (
              label: e.key,
              order: e.value,
              first: firstIdx[e.key] ?? 0,
              items: grouped[e.key] ?? const [],
            ))
        .toList()
      ..sort((a, b) {
        final c = a.order.compareTo(b.order);
        return c != 0 ? c : a.first.compareTo(b.first);
      });
    return out;
  }

  bool _categoryHasSubGroups(int lv, String category) {
    if (widget.subCategoryLabelOf == null) return false;
    return _itemsInCategory(lv, category).any((e) => _subLabelOf(e) != null);
  }

  /// 母类行：只有一项的类别直接勾选；多项目录点击展开/收起其下指标项
  /// （默认收起，2026-12-17 用户明确恢复折叠口径）。
  void _onCategoryTap(int lv, String category) {
    final items = _itemsInCategory(lv, category);
    if (pickerHasUniqueChild(items)) {
      widget.onToggle(items.first);
      return;
    }
    _toggleCategory(lv, category);
  }

  TextStyle _rowStyle(bool selected) => TextStyle(
        color: selected ? _activeColor : _inactiveColor,
        fontSize: 15,
        fontWeight: selected ? FontWeight.w600 : FontWeight.w400,
        height: 1.35,
        decoration: selected ? TextDecoration.none : TextDecoration.lineThrough,
        decorationColor: _inactiveColor,
      );

  Widget _itemRow(T item, {double left = 56}) {
    final selected = widget.selected.contains(item);
    return InkWell(
      onTap: () => widget.onToggle(item),
      child: Padding(
        // 缩进：类别头文字在 48px（22 padding + 22 箭头 + 4 间距），
        // 指标项再缩进 8px 到 56px，二级分组下的指标项再到 72px。
        // 选择面板只显示指标名称，不显示变量/读数（数值看窗内指标栏与十字）。
        padding: EdgeInsets.fromLTRB(left, 10, 14, 10),
        child: Text.rich(
          TextSpan(
            children: [
              TextSpan(
                text: widget.labelOf(item),
                style: _rowStyle(selected),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _sectionHeader({
    required String title,
    String? subtitle,
    required bool expanded,
    VoidCallback? onTap,
    EdgeInsets padding = const EdgeInsets.fromLTRB(14, 12, 8, 12),
  }) {
    final row = Padding(
      padding: padding,
      child: Row(
        children: [
          Icon(
            expanded ? Icons.expand_more : Icons.chevron_right,
            size: 22,
            color: _hintColor,
          ),
          const SizedBox(width: 4),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: TextStyle(
                    color: _sectionColor,
                    fontSize: 15,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                if (subtitle != null && subtitle.isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.only(top: 3),
                    child: Text(
                      subtitle,
                      style: TextStyle(
                        color: _hintColor,
                        fontSize: 12,
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
    if (onTap == null) return row;
    return InkWell(onTap: onTap, child: row);
  }

  Widget _subGroupBlock(
    int lv, String category, ({String label, int order, int first, List<T> items}) group) {
    final items = group.items;
    if (items.isEmpty) return const SizedBox.shrink();
    final cnt = _selectedCount(items);
    final key = pickerSubCategoryKey(lv, category, group.label);
    final expanded = _expandedSubCategories.contains(key);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _sectionHeader(
          title: group.label,
          subtitle: cnt > 0 ? '已选 $cnt 项' : '${items.length} 项可选',
          expanded: expanded,
          onTap: () => _toggleSubCategory(lv, category, group.label),
          padding: const EdgeInsets.fromLTRB(38, 7, 8, 7),
        ),
        if (expanded)
          for (final item in items) _itemRow(item, left: 72),
      ],
    );
  }

  Widget _categoryBlock(int lv, ({String label, int order}) cat) {
    final items = _itemsInCategory(lv, cat.label);
    if (items.isEmpty) return const SizedBox.shrink();
    if (pickerHasUniqueChild(items)) {
      return _itemRow(items.first);
    }
    final cnt = _selectedCount(items);
    final key = pickerCategoryKey(lv, cat.label);
    final expanded = _expandedCategories.contains(key);
    // 母类标题行（名称+已选计数+折叠箭头）：默认收起，
    // 点箭头才展开其下指标项；有二级分组时展开后先列子分组（再各自展开）。
    final hasSubs = _categoryHasSubGroups(lv, cat.label);
    final subs = hasSubs
        ? _subGroupsInCategory(lv, cat.label)
        : <({String label, int order, int first, List<T> items})>[];
    final directItems =
        hasSubs ? [for (final item in items) if (_subLabelOf(item) == null) item] : items;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _sectionHeader(
          title: cat.label,
          subtitle: cnt > 0 ? '已选 $cnt 项' : '${items.length} 项可选',
          expanded: expanded,
          onTap: () => _onCategoryTap(lv, cat.label),
          padding: const EdgeInsets.fromLTRB(22, 8, 8, 8),
        ),
        if (expanded) ...[
          for (final item in directItems) _itemRow(item),
          if (hasSubs)
            for (final sub in subs) _subGroupBlock(lv, cat.label, sub),
        ],
      ],
    );
  }

  Widget _levelBlock(int lv) {
    final items = _itemsAtLevel(lv);
    if (items.isEmpty) return const SizedBox.shrink();
    if (pickerHasUniqueChild(items)) {
      return _itemRow(items.first);
    }
    final expanded = _expandedLevels.contains(lv);
    final cnt = _selectedCount(items);
    final cats = _categoriesAtLevel(lv);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _sectionHeader(
          title: 'K$lv',
          subtitle: cnt > 0 ? '已选 $cnt 项' : '${cats.length} 个类别',
          expanded: expanded,
          onTap: () => _toggleLevel(lv),
        ),
        if (expanded)
          for (final cat in cats) _categoryBlock(lv, cat),
      ],
    );
  }

  Widget _body() {
    if (widget.catalog.isEmpty) {
      return Center(
        child: Text(
          '暂无可选指标',
          style: TextStyle(color: _inactiveColor, fontSize: 14),
        ),
      );
    }
    final levels = _levels;
    if (levels.isEmpty) {
      return Center(
        child: Text(
          '暂无可选指标',
          style: TextStyle(color: _inactiveColor, fontSize: 14),
        ),
      );
    }
    return ListView.separated(
      padding: const EdgeInsets.symmetric(vertical: 4),
      itemCount: levels.length,
      separatorBuilder: (_, __) => Divider(
        height: 1,
        indent: 14,
        endIndent: 14,
        color: AppPalette.border,
      ),
      itemBuilder: (_, i) => _levelBlock(levels[i]),
    );
  }

  @override
  Widget build(BuildContext context) {
    final size = MediaQuery.sizeOf(context);
    final marginH = math.max(12.0, size.width * 0.04);
    final marginV = math.max(28.0, size.height * 0.05);
    // 宽度随内容（最长指标名）自适应，不再占满整屏；高度封顶后内部滚动。
    // 注意：不能用 IntrinsicWidth 包裹含 ListView 的 Column —— ListView 无固有宽度，
    // Expanded 在固有测量阶段拿到 0 高度，面板会塌陷/不显示（只剩变暗遮罩）。
    // 故改为显式测量内容宽度并给定确定宽高。
    final maxAllowed = size.width - marginH * 2;
    final maxH = size.height - marginV * 2;
    final contentW = _measureContentWidth().clamp(240.0, maxAllowed);
    return Positioned.fill(
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: widget.onClose,
        child: Container(
          color: AppPalette.scrim,
          alignment: Alignment.center,
          padding: EdgeInsets.fromLTRB(marginH, marginV, marginH, marginV),
          child: GestureDetector(
            onTap: () {},
            child: ConstrainedBox(
              constraints: BoxConstraints(
                minWidth: contentW,
                maxWidth: contentW,
                maxHeight: maxH,
              ),
              child: Material(
                  color: AppPalette.overlayBg,
                  borderRadius: BorderRadius.circular(10),
                  child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Padding(
                      padding: const EdgeInsets.fromLTRB(4, 6, 6, 4),
                      child: Row(
                        children: [
                          IconButton(
                            tooltip: '关闭',
                            visualDensity: VisualDensity.compact,
                            onPressed: widget.onClose,
                            icon: Icon(
                              Icons.close,
                              size: 22,
                              color: AppPalette.textSecondary,
                            ),
                          ),
                          Expanded(
                            child: Text(
                              widget.title,
                              style: TextStyle(
                                fontSize: 16,
                                fontWeight: FontWeight.w600,
                                color: AppPalette.textPrimary,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                    Divider(height: 1, color: AppPalette.border),
                    Expanded(child: _body()),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  /// 测量面板所需宽度：取标题、各指标项、各分类头的文字宽度的较大者，
  /// 加上对应左右内边距。用于让面板宽度随最长指标名自适应（而非占满整屏）。
  double _measureContentWidth() {
    final tp = TextPainter(textDirection: TextDirection.ltr);
    double maxW = 0.0;
    const rowStyle = TextStyle(
      fontSize: 15,
      fontWeight: FontWeight.w600,
      height: 1.35,
    );
    const headerStyle = TextStyle(fontSize: 15, fontWeight: FontWeight.w600);
    // 标题：关闭图标(~48) + 标题文字 + 间距
    tp.text = TextSpan(
      text: widget.title,
      style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w600),
    );
    tp.layout();
    maxW = 56.0 + tp.width;
    for (final e in widget.catalog) {
      double w = 72.0 + 14.0; // 指标项左右 padding（子分组下最深一级 72）
      tp.text = TextSpan(text: widget.labelOf(e), style: rowStyle);
      tp.layout();
      w += tp.width;
      // 分类/层级头（左 padding 22 + 箭头 22 + 间距 4 + 右 padding 14）也计入
      final cat = widget.categoryLabelOf(e);
      tp.text = TextSpan(text: cat, style: headerStyle);
      tp.layout();
      final headerW = 22.0 + 4.0 + 14.0 + tp.width;
      if (headerW > w) w = headerW;
      // 二级分组头（左 padding 38 + 箭头 22 + 间距 4 + 右 padding 14）
      final sub = _subLabelOf(e);
      if (sub != null) {
        tp.text = TextSpan(text: sub, style: headerStyle);
        tp.layout();
        final subHeaderW = 38.0 + 4.0 + 14.0 + tp.width;
        if (subHeaderW > w) w = subHeaderW;
      }
      if (w > maxW) maxW = w;
    }
    tp.dispose();
    return maxW;
  }
}
