import 'package:flutter/material.dart';

import '../models/bar_feature_lookup.dart';
import 'package:chan_kline/theme/app_palette.dart';

/// 十字线 tooltip：两列对齐 + 半透明底 + 可滚动浏览。
///
/// [axis] = vertical（默认，桌面停靠/悬浮）：每行「标签: 值」两列，纵向滚动。
/// [axis] = horizontal（安卓竖屏底部停靠）：每行压成一张卡（标签上、值下），
/// 多卡横向排列横向滚动，适配扁矮的底部停靠区。
class CrosshairTooltipPanel extends StatelessWidget {
  const CrosshairTooltipPanel({
    super.key,
    required this.rows,
    required this.scrollController,
    required this.maxWidth,
    required this.maxHeight,
    this.onClose,
    this.axis = Axis.vertical,
  });

  final List<CrosshairTooltipRow> rows;
  final ScrollController scrollController;
  final double maxWidth;
  final double maxHeight;
  /// 关闭 tooltip，保留十字线
  final VoidCallback? onClose;
  /// 内容滚动/排列方向。桌面用 vertical；安卓竖屏底部停靠用 horizontal。
  final Axis axis;

  static TextStyle get _labelStyle => TextStyle(
    color: AppPalette.textPrimary,
    fontSize: 11,
    fontWeight: FontWeight.w600,
    fontFamily: 'Consolas',
    height: 1.35,
  );
  static TextStyle get _valueStyle => TextStyle(
    color: AppPalette.textPrimary,
    fontSize: 11,
    fontWeight: FontWeight.w500,
    fontFamily: 'Consolas',
    height: 1.35,
  );
  static TextStyle get _sepStyle => TextStyle(
    color: AppPalette.textSecondary,
    fontSize: 10,
    fontFamily: 'Consolas',
    height: 1.1,
  );

  /// 超量重复后裁切，保证贴齐左右边框（避免 TextPainter 测宽偏短留缝）
  static const _sepRepeat = 256;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: AppPalette.rgb(0x00000000),
      elevation: 4,
      child: Container(
        constraints: BoxConstraints(maxWidth: maxWidth, maxHeight: maxHeight),
        decoration: BoxDecoration(
          // 跟主题走：深色主题近黑底，浅色/护眼主题浅底，不再写死纯黑。
          color: AppPalette.overlayBg,
          border: Border.all(color: AppPalette.border, width: 1),
          borderRadius: BorderRadius.circular(2),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            SizedBox(
              height: 28,
              child: Row(
                children: [
                  Expanded(
                    child: Padding(
                      padding: EdgeInsets.only(left: 8),
                      child: Text(
                        '十字信息',
                        style: TextStyle(
                          color: AppPalette.rgb(0xFF94A3B8),
                          fontSize: 10,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                  ),
                  if (onClose != null)
                    IconButton(
                      tooltip: '关闭信息框',
                      padding: EdgeInsets.zero,
                      constraints: const BoxConstraints.tightFor(
                        width: 28,
                        height: 28,
                      ),
                      iconSize: 16,
                      onPressed: onClose,
                      icon: Icon(
                        Icons.close,
                        color: AppPalette.textPrimary,
                      ),
                    ),
                ],
              ),
            ),
            Divider(height: 1, color: AppPalette.rgb(0x33FFFFFF)),
            axis == Axis.horizontal
                ? _buildHorizontalContent(context)
                : _buildVerticalContent(context),
          ],
        ),
      ),
    );
  }

  /// 纵向内容（桌面停靠/悬浮）：每行「标签: 值」两列，纵向滚动。
  Widget _buildVerticalContent(BuildContext context) {
    return ConstrainedBox(
      constraints: BoxConstraints(
        maxHeight: maxHeight > 40 ? maxHeight - 32 : maxHeight,
      ),
      child: ScrollConfiguration(
        behavior: ScrollConfiguration.of(context).copyWith(scrollbars: true),
        child: SingleChildScrollView(
          controller: scrollController,
          physics: const ClampingScrollPhysics(),
          // 仅上下内边距；左右内边距下放到各数据行，使分隔线铺满 tooltip 边框
          padding: const EdgeInsets.only(top: 4, bottom: 6),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              for (final row in rows)
                if (row.isSeparator || row.isStar)
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 3),
                    child: SizedBox(
                      width: double.infinity,
                      child: ClipRect(
                        child: Text(
                          row.isSeparator
                              ? '=' * _sepRepeat
                              : '-。-' * _sepRepeat,
                          style: _sepStyle,
                          maxLines: 1,
                          softWrap: false,
                          overflow: TextOverflow.clip,
                        ),
                      ),
                    ),
                  )
                else
                  Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 8,
                      vertical: 1,
                    ),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        SizedBox(
                          width: 108,
                          child: Text(
                            '${row.label}:',
                            style: _labelStyle,
                            softWrap: false,
                            overflow: TextOverflow.clip,
                          ),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            row.value,
                            style: _valueStyle,
                            textAlign: TextAlign.right,
                          ),
                        ),
                      ],
                    ),
                  ),
            ],
          ),
        ),
      ),
    );
  }

  /// 横向内容（安卓竖屏底部停靠）：每行压成一张卡（标签上、值下），
  /// 多卡横向排列、横向滚动；分隔行变成一条竖向分隔条。
  Widget _buildHorizontalContent(BuildContext context) {
    return SizedBox(
      height: maxHeight > 40 ? maxHeight - 30 : maxHeight,
      child: ScrollConfiguration(
        behavior: ScrollConfiguration.of(context).copyWith(scrollbars: true),
        child: SingleChildScrollView(
          controller: scrollController,
          scrollDirection: Axis.horizontal,
          physics: const ClampingScrollPhysics(),
          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              for (final row in rows)
                if (row.isSeparator || row.isStar)
                  Container(
                    width: 1,
                    margin: const EdgeInsets.symmetric(horizontal: 5),
                    color: AppPalette.rgb(0x33FFFFFF),
                  )
                else
                  Container(
                    width: 132,
                    margin: const EdgeInsets.only(right: 6),
                    padding: const EdgeInsets.symmetric(
                      horizontal: 8,
                      vertical: 4,
                    ),
                    decoration: BoxDecoration(
                      color: AppPalette.rgb(0x0AFFFFFF),
                      border: Border.all(
                        color: AppPalette.rgb(0x22FFFFFF),
                        width: 1,
                      ),
                      borderRadius: BorderRadius.circular(4),
                    ),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          row.label,
                          style: _labelStyle.copyWith(
                            color: AppPalette.textSecondary,
                            fontSize: 10,
                          ),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                        const SizedBox(height: 2),
                        Text(
                          row.value,
                          style: _valueStyle,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ],
                    ),
                  ),
            ],
          ),
        ),
      ),
    );
  }
}
