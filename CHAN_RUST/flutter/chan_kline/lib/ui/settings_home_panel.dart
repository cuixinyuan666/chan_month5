import 'package:flutter/material.dart';

import 'package:chan_kline/models/pre_first_fractal_unit_mode.dart';
import 'package:chan_kline/models/chip_config.dart';
import 'package:chan_kline/settings/telegram_settings_store.dart';
import 'package:chan_kline/theme/app_palette.dart';
import 'package:chan_kline/theme/theme_chooser.dart';
import 'package:chan_kline/theme/theme_settings_store.dart';

import 'settings_panel_widgets.dart';
import 'ticks_full_upload_panel.dart';

/// 设置分区台的五页内容。
///
/// 行情管加载，结构管缠论口径，分布管筹码和数学指标，
/// 研究管回测 / 寻优 / 计优 / 机器学习，工作台管外观、交互和同步。
/// 保存仍走原来的回调，这里只改分组和控件形态。
class SettingsHomePanel extends StatelessWidget {
  const SettingsHomePanel({
    super.key,
    required this.deskIndex,
    required this.onDeskIndex,
    required this.forMobileSheet,
    required this.busy,
    required this.bootstrapping,
    required this.codes,
    required this.selectedCode,
    required this.onRefreshStocks,
    required this.onStockSelected,
    required this.onPickStock,
    required this.periods,
    required this.period,
    required this.onPeriodSelected,
    required this.onPeriodHelp,
    required this.beginText,
    required this.endText,
    required this.onPickBegin,
    required this.onPickEnd,
    required this.onEditOhlc,
    required this.onOhlcHelp,
    required this.onTickDraw,
    required this.onTickDrawHelp,
    required this.onKlineDraw,
    required this.onKlineDrawHelp,
    required this.telegramEnabled,
    required this.onTelegram,
    required this.telegramSettings,
    required this.dataRoot,
    required this.onCreateUploadTask,
    required this.onShareDir,
    required this.truncationOn,
    required this.onTruncation,
    required this.onTruncationHelp,
    required this.unitMode,
    required this.onUnitMode,
    required this.onUnitHelp,
    required this.buildingDash,
    required this.onBuildingDash,
    required this.onBuildingHelp,
    required this.levelEnabled,
    required this.levelCount,
    required this.levelLabel,
    required this.onLevelEnabled,
    required this.onLevelHelp,
    required this.onEditLevel,
    required this.bspOverlay,
    required this.onBsp,
    required this.onBspHelp,
    required this.chipOn,
    required this.onChip,
    required this.onChipHelp,
    this.chipBaseMode = ChipBaseMode.range,
    this.onChipBaseMode,
    this.chipBaseStatus = '',
    this.chipDecayEnabled = true,
    this.onChipDecayChanged,
    this.chipDecayK = 1.0,
    this.onChipDecayKSubmitted,
    required this.peakOn,
    required this.peakEditable,
    required this.onPeak,
    required this.bucketStep,
    required this.onBucketSubmitted,
    this.histogramBins = 200,
    this.onHistogramBinsSubmitted,
    required this.onMath,
    required this.onMathHelp,
    required this.backtestOpen,
    required this.onBacktest,
    required this.searchRunning,
    required this.onSearch,
    required this.onSearchHelp,
    required this.onLastSearch,
    required this.onSearchParams,
    required this.statRunning,
    required this.onStats,
    required this.onStatsHelp,
    required this.onStatsParams,
    required this.mlActive,
    required this.onMl,
    required this.onMlHelp,
    required this.onExitMl,
    required this.interactionOverride,
    required this.useAndroid,
    required this.onInteraction,
    required this.onProbe,
    required this.syncLine,
    required this.onSync,
    // 2026-12-15：GitHub 缓存云同步（可选，旧调用点不受影响）
    this.cloudSyncEnabled = false,
    this.onCloudSyncEnabled,
    this.cloudProxy = '',
    this.onCloudProxySubmitted,
    this.cloudSyncLine = '',
    // MARKET_PATCH_20261208：行情页新增项（全部可选，旧调用点不受影响）
    this.onCodeSubmitted,
    this.nativeQuote = false,
    this.onNativeQuote,
    this.firstNTicks = 0,
    this.onFirstNTicks,
    this.firstNBars = 0,
    this.onFirstNBars,
    this.fullHistory = false,
    this.onFullHistory,
    // 2026-12-08：显式「加载数据」按钮
    this.onLoadData,
    this.loading = false,
    // 2026-12-12：默认数据（上次成功加载的 股票+周期+区间）与缓存副本
    this.defaultQuoteText,
    this.cachePathText,
    this.onOpenCacheDir,
  });

