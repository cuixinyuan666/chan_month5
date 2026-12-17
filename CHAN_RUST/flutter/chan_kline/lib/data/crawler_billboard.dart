import 'dart:io';
import 'dart:ui' show Color, Offset, Path, Rect;

/// 龙虎榜（爬虫指标 · 主图事件标记）：母类「龙虎榜」下含
/// 涨幅偏离/跌幅偏离/振幅/换手率/其他五项，各自独立开关、默认全关。
///
/// 数据文件：`<dataRoot>/crawler/<code>/billboard.csv`，
/// 由 CHAN_RUST/scripts/export_crawler_billboard.py 从 pachong 库
/// q_billboard 导出。一行 = 一次上榜事件，同日可多行；分类在导出时
/// 按 reason 关键词写死 category 列，APP 不再猜。
///
/// 防未来（硬规则）：龙虎榜 T 日盘后公布，只能 T+1 及之后显示/读数。
/// CSV 的 effective_date = trade_date + 1 自然日（导出时写死）。APP
/// 对齐时每条事件只落在「日期 >= effective_date 的第一根 K」，步进/
/// 十字未到该根不显示、不参与读数；绝不回画到 trade_date 当日及以前。
/// 与百度价位/两融同一口径：不用交易日历推生效日（节假日表过期会
/// 算早），自然日 +1 后对齐首根 K，节假日只会更晚生效。
///
/// 绘制语义：事件标记不是曲线，有事件才画、无数据不连线。颜色分方向
/// （净买入红/净卖出绿/净额为零灰），形状分类型（涨幅三角/跌幅倒三角/
/// 振幅菱形/换手圆点/其他方块，朝向固定不随方向翻转）。净买入标记画在
/// 对齐 K 最低价下方、净卖出画在最高价上方，靠蜡烛一侧的顶点/边贴住
/// 价位；同根多事件横向错开、纵向叠层，互不遮挡（见
/// [billboardMarkerLayout]）。读数语义（面板/chip）：每类取该类最近
/// 已生效事件；十字取最近已生效事件（日期/类型/净额）。
class BillboardRow {
  final DateTime effectiveDate;
  final DateTime tradeDate;
  final BillboardCategory category;
  final String reason;

  /// 龙虎榜买入额 buy_amt（元）。
  final double? buyAmt;

  /// 龙虎榜卖出额 sell_amt（元）。
  final double? sellAmt;

  /// 龙虎榜净额 net_amt（元，可正可负；正=净买入，负=净卖出）。
  final double? netAmt;

  /// 上榜日涨跌幅 chg（百分数，如 10.0457 表示 10.0457%）。
  final double? chg;

  const BillboardRow({
    required this.effectiveDate,
    required this.tradeDate,
    required this.category,
    this.reason = '',
    this.buyAmt,
    this.sellAmt,
    this.netAmt,
    this.chg,
  });
}

enum BillboardCategory {
  rise('涨幅偏离'),
  fall('跌幅偏离'),
  amplitude('振幅'),
  turnover('换手率'),
  other('其他');

  const BillboardCategory(this.label);
  final String label;

  /// CSV category 列 → 枚举；未知值归「其他」（不丢事件）。
  static BillboardCategory fromCsv(String s) {
    final v = s.trim();
    for (final c in BillboardCategory.values) {
      if (c.label == v) return c;
    }
    return BillboardCategory.other;
  }
}

/// 龙虎榜样式唯一出处：主图绘制与顶栏图例共用。
/// 颜色分方向（与量柱/MACD 柱同口径红涨绿跌），形状分类型。
abstract final class BillboardStyle {
  /// 净买入（net_amt > 0）红。
  static const Color netBuyColor = Color(0xFFDC2626);

  /// 净卖出（net_amt < 0）绿。
  static const Color netSellColor = Color(0xFF16A34A);

  /// 净额为零/缺失灰。
  static const Color flatColor = Color(0xFF9E9E9E);

  /// 标记外接半径基准（px）；同根分列时按槽宽收缩（见布局）。
  static const double markerRadius = 5.0;

  static Color colorOfNet(double? netAmt) {
    if (netAmt == null || netAmt == 0) return flatColor;
    return netAmt > 0 ? netBuyColor : netSellColor;
  }

  /// 标记画在蜡烛下方（贴最低价）还是上方（贴最高价）：
  /// 净买入与净额为零在下方，净卖出在上方。
  static bool belowCandle(double? netAmt) => netAmt == null || netAmt >= 0;
}

