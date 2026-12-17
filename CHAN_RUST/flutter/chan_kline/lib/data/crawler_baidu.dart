import 'dart:io';
import 'dart:math' as math;
import 'dart:ui' show Color, Offset, Path, Rect;

/// 百度全部指标（爬虫指标 · 主图目标价/技术事件 + 副图五母类）：
/// 百度价位六项已在 crawler_levels.dart，本文件接其余全部百度表：
/// - 主图（母类「百度」）：目标价均/高/低价格标记 + 技术事件四类
///   （经典形态/蜡烛形态/指标事件/摆动事件）事件标记；
/// - 副图母类「百度评分」：scores 五维 + analysis2 六评分 + 打败占比；
/// - 副图母类「百度分析」：Beta/相关性/90日波动率/5年波动率；
/// - 副图母类「百度资金」：fund_flow 五净额（柱）+ 主力排名/占流通
///   市值 + 行业一/二级主力与二级 3/5/10/20 日净额（柱）；
/// - 副图母类「百度情绪」：看涨率/周看涨率 + 舆情好中差/排名/新闻数；
/// - 副图母类「百度股东」：股东户数/前十大股东占比/前十大流通占比/
///   流通股本占比。
/// 每字段独立开关、默认全关，只挂 K0 显示层，单图全局集、分窗每窗
/// 本地开启集互不影响（与百度价位/两融/龙虎榜同一模型）。
///
/// 数据文件：`<dataRoot>/crawler/<code>/baidu_series.csv`（长表
/// effective_date,crawl_date,field,value,extra）与 `baidu_events.csv`
/// （effective_date,event_date,category,direction,name,close_price），
/// 由 CHAN_RUST/scripts/export_crawler_baidu.py 从 pachong 库导出。
///
/// 防未来（硬规则）：快照 effective_date = crawl_date + 1 自然日，
/// 技术事件 effective_date = event_time + 1 自然日，均导出时写死。
/// APP 对齐时每行/每事件只落在「日期 >= effective_date 的第一根 K」
/// 槽位，步进/十字未到该根不显示、不参与读数；绝不回画到爬取日/
/// 事件当日及以前。与百度价位同一口径：不用交易日历推生效日。
///
/// 绘制语义：快照是孤立点——有数据才画、无数据断线，不连假曲线
/// （副图线只连相邻两根都有值的点，孤立单点画小圆点；柱只画有值
/// 的槽）。副图多字段同窗各自量纲：柱按自身极值对称定轴、线按自身
/// 全程极值归一（与两融同一方案），数值看 chip/面板/十字。
/// 读数语义：每字段取当前根及之前最近一行已生效快照。
enum BaiduValueFormat {
  score,
  pct0,
  pct1,
  pct2,
  wanSigned,
  yiSigned,
  rank,
  count,
  dec2,
  dec0,
  holderWan,
  price,
}

