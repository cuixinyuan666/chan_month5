import 'package:flutter/material.dart';

import '../chart/level_window_layout.dart';
import '../settings/level_window_settings_store.dart';
import 'package:chan_kline/theme/app_palette.dart';

/// Expanded.flex 只收整数：把 double 权重放大 100 倍保留两位精度，且至少为 1。
int _flexToInt(double v) => v.isFinite && v > 0 ? (v * 100).round().clamp(1, 1 << 30) : 1;

/// 层级分窗网格：只负责切格子、分隔线与角标，不碰任何绘制/计算逻辑。
///
/// - 布局严格按 [LevelWindowGrid]：2 窗左右；4/6/8/10 窗上 N/2 下 N/2；
/// - 每格一个层级，顺序为「左→右、上→下」，与 `LevelWindowSettingsStore.activeLevels` 对齐；
/// - 每格都可操作（各自步进/缩放/平移/十字线），不再屏蔽指针；
/// - [resizable] 为真（安卓交互模式）时，分隔线变成可拖拽把手，连续调节各窗大小；
///   为假（桌面/画板）时保持原样：均分、1px 死线，且不受安卓拖拽比例影响。
class LevelChartGrid extends StatefulWidget {
  const LevelChartGrid({
    super.key,
    required this.count,
    required this.levels,
    required this.maxKn,
    required this.paneBuilder,
    this.badgeTextBuilder,
    this.showBadge = true,
    this.verticalStack = false,
    this.stackPaneHeight = 320,
    this.resizable = false,
    this.onFlexPersist,
  });

  /// 窗口数量（会收敛为合法偶数档）。
  final int count;

  /// 每格层级，按「左→右、上→下」排列。
  final List<int> levels;

  /// 当前数据最高可显示层（`chartMaxKn` 口径）：`level < maxKn` 才认为该层有数据。
  final int maxKn;

  /// 建单个窗：`(context, 槽位, 层级, 是否主窗)`。
  final Widget Function(
    BuildContext context,
    int slot,
    int level,
    bool primary,
  ) paneBuilder;

  /// 角标文本。带 [slot] 是因为同一层级可挂不同周期（如 K0 的 1m / 5m）。
  final String Function(int slot, int level)? badgeTextBuilder;

  /// 是否在每格右上角渲染角标。
  final bool showBadge;

  /// 手机竖屏：多层纵向堆叠（1 列 N 行），而非桌面网格。
  final bool verticalStack;

  /// [verticalStack] 时每格高度（保留兼容；当前均分可用高度，实际未用）。
  final double stackPaneHeight;

  /// 是否启用可拖拽分隔条（仅安卓交互模式传 true）。
  /// 桌面/画板保持 false：均分、无把手、不受安卓拖拽比例影响。
  final bool resizable;

  /// 拖拽松手后落盘四组 flex。
  final void Function({
    required List<double> stackFlex,
    required List<double> rowFlex,
    required List<double> colFlexTop,
    required List<double> colFlexBottom,
  })? onFlexPersist;

  @override
  State<LevelChartGrid> createState() => _LevelChartGridState();
}

class _LevelChartGridState extends State<LevelChartGrid> {
  late List<double> _stackFlex;
  late List<double> _rowFlex;
  late List<double> _colTop;
  late List<double> _colBottom;

  double _lastWidth = 0;
  double _lastHeight = 0;

  int get _n => widget.levels.isEmpty
      ? normalizeLevelWindowCount(widget.count)
      : widget.levels.length;

  @override
  void initState() {
    super.initState();
    _resetFlex();
  }

  @override
  void didUpdateWidget(covariant LevelChartGrid oldWidget) {
    super.didUpdateWidget(oldWidget);
    // 窗口数/布局方式变了 → flex 长度可能不匹配，重新对齐（安卓读 store，桌面全 1）。
    if (oldWidget.count != widget.count ||
        oldWidget.verticalStack != widget.verticalStack ||
        oldWidget.levels.length != widget.levels.length) {
      _resetFlex();
    }
  }

  void _resetFlex() {
    final grid = LevelWindowGrid(widget.count);
    if (widget.resizable) {
      _stackFlex = LevelWindowSettingsStore.stackFlex(_n);
      _rowFlex = LevelWindowSettingsStore.rowFlex();
      _colTop = LevelWindowSettingsStore.colFlexTop(grid.cols);
      _colBottom = LevelWindowSettingsStore.colFlexBottom(grid.cols);
    } else {
      // 桌面/画板：恒均等，绝不读安卓拖拽比例。
      _stackFlex = List<double>.filled(_n, 1.0);
      _rowFlex = [1, 1];
      _colTop = List<double>.filled(grid.cols, 1.0);
      _colBottom = List<double>.filled(grid.cols, 1.0);
    }
  }

  List<double> _list(int group) => switch (group) {
        0 => _rowFlex,
        1 => _colTop,
        2 => _colBottom,
        _ => _stackFlex,
      };

