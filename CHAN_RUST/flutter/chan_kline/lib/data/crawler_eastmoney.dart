import 'dart:io';
import 'dart:math' as math;
import 'dart:ui' show Color, Offset, Path, Rect;

/// 东财全部指标（爬虫指标 · 主图价位/事件 + 副图六子分组）：
/// - 主图（母类「东财」）：价位子分组 主力成本/研报目标价/大宗成交价
///   价格标记 + 事件子分组 业绩预告/增减持/解禁/分红除权/公告/研报/
///   涨跌停池 事件标记；
/// - 副图（母类「东财」）：千股千评 5 / 估值 5 / 诊断 5 / 财务 7 /
///   股东户数 3 / 质押 1 / 一致预期 3，共 29 项；
/// - 概念标签与诊断文本纯文本，只进十字读数（最近已生效），不画图。
/// 每项独立开关、默认全关，只挂 K0 显示层，单图全局集、分窗每窗
/// 本地开启集互不影响（与百度/两融/龙虎榜同一模型，见
/// lessons_learned.md 第 41 条）。
///
/// 数据文件：`<dataRoot>/crawler/<code>/eastmoney_series.csv`（长表
/// effective_date,source_date,field,value,extra）与
/// `eastmoney_events.csv`（effective_date,event_date,category,direction,
/// name,price,extra），由 CHAN_RUST/scripts/export_crawler_eastmoney.py
/// 从 pachong 库导出。
///
/// 防未来（硬规则）：effective_date 导出时按各表公布/抓取日 +1 写死
/// （解禁 free_date 当日、未来行作预告标记；分红实施 ex_date 当日）。
/// APP 对齐时每行/每事件只落在「日期 >= effective_date 的第一根 K」
/// 槽位（effective 在区间首根之前对齐首根，图与读数一致），步进/十字
/// 未到该根不显示、不参与读数；绝不回画到公布/抓取当日及以前。
///
/// 绘制语义：快照是孤立点——有数据才画、无数据断线，不连假曲线
/// （副图一字段一块面板独立 y 轴；线只连相邻两根都有值的点，孤立
/// 单点画小圆点；柱只画有值的槽）。读数语义：每字段取当前根及之前
/// 最近一行已生效快照。
enum EastmoneyValueFormat {
  score,
  dec1,
  dec2,
  dec4,
  pct1,
  pct2,
  wanSigned,
  yi,
  rank,
  count,
  price,
  epsYear,
}

/// 东财系列字段（副图 29 项 + 主图主力成本 1 项）唯一出处：
/// key 与 CSV field 列一致，label/group 供指标面板与图例（group 为
/// 母类「东财」下的二级子分组名，不带源前缀），format 决定读数文本，
/// isBar 决定副图柱/线，shortLabel 供十字分组行。
enum EastmoneyField {
  // 主图价位（extra=20日/60日主力成本）
  primeCost('prime_cost', '主力成本', '价位', EastmoneyValueFormat.price),
  // 千股千评
  emcScore('emc_score', '综合分', '千股千评', EastmoneyValueFormat.score),
  emcRank('emc_rank', '排名', '千股千评', EastmoneyValueFormat.rank),
  emcFocus('emc_focus', '关注度', '千股千评', EastmoneyValueFormat.dec1),
  emcOrg('emc_org', '机构参与度', '千股千评', EastmoneyValueFormat.pct1),
  emcPrimeInflow(
    'emc_prime_inflow',
    '主力净流入',
    '千股千评',
    EastmoneyValueFormat.wanSigned,
    true,
  ),
  // 估值
  peTtm('pe_ttm', 'PE(TTM)', '估值', EastmoneyValueFormat.dec2),
  pb('pb', 'PB', '估值', EastmoneyValueFormat.dec2),
  psTtm('ps_ttm', 'PS(TTM)', '估值', EastmoneyValueFormat.dec2),
  peg('peg', 'PEG', '估值', EastmoneyValueFormat.dec2),
  totalMktCap('total_mkt_cap', '总市值', '估值', EastmoneyValueFormat.yi),
  // 诊断
  rise1Prob('rise1_prob', '次日上涨概率', '诊断', EastmoneyValueFormat.pct1),
  rise5Prob('rise5_prob', '5日上涨概率', '诊断', EastmoneyValueFormat.pct1),
  participation('participation', '参与意愿', '诊断', EastmoneyValueFormat.dec1),
  popularityRank(
    'popularity_rank',
    '人气排名',
    '诊断',
    EastmoneyValueFormat.rank,
  ),
  focusIndex('focus_index', '关注指数', '诊断', EastmoneyValueFormat.dec1),
  // 财务
  finEps('fin_eps', 'EPS', '财务', EastmoneyValueFormat.dec4),
  finRoe('fin_roe', 'ROE', '财务', EastmoneyValueFormat.pct2),
  finRevYoy('fin_rev_yoy', '营收同比', '财务', EastmoneyValueFormat.pct1),
  finNpYoy('fin_np_yoy', '净利同比', '财务', EastmoneyValueFormat.pct1),
  finGrossMargin(
    'fin_gross_margin',
    '毛利率',
    '财务',
    EastmoneyValueFormat.pct1,
  ),
  finDebtRatio(
    'fin_debt_ratio',
    '资产负债率',
    '财务',
    EastmoneyValueFormat.pct1,
  ),
  finBps('fin_bps', 'BPS', '财务', EastmoneyValueFormat.dec2),
  // 质押
  pledgeRatio('pledge_ratio', '质押比例', '质押', EastmoneyValueFormat.pct2),
  // 一致预期（EPS extra=预测年份）
  consensusEps(
    'consensus_eps',
    'EPS预期',
    '一致预期',
    EastmoneyValueFormat.epsYear,
  ),
  consensusRating(
    'consensus_rating',
    '综合评级',
    '一致预期',
    EastmoneyValueFormat.dec2,
  ),
  consensusOrgNum(
    'consensus_org_num',
    '机构数',
    '一致预期',
    EastmoneyValueFormat.count,
  ),
  // 股东户数（extra=报告期 end_date；effective=公告日+1，见导出脚本）
  // 追加在枚举末尾：不改变既有字段黄金角配色序号。
  holderNum('holder_num', '股东户数', '股东户数', EastmoneyValueFormat.count),
  holderRatio(
    'holder_ratio',
    '户数变化率',
    '股东户数',
    EastmoneyValueFormat.pct2,
  ),
  avgHold('avg_hold', '户均持股', '股东户数', EastmoneyValueFormat.count);