/// 百度系列字段（副图 40 项 + 主图目标价 3 项）唯一出处：
/// key 与 CSV field 列一致，label/group 供指标面板与图例，
/// format 决定读数文本，isBar 决定副图柱/线。
enum BaiduField {
  // 百度评分：scores 五维（0-100）
  scoreSynthesis('score_synthesis', '综合评分', '百度评分', BaiduValueFormat.score),
  scoreTechnology('score_technology', '技术评分', '百度评分', BaiduValueFormat.score),
  scoreCapital('score_capital', '资金评分', '百度评分', BaiduValueFormat.score),
  scoreMarket('score_market', '市场评分', '百度评分', BaiduValueFormat.score),
  scoreFinance('score_finance', '财务评分', '百度评分', BaiduValueFormat.score),
  // 百度评分：analysis2 六评分 + 打败占比
  analysisSynthesis(
    'analysis_synthesis',
    '分析综合评分',
    '百度评分',
    BaiduValueFormat.score,
  ),
  analysisPrice('analysis_price', '行情评分', '百度评分', BaiduValueFormat.score),
  analysisIncome('analysis_income', '收益评分', '百度评分', BaiduValueFormat.score),
  analysisFinance('analysis_finance', '财务分析评分', '百度评分', BaiduValueFormat.score),
  analysisValuation(
    'analysis_valuation',
    '估值评分',
    '百度评分',
    BaiduValueFormat.score,
  ),
  analysisRisk('analysis_risk', '风险评分', '百度评分', BaiduValueFormat.score),
  analysisBeatPct('analysis_beat_pct', '打败占比', '百度评分', BaiduValueFormat.pct0),
  // 百度分析
  beta('beta', 'Beta', '百度分析', BaiduValueFormat.dec2),
  corr('corr', '相关性', '百度分析', BaiduValueFormat.dec0),
  vol90d('vol_90d', '90日波动率', '百度分析', BaiduValueFormat.dec2),
  vol5y('vol_5y', '5年波动率', '百度分析', BaiduValueFormat.dec2),
  // 百度资金：fund_flow 五净额（万元，柱）
  fundSuperNet(
    'fund_super_net',
    '超大单净额',
    '百度资金',
    BaiduValueFormat.wanSigned,
    true,
  ),
  fundLargeNet(
    'fund_large_net',
    '大单净额',
    '百度资金',
    BaiduValueFormat.wanSigned,
    true,
  ),
  fundMediumNet(
    'fund_medium_net',
    '中单净额',
    '百度资金',
    BaiduValueFormat.wanSigned,
    true,
  ),
  fundLittleNet(
    'fund_little_net',
    '小单净额',
    '百度资金',
    BaiduValueFormat.wanSigned,
    true,
  ),
  fundMainNet(
    'fund_main_net',
    '主力净额',
    '百度资金',
    BaiduValueFormat.wanSigned,
    true,
  ),
  // 百度资金：fund_extra 两项
  fundMainRank('fund_main_rank', '主力排名', '百度资金', BaiduValueFormat.rank),
  fundFloatPct('fund_float_pct', '主力占流通市值', '百度资金', BaiduValueFormat.pct2),
  // 百度资金：industry_fund（亿元，柱）
  industryL1MainNet(
    'industry_l1_main_net',
    '一级行业主力净额',
    '百度资金',
    BaiduValueFormat.yiSigned,
    true,
  ),
  industryL2MainNet(
    'industry_l2_main_net',
    '二级行业主力净额',
    '百度资金',
    BaiduValueFormat.yiSigned,
    true,
  ),
  industryL2Net3d(
    'industry_l2_net_3d',
    '二级行业3日净额',
    '百度资金',
    BaiduValueFormat.yiSigned,
    true,
  ),
  industryL2Net5d(
    'industry_l2_net_5d',
    '二级行业5日净额',
    '百度资金',
    BaiduValueFormat.yiSigned,
    true,
  ),
  industryL2Net10d(
    'industry_l2_net_10d',
    '二级行业10日净额',
    '百度资金',
    BaiduValueFormat.yiSigned,
    true,
  ),
  industryL2Net20d(
    'industry_l2_net_20d',
    '二级行业20日净额',
    '百度资金',
    BaiduValueFormat.yiSigned,
    true,
  ),
  // 百度情绪
  voteUpRate('vote_up_rate', '看涨率', '百度情绪', BaiduValueFormat.pct0),
  voteWeekRate('vote_week_rate', '周看涨率', '百度情绪', BaiduValueFormat.pct0),
  sentimentGoodPct(
    'sentiment_good_pct',
    '舆情好占比',
    '百度情绪',
    BaiduValueFormat.pct0,
  ),
  sentimentNeutralPct(
    'sentiment_neutral_pct',
    '舆情中占比',
    '百度情绪',
    BaiduValueFormat.pct0,
  ),
  sentimentBadPct('sentiment_bad_pct', '舆情差占比', '百度情绪', BaiduValueFormat.pct0),
  sentimentRank('sentiment_rank', '舆情排名', '百度情绪', BaiduValueFormat.count),
  sentimentNewsCount(
    'sentiment_news_count',
    '新闻数',
    '百度情绪',
    BaiduValueFormat.count,
  ),
  // 百度股东
  holderCount('holder_count', '股东户数', '百度股东', BaiduValueFormat.holderWan),
  top10HolderPct('top10_holder_pct', '前十大股东占比', '百度股东', BaiduValueFormat.pct2),
  top10FloatPct('top10_float_pct', '前十大流通占比', '百度股东', BaiduValueFormat.pct2),
  floatShareRatio('float_share_ratio', '流通股本占比', '百度股东', BaiduValueFormat.pct1),
  // 主图目标价（母类「百度」，extra=机构数）
  targetAvg('target_avg', '目标价均值', '百度', BaiduValueFormat.price),
  targetMax('target_max', '目标价最高', '百度', BaiduValueFormat.price),
  targetMin('target_min', '目标价最低', '百度', BaiduValueFormat.price);