  final int deskIndex;
  final ValueChanged<int> onDeskIndex;
  final bool forMobileSheet;
  final bool busy;
  final bool bootstrapping;
  final List<String> codes;
  final String? selectedCode;
  final VoidCallback onRefreshStocks;
  final ValueChanged<String> onStockSelected;
  final VoidCallback onPickStock;
  final Map<String, String> periods;
  final String period;
  final ValueChanged<String> onPeriodSelected;
  final VoidCallback onPeriodHelp;
  final String beginText;
  final String endText;
  final VoidCallback? onPickBegin;
  final VoidCallback? onPickEnd;
  final VoidCallback? onEditOhlc;
  final VoidCallback onOhlcHelp;
  final VoidCallback? onTickDraw;
  final VoidCallback onTickDrawHelp;
  final VoidCallback? onKlineDraw;
  final VoidCallback onKlineDrawHelp;
  final bool telegramEnabled;
  final VoidCallback? onTelegram;
  final TelegramSettings telegramSettings;
  final String dataRoot;
  final Future<String> Function(TelegramSettings draft) onCreateUploadTask;
  final Future<void> Function(String shareDir) onShareDir;
  final bool truncationOn;
  final ValueChanged<bool>? onTruncation;
  final VoidCallback onTruncationHelp;
  final PreFirstFractalUnitMode unitMode;
  final ValueChanged<PreFirstFractalUnitMode>? onUnitMode;
  final VoidCallback onUnitHelp;
  final bool buildingDash;
  final ValueChanged<bool>? onBuildingDash;
  final VoidCallback onBuildingHelp;
  final bool levelEnabled;
  final int levelCount;
  final String levelLabel;
  final ValueChanged<bool> onLevelEnabled;
  final VoidCallback onLevelHelp;
  final VoidCallback? onEditLevel;
  final bool bspOverlay;
  final ValueChanged<bool>? onBsp;
  final VoidCallback onBspHelp;
  final bool chipOn;
  final ValueChanged<bool>? onChip;
  final VoidCallback onChipHelp;
  /// 筹码累计口径：当前区间 / 上市日起全历史底座。
  final ChipBaseMode chipBaseMode;
  final ValueChanged<ChipBaseMode>? onChipBaseMode;
  /// 底座状态（根数/区间/加载中/失败回退），空串不显示。
  final String chipBaseStatus;
  /// 筹码换手率衰减开关。
  final bool chipDecayEnabled;
  final ValueChanged<bool>? onChipDecayChanged;
  /// 换手衰减系数 k（0=不衰减，1=标准换手率）。
  final double chipDecayK;
  final ValueChanged<String>? onChipDecayKSubmitted;
  final bool peakOn;
  final bool peakEditable;
  final ValueChanged<bool>? onPeak;
  final double bucketStep;
  final ValueChanged<String> onBucketSubmitted;
  /// 陈浩直方图档数（32..200，越大柱子越细）。
  final int histogramBins;
  final ValueChanged<String>? onHistogramBinsSubmitted;
  final VoidCallback? onMath;
  final VoidCallback onMathHelp;
  final bool backtestOpen;
  final VoidCallback? onBacktest;
  final bool searchRunning;
  final VoidCallback? onSearch;
  final VoidCallback onSearchHelp;
  final VoidCallback? onLastSearch;
  final VoidCallback? onSearchParams;
  final bool statRunning;
  final VoidCallback? onStats;
  final VoidCallback onStatsHelp;
  final VoidCallback? onStatsParams;
  final bool mlActive;
  final VoidCallback? onMl;
  final VoidCallback onMlHelp;
  final VoidCallback onExitMl;
  final bool? interactionOverride;
  final bool useAndroid;
  final ValueChanged<bool?> onInteraction;
  final VoidCallback? onProbe;
  final String syncLine;
  final VoidCallback? onSync;

  /// GitHub 缓存云同步（2026-12-15）。
  final bool cloudSyncEnabled;
  final ValueChanged<bool>? onCloudSyncEnabled;
  final String cloudProxy;
  final ValueChanged<String>? onCloudProxySubmitted;
  final String cloudSyncLine;

  /// 标的栏手输代码（6 位 / test）；为空则不显示输入框。
  final ValueChanged<String>? onCodeSubmitted;

  /// 行情获取模式：true = 原生 K 线直拉。
  final bool nativeQuote;
  final ValueChanged<bool>? onNativeQuote;

  /// 上市日起前 N 根分笔（0 = 关闭）。
  final int firstNTicks;
  final ValueChanged<String>? onFirstNTicks;

  /// 上市日起前 N 根原生 K 线（0 = 关闭）。
  final int firstNBars;
  final ValueChanged<String>? onFirstNBars;

  /// 原生直拉 + 日线：一次性拉取上市日至最新的全部日 K。
  final bool fullHistory;
  final ValueChanged<bool>? onFullHistory;

  /// 显式「加载数据」按钮。
  final VoidCallback? onLoadData;

  /// 正在加载：按钮显示进度文案并禁用。
  final bool loading;

