import 'dart:io';
import 'dart:ui' show Color;

/// TV 技术评级（爬虫指标 · 副图，来源 TradingView）：母类「TV评级」下
/// 综合评级 / 均线评级 / 振荡器评级三项 + 嵌套子分组「多周期」
/// （15分钟 / 1小时 / 4小时 / 周线 / 月线综合）五项，各自独立开关、
/// 默认全关，只挂 K0 显示层，单图全局集、分窗每窗本地开启集互不影响
/// （与百度/东财/两融同一模型，见 lessons_learned.md 第 41 条）。
/// q_tv_rating 的 rsi/macd 与 APP 原生 RSI/MACD 重复，不接入。
///
/// 数据文件：`<dataRoot>/crawler/<code>/tv_rating.csv`，
/// 由 CHAN_RUST/scripts/export_crawler_tv.py 从 pachong 库 q_tv_rating 导出。
///
/// 防未来（硬规则）：effective_date = snapshot_date + 1 自然日（导出时
/// 写死）。APP 对齐时每行只落在「日期 >= effective_date 的第一根 K」
/// 槽位（effective 在区间首根之前对齐首根，图与读数一致），步进/十字
/// 未到该根不显示、不参与读数；绝不回画到 snapshot_date 当日及以前。
/// snapshot_date 本身可能滞后一天（源站未更新），+1 口径仍保守。
///
/// 绘制语义：快照是孤立点——每行只占对齐到的那一根 K，画圆点 + 槽宽
/// 短段，绝不跨根连线（相邻两根都有快照也不连假曲线）；无数据不画。
/// 副图一字段一块面板，评分固定量程 -1~1，0 轴与 ±0.5/±0.1 分界，
/// 区间背景按红涨绿跌着色（正红负绿）。读数语义（chip/十字）：取当前
/// 根及之前最近一行已生效快照，文本为「评分 等级」（如 -0.60 强卖）。
///
/// 等级口径（TradingView）：>0.5 强买、0.1~0.5 买入、-0.1~0.1 中性、
/// -0.5~-0.1 卖出、<-0.5 强卖。边界归属：0.5/0.1 归买入、-0.1 归中性、
/// -0.5 归卖出（强买/强卖为严格大于/小于）。
class TvRatingRow {
  final DateTime effectiveDate;
  final DateTime snapshotDate;
  final Map<TvField, double?> values;

  const TvRatingRow({
    required this.effectiveDate,
    required this.snapshotDate,
    required this.values,
  });

  double? valueOf(TvField f) => values[f];
}

/// TV 评级字段唯一出处：key 与 CSV 列名一致，label 供指标面板/chip/
/// 图例（带 TV 前缀保 label 全目录唯一，Agent API 按 label 反查），
/// group 为母类「TV评级」下的二级子分组名（null = 母类直属项），
/// shortLabel 供十字分组行。
enum TvField {
  recommend('recommend', 'TV综合评级', null, '综合'),
  ma('ma', 'TV均线评级', null, '均线'),
  osc('osc', 'TV振荡器评级', null, '振荡器'),
  rec15m('rec_15m', 'TV15分钟综合', '多周期', '15分'),
  rec1h('rec_1h', 'TV1小时综合', '多周期', '1时'),
  rec4h('rec_4h', 'TV4小时综合', '多周期', '4时'),
  rec1w('rec_1w', 'TV周线综合', '多周期', '周线'),
  rec1m('rec_1m', 'TV月线综合', '多周期', '月线');

  const TvField(this.key, this.label, this.group, this.shortLabel);
  final String key;
  final String label;
  final String? group;
  final String shortLabel;

  static TvField? fromKey(String key) {
    for (final f in TvField.values) {
      if (f.key == key) return f;
    }
    return null;
  }

  /// 副图子分组（母类「TV评级」下，组序固定；直属三项不在此列）。
  static const List<String> subGroups = ['多周期'];
}

/// TV 评级五档（TradingView 口径）。
enum TvGrade {
  strongBuy('强买'),
  buy('买入'),
  neutral('中性'),
  sell('卖出'),
  strongSell('强卖');

  const TvGrade(this.label);
  final String label;
}

/// 评分 → 等级：>0.5 强买、(0.1,0.5] 买入、[-0.1,0.1] 中性、
/// [-0.5,-0.1) 卖出、<-0.5 强卖。
TvGrade tvGradeOf(double v) {
  if (v > 0.5) return TvGrade.strongBuy;
  if (v > 0.1) return TvGrade.buy;
  if (v >= -0.1) return TvGrade.neutral;
  if (v >= -0.5) return TvGrade.sell;
  return TvGrade.strongSell;
}

/// 读数文本（chip 名称后 / 十字信息同源）：「-0.60 强卖」。
String tvValueText(double v) =>
    '${v.toStringAsFixed(2)} ${tvGradeOf(v).label}';

/// TV 样式唯一出处：副图绘制与顶栏图例共用。
/// 字段色黄金角分色相，起始角/饱和度/明度档与百度 40 色、东财色错开，
/// 跨源不撞色（单测断言）。区间背景与点填充按红涨绿跌分方向：
/// 正分红、负分绿、中性灰；点描边用字段色（图例同源）。
abstract final class TvStyle {
  static Color colorOfIndex(int i) {
    final hue = (23.7 + i * 137.507764) % 360.0;
    const sats = [0.66, 0.90, 0.78];
    const vals = [0.96, 0.88, 0.76];
    final sat = sats[i % sats.length];
    final val = vals[(i ~/ sats.length) % vals.length];
    return _hsvColor(hue, sat, val);
  }

  static Color colorOf(TvField f) => colorOfIndex(f.index);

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