  const BaiduField(
    this.key,
    this.label,
    this.group,
    this.format, [
    this.isBar = false,
  ]);
  final String key;
  final String label;
  final String group;
  final BaiduValueFormat format;
  final bool isBar;

  bool get isTarget =>
      this == BaiduField.targetAvg ||
      this == BaiduField.targetMax ||
      this == BaiduField.targetMin;

  static BaiduField? fromKey(String key) {
    for (final f in BaiduField.values) {
      if (f.key == key) return f;
    }
    return null;
  }

  /// 副图字段（非目标价）按母类分组，组序固定。
  static const List<String> subGroups = [
    '百度评分',
    '百度分析',
    '百度资金',
    '百度情绪',
    '百度股东',
  ];
}

/// 技术事件类别（tech_events.event_category，导出写死，APP 不猜）。
enum BaiduEventCategory {
  classic('classic', '经典形态'),
  candlestick('candlestick', '蜡烛形态'),
  indicator('indicator', '指标事件'),
  oscillator('oscillator', '摆动事件');

  const BaiduEventCategory(this.key, this.label);
  final String key;
  final String label;

  static BaiduEventCategory? fromKey(String key) {
    for (final c in BaiduEventCategory.values) {
      if (c.key == key) return c;
    }
    return null;
  }
}

/// 技术事件方向：L 看涨 / S 看跌 / U 其他（opportunity_type）。
enum BaiduEventDirection {
  long('L', '看涨'),
  short('S', '看跌'),
  unknown('U', '其他');

  const BaiduEventDirection(this.key, this.label);
  final String key;
  final String label;

  static BaiduEventDirection fromKey(String key) {
    for (final d in BaiduEventDirection.values) {
      if (d.key == key) return d;
    }
    return BaiduEventDirection.unknown;
  }
}

class BaiduSeriesRow {
  final DateTime effectiveDate;
  final DateTime crawlDate;
  final BaiduField field;
  final double value;

  /// 附带信息：目标价=机构数、主力排名=总数、流通股本占比=原文。
  final String extra;

  const BaiduSeriesRow({
    required this.effectiveDate,
    required this.crawlDate,
    required this.field,
    required this.value,
    this.extra = '',
  });
}

class BaiduEventRow {
  final DateTime effectiveDate;
  final DateTime eventDate;
  final BaiduEventCategory category;
  final BaiduEventDirection direction;
  final String name;
  final double? closePrice;

  const BaiduEventRow({
    required this.effectiveDate,
    required this.eventDate,
    required this.category,
    required this.direction,
    this.name = '',
    this.closePrice,
  });
}

/// 百度样式唯一出处：主图/副图绘制与顶栏图例共用。
abstract final class BaiduStyle {
  /// 副图字段色：按字段序取色板（同组相邻字段色相拉开）。
  static const List<Color> _palette = [
    Color(0xFF2563EB),
    Color(0xFFDC2626),
    Color(0xFF16A34A),
    Color(0xFFF59E0B),
    Color(0xFF9333EA),
    Color(0xFF0891B2),
    Color(0xFFDB2777),
    Color(0xFF65A30D),
    Color(0xFFEA580C),
    Color(0xFF4F46E5),
    Color(0xFF0D9488),
    Color(0xFFB45309),
  ];

  static Color colorOf(BaiduField f) => _palette[f.index % _palette.length];

  /// 柱正/负色（与 MACD 柱/量柱同口径红涨绿跌）。
  static const Color barUp = Color(0xCCDC2626);
  static const Color barDown = Color(0xCC16A34A);