  /// 默认数据摘要（上次成功加载的 股票+周期+区间）；null = 尚无记录。
  final String? defaultQuoteText;

  /// 缓存副本路径（绝对路径）；null = 该标的没有缓存副本（如 test）。
  final String? cachePathText;

  /// 打开缓存所在目录。
  final VoidCallback? onOpenCacheDir;

  String get _periodLabel => periods[period] ?? period;

  String _unitShort(PreFirstFractalUnitMode mode) {
    switch (mode) {
      case PreFirstFractalUnitMode.off:
        return '经典';
      case PreFirstFractalUnitMode.seedBox:
        return '种子框';
      case PreFirstFractalUnitMode.highHigh:
        return '高高';
      case PreFirstFractalUnitMode.lowLow:
        return '低低';
    }
  }

  @override
  Widget build(BuildContext context) {
    final researchBits = <String>[
      if (backtestOpen) '回测开',
      if (searchRunning) '寻优中',
      if (statRunning) '计优中',
      if (mlActive) '学习中',
    ];
    return SettingsDesk(
      index: deskIndex,
      onChanged: onDeskIndex,
      sections: [
        SettingsDeskSection(
          title: '行情',
          railLabel: '行情',
          icon: Icons.show_chart,
          summary:
              '${selectedCode ?? "未选股票"} · $_periodLabel${nativeQuote ? " · 原生" : ""}${firstNTicks > 0 ? " · 前$firstNTicks笔" : ""}',
          searchTerms:
              '数据与加载 股票 代码 5位 6位 周期 时间 加载 电报 Telegram 画板 OHLC 分笔 K线 上传 行情获取模式 原生 日线 周线 上市日 前N笔',
          children: _marketChildren(),
        ),
        SettingsDeskSection(
          title: '结构',
          railLabel: '结构',
          icon: Icons.account_tree_outlined,
          summary:
              '首框 ${_unitShort(unitMode)} · ${levelEnabled ? "$levelCount 窗" : "单图"}',
          searchTerms: '主图显示 主图 截断 首框 早生成 高高 低低 种子 虚线 分窗 窗口 买卖 BSP',
          children: _structureChildren(),
        ),
        SettingsDeskSection(
          title: '分布',
          railLabel: '分布',
          icon: Icons.bar_chart,
          summary:
              '${chipOn ? "分布开" : "分布关"} · 桶宽 ${bucketStep.toStringAsFixed(2)}',
          searchTerms: '筹码 笔数 峰 桶宽 数学 指标 参数',
          children: _distributionChildren(),
        ),
        SettingsDeskSection(
          title: '研究',
          railLabel: '研究',
          icon: Icons.science_outlined,
          summary: researchBits.isEmpty ? '回测 · 寻优 · 计优' : researchBits.join(' · '),
          searchTerms: '分析与指标 回测 寻优 计优 机器学习 学习 策略',
          children: _researchChildren(),
        ),
        SettingsDeskSection(
          title: '工作台',
          railLabel: '工作台',
          icon: Icons.tune,
          summary:
              '${AppThemeController.instance.mode.label} · ${useAndroid ? "安卓" : "Windows"}',
          searchTerms: '界面与操作 维护与同步 主题 暖色 亮度 交互 同步 排查 复制',
          children: _benchChildren(),
        ),
      ],
    );
  }

