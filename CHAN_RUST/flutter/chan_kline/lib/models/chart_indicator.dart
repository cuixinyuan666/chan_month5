import '../data/crawler_levels.dart';
import '../data/crawler_margin.dart';
import '../data/crawler_billboard.dart';
import '../data/crawler_baidu.dart';
import '../data/crawler_eastmoney.dart';
import '../data/crawler_tv.dart';
import 'divergence_algo.dart';
import 'k0_line.dart';
import 'level_models.dart';

/// 主图指标：连线 / 合并框 / KN线 / 中枢 / 延伸类 / 均线通道 / 筹码分布直方图。
/// （「筹码分布·峰线」仍由设置面板总开关控制；主图指标「筹码分布直方图」与峰线可并排同显，仅 K0）
enum MainIndicatorKind {
  line,
  combine,
  kn,
  zs,
  /// K{n}三极平行线（前三确认分型：两同定斜率，过异型向右）
  fxTripleParallel,
  /// K{n}顶底对弦线（前四确认分型：两顶线+两底线向右）
  fxQuadPair,
  /// K{n}对弦平移线（ab斜率平移至c点）
  fxChordTranslated,
  /// K{n}无脑买入线段：相邻两段价格区间完全分开才出标记
  wnmrSegment,
  /// Kn趋势线（父段内子线端点拟合支撑/压力；子线层同号）
  trendLine,
  /// K{n}底极贴合线（父段内底分型极点距离最小拟合）
  fxBottomSnug,
  /// K{n}顶极贴合线（父段内顶分型极点距离最小拟合）
  fxTopSnug,
  /// Kn均线（收盘价滑窗 MEAN；kn 同中枢显示层）
  meanLine,
  /// Kn通道（收盘价滑窗 MAX/MIN；kn 同中枢显示层）
  trendChannel,
  /// Kn布林带（MID/UP/DOWN；kn 同中枢）
  boll,
  /// Kn唐奇安通道（UP=HHV(high,N)/MID/DOWN=LLV(low,N)；kn 同中枢）
  donchian,
  /// Kn回归通道（父层连线绑定：基准=父层 K{n+1}连线最后一段，外推到 asOf；kn 同中枢）
  regressionChannel,
  /// Kn Demark（setup/countdown/完成信号；kn 同中枢；主图标注）
  demark,
  /// Kn步进节奏（old step_rhythm；与 Kn连线同号；主图价轴挂点）
  stepRhythm,
  /// K0筹码峰价折线（仅 kn=0；空间序：-1/+1 两轨；读 ChipPeakFreezeStore）
  chipPeakSpatial,
  /// K0筹码峰价折线（仅 kn=0；量级序：各区内按筹码量从大到小；读 ChipPeakFreezeStore）
  chipPeakVolume,
  /// K0纯量级筹码峰（仅 kn=0；忽略 OHLC 区间，全局按峰位 total 取前 N；读 ChipPeakFreezeStore）
  chipPeakPure,
  /// 成本均线（陈浩 CYC；仅 K0；5/13/34/无穷，量价加权，不是收盘价均线）
  costMa,
  /// K0筹码分布直方图（与「筹码分布·峰线」同源细桶；价格纵轴、筹码量横轴，只画当前那一根；右侧分两列时占外列）
  chipHistogram,
  /// 百度·短期支撑（爬虫数据，仅挂 K0；跨层价格标记，各层窗口都画；防未来见 crawler_levels.dart）
  baiduShortSupport,
  /// 百度·短期压力（爬虫数据，仅挂 K0；跨层价格标记）
  baiduShortResistance,
  /// 百度·长期支撑（爬虫数据，仅挂 K0；跨层价格标记）
  baiduLongSupport,
  /// 百度·长期压力（爬虫数据，仅挂 K0；跨层价格标记）
  baiduLongResistance,
  /// 百度·多头止损（爬虫数据，仅挂 K0；跨层价格标记）
  baiduStopLossBull,
  /// 百度·空头止损（爬虫数据，仅挂 K0；跨层价格标记）
  baiduStopLossBear,
  /// 龙虎榜·涨幅偏离（爬虫 q_billboard 事件标记，仅挂 K0；跨层主图标记，防未来见 crawler_billboard.dart）
  billboardRise,
  /// 龙虎榜·跌幅偏离（爬虫事件标记，仅挂 K0；跨层主图标记）
  billboardFall,
  /// 龙虎榜·振幅（爬虫事件标记，仅挂 K0；跨层主图标记）
  billboardAmplitude,
  /// 龙虎榜·换手率（爬虫事件标记，仅挂 K0；跨层主图标记）
  billboardTurnover,
  /// 龙虎榜·其他（爬虫事件标记，仅挂 K0；跨层主图标记）
  billboardOther,
  /// 百度·目标价均值（爬虫目标价标记，仅挂 K0；跨层主图标记，防未来见 crawler_baidu.dart）
  baiduTargetAvg,
  /// 百度·目标价最高（爬虫目标价标记，仅挂 K0；跨层主图标记，防未来见 crawler_baidu.dart）
  baiduTargetMax,
  /// 百度·目标价最低（爬虫目标价标记，仅挂 K0；跨层主图标记，防未来见 crawler_baidu.dart）
  baiduTargetMin,
  /// 百度·经典形态（爬虫技术事件标记，仅挂 K0；跨层主图标记）
  baiduEventClassic,
  /// 百度·蜡烛形态（爬虫技术事件标记，仅挂 K0；跨层主图标记）
  baiduEventCandlestick,
  /// 百度·指标事件（爬虫技术事件标记，仅挂 K0；跨层主图标记）
  baiduEventIndicator,
  /// 百度·摆动事件（爬虫技术事件标记，仅挂 K0；跨层主图标记）
  baiduEventOscillator,
  /// 东财·主力成本（爬虫价格标记，仅挂 K0；跨层主图标记，防未来见 crawler_eastmoney.dart）
  eastmoneyPrimeCost,
  /// 东财·研报目标价（爬虫价格标记，仅挂 K0；跨层主图标记，防未来见 crawler_eastmoney.dart）
  eastmoneyResearchAim,
  /// 东财·大宗成交价（爬虫价格标记，仅挂 K0；跨层主图标记，防未来见 crawler_eastmoney.dart）
  eastmoneyBlockPrice,
  /// 东财·业绩预告（爬虫事件标记，仅挂 K0；跨层主图标记，防未来见 crawler_eastmoney.dart）
  eastmoneyEarnForecast,
  /// 东财·增减持（爬虫事件标记，仅挂 K0；跨层主图标记，防未来见 crawler_eastmoney.dart）
  eastmoneyHolderChange,
  /// 东财·解禁（爬虫事件标记，仅挂 K0；跨层主图标记，防未来见 crawler_eastmoney.dart）
  eastmoneyUnlock,
  /// 东财·分红除权（爬虫事件标记，仅挂 K0；跨层主图标记，防未来见 crawler_eastmoney.dart）
  eastmoneyDividend,
  /// 东财·公告（爬虫事件标记，仅挂 K0；跨层主图标记，防未来见 crawler_eastmoney.dart）
  eastmoneyAnnounce,
  /// 东财·研报（爬虫事件标记，仅挂 K0；跨层主图标记，防未来见 crawler_eastmoney.dart）
  eastmoneyResearch,
  /// 东财·涨跌停池（爬虫事件标记，仅挂 K0；跨层主图标记，防未来见 crawler_eastmoney.dart）
  eastmoneyLimitPool,
}

/// 龙虎榜母类主图指标（第三个爬虫指标，照百度正确模型：母类「龙虎榜」
/// 与百度同级，下含涨幅偏离/跌幅偏离/振幅/换手率/其他五项独立开关、
/// 默认全关。五项均为跨层事件标记，只挂 K0 显示层；单图全局集，
/// 分窗每窗本地开启集互不影响）。
extension MainIndicatorKindBillboard on MainIndicatorKind {
  bool get isBillboard =>
      this == MainIndicatorKind.billboardRise ||
      this == MainIndicatorKind.billboardFall ||
      this == MainIndicatorKind.billboardAmplitude ||
      this == MainIndicatorKind.billboardTurnover ||
      this == MainIndicatorKind.billboardOther;

  /// 龙虎榜主图指标 → 爬虫事件类别（非龙虎榜类返回 null）。
  BillboardCategory? get billboardCategory => switch (this) {
        MainIndicatorKind.billboardRise => BillboardCategory.rise,
        MainIndicatorKind.billboardFall => BillboardCategory.fall,
        MainIndicatorKind.billboardAmplitude => BillboardCategory.amplitude,
        MainIndicatorKind.billboardTurnover => BillboardCategory.turnover,
        MainIndicatorKind.billboardOther => BillboardCategory.other,
        _ => null,
      };
}

/// 百度母类主图指标（2026-12-17 用户明确：「百度」与延伸/均线/筹码峰同级，
/// 母类下含短期支撑/短期压力/长期支撑/长期压力/多头止损/空头止损六项）。
/// 六项均为跨层价格标记，只挂 K0 显示层，但各层级窗口都画、开关全局同步。
extension MainIndicatorKindBaidu on MainIndicatorKind {
  bool get isBaiduLevel =>
      this == MainIndicatorKind.baiduShortSupport ||
      this == MainIndicatorKind.baiduShortResistance ||
      this == MainIndicatorKind.baiduLongSupport ||
      this == MainIndicatorKind.baiduLongResistance ||
      this == MainIndicatorKind.baiduStopLossBull ||
      this == MainIndicatorKind.baiduStopLossBear;

  /// 百度主图指标 → 爬虫价位字段（非百度类返回 null）。
  BaiduLevelField? get baiduField => switch (this) {
        MainIndicatorKind.baiduShortSupport => BaiduLevelField.shortSupport,
        MainIndicatorKind.baiduShortResistance =>
          BaiduLevelField.shortResistance,
        MainIndicatorKind.baiduLongSupport => BaiduLevelField.longSupport,
        MainIndicatorKind.baiduLongResistance =>
          BaiduLevelField.longResistance,
        MainIndicatorKind.baiduStopLossBull => BaiduLevelField.stopLossBull,
        MainIndicatorKind.baiduStopLossBear => BaiduLevelField.stopLossBear,
        _ => null,
      };
}

/// 百度目标价/技术事件主图指标（母类「百度」与百度价位六项同组，
/// 下含目标价均/高/低 + 技术事件四类共七项独立开关、默认全关；
/// 只挂 K0 显示层，单图全局集、分窗每窗本地开启集互不影响，
/// 与百度价位共用本地开启集）。
extension MainIndicatorKindBaiduAll on MainIndicatorKind {
  bool get isBaiduTarget =>
      this == MainIndicatorKind.baiduTargetAvg ||
      this == MainIndicatorKind.baiduTargetMax ||
      this == MainIndicatorKind.baiduTargetMin;

  bool get isBaiduEvent =>
      this == MainIndicatorKind.baiduEventClassic ||
      this == MainIndicatorKind.baiduEventCandlestick ||
      this == MainIndicatorKind.baiduEventIndicator ||
      this == MainIndicatorKind.baiduEventOscillator;

  /// 百度母类全部主图项（价位六项 + 目标价三项 + 技术事件四类）：
  /// 分窗本地开启集/面板并层/图例并集统一按此判定。
  bool get isBaiduLocal => isBaiduLevel || isBaiduTarget || isBaiduEvent;

  /// 目标价主图指标 → 爬虫字段（非目标价类返回 null）。
  BaiduField? get baiduTargetField => switch (this) {
        MainIndicatorKind.baiduTargetAvg => BaiduField.targetAvg,
        MainIndicatorKind.baiduTargetMax => BaiduField.targetMax,
        MainIndicatorKind.baiduTargetMin => BaiduField.targetMin,
        _ => null,
      };

  /// 技术事件主图指标 → 事件类别（非技术事件类返回 null）。
  BaiduEventCategory? get baiduEventCategory => switch (this) {
        MainIndicatorKind.baiduEventClassic => BaiduEventCategory.classic,
        MainIndicatorKind.baiduEventCandlestick =>
          BaiduEventCategory.candlestick,
        MainIndicatorKind.baiduEventIndicator => BaiduEventCategory.indicator,
        MainIndicatorKind.baiduEventOscillator =>
          BaiduEventCategory.oscillator,
        _ => null,
      };
}


/// 东财母类主图指标（母类「东财」下价位三项 + 事件七类共十项独立开关、
/// 默认全关；只挂 K0 显示层，单图全局集、分窗每窗本地开启集互不影响，
/// 与百度母类同一模型）。
extension MainIndicatorKindEastmoney on MainIndicatorKind {
  bool get isEastmoneyPrice =>
      this == MainIndicatorKind.eastmoneyPrimeCost ||
      this == MainIndicatorKind.eastmoneyResearchAim ||
      this == MainIndicatorKind.eastmoneyBlockPrice;

  bool get isEastmoneyEvent =>
      this == MainIndicatorKind.eastmoneyEarnForecast ||
      this == MainIndicatorKind.eastmoneyHolderChange ||
      this == MainIndicatorKind.eastmoneyUnlock ||
      this == MainIndicatorKind.eastmoneyDividend ||
      this == MainIndicatorKind.eastmoneyAnnounce ||
      this == MainIndicatorKind.eastmoneyResearch ||
      this == MainIndicatorKind.eastmoneyLimitPool;

  /// 东财母类全部主图项：分窗本地开启集/面板并层/图例并集统一按此判定。
  bool get isEastmoneyLocal => isEastmoneyPrice || isEastmoneyEvent;

  /// 价格主图指标 → 价格类别（非价格类返回 null）。
  EastmoneyPriceKind? get eastmoneyPriceKind => switch (this) {
        MainIndicatorKind.eastmoneyPrimeCost => EastmoneyPriceKind.primeCost,
        MainIndicatorKind.eastmoneyResearchAim =>
          EastmoneyPriceKind.researchAim,
        MainIndicatorKind.eastmoneyBlockPrice =>
          EastmoneyPriceKind.blockTrade,
        _ => null,
      };

  /// 事件主图指标 → 事件类别（非事件类返回 null）。
  EastmoneyEventCategory? get eastmoneyEventCategory => switch (this) {
        MainIndicatorKind.eastmoneyEarnForecast =>
          EastmoneyEventCategory.earnForecast,
        MainIndicatorKind.eastmoneyHolderChange =>
          EastmoneyEventCategory.holderChange,
        MainIndicatorKind.eastmoneyUnlock => EastmoneyEventCategory.unlock,
        MainIndicatorKind.eastmoneyDividend =>
          EastmoneyEventCategory.dividend,
        MainIndicatorKind.eastmoneyAnnounce =>
          EastmoneyEventCategory.announce,
        MainIndicatorKind.eastmoneyResearch =>
          EastmoneyEventCategory.research,
        MainIndicatorKind.eastmoneyLimitPool =>
          EastmoneyEventCategory.limitPool,
        _ => null,
      };
}

/// 是否筹码峰类主图指标（三种编号模式同属一组，UI 与冻结仓按方案区分）。
extension MainIndicatorKindChipPeak on MainIndicatorKind {
  bool get isChipPeak =>
      this == MainIndicatorKind.chipPeakSpatial ||
      this == MainIndicatorKind.chipPeakVolume ||
      this == MainIndicatorKind.chipPeakPure;
}

/// 主图指标类别元数据。
extension MainIndicatorKindMeta on MainIndicatorKind {
  String get categoryLabel {
    switch (this) {
      case MainIndicatorKind.kn:
        return 'K线';
      case MainIndicatorKind.combine:
        return '合并';
      case MainIndicatorKind.zs:
        return '中枢';
      case MainIndicatorKind.line:
        return '连线';
      case MainIndicatorKind.fxTripleParallel:
      case MainIndicatorKind.fxQuadPair:
      case MainIndicatorKind.fxChordTranslated:
      case MainIndicatorKind.wnmrSegment:
      case MainIndicatorKind.trendLine:
      case MainIndicatorKind.fxBottomSnug:
      case MainIndicatorKind.fxTopSnug:
      case MainIndicatorKind.regressionChannel:
        return '延伸';
      case MainIndicatorKind.meanLine:
      case MainIndicatorKind.trendChannel:
      case MainIndicatorKind.boll:
      case MainIndicatorKind.donchian:
        return '均线';
      case MainIndicatorKind.demark:
        return 'Demark';
      case MainIndicatorKind.stepRhythm:
        return '节奏';
      case MainIndicatorKind.chipPeakSpatial:
      case MainIndicatorKind.chipPeakVolume:
      case MainIndicatorKind.chipPeakPure:
        return '筹码峰';
      case MainIndicatorKind.costMa:
      case MainIndicatorKind.chipHistogram:
        return '筹码';
      case MainIndicatorKind.baiduShortSupport:
      case MainIndicatorKind.baiduShortResistance:
      case MainIndicatorKind.baiduLongSupport:
      case MainIndicatorKind.baiduLongResistance:
      case MainIndicatorKind.baiduStopLossBull:
      case MainIndicatorKind.baiduStopLossBear:
      case MainIndicatorKind.baiduTargetAvg:
      case MainIndicatorKind.baiduTargetMax:
      case MainIndicatorKind.baiduTargetMin:
      case MainIndicatorKind.baiduEventClassic:
      case MainIndicatorKind.baiduEventCandlestick:
      case MainIndicatorKind.baiduEventIndicator:
      case MainIndicatorKind.baiduEventOscillator:
        return '百度';
      case MainIndicatorKind.billboardRise:
      case MainIndicatorKind.billboardFall:
      case MainIndicatorKind.billboardAmplitude:
      case MainIndicatorKind.billboardTurnover:
      case MainIndicatorKind.billboardOther:
        return '百度';
      case MainIndicatorKind.eastmoneyPrimeCost:
      case MainIndicatorKind.eastmoneyResearchAim:
      case MainIndicatorKind.eastmoneyBlockPrice:
      case MainIndicatorKind.eastmoneyEarnForecast:
      case MainIndicatorKind.eastmoneyHolderChange:
      case MainIndicatorKind.eastmoneyUnlock:
      case MainIndicatorKind.eastmoneyDividend:
      case MainIndicatorKind.eastmoneyAnnounce:
      case MainIndicatorKind.eastmoneyResearch:
      case MainIndicatorKind.eastmoneyLimitPool:
        return '东财';
    }
  }

  int get categoryOrder {
    switch (this) {
      case MainIndicatorKind.kn:
        return 0;
      case MainIndicatorKind.combine:
        return 1;
      case MainIndicatorKind.zs:
        return 2;
      case MainIndicatorKind.line:
        return 3;
      case MainIndicatorKind.fxTripleParallel:
      case MainIndicatorKind.fxQuadPair:
      case MainIndicatorKind.fxChordTranslated:
      case MainIndicatorKind.wnmrSegment:
      case MainIndicatorKind.trendLine:
      case MainIndicatorKind.fxBottomSnug:
      case MainIndicatorKind.fxTopSnug:
      case MainIndicatorKind.regressionChannel:
        return 4;
      case MainIndicatorKind.meanLine:
      case MainIndicatorKind.trendChannel:
      case MainIndicatorKind.boll:
      case MainIndicatorKind.donchian:
        return 5;
      case MainIndicatorKind.demark:
        return 6;
      case MainIndicatorKind.stepRhythm:
        return 7;
      case MainIndicatorKind.chipPeakSpatial:
      case MainIndicatorKind.chipPeakVolume:
      case MainIndicatorKind.chipPeakPure:
        return 5;
      case MainIndicatorKind.costMa:
        return 8;
      case MainIndicatorKind.chipHistogram:
        return 9;
      case MainIndicatorKind.baiduShortSupport:
      case MainIndicatorKind.baiduShortResistance:
      case MainIndicatorKind.baiduLongSupport:
      case MainIndicatorKind.baiduLongResistance:
      case MainIndicatorKind.baiduStopLossBull:
      case MainIndicatorKind.baiduStopLossBear:
      case MainIndicatorKind.baiduTargetAvg:
      case MainIndicatorKind.baiduTargetMax:
      case MainIndicatorKind.baiduTargetMin:
      case MainIndicatorKind.baiduEventClassic:
      case MainIndicatorKind.baiduEventCandlestick:
      case MainIndicatorKind.baiduEventIndicator:
      case MainIndicatorKind.baiduEventOscillator:
        return 10;
      case MainIndicatorKind.billboardRise:
      case MainIndicatorKind.billboardFall:
      case MainIndicatorKind.billboardAmplitude:
      case MainIndicatorKind.billboardTurnover:
      case MainIndicatorKind.billboardOther:
        return 10;
      case MainIndicatorKind.eastmoneyPrimeCost:
      case MainIndicatorKind.eastmoneyResearchAim:
      case MainIndicatorKind.eastmoneyBlockPrice:
      case MainIndicatorKind.eastmoneyEarnForecast:
      case MainIndicatorKind.eastmoneyHolderChange:
      case MainIndicatorKind.eastmoneyUnlock:
      case MainIndicatorKind.eastmoneyDividend:
      case MainIndicatorKind.eastmoneyAnnounce:
      case MainIndicatorKind.eastmoneyResearch:
      case MainIndicatorKind.eastmoneyLimitPool:
        return 11;
    }
  }

  /// 百度母类下的二级分组（选择面板嵌套下拉用；其余母类返回 null）。
  String? get subCategoryLabel {
    switch (this) {
      case MainIndicatorKind.baiduShortSupport:
      case MainIndicatorKind.baiduShortResistance:
      case MainIndicatorKind.baiduLongSupport:
      case MainIndicatorKind.baiduLongResistance:
      case MainIndicatorKind.baiduStopLossBull:
      case MainIndicatorKind.baiduStopLossBear:
        return '价位';
      case MainIndicatorKind.baiduTargetAvg:
      case MainIndicatorKind.baiduTargetMax:
      case MainIndicatorKind.baiduTargetMin:
        return '目标价';
      case MainIndicatorKind.baiduEventClassic:
      case MainIndicatorKind.baiduEventCandlestick:
      case MainIndicatorKind.baiduEventIndicator:
      case MainIndicatorKind.baiduEventOscillator:
        return '技术事件';
      case MainIndicatorKind.billboardRise:
      case MainIndicatorKind.billboardFall:
      case MainIndicatorKind.billboardAmplitude:
      case MainIndicatorKind.billboardTurnover:
      case MainIndicatorKind.billboardOther:
        return '龙虎榜';
      case MainIndicatorKind.eastmoneyPrimeCost:
      case MainIndicatorKind.eastmoneyResearchAim:
      case MainIndicatorKind.eastmoneyBlockPrice:
        return '价位';
      case MainIndicatorKind.eastmoneyEarnForecast:
      case MainIndicatorKind.eastmoneyHolderChange:
      case MainIndicatorKind.eastmoneyUnlock:
      case MainIndicatorKind.eastmoneyDividend:
      case MainIndicatorKind.eastmoneyAnnounce:
      case MainIndicatorKind.eastmoneyResearch:
      case MainIndicatorKind.eastmoneyLimitPool:
        return '事件';
      default:
        return null;
    }
  }

