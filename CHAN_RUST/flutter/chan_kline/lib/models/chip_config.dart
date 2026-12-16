import 'package:flutter/material.dart';

import 'peak_rank_config.dart';
import 'package:chan_kline/theme/app_palette.dart';

/// 筹码/笔数峰延长线线型：solid 全实线 / dashed 全虚线 / bySign 按符号（+虚 −实 IN实）。
enum PeakLineMode {
  solid,
  dashed,
  bySign,
}

/// 筹码累计口径。
/// - [listing]：默认。先用全历史底座补区间首根之前的筹码，再接到区间；
///   原生 TDX 走真上市日全量，test 股走本地文件全量。
/// - [range]：从本次「加载数据」所选区间的第一根开始累计（旧行为）。
enum ChipBaseMode {
  range,
  listing,
}

ChipBaseMode chipBaseModeFromJson(Map<String, dynamic>? json) {
  final name = json?['baseMode'] as String?;
  if (name == null) return ChipBaseMode.listing;
  return ChipBaseMode.values.firstWhere(
    (e) => e.name == name,
    orElse: () => ChipBaseMode.listing,
  );
}

/// 主图直方图可见价段重采样条数范围（与 ChenhaoChip.minBins/maxBins 对齐，避免 models 反向依赖 compute）。
const int kMinHistogramBins = 32;
const int kMaxHistogramBins = 200;
int _clampHistogramBins(int n) =>
    n < kMinHistogramBins ? kMinHistogramBins
    : (n > kMaxHistogramBins ? kMaxHistogramBins : n);

/// 配置反序列化兼容：新版读 peakLineMode；旧版 peakLineDashed(bool) 映射
/// true→dashed、false→solid；两者皆无则默认 bySign。
PeakLineMode peakLineModeFromJson(Map<String, dynamic>? json) {
  final name = json?['peakLineMode'] as String?;
  if (name != null) {
    return PeakLineMode.values.firstWhere(
      (e) => e.name == name,
      orElse: () => PeakLineMode.bySign,
    );
  }
  final old = json?['peakLineDashed'] as bool?;
  if (old != null) return old ? PeakLineMode.dashed : PeakLineMode.solid;
  return PeakLineMode.bySign;
}

/// 筹码分布配置（进程内；与 Skill 字段对齐）。
class ChipConfig {
  const ChipConfig({
    this.enabled = false,
    this.baseMode = ChipBaseMode.listing,
    this.bucketStep = 0.01,
    this.histogramBins = 200,
    this.stretchLevel = 5,
    this.peakRankMode = PeakRankMode.spatial,
    this.maxOuterRank = 5,
    this.maxInBoxRank = 3,
    this.chipPeakPureRank = 7,
    this.paneWidth = 88,
    this.sColor,
    this.bColor,
    this.wColor,
    this.peakLineEnabled = false,
    this.peakLineWidth = 1.2,
    this.peakLineMode = PeakLineMode.bySign,
    this.peakDotRadius = 2.5,
    this.decayEnabled = true,
    this.decayK = 1.0,
  });

  /// 总开关（与副图勾选叠加：关则不画）
  final bool enabled;
  /// 筹码累计口径：当前区间 / 上市日起全历史底座。
  final ChipBaseMode baseMode;
  /// 价格桶宽（元）——峰线/笔数分布用。
  final double bucketStep;
  /// 主图「筹码分布直方图」把**可见价段**重采样成多少条（32..200，越大柱子越细）。
  /// 只在渲染层用；筹码分布/陈浩副图的数据口径不受它影响（数据与「峰线」同源细桶）。
  final int histogramBins;
  /// 对比度拉伸 1..20
  final int stretchLevel;
  /// 筹码峰编号：空间序 / 量级序（与笔数峰共用；纯量级已拆为主图独立指标）
  final PeakRankMode peakRankMode;
  /// 外侧 ±n 登记上限 3..7
  final int maxOuterRank;
  /// 框内 INn 档数 1..5
  final int maxInBoxRank;
  /// 纯量级筹码峰取前 N 个峰（1..12）
  final int chipPeakPureRank;
  /// 主图右侧筹码区单列宽度；峰线 + 直方图双列并排时每列以此为基准宽
  /// （双列总宽 = 2×base 且封顶窗口宽度 38%，见 [ChipPaneColumns.resolve]）。
  final double paneWidth;