  List<Widget> _marketChildren() {
    return [
      const SettingsGroupLabel('标的'),
      if (forMobileSheet)
        SettingsOutlinedButton(
          label: selectedCode == null
              ? '选择股票 (${codes.length})'
              : '股票：$selectedCode',
          icon: Icons.list_alt,
          onPressed: bootstrapping || busy || codes.isEmpty ? null : onPickStock,
        )
      else
        DropdownButtonFormField<String>(
          key: ValueKey(selectedCode),
          isExpanded: true,
          onTap: onRefreshStocks,
          initialValue: codes.contains(selectedCode) ? selectedCode : null,
          hint: Text(codes.isEmpty ? '无股票' : '选择股票'),
          decoration: InputDecoration(
            labelText: '股票 (${codes.length})',
            isDense: true,
            border: const OutlineInputBorder(),
          ),
          items: [
            for (final code in codes)
              DropdownMenuItem(
                value: code,
                child: Text(code, overflow: TextOverflow.ellipsis),
              ),
          ],
          onChanged: bootstrapping || codes.isEmpty
              ? null
              : (value) {
                  if (value != null) onStockSelected(value);
                },
        ),
      if (onCodeSubmitted != null)
        SettingsCommitField(
          label: '代码输入',
          value: selectedCode ?? '',
          hint: '6 位代码或 test，回车确认',
          helper: '直接输入代码即可切换标的（不必在下拉列表里）',
          enabled: !busy && !bootstrapping,
          onSubmit: onCodeSubmitted!,
        ),
      DropdownButtonFormField<String>(
        key: ValueKey(period),
        isExpanded: true,
        initialValue: periods.containsKey(period) ? period : 'tick',
        decoration: InputDecoration(
          labelText: '周期',
          isDense: true,
          border: const OutlineInputBorder(),
          suffixIconConstraints: const BoxConstraints(minWidth: 32, minHeight: 32),
          suffixIcon: settingsHelpIcon(
            onPressed: onPeriodHelp,
            tooltip: '周期说明',
          ),
        ),
        items: [
          for (final entry in periods.entries)
            DropdownMenuItem(
              value: entry.key,
              child: Text(entry.value, overflow: TextOverflow.ellipsis),
            ),
        ],
        onChanged: bootstrapping
            ? null
            : (value) => onPeriodSelected(value ?? 'tick'),
      ),
      const SettingsGroupLabel('行情获取模式'),
      SettingsChoiceCards<bool>(
        label: '数据模式',
        helper: nativeQuote
            ? '原生 K 线直拉：日/周/月等直接取通达信原生 K 线；分笔周期与 test 仍走分笔。前 N 笔与 Telegram 属分笔模式，已置灰。'
            : '分笔聚合：除分笔外各周期均由分笔聚合（默认）。切换模式后需点「加载数据」才生效。',
        value: nativeQuote,
        onChanged: onNativeQuote,
        layout: SettingsChoiceLayout.grid,
        options: const [
          SettingsChoiceOption(
            value: false,
            title: '分笔聚合',
            tooltip: '各周期由分笔聚合；可用前 N 笔与 Telegram 数据源',
          ),
          SettingsChoiceOption(
            value: true,
            title: '原生 K 线直拉',
            tooltip: '日/周/月等直接拉原生 K 线；分笔周期与 test 仍走分笔',
          ),
        ],
      ),
      const SettingsGroupLabel('区间'),
      _dateField(
        label: '加载起始时间',
        value: nativeQuote && period == '1d' && fullHistory
            ? '全量模式：自上市日起（忽略起止时间）'
            : beginText,
        onTap: nativeQuote && period == '1d' && fullHistory ? null : onPickBegin,
      ),
      _dateField(
        label: '加载截止时间',
        value: nativeQuote && period == '1d' && fullHistory
            ? '全量模式：至最新（忽略起止时间）'
            : endText,
        onTap: nativeQuote && period == '1d' && fullHistory ? null : onPickEnd,
      ),
      if (onFirstNTicks != null)
        SettingsCommitField(
          label: '上市日起前 N 根分笔',
          value: '$firstNTicks',
          helper: nativeQuote
              ? '原生 K 线直拉模式下不可用；切回「分笔聚合」后可设置（0 = 关闭，大于 0 时忽略起止时间；test 不适用）'
              : '0 = 关闭；大于 0 时忽略上面的起止时间，从标的上市日起只取前 N 根分笔（test 不适用）',
          enabled: !nativeQuote && !busy && !bootstrapping,
          keyboardType: TextInputType.number,
          onSubmit: onFirstNTicks!,
        ),
      if (onFirstNBars != null)
        SettingsCommitField(
          label: '上市日起前 N 根 K 线',
          value: '$firstNBars',
          helper: !nativeQuote
              ? '仅「原生 K 线直拉」模式下可用；切到原生模式后可设置（0 = 关闭，大于 0 时忽略起止时间；test 不适用）'
              : (fullHistory
                  ? '全量数据已开启，本项被忽略；关闭全量后生效（0 = 关闭；test 不适用）'
                  : '0 = 关闭；大于 0 时忽略起止时间，从标的上市日起只取前 N 根原生 K（test 不适用）'),
          enabled: nativeQuote && !fullHistory && !busy && !bootstrapping,
          keyboardType: TextInputType.number,
          onSubmit: onFirstNBars!,
        ),
      if (onFullHistory != null)
        SettingsSwitchRow(
          label: '获取全量数据',
          subtitle: !nativeQuote
              ? '仅原生直拉 + 日线可用；请先切到原生模式'
              : (period != '1d'
                  ? '仅日线可用；当前周期 ${periods[period] ?? period} 不支持全量'
                  : (fullHistory
                      ? '已开启：一次性拉取上市日至最新全部日 K（忽略起止时间与前 N 根）'
                      : '已关闭：按起止时间或前 N 根加载')),
          value: nativeQuote && period == '1d' && fullHistory,
          onChanged: (nativeQuote && period == '1d' && !busy && !bootstrapping)
              ? onFullHistory
              : null,
        ),
      const SettingsGroupLabel('加载'),
      if (onLoadData != null) ...[
        SettingsFilledButton(
          label: loading ? '加载中…' : '加载数据',
          icon: loading ? Icons.hourglass_top : Icons.download,
          onPressed: loading || busy || bootstrapping ? null : onLoadData,
        ),
        if (loading)
          const Padding(
            padding: EdgeInsets.only(top: 6),
            child: SizedBox(
              height: 16,
              width: 16,
              child: CircularProgressIndicator(strokeWidth: 2),
            ),
          ),
      ],
      _QuoteInfoRow(
        title: '默认数据（加载成功自动记录，下次启动按它加载）',
        value: defaultQuoteText ?? '尚无记录；首次加载成功后写入 a_Data/.default_quote.json',
        icon: Icons.bookmark_added_outlined,
      ),
      _QuoteInfoRow(
        title: '数据缓存文件（a_Data/.kline_cache，只作可查副本）',
        value: cachePathText ?? (selectedCode == 'test'
            ? 'test 直接使用 a_Data/test 下的自定义数据，不另写缓存'
            : '尚未生成；加载成功后写入 CSV 副本'),
        icon: Icons.folder_open,
        onOpen: onOpenCacheDir,
      ),
      if (selectedCode == 'test') ...[
        const SettingsGroupLabel('自定义'),
        SettingsOutlinedButton(
          label: '编辑/加载自定义 OHLC',
          icon: Icons.edit_note,
          onPressed: onEditOhlc,
          onHelp: onOhlcHelp,
          helpTooltip: '自定义 OHLC 说明',
        ),
        SettingsOutlinedButton(
          label: '分笔画板',
          icon: Icons.gesture,
          onPressed: onTickDraw,
          onHelp: onTickDrawHelp,
          helpTooltip: '分笔画板说明',
        ),
        SettingsOutlinedButton(
          label: 'K线画板',
          icon: Icons.candlestick_chart,
          onPressed: onKlineDraw,
          onHelp: onKlineDrawHelp,
          helpTooltip: 'K线画板说明',
        ),
      ],
      const SettingsGroupLabel('数据源'),
      SettingsOutlinedButton(
        label: nativeQuote
            ? 'Telegram 数据源（原生模式下不可用）'
            : (telegramEnabled ? 'Telegram 数据源（已启用日线）' : 'Telegram 数据源'),
        icon: Icons.cloud_download_outlined,
        onPressed: nativeQuote ? null : onTelegram,
      ),
      SettingsReveal(
        title: '全市场分笔上传',
        subtitle: '两机共享进度，点开再读取',
        child: TicksFullUploadPanel(
          settings: telegramSettings,
          dataRoot: dataRoot,
          onCreateTask: onCreateUploadTask,
          onShareDir: onShareDir,
        ),
      ),
    ];
  }