  int get subCategoryOrder {
    switch (subCategoryLabel) {
      case '价位':
        return 0;
      case '目标价':
        return 1;
      case '技术事件':
        return 2;
      case '龙虎榜':
        return 3;
      case '事件':
        return 1;
      default:
        return 0;
    }
  }
}

/// 主图一项指标（按加载后 maxKn 动态生成）。
class MainChartIndicator {
  final MainIndicatorKind kind;
  /// kn=0：K0中枢/均线/通道（原生分钟K）；kn≥1：Kn中枢/均线/通道。
  /// 方案B：combine/line/kn/延伸 catalog kn==displayKn（K0连线 kn=0）。
  final int kn;

  const MainChartIndicator.line(this.kn) : kind = MainIndicatorKind.line;
  const MainChartIndicator.combine(this.kn) : kind = MainIndicatorKind.combine;
  const MainChartIndicator.kn(this.kn) : kind = MainIndicatorKind.kn;
  const MainChartIndicator.zs(this.kn) : kind = MainIndicatorKind.zs;
  const MainChartIndicator.fxTripleParallel(this.kn)
      : kind = MainIndicatorKind.fxTripleParallel;
  const MainChartIndicator.fxQuadPair(this.kn)
      : kind = MainIndicatorKind.fxQuadPair;
  const MainChartIndicator.fxChordTranslated(this.kn)
      : kind = MainIndicatorKind.fxChordTranslated;
  const MainChartIndicator.wnmrSegment(this.kn)
      : kind = MainIndicatorKind.wnmrSegment;
  const MainChartIndicator.trendLine(this.kn)
      : kind = MainIndicatorKind.trendLine;
  const MainChartIndicator.fxBottomSnug(this.kn)
      : kind = MainIndicatorKind.fxBottomSnug;
  const MainChartIndicator.fxTopSnug(this.kn)
      : kind = MainIndicatorKind.fxTopSnug;
  const MainChartIndicator.meanLine(this.kn)
      : kind = MainIndicatorKind.meanLine;
  const MainChartIndicator.trendChannel(this.kn)
      : kind = MainIndicatorKind.trendChannel;
  const MainChartIndicator.boll(this.kn) : kind = MainIndicatorKind.boll;
  const MainChartIndicator.donchian(this.kn)
      : kind = MainIndicatorKind.donchian;
  const MainChartIndicator.regressionChannel(this.kn)
      : kind = MainIndicatorKind.regressionChannel;
  const MainChartIndicator.demark(this.kn) : kind = MainIndicatorKind.demark;
  /// kn=连线显示层：K0步进节奏…（主图价轴；动态子线）
  const MainChartIndicator.stepRhythm(this.kn)
      : kind = MainIndicatorKind.stepRhythm;
  const MainChartIndicator.chipPeakSpatial(this.kn)
      : kind = MainIndicatorKind.chipPeakSpatial;
  const MainChartIndicator.chipPeakVolume(this.kn)
      : kind = MainIndicatorKind.chipPeakVolume;
  const MainChartIndicator.chipPeakPure(this.kn)
      : kind = MainIndicatorKind.chipPeakPure;
  /// 仅 K0。四条成本：5 日、13 日、34 日、无穷。
  const MainChartIndicator.costMa(this.kn) : kind = MainIndicatorKind.costMa;
  /// 仅 K0。筹码分布直方图（筹码峰同源细桶，按可见价段重采样）。
  const MainChartIndicator.chipHistogram(this.kn)
      : kind = MainIndicatorKind.chipHistogram;
  /// 仅挂 K0。百度·短期支撑（数据按股票代码读 crawler CSV）。
  const MainChartIndicator.baiduShortSupport(this.kn)
      : kind = MainIndicatorKind.baiduShortSupport;
  /// 仅挂 K0。百度·短期压力。
  const MainChartIndicator.baiduShortResistance(this.kn)
      : kind = MainIndicatorKind.baiduShortResistance;
  /// 仅挂 K0。百度·长期支撑。
  const MainChartIndicator.baiduLongSupport(this.kn)
      : kind = MainIndicatorKind.baiduLongSupport;
  /// 仅挂 K0。百度·长期压力。
  const MainChartIndicator.baiduLongResistance(this.kn)
      : kind = MainIndicatorKind.baiduLongResistance;
  /// 仅挂 K0。百度·多头止损。
  const MainChartIndicator.baiduStopLossBull(this.kn)
      : kind = MainIndicatorKind.baiduStopLossBull;
  /// 仅挂 K0。百度·空头止损。
  const MainChartIndicator.baiduStopLossBear(this.kn)
      : kind = MainIndicatorKind.baiduStopLossBear;
  /// 仅挂 K0。龙虎榜·涨幅偏离（数据按股票代码读 crawler CSV）。
  const MainChartIndicator.billboardRise(this.kn)
      : kind = MainIndicatorKind.billboardRise;
  /// 仅挂 K0。龙虎榜·跌幅偏离。
  const MainChartIndicator.billboardFall(this.kn)
      : kind = MainIndicatorKind.billboardFall;
  /// 仅挂 K0。龙虎榜·振幅。
  const MainChartIndicator.billboardAmplitude(this.kn)
      : kind = MainIndicatorKind.billboardAmplitude;
  /// 仅挂 K0。龙虎榜·换手率。
  const MainChartIndicator.billboardTurnover(this.kn)
      : kind = MainIndicatorKind.billboardTurnover;
  /// 仅挂 K0。龙虎榜·其他。
  const MainChartIndicator.billboardOther(this.kn)
      : kind = MainIndicatorKind.billboardOther;
  /// 仅挂 K0。百度·目标价均值。
  const MainChartIndicator.baiduTargetAvg(this.kn)
      : kind = MainIndicatorKind.baiduTargetAvg;
  /// 仅挂 K0。百度·目标价最高。
  const MainChartIndicator.baiduTargetMax(this.kn)
      : kind = MainIndicatorKind.baiduTargetMax;
  /// 仅挂 K0。百度·目标价最低。
  const MainChartIndicator.baiduTargetMin(this.kn)
      : kind = MainIndicatorKind.baiduTargetMin;
  /// 仅挂 K0。百度·经典形态。
  const MainChartIndicator.baiduEventClassic(this.kn)
      : kind = MainIndicatorKind.baiduEventClassic;
  /// 仅挂 K0。百度·蜡烛形态。
  const MainChartIndicator.baiduEventCandlestick(this.kn)
      : kind = MainIndicatorKind.baiduEventCandlestick;
  /// 仅挂 K0。百度·指标事件。
  const MainChartIndicator.baiduEventIndicator(this.kn)
      : kind = MainIndicatorKind.baiduEventIndicator;
  /// 仅挂 K0。百度·摆动事件。
  const MainChartIndicator.baiduEventOscillator(this.kn)
      : kind = MainIndicatorKind.baiduEventOscillator;
  /// 仅挂 K0。东财·主力成本。
  const MainChartIndicator.eastmoneyPrimeCost(this.kn)
      : kind = MainIndicatorKind.eastmoneyPrimeCost;
  /// 仅挂 K0。东财·研报目标价。
  const MainChartIndicator.eastmoneyResearchAim(this.kn)
      : kind = MainIndicatorKind.eastmoneyResearchAim;
  /// 仅挂 K0。东财·大宗成交价。
  const MainChartIndicator.eastmoneyBlockPrice(this.kn)
      : kind = MainIndicatorKind.eastmoneyBlockPrice;
  /// 仅挂 K0。东财·业绩预告。
  const MainChartIndicator.eastmoneyEarnForecast(this.kn)
      : kind = MainIndicatorKind.eastmoneyEarnForecast;
  /// 仅挂 K0。东财·增减持。
  const MainChartIndicator.eastmoneyHolderChange(this.kn)
      : kind = MainIndicatorKind.eastmoneyHolderChange;
  /// 仅挂 K0。东财·解禁。
  const MainChartIndicator.eastmoneyUnlock(this.kn)
      : kind = MainIndicatorKind.eastmoneyUnlock;
  /// 仅挂 K0。东财·分红除权。
  const MainChartIndicator.eastmoneyDividend(this.kn)
      : kind = MainIndicatorKind.eastmoneyDividend;
  /// 仅挂 K0。东财·公告。
  const MainChartIndicator.eastmoneyAnnounce(this.kn)
      : kind = MainIndicatorKind.eastmoneyAnnounce;
  /// 仅挂 K0。东财·研报。
  const MainChartIndicator.eastmoneyResearch(this.kn)
      : kind = MainIndicatorKind.eastmoneyResearch;
  /// 仅挂 K0。东财·涨跌停池。
  const MainChartIndicator.eastmoneyLimitPool(this.kn)
      : kind = MainIndicatorKind.eastmoneyLimitPool;

  String get label {
    switch (kind) {
      case MainIndicatorKind.line:
        return 'K$kn连线';
      case MainIndicatorKind.combine:
        return 'K$kn合并';
      case MainIndicatorKind.kn:
        return 'K$kn';
      case MainIndicatorKind.zs:
        // 自定义命名：去掉「连续」，展示为「Kn中枢」
        return 'K$kn中枢';
      case MainIndicatorKind.fxTripleParallel:
        return 'K$kn三极平行线';
      case MainIndicatorKind.fxQuadPair:
        return 'K$kn顶底对弦线';
      case MainIndicatorKind.fxChordTranslated:
        return 'K$kn对弦平移线';
      case MainIndicatorKind.wnmrSegment:
        return 'K$kn无脑买入线段';
      case MainIndicatorKind.trendLine:
        return 'K$kn趋势线';
      case MainIndicatorKind.fxBottomSnug:
        return 'K$kn底极贴合线';
      case MainIndicatorKind.fxTopSnug:
        return 'K$kn顶极贴合线';
      case MainIndicatorKind.meanLine:
        return 'K$kn均线';
      case MainIndicatorKind.trendChannel:
        return 'K$kn通道';
      case MainIndicatorKind.boll:
        return 'K$kn布林';
      case MainIndicatorKind.donchian:
        return 'K$kn唐奇安';
      case MainIndicatorKind.regressionChannel:
        return 'K$kn回归通道';
      case MainIndicatorKind.demark:
        return 'K${kn}Demark';
      case MainIndicatorKind.stepRhythm:
        return 'K$kn节奏';
      case MainIndicatorKind.chipPeakSpatial:
        return 'K$kn筹码峰·空间序';
      case MainIndicatorKind.chipPeakVolume:
        return 'K$kn筹码峰·量级序';
      case MainIndicatorKind.chipPeakPure:
        return 'K$kn筹码峰·纯量级';
      case MainIndicatorKind.costMa:
        return '成本均线';
      case MainIndicatorKind.chipHistogram:
        return '筹码分布直方图';
      case MainIndicatorKind.baiduShortSupport:
        return '短期支撑';
      case MainIndicatorKind.baiduShortResistance:
        return '短期压力';
      case MainIndicatorKind.baiduLongSupport:
        return '长期支撑';
      case MainIndicatorKind.baiduLongResistance:
        return '长期压力';
      case MainIndicatorKind.baiduStopLossBull:
        return '多头止损';
      case MainIndicatorKind.baiduStopLossBear:
        return '空头止损';
      case MainIndicatorKind.billboardRise:
        return '涨幅偏离';
      case MainIndicatorKind.billboardFall:
        return '跌幅偏离';
      case MainIndicatorKind.billboardAmplitude:
        return '振幅';
      case MainIndicatorKind.billboardTurnover:
        return '换手率';
      case MainIndicatorKind.billboardOther:
        return '其他';
      case MainIndicatorKind.baiduTargetAvg:
        return '目标价均值';
      case MainIndicatorKind.baiduTargetMax:
        return '目标价最高';
      case MainIndicatorKind.baiduTargetMin:
        return '目标价最低';
      case MainIndicatorKind.baiduEventClassic:
        return '经典形态';
      case MainIndicatorKind.baiduEventCandlestick:
        return '蜡烛形态';
      case MainIndicatorKind.baiduEventIndicator:
        return '指标事件';
      case MainIndicatorKind.baiduEventOscillator:
        return '摆动事件';
      case MainIndicatorKind.eastmoneyPrimeCost:
        return '主力成本';
      case MainIndicatorKind.eastmoneyResearchAim:
        return '研报目标价';
      case MainIndicatorKind.eastmoneyBlockPrice:
        return '大宗成交价';
      case MainIndicatorKind.eastmoneyEarnForecast:
        return '业绩预告';
      case MainIndicatorKind.eastmoneyHolderChange:
        return '增减持';
      case MainIndicatorKind.eastmoneyUnlock:
        return '解禁';
      case MainIndicatorKind.eastmoneyDividend:
        return '分红除权';
      case MainIndicatorKind.eastmoneyAnnounce:
        return '公告';
      case MainIndicatorKind.eastmoneyResearch:
        return '研报';
      case MainIndicatorKind.eastmoneyLimitPool:
        return '涨跌停池';
    }
  }

  /// 显示层号（K0/K1/…），用于「Kn指标」全选。方案B：连线族 kn 即 display。
  int get displayLevel {
    return kn;
  }

  /// 同层内展示序：… → 均线 → 通道 → 布林 → 回归通道。
  int get kindOrderInLevel {
    switch (kind) {
      case MainIndicatorKind.kn:
        return 0;
      case MainIndicatorKind.combine:
        return 1;
      case MainIndicatorKind.zs:
        return 2;
      case MainIndicatorKind.line:
        return 3;
      case MainIndicatorKind.fxTripleParallel:
        return 4;
      case MainIndicatorKind.fxQuadPair:
        return 5;
      case MainIndicatorKind.fxChordTranslated:
        return 6;
      case MainIndicatorKind.wnmrSegment:
        return 7;
      case MainIndicatorKind.trendLine:
        return 8;
      case MainIndicatorKind.fxBottomSnug:
        return 9;
      case MainIndicatorKind.fxTopSnug:
        return 10;
      case MainIndicatorKind.meanLine:
        return 11;
      case MainIndicatorKind.trendChannel:
        return 12;
      case MainIndicatorKind.boll:
        return 13;
      case MainIndicatorKind.donchian:
        return 14;
      case MainIndicatorKind.regressionChannel:
        return 15;
      case MainIndicatorKind.demark:
        return 16;
      case MainIndicatorKind.stepRhythm:
        return 17;
      case MainIndicatorKind.chipPeakSpatial:
        return 18;
      case MainIndicatorKind.chipPeakVolume:
        return 19;
      case MainIndicatorKind.chipPeakPure:
        return 20;
      case MainIndicatorKind.costMa:
        return 21;
      case MainIndicatorKind.chipHistogram:
        return 22;
      case MainIndicatorKind.baiduShortSupport:
        return 23;
      case MainIndicatorKind.baiduShortResistance:
        return 24;
      case MainIndicatorKind.baiduLongSupport:
        return 25;
      case MainIndicatorKind.baiduLongResistance:
        return 26;
      case MainIndicatorKind.baiduStopLossBull:
        return 27;
      case MainIndicatorKind.baiduStopLossBear:
        return 28;
      case MainIndicatorKind.billboardRise:
        return 29;
      case MainIndicatorKind.billboardFall:
        return 30;
      case MainIndicatorKind.billboardAmplitude:
        return 31;
      case MainIndicatorKind.billboardTurnover:
        return 32;
      case MainIndicatorKind.billboardOther:
        return 33;
      case MainIndicatorKind.baiduTargetAvg:
        return 34;
      case MainIndicatorKind.baiduTargetMax:
        return 35;
      case MainIndicatorKind.baiduTargetMin:
        return 36;
      case MainIndicatorKind.baiduEventClassic:
        return 37;
      case MainIndicatorKind.baiduEventCandlestick:
        return 38;
      case MainIndicatorKind.baiduEventIndicator:
        return 39;
      case MainIndicatorKind.baiduEventOscillator:
        return 40;
      case MainIndicatorKind.eastmoneyPrimeCost:
        return 41;
      case MainIndicatorKind.eastmoneyResearchAim:
        return 42;
      case MainIndicatorKind.eastmoneyBlockPrice:
        return 43;
      case MainIndicatorKind.eastmoneyEarnForecast:
        return 44;
      case MainIndicatorKind.eastmoneyHolderChange:
        return 45;
      case MainIndicatorKind.eastmoneyUnlock:
        return 46;
      case MainIndicatorKind.eastmoneyDividend:
        return 47;
      case MainIndicatorKind.eastmoneyAnnounce:
        return 48;
      case MainIndicatorKind.eastmoneyResearch:
        return 49;
      case MainIndicatorKind.eastmoneyLimitPool:
        return 50;
    }
  }

  @override
  bool operator ==(Object other) =>
      other is MainChartIndicator && other.kind == kind && other.kn == kn;

  @override
  int get hashCode => Object.hash(kind, kn);
}

