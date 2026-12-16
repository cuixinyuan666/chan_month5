import 'dart:io';
import 'dart:ui' show Color;

/// 百度价位（爬虫指标一期）：支撑/压力（短期100柱/长期500柱）+ 多空止损。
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
  // 绘制顺序：短期实线在下、长期实心点线居中、止损空心点线在上，
  // 同值重叠（如长短期支撑同价）时上层点线仍可见。
  out.sort((a, b) {
    final c = a.startBarIdx.compareTo(b.startBarIdx);
    return c != 0 ? c : a.field.index.compareTo(b.field.index);
  });
  return out;
}

/// 当前步图例数值：当步 K 恰好对齐到某组快照时返回该组数值；
/// 当步无数据返回空（图例只显名称，不拿旧组数值误导）。
Map<BaiduLevelField, double> baiduLevelValuesAtBar(
    List<BaiduLevelRow> rows, List<DateTime> barDates, int stepBarIdx) {
  if (stepBarIdx < 0 || stepBarIdx >= barDates.length) return const {};
  BaiduLevelRow? cur;
  for (final r in rows) {
    final i = barDates.indexWhere((d) => !d.isBefore(r.effectiveDate));
    if (i == stepBarIdx) cur = r;
  }
  if (cur == null) return const {};
  return {
    for (final f in BaiduLevelField.values)
      if (cur.valueOf(f) != null) f: cur.valueOf(f)!,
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

/// 百度价位线型：实线=短期、实心点线=长期、空心点线=止损。
enum BaiduLinePattern { solid, solidDot, hollowDot }

/// 六条线的颜色与线型（图例与主图绘制共用一份，避免两处不一致）。
/// 颜色长短拉开：短期支撑亮绿/长期支撑深青蓝绿、短期压力亮红/
/// 长期压力品红；止损多头橙黄、空头深紫。
/// 每组只画一根K槽位，点距加密，单槽内也能看出线型。
abstract final class BaiduLevelStyle {
  /// 同值重叠可见性（2026-12-17 验收）：短期实线须比长期实心点直径
  /// 更粗，点画在实线之上时上下仍露出短期色边、点间露出实线；
  /// 旧参数实线2.0/点直径3.6/点距4.6 会把短期支撑几乎盖满。
  static const double solidStrokeWidth = 3.4;
  static const double solidDotRadius = 1.6;
  static const double solidDotStep = 5.4;
  static Color colorOf(BaiduLevelField f) => switch (f) {
        BaiduLevelField.shortSupport => const Color(0xFF00C853),
        BaiduLevelField.shortResistance => const Color(0xFFFF1744),
        BaiduLevelField.longSupport => const Color(0xFF00838F),
        BaiduLevelField.longResistance => const Color(0xFFC51162),
        BaiduLevelField.stopLossBull => const Color(0xFFFF6D00),
        BaiduLevelField.stopLossBear => const Color(0xFF6200EA),
      };

  static BaiduLinePattern patternOf(BaiduLevelField f) => switch (f) {
        BaiduLevelField.shortSupport ||
        BaiduLevelField.shortResistance =>
          BaiduLinePattern.solid,
        BaiduLevelField.longSupport ||
        BaiduLevelField.longResistance =>
          BaiduLinePattern.solidDot,
        BaiduLevelField.stopLossBull ||
        BaiduLevelField.stopLossBear =>
          BaiduLinePattern.hollowDot,
      };
}
