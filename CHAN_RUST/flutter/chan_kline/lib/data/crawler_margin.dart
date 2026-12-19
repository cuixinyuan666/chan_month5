import 'dart:io';
import 'dart:ui' show Color;

/// 两融（爬虫指标 · 副图）：母类「两融」下含融资净买入（柱）/
/// 融资余额占比（线）/ 融券余额（线）三项，各自独立开关、默认全关。
///
/// 数据文件：`<dataRoot>/crawler/<code>/margin.csv`，
/// 由 CHAN_RUST/scripts/export_crawler_margin.py 从 pachong 库 q_margin 导出。
///
/// 防未来（硬规则）：T 日两融数据 T+1 上午才公布，CSV 的
/// effective_date = trade_date + 1 自然日（导出时写死）。APP 对齐时
/// 每行只落在「日期 >= effective_date 的第一根 K」槽位，步进/十字
/// 未到该根不显示、不参与读数；绝不回画到 trade_date 当日及以前。
/// 与百度价位同一口径：不用交易日历推生效日（节假日表过期会算早），
/// 自然日 +1 后对齐首根 K，节假日只会更晚生效。
///
/// 绘制语义：每行只占对齐到的那一根 K；线条只连相邻两根都有数据的点，
/// 空值/无数据处断线，不跨空档连线。读数语义（面板/chip/十字）：
/// 取当前根及之前最近一行已生效数据（与百度同口径）。
class MarginRow {
  final DateTime effectiveDate;
  final DateTime tradeDate;

  /// 融资净买入额 rzjme（元，可正可负）。
  final double? netBuy;

  /// 融资余额占流通市值比 rzyezb（百分数，如 2.57 表示 2.57%）。
  final double? balanceRatio;

  /// 融券余额 rqye（元，>=0）。
  final double? shortBalance;

  /// 融资余额 rzye（元，>=0；暂不单独成指标，留作读数扩展）。
  final double? marginBalance;

  const MarginRow({
    required this.effectiveDate,
    required this.tradeDate,
    this.netBuy,
    this.balanceRatio,
    this.shortBalance,
    this.marginBalance,
  });

  double? valueOf(MarginField f) => switch (f) {
    MarginField.netBuy => netBuy,
    MarginField.balanceRatio => balanceRatio,
    MarginField.shortBalance => shortBalance,
  };
}

enum MarginField {
  netBuy('融资净买入'),
  balanceRatio('融资余额占比'),
  shortBalance('融券余额');

  const MarginField(this.label);
  final String label;
}

/// 两融样式唯一出处：副图绘制与顶栏图例共用。
/// 净买入柱正红负绿（与 MACD 柱/量柱同口径）；占比线蓝、融券线紫。
abstract final class MarginStyle {
  static const Color netBuyUp = Color(0xCCDC2626);
  static const Color netBuyDown = Color(0xCC16A34A);
  static const Color balanceRatioColor = Color(0xFF2563EB);
  static const Color shortBalanceColor = Color(0xFF9333EA);

  static Color colorOf(MarginField f) => switch (f) {
    MarginField.netBuy => netBuyUp,
    MarginField.balanceRatio => balanceRatioColor,
    MarginField.shortBalance => shortBalanceColor,
  };

  /// 柱状字段（图例画柱小样、正负双色）；线字段为 false。
  static bool isBar(MarginField f) => f == MarginField.netBuy;
}

