import 'package:flutter/material.dart';
import 'package:chan_kline/theme/app_palette.dart';

/// Android 设置：全宽底部抽屉（替代桌面侧边面板）。
///
/// 按 Material 3 原生底部弹出表规范：28dp 大圆角、顶部居中抓取条（grabber），
/// 关闭按钮满足 48dp 最小触摸目标。
Future<void> showAndroidSettingsSheet({
  required BuildContext context,
  required Widget Function(BuildContext context, StateSetter setSheetState)
      builder,
  VoidCallback? onClosed,
}) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    backgroundColor: AppPalette.surface,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
    ),
    builder: (ctx) {
      final maxH = MediaQuery.sizeOf(ctx).height * 0.88;
      return StatefulBuilder(
        builder: (sheetCtx, setSheetState) {
          return SafeArea(
            child: SizedBox(
              height: maxH,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  // Android 原生抓取条：提示可下滑关闭，M3 底部表标准元素。
                  const Padding(
                    padding: EdgeInsets.only(top: 8, bottom: 2),
                    child: Center(child: _AndroidSheetGrabber()),
                  ),
                  SizedBox(
                    height: 48,
                    child: Row(
                      children: [
                        const SizedBox(width: 16),
                        Expanded(
                          child: Text(
                            '设置',
                            style: TextStyle(
                              fontSize: 16,
                              fontWeight: FontWeight.w600,
                              color: AppPalette.textPrimary,
                            ),
                          ),
                        ),
                        SizedBox(
                          width: 48,
                          height: 48,
                          child: IconButton(
                            onPressed: () => Navigator.pop(sheetCtx),
                            icon: Icon(Icons.close, color: AppPalette.textSecondary),
                          ),
                        ),
                      ],
                    ),
                  ),
                  Divider(height: 1, color: AppPalette.rgb(0x33FFFFFF)),
                  Expanded(
                    // 内容区交给调用方自行管理滚动：移动端设置导航是
                    // 「主列表 / 详情页」两级结构，详情页需要自己的
                    // 固定返回栏 + 内部滚动区，这里只给出确定高度，
                    // 不能再套一层 SingleChildScrollView（会让内部的
                    // Expanded 失去高度约束）。
                    child: builder(sheetCtx, setSheetState),
                  ),
                ],
              ),
            ),
          );
        },
      );
    },
  ).whenComplete(() => onClosed?.call());
}

/// Material 3 底部表的抓取条（grabber）：4dp 高、32dp 宽的圆角条，
/// 让安卓用户一眼认出这是系统风格的可下滑弹出表。
class _AndroidSheetGrabber extends StatelessWidget {
  const _AndroidSheetGrabber();

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 32,
      height: 4,
      decoration: BoxDecoration(
        color: AppPalette.textSecondary.withValues(alpha: 0.4),
        borderRadius: BorderRadius.circular(2),
      ),
    );
  }
}

/// Android 股票列表底部抽屉。
Future<void> showAndroidStockPicker({
  required BuildContext context,
  required List<String> codes,
  required String? selected,
  required ValueChanged<String> onSelected,
}) {
  return showModalBottomSheet<void>(
    context: context,
    backgroundColor: AppPalette.surface,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(12)),
    ),
    builder: (ctx) {
      return SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Padding(
              padding: EdgeInsets.all(12),
              child: Text(
                '选择股票',
                style: TextStyle(
                  fontSize: 15,
                  fontWeight: FontWeight.w600,
                  color: AppPalette.textPrimary,
                ),
              ),
            ),
            Flexible(
              child: ListView.builder(
                shrinkWrap: true,
                itemCount: codes.length,
                itemBuilder: (_, i) {
                  final c = codes[i];
                  final sel = c == selected;
                  return ListTile(
                    dense: true,
                    title: Text(
                      c,
                      style: TextStyle(
                        color: sel ? AppPalette.accent : AppPalette.textPrimary,
                        fontWeight: sel ? FontWeight.w600 : FontWeight.normal,
                      ),
                    ),
                    trailing: sel
                        ? Icon(Icons.check, color: AppPalette.accent, size: 20)
                        : null,
                    onTap: () {
                      Navigator.pop(ctx);
                      onSelected(c);
                    },
                  );
                },
              ),
            ),
          ],
        ),
      );
    },
  );
}