/// 副图指标种类。
enum SubIndicatorKind {
  volume,
  /// Kn笔数：逐笔离线数据，与成交量同设计逻辑（B/S 红绿着色）
  tickCount,
  fractalConfirm,
  fractalJudgment,
  fractalPeakDist,
  truncation,
  /// Kn中枢确认（is_sure=true 首次当步；与中枢同号）
  zsConfirm,
  /// Kn中枢判断（is_sure=false；离开窗≥2不确定可逐K；单开放只首次）
  zsJudgment,
  buy1,
  buy2,
  /// 三类及以上（bsClass=3..）
  buyN,
  /// Kn相邻连线比例（旧 adjacent_bi_ratio；与 Kn连线同号；动态计算）
  adjacentRatio,
  /// Kn连线斜率（与 Kn连线同号；动态：冻段+展示轨）
  lineSlope,
  /// Kn MACD（动态 Kn close；kn 同中枢）
  macd,
  /// Kn RSI
  rsi,
  /// Kn KDJ
  kdj,
  /// Kn背驰（分算法；kn 同中枢；输出 in/out/ratio/diver）
  divergence,
  /// 筹码分布：密集度 + 形态（单峰低位/单峰高位/低位锁定/双峰/发散）。仅 K0。
  chipDist,
  /// 获利盘。现价以下的筹码占比。仅 K0。
  winner,
  /// 套牢盘。现价以上的筹码占比。与获利盘加起来为 1。仅 K0。
  trapped,
  /// 市场盈亏。 (收盘-成本均线)/成本均线，含 5/13/34/无穷。仅 K0。
  cys,
  /// 博弈K线长。博弈K线坐标里的「收-开」，单位百分点（0～100），附带穿过密区/走在稀区。仅 K0。
  cyqk,
  /// 博弈K线本体（CYQK）。开高低收四个价各自换成「该价位下方筹码占比」再画成 K 线。
  /// 按前一根的筹码分布算（书里写「前日的筹码分布」）。仅 K0。
  cyqkBar,
  /// 锁定因子 LFS。0～100，33/50/67 三条参考线。近似，非原文算法。仅 K0。
  lockFactor,
  /// 活动筹码。收盘价上下各 10% 里的筹码占比。仅 K0。
  asr,
  /// 相对价位。现价在最低、最高持仓成本之间的位置。仅 K0。
  ckdp,
  /// 成本重心。平均成本在最低、最高持仓成本之间的位置。仅 K0。
  ckdw,
  /// 成本带宽。最高持仓成本比最低持仓成本高出多少。仅 K0。
  cbw,
  /// 年相对价位。现价在近一年最高、最低价之间的位置。仅 K0。
  rpy,
  /// 最大年收益。近一年最高价相对现价还能赚多少。近似，非书中原文。仅 K0。
  myp,
  /// 下移法。涨上去以后仍停在低价的获利筹码比例。仅 K0。
  shiftDown,
  /// 横盘法。横盘段内换手仍留在该区间的筹码比例。仅 K0。
  sideways,
  /// 90比3。获利盘很高、同时量能很安静。近似，不是真换手率。仅 K0。
  ninetyThree,
  /// 浮筹率 CYF13。0 = 全被长线锁死，100 = 全是短线浮筹。近似，换手用替身。仅 K0。
  cyf,
  /// 两融·融资净买入（爬虫 q_margin rzjme，柱；仅挂 K0，跨层副图，防未来见 crawler_margin.dart）
  marginNetBuy,
  /// 两融·融资余额占比（爬虫 q_margin rzyezb，线；仅挂 K0，跨层副图）
  marginBalanceRatio,
  /// 两融·融券余额（爬虫 q_margin rqye，线；仅挂 K0，跨层副图）
  marginShortBalance,
  /// 百度评分·综合评分（爬虫百度快照，仅挂 K0；跨层副图，防未来见 crawler_baidu.dart）
  baiduScoreSynthesis,
  /// 百度评分·技术评分（爬虫百度快照，仅挂 K0；跨层副图，防未来见 crawler_baidu.dart）
  baiduScoreTechnology,
  /// 百度评分·资金评分（爬虫百度快照，仅挂 K0；跨层副图，防未来见 crawler_baidu.dart）
  baiduScoreCapital,
  /// 百度评分·市场评分（爬虫百度快照，仅挂 K0；跨层副图，防未来见 crawler_baidu.dart）
  baiduScoreMarket,
  /// 百度评分·财务评分（爬虫百度快照，仅挂 K0；跨层副图，防未来见 crawler_baidu.dart）
  baiduScoreFinance,
  /// 百度评分·分析综合评分（爬虫百度快照，仅挂 K0；跨层副图，防未来见 crawler_baidu.dart）
  baiduAnalysisSynthesis,
  /// 百度评分·行情评分（爬虫百度快照，仅挂 K0；跨层副图，防未来见 crawler_baidu.dart）
  baiduAnalysisPrice,
  /// 百度评分·收益评分（爬虫百度快照，仅挂 K0；跨层副图，防未来见 crawler_baidu.dart）
  baiduAnalysisIncome,
  /// 百度评分·财务分析评分（爬虫百度快照，仅挂 K0；跨层副图，防未来见 crawler_baidu.dart）
  baiduAnalysisFinance,
  /// 百度评分·估值评分（爬虫百度快照，仅挂 K0；跨层副图，防未来见 crawler_baidu.dart）
  baiduAnalysisValuation,
  /// 百度评分·风险评分（爬虫百度快照，仅挂 K0；跨层副图，防未来见 crawler_baidu.dart）
  baiduAnalysisRisk,
  /// 百度评分·打败占比（爬虫百度快照，仅挂 K0；跨层副图，防未来见 crawler_baidu.dart）
  baiduAnalysisBeatPct,
  /// 百度分析·Beta（爬虫百度快照，仅挂 K0；跨层副图，防未来见 crawler_baidu.dart）
  baiduBeta,
  /// 百度分析·相关性（爬虫百度快照，仅挂 K0；跨层副图，防未来见 crawler_baidu.dart）
  baiduCorr,
  /// 百度分析·90日波动率（爬虫百度快照，仅挂 K0；跨层副图，防未来见 crawler_baidu.dart）
  baiduVol90d,
  /// 百度分析·5年波动率（爬虫百度快照，仅挂 K0；跨层副图，防未来见 crawler_baidu.dart）
  baiduVol5y,
  /// 百度资金·超大单净额（爬虫百度快照，仅挂 K0；跨层副图，防未来见 crawler_baidu.dart）
  baiduFundSuperNet,
  /// 百度资金·大单净额（爬虫百度快照，仅挂 K0；跨层副图，防未来见 crawler_baidu.dart）
  baiduFundLargeNet,
  /// 百度资金·中单净额（爬虫百度快照，仅挂 K0；跨层副图，防未来见 crawler_baidu.dart）
  baiduFundMediumNet,
  /// 百度资金·小单净额（爬虫百度快照，仅挂 K0；跨层副图，防未来见 crawler_baidu.dart）
  baiduFundLittleNet,
  /// 百度资金·主力净额（爬虫百度快照，仅挂 K0；跨层副图，防未来见 crawler_baidu.dart）
  baiduFundMainNet,
  /// 百度资金·主力排名（爬虫百度快照，仅挂 K0；跨层副图，防未来见 crawler_baidu.dart）
  baiduFundMainRank,
  /// 百度资金·主力占流通市值（爬虫百度快照，仅挂 K0；跨层副图，防未来见 crawler_baidu.dart）
  baiduFundFloatPct,
  /// 百度资金·一级行业主力净额（爬虫百度快照，仅挂 K0；跨层副图，防未来见 crawler_baidu.dart）
  baiduIndustryL1MainNet,
  /// 百度资金·二级行业主力净额（爬虫百度快照，仅挂 K0；跨层副图，防未来见 crawler_baidu.dart）
  baiduIndustryL2MainNet,
  /// 百度资金·二级行业3日净额（爬虫百度快照，仅挂 K0；跨层副图，防未来见 crawler_baidu.dart）
  baiduIndustryL2Net3d,
  /// 百度资金·二级行业5日净额（爬虫百度快照，仅挂 K0；跨层副图，防未来见 crawler_baidu.dart）
  baiduIndustryL2Net5d,
  /// 百度资金·二级行业10日净额（爬虫百度快照，仅挂 K0；跨层副图，防未来见 crawler_baidu.dart）
  baiduIndustryL2Net10d,
  /// 百度资金·二级行业20日净额（爬虫百度快照，仅挂 K0；跨层副图，防未来见 crawler_baidu.dart）
  baiduIndustryL2Net20d,
  /// 百度情绪·看涨率（爬虫百度快照，仅挂 K0；跨层副图，防未来见 crawler_baidu.dart）
  baiduVoteUpRate,
  /// 百度情绪·周看涨率（爬虫百度快照，仅挂 K0；跨层副图，防未来见 crawler_baidu.dart）
  baiduVoteWeekRate,
  /// 百度情绪·舆情好占比（爬虫百度快照，仅挂 K0；跨层副图，防未来见 crawler_baidu.dart）
  baiduSentimentGoodPct,
  /// 百度情绪·舆情中占比（爬虫百度快照，仅挂 K0；跨层副图，防未来见 crawler_baidu.dart）
  baiduSentimentNeutralPct,
  /// 百度情绪·舆情差占比（爬虫百度快照，仅挂 K0；跨层副图，防未来见 crawler_baidu.dart）
  baiduSentimentBadPct,
  /// 百度情绪·舆情排名（爬虫百度快照，仅挂 K0；跨层副图，防未来见 crawler_baidu.dart）
  baiduSentimentRank,
  /// 百度情绪·新闻数（爬虫百度快照，仅挂 K0；跨层副图，防未来见 crawler_baidu.dart）
  baiduSentimentNewsCount,
  /// 百度股东·股东户数（爬虫百度快照，仅挂 K0；跨层副图，防未来见 crawler_baidu.dart）
  baiduHolderCount,
  /// 百度股东·前十大股东占比（爬虫百度快照，仅挂 K0；跨层副图，防未来见 crawler_baidu.dart）
  baiduTop10HolderPct,
  /// 百度股东·前十大流通占比（爬虫百度快照，仅挂 K0；跨层副图，防未来见 crawler_baidu.dart）
  baiduTop10FloatPct,
  /// 百度股东·流通股本占比（爬虫百度快照，仅挂 K0；跨层副图，防未来见 crawler_baidu.dart）
  baiduFloatShareRatio,
  /// 东财千股千评·综合分（爬虫东财快照，仅挂 K0；跨层副图，防未来见 crawler_eastmoney.dart）
  eastmoneyEmcScore,
  /// 东财千股千评·排名（爬虫东财快照，仅挂 K0；跨层副图，防未来见 crawler_eastmoney.dart）
  eastmoneyEmcRank,
  /// 东财千股千评·关注度（爬虫东财快照，仅挂 K0；跨层副图，防未来见 crawler_eastmoney.dart）
  eastmoneyEmcFocus,
  /// 东财千股千评·机构参与度（爬虫东财快照，仅挂 K0；跨层副图，防未来见 crawler_eastmoney.dart）
  eastmoneyEmcOrg,
  /// 东财千股千评·主力净流入（爬虫东财快照，仅挂 K0；跨层副图，防未来见 crawler_eastmoney.dart）
  eastmoneyEmcPrimeInflow,
  /// 东财估值·PE(TTM)（爬虫东财快照，仅挂 K0；跨层副图，防未来见 crawler_eastmoney.dart）
  eastmoneyPeTtm,
  /// 东财估值·PB（爬虫东财快照，仅挂 K0；跨层副图，防未来见 crawler_eastmoney.dart）
  eastmoneyPb,
  /// 东财估值·PS(TTM)（爬虫东财快照，仅挂 K0；跨层副图，防未来见 crawler_eastmoney.dart）
  eastmoneyPsTtm,
  /// 东财估值·PEG（爬虫东财快照，仅挂 K0；跨层副图，防未来见 crawler_eastmoney.dart）
  eastmoneyPeg,
  /// 东财估值·总市值（爬虫东财快照，仅挂 K0；跨层副图，防未来见 crawler_eastmoney.dart）
  eastmoneyTotalMktCap,
  /// 东财诊断·次日上涨概率（爬虫东财快照，仅挂 K0；跨层副图，防未来见 crawler_eastmoney.dart）
  eastmoneyRise1Prob,
  /// 东财诊断·5日上涨概率（爬虫东财快照，仅挂 K0；跨层副图，防未来见 crawler_eastmoney.dart）
  eastmoneyRise5Prob,
  /// 东财诊断·参与意愿（爬虫东财快照，仅挂 K0；跨层副图，防未来见 crawler_eastmoney.dart）
  eastmoneyParticipation,
  /// 东财诊断·人气排名（爬虫东财快照，仅挂 K0；跨层副图，防未来见 crawler_eastmoney.dart）
  eastmoneyPopularityRank,
  /// 东财诊断·关注指数（爬虫东财快照，仅挂 K0；跨层副图，防未来见 crawler_eastmoney.dart）
  eastmoneyFocusIndex,
  /// 东财财务·EPS（爬虫东财快照，仅挂 K0；跨层副图，防未来见 crawler_eastmoney.dart）
  eastmoneyFinEps,
  /// 东财财务·ROE（爬虫东财快照，仅挂 K0；跨层副图，防未来见 crawler_eastmoney.dart）
  eastmoneyFinRoe,
  /// 东财财务·营收同比（爬虫东财快照，仅挂 K0；跨层副图，防未来见 crawler_eastmoney.dart）
  eastmoneyFinRevYoy,
  /// 东财财务·净利同比（爬虫东财快照，仅挂 K0；跨层副图，防未来见 crawler_eastmoney.dart）
  eastmoneyFinNpYoy,
  /// 东财财务·毛利率（爬虫东财快照，仅挂 K0；跨层副图，防未来见 crawler_eastmoney.dart）
  eastmoneyFinGrossMargin,
  /// 东财财务·资产负债率（爬虫东财快照，仅挂 K0；跨层副图，防未来见 crawler_eastmoney.dart）
  eastmoneyFinDebtRatio,
  /// 东财财务·BPS（爬虫东财快照，仅挂 K0；跨层副图，防未来见 crawler_eastmoney.dart）
  eastmoneyFinBps,
  /// 东财质押·质押比例（爬虫东财快照，仅挂 K0；跨层副图，防未来见 crawler_eastmoney.dart）
  eastmoneyPledgeRatio,
  /// 东财股东户数·股东户数（爬虫东财快照，仅挂 K0；跨层副图，防未来见 crawler_eastmoney.dart）
  eastmoneyHolderNum,
  /// 东财股东户数·户数变化率（爬虫东财快照，仅挂 K0；跨层副图，防未来见 crawler_eastmoney.dart）
  eastmoneyHolderRatio,
  /// 东财股东户数·户均持股（爬虫东财快照，仅挂 K0；跨层副图，防未来见 crawler_eastmoney.dart）
  eastmoneyAvgHold,
  /// 东财一致预期·EPS预期（爬虫东财快照，仅挂 K0；跨层副图，防未来见 crawler_eastmoney.dart）
  eastmoneyConsensusEps,
  /// 东财一致预期·综合评级（爬虫东财快照，仅挂 K0；跨层副图，防未来见 crawler_eastmoney.dart）
  eastmoneyConsensusRating,
  /// 东财一致预期·机构数（爬虫东财快照，仅挂 K0；跨层副图，防未来见 crawler_eastmoney.dart）
  eastmoneyConsensusOrgNum,
  /// TV评级·综合评级（爬虫 TradingView 快照，仅挂 K0；跨层副图，防未来见 crawler_tv.dart）
  tvRecommend,
  /// TV评级·均线评级（爬虫 TradingView 快照，仅挂 K0；跨层副图，防未来见 crawler_tv.dart）
  tvMa,
  /// TV评级·振荡器评级（爬虫 TradingView 快照，仅挂 K0；跨层副图，防未来见 crawler_tv.dart）
  tvOsc,
  /// TV评级多周期·15分钟综合（爬虫 TradingView 快照，仅挂 K0；跨层副图，防未来见 crawler_tv.dart）
  tvRec15m,
  /// TV评级多周期·1小时综合（爬虫 TradingView 快照，仅挂 K0；跨层副图，防未来见 crawler_tv.dart）
  tvRec1h,
  /// TV评级多周期·4小时综合（爬虫 TradingView 快照，仅挂 K0；跨层副图，防未来见 crawler_tv.dart）
  tvRec4h,
  /// TV评级多周期·周线综合（爬虫 TradingView 快照，仅挂 K0；跨层副图，防未来见 crawler_tv.dart）
  tvRec1w,
  /// TV评级多周期·月线综合（爬虫 TradingView 快照，仅挂 K0；跨层副图，防未来见 crawler_tv.dart）
  tvRec1m,
}

/// 两融母类副图指标（2026-12-17：母类「两融」下融资净买入/融资余额占比/
/// 融券余额三项独立开关、默认全关；只挂 K0 显示层，但各层级窗口都可开、
/// 每窗本地开关互不影响，与百度母类同一模型）。
extension SubIndicatorKindMargin on SubIndicatorKind {
  bool get isMargin =>
      this == SubIndicatorKind.marginNetBuy ||
      this == SubIndicatorKind.marginBalanceRatio ||
      this == SubIndicatorKind.marginShortBalance;

  /// 两融副图指标 → 爬虫两融字段（非两融类返回 null）。
  MarginField? get marginField => switch (this) {
        SubIndicatorKind.marginNetBuy => MarginField.netBuy,
        SubIndicatorKind.marginBalanceRatio => MarginField.balanceRatio,
        SubIndicatorKind.marginShortBalance => MarginField.shortBalance,
        _ => null,
      };
}

/// 百度副图指标（母类「百度评分/百度分析/百度资金/百度情绪/百度股东」
/// 五组共四十项独立开关、默认全关；只挂 K0 显示层，各层级窗口都可开、
/// 每窗本地开关互不影响，与百度价位同一模型）。
extension SubIndicatorKindBaidu on SubIndicatorKind {
  bool get isBaiduSub =>
      this == SubIndicatorKind.baiduScoreSynthesis ||
      this == SubIndicatorKind.baiduScoreTechnology ||
      this == SubIndicatorKind.baiduScoreCapital ||
      this == SubIndicatorKind.baiduScoreMarket ||
      this == SubIndicatorKind.baiduScoreFinance ||
      this == SubIndicatorKind.baiduAnalysisSynthesis ||
      this == SubIndicatorKind.baiduAnalysisPrice ||
      this == SubIndicatorKind.baiduAnalysisIncome ||
      this == SubIndicatorKind.baiduAnalysisFinance ||
      this == SubIndicatorKind.baiduAnalysisValuation ||
      this == SubIndicatorKind.baiduAnalysisRisk ||
      this == SubIndicatorKind.baiduAnalysisBeatPct ||
      this == SubIndicatorKind.baiduBeta ||
      this == SubIndicatorKind.baiduCorr ||
      this == SubIndicatorKind.baiduVol90d ||
      this == SubIndicatorKind.baiduVol5y ||
      this == SubIndicatorKind.baiduFundSuperNet ||
      this == SubIndicatorKind.baiduFundLargeNet ||
      this == SubIndicatorKind.baiduFundMediumNet ||
      this == SubIndicatorKind.baiduFundLittleNet ||
      this == SubIndicatorKind.baiduFundMainNet ||
      this == SubIndicatorKind.baiduFundMainRank ||
      this == SubIndicatorKind.baiduFundFloatPct ||
      this == SubIndicatorKind.baiduIndustryL1MainNet ||
      this == SubIndicatorKind.baiduIndustryL2MainNet ||
      this == SubIndicatorKind.baiduIndustryL2Net3d ||
      this == SubIndicatorKind.baiduIndustryL2Net5d ||
      this == SubIndicatorKind.baiduIndustryL2Net10d ||
      this == SubIndicatorKind.baiduIndustryL2Net20d ||
      this == SubIndicatorKind.baiduVoteUpRate ||
      this == SubIndicatorKind.baiduVoteWeekRate ||
      this == SubIndicatorKind.baiduSentimentGoodPct ||
      this == SubIndicatorKind.baiduSentimentNeutralPct ||
      this == SubIndicatorKind.baiduSentimentBadPct ||
      this == SubIndicatorKind.baiduSentimentRank ||
      this == SubIndicatorKind.baiduSentimentNewsCount ||
      this == SubIndicatorKind.baiduHolderCount ||
      this == SubIndicatorKind.baiduTop10HolderPct ||
      this == SubIndicatorKind.baiduTop10FloatPct ||
      this == SubIndicatorKind.baiduFloatShareRatio;

  /// 百度副图指标 → 爬虫字段（非百度副图类返回 null）。
  BaiduField? get baiduSubField => switch (this) {
        SubIndicatorKind.baiduScoreSynthesis => BaiduField.scoreSynthesis,
        SubIndicatorKind.baiduScoreTechnology => BaiduField.scoreTechnology,
        SubIndicatorKind.baiduScoreCapital => BaiduField.scoreCapital,
        SubIndicatorKind.baiduScoreMarket => BaiduField.scoreMarket,
        SubIndicatorKind.baiduScoreFinance => BaiduField.scoreFinance,
        SubIndicatorKind.baiduAnalysisSynthesis => BaiduField.analysisSynthesis,
        SubIndicatorKind.baiduAnalysisPrice => BaiduField.analysisPrice,
        SubIndicatorKind.baiduAnalysisIncome => BaiduField.analysisIncome,
        SubIndicatorKind.baiduAnalysisFinance => BaiduField.analysisFinance,
        SubIndicatorKind.baiduAnalysisValuation => BaiduField.analysisValuation,
        SubIndicatorKind.baiduAnalysisRisk => BaiduField.analysisRisk,
        SubIndicatorKind.baiduAnalysisBeatPct => BaiduField.analysisBeatPct,
        SubIndicatorKind.baiduBeta => BaiduField.beta,
        SubIndicatorKind.baiduCorr => BaiduField.corr,
        SubIndicatorKind.baiduVol90d => BaiduField.vol90d,
        SubIndicatorKind.baiduVol5y => BaiduField.vol5y,
        SubIndicatorKind.baiduFundSuperNet => BaiduField.fundSuperNet,
        SubIndicatorKind.baiduFundLargeNet => BaiduField.fundLargeNet,
        SubIndicatorKind.baiduFundMediumNet => BaiduField.fundMediumNet,
        SubIndicatorKind.baiduFundLittleNet => BaiduField.fundLittleNet,
        SubIndicatorKind.baiduFundMainNet => BaiduField.fundMainNet,
        SubIndicatorKind.baiduFundMainRank => BaiduField.fundMainRank,
        SubIndicatorKind.baiduFundFloatPct => BaiduField.fundFloatPct,
        SubIndicatorKind.baiduIndustryL1MainNet => BaiduField.industryL1MainNet,
        SubIndicatorKind.baiduIndustryL2MainNet => BaiduField.industryL2MainNet,
        SubIndicatorKind.baiduIndustryL2Net3d => BaiduField.industryL2Net3d,
        SubIndicatorKind.baiduIndustryL2Net5d => BaiduField.industryL2Net5d,
        SubIndicatorKind.baiduIndustryL2Net10d => BaiduField.industryL2Net10d,
        SubIndicatorKind.baiduIndustryL2Net20d => BaiduField.industryL2Net20d,
        SubIndicatorKind.baiduVoteUpRate => BaiduField.voteUpRate,
        SubIndicatorKind.baiduVoteWeekRate => BaiduField.voteWeekRate,
        SubIndicatorKind.baiduSentimentGoodPct => BaiduField.sentimentGoodPct,
        SubIndicatorKind.baiduSentimentNeutralPct => BaiduField.sentimentNeutralPct,
        SubIndicatorKind.baiduSentimentBadPct => BaiduField.sentimentBadPct,
        SubIndicatorKind.baiduSentimentRank => BaiduField.sentimentRank,
        SubIndicatorKind.baiduSentimentNewsCount => BaiduField.sentimentNewsCount,
        SubIndicatorKind.baiduHolderCount => BaiduField.holderCount,
        SubIndicatorKind.baiduTop10HolderPct => BaiduField.top10HolderPct,
        SubIndicatorKind.baiduTop10FloatPct => BaiduField.top10FloatPct,
        SubIndicatorKind.baiduFloatShareRatio => BaiduField.floatShareRatio,
        _ => null,
      };
}


/// 东财副图指标（母类「东财」下千股千评/估值/诊断/财务/质押/一致预期
/// 六子分组共二十六项独立开关、默认全关；只挂 K0 显示层，各层级窗口
/// 都可开、每窗本地开关互不影响，与百度母类同一模型）。
extension SubIndicatorKindEastmoney on SubIndicatorKind {
  bool get isEastmoneySub =>
      this == SubIndicatorKind.eastmoneyEmcScore ||
      this == SubIndicatorKind.eastmoneyEmcRank ||
      this == SubIndicatorKind.eastmoneyEmcFocus ||
      this == SubIndicatorKind.eastmoneyEmcOrg ||
      this == SubIndicatorKind.eastmoneyEmcPrimeInflow ||
      this == SubIndicatorKind.eastmoneyPeTtm ||
      this == SubIndicatorKind.eastmoneyPb ||
      this == SubIndicatorKind.eastmoneyPsTtm ||
      this == SubIndicatorKind.eastmoneyPeg ||
      this == SubIndicatorKind.eastmoneyTotalMktCap ||
      this == SubIndicatorKind.eastmoneyRise1Prob ||
      this == SubIndicatorKind.eastmoneyRise5Prob ||
      this == SubIndicatorKind.eastmoneyParticipation ||
      this == SubIndicatorKind.eastmoneyPopularityRank ||
      this == SubIndicatorKind.eastmoneyFocusIndex ||
      this == SubIndicatorKind.eastmoneyFinEps ||
      this == SubIndicatorKind.eastmoneyFinRoe ||
      this == SubIndicatorKind.eastmoneyFinRevYoy ||
      this == SubIndicatorKind.eastmoneyFinNpYoy ||
      this == SubIndicatorKind.eastmoneyFinGrossMargin ||
      this == SubIndicatorKind.eastmoneyFinDebtRatio ||
      this == SubIndicatorKind.eastmoneyFinBps ||
      this == SubIndicatorKind.eastmoneyPledgeRatio ||
      this == SubIndicatorKind.eastmoneyHolderNum ||
      this == SubIndicatorKind.eastmoneyHolderRatio ||
      this == SubIndicatorKind.eastmoneyAvgHold ||
      this == SubIndicatorKind.eastmoneyConsensusEps ||
      this == SubIndicatorKind.eastmoneyConsensusRating ||
      this == SubIndicatorKind.eastmoneyConsensusOrgNum;