  List<Widget> _structureChildren() {
    return [
      const SettingsGroupLabel('合并口径'),
      SettingsSwitchRow(
        label: '截断机制',
        value: truncationOn,
        subtitle: truncationOn ? '已开启（当前口径）' : '已关闭（旧吸收行为）',
        helpTooltip: '截断机制说明',
        onHelp: onTruncationHelp,
        onChanged: onTruncation,
      ),
      SettingsChoiceCards<PreFirstFractalUnitMode>(
        label: '层级早生成 / 首分型前合并框',
        helper: unitMode.shortHint,
        layout: SettingsChoiceLayout.grid,
        value: unitMode,
        helpTooltip: '层级早生成 / 首分型前合并框说明',
        onHelp: onUnitHelp,
        onChanged: onUnitMode,
        options: [
          for (final mode in PreFirstFractalUnitMode.values)
            SettingsChoiceOption(
              value: mode,
              title: _unitShort(mode),
              tooltip: mode.label,
            ),
        ],
      ),
      SettingsSwitchRow(
        label: '构建中/未确认虚线',
        value: buildingDash,
        subtitle: buildingDash ? '已开启（构建中元素虚线）' : '已关闭（全部实线）',
        helpTooltip: '构建中/未确认虚线说明',
        onHelp: onBuildingHelp,
        onChanged: onBuildingDash,
      ),
      const SettingsGroupLabel('层级分窗'),
      SettingsSwitchRow(
        label: '层级分窗',
        value: levelEnabled,
        subtitle: levelEnabled
            ? '已开启（$levelCount 窗，每窗都能步进/缩放）'
            : '已关闭（单图集成，与原来完全一致）',
        helpTooltip: '层级分窗说明',
        onHelp: onLevelHelp,
        onChanged: onLevelEnabled,
      ),
      SettingsLinkRow(
        title: '窗口数量与每窗层级',
        subtitle: levelEnabled
            ? '当前：$levelLabel'
            : '开关关闭时不可调；请先打开上面的层级分窗',
        icon: Icons.grid_view,
        enabled: levelEnabled,
        onTap: onEditLevel,
      ),
      const SettingsGroupLabel('标记'),
      SettingsSwitchRow(
        label: 'BSP对错叠加X',
        value: bspOverlay,
        subtitle: bspOverlay
            ? '已开启（错标叠加X，对的不叠加）'
            : '已关闭（只显示原 Kn类BS 标记）',
        helpTooltip: 'BSP对错叠加说明',
        onHelp: onBspHelp,
        onChanged: onBsp,
      ),
    ];
  }

