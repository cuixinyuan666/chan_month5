import 'dart:io';
import 'dart:ui' show Color, Offset, Path, Rect;

/// 百度（爬虫指标）：母类下含短期支撑/短期压力/长期支撑/长期压力/多头止损/空头止损六项，
/// 支撑/压力（短期100柱/长期500柱）+ 多空止损。
///
/// 数据文件：`<dataRoot>/crawler/<code>/baidu_levels.csv`，
/// 由 CHAN_RUST/scripts/export_crawler_levels.py 从 pachong 库导出。
///
/// 防未来（硬规则）：CSV 的 effective_date = crawl_date + 1 自然日（导出时写死）。
/// 有数据才画（用户 2026-12-17 明确）：每组快照只画它对齐到的那一根 K
/// （日期 >= effective_date 的第一根）的槽位宽度；无快照的 K 不画、
/// 不连线、不阶梯延伸。每日有爬取时相邻槽位自然相接，空档处断开。
/// 步进未到该根 K 的组不显示，爬到的数据绝不出现在爬取日及以前。
class BaiduLevelRow {
  final DateTime effectiveDate;
  final DateTime crawlDate;
  final double? shortSupport;
  final double? shortResistance;
  final double? longSupport;
  final double? longResistance;
  final double? stopLossBull;
  final double? stopLossBear;

  const BaiduLevelRow({
    required this.effectiveDate,
    required this.crawlDate,
    this.shortSupport,
    this.shortResistance,
    this.longSupport,
    this.longResistance,
    this.stopLossBull,
    this.stopLossBear,
  });

  double? valueOf(BaiduLevelField f) => switch (f) {
        BaiduLevelField.shortSupport => shortSupport,
        BaiduLevelField.shortResistance => shortResistance,
        BaiduLevelField.longSupport => longSupport,
        BaiduLevelField.longResistance => longResistance,
        BaiduLevelField.stopLossBull => stopLossBull,
        BaiduLevelField.stopLossBear => stopLossBear,
      };
}

enum BaiduLevelField {
  shortSupport('短期支撑'),
  shortResistance('短期压力'),
  longSupport('长期支撑'),
  longResistance('长期压力'),
  stopLossBull('多头止损'),
  stopLossBear('空头止损');

  const BaiduLevelField(this.label);
  final String label;
}

/// 一条线段：只占对齐到的那一根 K 的槽位（startBarIdx == endBarIdx）。
class BaiduLevelSegment {
  final BaiduLevelField field;
  final int startBarIdx;
  final int endBarIdx;
  final double price;
  const BaiduLevelSegment(this.field, this.startBarIdx, this.endBarIdx, this.price);
}

List<BaiduLevelRow> parseBaiduLevelsCsv(String text) {
  final lines = text.split('\n').map((e) => e.trim()).where((e) => e.isNotEmpty);
  final out = <BaiduLevelRow>[];
  var header = true;
  for (final line in lines) {
    if (header) {
      header = false;
      continue;
    }
    final c = line.split(',');
    if (c.length < 8) continue;
    final eff = DateTime.tryParse(c[0].trim());
    final crawl = DateTime.tryParse(c[1].trim());
    if (eff == null || crawl == null) continue;
    double? num(int i) {
      final v = double.tryParse(c[i].trim());
      return (v == null || v <= 0) ? null : v;
    }

    out.add(BaiduLevelRow(
      effectiveDate: eff,
      crawlDate: crawl,
      shortSupport: num(2),
      shortResistance: num(3),
      longSupport: num(4),
      longResistance: num(5),
      stopLossBull: num(6),
      stopLossBear: num(7),
    ));
  }
  out.sort((a, b) => a.effectiveDate.compareTo(b.effectiveDate));
  return out;
}