  /// 东财副图指标 → 爬虫字段（非东财副图类返回 null）。
  EastmoneyField? get eastmoneySubField => switch (this) {
        SubIndicatorKind.eastmoneyEmcScore => EastmoneyField.emcScore,
        SubIndicatorKind.eastmoneyEmcRank => EastmoneyField.emcRank,
        SubIndicatorKind.eastmoneyEmcFocus => EastmoneyField.emcFocus,
        SubIndicatorKind.eastmoneyEmcOrg => EastmoneyField.emcOrg,
        SubIndicatorKind.eastmoneyEmcPrimeInflow => EastmoneyField.emcPrimeInflow,
        SubIndicatorKind.eastmoneyPeTtm => EastmoneyField.peTtm,
        SubIndicatorKind.eastmoneyPb => EastmoneyField.pb,
        SubIndicatorKind.eastmoneyPsTtm => EastmoneyField.psTtm,
        SubIndicatorKind.eastmoneyPeg => EastmoneyField.peg,
        SubIndicatorKind.eastmoneyTotalMktCap => EastmoneyField.totalMktCap,
        SubIndicatorKind.eastmoneyRise1Prob => EastmoneyField.rise1Prob,
        SubIndicatorKind.eastmoneyRise5Prob => EastmoneyField.rise5Prob,
        SubIndicatorKind.eastmoneyParticipation => EastmoneyField.participation,
        SubIndicatorKind.eastmoneyPopularityRank => EastmoneyField.popularityRank,
        SubIndicatorKind.eastmoneyFocusIndex => EastmoneyField.focusIndex,
        SubIndicatorKind.eastmoneyFinEps => EastmoneyField.finEps,
        SubIndicatorKind.eastmoneyFinRoe => EastmoneyField.finRoe,
        SubIndicatorKind.eastmoneyFinRevYoy => EastmoneyField.finRevYoy,
        SubIndicatorKind.eastmoneyFinNpYoy => EastmoneyField.finNpYoy,
        SubIndicatorKind.eastmoneyFinGrossMargin => EastmoneyField.finGrossMargin,
        SubIndicatorKind.eastmoneyFinDebtRatio => EastmoneyField.finDebtRatio,
        SubIndicatorKind.eastmoneyFinBps => EastmoneyField.finBps,
        SubIndicatorKind.eastmoneyPledgeRatio => EastmoneyField.pledgeRatio,
        SubIndicatorKind.eastmoneyHolderNum => EastmoneyField.holderNum,
        SubIndicatorKind.eastmoneyHolderRatio => EastmoneyField.holderRatio,
        SubIndicatorKind.eastmoneyAvgHold => EastmoneyField.avgHold,
        SubIndicatorKind.eastmoneyConsensusEps => EastmoneyField.consensusEps,
        SubIndicatorKind.eastmoneyConsensusRating => EastmoneyField.consensusRating,
        SubIndicatorKind.eastmoneyConsensusOrgNum => EastmoneyField.consensusOrgNum,
        _ => null,
      };
}

/// TV 评级副图指标（母类「TV评级」下综合/均线/振荡器直属三项 +
/// 多周期子分组五项独立开关、默认全关；只挂 K0 显示层，各层级窗口
/// 都可开、每窗本地开关互不影响，与东财母类同一模型）。
extension SubIndicatorKindTv on SubIndicatorKind {
  bool get isTvSub =>
      this == SubIndicatorKind.tvRecommend ||
      this == SubIndicatorKind.tvMa ||
      this == SubIndicatorKind.tvOsc ||
      this == SubIndicatorKind.tvRec15m ||
      this == SubIndicatorKind.tvRec1h ||
      this == SubIndicatorKind.tvRec4h ||
      this == SubIndicatorKind.tvRec1w ||
      this == SubIndicatorKind.tvRec1m;

  /// TV 副图指标 → 爬虫字段（非 TV 副图类返回 null）。
  TvField? get tvSubField => switch (this) {
        SubIndicatorKind.tvRecommend => TvField.recommend,
        SubIndicatorKind.tvMa => TvField.ma,
        SubIndicatorKind.tvOsc => TvField.osc,
        SubIndicatorKind.tvRec15m => TvField.rec15m,
        SubIndicatorKind.tvRec1h => TvField.rec1h,
        SubIndicatorKind.tvRec4h => TvField.rec4h,
        SubIndicatorKind.tvRec1w => TvField.rec1w,
        SubIndicatorKind.tvRec1m => TvField.rec1m,
        _ => null,
      };
}

/// 副图指标类别元数据。
extension SubIndicatorKindMeta on SubIndicatorKind {
  String get categoryLabel {
    switch (this) {
      case SubIndicatorKind.volume:
        return '成交量';
      case SubIndicatorKind.tickCount:
        return '笔数';
      case SubIndicatorKind.fractalConfirm:
        return '分型确认';
      case SubIndicatorKind.fractalJudgment:
        return '分型判断';
      case SubIndicatorKind.fractalPeakDist:
        return '分型极点距';
      case SubIndicatorKind.truncation:
        return '截断';
      case SubIndicatorKind.zsConfirm:
        return '中枢确认';
      case SubIndicatorKind.zsJudgment:
        return '中枢判断';
      case SubIndicatorKind.buy1:
      case SubIndicatorKind.buy2:
      case SubIndicatorKind.buyN:
        return 'KnN类BS';
      case SubIndicatorKind.adjacentRatio:
        return '比例';
      case SubIndicatorKind.lineSlope:
        return '斜率';
      case SubIndicatorKind.macd:
        return 'MACD';
      case SubIndicatorKind.rsi:
        return 'RSI';
      case SubIndicatorKind.kdj:
        return 'KDJ';
      case SubIndicatorKind.divergence:
        return '背驰';
      case SubIndicatorKind.chipDist:
      case SubIndicatorKind.winner:
      case SubIndicatorKind.trapped:
      case SubIndicatorKind.cys:
      case SubIndicatorKind.cyqk:
      case SubIndicatorKind.cyqkBar:
      case SubIndicatorKind.lockFactor:
      case SubIndicatorKind.asr:
      case SubIndicatorKind.ckdp:
      case SubIndicatorKind.ckdw:
      case SubIndicatorKind.cbw:
      case SubIndicatorKind.rpy:
      case SubIndicatorKind.myp:
      case SubIndicatorKind.shiftDown:
      case SubIndicatorKind.sideways:
      case SubIndicatorKind.ninetyThree:
      case SubIndicatorKind.cyf:
        return '筹码';
      case SubIndicatorKind.marginNetBuy:
      case SubIndicatorKind.marginBalanceRatio:
      case SubIndicatorKind.marginShortBalance:
        return '两融';
      case SubIndicatorKind.baiduScoreSynthesis:
      case SubIndicatorKind.baiduScoreTechnology:
      case SubIndicatorKind.baiduScoreCapital:
      case SubIndicatorKind.baiduScoreMarket:
      case SubIndicatorKind.baiduScoreFinance:
      case SubIndicatorKind.baiduAnalysisSynthesis:
      case SubIndicatorKind.baiduAnalysisPrice:
      case SubIndicatorKind.baiduAnalysisIncome:
      case SubIndicatorKind.baiduAnalysisFinance:
      case SubIndicatorKind.baiduAnalysisValuation:
      case SubIndicatorKind.baiduAnalysisRisk:
      case SubIndicatorKind.baiduAnalysisBeatPct:
        return '百度';
      case SubIndicatorKind.baiduBeta:
      case SubIndicatorKind.baiduCorr:
      case SubIndicatorKind.baiduVol90d:
      case SubIndicatorKind.baiduVol5y:
        return '百度';
      case SubIndicatorKind.baiduFundSuperNet:
      case SubIndicatorKind.baiduFundLargeNet:
      case SubIndicatorKind.baiduFundMediumNet:
      case SubIndicatorKind.baiduFundLittleNet:
      case SubIndicatorKind.baiduFundMainNet:
      case SubIndicatorKind.baiduFundMainRank:
      case SubIndicatorKind.baiduFundFloatPct:
      case SubIndicatorKind.baiduIndustryL1MainNet:
      case SubIndicatorKind.baiduIndustryL2MainNet:
      case SubIndicatorKind.baiduIndustryL2Net3d:
      case SubIndicatorKind.baiduIndustryL2Net5d:
      case SubIndicatorKind.baiduIndustryL2Net10d:
      case SubIndicatorKind.baiduIndustryL2Net20d:
        return '百度';
      case SubIndicatorKind.baiduVoteUpRate:
      case SubIndicatorKind.baiduVoteWeekRate:
      case SubIndicatorKind.baiduSentimentGoodPct:
      case SubIndicatorKind.baiduSentimentNeutralPct:
      case SubIndicatorKind.baiduSentimentBadPct:
      case SubIndicatorKind.baiduSentimentRank:
      case SubIndicatorKind.baiduSentimentNewsCount:
        return '百度';
      case SubIndicatorKind.baiduHolderCount:
      case SubIndicatorKind.baiduTop10HolderPct:
      case SubIndicatorKind.baiduTop10FloatPct:
      case SubIndicatorKind.baiduFloatShareRatio:
        return '百度';
      case SubIndicatorKind.eastmoneyEmcScore:
      case SubIndicatorKind.eastmoneyEmcRank:
      case SubIndicatorKind.eastmoneyEmcFocus:
      case SubIndicatorKind.eastmoneyEmcOrg:
      case SubIndicatorKind.eastmoneyEmcPrimeInflow:
      case SubIndicatorKind.eastmoneyPeTtm:
      case SubIndicatorKind.eastmoneyPb:
      case SubIndicatorKind.eastmoneyPsTtm:
      case SubIndicatorKind.eastmoneyPeg:
      case SubIndicatorKind.eastmoneyTotalMktCap:
      case SubIndicatorKind.eastmoneyRise1Prob:
      case SubIndicatorKind.eastmoneyRise5Prob:
      case SubIndicatorKind.eastmoneyParticipation:
      case SubIndicatorKind.eastmoneyPopularityRank:
      case SubIndicatorKind.eastmoneyFocusIndex:
      case SubIndicatorKind.eastmoneyFinEps:
      case SubIndicatorKind.eastmoneyFinRoe:
      case SubIndicatorKind.eastmoneyFinRevYoy:
      case SubIndicatorKind.eastmoneyFinNpYoy:
      case SubIndicatorKind.eastmoneyFinGrossMargin:
      case SubIndicatorKind.eastmoneyFinDebtRatio:
      case SubIndicatorKind.eastmoneyFinBps:
      case SubIndicatorKind.eastmoneyPledgeRatio:
      case SubIndicatorKind.eastmoneyHolderNum:
      case SubIndicatorKind.eastmoneyHolderRatio:
      case SubIndicatorKind.eastmoneyAvgHold:
      case SubIndicatorKind.eastmoneyConsensusEps:
      case SubIndicatorKind.eastmoneyConsensusRating:
      case SubIndicatorKind.eastmoneyConsensusOrgNum:
        return '东财';
      case SubIndicatorKind.tvRecommend:
      case SubIndicatorKind.tvMa:
      case SubIndicatorKind.tvOsc:
      case SubIndicatorKind.tvRec15m:
      case SubIndicatorKind.tvRec1h:
      case SubIndicatorKind.tvRec4h:
      case SubIndicatorKind.tvRec1w:
      case SubIndicatorKind.tvRec1m:
        return 'TV评级';
    }
  }

  int get categoryOrder {
    switch (this) {
      case SubIndicatorKind.volume:
        return 0;
      case SubIndicatorKind.tickCount:
        return 1;
      case SubIndicatorKind.fractalConfirm:
        return 2;
      case SubIndicatorKind.fractalJudgment:
        return 3;
      case SubIndicatorKind.fractalPeakDist:
        return 4;
      case SubIndicatorKind.truncation:
        return 5;
      case SubIndicatorKind.zsConfirm:
        return 6;
      case SubIndicatorKind.zsJudgment:
        return 7;
      case SubIndicatorKind.buy1:
      case SubIndicatorKind.buy2:
      case SubIndicatorKind.buyN:
        return 8;
      case SubIndicatorKind.adjacentRatio:
        return 9;
      case SubIndicatorKind.lineSlope:
        return 10;
      case SubIndicatorKind.macd:
        return 13;
      case SubIndicatorKind.rsi:
        return 14;
      case SubIndicatorKind.kdj:
        return 15;
      case SubIndicatorKind.divergence:
        return 16;
      case SubIndicatorKind.chipDist:
        return 17;
      case SubIndicatorKind.winner:
        return 18;
      case SubIndicatorKind.trapped:
        return 19;
      case SubIndicatorKind.cys:
        return 20;
      case SubIndicatorKind.cyqk:
        return 21;
      case SubIndicatorKind.asr:
        return 22;
      case SubIndicatorKind.ckdp:
        return 23;
      case SubIndicatorKind.ckdw:
        return 24;
      case SubIndicatorKind.cbw:
        return 25;
      case SubIndicatorKind.rpy:
        return 26;
      case SubIndicatorKind.myp:
        return 27;
      case SubIndicatorKind.shiftDown:
        return 28;
      case SubIndicatorKind.sideways:
        return 29;
      case SubIndicatorKind.ninetyThree:
        return 30;
      case SubIndicatorKind.cyqkBar:
        return 31;
      case SubIndicatorKind.lockFactor:
        return 32;
      case SubIndicatorKind.cyf:
        return 34;
      case SubIndicatorKind.marginNetBuy:
        return 35;
      case SubIndicatorKind.marginBalanceRatio:
        return 36;
      case SubIndicatorKind.marginShortBalance:
        return 37;
      case SubIndicatorKind.baiduScoreSynthesis:
        return 40;
      case SubIndicatorKind.baiduScoreTechnology:
        return 40;
      case SubIndicatorKind.baiduScoreCapital:
        return 40;
      case SubIndicatorKind.baiduScoreMarket:
        return 40;
      case SubIndicatorKind.baiduScoreFinance:
        return 40;
      case SubIndicatorKind.baiduAnalysisSynthesis:
        return 40;
      case SubIndicatorKind.baiduAnalysisPrice:
        return 40;
      case SubIndicatorKind.baiduAnalysisIncome:
        return 40;
      case SubIndicatorKind.baiduAnalysisFinance:
        return 40;
      case SubIndicatorKind.baiduAnalysisValuation:
        return 40;
      case SubIndicatorKind.baiduAnalysisRisk:
        return 40;
      case SubIndicatorKind.baiduAnalysisBeatPct:
        return 40;
      case SubIndicatorKind.baiduBeta:
        return 40;
      case SubIndicatorKind.baiduCorr:
        return 40;
      case SubIndicatorKind.baiduVol90d:
        return 40;
      case SubIndicatorKind.baiduVol5y:
        return 40;
      case SubIndicatorKind.baiduFundSuperNet:
        return 40;
      case SubIndicatorKind.baiduFundLargeNet:
        return 40;
      case SubIndicatorKind.baiduFundMediumNet:
        return 40;
      case SubIndicatorKind.baiduFundLittleNet:
        return 40;
      case SubIndicatorKind.baiduFundMainNet:
        return 40;
      case SubIndicatorKind.baiduFundMainRank:
        return 40;
      case SubIndicatorKind.baiduFundFloatPct:
        return 40;
      case SubIndicatorKind.baiduIndustryL1MainNet:
        return 40;
      case SubIndicatorKind.baiduIndustryL2MainNet:
        return 40;
      case SubIndicatorKind.baiduIndustryL2Net3d:
        return 40;
      case SubIndicatorKind.baiduIndustryL2Net5d:
        return 40;
      case SubIndicatorKind.baiduIndustryL2Net10d:
        return 40;
      case SubIndicatorKind.baiduIndustryL2Net20d:
        return 40;
      case SubIndicatorKind.baiduVoteUpRate:
        return 40;
      case SubIndicatorKind.baiduVoteWeekRate:
        return 40;
      case SubIndicatorKind.baiduSentimentGoodPct:
        return 40;
      case SubIndicatorKind.baiduSentimentNeutralPct:
        return 40;
      case SubIndicatorKind.baiduSentimentBadPct:
        return 40;
      case SubIndicatorKind.baiduSentimentRank:
        return 40;
      case SubIndicatorKind.baiduSentimentNewsCount:
        return 40;
      case SubIndicatorKind.baiduHolderCount:
        return 40;
      case SubIndicatorKind.baiduTop10HolderPct:
        return 40;
      case SubIndicatorKind.baiduTop10FloatPct:
        return 40;
      case SubIndicatorKind.baiduFloatShareRatio:
        return 40;
      case SubIndicatorKind.eastmoneyEmcScore:
        return 41;
      case SubIndicatorKind.eastmoneyEmcRank:
        return 41;
      case SubIndicatorKind.eastmoneyEmcFocus:
        return 41;
      case SubIndicatorKind.eastmoneyEmcOrg:
        return 41;
      case SubIndicatorKind.eastmoneyEmcPrimeInflow:
        return 41;
      case SubIndicatorKind.eastmoneyPeTtm:
        return 41;
      case SubIndicatorKind.eastmoneyPb:
        return 41;
      case SubIndicatorKind.eastmoneyPsTtm:
        return 41;
      case SubIndicatorKind.eastmoneyPeg:
        return 41;
      case SubIndicatorKind.eastmoneyTotalMktCap:
        return 41;
      case SubIndicatorKind.eastmoneyRise1Prob:
        return 41;
      case SubIndicatorKind.eastmoneyRise5Prob:
        return 41;
      case SubIndicatorKind.eastmoneyParticipation:
        return 41;
      case SubIndicatorKind.eastmoneyPopularityRank:
        return 41;
      case SubIndicatorKind.eastmoneyFocusIndex:
        return 41;
      case SubIndicatorKind.eastmoneyFinEps:
        return 41;
      case SubIndicatorKind.eastmoneyFinRoe:
        return 41;
      case SubIndicatorKind.eastmoneyFinRevYoy:
        return 41;
      case SubIndicatorKind.eastmoneyFinNpYoy:
        return 41;
      case SubIndicatorKind.eastmoneyFinGrossMargin:
        return 41;
      case SubIndicatorKind.eastmoneyFinDebtRatio:
        return 41;
      case SubIndicatorKind.eastmoneyFinBps:
        return 41;
      case SubIndicatorKind.eastmoneyPledgeRatio:
        return 41;
      case SubIndicatorKind.eastmoneyHolderNum:
        return 41;
      case SubIndicatorKind.eastmoneyHolderRatio:
        return 41;
      case SubIndicatorKind.eastmoneyAvgHold:
        return 41;
      case SubIndicatorKind.eastmoneyConsensusEps:
        return 41;
      case SubIndicatorKind.eastmoneyConsensusRating:
        return 41;
      case SubIndicatorKind.eastmoneyConsensusOrgNum:
        return 41;
      case SubIndicatorKind.tvRecommend:
        return 42;
      case SubIndicatorKind.tvMa:
        return 42;
      case SubIndicatorKind.tvOsc:
        return 42;
      case SubIndicatorKind.tvRec15m:
        return 42;
      case SubIndicatorKind.tvRec1h:
        return 42;
      case SubIndicatorKind.tvRec4h:
        return 42;
      case SubIndicatorKind.tvRec1w:
        return 42;
      case SubIndicatorKind.tvRec1m:
        return 42;
    }
  }

  /// 百度母类下的二级分组（选择面板嵌套下拉用；两融/其它母类返回 null）。
  String? get subCategoryLabel {
    switch (this) {
      case SubIndicatorKind.baiduScoreSynthesis:
      case SubIndicatorKind.baiduScoreTechnology:
      case SubIndicatorKind.baiduScoreCapital:
      case SubIndicatorKind.baiduScoreMarket:
      case SubIndicatorKind.baiduScoreFinance:
        return '评分';
      case SubIndicatorKind.baiduAnalysisSynthesis:
      case SubIndicatorKind.baiduAnalysisPrice:
      case SubIndicatorKind.baiduAnalysisIncome:
      case SubIndicatorKind.baiduAnalysisFinance:
      case SubIndicatorKind.baiduAnalysisValuation:
      case SubIndicatorKind.baiduAnalysisRisk:
      case SubIndicatorKind.baiduAnalysisBeatPct:
      case SubIndicatorKind.baiduBeta:
      case SubIndicatorKind.baiduCorr:
      case SubIndicatorKind.baiduVol90d:
      case SubIndicatorKind.baiduVol5y:
        return '分析';
      case SubIndicatorKind.baiduFundSuperNet:
      case SubIndicatorKind.baiduFundLargeNet:
      case SubIndicatorKind.baiduFundMediumNet:
      case SubIndicatorKind.baiduFundLittleNet:
      case SubIndicatorKind.baiduFundMainNet:
      case SubIndicatorKind.baiduFundMainRank:
      case SubIndicatorKind.baiduFundFloatPct:
      case SubIndicatorKind.baiduIndustryL1MainNet:
      case SubIndicatorKind.baiduIndustryL2MainNet:
      case SubIndicatorKind.baiduIndustryL2Net3d:
      case SubIndicatorKind.baiduIndustryL2Net5d:
      case SubIndicatorKind.baiduIndustryL2Net10d:
      case SubIndicatorKind.baiduIndustryL2Net20d:
        return '资金';
      case SubIndicatorKind.baiduVoteUpRate:
      case SubIndicatorKind.baiduVoteWeekRate:
      case SubIndicatorKind.baiduSentimentGoodPct:
      case SubIndicatorKind.baiduSentimentNeutralPct:
      case SubIndicatorKind.baiduSentimentBadPct:
      case SubIndicatorKind.baiduSentimentRank:
      case SubIndicatorKind.baiduSentimentNewsCount:
        return '情绪';
      case SubIndicatorKind.baiduHolderCount:
      case SubIndicatorKind.baiduTop10HolderPct:
      case SubIndicatorKind.baiduTop10FloatPct:
      case SubIndicatorKind.baiduFloatShareRatio:
        return '股东';
      case SubIndicatorKind.eastmoneyEmcScore:
      case SubIndicatorKind.eastmoneyEmcRank:
      case SubIndicatorKind.eastmoneyEmcFocus:
      case SubIndicatorKind.eastmoneyEmcOrg:
      case SubIndicatorKind.eastmoneyEmcPrimeInflow:
        return '千股千评';
      case SubIndicatorKind.eastmoneyPeTtm:
      case SubIndicatorKind.eastmoneyPb:
      case SubIndicatorKind.eastmoneyPsTtm:
      case SubIndicatorKind.eastmoneyPeg:
      case SubIndicatorKind.eastmoneyTotalMktCap:
        return '估值';
      case SubIndicatorKind.eastmoneyRise1Prob:
      case SubIndicatorKind.eastmoneyRise5Prob:
      case SubIndicatorKind.eastmoneyParticipation:
      case SubIndicatorKind.eastmoneyPopularityRank:
      case SubIndicatorKind.eastmoneyFocusIndex:
        return '诊断';
      case SubIndicatorKind.eastmoneyFinEps:
      case SubIndicatorKind.eastmoneyFinRoe:
      case SubIndicatorKind.eastmoneyFinRevYoy:
      case SubIndicatorKind.eastmoneyFinNpYoy:
      case SubIndicatorKind.eastmoneyFinGrossMargin:
      case SubIndicatorKind.eastmoneyFinDebtRatio:
      case SubIndicatorKind.eastmoneyFinBps:
        return '财务';
      case SubIndicatorKind.eastmoneyPledgeRatio:
        return '质押';
      case SubIndicatorKind.eastmoneyHolderNum:
      case SubIndicatorKind.eastmoneyHolderRatio:
      case SubIndicatorKind.eastmoneyAvgHold:
        return '股东户数';
      case SubIndicatorKind.eastmoneyConsensusEps:
      case SubIndicatorKind.eastmoneyConsensusRating:
      case SubIndicatorKind.eastmoneyConsensusOrgNum:
        return '一致预期';
      case SubIndicatorKind.tvRec15m:
      case SubIndicatorKind.tvRec1h:
      case SubIndicatorKind.tvRec4h:
      case SubIndicatorKind.tvRec1w:
      case SubIndicatorKind.tvRec1m:
        return '多周期';
      default:
        return null;
    }
  }