  List<Widget> _distributionChildren() {
    return [
      const SettingsGroupLabel('筹码与笔数'),
      SettingsSwitchRow(
        label: '筹码分布·峰线 / 笔数分布',
        value: chipOn,
        subtitle: chipOn ? '已开启（右侧峰线 + 左侧笔数，仅 K0；勾主图「筹码分布直方图」时右侧分两列：峰线在内、直方图在外，可同时显示）' : '已关闭',
        helpTooltip: '筹码分布·峰线 说明',
        onHelp: onChipHelp,
        onChanged: onChip,
      ),
      SettingsChoiceCards<ChipBaseMode>(
        label: '筹码累计口径',
        value: chipBaseMode,
        helper: chipBaseMode == ChipBaseMode.listing
            ? (chipBaseStatus.isEmpty
                ? '默认：上市日起累计；同周期底座，直方图/峰线/副图/冻结仓/回测共用'
                : chipBaseStatus)
            : '当前区间：从本次加载的第一根开始累计（旧口径）',
        options: const [
          SettingsChoiceOption(
            value: ChipBaseMode.listing,
            title: '上市日起（默认）',
            tooltip: '用同周期全历史底座补上区间之前的筹码：原生 TDX 上市日起全量，test 股用本地文件全量；tick 周期不适用',
          ),
          SettingsChoiceOption(
            value: ChipBaseMode.range,
            title: '当前区间',
            tooltip: '只统计本次「加载数据」所选区间内的筹码（旧行为）',
          ),
        ],
        layout: SettingsChoiceLayout.grid,
        onChanged: onChipBaseMode,
      ),
      SettingsSwitchRow(
        label: '筹码换手衰减',
        value: chipDecayEnabled,
        subtitle: chipDecayEnabled
            ? '已开启（按真实流通股本算换手率，C_t = C_{t-1}×(1-换手率×k) + 当根筹码；峰线与直方图共用）'
            : '已关闭（不衰减，历史筹码全量累加）',
        onChanged: onChipDecayChanged,
      ),
      SettingsCommitField(
        label: '换手衰减系数 k',
        value: chipDecayK.toStringAsFixed(2),
        enabled: !busy && chipDecayEnabled && onChipDecayKSubmitted != null,
        onSubmit: onChipDecayKSubmitted ?? (_) {},
        helper: '0~5，默认 1.00（标准换手率）；越小衰减越慢，0 等同关闭',
      ),
      SettingsSwitchRow(
        label: '峰延长线',
        value: peakOn,
        subtitle: peakOn ? '已开启（±1同色、±2同色…；框内 INn 另色）' : '已关闭',
        onChanged: peakEditable ? onPeak : null,
      ),
      SettingsBucketField(
        step: bucketStep,
        enabled: !busy,
        onSubmit: onBucketSubmitted,
      ),
      SettingsCommitField(
        label: '筹码直方图档数',
        value: '$histogramBins',
        enabled: !busy && onHistogramBinsSubmitted != null,
        onSubmit: onHistogramBinsSubmitted ?? (_) {},
        helper: '整数 32~200，越大柱子越细：把可见价段分成多少条（与全历史价格跨度无关，筹码形状同 0.01 元桶宽）；回车或点到外面生效',
      ),
      const SettingsGroupLabel('数学指标'),
      SettingsLinkRow(
        title: '数学指标参数',
        subtitle: '均线、通道、布林、MACD、Demark、背驰率',
        icon: Icons.functions,
        enabled: onMath != null,
        onTap: onMath,
        trailing: Icons.tune,
      ),
      Align(
        alignment: Alignment.centerRight,
        child: TextButton.icon(
          onPressed: onMathHelp,
          icon: const Icon(Icons.help_outline, size: 16),
          label: const Text('数学指标说明'),
        ),
      ),
    ];
  }