  /// 目标价标记色：均值金、最高橙红、最低青。
  static Color targetColorOf(BaiduField f) => switch (f) {
    BaiduField.targetAvg => const Color(0xFFF59E0B),
    BaiduField.targetMax => const Color(0xFFEA580C),
    _ => const Color(0xFF0891B2),
  };

  /// 技术事件颜色分方向：看涨红、看跌绿、其他灰。
  static const Color eventLongColor = Color(0xFFDC2626);
  static const Color eventShortColor = Color(0xFF16A34A);
  static const Color eventUnknownColor = Color(0xFF9E9E9E);

  static Color eventColorOf(BaiduEventDirection d) => switch (d) {
    BaiduEventDirection.long => eventLongColor,
    BaiduEventDirection.short => eventShortColor,
    BaiduEventDirection.unknown => eventUnknownColor,
  };

  /// 看涨/其他标记在蜡烛下方（贴最低价），看跌在上方（贴最高价）。
  static bool eventBelowCandle(BaiduEventDirection d) =>
      d != BaiduEventDirection.short;

  static const double markerRadius = 5.0;
}

/// CSV 一行切字段：处理引号字段（事件名含 ASCII 逗号时导出脚本
/// 用 csv.writer 加引号）、引号内双写引号转义。无引号行等价 split(',')。
List<String> splitBaiduCsvLine(String line) {
  final out = <String>[];
  final buf = StringBuffer();
  var inQuotes = false;
  for (var i = 0; i < line.length; i++) {
    final ch = line[i];
    if (inQuotes) {
      if (ch == '"') {
        if (i + 1 < line.length && line[i + 1] == '"') {
          buf.write('"');
          i++;
        } else {
          inQuotes = false;
        }
      } else {
        buf.write(ch);
      }
    } else if (ch == '"' && buf.isEmpty) {
      inQuotes = true;
    } else if (ch == ',') {
      out.add(buf.toString());
      buf.clear();
    } else {
      buf.write(ch);
    }
  }
  out.add(buf.toString());
  return out;
}

List<BaiduSeriesRow> parseBaiduSeriesCsv(String text) {
  final out = <BaiduSeriesRow>[];
  var header = true;
  for (final raw in text.split('\n')) {
    final line = raw.trim();
    if (line.isEmpty) continue;
    if (header) {
      header = false;
      continue;
    }
    final c = splitBaiduCsvLine(line);
    if (c.length < 4) continue;
    final eff = DateTime.tryParse(c[0].trim());
    final crawl = DateTime.tryParse(c[1].trim());
    final field = BaiduField.fromKey(c[2].trim());
    final value = double.tryParse(c[3].trim());
    if (eff == null || crawl == null || field == null) continue;
    if (value == null || !value.isFinite) continue;
    out.add(
      BaiduSeriesRow(
        effectiveDate: eff,
        crawlDate: crawl,
        field: field,
        value: value,
        extra: c.length > 4 ? c[4].trim() : '',
      ),
    );
  }
  final indexed = [for (var i = 0; i < out.length; i++) (i, out[i])];
  indexed.sort((a, b) {
    final c = a.$2.effectiveDate.compareTo(b.$2.effectiveDate);
    return c != 0 ? c : a.$1.compareTo(b.$1);
  });
  return [for (final e in indexed) e.$2];
}

List<BaiduEventRow> parseBaiduEventsCsv(String text) {
  final out = <BaiduEventRow>[];
  var header = true;
  for (final raw in text.split('\n')) {
    final line = raw.trim();
    if (line.isEmpty) continue;
    if (header) {
      header = false;
      continue;
    }
    final c = splitBaiduCsvLine(line);
    if (c.length < 5) continue;
    final eff = DateTime.tryParse(c[0].trim());
    final event = DateTime.tryParse(c[1].trim());
    final category = BaiduEventCategory.fromKey(c[2].trim());
    if (eff == null || event == null || category == null) continue;
    final close = c.length > 5 ? double.tryParse(c[5].trim()) : null;
    out.add(
      BaiduEventRow(
        effectiveDate: eff,
        eventDate: event,
        category: category,
        direction: BaiduEventDirection.fromKey(c[3].trim()),
        name: c[4].trim(),
        closePrice: (close == null || !close.isFinite) ? null : close,
      ),
    );
  }
  final indexed = [for (var i = 0; i < out.length; i++) (i, out[i])];
  indexed.sort((a, b) {
    final c = a.$2.effectiveDate.compareTo(b.$2.effectiveDate);
    return c != 0 ? c : a.$1.compareTo(b.$1);
  });
  return [for (final e in indexed) e.$2];
}