  int get subCategoryOrder {
    switch (subCategoryLabel) {
      case '评分':
        return 0;
      case '分析':
        return 1;
      case '资金':
        return 2;
      case '情绪':
        return 3;
      case '股东':
        return 4;
      case '千股千评':
        return 0;
      case '估值':
        return 1;
      case '诊断':
        return 2;
      case '财务':
        return 3;
      case '股东户数':
        return 4;
      case '质押':
        return 5;
      case '一致预期':
        return 6;
      case '多周期':
        return 0;
      default:
        return 0;
    }
  }
}

/// 类号中文（副图命名：三类/四类…）
String bsClassChinese(int cls) {
  const names = <int, String>{
    1: '一',
    2: '二',
    3: '三',
    4: '四',
    5: '五',
    6: '六',
    7: '七',
    8: '八',
    9: '九',
    10: '十',
    11: '十一',
    12: '十二',
    13: '十三',
    14: '十四',
    15: '十五',
    16: '十六',
    17: '十七',
    18: '十八',
    19: '十九',
    20: '二十',
  };
  // >9 须用中文名，避免 K1+11 →「K111类BS」粘连
  return names[cls] ?? '$cls';
}

/// 副图一项指标。
class SubChartIndicator {
  final SubIndicatorKind kind;
  final int kn;
  /// 仅 buyN：类号 ≥3；其它 kind 为 null
  final int? bsClass;
  /// 仅 divergence：12 力度算法分项
  final DivergenceAlgo? diverAlgo;

  /// kn=0：K0成交量；kn≥1：Kn成交量（LevelBundle.level==kn）。
  const SubChartIndicator.volume(this.kn)
      : kind = SubIndicatorKind.volume,
        bsClass = null,
        diverAlgo = null;
  /// kn=0：K0笔数；kn≥1：Kn笔数（逐笔离线数据，与成交量同设计逻辑）。
  const SubChartIndicator.tickCount(this.kn)
      : kind = SubIndicatorKind.tickCount,
        bsClass = null,
        diverAlgo = null;
  const SubChartIndicator.fractalConfirm(this.kn)
      : kind = SubIndicatorKind.fractalConfirm,
        bsClass = null,
        diverAlgo = null;
  const SubChartIndicator.fractalJudgment(this.kn)
      : kind = SubIndicatorKind.fractalJudgment,
        bsClass = null,
        diverAlgo = null;
  const SubChartIndicator.fractalPeakDist(this.kn)
      : kind = SubIndicatorKind.fractalPeakDist,
        bsClass = null,
        diverAlgo = null;
  const SubChartIndicator.truncation(this.kn)
      : kind = SubIndicatorKind.truncation,
        bsClass = null,
        diverAlgo = null;
  /// kn 与中枢同号：K0中枢确认…Kn中枢确认
  const SubChartIndicator.zsConfirm(this.kn)
      : kind = SubIndicatorKind.zsConfirm,
        bsClass = null,
        diverAlgo = null;
  /// kn 与中枢同号：K0中枢判断…Kn中枢判断
  const SubChartIndicator.zsJudgment(this.kn)
      : kind = SubIndicatorKind.zsJudgment,
        bsClass = null,
        diverAlgo = null;
  /// kn 与中枢同号：K0一类BS…Kn一类BS（买+卖同槽）
  const SubChartIndicator.buy1(this.kn)
      : kind = SubIndicatorKind.buy1,
        bsClass = null,
        diverAlgo = null;
  /// kn 与中枢同号：K0二类BS…Kn二类BS（买+卖同槽）
  const SubChartIndicator.buy2(this.kn)
      : kind = SubIndicatorKind.buy2,
        bsClass = null,
        diverAlgo = null;
  /// kn 与中枢同号：K0三类BS…；bsClass≥3
  const SubChartIndicator.buyN(this.kn, this.bsClass)
      : kind = SubIndicatorKind.buyN,
        diverAlgo = null;
  /// kn=连线显示层：K0相邻比例…（动态：冻段+展示轨虚线；方案B 数据 level==kn）
  const SubChartIndicator.adjacentRatio(this.kn)
      : kind = SubIndicatorKind.adjacentRatio,
        bsClass = null,
        diverAlgo = null;
  /// kn=连线显示层：K0连线斜率…（动态：冻段+展示轨；方案B 数据 level==kn）
  const SubChartIndicator.lineSlope(this.kn)
      : kind = SubIndicatorKind.lineSlope,
        bsClass = null,
        diverAlgo = null;
  const SubChartIndicator.macd(this.kn)
      : kind = SubIndicatorKind.macd,
        bsClass = null,
        diverAlgo = null;
  const SubChartIndicator.rsi(this.kn)
      : kind = SubIndicatorKind.rsi,
        bsClass = null,
        diverAlgo = null;
  const SubChartIndicator.kdj(this.kn)
      : kind = SubIndicatorKind.kdj,
        bsClass = null,
        diverAlgo = null;
  /// kn 同中枢；algo=力度算法
  const SubChartIndicator.divergence(this.kn, DivergenceAlgo algo)
      : kind = SubIndicatorKind.divergence,
        bsClass = null,
        diverAlgo = algo;
  const SubChartIndicator.chipDist(this.kn)
      : kind = SubIndicatorKind.chipDist,
        bsClass = null,
        diverAlgo = null;
  const SubChartIndicator.winner(this.kn)
      : kind = SubIndicatorKind.winner,
        bsClass = null,
        diverAlgo = null;
  const SubChartIndicator.trapped(this.kn)
      : kind = SubIndicatorKind.trapped,
        bsClass = null,
        diverAlgo = null;
  const SubChartIndicator.cys(this.kn)
      : kind = SubIndicatorKind.cys,
        bsClass = null,
        diverAlgo = null;
  const SubChartIndicator.cyqk(this.kn)
      : kind = SubIndicatorKind.cyqk,
        bsClass = null,
        diverAlgo = null;
  const SubChartIndicator.asr(this.kn)
      : kind = SubIndicatorKind.asr,
        bsClass = null,
        diverAlgo = null;
  const SubChartIndicator.ckdp(this.kn)
      : kind = SubIndicatorKind.ckdp,
        bsClass = null,
        diverAlgo = null;
  const SubChartIndicator.ckdw(this.kn)
      : kind = SubIndicatorKind.ckdw,
        bsClass = null,
        diverAlgo = null;
  const SubChartIndicator.cbw(this.kn)
      : kind = SubIndicatorKind.cbw,
        bsClass = null,
        diverAlgo = null;
  const SubChartIndicator.rpy(this.kn)
      : kind = SubIndicatorKind.rpy,
        bsClass = null,
        diverAlgo = null;
  const SubChartIndicator.myp(this.kn)
      : kind = SubIndicatorKind.myp,
        bsClass = null,
        diverAlgo = null;
  const SubChartIndicator.shiftDown(this.kn)
      : kind = SubIndicatorKind.shiftDown,
        bsClass = null,
        diverAlgo = null;
  const SubChartIndicator.sideways(this.kn)
      : kind = SubIndicatorKind.sideways,
        bsClass = null,
        diverAlgo = null;
  const SubChartIndicator.ninetyThree(this.kn)
      : kind = SubIndicatorKind.ninetyThree,
        bsClass = null,
        diverAlgo = null;
  const SubChartIndicator.cyf(this.kn)
      : kind = SubIndicatorKind.cyf,
        bsClass = null,
        diverAlgo = null;
  const SubChartIndicator.cyqkBar(this.kn)
      : kind = SubIndicatorKind.cyqkBar,
        bsClass = null,
        diverAlgo = null;
  const SubChartIndicator.lockFactor(this.kn)
      : kind = SubIndicatorKind.lockFactor,
        bsClass = null,
        diverAlgo = null;
  /// 仅挂 K0。两融·融资净买入（爬虫数据按代码读 margin.csv）。
  const SubChartIndicator.marginNetBuy(this.kn)
      : kind = SubIndicatorKind.marginNetBuy,
        bsClass = null,
        diverAlgo = null;
  /// 仅挂 K0。两融·融资余额占比。
  const SubChartIndicator.marginBalanceRatio(this.kn)
      : kind = SubIndicatorKind.marginBalanceRatio,
        bsClass = null,
        diverAlgo = null;
  /// 仅挂 K0。两融·融券余额。
  const SubChartIndicator.marginShortBalance(this.kn)
      : kind = SubIndicatorKind.marginShortBalance,
        bsClass = null,
        diverAlgo = null;
  /// 仅挂 K0。百度评分·综合评分。
  const SubChartIndicator.baiduScoreSynthesis(this.kn)
      : kind = SubIndicatorKind.baiduScoreSynthesis,
        bsClass = null,
        diverAlgo = null;
  /// 仅挂 K0。百度评分·技术评分。
  const SubChartIndicator.baiduScoreTechnology(this.kn)
      : kind = SubIndicatorKind.baiduScoreTechnology,
        bsClass = null,
        diverAlgo = null;
  /// 仅挂 K0。百度评分·资金评分。
  const SubChartIndicator.baiduScoreCapital(this.kn)
      : kind = SubIndicatorKind.baiduScoreCapital,
        bsClass = null,
        diverAlgo = null;
  /// 仅挂 K0。百度评分·市场评分。
  const SubChartIndicator.baiduScoreMarket(this.kn)
      : kind = SubIndicatorKind.baiduScoreMarket,
        bsClass = null,
        diverAlgo = null;
  /// 仅挂 K0。百度评分·财务评分。
  const SubChartIndicator.baiduScoreFinance(this.kn)
      : kind = SubIndicatorKind.baiduScoreFinance,
        bsClass = null,
        diverAlgo = null;
  /// 仅挂 K0。百度评分·分析综合评分。
  const SubChartIndicator.baiduAnalysisSynthesis(this.kn)
      : kind = SubIndicatorKind.baiduAnalysisSynthesis,
        bsClass = null,
        diverAlgo = null;
  /// 仅挂 K0。百度评分·行情评分。
  const SubChartIndicator.baiduAnalysisPrice(this.kn)
      : kind = SubIndicatorKind.baiduAnalysisPrice,
        bsClass = null,
        diverAlgo = null;
  /// 仅挂 K0。百度评分·收益评分。
  const SubChartIndicator.baiduAnalysisIncome(this.kn)
      : kind = SubIndicatorKind.baiduAnalysisIncome,
        bsClass = null,
        diverAlgo = null;
  /// 仅挂 K0。百度评分·财务分析评分。
  const SubChartIndicator.baiduAnalysisFinance(this.kn)
      : kind = SubIndicatorKind.baiduAnalysisFinance,
        bsClass = null,
        diverAlgo = null;
  /// 仅挂 K0。百度评分·估值评分。
  const SubChartIndicator.baiduAnalysisValuation(this.kn)
      : kind = SubIndicatorKind.baiduAnalysisValuation,
        bsClass = null,
        diverAlgo = null;
  /// 仅挂 K0。百度评分·风险评分。
  const SubChartIndicator.baiduAnalysisRisk(this.kn)
      : kind = SubIndicatorKind.baiduAnalysisRisk,
        bsClass = null,
        diverAlgo = null;
  /// 仅挂 K0。百度评分·打败占比。
  const SubChartIndicator.baiduAnalysisBeatPct(this.kn)
      : kind = SubIndicatorKind.baiduAnalysisBeatPct,
        bsClass = null,
        diverAlgo = null;
  /// 仅挂 K0。百度分析·Beta。
  const SubChartIndicator.baiduBeta(this.kn)
      : kind = SubIndicatorKind.baiduBeta,
        bsClass = null,
        diverAlgo = null;
  /// 仅挂 K0。百度分析·相关性。
  const SubChartIndicator.baiduCorr(this.kn)
      : kind = SubIndicatorKind.baiduCorr,
        bsClass = null,
        diverAlgo = null;
  /// 仅挂 K0。百度分析·90日波动率。
  const SubChartIndicator.baiduVol90d(this.kn)
      : kind = SubIndicatorKind.baiduVol90d,
        bsClass = null,
        diverAlgo = null;
  /// 仅挂 K0。百度分析·5年波动率。
  const SubChartIndicator.baiduVol5y(this.kn)
      : kind = SubIndicatorKind.baiduVol5y,
        bsClass = null,
        diverAlgo = null;
  /// 仅挂 K0。百度资金·超大单净额。
  const SubChartIndicator.baiduFundSuperNet(this.kn)
      : kind = SubIndicatorKind.baiduFundSuperNet,
        bsClass = null,
        diverAlgo = null;
  /// 仅挂 K0。百度资金·大单净额。
  const SubChartIndicator.baiduFundLargeNet(this.kn)
      : kind = SubIndicatorKind.baiduFundLargeNet,
        bsClass = null,
        diverAlgo = null;
  /// 仅挂 K0。百度资金·中单净额。
  const SubChartIndicator.baiduFundMediumNet(this.kn)
      : kind = SubIndicatorKind.baiduFundMediumNet,
        bsClass = null,
        diverAlgo = null;
  /// 仅挂 K0。百度资金·小单净额。
  const SubChartIndicator.baiduFundLittleNet(this.kn)
      : kind = SubIndicatorKind.baiduFundLittleNet,
        bsClass = null,
        diverAlgo = null;
  /// 仅挂 K0。百度资金·主力净额。
  const SubChartIndicator.baiduFundMainNet(this.kn)
      : kind = SubIndicatorKind.baiduFundMainNet,
        bsClass = null,
        diverAlgo = null;
  /// 仅挂 K0。百度资金·主力排名。
  const SubChartIndicator.baiduFundMainRank(this.kn)
      : kind = SubIndicatorKind.baiduFundMainRank,
        bsClass = null,
        diverAlgo = null;
  /// 仅挂 K0。百度资金·主力占流通市值。
  const SubChartIndicator.baiduFundFloatPct(this.kn)
      : kind = SubIndicatorKind.baiduFundFloatPct,
        bsClass = null,
        diverAlgo = null;
  /// 仅挂 K0。百度资金·一级行业主力净额。
  const SubChartIndicator.baiduIndustryL1MainNet(this.kn)
      : kind = SubIndicatorKind.baiduIndustryL1MainNet,
        bsClass = null,
        diverAlgo = null;
  /// 仅挂 K0。百度资金·二级行业主力净额。
  const SubChartIndicator.baiduIndustryL2MainNet(this.kn)
      : kind = SubIndicatorKind.baiduIndustryL2MainNet,
        bsClass = null,
        diverAlgo = null;
  /// 仅挂 K0。百度资金·二级行业3日净额。
  const SubChartIndicator.baiduIndustryL2Net3d(this.kn)
      : kind = SubIndicatorKind.baiduIndustryL2Net3d,
        bsClass = null,
        diverAlgo = null;
  /// 仅挂 K0。百度资金·二级行业5日净额。
  const SubChartIndicator.baiduIndustryL2Net5d(this.kn)
      : kind = SubIndicatorKind.baiduIndustryL2Net5d,
        bsClass = null,
        diverAlgo = null;
  /// 仅挂 K0。百度资金·二级行业10日净额。
  const SubChartIndicator.baiduIndustryL2Net10d(this.kn)
      : kind = SubIndicatorKind.baiduIndustryL2Net10d,
        bsClass = null,
        diverAlgo = null;
  /// 仅挂 K0。百度资金·二级行业20日净额。
  const SubChartIndicator.baiduIndustryL2Net20d(this.kn)
      : kind = SubIndicatorKind.baiduIndustryL2Net20d,
        bsClass = null,
        diverAlgo = null;
  /// 仅挂 K0。百度情绪·看涨率。
  const SubChartIndicator.baiduVoteUpRate(this.kn)
      : kind = SubIndicatorKind.baiduVoteUpRate,
        bsClass = null,
        diverAlgo = null;
  /// 仅挂 K0。百度情绪·周看涨率。
  const SubChartIndicator.baiduVoteWeekRate(this.kn)
      : kind = SubIndicatorKind.baiduVoteWeekRate,
        bsClass = null,
        diverAlgo = null;
  /// 仅挂 K0。百度情绪·舆情好占比。
  const SubChartIndicator.baiduSentimentGoodPct(this.kn)
      : kind = SubIndicatorKind.baiduSentimentGoodPct,
        bsClass = null,
        diverAlgo = null;
  /// 仅挂 K0。百度情绪·舆情中占比。
  const SubChartIndicator.baiduSentimentNeutralPct(this.kn)
      : kind = SubIndicatorKind.baiduSentimentNeutralPct,
        bsClass = null,
        diverAlgo = null;
  /// 仅挂 K0。百度情绪·舆情差占比。
  const SubChartIndicator.baiduSentimentBadPct(this.kn)
      : kind = SubIndicatorKind.baiduSentimentBadPct,
        bsClass = null,
        diverAlgo = null;
  /// 仅挂 K0。百度情绪·舆情排名。
  const SubChartIndicator.baiduSentimentRank(this.kn)
      : kind = SubIndicatorKind.baiduSentimentRank,
        bsClass = null,
        diverAlgo = null;
  /// 仅挂 K0。百度情绪·新闻数。
  const SubChartIndicator.baiduSentimentNewsCount(this.kn)
      : kind = SubIndicatorKind.baiduSentimentNewsCount,
        bsClass = null,
        diverAlgo = null;
  /// 仅挂 K0。百度股东·股东户数。
  const SubChartIndicator.baiduHolderCount(this.kn)
      : kind = SubIndicatorKind.baiduHolderCount,
        bsClass = null,
        diverAlgo = null;
  /// 仅挂 K0。百度股东·前十大股东占比。
  const SubChartIndicator.baiduTop10HolderPct(this.kn)
      : kind = SubIndicatorKind.baiduTop10HolderPct,
        bsClass = null,
        diverAlgo = null;
  /// 仅挂 K0。百度股东·前十大流通占比。
  const SubChartIndicator.baiduTop10FloatPct(this.kn)
      : kind = SubIndicatorKind.baiduTop10FloatPct,
        bsClass = null,
        diverAlgo = null;
  /// 仅挂 K0。百度股东·流通股本占比。
  const SubChartIndicator.baiduFloatShareRatio(this.kn)
      : kind = SubIndicatorKind.baiduFloatShareRatio,
        bsClass = null,
        diverAlgo = null;
  /// 仅挂 K0。东财千股千评·综合分。
  const SubChartIndicator.eastmoneyEmcScore(this.kn)
      : kind = SubIndicatorKind.eastmoneyEmcScore,
        bsClass = null,
        diverAlgo = null;
  /// 仅挂 K0。东财千股千评·排名。
  const SubChartIndicator.eastmoneyEmcRank(this.kn)
      : kind = SubIndicatorKind.eastmoneyEmcRank,
        bsClass = null,
        diverAlgo = null;
  /// 仅挂 K0。东财千股千评·关注度。
  const SubChartIndicator.eastmoneyEmcFocus(this.kn)
      : kind = SubIndicatorKind.eastmoneyEmcFocus,
        bsClass = null,
        diverAlgo = null;
  /// 仅挂 K0。东财千股千评·机构参与度。
  const SubChartIndicator.eastmoneyEmcOrg(this.kn)
      : kind = SubIndicatorKind.eastmoneyEmcOrg,
        bsClass = null,
        diverAlgo = null;
  /// 仅挂 K0。东财千股千评·主力净流入。
  const SubChartIndicator.eastmoneyEmcPrimeInflow(this.kn)
      : kind = SubIndicatorKind.eastmoneyEmcPrimeInflow,
        bsClass = null,
        diverAlgo = null;
  /// 仅挂 K0。东财估值·PE(TTM)。
  const SubChartIndicator.eastmoneyPeTtm(this.kn)
      : kind = SubIndicatorKind.eastmoneyPeTtm,
        bsClass = null,
        diverAlgo = null;
  /// 仅挂 K0。东财估值·PB。
  const SubChartIndicator.eastmoneyPb(this.kn)
      : kind = SubIndicatorKind.eastmoneyPb,
        bsClass = null,
        diverAlgo = null;
  /// 仅挂 K0。东财估值·PS(TTM)。
  const SubChartIndicator.eastmoneyPsTtm(this.kn)
      : kind = SubIndicatorKind.eastmoneyPsTtm,
        bsClass = null,
        diverAlgo = null;
  /// 仅挂 K0。东财估值·PEG。
  const SubChartIndicator.eastmoneyPeg(this.kn)
      : kind = SubIndicatorKind.eastmoneyPeg,
        bsClass = null,
        diverAlgo = null;
  /// 仅挂 K0。东财估值·总市值。
  const SubChartIndicator.eastmoneyTotalMktCap(this.kn)
      : kind = SubIndicatorKind.eastmoneyTotalMktCap,
        bsClass = null,
        diverAlgo = null;
  /// 仅挂 K0。东财诊断·次日上涨概率。
  const SubChartIndicator.eastmoneyRise1Prob(this.kn)
      : kind = SubIndicatorKind.eastmoneyRise1Prob,
        bsClass = null,
        diverAlgo = null;
  /// 仅挂 K0。东财诊断·5日上涨概率。
  const SubChartIndicator.eastmoneyRise5Prob(this.kn)
      : kind = SubIndicatorKind.eastmoneyRise5Prob,
        bsClass = null,
        diverAlgo = null;
  /// 仅挂 K0。东财诊断·参与意愿。
  const SubChartIndicator.eastmoneyParticipation(this.kn)
      : kind = SubIndicatorKind.eastmoneyParticipation,
        bsClass = null,
        diverAlgo = null;
  /// 仅挂 K0。东财诊断·人气排名。
  const SubChartIndicator.eastmoneyPopularityRank(this.kn)
      : kind = SubIndicatorKind.eastmoneyPopularityRank,
        bsClass = null,
        diverAlgo = null;
  /// 仅挂 K0。东财诊断·关注指数。
  const SubChartIndicator.eastmoneyFocusIndex(this.kn)
      : kind = SubIndicatorKind.eastmoneyFocusIndex,
        bsClass = null,
        diverAlgo = null;
  /// 仅挂 K0。东财财务·EPS。
  const SubChartIndicator.eastmoneyFinEps(this.kn)
      : kind = SubIndicatorKind.eastmoneyFinEps,
        bsClass = null,
        diverAlgo = null;
  /// 仅挂 K0。东财财务·ROE。
  const SubChartIndicator.eastmoneyFinRoe(this.kn)
      : kind = SubIndicatorKind.eastmoneyFinRoe,
        bsClass = null,
        diverAlgo = null;
  /// 仅挂 K0。东财财务·营收同比。
  const SubChartIndicator.eastmoneyFinRevYoy(this.kn)
      : kind = SubIndicatorKind.eastmoneyFinRevYoy,
        bsClass = null,
        diverAlgo = null;
  /// 仅挂 K0。东财财务·净利同比。
  const SubChartIndicator.eastmoneyFinNpYoy(this.kn)
      : kind = SubIndicatorKind.eastmoneyFinNpYoy,
        bsClass = null,
        diverAlgo = null;
  /// 仅挂 K0。东财财务·毛利率。
  const SubChartIndicator.eastmoneyFinGrossMargin(this.kn)
      : kind = SubIndicatorKind.eastmoneyFinGrossMargin,
        bsClass = null,
        diverAlgo = null;
  /// 仅挂 K0。东财财务·资产负债率。
  const SubChartIndicator.eastmoneyFinDebtRatio(this.kn)
      : kind = SubIndicatorKind.eastmoneyFinDebtRatio,
        bsClass = null,
        diverAlgo = null;
  /// 仅挂 K0。东财财务·BPS。
  const SubChartIndicator.eastmoneyFinBps(this.kn)
      : kind = SubIndicatorKind.eastmoneyFinBps,
        bsClass = null,
        diverAlgo = null;
  /// 仅挂 K0。东财质押·质押比例。
  const SubChartIndicator.eastmoneyPledgeRatio(this.kn)
      : kind = SubIndicatorKind.eastmoneyPledgeRatio,
        bsClass = null,
        diverAlgo = null;
  /// 仅挂 K0。东财股东户数·股东户数。
  const SubChartIndicator.eastmoneyHolderNum(this.kn)
      : kind = SubIndicatorKind.eastmoneyHolderNum,
        bsClass = null,
        diverAlgo = null;
  /// 仅挂 K0。东财股东户数·户数变化率。
  const SubChartIndicator.eastmoneyHolderRatio(this.kn)
      : kind = SubIndicatorKind.eastmoneyHolderRatio,
        bsClass = null,
        diverAlgo = null;
  /// 仅挂 K0。东财股东户数·户均持股。
  const SubChartIndicator.eastmoneyAvgHold(this.kn)
      : kind = SubIndicatorKind.eastmoneyAvgHold,
        bsClass = null,
        diverAlgo = null;
  /// 仅挂 K0。东财一致预期·EPS预期。
  const SubChartIndicator.eastmoneyConsensusEps(this.kn)
      : kind = SubIndicatorKind.eastmoneyConsensusEps,
        bsClass = null,
        diverAlgo = null;
  /// 仅挂 K0。东财一致预期·综合评级。
  const SubChartIndicator.eastmoneyConsensusRating(this.kn)
      : kind = SubIndicatorKind.eastmoneyConsensusRating,
        bsClass = null,
        diverAlgo = null;
  /// 仅挂 K0。东财一致预期·机构数。
  const SubChartIndicator.eastmoneyConsensusOrgNum(this.kn)
      : kind = SubIndicatorKind.eastmoneyConsensusOrgNum,
        bsClass = null,
        diverAlgo = null;
  /// 仅挂 K0。TV评级·综合评级。
  const SubChartIndicator.tvRecommend(this.kn)
      : kind = SubIndicatorKind.tvRecommend,
        bsClass = null,
        diverAlgo = null;
  /// 仅挂 K0。TV评级·均线评级。
  const SubChartIndicator.tvMa(this.kn)
      : kind = SubIndicatorKind.tvMa,
        bsClass = null,
        diverAlgo = null;
  /// 仅挂 K0。TV评级·振荡器评级。
  const SubChartIndicator.tvOsc(this.kn)
      : kind = SubIndicatorKind.tvOsc,
        bsClass = null,
        diverAlgo = null;
  /// 仅挂 K0。TV评级·多周期15分钟综合。
  const SubChartIndicator.tvRec15m(this.kn)
      : kind = SubIndicatorKind.tvRec15m,
        bsClass = null,
        diverAlgo = null;
  /// 仅挂 K0。TV评级·多周期1小时综合。
  const SubChartIndicator.tvRec1h(this.kn)
      : kind = SubIndicatorKind.tvRec1h,
        bsClass = null,
        diverAlgo = null;
  /// 仅挂 K0。TV评级·多周期4小时综合。
  const SubChartIndicator.tvRec4h(this.kn)
      : kind = SubIndicatorKind.tvRec4h,
        bsClass = null,
        diverAlgo = null;
  /// 仅挂 K0。TV评级·多周期周线综合。
  const SubChartIndicator.tvRec1w(this.kn)
      : kind = SubIndicatorKind.tvRec1w,
        bsClass = null,
        diverAlgo = null;
  /// 仅挂 K0。TV评级·多周期月线综合。
  const SubChartIndicator.tvRec1m(this.kn)
      : kind = SubIndicatorKind.tvRec1m,
        bsClass = null,
        diverAlgo = null;