/// 把价位组对齐到 K 线日期序列，生成单槽线段。
///
/// [barDates] 与 bars 同序（每根 K 的日期，取日粒度）。
/// 每组只画对齐到的第一根 K（日期 >= effective_date）的槽位；
/// 无数据的 K 不生成线段，禁止跨空档连线/阶梯延伸。
/// [stepBarIdx] 步进当步下标：对齐根 > 当步的组不生成（防未来）。
/// 多组对齐到同一根 K（如周末连爬）只保留最后一组。
List<BaiduLevelSegment> baiduLevelSegments({
  required List<BaiduLevelRow> rows,
  required List<DateTime> barDates,
  required int stepBarIdx,
}) {
  if (rows.isEmpty || barDates.isEmpty) return const [];
  final lastVisible = stepBarIdx < 0
      ? barDates.length - 1
      : (stepBarIdx > barDates.length - 1 ? barDates.length - 1 : stepBarIdx);
  final byBar = <int, BaiduLevelRow>{};
  for (final r in rows) {
    final i = barDates.indexWhere((d) => !d.isBefore(r.effectiveDate));
    if (i < 0 || i > lastVisible) continue;
    byBar[i] = r; // 同槽后组覆盖先组
  }
  final out = <BaiduLevelSegment>[];
  for (final e in byBar.entries) {
    for (final f in BaiduLevelField.values) {
      final v = e.value.valueOf(f);
      if (v == null) continue;
      out.add(BaiduLevelSegment(f, e.key, e.key, v));
    }
  }
  // 绘制顺序：短期三角、长期菱形、止损空心点依次叠画；
  // 同值重合靠槽内水平分列错位（见 baiduMarkerLayout），互不遮挡。
  out.sort((a, b) {
    final c = a.startBarIdx.compareTo(b.startBarIdx);
    return c != 0 ? c : a.field.index.compareTo(b.field.index);
  });
  return out;
}

/// 当前读数（2026-12-17 修正）：取当前步及之前最近一组已生效快照的数值，
/// 不再只在「步进恰好停在快照对齐根」那一步才给值（那会让绝大多数步只剩名称、缺数值）。
/// 防未来不变：只认对齐根 <= 当步的快照，未到生效日的组不取。
Map<BaiduLevelField, double> baiduLevelValuesAtBar(
    List<BaiduLevelRow> rows, List<DateTime> barDates, int stepBarIdx) {
  if (stepBarIdx < 0 || barDates.isEmpty) return const {};
  final last = stepBarIdx > barDates.length - 1 ? barDates.length - 1 : stepBarIdx;
  BaiduLevelRow? cur;
  for (final r in rows) {
    final i = barDates.indexWhere((d) => !d.isBefore(r.effectiveDate));
    if (i < 0) continue;
    if (i <= last) cur = r; // rows 已按生效日升序：更晚生效的覆盖更早的
  }
  if (cur == null) return const {};
  return {
    for (final f in BaiduLevelField.values)
      if (cur.valueOf(f) != null) f: cur.valueOf(f)!,
  };
}

/// 指标栏读数文本（2026-12-17 用户明确：数值不进顶栏图例，改在指标栏对应指标名后显示）：
/// 与 [baiduLevelValuesAtBar] 同源（当前步及之前最近一组已生效快照），统一保留两位小数。
Map<BaiduLevelField, String> baiduLevelValueTextsAtBar(
  List<BaiduLevelRow> rows,
  List<DateTime> barDates,
  int stepBarIdx, {
  int fractionDigits = 2,
}) {
  final values = baiduLevelValuesAtBar(rows, barDates, stepBarIdx);
  if (values.isEmpty) return const {};
  return {
    for (final e in values.entries)
      e.key: e.value.toStringAsFixed(fractionDigits),
  };
}

/// 同步读 CSV 并按路径+修改时间缓存（绘制热路径不反复读盘）。
abstract final class CrawlerLevelsStore {
  static String? _path;
  static int _mtimeMs = -1;
  static List<BaiduLevelRow> _rows = const [];