/// 二分找第一根日期 >= [d] 的 K 下标；没有返回 -1。
int _firstBarOnOrAfter(List<DateTime> barDates, DateTime d) {
  var lo = 0;
  var hi = barDates.length;
  while (lo < hi) {
    final mid = (lo + hi) >> 1;
    if (barDates[mid].isBefore(d)) {
      lo = mid + 1;
    } else {
      hi = mid;
    }
  }
  return lo < barDates.length ? lo : -1;
}

int _lastVisible(List<DateTime> barDates, int stepBarIdx) => stepBarIdx < 0
    ? barDates.length - 1
    : (stepBarIdx > barDates.length - 1 ? barDates.length - 1 : stepBarIdx);

/// 某字段逐 K 序列（与 bars 同长）：快照只占对齐到的那一根 K，
/// 同槽多行只保留最后一行，其余为 null（绘制断线/不画柱）。
/// [stepBarIdx] 之后一律 null（防未来）。
List<double?> baiduSeriesAtBars({
  required List<BaiduSeriesRow> rows,
  required List<DateTime> barDates,
  required int stepBarIdx,
  required BaiduField field,
}) {
  final out = List<double?>.filled(barDates.length, null);
  if (rows.isEmpty || barDates.isEmpty) return out;
  final last = _lastVisible(barDates, stepBarIdx);
  for (final r in rows) {
    if (r.field != field) continue;
    final i = _firstBarOnOrAfter(barDates, r.effectiveDate);
    if (i < 0 || i > last) continue;
    out[i] = r.value; // 同槽后行覆盖先行
  }
  return out;
}

/// 某字段当前读数行：对齐根 <= [stepBarIdx] 的最近一行已生效快照。
/// 生效日前/步进未到返回 null（不拿未来值冒充）。
BaiduSeriesRow? baiduLatestRowAtBar(
  List<BaiduSeriesRow> rows,
  List<DateTime> barDates,
  int stepBarIdx,
  BaiduField field,
) {
  if (stepBarIdx < 0 || barDates.isEmpty) return null;
  final last = _lastVisible(barDates, stepBarIdx);
  BaiduSeriesRow? cur;
  var curBar = -1;
  for (final r in rows) {
    if (r.field != field) continue;
    final i = _firstBarOnOrAfter(barDates, r.effectiveDate);
    if (i < 0 || i > last) continue;
    if (i >= curBar) {
      curBar = i;
      cur = r;
    }
  }
  return cur;
}

/// 读数文本（面板项右侧 / chip 名称后 / 十字信息同源）。
String baiduValueText(BaiduSeriesRow row) {
  final v = row.value;
  String signed(double x, int digits, String unit) =>
      '${x > 0 ? '+' : ''}${x.toStringAsFixed(digits)}$unit';
  return switch (row.field.format) {
    BaiduValueFormat.score => v.toStringAsFixed(0),
    BaiduValueFormat.pct0 => '${v.toStringAsFixed(0)}%',
    BaiduValueFormat.pct1 => '${v.toStringAsFixed(1)}%',
    BaiduValueFormat.pct2 => '${v.toStringAsFixed(2)}%',
    BaiduValueFormat.wanSigned => signed(v, 0, '万'),
    BaiduValueFormat.yiSigned => signed(v, 2, '亿'),
    BaiduValueFormat.rank =>
      row.extra.isEmpty
          ? v.toStringAsFixed(0)
          : '${v.toStringAsFixed(0)}/${row.extra}',
    BaiduValueFormat.count => v.toStringAsFixed(0),
    BaiduValueFormat.dec2 => v.toStringAsFixed(2),
    BaiduValueFormat.dec0 => v.toStringAsFixed(0),
    BaiduValueFormat.holderWan => '${v.toStringAsFixed(2)}万',
    BaiduValueFormat.price =>
      row.extra.isEmpty || row.extra == '0'
          ? v.toStringAsFixed(2)
          : '${v.toStringAsFixed(2)}(${row.extra}家)',
  };
}