  String get label {
    switch (kind) {
      case SubIndicatorKind.volume:
        return 'K$kn成交量';
      case SubIndicatorKind.tickCount:
        return kn == 0 ? 'K0笔数' : 'K$kn区间笔数';
      case SubIndicatorKind.fractalConfirm:
        return 'K$kn分型确认';
      case SubIndicatorKind.fractalJudgment:
        return 'K$kn分型判断';
      // 方案B：kn==display；K0 数据源=k0_confirm/feat
      case SubIndicatorKind.fractalPeakDist:
        return 'K$kn分型极点距';
      case SubIndicatorKind.truncation:
        return 'K$kn截断';
      case SubIndicatorKind.zsConfirm:
        return 'K$kn中枢确认';
      case SubIndicatorKind.zsJudgment:
        return 'K$kn中枢判断';
      case SubIndicatorKind.buy1:
        return 'K$kn一类BS';
      case SubIndicatorKind.buy2:
        return 'K$kn二类BS';
      case SubIndicatorKind.buyN:
        return 'K$kn${bsClassChinese(bsClass ?? 3)}类BS';
      case SubIndicatorKind.adjacentRatio:
        return 'K$kn比例';
      case SubIndicatorKind.lineSlope:
        return 'K$kn连线斜率';
      case SubIndicatorKind.macd:
        return 'K${kn}MACD';
      case SubIndicatorKind.rsi:
        return 'K${kn}RSI';
      case SubIndicatorKind.kdj:
        return 'K${kn}KDJ';
      case SubIndicatorKind.divergence:
        return 'K$kn背驰_${diverAlgo?.labelSuffix ?? "?"}';
      case SubIndicatorKind.chipDist:
        return '筹码密集度';
      case SubIndicatorKind.cyf:
        return '浮筹率';
      case SubIndicatorKind.winner:
        return '获利盘';
      case SubIndicatorKind.trapped:
        return '套牢盘';
      case SubIndicatorKind.cys:
        return '市场盈亏';
      case SubIndicatorKind.cyqk:
        return '博弈K线长';
      case SubIndicatorKind.cyqkBar:
        return '博弈K线';
      case SubIndicatorKind.lockFactor:
        return '锁定因子';
      case SubIndicatorKind.asr:
        return '活动筹码';
      case SubIndicatorKind.ckdp:
        return '相对价位';
      case SubIndicatorKind.ckdw:
        return '成本重心';
      case SubIndicatorKind.cbw:
        return '成本带宽';
      case SubIndicatorKind.rpy:
        return '年相对价位';
      case SubIndicatorKind.myp:
        return '最大年收益';
      case SubIndicatorKind.shiftDown:
        return '下移法';
      case SubIndicatorKind.sideways:
        return '横盘法';
      case SubIndicatorKind.ninetyThree:
        return '90比3';
      case SubIndicatorKind.marginNetBuy:
        return '融资净买入';
      case SubIndicatorKind.marginBalanceRatio:
        return '融资余额占比';
      case SubIndicatorKind.marginShortBalance:
        return '融券余额';
      case SubIndicatorKind.baiduScoreSynthesis:
        return '综合评分';
      case SubIndicatorKind.baiduScoreTechnology:
        return '技术评分';
      case SubIndicatorKind.baiduScoreCapital:
        return '资金评分';
      case SubIndicatorKind.baiduScoreMarket:
        return '市场评分';
      case SubIndicatorKind.baiduScoreFinance:
        return '财务评分';
      case SubIndicatorKind.baiduAnalysisSynthesis:
        return '分析综合评分';
      case SubIndicatorKind.baiduAnalysisPrice:
        return '行情评分';
      case SubIndicatorKind.baiduAnalysisIncome:
        return '收益评分';
      case SubIndicatorKind.baiduAnalysisFinance:
        return '财务分析评分';
      case SubIndicatorKind.baiduAnalysisValuation:
        return '估值评分';
      case SubIndicatorKind.baiduAnalysisRisk:
        return '风险评分';
      case SubIndicatorKind.baiduAnalysisBeatPct:
        return '打败占比';
      case SubIndicatorKind.baiduBeta:
        return 'Beta';
      case SubIndicatorKind.baiduCorr:
        return '相关性';
      case SubIndicatorKind.baiduVol90d:
        return '90日波动率';
      case SubIndicatorKind.baiduVol5y:
        return '5年波动率';
      case SubIndicatorKind.baiduFundSuperNet:
        return '超大单净额';
      case SubIndicatorKind.baiduFundLargeNet:
        return '大单净额';
      case SubIndicatorKind.baiduFundMediumNet:
        return '中单净额';
      case SubIndicatorKind.baiduFundLittleNet:
        return '小单净额';
      case SubIndicatorKind.baiduFundMainNet:
        return '主力净额';
      case SubIndicatorKind.baiduFundMainRank:
        return '主力排名';
      case SubIndicatorKind.baiduFundFloatPct:
        return '主力占流通市值';
      case SubIndicatorKind.baiduIndustryL1MainNet:
        return '一级行业主力净额';
      case SubIndicatorKind.baiduIndustryL2MainNet:
        return '二级行业主力净额';
      case SubIndicatorKind.baiduIndustryL2Net3d:
        return '二级行业3日净额';
      case SubIndicatorKind.baiduIndustryL2Net5d:
        return '二级行业5日净额';
      case SubIndicatorKind.baiduIndustryL2Net10d:
        return '二级行业10日净额';
      case SubIndicatorKind.baiduIndustryL2Net20d:
        return '二级行业20日净额';
      case SubIndicatorKind.baiduVoteUpRate:
        return '看涨率';
      case SubIndicatorKind.baiduVoteWeekRate:
        return '周看涨率';
      case SubIndicatorKind.baiduSentimentGoodPct:
        return '舆情好占比';
      case SubIndicatorKind.baiduSentimentNeutralPct:
        return '舆情中占比';
      case SubIndicatorKind.baiduSentimentBadPct:
        return '舆情差占比';
      case SubIndicatorKind.baiduSentimentRank:
        return '舆情排名';
      case SubIndicatorKind.baiduSentimentNewsCount:
        return '新闻数';
      case SubIndicatorKind.baiduHolderCount:
        return '股东户数';
      case SubIndicatorKind.baiduTop10HolderPct:
        return '前十大股东占比';
      case SubIndicatorKind.baiduTop10FloatPct:
        return '前十大流通占比';
      case SubIndicatorKind.baiduFloatShareRatio:
        return '流通股本占比';
      case SubIndicatorKind.eastmoneyEmcScore:
        return '综合分';
      case SubIndicatorKind.eastmoneyEmcRank:
        return '排名';
      case SubIndicatorKind.eastmoneyEmcFocus:
        return '关注度';
      case SubIndicatorKind.eastmoneyEmcOrg:
        return '机构参与度';
      case SubIndicatorKind.eastmoneyEmcPrimeInflow:
        return '主力净流入';
      case SubIndicatorKind.eastmoneyPeTtm:
        return 'PE(TTM)';
      case SubIndicatorKind.eastmoneyPb:
        return 'PB';
      case SubIndicatorKind.eastmoneyPsTtm:
        return 'PS(TTM)';
      case SubIndicatorKind.eastmoneyPeg:
        return 'PEG';
      case SubIndicatorKind.eastmoneyTotalMktCap:
        return '总市值';
      case SubIndicatorKind.eastmoneyRise1Prob:
        return '次日上涨概率';
      case SubIndicatorKind.eastmoneyRise5Prob:
        return '5日上涨概率';
      case SubIndicatorKind.eastmoneyParticipation:
        return '参与意愿';
      case SubIndicatorKind.eastmoneyPopularityRank:
        return '人气排名';
      case SubIndicatorKind.eastmoneyFocusIndex:
        return '关注指数';
      case SubIndicatorKind.eastmoneyFinEps:
        return 'EPS';
      case SubIndicatorKind.eastmoneyFinRoe:
        return 'ROE';
      case SubIndicatorKind.eastmoneyFinRevYoy:
        return '营收同比';
      case SubIndicatorKind.eastmoneyFinNpYoy:
        return '净利同比';
      case SubIndicatorKind.eastmoneyFinGrossMargin:
        return '毛利率';
      case SubIndicatorKind.eastmoneyFinDebtRatio:
        return '资产负债率';
      case SubIndicatorKind.eastmoneyFinBps:
        return 'BPS';
      case SubIndicatorKind.eastmoneyPledgeRatio:
        return '质押比例';
      case SubIndicatorKind.eastmoneyHolderNum:
        return '股东户数';
      case SubIndicatorKind.eastmoneyHolderRatio:
        return '户数变化率';
      case SubIndicatorKind.eastmoneyAvgHold:
        return '户均持股';
      case SubIndicatorKind.eastmoneyConsensusEps:
        return 'EPS预期';
      case SubIndicatorKind.eastmoneyConsensusRating:
        return '综合评级';
      case SubIndicatorKind.eastmoneyConsensusOrgNum:
        return '机构数';
      case SubIndicatorKind.tvRecommend:
        return 'TV综合评级';
      case SubIndicatorKind.tvMa:
        return 'TV均线评级';
      case SubIndicatorKind.tvOsc:
        return 'TV振荡器评级';
      case SubIndicatorKind.tvRec15m:
        return 'TV15分钟综合';
      case SubIndicatorKind.tvRec1h:
        return 'TV1小时综合';
      case SubIndicatorKind.tvRec4h:
        return 'TV4小时综合';
      case SubIndicatorKind.tvRec1w:
        return 'TV周线综合';
      case SubIndicatorKind.tvRec1m:
        return 'TV月线综合';
    }
  }

  /// 显示层号。方案B：全体 catalog kn 即 displayKn。
  int get displayLevel => kn;

  @override
  bool operator ==(Object other) =>
      other is SubChartIndicator &&
      other.kind == kind &&
      other.kn == kn &&
      other.bsClass == bsClass &&
      other.diverAlgo == diverAlgo;

  @override
  int get hashCode => Object.hash(kind, kn, bsClass, diverAlgo);
}

/// 副图选择面板：KnN类BS 内一类→二类→N类排序。
int subIndicatorPickerOrder(SubChartIndicator e) {
  switch (e.kind) {
    case SubIndicatorKind.buy1:
      return 0;
    case SubIndicatorKind.buy2:
      return 1;
    case SubIndicatorKind.buyN:
      return 2 + (e.bsClass ?? 3);
    default:
      // 百度/东财副图同母类同子分组多项：组内按字段序（枚举序），
      // 不靠面板 label tie-break（lessons_learned 第 41 条残留②）。
      final fieldOrder = e.kind.baiduSubField?.index ??
          e.kind.eastmoneySubField?.index ??
          e.kind.tvSubField?.index;
      if (fieldOrder != null) {
        return e.kind.categoryOrder * 1000 +
            e.kind.subCategoryOrder * 100 +
            fieldOrder;
      }
      return e.kind.categoryOrder * 1000 +
          e.kind.subCategoryOrder * 100 +
          e.kn;
  }
}

/// 方案B：chartMaxKn = structureMax+1；无 levels 有 k0Lines→1；全空→0。
/// 有 structure level==0 时勿再走「m==0 && k0Lines→1」旧逻辑。
///
/// 预锚动态单元（层级早生成）开启时，最新层的 `activeUnit` 已经能作为
/// 下一窗口的 K 蜡烛来源，所以可用窗口 = 最高「有单元」的结构层 + 2。
/// - 无任何 unitBars/activeUnit → 退回经典 structureMax+1（开关关闭零差异）；
/// - 关闭开关时新层没有预锚 active，最高有单元层仍是 structureMax-1，
///   公式自动等于 structureMax+1，不需要额外传开关；
/// - 夹到指标搜索既有上限 16，避免多出预锚层把窗口顶成 17。
int chartMaxKn({
  required List<LevelBundle> levels,
  List<K0Line> k0Lines = const [],
}) {
  if (levels.isEmpty) {
    return k0Lines.isNotEmpty ? 1 : 0;
  }
  var structureMax = 0;
  var highestWithUnit = -1;
  for (final lv in levels) {
    if (lv.level > structureMax) structureMax = lv.level;
    if (lv.unitBars.isNotEmpty || lv.activeUnit != null) {
      if (lv.level > highestWithUnit) highestWithUnit = lv.level;
    }
  }
  final classic = structureMax + 1;
  final byUnits = highestWithUnit >= 0 ? highestWithUnit + 2 : classic;
  final out = byUnits > classic ? byUnits : classic;
  return out > 16 ? 16 : out;
}

List<MainChartIndicator> buildMainIndicatorCatalog(int maxKn) {
  final out = <MainChartIndicator>[];
  // 方案B：连线族 0..maxKn-1；中枢/Math 0..maxKn；趋势线上界 structureMax-1=maxKn-2（至少占位0）
  final lineHi = maxKn < 1 ? 0 : maxKn - 1;
  final lineCount = lineHi < 0 ? 0 : lineHi + 1;
  final knMax = lineCount < 1 ? 1 : lineCount;
  final combineMax = knMax;
  // 按类别分组：K线 → 合并 → 中枢 → 连线 → 延伸 → 筹码
  // （「筹码分布·峰线」走设置总开关；主图指标里的「筹码分布直方图」只挂 K0）
  for (var d = 0; d < knMax; d++) {
    out.add(MainChartIndicator.kn(d));
  }
  for (var d = 0; d < combineMax; d++) {
    out.add(MainChartIndicator.combine(d));
  }
  for (var d = 0; d <= maxKn; d++) {
    out.add(MainChartIndicator.zs(d));
  }
  for (var d = 0; d < maxKn; d++) {
    out.add(MainChartIndicator.line(d));
  }
  // 三极平行 / 顶底对弦 / 对弦平移线（与连线同号：d=0→K0）
  for (var d = 0; d < maxKn; d++) {
    out.add(MainChartIndicator.fxTripleParallel(d));
  }
  for (var d = 0; d < maxKn; d++) {
    out.add(MainChartIndicator.fxQuadPair(d));
  }
  for (var d = 0; d < maxKn; d++) {
    out.add(MainChartIndicator.fxChordTranslated(d));
  }
  for (var d = 0; d < maxKn; d++) {
    out.add(MainChartIndicator.wnmrSegment(d));
  }
  // 趋势线 / 极贴合线：子=displayKn、父=displayKn+1；maxKn<2 仍挂 K0 占位
  final trendMax = maxKn < 2 ? 0 : maxKn - 2;
  for (var d = 0; d <= trendMax; d++) {
    out.add(MainChartIndicator.trendLine(d));
    out.add(MainChartIndicator.fxBottomSnug(d));
    out.add(MainChartIndicator.fxTopSnug(d));
  }
  // 均线 / 通道（与中枢同号：d=0→K0）
  for (var d = 0; d <= maxKn; d++) {
    out.add(MainChartIndicator.meanLine(d));
  }
  for (var d = 0; d <= maxKn; d++) {
    out.add(MainChartIndicator.trendChannel(d));
  }
  for (var d = 0; d <= maxKn; d++) {
    out.add(MainChartIndicator.boll(d));
  }
  // 唐奇安通道（经典口径 high/low；与中枢同号：d=0→K0）
  for (var d = 0; d <= maxKn; d++) {
    out.add(MainChartIndicator.donchian(d));
  }
  // K0 筹码峰价折线（仅 catalog 挂 K0 一项；空间序 / 量级序 / 纯量级 三方案）
  out.add(MainChartIndicator.chipPeakSpatial(0));
  out.add(MainChartIndicator.chipPeakVolume(0));
  out.add(MainChartIndicator.chipPeakPure(0));
  // 成本均线：只挂 K0。四条线 5/13/34/无穷，默认不勾。
  out.add(const MainChartIndicator.costMa(0));
  // 筹码分布直方图：只挂 K0。与峰线同开时右侧分两列并排（峰线内、直方图外）；默认不勾。
  out.add(const MainChartIndicator.chipHistogram(0));
  // 百度母类（短期支撑/短期压力/长期支撑/长期压力/多头止损/空头止损）：
  // 只挂 K0（爬虫数据按代码读；无 CSV 的股票不画）。
  out.add(const MainChartIndicator.baiduShortSupport(0));
  out.add(const MainChartIndicator.baiduShortResistance(0));
  out.add(const MainChartIndicator.baiduLongSupport(0));
  out.add(const MainChartIndicator.baiduLongResistance(0));
  out.add(const MainChartIndicator.baiduStopLossBull(0));
  out.add(const MainChartIndicator.baiduStopLossBear(0));
  // 龙虎榜母类（涨幅偏离/跌幅偏离/振幅/换手率/其他）：只挂 K0
  //（爬虫数据按代码读；无 CSV 的股票不画），默认不勾。
  out.add(const MainChartIndicator.billboardRise(0));
  out.add(const MainChartIndicator.billboardFall(0));
  out.add(const MainChartIndicator.billboardAmplitude(0));
  out.add(const MainChartIndicator.billboardTurnover(0));
  out.add(const MainChartIndicator.billboardOther(0));
  // 百度目标价三项 + 技术事件四类（母类「百度」）：只挂 K0，默认不勾。
  out.add(const MainChartIndicator.baiduTargetAvg(0));
  out.add(const MainChartIndicator.baiduTargetMax(0));
  out.add(const MainChartIndicator.baiduTargetMin(0));
  out.add(const MainChartIndicator.baiduEventClassic(0));
  out.add(const MainChartIndicator.baiduEventCandlestick(0));
  out.add(const MainChartIndicator.baiduEventIndicator(0));
  out.add(const MainChartIndicator.baiduEventOscillator(0));
  // 东财母类价位三项 + 事件七类（母类「东财」）：只挂 K0，默认不勾。
  out.add(const MainChartIndicator.eastmoneyPrimeCost(0));
  out.add(const MainChartIndicator.eastmoneyResearchAim(0));
  out.add(const MainChartIndicator.eastmoneyBlockPrice(0));
  out.add(const MainChartIndicator.eastmoneyEarnForecast(0));
  out.add(const MainChartIndicator.eastmoneyHolderChange(0));
  out.add(const MainChartIndicator.eastmoneyUnlock(0));
  out.add(const MainChartIndicator.eastmoneyDividend(0));
  out.add(const MainChartIndicator.eastmoneyAnnounce(0));
  out.add(const MainChartIndicator.eastmoneyResearch(0));
  out.add(const MainChartIndicator.eastmoneyLimitPool(0));
  // 回归通道（父层连线绑定：只画最新一段并外推到 asOf；归「延伸」组，与中枢同号 d=0→K0）
  for (var d = 0; d <= maxKn; d++) {
    out.add(MainChartIndicator.regressionChannel(d));
  }
  // Demark（与中枢同号；主图标注）
  for (var d = 0; d <= maxKn; d++) {
    out.add(MainChartIndicator.demark(d));
  }
  // 步进节奏（与连线同号 0..maxKn-1；主图价轴挂点）
  for (var d = 0; d < maxKn; d++) {
    out.add(MainChartIndicator.stepRhythm(d));
  }
  return out;
}