  static List<BaiduLevelRow> load(String dataRoot, String code) {
    if (dataRoot.isEmpty || code.isEmpty) return const [];
    final sep = Platform.pathSeparator;
    final path = '$dataRoot${sep}crawler$sep$code${sep}baidu_levels.csv';
    final f = File(path);
    if (!f.existsSync()) return const [];
    final mtime = f.lastModifiedSync().millisecondsSinceEpoch;
    if (_path == path && _mtimeMs == mtime) return _rows;
    try {
      _rows = parseBaiduLevelsCsv(f.readAsStringSync());
    } catch (_) {
      _rows = const [];
    }
    _path = path;
    _mtimeMs = mtime;
    return _rows;
  }
}

/// 百度母类标记样式（2026-12-17 用户改版）：
/// 空心三角 = 短期（支撑朝上、压力朝下）；
/// 空心菱形（正方形旋转 45°）= 长期；
/// 空心点 = 止损。
enum BaiduLinePattern { hollowTriangle, hollowDiamond, hollowDot }

/// 六项统一配色（2026-12-17 用户明确 · 覆盖原先六色互异）：
/// 支撑侧（短期支撑 / 长期支撑 / 多头止损）= 红；
/// 压力侧（短期压力 / 长期压力 / 空头止损）= 绿。
/// 短期/长期/止损仍靠标记形状区分（空心三角 / 空心菱形 / 空心点）。
/// 图例与主图绘制共用一份，避免两处不一致。
abstract final class BaiduLevelStyle {
  /// 标记外接半径（px）：三角/菱形同档，止损空心点小一档；
  /// 同价多标记分列时按槽宽再收缩（见 [baiduMarkerLayout]）。
  static const double markerRadius = 4.6;
  static const double hollowDotRadius = 2.6;
  static const double markerStrokeWidth = 1.5;

  /// 支撑侧统一红（原短期压力亮红）。
  static const Color supportColor = Color(0xFFFF1744);

  /// 压力侧统一绿（原短期支撑亮绿）。
  static const Color resistanceColor = Color(0xFF00C853);

  static Color colorOf(BaiduLevelField f) => switch (f) {
        BaiduLevelField.shortSupport ||
        BaiduLevelField.longSupport ||
        BaiduLevelField.stopLossBull =>
          supportColor,
        BaiduLevelField.shortResistance ||
        BaiduLevelField.longResistance ||
        BaiduLevelField.stopLossBear =>
          resistanceColor,
      };

  static BaiduLinePattern patternOf(BaiduLevelField f) => switch (f) {
        BaiduLevelField.shortSupport ||
        BaiduLevelField.shortResistance =>
          BaiduLinePattern.hollowTriangle,
        BaiduLevelField.longSupport ||
        BaiduLevelField.longResistance =>
          BaiduLinePattern.hollowDiamond,
        BaiduLevelField.stopLossBull ||
        BaiduLevelField.stopLossBear =>
          BaiduLinePattern.hollowDot,
      };

  /// 方向：支撑类朝上（三角尖端朝上 / 菱形取上顶点）、压力类朝下
  /// （三角尖端朝下 / 菱形取下顶点）。止损空心点不分向。
  /// 顶点对齐价位：主图与图例都按这个顶点贴住价位线，不按图形中心对齐。
  static bool pointsUp(BaiduLevelField f) =>
      f == BaiduLevelField.shortSupport ||
      f == BaiduLevelField.longSupport ||
      f == BaiduLevelField.stopLossBull;
}