  PeakRankConfig get peakRankConfig => PeakRankConfig(
        mode: peakRankMode,
        maxOuterRank: maxOuterRank,
        maxInBoxRank: maxInBoxRank,
      );

  /// 空间序方案配置（主图「筹码峰·空间序」指标）。
  PeakRankConfig get peakRankSpatialConfig => PeakRankConfig(
        mode: PeakRankMode.spatial,
        maxOuterRank: maxOuterRank,
        maxInBoxRank: maxInBoxRank,
      );

  /// 量级序方案配置（主图「筹码峰·量级序」指标）。
  PeakRankConfig get peakRankVolumeConfig => PeakRankConfig(
        mode: PeakRankMode.volume,
        maxOuterRank: maxOuterRank,
        maxInBoxRank: maxInBoxRank,
      );

  /// 纯量级方案配置（主图「筹码峰·纯量级」指标；忽略 OHLC，全局取前 N）。
  PeakRankConfig get peakRankPureConfig => PeakRankConfig(
        mode: PeakRankMode.pure,
        maxOuterRank: maxOuterRank,
        maxInBoxRank: maxInBoxRank,
        maxPureRank: chipPeakPureRank,
      );
  /// 显式配色；null = 跟随当前主题（切浅色/护眼时筹码柱一起变）。
  final Color? sColor;
  final Color? bColor;
  /// 灰度（无方向分笔）柱色
  final Color? wColor;

  Color get sColorResolved => sColor ?? AppPalette.rgb(0xC722C55E);
  Color get bColorResolved => bColor ?? AppPalette.rgb(0xC7DC2626);
  Color get wColorResolved => wColor ?? AppPalette.rgb(0xC79CA3AF);
  final bool peakLineEnabled;
  final double peakLineWidth;
  final PeakLineMode peakLineMode;
  final double peakDotRadius;
  /// 是否按真实换手率做筹码衰减（通达信口径：C_t = C_{t-1}×(1-换手×k) + 当根筹码）。
  final bool decayEnabled;
  /// 换手衰减系数 k：0=不衰减，1=标准换手率，可调。
  final double decayK;

  ChipConfig copyWith({
    bool? enabled,
    ChipBaseMode? baseMode,
    double? bucketStep,
    int? histogramBins,
    int? stretchLevel,
    PeakRankMode? peakRankMode,
    int? maxOuterRank,
    int? maxInBoxRank,
    int? chipPeakPureRank,
    double? paneWidth,
    Color? sColor,
    Color? bColor,
    Color? wColor,
    bool? peakLineEnabled,
    double? peakLineWidth,
    PeakLineMode? peakLineMode,
    double? peakDotRadius,
    bool? decayEnabled,
    double? decayK,
  }) {
    return ChipConfig(
      enabled: enabled ?? this.enabled,
      baseMode: baseMode ?? this.baseMode,
      bucketStep: bucketStep ?? this.bucketStep,
      histogramBins: histogramBins ?? this.histogramBins,
      stretchLevel: stretchLevel ?? this.stretchLevel,
      peakRankMode: peakRankMode ?? this.peakRankMode,
      maxOuterRank: maxOuterRank ?? this.maxOuterRank,
      maxInBoxRank: maxInBoxRank ?? this.maxInBoxRank,
      chipPeakPureRank: chipPeakPureRank ?? this.chipPeakPureRank,
      paneWidth: paneWidth ?? this.paneWidth,
      sColor: sColor ?? this.sColor,
      bColor: bColor ?? this.bColor,
      wColor: wColor ?? this.wColor,
      peakLineEnabled: peakLineEnabled ?? this.peakLineEnabled,
      peakLineWidth: peakLineWidth ?? this.peakLineWidth,
      peakLineMode: peakLineMode ?? this.peakLineMode,
      peakDotRadius: peakDotRadius ?? this.peakDotRadius,
      decayEnabled: decayEnabled ?? this.decayEnabled,
      decayK: decayK ?? this.decayK,
    );
  }