/// 副图 catalog；[maxBsClass] 默认至少 9，数据更高时调用方传入扩大。
/// 按类别分组：成交量 → … → 相邻比例 → 连线斜率（节奏已迁主图）。
List<SubChartIndicator> buildSubIndicatorCatalog(
  int maxKn, {
  bool truncationCheck = true,
  int maxBsClass = 9,
}) {
  final out = <SubChartIndicator>[];
  final hi = maxBsClass < 3 ? 3 : maxBsClass;
  final maxD = maxKn;
  // 成交量 (0..maxKn)
  for (var d = 0; d <= maxD; d++) {
    out.add(SubChartIndicator.volume(d));
  }
  // 笔数 (0..maxKn)
  for (var d = 0; d <= maxD; d++) {
    out.add(SubChartIndicator.tickCount(d));
  }
  // 方案B：分型/截断与连线同号 0..maxKn-1
  for (var d = 0; d < maxKn; d++) {
    out.add(SubChartIndicator.fractalConfirm(d));
  }
  for (var d = 0; d < maxKn; d++) {
    out.add(SubChartIndicator.fractalJudgment(d));
  }
  for (var d = 0; d < maxKn; d++) {
    out.add(SubChartIndicator.fractalPeakDist(d));
  }
  if (truncationCheck) {
    for (var d = 0; d < maxKn; d++) {
      out.add(SubChartIndicator.truncation(d));
    }
  }
  // 中枢确认 / 中枢判断 (0..maxKn，与中枢同号)
  for (var d = 0; d <= maxD; d++) {
    out.add(SubChartIndicator.zsConfirm(d));
  }
  for (var d = 0; d <= maxD; d++) {
    out.add(SubChartIndicator.zsJudgment(d));
  }
  // 一类BS (0..maxKn)
  for (var d = 0; d <= maxD; d++) {
    out.add(SubChartIndicator.buy1(d));
  }
  // 二类BS (0..maxKn)
  for (var d = 0; d <= maxD; d++) {
    out.add(SubChartIndicator.buy2(d));
  }
  // N类BS (0..maxKn, cls 3..hi)
  for (var d = 0; d <= maxD; d++) {
    for (var cls = 3; cls <= hi; cls++) {
      out.add(SubChartIndicator.buyN(d, cls));
    }
  }
  // 相邻比例 (0..maxKn-1)；步进节奏已迁主图 MainIndicatorKind.stepRhythm
  for (var d = 0; d < maxKn; d++) {
    out.add(SubChartIndicator.adjacentRatio(d));
  }
  // 连线斜率 (0..maxKn-1)
  for (var d = 0; d < maxKn; d++) {
    out.add(SubChartIndicator.lineSlope(d));
  }
  // MACD / RSI / KDJ (0..maxKn，与中枢同号)
  for (var d = 0; d <= maxD; d++) {
    out.add(SubChartIndicator.macd(d));
  }
  for (var d = 0; d <= maxD; d++) {
    out.add(SubChartIndicator.rsi(d));
  }
  for (var d = 0; d <= maxD; d++) {
    out.add(SubChartIndicator.kdj(d));
  }
  // Demark 已迁主图（MainIndicatorKind.demark）
  // 背驰：按算法分类，层内 0..maxKn（12 算法；默认不勾）
  for (final algo in DivergenceAlgoMeta.all) {
    for (var d = 0; d <= maxD; d++) {
      out.add(SubChartIndicator.divergence(d, algo));
    }
  }
  // 陈浩筹码：只挂 K0，默认不勾。比例和信号不进主图价格坐标。
  out.add(const SubChartIndicator.chipDist(0));
  out.add(const SubChartIndicator.cyf(0));
  out.add(const SubChartIndicator.winner(0));
  out.add(const SubChartIndicator.trapped(0));
  out.add(const SubChartIndicator.cys(0));
  out.add(const SubChartIndicator.cyqk(0));
  out.add(const SubChartIndicator.cyqkBar(0));
  out.add(const SubChartIndicator.lockFactor(0));
  out.add(const SubChartIndicator.asr(0));
  out.add(const SubChartIndicator.ckdp(0));
  out.add(const SubChartIndicator.ckdw(0));
  out.add(const SubChartIndicator.cbw(0));
  out.add(const SubChartIndicator.rpy(0));
  out.add(const SubChartIndicator.myp(0));
  out.add(const SubChartIndicator.shiftDown(0));
  out.add(const SubChartIndicator.sideways(0));
  out.add(const SubChartIndicator.ninetyThree(0));
  // 两融母类（融资净买入/融资余额占比/融券余额）：只挂 K0（爬虫数据按代码读；
  // 无 CSV 的股票不画），默认不勾。
  out.add(const SubChartIndicator.marginNetBuy(0));
  out.add(const SubChartIndicator.marginBalanceRatio(0));
  out.add(const SubChartIndicator.marginShortBalance(0));
  // 百度副图五母类四十项（评分/分析/资金/情绪/股东）：只挂 K0，默认不勾。
  out.add(const SubChartIndicator.baiduScoreSynthesis(0));
  out.add(const SubChartIndicator.baiduScoreTechnology(0));
  out.add(const SubChartIndicator.baiduScoreCapital(0));
  out.add(const SubChartIndicator.baiduScoreMarket(0));
  out.add(const SubChartIndicator.baiduScoreFinance(0));
  out.add(const SubChartIndicator.baiduAnalysisSynthesis(0));
  out.add(const SubChartIndicator.baiduAnalysisPrice(0));
  out.add(const SubChartIndicator.baiduAnalysisIncome(0));
  out.add(const SubChartIndicator.baiduAnalysisFinance(0));
  out.add(const SubChartIndicator.baiduAnalysisValuation(0));
  out.add(const SubChartIndicator.baiduAnalysisRisk(0));
  out.add(const SubChartIndicator.baiduAnalysisBeatPct(0));
  out.add(const SubChartIndicator.baiduBeta(0));
  out.add(const SubChartIndicator.baiduCorr(0));
  out.add(const SubChartIndicator.baiduVol90d(0));
  out.add(const SubChartIndicator.baiduVol5y(0));
  out.add(const SubChartIndicator.baiduFundSuperNet(0));
  out.add(const SubChartIndicator.baiduFundLargeNet(0));
  out.add(const SubChartIndicator.baiduFundMediumNet(0));
  out.add(const SubChartIndicator.baiduFundLittleNet(0));
  out.add(const SubChartIndicator.baiduFundMainNet(0));
  out.add(const SubChartIndicator.baiduFundMainRank(0));
  out.add(const SubChartIndicator.baiduFundFloatPct(0));
  out.add(const SubChartIndicator.baiduIndustryL1MainNet(0));
  out.add(const SubChartIndicator.baiduIndustryL2MainNet(0));
  out.add(const SubChartIndicator.baiduIndustryL2Net3d(0));
  out.add(const SubChartIndicator.baiduIndustryL2Net5d(0));
  out.add(const SubChartIndicator.baiduIndustryL2Net10d(0));
  out.add(const SubChartIndicator.baiduIndustryL2Net20d(0));
  out.add(const SubChartIndicator.baiduVoteUpRate(0));
  out.add(const SubChartIndicator.baiduVoteWeekRate(0));
  out.add(const SubChartIndicator.baiduSentimentGoodPct(0));
  out.add(const SubChartIndicator.baiduSentimentNeutralPct(0));
  out.add(const SubChartIndicator.baiduSentimentBadPct(0));
  out.add(const SubChartIndicator.baiduSentimentRank(0));
  out.add(const SubChartIndicator.baiduSentimentNewsCount(0));
  out.add(const SubChartIndicator.baiduHolderCount(0));
  out.add(const SubChartIndicator.baiduTop10HolderPct(0));
  out.add(const SubChartIndicator.baiduTop10FloatPct(0));
  out.add(const SubChartIndicator.baiduFloatShareRatio(0));
  // 东财副图六子分组二十六项（母类「东财」）：只挂 K0，默认不勾。
  out.add(const SubChartIndicator.eastmoneyEmcScore(0));
  out.add(const SubChartIndicator.eastmoneyEmcRank(0));
  out.add(const SubChartIndicator.eastmoneyEmcFocus(0));
  out.add(const SubChartIndicator.eastmoneyEmcOrg(0));
  out.add(const SubChartIndicator.eastmoneyEmcPrimeInflow(0));
  out.add(const SubChartIndicator.eastmoneyPeTtm(0));
  out.add(const SubChartIndicator.eastmoneyPb(0));
  out.add(const SubChartIndicator.eastmoneyPsTtm(0));
  out.add(const SubChartIndicator.eastmoneyPeg(0));
  out.add(const SubChartIndicator.eastmoneyTotalMktCap(0));
  out.add(const SubChartIndicator.eastmoneyRise1Prob(0));
  out.add(const SubChartIndicator.eastmoneyRise5Prob(0));
  out.add(const SubChartIndicator.eastmoneyParticipation(0));
  out.add(const SubChartIndicator.eastmoneyPopularityRank(0));
  out.add(const SubChartIndicator.eastmoneyFocusIndex(0));
  out.add(const SubChartIndicator.eastmoneyFinEps(0));
  out.add(const SubChartIndicator.eastmoneyFinRoe(0));
  out.add(const SubChartIndicator.eastmoneyFinRevYoy(0));
  out.add(const SubChartIndicator.eastmoneyFinNpYoy(0));
  out.add(const SubChartIndicator.eastmoneyFinGrossMargin(0));
  out.add(const SubChartIndicator.eastmoneyFinDebtRatio(0));
  out.add(const SubChartIndicator.eastmoneyFinBps(0));
  out.add(const SubChartIndicator.eastmoneyPledgeRatio(0));
  out.add(const SubChartIndicator.eastmoneyHolderNum(0));
  out.add(const SubChartIndicator.eastmoneyHolderRatio(0));
  out.add(const SubChartIndicator.eastmoneyAvgHold(0));
  out.add(const SubChartIndicator.eastmoneyConsensusEps(0));
  out.add(const SubChartIndicator.eastmoneyConsensusRating(0));
  out.add(const SubChartIndicator.eastmoneyConsensusOrgNum(0));
  // TV评级副图八项（母类「TV评级」，多周期子分组五项）：只挂 K0，默认不勾。
  out.add(const SubChartIndicator.tvRecommend(0));
  out.add(const SubChartIndicator.tvMa(0));
  out.add(const SubChartIndicator.tvOsc(0));
  out.add(const SubChartIndicator.tvRec15m(0));
  out.add(const SubChartIndicator.tvRec1h(0));
  out.add(const SubChartIndicator.tvRec4h(0));
  out.add(const SubChartIndicator.tvRec1w(0));
  out.add(const SubChartIndicator.tvRec1m(0));
  return out;
}

/// 百度母类六项主图指标（只挂 K0 显示层；跨层价格标记）。
const List<MainChartIndicator> baiduMainIndicators = <MainChartIndicator>[
  MainChartIndicator.baiduShortSupport(0),
  MainChartIndicator.baiduShortResistance(0),
  MainChartIndicator.baiduLongSupport(0),
  MainChartIndicator.baiduLongResistance(0),
  MainChartIndicator.baiduStopLossBull(0),
  MainChartIndicator.baiduStopLossBear(0),
];

/// 龙虎榜母类五项主图指标（只挂 K0 显示层；跨层事件标记）。
const List<MainChartIndicator> billboardMainIndicators = <MainChartIndicator>[
  MainChartIndicator.billboardRise(0),
  MainChartIndicator.billboardFall(0),
  MainChartIndicator.billboardAmplitude(0),
  MainChartIndicator.billboardTurnover(0),
  MainChartIndicator.billboardOther(0),
];

/// 两融母类三项副图指标（只挂 K0 显示层；跨层副图）。
const List<SubChartIndicator> marginSubIndicators = <SubChartIndicator>[
  SubChartIndicator.marginNetBuy(0),
  SubChartIndicator.marginBalanceRatio(0),
  SubChartIndicator.marginShortBalance(0),
];


/// 百度目标价三项主图指标（只挂 K0 显示层；跨层价格标记）。
const List<MainChartIndicator> baiduTargetMainIndicators =
    <MainChartIndicator>[
  MainChartIndicator.baiduTargetAvg(0),
  MainChartIndicator.baiduTargetMax(0),
  MainChartIndicator.baiduTargetMin(0),
];

/// 百度技术事件四类主图指标（只挂 K0 显示层；跨层事件标记）。
const List<MainChartIndicator> baiduEventMainIndicators =
    <MainChartIndicator>[
  MainChartIndicator.baiduEventClassic(0),
  MainChartIndicator.baiduEventCandlestick(0),
  MainChartIndicator.baiduEventIndicator(0),
  MainChartIndicator.baiduEventOscillator(0),
];

/// 百度副图五母类四十项指标（只挂 K0 显示层；跨层副图）。
const List<SubChartIndicator> baiduSubIndicators = <SubChartIndicator>[
  SubChartIndicator.baiduScoreSynthesis(0),
  SubChartIndicator.baiduScoreTechnology(0),
  SubChartIndicator.baiduScoreCapital(0),
  SubChartIndicator.baiduScoreMarket(0),
  SubChartIndicator.baiduScoreFinance(0),
  SubChartIndicator.baiduAnalysisSynthesis(0),
  SubChartIndicator.baiduAnalysisPrice(0),
  SubChartIndicator.baiduAnalysisIncome(0),
  SubChartIndicator.baiduAnalysisFinance(0),
  SubChartIndicator.baiduAnalysisValuation(0),
  SubChartIndicator.baiduAnalysisRisk(0),
  SubChartIndicator.baiduAnalysisBeatPct(0),
  SubChartIndicator.baiduBeta(0),
  SubChartIndicator.baiduCorr(0),
  SubChartIndicator.baiduVol90d(0),
  SubChartIndicator.baiduVol5y(0),
  SubChartIndicator.baiduFundSuperNet(0),
  SubChartIndicator.baiduFundLargeNet(0),
  SubChartIndicator.baiduFundMediumNet(0),
  SubChartIndicator.baiduFundLittleNet(0),
  SubChartIndicator.baiduFundMainNet(0),
  SubChartIndicator.baiduFundMainRank(0),
  SubChartIndicator.baiduFundFloatPct(0),
  SubChartIndicator.baiduIndustryL1MainNet(0),
  SubChartIndicator.baiduIndustryL2MainNet(0),
  SubChartIndicator.baiduIndustryL2Net3d(0),
  SubChartIndicator.baiduIndustryL2Net5d(0),
  SubChartIndicator.baiduIndustryL2Net10d(0),
  SubChartIndicator.baiduIndustryL2Net20d(0),
  SubChartIndicator.baiduVoteUpRate(0),
  SubChartIndicator.baiduVoteWeekRate(0),
  SubChartIndicator.baiduSentimentGoodPct(0),
  SubChartIndicator.baiduSentimentNeutralPct(0),
  SubChartIndicator.baiduSentimentBadPct(0),
  SubChartIndicator.baiduSentimentRank(0),
  SubChartIndicator.baiduSentimentNewsCount(0),
  SubChartIndicator.baiduHolderCount(0),
  SubChartIndicator.baiduTop10HolderPct(0),
  SubChartIndicator.baiduTop10FloatPct(0),
  SubChartIndicator.baiduFloatShareRatio(0),
];


/// 东财主图十项指标（只挂 K0 显示层；跨层价格/事件标记）。
const List<MainChartIndicator> eastmoneyMainIndicators =
    <MainChartIndicator>[
  MainChartIndicator.eastmoneyPrimeCost(0),
  MainChartIndicator.eastmoneyResearchAim(0),
  MainChartIndicator.eastmoneyBlockPrice(0),
  MainChartIndicator.eastmoneyEarnForecast(0),
  MainChartIndicator.eastmoneyHolderChange(0),
  MainChartIndicator.eastmoneyUnlock(0),
  MainChartIndicator.eastmoneyDividend(0),
  MainChartIndicator.eastmoneyAnnounce(0),
  MainChartIndicator.eastmoneyResearch(0),
  MainChartIndicator.eastmoneyLimitPool(0),
];

/// 东财副图二十六项指标（只挂 K0 显示层；跨层副图）。
const List<SubChartIndicator> eastmoneySubIndicators = <SubChartIndicator>[
  SubChartIndicator.eastmoneyEmcScore(0),
  SubChartIndicator.eastmoneyEmcRank(0),
  SubChartIndicator.eastmoneyEmcFocus(0),
  SubChartIndicator.eastmoneyEmcOrg(0),
  SubChartIndicator.eastmoneyEmcPrimeInflow(0),
  SubChartIndicator.eastmoneyPeTtm(0),
  SubChartIndicator.eastmoneyPb(0),
  SubChartIndicator.eastmoneyPsTtm(0),
  SubChartIndicator.eastmoneyPeg(0),
  SubChartIndicator.eastmoneyTotalMktCap(0),
  SubChartIndicator.eastmoneyRise1Prob(0),
  SubChartIndicator.eastmoneyRise5Prob(0),
  SubChartIndicator.eastmoneyParticipation(0),
  SubChartIndicator.eastmoneyPopularityRank(0),
  SubChartIndicator.eastmoneyFocusIndex(0),
  SubChartIndicator.eastmoneyFinEps(0),
  SubChartIndicator.eastmoneyFinRoe(0),
  SubChartIndicator.eastmoneyFinRevYoy(0),
  SubChartIndicator.eastmoneyFinNpYoy(0),
  SubChartIndicator.eastmoneyFinGrossMargin(0),
  SubChartIndicator.eastmoneyFinDebtRatio(0),
  SubChartIndicator.eastmoneyFinBps(0),
  SubChartIndicator.eastmoneyPledgeRatio(0),
  SubChartIndicator.eastmoneyHolderNum(0),
  SubChartIndicator.eastmoneyHolderRatio(0),
  SubChartIndicator.eastmoneyAvgHold(0),
  SubChartIndicator.eastmoneyConsensusEps(0),
  SubChartIndicator.eastmoneyConsensusRating(0),
  SubChartIndicator.eastmoneyConsensusOrgNum(0),
];

/// TV评级副图八项指标（只挂 K0 显示层；跨层副图）。
const List<SubChartIndicator> tvSubIndicators = <SubChartIndicator>[
  SubChartIndicator.tvRecommend(0),
  SubChartIndicator.tvMa(0),
  SubChartIndicator.tvOsc(0),
  SubChartIndicator.tvRec15m(0),
  SubChartIndicator.tvRec1h(0),
  SubChartIndicator.tvRec4h(0),
  SubChartIndicator.tvRec1w(0),
  SubChartIndicator.tvRec1m(0),
];

/// 顶部指标名称条 / 图例排序用的「有效层级」：
/// 分窗某层窗口里百度六项/龙虎榜五项并入本层显示，不再按 K0 层排到本层指标之前。
int mainIndicatorPanelLevel(MainChartIndicator e, {int? windowLevel}) =>
    windowLevel != null &&
          (e.kind.isBaiduLocal || e.kind.isBillboard || e.kind.isEastmoneyLocal)
        ? windowLevel
        : e.displayLevel;

/// 与选择面板从上到下完全一致的排序：层级 → 母类(categoryOrder) → 层内序。
/// 顶部指标名称条（传 windowLevel=本窗层级）与顶栏图例分组共用这一份口径。
int compareMainIndicatorsByPanelOrder(
  MainChartIndicator a,
  MainChartIndicator b, {
  int? windowLevel,
}) {
  final la = mainIndicatorPanelLevel(a, windowLevel: windowLevel);
  final lb = mainIndicatorPanelLevel(b, windowLevel: windowLevel);
  if (la != lb) return la.compareTo(lb);
  final c = a.kind.categoryOrder.compareTo(b.kind.categoryOrder);
  if (c != 0) return c;
  final sc = a.kind.subCategoryOrder.compareTo(b.kind.subCategoryOrder);
  if (sc != 0) return sc;
  return a.kindOrderInLevel.compareTo(b.kindOrderInLevel);
}

