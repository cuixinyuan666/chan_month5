import 'package:flutter/material.dart';

import '../chart/level_window_layout.dart';
import 'package:chan_kline/theme/app_palette.dart';

/// 层级分窗网格：只负责切格子、分隔线与角标，不碰任何绘制/计算逻辑。
///
/// - 布局严格按 [LevelWindowGrid]：2 窗左右；4/6/8/10 窗上 N/2 下 N/2；
/// - 每格一个层级，顺序为「左→右、上→下」，与 `LevelWindowSettingsStore.activeLevels` 对齐；
/// - 第二版起**每格都可操作**（各自步进/缩放/平移/十字线），不再屏蔽指针；
/// - 含 K0 的格子额外标记「K0」，并独占全局键盘（方向键只注册一份）；
/// - 该层尚未生成时显示占位（不新建层级、不预测数据）。
class LevelChartGrid extends StatelessWidget {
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
    this.k0Boost = 0,
  });

  /// 窗口数量（会收敛为合法偶数档）。
  final int count;

  /// 每格层级，按「左→右、上→下」排列。
  final List<int> levels;

  /// 当前数据最高可显示层（`chartMaxKn` 口径）：`level < maxKn` 才认为该层有数据。
  final int maxKn;

  /// 建单个窗：`(context, 槽位, 层级, 是否主窗)`。
  ///
  /// 主窗 = 含 K0 的那格（唯一注册全局键盘的窗）；其余窗同样可交互，
  /// 只是不抢键盘，避免按一次方向键步进 N 根。
  final Widget Function(
    BuildContext context,
    int slot,
    int level,
    bool primary,
  ) paneBuilder;

  /// 角标文本。带 [slot] 是因为同一层级可挂不同周期（如 K0 的 1m / 5m）。
  final String Function(int slot, int level)? badgeTextBuilder;

  /// 是否在每格右上角渲染角标。默认 true（主图分窗、分笔画板保持原样）。
  /// K线画板传 false：它的窗口标识改由各窗左上角自己渲染（操作窗固定文本、
  /// 其它窗下拉选周期/层级），右上角不再有静态 K 标签。
  final bool showBadge;

  /// 手机竖屏：多层纵向堆叠（1 列 N 行、每格全宽、可上下滚动），而非桌面网格。
  /// 桌面 / 手机横屏保持 false，沿用原 [LevelWindowGrid] 网格。
  final bool verticalStack;

  /// [verticalStack] 时每格高度。
  final double stackPaneHeight;

  /// K0 占比档位：0 均等 / 1 K0约1/2 / 2 K0约2/3（安卓分窗循环调节）。
  final int k0Boost;

  /// 首窗(K0)的 flex 权重，其余窗为 1。
  int _slotFlex(int slot) {
    if (slot != 0 || k0Boost <= 0) return 1;
    return k0Boost == 1 ? 3 : 6;
  }

  @override
  Widget build(BuildContext context) {
    if (verticalStack) return _buildVerticalStack(context);
    final grid = LevelWindowGrid(count);
    final rows = <Widget>[];
    var slot = 0;
    for (var r = 0; r < grid.rows; r++) {
      if (r > 0) rows.add(const _GridDivider(vertical: false));
      final cells = <Widget>[];
      for (var c = 0; c < grid.cols; c++) {
        if (c > 0) cells.add(const _GridDivider(vertical: true));
        final level = slot < levels.length ? levels[slot] : slot;
        final primary = level == 0;
        final available = level == 0 || level < maxKn;
        // 右上角那一格会顶到标题栏的设置/关闭钮，标签要让开。
        final topRightPane = r == 0 && c == grid.cols - 1;
        cells.add(
          Expanded(
            // 宫格：同一行内 K0 那格按 k0Boost 放大。
            flex: r == 0 ? _slotFlex(slot) : 1,
            child: _PaneChrome(
              level: level,
              label: badgeTextBuilder?.call(slot, level),
              showBadge: showBadge,
              primary: primary,
              topRightPane: topRightPane,
              child: available
                  ? paneBuilder(context, slot, level, primary)
                  : _EmptyLevelPlaceholder(level: level),
            ),
          ),
        );
        slot++;
      }
      rows.add(
        Expanded(
          // 宫格：含 K0 的第一行整体按 k0Boost 放大。
          flex: r == 0 ? (k0Boost == 0 ? 1 : (k0Boost == 1 ? 3 : 6)) : 1,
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

  /// 竖排布局：每格全宽、均分可用高度，全部在同一屏内可见（不滚动）。
  /// 联动仍走 paneBuilder 内各窗共用的 sync 控制器，与桌面分窗同一套十字线口径。
  Widget _buildVerticalStack(BuildContext context) {
    final levelsToShow = levels.isEmpty
        ? List<int>.generate(normalizeLevelWindowCount(count), (i) => i)
        : levels;
    final panes = <Widget>[];
    for (var slot = 0; slot < levelsToShow.length; slot++) {
      if (slot > 0) panes.add(const _GridDivider(vertical: false));
      final level = levelsToShow[slot];
      final primary = level == 0;
      final available = level == 0 || level < maxKn;
      panes.add(
        Expanded(
          flex: _slotFlex(slot),
          child: _PaneChrome(
            level: level,
            label: badgeTextBuilder?.call(slot, level),
            showBadge: showBadge,
            primary: primary,
            topRightPane: false,
            child: available
                ? paneBuilder(context, slot, level, primary)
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

/// 1px 分隔线（横/竖）。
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
///
/// 角标只占顶部 24px（`KlineViewport.padT = 28` 之上），不压价格标签；
/// 用 [IgnorePointer] 包住，绝不抢鼠标。
///
/// 右上角那一格（两窗布局的右侧窗、四窗及以上的右上角窗）的标签
/// 曾按标题栏窗控宽度左移避让；2026-11-11 标题条工具条化（独立成一行、
/// 图表整体下移）后不再压图表，标签与其它窗格一致贴格子右缘 6px。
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
    // 工具条化后标题条独立成一行，图表整体下移，窗控不再压图表：
    // 所有窗格（含右上角）的 K 标签统一贴格子右缘 6px，视觉一致。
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
                    // 底色跟主题走，浅色主题下不再是一块纯黑。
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