  Map<String, dynamic> toJson() => {
        'enabled': enabled,
        'baseMode': baseMode.name,
        'bucketStep': bucketStep,
        'histogramBins': histogramBins,
        'stretchLevel': stretchLevel,
        'peakRankMode': peakRankMode.name,
        'maxOuterRank': maxOuterRank,
        'maxInBoxRank': maxInBoxRank,
        'chipPeakPureRank': chipPeakPureRank,
        'paneWidth': paneWidth,
        'peakLineEnabled': peakLineEnabled,
        'peakLineWidth': peakLineWidth,
        'peakLineMode': peakLineMode.name,
        'decayEnabled': decayEnabled,
        'decayK': decayK,
      };

  factory ChipConfig.fromJson(Map<String, dynamic>? json) {
    if (json == null) return const ChipConfig();
    return ChipConfig(
      enabled: json['enabled'] as bool? ?? false,
      baseMode: chipBaseModeFromJson(json),
      bucketStep: (json['bucketStep'] as num?)?.toDouble() ?? 0.01,
      histogramBins: _clampHistogramBins(
          (json['histogramBins'] as num?)?.toInt() ?? 200),
      stretchLevel: (json['stretchLevel'] as num?)?.toInt() ?? 5,
      peakRankMode: PeakRankConfig.fromJson(json).mode,
      maxOuterRank: (json['maxOuterRank'] as num?)?.toInt() ?? 5,
      maxInBoxRank: (json['maxInBoxRank'] as num?)?.toInt() ?? 3,
      chipPeakPureRank: (json['chipPeakPureRank'] as num?)?.toInt() ?? 7,
      paneWidth: (json['paneWidth'] as num?)?.toDouble() ?? 88,
      peakLineEnabled: json['peakLineEnabled'] as bool? ?? false,
      peakLineWidth: (json['peakLineWidth'] as num?)?.toDouble() ?? 1.2,
      peakLineMode: peakLineModeFromJson(json),
      decayEnabled: json['decayEnabled'] as bool? ?? true,
      decayK: ((json['decayK'] as num?)?.toDouble() ?? 1.0)
          .clamp(0.0, 5.0)
          .toDouble(),
    );
  }

  @override
  bool operator ==(Object other) =>
      other is ChipConfig &&
      other.enabled == enabled &&
      other.baseMode == baseMode &&
      other.bucketStep == bucketStep &&
      other.histogramBins == histogramBins &&
      other.stretchLevel == stretchLevel &&
      other.peakRankMode == peakRankMode &&
      other.maxOuterRank == maxOuterRank &&
      other.maxInBoxRank == maxInBoxRank &&
      other.chipPeakPureRank == chipPeakPureRank &&
      other.paneWidth == paneWidth &&
      other.sColor == sColor &&
      other.bColor == bColor &&
      other.wColor == wColor &&
      other.peakLineEnabled == peakLineEnabled &&
      other.peakLineWidth == peakLineWidth &&
      other.peakLineMode == peakLineMode &&
      other.peakDotRadius == peakDotRadius &&
      other.decayEnabled == decayEnabled &&
      other.decayK == decayK;

  @override
  int get hashCode => Object.hash(
        enabled,
        baseMode,
        bucketStep,
        histogramBins,
        stretchLevel,
        peakRankMode,
        maxOuterRank,
        maxInBoxRank,
        chipPeakPureRank,
        paneWidth,
        sColor,
        bColor,
        wColor,
        peakLineEnabled,
        peakLineWidth,
        peakLineMode,
        peakDotRadius,
        decayEnabled,
        decayK,
      );
}