  List<Widget> _researchChildren() {
    return [
      SettingsCommandTile(
        title: backtestOpen ? '策略回测（已打开）' : '策略回测',
        subtitle: '用当前冻结账回放买卖',
        icon: Icons.show_chart,
        onPressed: onBacktest,
      ),
      SettingsCommandTile(
        title: searchRunning ? '寻优（进行中）' : '寻优',
        subtitle: '在已经走完的区间里找指标组合',
        icon: Icons.travel_explore,
        emphasized: true,
        onPressed: onSearch,
        onHelp: onSearchHelp,
        helpTooltip: '指标寻优说明',
        footer: Row(
          children: [
            Flexible(
              child: TextButton(
                onPressed: onLastSearch,
                child: const Text('上次寻优结果', overflow: TextOverflow.ellipsis),
              ),
            ),
            Flexible(
              child: TextButton(
                onPressed: onSearchParams,
                child: const Text('寻优参数', overflow: TextOverflow.ellipsis),
              ),
            ),
          ],
        ),
      ),
      SettingsCommandTile(
        title: statRunning ? '计优（进行中）' : '计优',
        subtitle: '统计各级别转折点上的指标',
        icon: Icons.analytics_outlined,
        emphasized: true,
        onPressed: onStats,
        onHelp: onStatsHelp,
        helpTooltip: '计优说明',
        footer: Align(
          alignment: Alignment.centerRight,
          child: TextButton(
            onPressed: onStatsParams,
            child: const Text('计优参数'),
          ),
        ),
      ),
      SettingsCommandTile(
        title: mlActive ? '机器学习（进行中）' : '机器学习',
        subtitle: mlActive ? '会话进行中，先退出再做别的研究' : '按当前股票训练、验证、测试',
        icon: Icons.psychology,
        emphasized: true,
        onPressed: onMl,
        onHelp: onMlHelp,
        helpTooltip: '机器学习说明',
      ),
      if (mlActive)
        SettingsOutlinedButton(
          label: '退出机器学习',
          icon: Icons.exit_to_app,
          onPressed: onExitMl,
        ),
    ];
  }

  List<Widget> _benchChildren() {
    final auto = interactionOverride == null;
    final interactionHelper = auto
        ? '自动：当前为${useAndroid ? "安卓" : "Windows"}交互'
        : (useAndroid ? '手动：安卓手势与布局' : '手动：Windows手势与布局');
    return [
      const SettingsGroupLabel('外观'),
      const ThemeChooser(),
      const SettingsGroupLabel('交互'),
      SettingsChoiceCards<bool?>(
        label: '交互模式',
        helper: interactionHelper,
        value: interactionOverride,
        onChanged: busy ? null : onInteraction,
        options: const [
          SettingsChoiceOption(value: null, title: '跟随系统', tooltip: '跟随系统自动'),
          SettingsChoiceOption(value: true, title: '安卓', tooltip: '安卓操作逻辑'),
          SettingsChoiceOption(value: false, title: 'Windows', tooltip: 'Windows操作逻辑'),
        ],
      ),
      const SettingsGroupLabel('维护'),
      SettingsOutlinedButton(
        label: '复制排查信息',
        icon: Icons.summarize,
        onPressed: onProbe,
      ),
      Text(
        '弹窗查看整合全文，底部「复制」一键带走；含页面状态、最近历史与验收探针，已去重精简。',
        style: TextStyle(fontSize: 11, height: 1.3, color: AppPalette.textSecondary),
      ),
      SettingsFilledButton(
        label: '双机同步',
        icon: Icons.sync,
        onPressed: onSync,
      ),
      Text(
        syncLine,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: TextStyle(fontSize: 11, height: 1.3, color: AppPalette.textSecondary),
      ),
      const SettingsGroupLabel('缓存云同步（GitHub）'),
      SettingsSwitchRow(
        label: '自动同步缓存到 GitHub',
        value: cloudSyncEnabled,
        subtitle: cloudSyncEnabled
            ? '已开：加载后自动上传缓存，加载时优先取云端缓存（离线可用）'
            : '已关：仅本地缓存，不上传不取云端',
        onChanged: onCloudSyncEnabled,
      ),
      if (cloudSyncEnabled)
        _cloudProxyField(
          label: 'git 代理（如 127.0.0.1:19828）',
          value: cloudProxy,
          onSubmitted: onCloudProxySubmitted,
        ),
      if (cloudSyncEnabled && cloudSyncLine.isNotEmpty)
        Text(
          cloudSyncLine,
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(fontSize: 11, height: 1.3, color: AppPalette.textSecondary),
        ),
    ];
  }

  Widget _cloudProxyField({
    required String label,
    required String value,
    required ValueChanged<String>? onSubmitted,
  }) {
    final ctrl = TextEditingController(text: value);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: TextField(
        controller: ctrl,
        enabled: onSubmitted != null,
        decoration: InputDecoration(
          labelText: label,
          helperText: '留空则用进程环境代理；本机 git 凭据自动复用，无需 token',
          isDense: true,
          border: const OutlineInputBorder(),
        ),
        onSubmitted: (v) => onSubmitted?.call(v.trim()),
      ),
    );
  }

  Widget _dateField({
    required String label,
    required String value,
    required VoidCallback? onTap,
  }) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(8),
      child: InputDecorator(
        decoration: InputDecoration(
          labelText: label,
          isDense: true,
          border: const OutlineInputBorder(),
          suffixIcon: Icon(
            Icons.calendar_today,
            size: 16,
            color: AppPalette.textSecondary,
          ),
        ),
        child: Text(
          value,
          style: TextStyle(fontSize: 12, color: AppPalette.textPrimary),
        ),
      ),
    );
  }
}