/// 全部字段当前读数文本：无已生效快照的字段不入表。
Map<BaiduField, String> baiduValueTextsAtBar(
  List<BaiduSeriesRow> rows,
  List<DateTime> barDates,
  int stepBarIdx,
) {
  if (rows.isEmpty || barDates.isEmpty || stepBarIdx < 0) return const {};
  final out = <BaiduField, String>{};
  for (final f in BaiduField.values) {
    final r = baiduLatestRowAtBar(rows, barDates, stepBarIdx, f);
    if (r != null) out[f] = baiduValueText(r);
  }
  return out;
}

/// 一个目标价标记：对齐根 + 字段 + 价格（快照孤立点，不连假线）。
class BaiduTargetMark {
  final int barIdx;
  final BaiduField field;
  final double price;
  const BaiduTargetMark(this.barIdx, this.field, this.price);
}

/// 已开启目标价字段的标记表：每行快照只占对齐到的那一根 K，
/// 同字段同槽只保留最后一行；生效日在区间首根之前的快照不堆到
/// 首根（读数仍可取它作最近已生效）。
List<BaiduTargetMark> baiduTargetMarks({
  required List<BaiduSeriesRow> rows,
  required List<DateTime> barDates,
  required int stepBarIdx,
  required Set<BaiduField> fields,
}) {
  if (rows.isEmpty || barDates.isEmpty || fields.isEmpty) return const [];
  final last = _lastVisible(barDates, stepBarIdx);
  final bySlot = <(int, BaiduField), BaiduTargetMark>{};
  for (final r in rows) {
    if (!fields.contains(r.field) || r.value <= 0) continue;
    final i = _firstBarOnOrAfter(barDates, r.effectiveDate);
    if (i < 0 || i > last) continue;
    if (i == 0 && r.effectiveDate.isBefore(barDates.first)) continue;
    bySlot[(i, r.field)] = BaiduTargetMark(i, r.field, r.value);
  }
  final out = bySlot.values.toList()
    ..sort((a, b) {
      final c = a.barIdx.compareTo(b.barIdx);
      return c != 0 ? c : a.field.index.compareTo(b.field.index);
    });
  return out;
}

/// 目标价标记布局：同根多档标记槽内水平分列错位，互不遮挡
/// （仿百度价位 baiduMarkerLayout）。
class BaiduTargetLayout {
  final BaiduTargetMark mark;
  final double centerFraction;
  final double radius;
  const BaiduTargetLayout(this.mark, this.centerFraction, this.radius);
}

List<BaiduTargetLayout> baiduTargetLayout(
  List<BaiduTargetMark> marks,
  double slotW,
) {
  // 同根多档（均/高/低）槽内水平分列：三档价位钳到绘图区边缘时
  // 纵向同高，分列才互不遮挡；价位在图内时横向错开不影响读数。
  final groups = <int, List<BaiduTargetMark>>{};
  for (final m in marks) {
    groups.putIfAbsent(m.barIdx, () => []).add(m);
  }
  final out = <BaiduTargetLayout>[];
  for (final g in groups.values) {
    final n = g.length;
    final cap = (slotW / n) * 0.42;
    var r = BaiduStyle.markerRadius + 1;
    if (cap < r) r = cap < 2.6 ? 2.6 : cap;
    for (var i = 0; i < n; i++) {
      out.add(BaiduTargetLayout(g[i], (i + 0.5) / n, r));
    }
  }
  return out;
}