  /// 方向色（红涨绿跌）：正红、负绿、零灰。
  static const Color upColor = Color(0xFFDC2626);
  static const Color downColor = Color(0xFF16A34A);
  static const Color flatColor = Color(0xFF9E9E9E);

  static Color directionColorOf(double v) =>
      v > 0.1 ? upColor : (v < -0.1 ? downColor : flatColor);

  /// 五档区间背景（自上而下 强买/买入/中性/卖出/强卖）：
  /// 强档深一档、弱档浅一档，中性灰。
  static const List<Color> bandColors = [
    Color(0x29DC2626),
    Color(0x14DC2626),
    Color(0x0F9E9E9E),
    Color(0x1416A34A),
    Color(0x2916A34A),
  ];

  /// 区间分界（自上而下）：1 / 0.5 / 0.1 / -0.1 / -0.5 / -1。
  static const List<double> bandEdges = [1.0, 0.5, 0.1, -0.1, -0.5, -1.0];
}

List<TvRatingRow> parseTvRatingCsv(String text) {
  final out = <TvRatingRow>[];
  var header = true;
  for (final raw in text.split('\n')) {
    final line = raw.trim();
    if (line.isEmpty) continue;
    if (header) {
      header = false;
      continue;
    }
    final c = line.split(',');
    if (c.length < 3) continue;
    final eff = DateTime.tryParse(c[0].trim());
    final snap = DateTime.tryParse(c[1].trim());
    if (eff == null || snap == null) continue;
    double? num(int i) {
      if (i >= c.length) return null;
      final v = double.tryParse(c[i].trim());
      return (v == null || !v.isFinite) ? null : v;
    }

    out.add(TvRatingRow(
      effectiveDate: eff,
      snapshotDate: snap,
      values: {
        for (var i = 0; i < TvField.values.length; i++)
          TvField.values[i]: num(2 + i),
      },
    ));
  }
  // 按 effectiveDate 稳定排序（同日多行保留导出顺序，后行覆盖同槽）。
  final indexed = [for (var i = 0; i < out.length; i++) (i, out[i])]
    ..sort((a, b) {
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

/// 多个字段的逐 K 序列（与 bars 同长）：每行只占对齐到的那一根 K，
/// 同槽多行只保留最后一行，其余为 null（孤立点，不连线）。
/// [stepBarIdx] 之后一律 null（步进截断，防未来）。
Map<TvField, List<double?>> tvSeriesAtBarsForFields({
  required List<TvRatingRow> rows,
  required List<DateTime> barDates,
  required int stepBarIdx,
  required Set<TvField> fields,
}) {
  final out = <TvField, List<double?>>{
    for (final f in fields) f: List<double?>.filled(barDates.length, null),
  };
  if (rows.isEmpty || barDates.isEmpty || fields.isEmpty) return out;
  final last = _lastVisible(barDates, stepBarIdx);
  for (final r in rows) {
    final i = _firstBarOnOrAfter(barDates, r.effectiveDate);
    if (i < 0 || i > last) continue;
    for (final f in fields) {
      out[f]![i] = r.valueOf(f); // 同槽后行覆盖先行
    }
  }
  return out;
}

/// 某字段逐 K 序列（与 bars 同长）：快照只占对齐到的那一根 K，
/// 其余为 null。[stepBarIdx] 之后一律 null（防未来）。
List<double?> tvSeriesAtBars({
  required List<TvRatingRow> rows,
  required List<DateTime> barDates,
  required int stepBarIdx,
  required TvField field,
}) {
  return tvSeriesAtBarsForFields(
    rows: rows,
    barDates: barDates,
    stepBarIdx: stepBarIdx,
    fields: {field},
  )[field]!;
}

/// 当前读数行：对齐根 <= [stepBarIdx] 的最近一行已生效快照。
/// 生效日前/步进未到返回 null（不拿未来值冒充）。
TvRatingRow? tvLatestRowAtBar(
  List<TvRatingRow> rows,
  List<DateTime> barDates,
  int stepBarIdx,
) {
  if (stepBarIdx < 0 || barDates.isEmpty) return null;
  final last = _lastVisible(barDates, stepBarIdx);
  TvRatingRow? cur;
  var curBar = -1;
  for (final r in rows) {
    final i = _firstBarOnOrAfter(barDates, r.effectiveDate);
    if (i < 0 || i > last) continue;
    if (i >= curBar) {
      curBar = i;
      cur = r;
    }
  }
  return cur;
}

/// 全部字段当前读数文本：无已生效快照/字段为空不入表。
Map<TvField, String> tvValueTextsAtBar(
  List<TvRatingRow> rows,
  List<DateTime> barDates,
  int stepBarIdx,
) {
  final cur = tvLatestRowAtBar(rows, barDates, stepBarIdx);
  if (cur == null) return const {};
  return {
    for (final f in TvField.values)
      if (cur.valueOf(f) != null) f: tvValueText(cur.valueOf(f)!),
  };
}

/// 同步读 CSV 并按路径+修改时间缓存（绘制热路径不反复读盘）。
abstract final class CrawlerTvStore {
  static String? _path;
  static int _mtimeMs = -1;
  static List<TvRatingRow> _rows = const [];

  static List<TvRatingRow> load(String dataRoot, String code) {
    if (dataRoot.isEmpty || code.isEmpty) return const [];
    final sep = Platform.pathSeparator;
    final path = '$dataRoot${sep}crawler$sep$code${sep}tv_rating.csv';
    final f = File(path);
    if (!f.existsSync()) return const [];
    final mtime = f.lastModifiedSync().millisecondsSinceEpoch;
    if (_path == path && _mtimeMs == mtime) return _rows;
    try {
      _rows = parseTvRatingCsv(f.readAsStringSync());
    } catch (_) {
      _rows = const [];
    }
    _path = path;
    _mtimeMs = mtime;
    return _rows;
  }
}