/// 筹码桶宽。回车或点到输入框外面都会提交，避免只改了字、口径没落地。
class SettingsBucketField extends StatefulWidget {
  const SettingsBucketField({
    super.key,
    required this.step,
    required this.enabled,
    required this.onSubmit,
  });

  final double step;
  final bool enabled;
  final ValueChanged<String> onSubmit;

  @override
  State<SettingsBucketField> createState() => _SettingsBucketFieldState();
}

class _SettingsBucketFieldState extends State<SettingsBucketField> {
  late final TextEditingController _controller;

  @override
  void initState() {
    super.initState();
    _controller = TextEditingController(text: widget.step.toStringAsFixed(2));
  }

  @override
  void didUpdateWidget(SettingsBucketField oldWidget) {
    super.didUpdateWidget(oldWidget);
    final next = widget.step.toStringAsFixed(2);
    if (oldWidget.step != widget.step && _controller.text != next) {
      _controller.text = next;
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _commit() {
    final next = _controller.text.trim();
    if (next == widget.step.toStringAsFixed(2)) return;
    widget.onSubmit(next);
  }

  @override
  Widget build(BuildContext context) {
    return TextFormField(
      controller: _controller,
      enabled: widget.enabled,
      decoration: const InputDecoration(
        labelText: '筹码分布桶宽',
        helperText: '最小 0.01，回车或点到外面生效；峰线、笔数分布和主图直方图共用',
        helperMaxLines: 2,
        isDense: true,
        border: OutlineInputBorder(),
      ),
      keyboardType: const TextInputType.numberWithOptions(decimal: true),
      onFieldSubmitted: (_) => _commit(),
      onTapOutside: (_) => _commit(),
    );
  }
}


/// 通用「输入后提交」文本框：回车或点到外面提交；同一内容不重复提交。 // MARKET_PATCH_20261208
class SettingsCommitField extends StatefulWidget {
  const SettingsCommitField({
    super.key,
    required this.label,
    required this.value,
    required this.enabled,
    required this.onSubmit,
    this.helper,
    this.hint,
    this.keyboardType,
  });

  final String label;
  final String value;
  final bool enabled;
  final ValueChanged<String> onSubmit;
  final String? helper;
  final String? hint;
  final TextInputType? keyboardType;

  @override
  State<SettingsCommitField> createState() => _SettingsCommitFieldState();
}

class _SettingsCommitFieldState extends State<SettingsCommitField> {
  late final TextEditingController _controller;
  String _lastSubmitted = '';

  @override
  void initState() {
    super.initState();
    _controller = TextEditingController(text: widget.value);
    _lastSubmitted = widget.value;
  }

  @override
  void didUpdateWidget(SettingsCommitField oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.value != widget.value && _controller.text != widget.value) {
      _controller.text = widget.value;
    }
    if (oldWidget.value != widget.value) {
      _lastSubmitted = widget.value;
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _commit() {
    final next = _controller.text.trim();
    if (next == _lastSubmitted) return;
    _lastSubmitted = next;
    widget.onSubmit(next);
  }

  @override
  Widget build(BuildContext context) {
    return TextFormField(
      controller: _controller,
      enabled: widget.enabled,
      decoration: InputDecoration(
        labelText: widget.label,
        hintText: widget.hint,
        helperText: widget.helper,
        helperMaxLines: 3,
        isDense: true,
        border: const OutlineInputBorder(),
      ),
      keyboardType: widget.keyboardType,
      onFieldSubmitted: (_) => _commit(),
      onTapOutside: (_) => _commit(),
    );
  }
}

/// 只读信息行：标题 + 值（可多行）+ 可选「打开目录」按钮。
/// 2026-12-12：用于展示「默认数据」与「数据缓存文件」。
class _QuoteInfoRow extends StatelessWidget {
  const _QuoteInfoRow({
    required this.title,
    required this.value,
    required this.icon,
    this.onOpen,
  });

  final String title;
  final String value;
  final IconData icon;
  final VoidCallback? onOpen;

  @override
  Widget build(BuildContext context) {
    return Container(
      margin: const EdgeInsets.only(bottom: 6),
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
      decoration: BoxDecoration(
        color: AppPalette.surfaceAlt
            .withValues(alpha: AppPalette.isDark ? 0.4 : 1),
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: AppPalette.border),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, size: 16, color: AppPalette.accent),
          const SizedBox(width: 8),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: TextStyle(
                    fontSize: 11,
                    color: AppPalette.textSecondary,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  value,
                  maxLines: 3,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 12,
                    color: AppPalette.textPrimary,
                  ),
                ),
              ],
            ),
          ),
          if (onOpen != null)
            IconButton(
              icon: const Icon(Icons.folder_open, size: 16),
              tooltip: '打开缓存目录',
              visualDensity: VisualDensity.compact,
              onPressed: onOpen,
            ),
        ],
      ),
    );
  }
}