/// CSV 一行切字段：处理引号字段（reason 含 ASCII 逗号时导出脚本
/// 用 csv.writer 加引号）、引号内双写引号转义。无引号行等价 split(',')。
List<String> splitBillboardCsvLine(String line) {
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

List<BillboardRow> parseBillboardCsv(String text) {
  final lines = text
      .split('\n')
      .map((e) => e.trim())
      .where((e) => e.isNotEmpty);
  final out = <BillboardRow>[];
  var header = true;
  for (final line in lines) {
    if (header) {
      header = false;
      continue;
    }
    final c = splitBillboardCsvLine(line);
    if (c.length < 8) continue;
    final eff = DateTime.tryParse(c[0].trim());
    final trade = DateTime.tryParse(c[1].trim());
    if (eff == null || trade == null) continue;
    double? num(int i) {
      final v = double.tryParse(c[i].trim());
      return (v == null || !v.isFinite) ? null : v;
    }

    out.add(
      BillboardRow(
        effectiveDate: eff,
        tradeDate: trade,
        category: BillboardCategory.fromCsv(c[2]),
        reason: c[3].trim(),
        buyAmt: num(4),
        sellAmt: num(5),
        netAmt: num(6),
        chg: num(7),
      ),
    );
  }
  // 同生效日多事件保持导出序（trade_date, change_type），稳定排序：
  // Dart sort 不保证稳定，用下标做次序键。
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

/// 把事件对齐到 K 线日期序列：键 = K 下标（bars 列表位置），
/// 每条事件只落在对齐到的那一根 K；同日/同根多事件全部保留（不覆盖）。
/// [stepBarIdx] 步进当步下标：对齐根 > 当步的事件不入表（防未来）。
/// [categories] 非空时只保留已开启类别的事件。
Map<int, List<BillboardRow>> billboardEventsByBar({
  required List<BillboardRow> rows,
  required List<DateTime> barDates,
  required int stepBarIdx,
  Set<BillboardCategory>? categories,
}) {
  if (rows.isEmpty || barDates.isEmpty) return const {};
  final lastVisible = stepBarIdx < 0
      ? barDates.length - 1
      : (stepBarIdx > barDates.length - 1 ? barDates.length - 1 : stepBarIdx);
  final out = <int, List<BillboardRow>>{};
  for (final r in rows) {
    if (categories != null && !categories.contains(r.category)) continue;
    final i = _firstBarOnOrAfter(barDates, r.effectiveDate);
    if (i < 0 || i > lastVisible) continue;
    // 生效日在可见区间首根之前：事件发生在区间外，不许全堆到首根 K
    // （读数仍可取它作最近已生效，见 billboardLatestEventAtBar）。
    if (i == 0 && r.effectiveDate.isBefore(barDates.first)) continue;
    out.putIfAbsent(i, () => []).add(r);
  }
  return out;
}

/// 最近已生效事件：对齐根 <= [stepBarIdx] 的事件里取对齐根最大者，
/// 同根多条取最后一行（导出序）。生效日前/步进未到返回 null。
/// [category] 非空时只看该类（面板/chip 每类读数用）。
BillboardRow? billboardLatestEventAtBar(
  List<BillboardRow> rows,
  List<DateTime> barDates,
  int stepBarIdx, {
  BillboardCategory? category,
}) {
  if (stepBarIdx < 0 || barDates.isEmpty) return null;
  final last = stepBarIdx > barDates.length - 1
      ? barDates.length - 1
      : stepBarIdx;
  BillboardRow? cur;
  var curBar = -1;
  for (final r in rows) {
    if (category != null && r.category != category) continue;
    final i = _firstBarOnOrAfter(barDates, r.effectiveDate);
    if (i < 0 || i > last) continue;
    if (i >= curBar) {
      curBar = i;
      cur = r; // rows 已按生效日升序：更晚对齐的覆盖更早的
    }
  }
  return cur;
}

/// 净额读数文本：净买+1.63亿 / 净卖-0.52亿 / 净额0。
/// 龙虎榜净额多在千万级：>=1000万用亿档（两位小数），以下用万档。
String billboardNetText(double? netAmt) {
  if (netAmt == null || netAmt == 0) return '净额0';
  final a = netAmt.abs();
  final amount = a >= 1e7
      ? '${(netAmt / 1e8).toStringAsFixed(2)}亿'
      : a >= 1e4
      ? '${(netAmt / 1e4).toStringAsFixed(1)}万'
      : netAmt.toStringAsFixed(0);
  return netAmt > 0 ? '净买+$amount' : '净卖$amount';
}

/// 指标栏读数文本（面板项右侧 / chip 名称后）：每类取该类最近已生效
/// 事件的净额；该类尚无已生效事件不入表（不拿别类/未来值冒充）。
Map<BillboardCategory, String> billboardValueTextsAtBar(
  List<BillboardRow> rows,
  List<DateTime> barDates,
  int stepBarIdx,
) {
  final out = <BillboardCategory, String>{};
  for (final c in BillboardCategory.values) {
    final e = billboardLatestEventAtBar(
      rows,
      barDates,
      stepBarIdx,
      category: c,
    );
    if (e != null) out[c] = billboardNetText(e.netAmt);
  }
  return out;
}

/// 一个标记的布局：[barIdx] 对齐根，[centerFraction] 槽宽比例（0..1），
/// [layer] 纵向叠层（0=贴价位，越大离蜡烛越远），[radius] 外接半径 px，
/// [below] 在蜡烛下方（贴最低价）还是上方（贴最高价）。
class BillboardMarkerLayout {
  final int barIdx;
  final BillboardRow row;
  final double centerFraction;
  final int layer;
  final double radius;
  final bool below;
  const BillboardMarkerLayout({
    required this.barIdx,
    required this.row,
    required this.centerFraction,
    required this.layer,
    required this.radius,
    required this.below,
  });

  /// 纵向叠层偏移 px（自价位向外）：层高 = 标记高（约 1.6r）+ 间隙。
  double get layerOffset => layer * (radius * 1.9 + 2);
}

/// 同根多事件布局：同侧（同在蜡烛下/上）事件先横向分列，
/// 槽宽不够分列时纵向叠层，互不遮挡；单事件居中贴价位。
/// 上下两侧互不影响（净买在下、净卖在上天然分开）。
List<BillboardMarkerLayout> billboardMarkerLayout(
  Map<int, List<BillboardRow>> eventsByBar,
  double slotW,
) {
  final out = <BillboardMarkerLayout>[];
  final barIdxs = eventsByBar.keys.toList()..sort();
  for (final barIdx in barIdxs) {
    final events = eventsByBar[barIdx]!;
    for (final below in const [true, false]) {
      final group = [
        for (final e in events)
          if (BillboardStyle.belowCandle(e.netAmt) == below) e,
      ];
      if (group.isEmpty) continue;
      final n = group.length;
      // 横向能分几列：每列至少约 11px；槽太窄退到 1 列纵向叠层。
      var cols = (slotW / 11).floor();
      if (cols < 1) cols = 1;
      if (cols > n) cols = n;
      final cap = (slotW / cols) * 0.42;
      var r = BillboardStyle.markerRadius;
      if (cap < r) r = cap < 2.6 ? 2.6 : cap;
      for (var i = 0; i < n; i++) {
        final col = i % cols;
        out.add(
          BillboardMarkerLayout(
            barIdx: barIdx,
            row: group[i],
            centerFraction: (col + 0.5) / cols,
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

/// 标记图形（主图与图例共用同一套口径）：形状分类型、朝向固定——
/// 涨幅三角尖端朝上、跌幅倒三角尖端朝下、振幅菱形、换手圆点、其他方块。
/// [anchorY] 为贴价位锚点（下方标记=最低价 y，上方标记=最高价 y，
/// 已含叠层偏移）；图形整体落在蜡烛外侧，靠蜡烛一侧的顶点/边贴住
/// [anchorY]：三角朝向与所在侧一致时尖端贴价位，相反时底边贴价位；
/// 菱形/圆/方以中心偏移贴边。
Path billboardMarkerPath(
  BillboardCategory category,
  double cx,
  double anchorY,
  double r, {
  required bool below,
}) {
  final h = r * 1.6; // 三角/方块高
  final hw = r * 0.9; // 三角半宽
  switch (category) {
    case BillboardCategory.rise:
      // 三角尖端朝上：下方时尖端贴最低价；上方时底边贴最高价。
      final tipY = below ? anchorY : anchorY - h;
      final baseY = below ? anchorY + h : anchorY;
      return Path()
        ..moveTo(cx, tipY)
        ..lineTo(cx - hw, baseY)
        ..lineTo(cx + hw, baseY)
        ..close();
    case BillboardCategory.fall:
      // 倒三角尖端朝下：上方时尖端贴最高价；下方时底边贴最低价。
      final tipY = below ? anchorY + h : anchorY;
      final baseY = below ? anchorY : anchorY - h;
      return Path()
        ..moveTo(cx, tipY)
        ..lineTo(cx - hw, baseY)
        ..lineTo(cx + hw, baseY)
        ..close();
    case BillboardCategory.amplitude:
      final cy = below ? anchorY + r : anchorY - r;
      return Path()
        ..moveTo(cx, cy - r)
        ..lineTo(cx + r, cy)
        ..lineTo(cx, cy + r)
        ..lineTo(cx - r, cy)
        ..close();
    case BillboardCategory.turnover:
      final cr = r * 0.8;
      final cy = below ? anchorY + cr : anchorY - cr;
      return Path()
        ..addOval(Rect.fromCircle(center: Offset(cx, cy), radius: cr));
    case BillboardCategory.other:
      final top = below ? anchorY : anchorY - h;
      return Path()..addRect(Rect.fromLTWH(cx - r * 0.8, top, r * 1.6, h));
  }
}

/// 同步读 CSV 并按路径+修改时间缓存（绘制热路径不反复读盘）。
abstract final class CrawlerBillboardStore {
  static String? _path;
  static int _mtimeMs = -1;
  static List<BillboardRow> _rows = const [];

  static List<BillboardRow> load(String dataRoot, String code) {
    if (dataRoot.isEmpty || code.isEmpty) return const [];
    final sep = Platform.pathSeparator;
    final path = '$dataRoot${sep}crawler$sep$code${sep}billboard.csv';
    final f = File(path);
    if (!f.existsSync()) return const [];
    final mtime = f.lastModifiedSync().millisecondsSinceEpoch;
    if (_path == path && _mtimeMs == mtime) return _rows;
    try {
      _rows = parseBillboardCsv(f.readAsStringSync());
    } catch (_) {
      _rows = const [];
    }
    _path = path;
    _mtimeMs = mtime;
    return _rows;
  }
}