  const EastmoneyField(
    this.key,
    this.label,
    this.group,
    this.format, [
    this.isBar = false,
  ]);
  final String key;
  final String label;
  final String group;
  final EastmoneyValueFormat format;
  final bool isBar;

  bool get isPrice => this == EastmoneyField.primeCost;

  /// 十字分组汇总的短名（避免一行拼太长把十字框撑宽）。
  String get shortLabel => switch (this) {
        EastmoneyField.primeCost => '主力成本',
        EastmoneyField.emcScore => '综合',
        EastmoneyField.emcRank => '排名',
        EastmoneyField.emcFocus => '关注',
        EastmoneyField.emcOrg => '机构',
        EastmoneyField.emcPrimeInflow => '净流入',
        EastmoneyField.peTtm => 'PE',
        EastmoneyField.pb => 'PB',
        EastmoneyField.psTtm => 'PS',
        EastmoneyField.peg => 'PEG',
        EastmoneyField.totalMktCap => '市值',
        EastmoneyField.rise1Prob => '次日',
        EastmoneyField.rise5Prob => '5日',
        EastmoneyField.participation => '参与',
        EastmoneyField.popularityRank => '人气',
        EastmoneyField.focusIndex => '关注指数',
        EastmoneyField.finEps => 'EPS',
        EastmoneyField.finRoe => 'ROE',
        EastmoneyField.finRevYoy => '营收',
        EastmoneyField.finNpYoy => '净利',
        EastmoneyField.finGrossMargin => '毛利',
        EastmoneyField.finDebtRatio => '负债',
        EastmoneyField.finBps => 'BPS',
        EastmoneyField.pledgeRatio => '质押',
        EastmoneyField.consensusEps => 'EPS',
        EastmoneyField.consensusRating => '评级',
        EastmoneyField.consensusOrgNum => '机构',
        EastmoneyField.holderNum => '户数',
        EastmoneyField.holderRatio => '变化',
        EastmoneyField.avgHold => '户均',
      };

  static EastmoneyField? fromKey(String key) {
    for (final f in EastmoneyField.values) {
      if (f.key == key) return f;
    }
    return null;
  }

  /// 副图子分组（母类「东财」下，组序固定）。
  static const List<String> subGroups = [
    '千股千评',
    '估值',
    '诊断',
    '财务',
    '股东户数',
    '质押',
    '一致预期',
  ];
}

/// 主图价格标记三类：主力成本（系列快照）/ 研报目标价（研报事件
/// price）/ 大宗成交价（大宗事件 price）。
enum EastmoneyPriceKind {
  primeCost('主力成本'),
  researchAim('研报目标价'),
  blockTrade('大宗成交价');

  const EastmoneyPriceKind(this.label);
  final String label;
}