/// 目标价标记图形：空心五角星，圆心贴价位（主图与图例共用）。
Path baiduTargetMarkerPath(double cx, double cy, double r) {
  final path = Path();
  for (var i = 0; i < 10; i++) {
    final radius = i.isEven ? r : r * 0.45;
    final angle = -math.pi / 2 + i * math.pi / 5;
    final x = cx + radius * math.cos(angle);
    final y = cy + radius * math.sin(angle);
    if (i == 0) {
      path.moveTo(x, y);
    } else {
      path.lineTo(x, y);
    }
  }
  return path..close();
}

/// 技术事件对齐表：键 = K 下标，同根多事件全部保留（不覆盖）；
/// [categories] 非空时只保留已开启类别；生效日在区间首根之前的
/// 事件不堆到首根（读数仍可取最近已生效）。
Map<int, List<BaiduEventRow>> baiduEventsByBar({
  required List<BaiduEventRow> rows,
  required List<DateTime> barDates,
  required int stepBarIdx,
  Set<BaiduEventCategory>? categories,
}) {
  if (rows.isEmpty || barDates.isEmpty) return const {};
  final last = _lastVisible(barDates, stepBarIdx);
  final out = <int, List<BaiduEventRow>>{};
  for (final r in rows) {
    if (categories != null && !categories.contains(r.category)) continue;
    final i = _firstBarOnOrAfter(barDates, r.effectiveDate);
    if (i < 0 || i > last) continue;
    if (i == 0 && r.effectiveDate.isBefore(barDates.first)) continue;
    out.putIfAbsent(i, () => []).add(r);
  }
  return out;
}

/// 最近已生效技术事件（[category] 非空时只看该类，面板/chip 读数用）。
BaiduEventRow? baiduLatestEventAtBar(
  List<BaiduEventRow> rows,
  List<DateTime> barDates,
  int stepBarIdx, {
  BaiduEventCategory? category,
}) {
  if (stepBarIdx < 0 || barDates.isEmpty) return null;
  final last = _lastVisible(barDates, stepBarIdx);
  BaiduEventRow? cur;
  var curBar = -1;
  for (final r in rows) {
    if (category != null && r.category != category) continue;
    final i = _firstBarOnOrAfter(barDates, r.effectiveDate);
    if (i < 0 || i > last) continue;
    if (i >= curBar) {
      curBar = i;
      cur = r;
    }
  }
  return cur;
}

/// 技术事件读数文本：方向+事件名（如「看跌 顶部三角形」）。
String baiduEventValueText(BaiduEventRow e) =>
    e.name.isEmpty ? e.direction.label : '${e.direction.label} ${e.name}';

/// 每类技术事件当前读数文本：该类尚无已生效事件不入表。
Map<BaiduEventCategory, String> baiduEventValueTextsAtBar(
  List<BaiduEventRow> rows,
  List<DateTime> barDates,
  int stepBarIdx,
) {
  final out = <BaiduEventCategory, String>{};
  for (final c in BaiduEventCategory.values) {
    final e = baiduLatestEventAtBar(rows, barDates, stepBarIdx, category: c);
    if (e != null) out[c] = baiduEventValueText(e);
  }
  return out;
}

/// 一个技术事件标记的布局（仿龙虎榜 billboardMarkerLayout）：
/// 同侧先横向分列，槽宽不够纵向叠层，互不遮挡。
class BaiduEventLayout {
  final int barIdx;
  final BaiduEventRow row;
  final double centerFraction;
  final int layer;
  final double radius;
  final bool below;
  const BaiduEventLayout({
    required this.barIdx,
    required this.row,
    required this.centerFraction,
    required this.layer,
    required this.radius,
    required this.below,
  });

  double get layerOffset => layer * (radius * 1.9 + 2);
}

List<BaiduEventLayout> baiduEventLayout(
  Map<int, List<BaiduEventRow>> eventsByBar,
  double slotW,
) {
  final out = <BaiduEventLayout>[];
  final barIdxs = eventsByBar.keys.toList()..sort();
  for (final barIdx in barIdxs) {
    final events = eventsByBar[barIdx]!;
    for (final below in const [true, false]) {
      final group = [
        for (final e in events)
          if (BaiduStyle.eventBelowCandle(e.direction) == below) e,
      ];
      if (group.isEmpty) continue;
      final n = group.length;
      var cols = (slotW / 11).floor();
      if (cols < 1) cols = 1;
      if (cols > n) cols = n;
      final cap = (slotW / cols) * 0.42;
      var r = BaiduStyle.markerRadius;
      if (cap < r) r = cap < 2.6 ? 2.6 : cap;
      for (var i = 0; i < n; i++) {
        out.add(
          BaiduEventLayout(
            barIdx: barIdx,
            row: group[i],
            centerFraction: (i % cols + 0.5) / cols,
            layer: i ~/ cols,
            radius: r,
            below: below,
          ),
        );
      }
    }
  }
  return out;
}