  /// 拖动把手：改 [group] 组里 idx 与 idx+1 两项，保持两者之和不变。
  /// axis 0=沿 X（改列宽，用容器宽），1=沿 Y（改行高/竖排格高，用容器高）。
  void _applyDelta(int axis, int group, int idx, double delta) {
    final list = _list(group);
    if (idx < 0 || idx + 1 >= list.length) return;
    final total = list[idx] + list[idx + 1];
    final flexSum = list.fold<double>(0.0, (a, b) => a + b);
    final axisSize = axis == 0 ? _lastWidth : _lastHeight;
    if (flexSum <= 0 || axisSize <= 0) return;
    final pxPerFlex = axisSize / flexSum;
    setState(() {
      var a = list[idx] + delta / pxPerFlex;
      a = a.clamp(LevelWindowSettingsStore.minPaneFlex,
          total - LevelWindowSettingsStore.minPaneFlex);
      list[idx] = a;
      list[idx + 1] = total - a;
    });
  }

  void _persist() {
    if (!widget.resizable) return;
    widget.onFlexPersist?.call(
      stackFlex: _stackFlex,
      rowFlex: _rowFlex,
      colFlexTop: _colTop,
      colFlexBottom: _colBottom,
    );
  }

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        _lastWidth = constraints.maxWidth;
        _lastHeight = constraints.maxHeight;
        return widget.verticalStack
            ? _buildVerticalStack(context)
            : _buildGrid(context);
      },
    );
  }

  /// 宫格：2 行 × N/2 列。上下行之间一条横向把手；每行内左右列之间纵向把手。
  Widget _buildGrid(BuildContext context) {
    final grid = LevelWindowGrid(widget.count);
    final rows = <Widget>[];
    var slot = 0;
    for (var r = 0; r < grid.rows; r++) {
      if (r > 0) {
        rows.add(widget.resizable
            ? _DragHandle(
                vertical: false,
                onPanUpdate: (d) => _applyDelta(1, 0, r - 1, d.delta.dy),
                onPanEnd: (_) => _persist(),
              )
            : const _GridDivider(vertical: false));
      }
      final cells = <Widget>[];
      final colFlex = r == 0 ? _colTop : _colBottom;
      final colGroup = r == 0 ? 1 : 2;
      for (var c = 0; c < grid.cols; c++) {
        if (c > 0) {
          cells.add(widget.resizable
              ? _DragHandle(
                  vertical: true,
                  onPanUpdate: (d) => _applyDelta(0, colGroup, c - 1, d.delta.dx),
                  onPanEnd: (_) => _persist(),
                )
              : const _GridDivider(vertical: true));
        }
        final level = slot < widget.levels.length ? widget.levels[slot] : slot;
        final primary = level == 0;
        final available = level == 0 || level < widget.maxKn;
        final topRightPane = r == 0 && c == grid.cols - 1;
        cells.add(
          Expanded(
            flex: _flexToInt(c < colFlex.length ? colFlex[c] : 1.0),
            child: _PaneChrome(
              level: level,
              label: widget.badgeTextBuilder?.call(slot, level),
              showBadge: widget.showBadge,
              primary: primary,
              topRightPane: topRightPane,
              child: available
                  ? widget.paneBuilder(context, slot, level, primary)
                  : _EmptyLevelPlaceholder(level: level),
            ),
          ),
        );
        slot++;
      }
      rows.add(
        Expanded(
          flex: _flexToInt(r < _rowFlex.length ? _rowFlex[r] : 1.0),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: cells,
          ),
        ),
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: rows,
    );
  }

  /// 竖排：每格全宽、均分可用高度，全部在同一屏内可见。相邻格之间可拖把手。
  Widget _buildVerticalStack(BuildContext context) {
    final levelsToShow = widget.levels.isEmpty
        ? List<int>.generate(normalizeLevelWindowCount(widget.count), (i) => i)
        : widget.levels;
    final panes = <Widget>[];
    for (var slot = 0; slot < levelsToShow.length; slot++) {
      if (slot > 0) {
        panes.add(widget.resizable
            ? _DragHandle(
                vertical: false,
                onPanUpdate: (d) => _applyDelta(1, 3, slot - 1, d.delta.dy),
                onPanEnd: (_) => _persist(),
              )
            : const _GridDivider(vertical: false));
      }
      final level = levelsToShow[slot];
      final primary = level == 0;
      final available = level == 0 || level < widget.maxKn;
      panes.add(
        Expanded(
          flex: _flexToInt(slot < _stackFlex.length ? _stackFlex[slot] : 1.0),
          child: _PaneChrome(
            level: level,
            label: widget.badgeTextBuilder?.call(slot, level),
            showBadge: widget.showBadge,
            primary: primary,
            topRightPane: false,
            child: available
                ? widget.paneBuilder(context, slot, level, primary)
                : _EmptyLevelPlaceholder(level: level),
          ),
        ),
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: panes,
    );
  }
}