/// 东财事件类别（导出写死，APP 不猜）。concept/diagText 纯文本只进
/// 十字；blockTrade 只作价格标记；其余七类是主图事件开关。
enum EastmoneyEventCategory {
  blockTrade('block_trade', '大宗交易'),
  earnForecast('earn_forecast', '业绩预告'),
  holderChange('holder_change', '增减持'),
  unlock('unlock', '解禁'),
  dividend('dividend', '分红除权'),
  announce('announce', '公告'),
  research('research', '研报'),
  limitPool('limit_pool', '涨跌停池'),
  concept('concept', '概念'),
  diagText('diag_text', '诊断文本');

  const EastmoneyEventCategory(this.key, this.label);
  final String key;
  final String label;

  /// 主图事件开关七类（不含大宗价格标记与纯文本两类）。
  bool get isToggle =>
      this != EastmoneyEventCategory.blockTrade &&
      this != EastmoneyEventCategory.concept &&
      this != EastmoneyEventCategory.diagText;

  static EastmoneyEventCategory? fromKey(String key) {
    for (final c in EastmoneyEventCategory.values) {
      if (c.key == key) return c;
    }
    return null;
  }
}

/// 事件方向：L 看涨 / S 看跌 / U 其他（导出按预告类型/增减持/评级/
/// 涨跌停池/大宗溢价写死）。
enum EastmoneyEventDirection {
  long('L', '看涨'),
  short('S', '看跌'),
  unknown('U', '其他');

  const EastmoneyEventDirection(this.key, this.label);
  final String key;
  final String label;

  static EastmoneyEventDirection fromKey(String key) {
    for (final d in EastmoneyEventDirection.values) {
      if (d.key == key) return d;
    }
    return EastmoneyEventDirection.unknown;
  }
}

class EastmoneySeriesRow {
  final DateTime effectiveDate;
  final DateTime sourceDate;
  final EastmoneyField field;
  final double value;

  /// 附带信息：主力成本=20日/60日、人气排名=总数、EPS预期=年份。
  final String extra;

  const EastmoneySeriesRow({
    required this.effectiveDate,
    required this.sourceDate,
    required this.field,
    required this.value,
    this.extra = '',
  });
}

class EastmoneyEventRow {
  final DateTime effectiveDate;
  final DateTime eventDate;
  final EastmoneyEventCategory category;
  final EastmoneyEventDirection direction;
  final String name;

  /// 价格型事件的价位（大宗成交价 / 研报目标价），其余为 null。
  final double? price;
  final String extra;

  const EastmoneyEventRow({
    required this.effectiveDate,
    required this.eventDate,
    required this.category,
    required this.direction,
    this.name = '',
    this.price,
    this.extra = '',
  });
}

/// 东财样式唯一出处：主图/副图绘制与顶栏图例共用。
abstract final class EastmoneyStyle {
  /// 字段色：黄金角分色相，起始角与饱和度/明度档与百度 40 色错开，
  /// 跨源不撞色（单测断言）。价格标记两类（研报目标价/大宗成交价）
  /// 续排在字段之后取色，同样唯一。
  static Color colorOfIndex(int i) {
    final hue = (61.8 + i * 137.507764) % 360.0;
    const sats = [0.72, 0.84, 0.60];
    const vals = [0.82, 0.94, 0.70];
    final cycle = i ~/ 9;
    final sat = sats[cycle % sats.length];
    final val = vals[(cycle ~/ sats.length) % vals.length];
    return _hsvColor(hue, sat, val);
  }

  static Color colorOf(EastmoneyField f) => colorOfIndex(f.index);

  static Color priceColorOf(EastmoneyPriceKind k) => switch (k) {
        EastmoneyPriceKind.primeCost =>
          colorOf(EastmoneyField.primeCost),
        EastmoneyPriceKind.researchAim =>
          colorOfIndex(EastmoneyField.values.length),
        EastmoneyPriceKind.blockTrade =>
          colorOfIndex(EastmoneyField.values.length + 1),
      };

  /// 柱字段正/负色：同一字段同一色相（正=colorOf，负=同色 52% 透明度）。
  static Color barPositiveOf(EastmoneyField f) => colorOf(f);
  static Color barNegativeOf(EastmoneyField f) =>
      colorOf(f).withValues(alpha: 0.52);

  static Color _hsvColor(double hueDeg, double s, double v) {
    final h = (hueDeg % 360) / 60.0;
    final c = v * s;
    final x = c * (1 - ((h % 2) - 1).abs());
    double r = 0, g = 0, b = 0;
    if (h < 1) {
      r = c;
      g = x;
    } else if (h < 2) {
      r = x;
      g = c;
    } else if (h < 3) {
      g = c;
      b = x;
    } else if (h < 4) {
      g = x;
      b = c;
    } else if (h < 5) {
      r = x;
      b = c;
    } else {
      r = c;
      b = x;
    }
    final m = v - c;
    int ch(double u) => ((u + m) * 255).round().clamp(0, 255);
    return Color.fromARGB(255, ch(r), ch(g), ch(b));
  }