/// 技术事件标记图形（主图与图例共用）：形状分类型、朝向固定——
/// 经典形态三角尖端朝上、蜡烛形态蜡烛体（矩形+影线）、指标事件
/// 菱形、摆动事件圆点。[anchorY] 为贴价位锚点（已含叠层偏移），
/// 图形整体落在蜡烛外侧，靠蜡烛一侧的顶点/边贴住 [anchorY]。
Path baiduEventMarkerPath(
  BaiduEventCategory category,
  double cx,
  double anchorY,
  double r, {
  required bool below,
}) {
  final h = r * 1.6;
  switch (category) {
    case BaiduEventCategory.classic:
      final tipY = below ? anchorY : anchorY - h;
      final baseY = below ? anchorY + h : anchorY;
      return Path()
        ..moveTo(cx, tipY)
        ..lineTo(cx - r * 0.9, baseY)
        ..lineTo(cx + r * 0.9, baseY)
        ..close();
    case BaiduEventCategory.candlestick:
      final top = below ? anchorY : anchorY - h;
      final bodyTop = top + h * 0.22;
      final bodyH = h * 0.56;
      return Path()
        ..moveTo(cx, top)
        ..lineTo(cx, top + h)
        ..addRect(Rect.fromLTWH(cx - r * 0.62, bodyTop, r * 1.24, bodyH));
    case BaiduEventCategory.indicator:
      final cy = below ? anchorY + r : anchorY - r;
      return Path()
        ..moveTo(cx, cy - r)
        ..lineTo(cx + r, cy)
        ..lineTo(cx, cy + r)
        ..lineTo(cx - r, cy)
        ..close();
    case BaiduEventCategory.oscillator:
      final cr = r * 0.8;
      final cy = below ? anchorY + cr : anchorY - cr;
      return Path()
        ..addOval(Rect.fromCircle(center: Offset(cx, cy), radius: cr));
  }
}

/// 百度爬虫数据包：系列长表 + 技术事件表。
typedef BaiduCrawlerData = ({
  List<BaiduSeriesRow> series,
  List<BaiduEventRow> events,
});

/// 同步读 CSV 并按路径+修改时间缓存（绘制热路径不反复读盘）。
abstract final class CrawlerBaiduStore {
  static String? _key;
  static BaiduCrawlerData _data = (series: const [], events: const []);

  static BaiduCrawlerData load(String dataRoot, String code) {
    if (dataRoot.isEmpty || code.isEmpty) {
      return (series: const [], events: const []);
    }
    final sep = Platform.pathSeparator;
    final dir = '$dataRoot${sep}crawler$sep$code';
    final seriesFile = File('$dir${sep}baidu_series.csv');
    final eventsFile = File('$dir${sep}baidu_events.csv');
    int mtime(File f) =>
        f.existsSync() ? f.lastModifiedSync().millisecondsSinceEpoch : -1;
    final key = '$dir|${mtime(seriesFile)}|${mtime(eventsFile)}';
    if (_key == key) return _data;
    List<BaiduSeriesRow> series = const [];
    List<BaiduEventRow> events = const [];
    try {
      if (seriesFile.existsSync()) {
        series = parseBaiduSeriesCsv(seriesFile.readAsStringSync());
      }
    } catch (_) {
      series = const [];
    }
    try {
      if (eventsFile.existsSync()) {
        events = parseBaiduEventsCsv(eventsFile.readAsStringSync());
      }
    } catch (_) {
      events = const [];
    }
    _key = key;
    _data = (series: series, events: events);
    return _data;
  }
}