/// 标记图形（主图与图例共用同一套顶点口径，2026-12-17 用户明确）：
/// - 三角：支撑尖端朝上、**上顶点**落在价位线 [priceY] 上（图形在价位线下方）；
///   压力尖端朝下、**下顶点**落在价位线 [priceY] 上（图形在价位线上方）；
/// - 菱形（正方形旋转 45°）：支撑取**上顶点**、压力取**下顶点**对齐价位线；
/// - 止损空心点：圆心落在价位线上。
Path baiduMarkerPath(BaiduLevelField field, double cx, double priceY, double r) {
  switch (BaiduLevelStyle.patternOf(field)) {
    case BaiduLinePattern.hollowTriangle:
      final path = Path();
      if (BaiduLevelStyle.pointsUp(field)) {
        path
          ..moveTo(cx, priceY)
          ..lineTo(cx - r * 0.9, priceY + r * 1.75)
          ..lineTo(cx + r * 0.9, priceY + r * 1.75)
          ..close();
      } else {
        path
          ..moveTo(cx, priceY)
          ..lineTo(cx - r * 0.9, priceY - r * 1.75)
          ..lineTo(cx + r * 0.9, priceY - r * 1.75)
          ..close();
      }
      return path;
    case BaiduLinePattern.hollowDiamond:
      final cy = BaiduLevelStyle.pointsUp(field) ? priceY + r : priceY - r;
      return Path()
        ..moveTo(cx, cy - r)
        ..lineTo(cx + r, cy)
        ..lineTo(cx, cy + r)
        ..lineTo(cx - r, cy)
        ..close();
    case BaiduLinePattern.hollowDot:
      return Path()
        ..addOval(Rect.fromCircle(center: Offset(cx, priceY), radius: r));
  }
}

/// 标记图形从对齐顶点向一侧伸出的半高（图例小样居中摆放用）：
/// 三角 = 0.875r，菱形 = r，空心点 = 0。
double baiduMarkerGlyphHalfHeight(BaiduLevelField field, double r) {
  switch (BaiduLevelStyle.patternOf(field)) {
    case BaiduLinePattern.hollowTriangle:
      return r * 0.875;
    case BaiduLinePattern.hollowDiamond:
      return r;
    case BaiduLinePattern.hollowDot:
      return 0;
  }
}

/// 一个标记在槽位内的布局：[centerFraction] 为槽宽比例（0..1），
/// [radius] 为外接半径 px。
class BaiduMarkerLayout {
  final BaiduLevelSegment segment;
  final double centerFraction;
  final double radius;
  const BaiduMarkerLayout(this.segment, this.centerFraction, this.radius);
}

/// 同价重合错位：同一根 K、同一价位的多个标记在槽位内水平分列，
/// 互不遮挡；单标记居中。标记半径随分列数与槽宽收缩，
/// 保证相邻标记中心距 >= 两半径之和的 0.8 倍（轮廓可辨、不糊成一团）。
List<BaiduMarkerLayout> baiduMarkerLayout(
  List<BaiduLevelSegment> segs,
  double slotW, {
  double Function(int barIdx)? slotWAt,
}) {
  final groups = <String, List<BaiduLevelSegment>>{};
  for (final seg in segs) {
    final key = '${seg.startBarIdx}|${seg.price.toStringAsFixed(4)}';
    groups.putIfAbsent(key, () => []).add(seg);
  }
  final out = <BaiduMarkerLayout>[];
  for (final g in groups.values) {
    g.sort((a, b) => a.field.index.compareTo(b.field.index));
    final n = g.length;
    // 共享列布局：该根 K 若同时有其它类标记，本类只占分给它的列宽。
    final w = slotWAt?.call(g.first.startBarIdx) ?? slotW;
    for (var i = 0; i < n; i++) {
      final base = BaiduLevelStyle.patternOf(g[i].field) ==
              BaiduLinePattern.hollowDot
          ? BaiduLevelStyle.hollowDotRadius
          : BaiduLevelStyle.markerRadius;
      // 分列中心距 = w/(n)；半径上限取中心距的 0.62 倍，
      // 相邻轮廓可轻微交叠但中心与形状各自可辨。
      final cap = n == 1 ? base : (w / n) * 0.62;
      final r = base < cap ? base : (cap < 2.2 ? 2.2 : cap);
      out.add(BaiduMarkerLayout(g[i], (i + 0.5) / n, r));
    }
  }
  out.sort((a, b) {
    final c = a.segment.startBarIdx.compareTo(b.segment.startBarIdx);
    return c != 0
        ? c
        : a.segment.field.index.compareTo(b.segment.field.index);
  });
  return out;
}