  /// 事件颜色分方向：看涨红、看跌绿、其他灰（与百度技术事件同口径）。
  static const Color eventLongColor = Color(0xFFDC2626);
  static const Color eventShortColor = Color(0xFF16A34A);
  static const Color eventUnknownColor = Color(0xFF9E9E9E);

  static Color eventColorOf(EastmoneyEventDirection d) => switch (d) {
        EastmoneyEventDirection.long => eventLongColor,
        EastmoneyEventDirection.short => eventShortColor,
        EastmoneyEventDirection.unknown => eventUnknownColor,
      };

  /// 看涨/其他标记在蜡烛下方（贴最低价），看跌在上方（贴最高价）。
  static bool eventBelowCandle(EastmoneyEventDirection d) =>
      d != EastmoneyEventDirection.short;

  static const double markerRadius = 5.0;
}

/// CSV 一行切字段：处理引号字段（事件名含 ASCII 逗号时导出脚本
/// 用 csv.writer 加引号）、引号内双写引号转义。无引号行等价 split(',')。
List<String> splitEastmoneyCsvLine(String line) {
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

List<EastmoneySeriesRow> parseEastmoneySeriesCsv(String text) {
  final out = <EastmoneySeriesRow>[];
  var header = true;
  for (final raw in text.split('\n')) {
    final line = raw.trim();
    if (line.isEmpty) continue;
    if (header) {
      header = false;
      continue;
    }
    final c = splitEastmoneyCsvLine(line);
    if (c.length < 4) continue;
    final eff = DateTime.tryParse(c[0].trim());
    final source = DateTime.tryParse(c[1].trim());
    final field = EastmoneyField.fromKey(c[2].trim());
    final value = double.tryParse(c[3].trim());
    if (eff == null || source == null || field == null) continue;
    if (value == null || !value.isFinite) continue;
    out.add(
      EastmoneySeriesRow(
        effectiveDate: eff,
        sourceDate: source,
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

List<EastmoneyEventRow> parseEastmoneyEventsCsv(String text) {
  final out = <EastmoneyEventRow>[];
  var header = true;
  for (final raw in text.split('\n')) {
    final line = raw.trim();
    if (line.isEmpty) continue;
    if (header) {
      header = false;
      continue;
    }
    final c = splitEastmoneyCsvLine(line);
    if (c.length < 5) continue;
    final eff = DateTime.tryParse(c[0].trim());
    final event = DateTime.tryParse(c[1].trim());
    final category = EastmoneyEventCategory.fromKey(c[2].trim());
    if (eff == null || event == null || category == null) continue;
    final price = c.length > 5 ? double.tryParse(c[5].trim()) : null;
    out.add(
      EastmoneyEventRow(
        effectiveDate: eff,
        eventDate: event,
        category: category,
        direction: EastmoneyEventDirection.fromKey(c[3].trim()),
        name: c[4].trim(),
        price: (price == null || !price.isFinite) ? null : price,
        extra: c.length > 6 ? c[6].trim() : '',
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
/// [d] 在首根之前时返回 0（首根口径统一：对齐首根）。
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

/// 多个字段的逐 K 序列（与 bars 同长）：单遍扫描 rows，每个对齐根只做一次
/// 二分；同槽多行只保留最后一行，其余为 null。[stepBarIdx] 之后一律 null。
Map<EastmoneyField, List<double?>> eastmoneySeriesAtBarsForFields({
  required List<EastmoneySeriesRow> rows,
  required List<DateTime> barDates,
  required int stepBarIdx,
  required Set<EastmoneyField> fields,
}) {
  final out = <EastmoneyField, List<double?>>{
    for (final f in fields) f: List<double?>.filled(barDates.length, null),
  };
  if (rows.isEmpty || barDates.isEmpty || fields.isEmpty) return out;
  final last = _lastVisible(barDates, stepBarIdx);
  for (final r in rows) {
    final vals = out[r.field];
    if (vals == null) continue;
    final i = _firstBarOnOrAfter(barDates, r.effectiveDate);
    if (i < 0 || i > last) continue;
    vals[i] = r.value; // 同槽后行覆盖先行
  }
  return out;
}

/// 某字段逐 K 序列（与 bars 同长）：快照只占对齐到的那一根 K，
/// 同槽多行只保留最后一行，其余为 null（绘制断线/不画柱）。
/// [stepBarIdx] 之后一律 null（防未来）。
List<double?> eastmoneySeriesAtBars({
  required List<EastmoneySeriesRow> rows,
  required List<DateTime> barDates,
  required int stepBarIdx,
  required EastmoneyField field,
}) {
  return eastmoneySeriesAtBarsForFields(
    rows: rows,
    barDates: barDates,
    stepBarIdx: stepBarIdx,
    fields: {field},
  )[field]!;
}

/// 某字段当前读数行：对齐根 <= [stepBarIdx] 的最近一行已生效快照。
/// 生效日前/步进未到返回 null（不拿未来值冒充）。
EastmoneySeriesRow? eastmoneyLatestRowAtBar(
  List<EastmoneySeriesRow> rows,
  List<DateTime> barDates,
  int stepBarIdx,
  EastmoneyField field,
) {
  if (stepBarIdx < 0 || barDates.isEmpty) return null;
  final last = _lastVisible(barDates, stepBarIdx);
  EastmoneySeriesRow? cur;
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

/// 读数文本（chip 名称后 / 十字信息同源；选择面板不显示）。
String eastmoneyValueText(EastmoneySeriesRow row) {
  final v = row.value;
  String signed(double x, int digits, String unit) =>
      '${x > 0 ? '+' : ''}${x.toStringAsFixed(digits)}$unit';
  return switch (row.field.format) {
    EastmoneyValueFormat.score => v.toStringAsFixed(1),
    EastmoneyValueFormat.dec1 => v.toStringAsFixed(1),
    EastmoneyValueFormat.dec2 => v.toStringAsFixed(2),
    EastmoneyValueFormat.dec4 => v.toStringAsFixed(4),
    EastmoneyValueFormat.pct1 => '${v.toStringAsFixed(1)}%',
    EastmoneyValueFormat.pct2 => '${v.toStringAsFixed(2)}%',
    EastmoneyValueFormat.wanSigned => signed(v, 0, '万'),
    EastmoneyValueFormat.yi => '${v.toStringAsFixed(1)}亿',
    EastmoneyValueFormat.rank =>
      row.extra.isEmpty
          ? v.toStringAsFixed(0)
          : '${v.toStringAsFixed(0)}/${row.extra}',
    EastmoneyValueFormat.count => v.toStringAsFixed(0),
    EastmoneyValueFormat.price =>
      row.extra.isEmpty ? v.toStringAsFixed(2) : '${v.toStringAsFixed(2)}(${row.extra})',
    EastmoneyValueFormat.epsYear =>
      row.extra.isEmpty ? v.toStringAsFixed(2) : '${v.toStringAsFixed(2)}(${row.extra}年)',
  };
}

/// 全部字段当前读数文本：无已生效快照的字段不入表。单遍扫描 rows。
Map<EastmoneyField, String> eastmoneyValueTextsAtBar(
  List<EastmoneySeriesRow> rows,
  List<DateTime> barDates,
  int stepBarIdx,
) {
  if (rows.isEmpty || barDates.isEmpty || stepBarIdx < 0) return const {};
  final last = _lastVisible(barDates, stepBarIdx);
  final curBar = <EastmoneyField, int>{};
  final curRow = <EastmoneyField, EastmoneySeriesRow>{};
  for (final r in rows) {
    final i = _firstBarOnOrAfter(barDates, r.effectiveDate);
    if (i < 0 || i > last) continue;
    final prev = curBar[r.field];
    if (prev == null || i >= prev) {
      curBar[r.field] = i;
      curRow[r.field] = r; // 同根后行覆盖先行
    }
  }
  if (curRow.isEmpty) return const {};
  return {for (final e in curRow.entries) e.key: eastmoneyValueText(e.value)};
}

/// 一个价格标记：对齐根 + 类别 + 价格（孤立点，不连假线）。
class EastmoneyPriceMark {
  final int barIdx;
  final EastmoneyPriceKind kind;
  final double price;
  const EastmoneyPriceMark(this.barIdx, this.kind, this.price);
}

/// 已开启价格类的标记表：主力成本取系列快照（同槽只保留最后一行），
/// 研报目标价/大宗成交价取事件 price（同根多条全部保留）。
/// 生效日在区间首根之前的对齐画在首根（读数与图一致）。
List<EastmoneyPriceMark> eastmoneyPriceMarks({
  required List<EastmoneySeriesRow> series,
  required List<EastmoneyEventRow> events,
  required List<DateTime> barDates,
  required int stepBarIdx,
  required Set<EastmoneyPriceKind> kinds,
}) {
  if (barDates.isEmpty || kinds.isEmpty) return const [];
  final last = _lastVisible(barDates, stepBarIdx);
  final out = <EastmoneyPriceMark>[];
  if (kinds.contains(EastmoneyPriceKind.primeCost)) {
    final bySlot = <int, EastmoneyPriceMark>{};
    for (final r in series) {
      if (r.field != EastmoneyField.primeCost || r.value <= 0) continue;
      final i = _firstBarOnOrAfter(barDates, r.effectiveDate);
      if (i < 0 || i > last) continue;
      bySlot[i] = EastmoneyPriceMark(i, EastmoneyPriceKind.primeCost, r.value);
    }
    out.addAll(bySlot.values);
  }
  for (final e in events) {
    final kind = switch (e.category) {
      EastmoneyEventCategory.research => EastmoneyPriceKind.researchAim,
      EastmoneyEventCategory.blockTrade => EastmoneyPriceKind.blockTrade,
      _ => null,
    };
    if (kind == null || !kinds.contains(kind)) continue;
    final price = e.price;
    if (price == null || price <= 0) continue;
    final i = _firstBarOnOrAfter(barDates, e.effectiveDate);
    if (i < 0 || i > last) continue;
    out.add(EastmoneyPriceMark(i, kind, price));
  }
  out.sort((a, b) {
    final c = a.barIdx.compareTo(b.barIdx);
    return c != 0 ? c : a.kind.index.compareTo(b.kind.index);
  });
  return out;
}

/// 价格标记布局：同根多标记槽内水平分列错位，互不遮挡
/// （仿百度目标价 baiduTargetLayout）。
class EastmoneyPriceLayout {
  final EastmoneyPriceMark mark;
  final double centerFraction;
  final double radius;
  const EastmoneyPriceLayout(this.mark, this.centerFraction, this.radius);
}

List<EastmoneyPriceLayout> eastmoneyPriceLayout(
  List<EastmoneyPriceMark> marks,
  double slotW, {
  double Function(int barIdx)? slotWAt,
}) {
  final groups = <int, List<EastmoneyPriceMark>>{};
  for (final m in marks) {
    groups.putIfAbsent(m.barIdx, () => []).add(m);
  }
  final out = <EastmoneyPriceLayout>[];
  for (final g in groups.values) {
    final n = g.length;
    final w = slotWAt?.call(g.first.barIdx) ?? slotW;
    final cap = (w / n) * 0.42;
    var r = EastmoneyStyle.markerRadius + 1;
    if (cap < r) r = cap < 2.6 ? 2.6 : cap;
    for (var i = 0; i < n; i++) {
      out.add(EastmoneyPriceLayout(g[i], (i + 0.5) / n, r));
    }
  }
  return out;
}

/// 价格标记图形（主图与图例共用）：主力成本空心圆、研报目标价空心
/// 五角星、大宗成交价空心菱形，圆心贴价位。
Path eastmoneyPriceMarkerPath(
  EastmoneyPriceKind kind,
  double cx,
  double cy,
  double r,
) {
  switch (kind) {
    case EastmoneyPriceKind.primeCost:
      return Path()
        ..addOval(Rect.fromCircle(center: Offset(cx, cy), radius: r * 0.85));
    case EastmoneyPriceKind.researchAim:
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
    case EastmoneyPriceKind.blockTrade:
      return Path()
        ..moveTo(cx, cy - r)
        ..lineTo(cx + r, cy)
        ..lineTo(cx, cy + r)
        ..lineTo(cx - r, cy)
        ..close();
  }
}

/// 事件对齐表：键 = K 下标，同根多事件全部保留（不覆盖）；
/// [categories] 非空时只保留已开启类别。生效日在区间首根之前的
/// 事件对齐画在首根（读数与图一致）。
Map<int, List<EastmoneyEventRow>> eastmoneyEventsByBar({
  required List<EastmoneyEventRow> rows,
  required List<DateTime> barDates,
  required int stepBarIdx,
  Set<EastmoneyEventCategory>? categories,
}) {
  if (rows.isEmpty || barDates.isEmpty) return const {};
  final last = _lastVisible(barDates, stepBarIdx);
  final out = <int, List<EastmoneyEventRow>>{};
  for (final r in rows) {
    if (categories != null && !categories.contains(r.category)) continue;
    final i = _firstBarOnOrAfter(barDates, r.effectiveDate);
    if (i < 0 || i > last) continue;
    out.putIfAbsent(i, () => []).add(r);
  }
  return out;
}

/// 最近已生效事件（[category] 非空时只看该类，chip/十字读数用；
/// 概念/诊断文本也走这里取最近已生效）。
EastmoneyEventRow? eastmoneyLatestEventAtBar(
  List<EastmoneyEventRow> rows,
  List<DateTime> barDates,
  int stepBarIdx, {
  EastmoneyEventCategory? category,
}) {
  if (stepBarIdx < 0 || barDates.isEmpty) return null;
  final last = _lastVisible(barDates, stepBarIdx);
  EastmoneyEventRow? cur;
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

/// 事件读数文本：方向+名称（其他方向只写名称，如「预增 归母…」本身
/// 已含方向时不重复；增持/减持同理名称已含）。
String eastmoneyEventValueText(EastmoneyEventRow e) {
  if (e.name.isEmpty) return e.direction.label;
  return e.name;
}

/// 每类事件当前读数文本：该类尚无已生效事件不入表。单遍扫描 rows。
Map<EastmoneyEventCategory, String> eastmoneyEventValueTextsAtBar(
  List<EastmoneyEventRow> rows,
  List<DateTime> barDates,
  int stepBarIdx,
) {
  if (rows.isEmpty || barDates.isEmpty || stepBarIdx < 0) return const {};
  final last = _lastVisible(barDates, stepBarIdx);
  final curBar = <EastmoneyEventCategory, int>{};
  final curRow = <EastmoneyEventCategory, EastmoneyEventRow>{};
  for (final r in rows) {
    final i = _firstBarOnOrAfter(barDates, r.effectiveDate);
    if (i < 0 || i > last) continue;
    final prev = curBar[r.category];
    if (prev == null || i >= prev) {
      curBar[r.category] = i;
      curRow[r.category] = r;
    }
  }
  return {
    for (final e in curRow.entries) e.key: eastmoneyEventValueText(e.value),
  };
}

/// 价格类当前读数文本：主力成本取系列最近快照，研报目标价/大宗
/// 成交价取该类最近已生效事件的 price（+名称）。单遍扫描。
Map<EastmoneyPriceKind, String> eastmoneyPriceValueTextsAtBar(
  List<EastmoneySeriesRow> series,
  List<EastmoneyEventRow> events,
  List<DateTime> barDates,
  int stepBarIdx,
) {
  if (barDates.isEmpty || stepBarIdx < 0) return const {};
  final out = <EastmoneyPriceKind, String>{};
  final prime = eastmoneyLatestRowAtBar(
      series, barDates, stepBarIdx, EastmoneyField.primeCost);
  if (prime != null) {
    out[EastmoneyPriceKind.primeCost] = eastmoneyValueText(prime);
  }
  for (final (cat, kind) in const [
    (EastmoneyEventCategory.research, EastmoneyPriceKind.researchAim),
    (EastmoneyEventCategory.blockTrade, EastmoneyPriceKind.blockTrade),
  ]) {
    // 最近一条带 price 的已生效事件
    final last = _lastVisible(barDates, stepBarIdx);
    EastmoneyEventRow? cur;
    var curBar = -1;
    for (final r in events) {
      if (r.category != cat || r.price == null || r.price! <= 0) continue;
      final i = _firstBarOnOrAfter(barDates, r.effectiveDate);
      if (i < 0 || i > last) continue;
      if (i >= curBar) {
        curBar = i;
        cur = r;
      }
    }
    if (cur != null) {
      out[kind] = cur.name.isEmpty
          ? cur.price!.toStringAsFixed(2)
          : '${cur.price!.toStringAsFixed(2)}(${cur.name})';
    }
  }
  return out;
}

/// 一个事件标记的布局（仿百度技术事件 baiduEventLayout）：
/// 同侧先横向分列，槽宽不够纵向叠层，互不遮挡。
class EastmoneyEventLayout {
  final int barIdx;
  final EastmoneyEventRow row;
  final double centerFraction;
  final int layer;
  final double radius;
  final bool below;
  const EastmoneyEventLayout({
    required this.barIdx,
    required this.row,
    required this.centerFraction,
    required this.layer,
    required this.radius,
    required this.below,
  });

  double get layerOffset => layer * (radius * 1.9 + 2);
}

List<EastmoneyEventLayout> eastmoneyEventLayout(
  Map<int, List<EastmoneyEventRow>> eventsByBar,
  double slotW, {
  double Function(int barIdx)? slotWAt,
}) {
  final out = <EastmoneyEventLayout>[];
  final barIdxs = eventsByBar.keys.toList()..sort();
  for (final barIdx in barIdxs) {
    final events = eventsByBar[barIdx]!;
    final w = slotWAt?.call(barIdx) ?? slotW;
    for (final below in const [true, false]) {
      final group = [
        for (final e in events)
          if (EastmoneyStyle.eventBelowCandle(e.direction) == below) e,
      ];
      if (group.isEmpty) continue;
      final n = group.length;
      var cols = (w / 11).floor();
      if (cols < 1) cols = 1;
      if (cols > n) cols = n;
      final cap = (w / cols) * 0.42;
      var r = EastmoneyStyle.markerRadius;
      if (cap < r) r = cap < 2.6 ? 2.6 : cap;
      for (var i = 0; i < n; i++) {
        out.add(
          EastmoneyEventLayout(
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

/// 事件标记图形（主图与图例共用）：形状分类型、朝向固定——业绩预告
/// 三角、增减持菱形、解禁方块、分红除权圆点、公告五边形、研报
/// 六边形、涨跌停池十字。[anchorY] 为贴价位锚点（已含叠层偏移），
/// 图形整体落在蜡烛外侧，靠蜡烛一侧的顶点/边贴住 [anchorY]。
Path eastmoneyEventMarkerPath(
  EastmoneyEventCategory category,
  double cx,
  double anchorY,
  double r, {
  required bool below,
}) {
  final cy = below ? anchorY + r : anchorY - r;
  Path polygon(int sides, double rot) {
    final path = Path();
    for (var i = 0; i < sides; i++) {
      final angle = rot + i * 2 * math.pi / sides;
      final x = cx + r * math.cos(angle);
      final y = cy + r * math.sin(angle);
      if (i == 0) {
        path.moveTo(x, y);
      } else {
        path.lineTo(x, y);
      }
    }
    return path..close();
  }

  switch (category) {
    case EastmoneyEventCategory.earnForecast:
      final h = r * 1.6;
      final tipY = below ? anchorY : anchorY - h;
      final baseY = below ? anchorY + h : anchorY;
      return Path()
        ..moveTo(cx, tipY)
        ..lineTo(cx - r * 0.9, baseY)
        ..lineTo(cx + r * 0.9, baseY)
        ..close();
    case EastmoneyEventCategory.holderChange:
      return polygon(4, -math.pi / 2);
    case EastmoneyEventCategory.unlock:
      return Path()
        ..addRect(Rect.fromCenter(
            center: Offset(cx, cy), width: r * 1.5, height: r * 1.5));
    case EastmoneyEventCategory.dividend:
      return Path()
        ..addOval(
            Rect.fromCircle(center: Offset(cx, cy), radius: r * 0.8));
    case EastmoneyEventCategory.announce:
      return polygon(5, -math.pi / 2);
    case EastmoneyEventCategory.research:
      return polygon(6, -math.pi / 2);
    case EastmoneyEventCategory.limitPool:
      final t = r * 0.38;
      return Path()
        ..moveTo(cx - t, cy - r)
        ..lineTo(cx + t, cy - r)
        ..lineTo(cx + t, cy - t)
        ..lineTo(cx + r, cy - t)
        ..lineTo(cx + r, cy + t)
        ..lineTo(cx + t, cy + t)
        ..lineTo(cx + t, cy + r)
        ..lineTo(cx - t, cy + r)
        ..lineTo(cx - t, cy + t)
        ..lineTo(cx - r, cy + t)
        ..lineTo(cx - r, cy - t)
        ..lineTo(cx - t, cy - t)
        ..close();
    case EastmoneyEventCategory.blockTrade:
    case EastmoneyEventCategory.concept:
    case EastmoneyEventCategory.diagText:
      return polygon(4, -math.pi / 2);
  }
}

/// 东财爬虫数据包：系列长表 + 事件表。
typedef EastmoneyCrawlerData = ({
  List<EastmoneySeriesRow> series,
  List<EastmoneyEventRow> events,
});

/// 同步读 CSV 并按路径+修改时间缓存（绘制热路径不反复读盘）。
abstract final class CrawlerEastmoneyStore {
  static String? _key;
  static EastmoneyCrawlerData _data = (series: const [], events: const []);

  static EastmoneyCrawlerData load(String dataRoot, String code) {
    if (dataRoot.isEmpty || code.isEmpty) {
      return (series: const [], events: const []);
    }
    final sep = Platform.pathSeparator;
    final dir = '$dataRoot${sep}crawler$sep$code';
    final seriesFile = File('$dir${sep}eastmoney_series.csv');
    final eventsFile = File('$dir${sep}eastmoney_events.csv');
    int mtime(File f) {
      try {
        final st = f.statSync();
        return st.type == FileSystemEntityType.file
            ? st.modified.millisecondsSinceEpoch
            : -1;
      } catch (_) {
        return -1;
      }
    }

    final seriesMtime = mtime(seriesFile);
    final eventsMtime = mtime(eventsFile);
    final key = '$dir|$seriesMtime|$eventsMtime';
    if (_key == key) return _data;
    List<EastmoneySeriesRow> series = const [];
    List<EastmoneyEventRow> events = const [];
    try {
      if (seriesMtime >= 0) {
        series = parseEastmoneySeriesCsv(seriesFile.readAsStringSync());
      }
    } catch (_) {
      series = const [];
    }
    try {
      if (eventsMtime >= 0) {
        events = parseEastmoneyEventsCsv(eventsFile.readAsStringSync());
      }
    } catch (_) {
      events = const [];
    }
    _key = key;
    _data = (series: series, events: events);
    return _data;
  }
}