/// 主图「K{displayLevel}指标」层全选成员（仅返回 catalog 内存在的项）。
/// 层内序：… → 趋势线 → 均线 → 通道。
List<MainChartIndicator> mainIndicatorsForLevel(
  int displayLevel,
  List<MainChartIndicator> catalog,
) {
  final allow = catalog.toSet();
  // 方案B：连线/分型用 *(displayLevel)，不再 +1
  final candidates = <MainChartIndicator>[
    MainChartIndicator.kn(displayLevel),
    MainChartIndicator.combine(displayLevel),
    MainChartIndicator.zs(displayLevel),
    MainChartIndicator.line(displayLevel),
    MainChartIndicator.fxTripleParallel(displayLevel),
    MainChartIndicator.fxQuadPair(displayLevel),
    MainChartIndicator.fxChordTranslated(displayLevel),
    MainChartIndicator.trendLine(displayLevel),
    MainChartIndicator.fxBottomSnug(displayLevel),
    MainChartIndicator.fxTopSnug(displayLevel),
    MainChartIndicator.meanLine(displayLevel),
    MainChartIndicator.trendChannel(displayLevel),
    MainChartIndicator.boll(displayLevel),
    MainChartIndicator.donchian(displayLevel),
    MainChartIndicator.regressionChannel(displayLevel),
    MainChartIndicator.demark(displayLevel),
    // 必须进主图「Kn指标」层全选（与连线同显示层）
    MainChartIndicator.stepRhythm(displayLevel),
    if (displayLevel == 0) ...[
      MainChartIndicator.chipPeakSpatial(0),
      MainChartIndicator.chipPeakVolume(0),
      MainChartIndicator.chipPeakPure(0),
      const MainChartIndicator.costMa(0),
      const MainChartIndicator.chipHistogram(0),
      ...baiduMainIndicators,
      ...baiduTargetMainIndicators,
      ...baiduEventMainIndicators,
      ...billboardMainIndicators,
      ...eastmoneyMainIndicators,
    ],
  ];
  return candidates.where(allow.contains).toList();
}

/// 副图「K{displayLevel}指标」层全选成员。
/// 含比例/斜率/MACD/RSI/KDJ/背驰算法（catalog 有才入选；节奏/Demark 已迁主图）。
List<SubChartIndicator> subIndicatorsForLevel(
  int displayLevel,
  List<SubChartIndicator> catalog, {
  int maxBsClass = 9,
}) {
  final allow = catalog.toSet();
  // 方案B：分型类 kn==displayLevel
  final candidates = <SubChartIndicator>[
    SubChartIndicator.volume(displayLevel),
    SubChartIndicator.tickCount(displayLevel),
    SubChartIndicator.fractalConfirm(displayLevel),
    SubChartIndicator.fractalJudgment(displayLevel),
    SubChartIndicator.fractalPeakDist(displayLevel),
    SubChartIndicator.truncation(displayLevel),
    SubChartIndicator.zsConfirm(displayLevel),
    SubChartIndicator.zsJudgment(displayLevel),
    SubChartIndicator.buy1(displayLevel),
    SubChartIndicator.buy2(displayLevel),
    // 必须进「Kn指标」层全选（与连线同显示层；节奏已迁主图）
    SubChartIndicator.adjacentRatio(displayLevel),
    SubChartIndicator.lineSlope(displayLevel),
    SubChartIndicator.macd(displayLevel),
    SubChartIndicator.rsi(displayLevel),
    SubChartIndicator.kdj(displayLevel),
  ];
  final hi = maxBsClass < 3 ? 3 : maxBsClass;
  for (var cls = 3; cls <= hi; cls++) {
    candidates.add(SubChartIndicator.buyN(displayLevel, cls));
  }
  // 背驰 12 算法：进「Kn指标」层全选（默认启动仍不勾，见 defaultSubIndicatorsK0）
  for (final algo in DivergenceAlgoMeta.all) {
    candidates.add(SubChartIndicator.divergence(displayLevel, algo));
  }
  if (displayLevel == 0) {
    candidates.add(const SubChartIndicator.chipDist(0));
    candidates.add(const SubChartIndicator.cyf(0));
    candidates.add(const SubChartIndicator.winner(0));
    candidates.add(const SubChartIndicator.trapped(0));
    candidates.add(const SubChartIndicator.cys(0));
    candidates.add(const SubChartIndicator.cyqk(0));
    candidates.add(const SubChartIndicator.cyqkBar(0));
    candidates.add(const SubChartIndicator.lockFactor(0));
    candidates.add(const SubChartIndicator.asr(0));
    candidates.add(const SubChartIndicator.ckdp(0));
    candidates.add(const SubChartIndicator.ckdw(0));
    candidates.add(const SubChartIndicator.cbw(0));
    candidates.add(const SubChartIndicator.rpy(0));
    candidates.add(const SubChartIndicator.myp(0));
    candidates.add(const SubChartIndicator.shiftDown(0));
    candidates.add(const SubChartIndicator.sideways(0));
    candidates.add(const SubChartIndicator.ninetyThree(0));
    candidates.addAll(marginSubIndicators);
    candidates.addAll(baiduSubIndicators);
    candidates.addAll(eastmoneySubIndicators);
    candidates.addAll(tvSubIndicators);
  }
  return candidates.where(allow.contains).toList();
}

/// 主图可选的显示层列表（有成员才出「Kn指标」）。
List<int> mainDisplayLevels(List<MainChartIndicator> catalog) {
  final levels = <int>{};
  for (final e in catalog) {
    levels.add(e.displayLevel);
  }
  final sorted = levels.toList()..sort();
  return sorted;
}

/// 副图可选的显示层列表。
List<int> subDisplayLevels(List<SubChartIndicator> catalog) {
  final levels = <int>{};
  for (final e in catalog) {
    levels.add(e.displayLevel);
  }
  final sorted = levels.toList()..sort();
  return sorted;
}

Set<T> pruneIndicators<T>(Set<T> selected, List<T> catalog) {
  final allow = catalog.toSet();
  return selected.where(allow.contains).toSet();
}

/// 启动默认：主图核心指标（Kn/合并/中枢/连线）。
Set<MainChartIndicator> defaultMainIndicatorsK0() {
  return mainIndicatorsForLevel(0, buildMainIndicatorCatalog(1))
      .where(isDefaultDrawnMain)
      .toSet();
}

/// 启动默认：副图核心指标（分型/截断/中枢类）；背驰 12 项默认不勾。
Set<SubChartIndicator> defaultSubIndicatorsK0({bool truncationCheck = true}) {
  return subIndicatorsForLevel(
    0,
    buildSubIndicatorCatalog(1, truncationCheck: truncationCheck),
  )
      .where((e) => e.kind != SubIndicatorKind.divergence && isDefaultDrawnSub(e))
      .toSet();
}

/// 层级分窗默认主图勾选：每个可见窗显示本层 Kn + 本层合并 + 本层连线。
///
/// 中枢/均线等其余主图指标一律不默认启用；
/// 副图同理默认一项不勾（分窗不再自动补量柱）。
Set<MainChartIndicator> defaultLevelWindowMainIndicators(
  Iterable<int> levels,
) {
  return <MainChartIndicator>{
    for (final lv in levels) ...[
      MainChartIndicator.kn(lv),
      MainChartIndicator.combine(lv),
      MainChartIndicator.line(lv),
    ],
  };
}

/// 分窗单窗实际绘制的主图指标（纯函数，供单测）。
///
/// 只画本层已勾选项，并兜底保留本层 K 线本身（本层 Kn 被静音时不兜底，即可点掉）；
/// 不再自动补合并/中枢/连线。
Set<MainChartIndicator> drawnMainIndicatorsForLevel({
  required int level,
  required Set<MainChartIndicator> selected,
  required Set<MainChartIndicator> muted,
  required List<MainChartIndicator> catalog,
}) {
  final base = selected
      .where((e) => e.displayLevel == level)
      .toSet()
      .difference(muted);
  final allowed = catalog.toSet();
  final out = base.where(allowed.contains).toSet();
  // 百度母类六项是价格线、与层级无关：勾选后每个主图窗口都画（K0/K1 同显）。
  for (final b in baiduMainIndicators) {
    if (selected.contains(b) && !muted.contains(b)) out.add(b);
  }
  // 龙虎榜母类五项是事件标记、与层级无关：同百度（分窗 selected 已由
  // 调用方换成本窗本地开启集，见 kline_chart _effectiveSelectedMains）。
  for (final b in billboardMainIndicators) {
    if (selected.contains(b) && !muted.contains(b)) out.add(b);
  }
  // 百度目标价三项 + 技术事件四类同百度价位：跨层标记，各窗按本地集画。
  for (final b in [...baiduTargetMainIndicators, ...baiduEventMainIndicators]) {
    if (selected.contains(b) && !muted.contains(b)) out.add(b);
  }
  // 东财价位三项 + 事件七类同百度：跨层标记，各窗按本地集画。
  for (final b in eastmoneyMainIndicators) {
    if (selected.contains(b) && !muted.contains(b)) out.add(b);
  }
  final own = MainChartIndicator.kn(level);
  // 兜底只防「没勾选导致整窗没有 K 线」；用户在本窗点掉（静音）本层 Kn 时必须尊重，
  // 与单图 `showK0`（未含 kn(0) 就不画）同口径（2026-12-07 用户明确 · 全层同构）。
  if (allowed.contains(own) && !muted.contains(own)) out.add(own);
  return out;
}

/// 分窗单窗实际绘制的副图指标：只画本层已勾选项，没勾就留空。
///
/// 分窗不再默认补一根该层量柱（副图带高度仍由 `forceSubPane` 保证一致）。
/// 两融三项与百度副图四十项是跨层副图（只挂 K0）：分窗改取本窗本地
/// 开启集 [localMarginOn]/[localBaiduOn]（默认全关、各窗独立，与百度
/// 母类同一模型），不看全局勾选集里的该两类项。
Set<SubChartIndicator> drawnSubIndicatorsForLevel({
  required int level,
  required Set<SubChartIndicator> selected,
  required Set<SubChartIndicator> muted,
  Set<SubChartIndicator> localMarginOn = const {},
  Set<SubChartIndicator> localBaiduOn = const {},
  Set<SubChartIndicator> localEastmoneyOn = const {},
  Set<SubChartIndicator> localTvOn = const {},
}) {
  return <SubChartIndicator>{
    ...selected.where((e) =>
        e.displayLevel == level &&
        !e.kind.isMargin &&
        !e.kind.isBaiduSub &&
        !e.kind.isEastmoneySub &&
        !e.kind.isTvSub),
    ...localMarginOn.where((e) => e.kind.isMargin),
    ...localBaiduOn.where((e) => e.kind.isBaiduSub),
    ...localEastmoneyOn.where((e) => e.kind.isEastmoneySub),
    ...localTvOn.where((e) => e.kind.isTvSub),
  }.difference(muted);
}

/// 层全选后默认「实际绘制」的主图（用于文档/测试口径）。
/// Android 收纳列表：白字=已选=绘制，不再维护独立 muted 集。
bool isDefaultDrawnMain(MainChartIndicator e) {
  switch (e.kind) {
    case MainIndicatorKind.kn:
    case MainIndicatorKind.combine:
    case MainIndicatorKind.zs:
    case MainIndicatorKind.line:
      return true;
    case MainIndicatorKind.baiduShortSupport:
    case MainIndicatorKind.baiduShortResistance:
    case MainIndicatorKind.baiduLongSupport:
    case MainIndicatorKind.baiduLongResistance:
    case MainIndicatorKind.baiduStopLossBull:
    case MainIndicatorKind.baiduStopLossBear:
      // 百度母类六项默认关闭（2026-12-17 用户明确）：需在指标面板手动勾选。
      return false;
    case MainIndicatorKind.billboardRise:
    case MainIndicatorKind.billboardFall:
    case MainIndicatorKind.billboardAmplitude:
    case MainIndicatorKind.billboardTurnover:
    case MainIndicatorKind.billboardOther:
      // 龙虎榜母类五项默认关闭（与百度母类同口径）：需在指标面板手动勾选。
      return false;
    case MainIndicatorKind.baiduTargetAvg:
    case MainIndicatorKind.baiduTargetMax:
    case MainIndicatorKind.baiduTargetMin:
    case MainIndicatorKind.baiduEventClassic:
    case MainIndicatorKind.baiduEventCandlestick:
    case MainIndicatorKind.baiduEventIndicator:
    case MainIndicatorKind.baiduEventOscillator:
      // 百度目标价三项 + 技术事件四类默认关闭（与百度价位同口径）。
      return false;
    case MainIndicatorKind.eastmoneyPrimeCost:
    case MainIndicatorKind.eastmoneyResearchAim:
    case MainIndicatorKind.eastmoneyBlockPrice:
    case MainIndicatorKind.eastmoneyEarnForecast:
    case MainIndicatorKind.eastmoneyHolderChange:
    case MainIndicatorKind.eastmoneyUnlock:
    case MainIndicatorKind.eastmoneyDividend:
    case MainIndicatorKind.eastmoneyAnnounce:
    case MainIndicatorKind.eastmoneyResearch:
    case MainIndicatorKind.eastmoneyLimitPool:
      // 东财价位三项 + 事件七类默认关闭（与百度母类同口径）。
      return false;
    case MainIndicatorKind.fxTripleParallel:
    case MainIndicatorKind.fxQuadPair:
    case MainIndicatorKind.fxChordTranslated:
    case MainIndicatorKind.wnmrSegment:
    case MainIndicatorKind.trendLine:
    case MainIndicatorKind.fxBottomSnug:
    case MainIndicatorKind.fxTopSnug:
    case MainIndicatorKind.meanLine:
    case MainIndicatorKind.trendChannel:
    case MainIndicatorKind.boll:
    case MainIndicatorKind.donchian:
    case MainIndicatorKind.regressionChannel:
    case MainIndicatorKind.demark:
    case MainIndicatorKind.stepRhythm:
    case MainIndicatorKind.chipPeakSpatial:
    case MainIndicatorKind.chipPeakVolume:
    case MainIndicatorKind.chipPeakPure:
    case MainIndicatorKind.costMa:
    case MainIndicatorKind.chipHistogram:
      return false;
  }
}

/// 层全选关联后默认「实际绘制」的副图（用于文档/测试口径）。
bool isDefaultDrawnSub(SubChartIndicator e) {
  switch (e.kind) {
    case SubIndicatorKind.fractalConfirm:
    case SubIndicatorKind.fractalJudgment:
    case SubIndicatorKind.truncation:
    case SubIndicatorKind.zsConfirm:
    case SubIndicatorKind.zsJudgment:
      return true;
    case SubIndicatorKind.volume:
    case SubIndicatorKind.tickCount:
    case SubIndicatorKind.fractalPeakDist:
    case SubIndicatorKind.buy1:
    case SubIndicatorKind.buy2:
    case SubIndicatorKind.buyN:
    case SubIndicatorKind.adjacentRatio:
    case SubIndicatorKind.lineSlope:
    case SubIndicatorKind.macd:
    case SubIndicatorKind.rsi:
    case SubIndicatorKind.kdj:
    case SubIndicatorKind.divergence:
    case SubIndicatorKind.chipDist:
    case SubIndicatorKind.winner:
    case SubIndicatorKind.trapped:
    case SubIndicatorKind.cys:
    case SubIndicatorKind.cyqk:
    case SubIndicatorKind.cyqkBar:
    case SubIndicatorKind.lockFactor:
    case SubIndicatorKind.asr:
    case SubIndicatorKind.ckdp:
    case SubIndicatorKind.ckdw:
    case SubIndicatorKind.cbw:
    case SubIndicatorKind.rpy:
    case SubIndicatorKind.myp:
    case SubIndicatorKind.shiftDown:
    case SubIndicatorKind.sideways:
    case SubIndicatorKind.ninetyThree:
    case SubIndicatorKind.cyf:
    case SubIndicatorKind.marginNetBuy:
    case SubIndicatorKind.marginBalanceRatio:
    case SubIndicatorKind.marginShortBalance:
    case SubIndicatorKind.baiduScoreSynthesis:
    case SubIndicatorKind.baiduScoreTechnology:
    case SubIndicatorKind.baiduScoreCapital:
    case SubIndicatorKind.baiduScoreMarket:
    case SubIndicatorKind.baiduScoreFinance:
    case SubIndicatorKind.baiduAnalysisSynthesis:
    case SubIndicatorKind.baiduAnalysisPrice:
    case SubIndicatorKind.baiduAnalysisIncome:
    case SubIndicatorKind.baiduAnalysisFinance:
    case SubIndicatorKind.baiduAnalysisValuation:
    case SubIndicatorKind.baiduAnalysisRisk:
    case SubIndicatorKind.baiduAnalysisBeatPct:
    case SubIndicatorKind.baiduBeta:
    case SubIndicatorKind.baiduCorr:
    case SubIndicatorKind.baiduVol90d:
    case SubIndicatorKind.baiduVol5y:
    case SubIndicatorKind.baiduFundSuperNet:
    case SubIndicatorKind.baiduFundLargeNet:
    case SubIndicatorKind.baiduFundMediumNet:
    case SubIndicatorKind.baiduFundLittleNet:
    case SubIndicatorKind.baiduFundMainNet:
    case SubIndicatorKind.baiduFundMainRank:
    case SubIndicatorKind.baiduFundFloatPct:
    case SubIndicatorKind.baiduIndustryL1MainNet:
    case SubIndicatorKind.baiduIndustryL2MainNet:
    case SubIndicatorKind.baiduIndustryL2Net3d:
    case SubIndicatorKind.baiduIndustryL2Net5d:
    case SubIndicatorKind.baiduIndustryL2Net10d:
    case SubIndicatorKind.baiduIndustryL2Net20d:
    case SubIndicatorKind.baiduVoteUpRate:
    case SubIndicatorKind.baiduVoteWeekRate:
    case SubIndicatorKind.baiduSentimentGoodPct:
    case SubIndicatorKind.baiduSentimentNeutralPct:
    case SubIndicatorKind.baiduSentimentBadPct:
    case SubIndicatorKind.baiduSentimentRank:
    case SubIndicatorKind.baiduSentimentNewsCount:
    case SubIndicatorKind.baiduHolderCount:
    case SubIndicatorKind.baiduTop10HolderPct:
    case SubIndicatorKind.baiduTop10FloatPct:
    case SubIndicatorKind.eastmoneyEmcScore:
    case SubIndicatorKind.eastmoneyEmcRank:
    case SubIndicatorKind.eastmoneyEmcFocus:
    case SubIndicatorKind.eastmoneyEmcOrg:
    case SubIndicatorKind.eastmoneyEmcPrimeInflow:
    case SubIndicatorKind.eastmoneyPeTtm:
    case SubIndicatorKind.eastmoneyPb:
    case SubIndicatorKind.eastmoneyPsTtm:
    case SubIndicatorKind.eastmoneyPeg:
    case SubIndicatorKind.eastmoneyTotalMktCap:
    case SubIndicatorKind.eastmoneyRise1Prob:
    case SubIndicatorKind.eastmoneyRise5Prob:
    case SubIndicatorKind.eastmoneyParticipation:
    case SubIndicatorKind.eastmoneyPopularityRank:
    case SubIndicatorKind.eastmoneyFocusIndex:
    case SubIndicatorKind.eastmoneyFinEps:
    case SubIndicatorKind.eastmoneyFinRoe:
    case SubIndicatorKind.eastmoneyFinRevYoy:
    case SubIndicatorKind.eastmoneyFinNpYoy:
    case SubIndicatorKind.eastmoneyFinGrossMargin:
    case SubIndicatorKind.eastmoneyFinDebtRatio:
    case SubIndicatorKind.eastmoneyFinBps:
    case SubIndicatorKind.eastmoneyPledgeRatio:
    case SubIndicatorKind.eastmoneyHolderNum:
    case SubIndicatorKind.eastmoneyHolderRatio:
    case SubIndicatorKind.eastmoneyAvgHold:
    case SubIndicatorKind.eastmoneyConsensusEps:
    case SubIndicatorKind.eastmoneyConsensusRating:
    case SubIndicatorKind.eastmoneyConsensusOrgNum:
      case SubIndicatorKind.tvRecommend:
      case SubIndicatorKind.tvMa:
      case SubIndicatorKind.tvOsc:
      case SubIndicatorKind.tvRec15m:
      case SubIndicatorKind.tvRec1h:
      case SubIndicatorKind.tvRec4h:
      case SubIndicatorKind.tvRec1w:
      case SubIndicatorKind.tvRec1m:
    case SubIndicatorKind.baiduFloatShareRatio:
      // 两融三项 + 百度副图四十项 + 东财副图二十九项 + TV评级八项默认关闭（同口径）。
      return false;
  }
}

/// 学习观察：勾选 MACD 类背驰（area/peak/full_area/diff）时自动并入同号 Kn MACD。
Set<SubChartIndicator> ensureMacdForDivergenceArea(
  Set<SubChartIndicator> selected,
) {
  final next = Set<SubChartIndicator>.from(selected);
  for (final e in selected) {
    if (e.kind == SubIndicatorKind.divergence &&
        isMacdDivergenceAlgo(e.diverAlgo)) {
      next.add(SubChartIndicator.macd(e.kn));
    }
  }
  return next;
}

/// 某层是否勾选了 MACD 类背驰（用于强制绘制同号 MACD）。
bool hasMacdDivergenceForKn(Set<SubChartIndicator> selected, int kn) {
  return selected.any((e) =>
      e.kind == SubIndicatorKind.divergence &&
      isMacdDivergenceAlgo(e.diverAlgo) &&
      e.kn == kn);
}

/// 某层用于 MACD 高亮的背驰算法（多选时优先级 area→peak→full_area→diff）。
DivergenceAlgo? macdDivergenceAlgoForKn(
  Set<SubChartIndicator> selected,
  int kn,
) {
  const order = [
    DivergenceAlgo.area,
    DivergenceAlgo.peak,
    DivergenceAlgo.fullArea,
    DivergenceAlgo.diff,
  ];
  for (final a in order) {
    if (selected.any((e) =>
        e.kind == SubIndicatorKind.divergence &&
        e.diverAlgo == a &&
        e.kn == kn)) {
      return a;
    }
  }
  return null;
}

/// 兼容旧名。
bool hasDivergenceAreaForKn(Set<SubChartIndicator> selected, int kn) =>
    hasMacdDivergenceForKn(selected, kn);