List<MarginRow> parseMarginCsv(String text) {
  final lines = text
      .split('\n')
      .map((e) => e.trim())
      .where((e) => e.isNotEmpty);
  final out = <MarginRow>[];
  var header = true;
  for (final line in lines) {
    if (header) {
      header = false;
      continue;
    }
    final c = line.split(',');
    if (c.length < 6) continue;
    final eff = DateTime.tryParse(c[0].trim());
    final trade = DateTime.tryParse(c[1].trim());
    if (eff == null || trade == null) continue;
    double? num(int i) {
      final v = double.tryParse(c[i].trim());
      return (v == null || !v.isFinite) ? null : v;
    }

    out.add(
      MarginRow(
        effectiveDate: eff,
        tradeDate: trade,
        netBuy: num(2),
        balanceRatio: num(3),
        shortBalance: num(4),
        marginBalance: num(5),
      ),
    );
  }
  out.sort((a, b) => a.effectiveDate.compareTo(b.effectiveDate));
  return out;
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

/// 把两融行对齐到 K 线日期序列：键 = K 下标（bars 列表位置），
/// 每行只占对齐到的那一根 K；多行同槽（如周末连发）只保留最后一行。
/// [stepBarIdx] 步进当步下标：对齐根 > 当步的行不入表（防未来）。
Map<int, MarginRow> marginRowsByBar({
  required List<MarginRow> rows,
  required List<DateTime> barDates,
  required int stepBarIdx,
}) {
  if (rows.isEmpty || barDates.isEmpty) return const {};
  final lastVisible = stepBarIdx < 0
      ? barDates.length - 1
      : (stepBarIdx > barDates.length - 1 ? barDates.length - 1 : stepBarIdx);
  final out = <int, MarginRow>{};
  for (final r in rows) {
    final i = _firstBarOnOrAfter(barDates, r.effectiveDate);
    if (i < 0 || i > lastVisible) continue;
    out[i] = r; // 同槽后行覆盖先行
  }
  return out;
}

/// 某字段的逐 K 序列（与 bars 同长）：有对齐行且字段非空才有值，
/// 其余为 null（绘制时断线/不画柱）。[stepBarIdx] 之后一律 null。
List<double?> marginSeriesAtBars({
  required List<MarginRow> rows,
  required List<DateTime> barDates,
  required int stepBarIdx,
  required MarginField field,
}) {
  final byBar = marginRowsByBar(
    rows: rows,
    barDates: barDates,
    stepBarIdx: stepBarIdx,
  );
  return [for (var i = 0; i < barDates.length; i++) byBar[i]?.valueOf(field)];
}

/// 当前读数：取当前根及之前最近一行已生效数据（对齐根 <= 当步）。
/// 生效日前无数据返回空表。字段为空的项不入表（不拿更早的值冒充）。
Map<MarginField, double> marginValuesAtBar(
  List<MarginRow> rows,
  List<DateTime> barDates,
  int stepBarIdx,
) {
  if (stepBarIdx < 0 || barDates.isEmpty) return const {};
  final last = stepBarIdx > barDates.length - 1
      ? barDates.length - 1
      : stepBarIdx;
  MarginRow? cur;
  for (final r in rows) {
    final i = _firstBarOnOrAfter(barDates, r.effectiveDate);
    if (i < 0) continue;
    if (i <= last) cur = r; // rows 已按生效日升序
  }
  if (cur == null) return const {};
  return {
    for (final f in MarginField.values)
      if (cur.valueOf(f) != null) f: cur.valueOf(f)!,
  };
}

/// 金额读数文本：亿/万两档（净买入、融券余额共用）。
String marginAmountText(double v) {
  final a = v.abs();
  if (a >= 1e8) return '${(v / 1e8).toStringAsFixed(2)}亿';
  if (a >= 1e4) return '${(v / 1e4).toStringAsFixed(1)}万';
  return v.toStringAsFixed(0);
}

/// 指标栏读数文本（面板项右侧 / chip 名称后 / 十字信息同源）：
/// 净买入与融券余额用金额档，占比带 %。
Map<MarginField, String> marginValueTextsAtBar(
  List<MarginRow> rows,
  List<DateTime> barDates,
  int stepBarIdx,
) {
  final values = marginValuesAtBar(rows, barDates, stepBarIdx);
  if (values.isEmpty) return const {};
  return {
    for (final e in values.entries)
      e.key: e.key == MarginField.balanceRatio
          ? '${e.value.toStringAsFixed(2)}%'
          : marginAmountText(e.value),
  };
}

/// 同步读 CSV 并按路径+修改时间缓存（绘制热路径不反复读盘）。
abstract final class CrawlerMarginStore {
  static String? _path;
  static int _mtimeMs = -1;
  static List<MarginRow> _rows = const [];

  static List<MarginRow> load(String dataRoot, String code) {
    if (dataRoot.isEmpty || code.isEmpty) return const [];
    final sep = Platform.pathSeparator;
    final path = '$dataRoot${sep}crawler$sep$code${sep}margin.csv';
    final f = File(path);
    if (!f.existsSync()) return const [];
    final mtime = f.lastModifiedSync().millisecondsSinceEpoch;
    if (_path == path && _mtimeMs == mtime) return _rows;
    try {
      _rows = parseMarginCsv(f.readAsStringSync());
    } catch (_) {
      _rows = const [];
    }
    _path = path;
    _mtimeMs = mtime;
    return _rows;
  }
}