/// 可拖拽把手：[vertical]=true 为竖线（沿 X 拖，改列宽），false 为横线（沿 Y 拖，改行高）。
/// 样式复刻主图/副图分隔把手：44×22 胶囊、圆角 11、Icons.drag_handle、
/// 常态 Opacity 0.42、拖动中 accent 高亮（见 kline_chart.dart 的 _onSplit 把手）。
class _DragHandle extends StatefulWidget {
  const _DragHandle({
    required this.vertical,
    required this.onPanUpdate,
    required this.onPanEnd,
  });

  final bool vertical;
  final GestureDragUpdateCallback onPanUpdate;
  final GestureDragEndCallback onPanEnd;

  @override
  State<_DragHandle> createState() => _DragHandleState();
}

class _DragHandleState extends State<_DragHandle> {
  bool _dragging = false;

  @override
  Widget build(BuildContext context) {
    // 复刻主图/副图把手：横条 44×22，竖条旋转 90°（22×44），圆角 11。
    const capsuleW = 44.0;
    const capsuleH = 22.0;
    return Center(
      child: Opacity(
        opacity: 0.42,
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onPanUpdate: (d) {
            if (!_dragging) setState(() => _dragging = true);
            widget.onPanUpdate(d);
          },
          onPanEnd: (d) {
            if (_dragging) setState(() => _dragging = false);
            widget.onPanEnd(d);
          },
          child: MouseRegion(
            cursor: widget.vertical
                ? SystemMouseCursors.resizeLeftRight
                : SystemMouseCursors.resizeUpDown,
            child: Container(
              width: widget.vertical ? capsuleH : capsuleW,
              height: widget.vertical ? capsuleW : capsuleH,
              decoration: BoxDecoration(
                color: _dragging
                    ? AppPalette.accent.withValues(alpha: 0.33)
                    : AppPalette.canvasBg.withValues(alpha: 0.2),
                border: Border.all(
                  color: _dragging
                      ? AppPalette.accent.withValues(alpha: 0.4)
                      : AppPalette.border,
                ),
                borderRadius: BorderRadius.circular(11),
              ),
              child: Center(
                child: widget.vertical
                    ? Transform.rotate(
                        angle: 1.5707963267948966, // 90°
                        child: Icon(
                          Icons.drag_handle,
                          size: 16,
                          color: _dragging
                              ? AppPalette.accent
                              : AppPalette.textMuted,
                        ),
                      )
                    : Icon(
                        Icons.drag_handle,
                        size: 16,
                        color: _dragging
                            ? AppPalette.accent
                            : AppPalette.textMuted,
                      ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// 1px 分隔线（横/竖）——桌面/画板用。
class _GridDivider extends StatelessWidget {
  const _GridDivider({required this.vertical});

  final bool vertical;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: vertical ? 1 : null,
      height: vertical ? null : 1,
      color: AppPalette.rgb(0x33FFFFFF),
    );
  }
}

/// 单窗角标：只标层级号，K0 用亮色区分（它是键盘归属窗）。
class _PaneChrome extends StatelessWidget {
  const _PaneChrome({
    required this.level,
    required this.primary,
    required this.topRightPane,
    required this.child,
    this.label,
    this.showBadge = true,
  });

  final int level;
  final String? label;
  final bool showBadge;
  final bool primary;
  final bool topRightPane;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final right = levelBadgeRightInset(
      topRightPane: topRightPane,
      captionControlsWidth: 0,
      gapBeforeSettings: 0,
    );
    return ColoredBox(
      color: AppPalette.canvasBg,
      child: Stack(
        fit: StackFit.expand,
        children: [
          child,
          if (showBadge)
            Positioned(
              right: right,
              top: 3,
              child: IgnorePointer(
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    color: AppPalette.overlayBg,
                    borderRadius: BorderRadius.circular(4),
                    border: Border.all(
                      color: primary ? AppPalette.accent : AppPalette.border,
                    ),
                  ),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 6,
                      vertical: 1,
                    ),
                    child: Text(
                      label ?? 'K$level',
                      style: TextStyle(
                        fontSize: 11,
                        height: 1.2,
                        color: primary
                            ? AppPalette.accent
                            : AppPalette.textSecondary,
                      ),
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

/// 该层尚未生成时的占位（不新建层级、不预测，等步进自然长出来）。
class _EmptyLevelPlaceholder extends StatelessWidget {
  const _EmptyLevelPlaceholder({required this.level});

  final int level;

  @override
  Widget build(BuildContext context) {
    return ColoredBox(
      color: AppPalette.canvasBg,
      child: Center(
        child: Text(
          'K$level 暂无数据\n（该层级尚未生成，继续步进后自动出现）',
          textAlign: TextAlign.center,
          style: TextStyle(
            fontSize: 12,
            height: 1.6,
            color: AppPalette.textSecondary,
          ),
        ),
      ),
    );
  }
}
