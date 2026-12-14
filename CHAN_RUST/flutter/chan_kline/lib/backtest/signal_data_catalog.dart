import '../models/trend_model_config.dart';
import 'buy_n_var.dart';
import 'divergence_relation.dart';
import 'structure_object.dart';
import 'trade_clock.dart';

/// 可交易条件变量目录（阶段0）。
///
/// 现有计算结果 → 可交易变量契约 → 以后才是表达式 → 策略信号。
/// 图上能显示 ≠ 能拿来做买卖条件。比较/穿越必须先过同层同钟编译门禁。

/// 变量落在哪一类面板（给以后条件搭积木用）。
enum TradePanel {
  /// 原始/虚拟 K 的开高低收量
  raw,
  /// 主图指标（布林等同中枢号）
  main,
  /// 副图指标（本阶段只盘点）
  sub,
  /// 缠论结构（中枢/买卖点等，本阶段只盘点）
  structure,
}

enum TradeValueType {
  numeric,
  boolean,
  event,
  enumeration,
  /// 结构对象上的数值投影（如确认中枢 HIGH）
  objectProjection,
  /// 结构关系上的数值投影（如背驰 RATIO）
  relationProjection,
}

/// 能进比较 / CROSS 的「有大小的数」。事件、枚举、整个对象/关系不行。
bool isNumericComparableType(TradeValueType t) =>
    t == TradeValueType.numeric ||
    t == TradeValueType.objectProjection ||
    t == TradeValueType.relationProjection;

/// 已登记可进公式 / 只盘点不进公式。
enum TradeReadiness {
  registered,
  inventoryOnly,
}

/// 一条可交易（或仅盘点）变量的契约。
class TradeVariableDef {
  /// 稳定键，例如 RAW.K0.CLOSE、MAIN.K1.BOLL.DOWN
  final String variableId;
  /// 给人看的名字（白话）
  final String displayName;
  final TradePanel panel;
  /// 显示层 K0/K1/…；盘点模板可为 null
  final int? displayKn;
  final TradeClockFamily clockFamily;
  /// 条件只能在这根钟上算；K1+ 布林/收盘是虚拟K样本，不是铺平后的K0阶梯
  final TradeEvalClock? evalClock;
  /// 给人看时铺到哪（Kn 数学指标铺成 K0 格子）
  final TradePlotClock? plotClock;
  final TradeValueType valueType;
  final TradeReadiness readiness;
  /// 内部：从哪份现有数据读（不另起炉灶）
  final String source;
  final String unit;
  /// 取值是否禁止用未来 K
  final bool futureSafe;
  /// 何时才有数（白话）
  final String availabilityNote;
  /// 只盘点时：为什么还不能进公式
  final String? blockedReason;
  /// 盘点模板里的 `{n}` 层号占位
  final String? idPattern;
  /// 选择器分组键：ohlc / boll / macd / rsi / kdj / volume
  final String groupKey;
  final String groupLabel;
  /// 组内字段短名：DIF / 中轨 / 收
  final String fieldLabel;
  /// 给人看的来源说明（诊断面板）
  final String description;
  /// 寻优枚举：可作买条件的事件（仅 [TradeValueType.event]）。
  final bool searchEventBuyPool;
  /// 寻优枚举：可作卖条件的事件（仅 [TradeValueType.event]）。
  final bool searchEventSellPool;

  const TradeVariableDef({
    required this.variableId,
    required this.displayName,
    required this.panel,
    required this.displayKn,
    required this.clockFamily,
    this.evalClock,
    this.plotClock,
    required this.valueType,
    required this.readiness,
    required this.source,
    required this.unit,
    required this.futureSafe,
    required this.availabilityNote,
    this.blockedReason,
    this.idPattern,
    this.groupKey = '',
    this.groupLabel = '',
    this.fieldLabel = '',
    this.description = '',
    this.searchEventBuyPool = false,
    this.searchEventSellPool = false,
  });

  bool get expressionReady => readiness == TradeReadiness.registered;

  /// 盘点模板是否盖住具体 id（如 SUB.K{n}.BUY1 盖 SUB.K2.BUY1）。
  bool matchesId(String id) {
    if (variableId == id) return true;
    final p = idPattern;
    if (p == null || p.isEmpty) return false;
    final escaped = p.split('{n}').map(RegExp.escape).join(r'\d+');
    return RegExp('^$escaped\$').hasMatch(id);
  }
}

String rawOhlcId(int kn, String field) => 'RAW.K$kn.${field.toUpperCase()}';

String bollBandId(int kn, String band) =>
    'MAIN.K$kn.BOLL.${band.toUpperCase()}';

String donchianBandId(int kn, String band) =>
    'MAIN.K$kn.DONCHIAN.${band.toUpperCase()}';

String macdFieldId(int kn, String field) =>
    'SUB.K$kn.MACD.${field.toUpperCase()}';

String rsiValueId(int kn) => 'SUB.K$kn.RSI.VALUE';

String kdjFieldId(int kn, String field) =>
    'SUB.K$kn.KDJ.${field.toUpperCase()}';

String k0VolumeId() => 'RAW.K0.VOLUME';

String k0TickCountId() => 'RAW.K0.TICK_COUNT';

String maVarId(int kn, int period) => 'MAIN.K$kn.MA.$period';

String regressVarId(int kn, String band) =>
    'MAIN.K$kn.REGRESS.${band.toUpperCase()}';

String demarkCompleteId(int kn, {required bool buy}) =>
    buy ? 'MAIN.K$kn.DEMARK.COMPLETE_BUY' : 'MAIN.K$kn.DEMARK.COMPLETE_SELL';

String fractalJudgmentId(int kn) => 'SUB.K$kn.FRACTAL_JUDGMENT';

/// 分型判断方向符号：顶分型=+1，底分型=-1（脉冲，仅分型当根有值）。
String fractalJudgmentSignId(int kn) => 'SUB.K$kn.FRACTAL_JUDGMENT.SIGN';

/// 分型确认方向符号：顶分型=+1，底分型=-1（脉冲，仅分型当根有值）。
String fractalConfirmSignId(int kn) => 'SUB.K$kn.FRACTAL_CONFIRM.SIGN';

String zsJudgmentId(int kn) => 'SUB.K$kn.ZS_JUDGMENT';

/// 中枢判断方向符号：抬高(升)=+1，下移(降)=-1（脉冲，仅判断当根有值）。
String zsJudgmentSignId(int kn) => 'SUB.K$kn.ZS_JUDGMENT.SIGN';

/// 中枢确认方向符号：抬高(升)=+1，下移(降)=-1（脉冲，仅确认当根有值）。
String zsConfirmSignId(int kn) => 'SUB.K$kn.ZS_CONFIRM.SIGN';

String zsActiveVarId(int kn, String field) =>
    'STRUCTURE.K$kn.ZS.ACTIVE.${field.toUpperCase()}';

String lineSlopeId(int kn) => 'SUB.K$kn.LINE_SLOPE';

String adjacentRatioId(int kn) => 'SUB.K$kn.ADJACENT_RATIO';

String stepRhythmId(int kn) => 'MAIN.K$kn.STEP_RHYTHM';

String knVolumeId(int kn) => kn <= 0 ? k0VolumeId() : 'SUB.K$kn.VOLUME';

String knTickCountId(int kn) =>
    kn <= 0 ? k0TickCountId() : 'SUB.K$kn.TICK_COUNT';

String trendLineVarId(int kn, String side) =>
    'MAIN.K$kn.TREND_LINE.${side.toUpperCase()}';

String fxTripleVarId(int kn) => 'MAIN.K$kn.FX_TRIPLE.PRICE';

String fxQuadVarId(int kn, String side) =>
    'MAIN.K$kn.FX_QUAD.${side.toUpperCase()}';

String fxChordTranslatedVarId(int kn) => 'MAIN.K$kn.FX_CHORD_TRANSLATED.PRICE';

String wnmrSegmentVarId(int kn, String side) =>
    'MAIN.K$kn.WNMR_SEGMENT.${side.toUpperCase()}';

String fxBottomSnugVarId(int kn) => 'MAIN.K$kn.FX_BOTTOM_SNUG.PRICE';

String fxTopSnugVarId(int kn) => 'MAIN.K$kn.FX_TOP_SNUG.PRICE';

/// 默认登记外侧 -1..-n / +1..+n（与 [PeakRankConfig.clampedMaxOuter] 默认 5 对齐）
const int kTradeChipPeakMaxRank = 5;

const int kTradeChipPeakMaxInBox = 3;

const _chipPeakDerivedFields = {'DIST', 'EXISTS', 'BS'};

/// SUB.K0.CHIP.PEAK / SUB.K0.CHIP.PEAK.M1 / SUB.K0.TICK.PEAK.P2
String chipPeakVarId({
  required String kind,
  required String token,
}) {
  final head = kind == 'tick' ? 'TICK' : 'CHIP';
  if (token.isEmpty) return 'SUB.K0.$head.PEAK';
  return 'SUB.K0.$head.PEAK.$token';
}

String chipPeakTokenOfSuffix(String suffix) {
  if (suffix.isEmpty) return '';
  if (suffix.startsWith('PURE')) return suffix;
  if (suffix.startsWith('-')) return 'M${suffix.substring(1)}';
  if (suffix.startsWith('+')) return 'P${suffix.substring(1)}';
  if (suffix.startsWith('IN')) return suffix;
  return suffix;
}

String chipPeakSuffixOfToken(String token) {
  if (token.isEmpty) return '';
  if (token.startsWith('PURE')) return token;
  if (token.startsWith('M')) return '-${token.substring(1)}';
  if (token.startsWith('P')) return '+${token.substring(1)}';
  if (token.startsWith('IN')) return token;
  return token;
}

String chipPeakFieldLabel(String suffix) {
  if (suffix.isEmpty) return '框内(同IN1)';
  if (suffix.startsWith('PURE')) return '纯${suffix.substring(4)}';
  if (suffix.startsWith('IN')) return '框内${suffix.substring(2)}';
  return suffix;
}

bool isChipPeakToken(String token) {
  if (token.isEmpty) return true;
  return RegExp(r'^(IN\d+|[MP]\d+|PURE\d+)$').hasMatch(token);
}

String chipPeakDerivedVarId({
  required String kind,
  required String token,
  required String field,
}) {
  final head = kind == 'tick' ? 'TICK' : 'CHIP';
  if (token.isEmpty) return 'SUB.K0.$head.PEAK.$field';
  return 'SUB.K0.$head.PEAK.$token.$field';
}

/// 峰价或衍生：field 为 DIST / EXISTS / BS 时表示衍生变量。
({int kn, String kind, String suffix, String? field})? parseChipPeakTradeVarId(
  String id,
) {
  final parts = canonicalizeTradeVarId(id).split('.');
  if (parts.length < 4 || parts[0] != 'SUB' || parts[3] != 'PEAK') {
    return null;
  }
  if (!parts[1].startsWith('K')) return null;
  final kn = int.tryParse(parts[1].substring(1));
  if (kn == null || kn < 0) return null;
  final head = parts[2];
  if (head != 'CHIP' && head != 'TICK') return null;
  final kind = head == 'TICK' ? 'tick' : 'chip';

  if (parts.length == 4) {
    return (kn: kn, kind: kind, suffix: '', field: null);
  }
  if (parts.length == 5) {
    final tail = parts[4];
    if (_chipPeakDerivedFields.contains(tail)) {
      return (kn: kn, kind: kind, suffix: '', field: tail);
    }
    if (!isChipPeakToken(tail)) return null;
    return (
      kn: kn,
      kind: kind,
      suffix: chipPeakSuffixOfToken(tail),
      field: null,
    );
  }
  if (parts.length == 6) {
    final token = parts[4];
    final field = parts[5];
    if (!_chipPeakDerivedFields.contains(field) || !isChipPeakToken(token)) {
      return null;
    }
    return (
      kn: kn,
      kind: kind,
      suffix: chipPeakSuffixOfToken(token),
      field: field,
    );
  }
  return null;
}

/// SUB.K0.CHIP.PEAK.M1 → kn=0, kind=chip, suffix=-1（仅峰价，不含衍生）
({int kn, String kind, String suffix})? parseChipPeakVarId(String id) {
  final p = parseChipPeakTradeVarId(id);
  if (p == null || p.field != null) return null;
  return (kn: p.kn, kind: p.kind, suffix: p.suffix);
}

/// MAIN.K1.MA.5
({int kn, int period})? parseMaVarId(String id) {
  final parts = canonicalizeTradeVarId(id).split('.');
  if (parts.length != 4 || parts[0] != 'MAIN') return null;
  if (!parts[1].startsWith('K') || parts[2] != 'MA') return null;
  final kn = int.tryParse(parts[1].substring(1));
  final period = int.tryParse(parts[3]);
  if (kn == null || kn < 0 || period == null || period < 1) return null;
  return (kn: kn, period: period);
}

/// MAIN.K1.REGRESS.MID / .UP / .DOWN
({int kn, String band})? parseRegressVarId(String id) {
  final parts = canonicalizeTradeVarId(id).split('.');
  if (parts.length != 4 || parts[0] != 'MAIN') return null;
  if (!parts[1].startsWith('K') || parts[2] != 'REGRESS') return null;
  final kn = int.tryParse(parts[1].substring(1));
  final band = parts[3];
  if (kn == null || kn < 0) return null;
  if (band != 'MID' && band != 'UP' && band != 'DOWN') return null;
  return (kn: kn, band: band);
}

/// 把已登记 id 换到另一层。
/// 同名 id 没有（K1 成交量≠RAW.K1.VOLUME）时，按组名+字段名找对应项（K1成交量↔K0成交量）；再没有才退回收盘。
String remapRegisteredVarId(String variableId, int newKn, {int maxKn = 8}) {
  final canonical = canonicalizeTradeVarId(variableId);
  final parts = canonical.split('.');
  if (parts.length < 3 || !parts[1].startsWith('K')) {
    return rawOhlcId(newKn, 'CLOSE');
  }
  parts[1] = 'K$newKn';
  final next = parts.join('.');
  final def = lookupTradeVariable(next, maxKn: maxKn);
  if (def != null && def.expressionReady) return next;
  final src = lookupTradeVariable(canonical, maxKn: maxKn);
  if (src != null && src.groupKey.isNotEmpty) {
    for (final v in buildRegisteredTradeVariables(maxKn)) {
      if (v.displayKn == newKn &&
          v.expressionReady &&
          v.groupKey == src.groupKey &&
          v.fieldLabel == src.fieldLabel) {
        return v.variableId;
      }
    }
  }
  return rawOhlcId(newKn, 'CLOSE');
}

int? knFromVariableId(String variableId) {
  final parts = canonicalizeTradeVarId(variableId).split('.');
  if (parts.length < 2 || !parts[1].startsWith('K')) return null;
  return int.tryParse(parts[1].substring(1));
}

/// 某一层里、已进公式的变量，按登记顺序分组（选择器只用这份，不写死指标名）。
class TradeVarGroupSpec {
  final String key;
  final String label;
  final TradePanel panel;
  final List<TradeVariableDef> fields;

  const TradeVarGroupSpec({
    required this.key,
    required this.label,
    required this.panel,
    required this.fields,
  });
}

List<TradeVarGroupSpec> groupedRegisteredVars(int kn, int maxKn) {
  final vars = buildRegisteredTradeVariables(maxKn)
      .where((v) => v.displayKn == kn && v.expressionReady)
      .toList();
  final order = <String>[];
  final map = <String, List<TradeVariableDef>>{};
  for (final v in vars) {
    final g = v.groupKey.isEmpty ? v.panel.name : v.groupKey;
    map.putIfAbsent(g, () {
      order.add(g);
      return <TradeVariableDef>[];
    });
    map[g]!.add(v);
  }
  return [
    for (final g in order)
      TradeVarGroupSpec(
        key: g,
        label: map[g]!.first.groupLabel.isEmpty ? g : map[g]!.first.groupLabel,
        panel: map[g]!.first.panel,
        fields: map[g]!,
      ),
  ];
}

/// 陈浩筹码回测变量。只登记 K0，和画面同一套现算。
List<TradeVariableDef> _chenhaoTradeDefs() {
  const note =
      '只挂 K0。走到这根原始 K 时用当根及以前现算；算不出来为不可用。不进冻结仓。';
  const source = 'ChenhaoSeriesCache，与图上成本均线/筹码副图同一套现算';

  TradeVariableDef one({
    required String id,
    required String name,
    required TradePanel panel,
    required String groupKey,
    required String groupLabel,
    required String field,
    required String unit,
    required String description,
  }) {
    return TradeVariableDef(
      variableId: id,
      displayName: name,
      panel: panel,
      displayKn: 0,
      clockFamily: TradeClockFamily.zsMath,
      evalClock: TradeEvalClock.k0Bar,
      plotClock: TradePlotClock.k0Bar,
      valueType: TradeValueType.numeric,
      readiness: TradeReadiness.registered,
      source: source,
      unit: unit,
      futureSafe: true,
      availabilityNote: note,
      groupKey: groupKey,
      groupLabel: groupLabel,
      fieldLabel: field,
      description: description,
    );
  }

  return [
    one(
      id: 'MAIN.K0.CYC.5',
      name: 'K0成本均线5',
      panel: TradePanel.main,
      groupKey: 'cyc',
      groupLabel: '成本均线',
      field: '5',
      unit: 'price',
      description: '5 根量价加权成本。有额有量用额/量，否则用 (高+低+收)/3。不是收盘价均线。',
    ),
    one(
      id: 'MAIN.K0.CYC.13',
      name: 'K0成本均线13',
      panel: TradePanel.main,
      groupKey: 'cyc',
      groupLabel: '成本均线',
      field: '13',
      unit: 'price',
      description: '13 根量价加权成本。口径同成本均线5。',
    ),
    one(
      id: 'MAIN.K0.CYC.34',
      name: 'K0成本均线34',
      panel: TradePanel.main,
      groupKey: 'cyc',
      groupLabel: '成本均线',
      field: '34',
      unit: 'price',
      description: '34 根量价加权成本。口径同成本均线5。',
    ),
    one(
      id: 'MAIN.K0.CYC.INF',
      name: 'K0成本均线无穷',
      panel: TradePanel.main,
      groupKey: 'cyc',
      groupLabel: '成本均线',
      field: '无穷',
      unit: 'price',
      description: '无穷成本递推。没有流通股本，换手用当根量除以近一年成交量之和。',
    ),
    one(
      id: 'SUB.K0.CYS.5',
      name: 'K0市场盈亏5',
      panel: TradePanel.sub,
      groupKey: 'cys',
      groupLabel: '市场盈亏',
      field: '5',
      unit: 'ratio',
      description: '(收盘-成本均线5)/成本均线5。',
    ),
    one(
      id: 'SUB.K0.CYS.13',
      name: 'K0市场盈亏13',
      panel: TradePanel.sub,
      groupKey: 'cys',
      groupLabel: '市场盈亏',
      field: '13',
      unit: 'ratio',
      description: '(收盘-成本均线13)/成本均线13。',
    ),
    one(
      id: 'SUB.K0.CYS.34',
      name: 'K0市场盈亏34',
      panel: TradePanel.sub,
      groupKey: 'cys',
      groupLabel: '市场盈亏',
      field: '34',
      unit: 'ratio',
      description: '(收盘-成本均线34)/成本均线34。',
    ),
    one(
      id: 'SUB.K0.CYS.INF',
      name: 'K0市场盈亏无穷',
      panel: TradePanel.sub,
      groupKey: 'cys',
      groupLabel: '市场盈亏',
      field: '无穷',
      unit: 'ratio',
      description: '(收盘-无穷成本均线)/无穷成本均线。',
    ),
    one(
      id: 'SUB.K0.CYQ.CONC',
      name: 'K0筹码密集度',
      panel: TradePanel.sub,
      groupKey: 'cyq',
      groupLabel: '筹码密集度',
      field: '密集度',
      unit: 'ratio',
      description: '至今价格跨度里最密的两成宽度所装的筹码比例。主图不画横向直方图。',
    ),
    one(
      id: 'SUB.K0.CYQ.SHAPE',
      name: 'K0筹码形态',
      panel: TradePanel.sub,
      groupKey: 'cyq',
      groupLabel: '筹码密集度',
      field: '形态',
      unit: 'code',
      description: '0 发散、1 单峰低位、2 单峰高位、3 低位锁定、4 双峰。',
    ),
    one(
      id: 'SUB.K0.WINNER',
      name: 'K0获利盘',
      panel: TradePanel.sub,
      groupKey: 'chipSide',
      groupLabel: '获利套牢',
      field: '获利盘',
      unit: 'ratio',
      description: '现价以下的筹码占比。与套牢盘加起来为 1。',
    ),
    one(
      id: 'SUB.K0.TRAPPED',
      name: 'K0套牢盘',
      panel: TradePanel.sub,
      groupKey: 'chipSide',
      groupLabel: '获利套牢',
      field: '套牢盘',
      unit: 'ratio',
      description: '现价以上的筹码占比。与获利盘加起来为 1。',
    ),
    one(
      id: 'SUB.K0.CYQK.LEN',
      name: 'K0博弈K线长',
      panel: TradePanel.sub,
      groupKey: 'cyqk',
      groupLabel: '博弈K线',
      field: '线长',
      unit: 'score',
      description: '博弈K线坐标里的「收 - 开」，单位百分点（0～100）。书里天狐一号定式用 18～100。',
    ),
    one(
      id: 'SUB.K0.CYQK.ZONE',
      name: 'K0博弈K线区间',
      panel: TradePanel.sub,
      groupKey: 'cyqk',
      groupLabel: '博弈K线',
      field: '区间',
      unit: 'code',
      description: '1 穿过密区，-1 走在稀区，0 居中。',
    ),
    one(
      id: 'SUB.K0.CYQKBAR.O',
      name: 'K0博弈K线开',
      panel: TradePanel.sub,
      groupKey: 'cyqkBar',
      groupLabel: '博弈K线本体',
      field: '开',
      unit: 'ratio',
      description: '开盘价换成「该价位下方筹码占比」0～1。按前一根筹码分布算。',
    ),
    one(
      id: 'SUB.K0.CYQKBAR.H',
      name: 'K0博弈K线高',
      panel: TradePanel.sub,
      groupKey: 'cyqkBar',
      groupLabel: '博弈K线本体',
      field: '高',
      unit: 'ratio',
      description: '最高价换成「该价位下方筹码占比」0～1。',
    ),
    one(
      id: 'SUB.K0.CYQKBAR.L',
      name: 'K0博弈K线低',
      panel: TradePanel.sub,
      groupKey: 'cyqkBar',
      groupLabel: '博弈K线本体',
      field: '低',
      unit: 'ratio',
      description: '最低价换成「该价位下方筹码占比」0～1。',
    ),
    one(
      id: 'SUB.K0.CYQKBAR.C',
      name: 'K0博弈K线收',
      panel: TradePanel.sub,
      groupKey: 'cyqkBar',
      groupLabel: '博弈K线本体',
      field: '收',
      unit: 'ratio',
      description: '收盘价换成「该价位下方筹码占比」0～1。',
    ),
    one(
      id: 'SUB.K0.LFS',
      name: 'K0锁定因子',
      panel: TradePanel.sub,
      groupKey: 'lockFactor',
      groupLabel: '锁定因子',
      field: '锁定因子',
      unit: 'score',
      description: '近似，非原文算法。换手替身等于近 20 根均值时给 50，换手越小值越高，范围 0～100。',
    ),
    one(
      id: 'SUB.K0.ASR',
      name: 'K0活动筹码',
      panel: TradePanel.sub,
      groupKey: 'asr',
      groupLabel: '活动筹码',
      field: '活动筹码',
      unit: 'ratio',
      description: '收盘价上下各 10% 价格区间里的筹码占比。',
    ),
    one(
      id: 'SUB.K0.CKDP',
      name: 'K0相对价位',
      panel: TradePanel.sub,
      groupKey: 'ckd',
      groupLabel: '成本位置',
      field: '相对价位',
      unit: 'ratio',
      description: '现价在当前最低持仓成本与最高持仓成本之间的位置。',
    ),
    one(
      id: 'SUB.K0.CKDW',
      name: 'K0成本重心',
      panel: TradePanel.sub,
      groupKey: 'ckd',
      groupLabel: '成本位置',
      field: '成本重心',
      unit: 'ratio',
      description: '平均成本在最高、最低持仓成本之间的位置。',
    ),
    one(
      id: 'SUB.K0.CBW',
      name: 'K0成本带宽',
      panel: TradePanel.sub,
      groupKey: 'ckd',
      groupLabel: '成本位置',
      field: '成本带宽',
      unit: 'ratio',
      description: '最高持仓成本比最低持仓成本高出多少。',
    ),
    one(
      id: 'SUB.K0.RPY',
      name: 'K0年相对价位',
      panel: TradePanel.sub,
      groupKey: 'year',
      groupLabel: '年位置',
      field: '年相对价位',
      unit: 'ratio',
      description: '现价在近一年最高价、最低价之间的位置。一年按时间戳往回 365 天。',
    ),
    one(
      id: 'SUB.K0.MYP',
      name: 'K0最大年收益',
      panel: TradePanel.sub,
      groupKey: 'year',
      groupLabel: '年位置',
      field: '最大年收益',
      unit: 'ratio',
      description: '近似，非书中原文。(近一年最高-收盘)/收盘。一年按时间戳往回 365 天。',
    ),
    one(
      id: 'SUB.K0.SHIFT',
      name: 'K0下移法',
      panel: TradePanel.sub,
      groupKey: 'position',
      groupLabel: '仓位估计',
      field: '下移法',
      unit: 'ratio',
      description: '书里：从近期最高价下移两个半跌停板（约 25%）后，读该价以下的筹码量。这里按近一年最高价 ×0.75。',
    ),
    one(
      id: 'SUB.K0.FLAT',
      name: 'K0横盘法',
      panel: TradePanel.sub,
      groupKey: 'position',
      groupLabel: '仓位估计',
      field: '横盘法',
      unit: 'ratio',
      description: '书里：横盘两个月以上、振幅约 10%，读箱底以下的筹码量。这里近 40 根、振幅小于收盘 10%，取箱底以下筹码占比。',
    ),
    one(
      id: 'SUB.K0.NINETY3',
      name: 'K090比3',
      panel: TradePanel.sub,
      groupKey: 'ninety3',
      groupLabel: '90比3',
      field: '90比3',
      unit: 'flag',
      description: '书里：获利盘大于 90% 且换手率低于 3%。没有流通股本，换手用当根量 / 近一年成交量之和来代替。',
    ),
    one(
      id: 'SUB.K0.CYF13',
      name: 'K0浮筹率',
      panel: TradePanel.sub,
      groupKey: 'cyf',
      groupLabel: '浮筹率',
      field: '浮筹率',
      unit: 'score',
      description: '近似。CYF = 100 - 100/(1 + 换手线的 13 根 EMA)，换手替身 = 当根量 / 近一年量之和。原文只写「评价股票的活跃程度」，没有公式。',
    ),
  ];
}

/// 变量目录的进程级 memo（2026-10-09 · 寻优提速 T3）。
///
/// `buildRegisteredTradeVariables` 是**纯函数**（只依赖 maxKn），但每次调用都会
/// 重新 new 出上千个 `TradeVariableDef`（含 displayName 等字符串插值）再线性扫。
/// 寻优里 `lookupTradeVariable` 每候选被调用数次（编译期绑定 + 求值期取样本），
/// 开销可观。memo 后返回同一个不可变列表，口径零变化。
final Map<int, List<TradeVariableDef>> _registeredByMaxKn =
    <int, List<TradeVariableDef>>{};

/// [maxKn] 与图上 chartMaxKn 同口径：布林 0..maxKn；虚拟K收盘 1..maxKn。
List<TradeVariableDef> buildRegisteredTradeVariables(int maxKn) {
  final hi = maxKn < 0 ? 0 : maxKn;
  final memo = _registeredByMaxKn[hi];
  if (memo != null) return memo;
  final out = buildRegisteredTradeVariablesUncached(hi);
  // 返回不可变视图：调用方若原地 sort/append 会污染全局缓存。
  _registeredByMaxKn[hi] = List<TradeVariableDef>.unmodifiable(out);
  return _registeredByMaxKn[hi]!;
}

/// 未 memo 的原始构建（只由 [buildRegisteredTradeVariables] 调用）。
List<TradeVariableDef> buildRegisteredTradeVariablesUncached(int maxKn) {
  final hi = maxKn < 0 ? 0 : maxKn;
  final out = <TradeVariableDef>[];

  const ohlc = ['OPEN', 'HIGH', 'LOW', 'CLOSE'];
  const ohlcCn = {'OPEN': '开', 'HIGH': '高', 'LOW': '低', 'CLOSE': '收'};

  // K0 原生开高低收 + 成交量
  for (final f in ohlc) {
    out.add(TradeVariableDef(
      variableId: rawOhlcId(0, f),
      displayName: 'K0${ohlcCn[f]}',
      panel: TradePanel.raw,
      displayKn: 0,
      clockFamily: TradeClockFamily.zsMath,
      evalClock: TradeEvalClock.k0Bar,
      plotClock: TradePlotClock.k0Bar,
      valueType: TradeValueType.numeric,
      readiness: TradeReadiness.registered,
      source: '原生K线 bars[asOf]',
      unit: 'price',
      futureSafe: true,
      availabilityNote: '走到这根 K0 时即可读；没有这根则为不可用',
      groupKey: 'ohlc',
      groupLabel: '开高低收',
      fieldLabel: ohlcCn[f]!,
      description: '原生 K0 开高低收',
    ));
  }
  out.add(const TradeVariableDef(
    variableId: 'RAW.K0.VOLUME',
    displayName: 'K0成交量',
    panel: TradePanel.raw,
    displayKn: 0,
    clockFamily: TradeClockFamily.zsMath,
    evalClock: TradeEvalClock.k0Bar,
    plotClock: TradePlotClock.k0Bar,
    valueType: TradeValueType.numeric,
    readiness: TradeReadiness.registered,
    source: '原生K线 bars[asOf].volume',
    unit: 'volume',
    futureSafe: true,
    availabilityNote: '走到这根 K0 时即可读',
    groupKey: 'volume',
    groupLabel: '成交量',
    fieldLabel: '成交量',
      description: '只登记 K0 原生成交量；K1+ 成交量走 SUB.K{n}.VOLUME（铺平序列，按该层计算钟取样）',
    ));
  out.add(const TradeVariableDef(
    variableId: 'RAW.K0.TICK_COUNT',
    displayName: 'K0笔数',
    panel: TradePanel.raw,
    displayKn: 0,
    clockFamily: TradeClockFamily.zsMath,
    evalClock: TradeEvalClock.k0Bar,
    plotClock: TradePlotClock.k0Bar,
    valueType: TradeValueType.numeric,
    readiness: TradeReadiness.registered,
    source: '原生K线 bars[asOf] tick_count / chip_tick_bins',
    unit: 'count',
    futureSafe: true,
    availabilityNote: '走到这根 K0 时即可读；没有逐笔数据则为 0',
    groupKey: 'tickCount',
    groupLabel: '笔数',
    fieldLabel: '笔数',
    description: '只登记 K0 原生笔数；K1+ 走 SUB.K{n}.TICK_COUNT',
  ));

  // 陈浩筹码：只挂 K0。主图成本均线，其余在副图。与图上同一套现算。
  out.addAll(_chenhaoTradeDefs());

  // K0 筹码峰 / 笔数峰：价 + 距峰 / 有无(1/0) / 多空比
  for (final kind in ['chip', 'tick']) {
    out.add(_chipPeakDef(kind: kind, suffix: ''));
    for (var n = 1; n <= kTradeChipPeakMaxInBox; n++) {
      out.add(_chipPeakDef(kind: kind, suffix: 'IN$n'));
    }
    for (var n = 1; n <= kTradeChipPeakMaxRank; n++) {
      out.add(_chipPeakDef(kind: kind, suffix: '-$n'));
      out.add(_chipPeakDef(kind: kind, suffix: '+$n'));
    }
    final tokens = <String>[
      '',
      for (var n = 1; n <= kTradeChipPeakMaxInBox; n++) 'IN$n',
      for (var n = 1; n <= kTradeChipPeakMaxRank; n++) ...['M$n', 'P$n'],
    ];
    for (final token in tokens) {
      for (final field in _chipPeakDerivedFields) {
        out.add(_chipPeakDerivedDef(kind: kind, token: token, field: field));
      }
    }
  }

  // Kn≥1：虚拟K开高低收（与布林同一套钟；含动态段）
  for (var kn = 1; kn <= hi; kn++) {
    for (final f in ohlc) {
      out.add(TradeVariableDef(
        variableId: rawOhlcId(kn, f),
        displayName: 'K$kn${ohlcCn[f]}',
        panel: TradePanel.raw,
        displayKn: kn,
        clockFamily: TradeClockFamily.zsMath,
        evalClock: TradeEvalClock.knSample,
        plotClock: TradePlotClock.k0Bar,
        valueType: TradeValueType.numeric,
        readiness: TradeReadiness.registered,
        source: 'evalClock=虚拟K样本（冻段+动态段）；plotClock=铺到K0格子给人看',
        unit: 'price',
        futureSafe: true,
        availabilityNote: '该层还没有第一根虚拟K时为不可用；不读未来K',
        groupKey: 'ohlc',
        groupLabel: '开高低收',
        fieldLabel: ohlcCn[f]!,
        description: '虚拟K开高低收，条件只在样本右端跳',
      ));
    }
  }

  // 各层布林：与中枢同号，读冻结仓
  const bands = ['MID', 'UP', 'DOWN'];
  const bandCn = {'MID': '中轨', 'UP': '上轨', 'DOWN': '下轨'};
  for (var kn = 0; kn <= hi; kn++) {
    for (final b in bands) {
      out.add(TradeVariableDef(
        variableId: bollBandId(kn, b),
        displayName: 'K$kn布林${bandCn[b]}',
        panel: TradePanel.main,
        displayKn: kn,
        clockFamily: TradeClockFamily.zsMath,
        evalClock: evalClockForDisplayKn(kn),
        plotClock: TradePlotClock.k0Bar,
        valueType: TradeValueType.numeric,
        readiness: TradeReadiness.registered,
        source: 'MathSeriesFreezeStore.boll(kn)，与图上布林同一仓；CROSS 取 evalClock 样本点',
        unit: 'price',
        futureSafe: true,
        availabilityNote: '有第一个布林样本才有数；热身不足仍按图上布林出数，不另造前N根不可用',
        groupKey: 'boll',
        groupLabel: '布林',
        fieldLabel: bandCn[b]!,
        description: '读图上已冻住的布林格子，禁止现场另算',
      ));
    }
  }

  // 各层唐奇安通道：与布林同号，读冻结仓（UP=窗口最高价最大/MID/DOWN=窗口最低价最小）
  const donchBands = ['UP', 'MID', 'DOWN'];
  const donchBandCn = {'UP': '上轨', 'MID': '中轨', 'DOWN': '下轨'};
  for (var kn = 0; kn <= hi; kn++) {
    for (final b in donchBands) {
      out.add(TradeVariableDef(
        variableId: donchianBandId(kn, b),
        displayName: 'K$kn唐奇安${donchBandCn[b]}',
        panel: TradePanel.main,
        displayKn: kn,
        clockFamily: TradeClockFamily.zsMath,
        evalClock: evalClockForDisplayKn(kn),
        plotClock: TradePlotClock.k0Bar,
        valueType: TradeValueType.numeric,
        readiness: TradeReadiness.registered,
        source: 'MathSeriesFreezeStore.donchian(kn)，与图上唐奇安同一仓；CROSS 取 evalClock 样本点',
        unit: 'price',
        futureSafe: true,
        availabilityNote: '有第一个唐奇安样本才有数；热身不足仍按图上通道出数，不另造前N根不可用',
        groupKey: 'donchian',
        groupLabel: '唐奇安',
        fieldLabel: donchBandCn[b]!,
        description: '读图上已冻住的唐奇安格子，禁止现场另算；上轨=窗口内最高价最大，下轨=窗口内最低价最小',
      ));
    }
  }

  // 各层均线/回归通道：与布林同一冻结仓、同一套钟
  const meanPeriods = TrendModelConfig.defaultMeanPeriods;
  for (var kn = 0; kn <= hi; kn++) {
    for (final p in meanPeriods) {
      out.add(_maDef(kn, p));
    }
    for (final b in const ['MID', 'UP', 'DOWN']) {
      out.add(_regressDef(kn, b));
    }
    out.add(_demarkCompleteDef(kn, buy: true));
    out.add(_demarkCompleteDef(kn, buy: false));
  }

  // 副图 MACD / RSI / KDJ：与中枢同号、同一套 zsMath 钟；只读冻结仓
  const macdFields = ['DIF', 'DEA', 'HIST'];
  for (var kn = 0; kn <= hi; kn++) {
    for (final f in macdFields) {
      out.add(TradeVariableDef(
        variableId: macdFieldId(kn, f),
        displayName: 'K$kn MACD.$f',
        panel: TradePanel.sub,
        displayKn: kn,
        clockFamily: TradeClockFamily.zsMath,
        evalClock: evalClockForDisplayKn(kn),
        plotClock: TradePlotClock.k0Bar,
        valueType: TradeValueType.numeric,
        readiness: TradeReadiness.registered,
        source: 'MathSeriesFreezeStore.macd(kn)，与副图 MACD 同一仓',
        unit: 'macd',
        futureSafe: true,
        availabilityNote: '冻结仓该格有数才可读；没有仓或空格=不可用，不现场重算',
        groupKey: 'macd',
        groupLabel: 'MACD',
        fieldLabel: f,
        description: f == 'HIST'
            ? 'MACD 柱=2*(DIF-DEA)，读冻结仓 macd 序列'
            : '读冻结仓 ${f.toLowerCase()} 序列',
      ));
    }
    out.add(TradeVariableDef(
      variableId: rsiValueId(kn),
      displayName: 'K$kn RSI',
      panel: TradePanel.sub,
      displayKn: kn,
      clockFamily: TradeClockFamily.zsMath,
      evalClock: evalClockForDisplayKn(kn),
      plotClock: TradePlotClock.k0Bar,
      valueType: TradeValueType.numeric,
      readiness: TradeReadiness.registered,
      source: 'MathSeriesFreezeStore.rsi(kn)，与副图 RSI 同一仓',
      unit: 'rsi',
      futureSafe: true,
      availabilityNote: '冻结仓该格有数才可读；没有仓或空格=不可用，不现场重算',
      groupKey: 'rsi',
      groupLabel: 'RSI',
      fieldLabel: 'VALUE',
      description: 'RSI 单值序列，比较/穿越走现有变量 vs 常数',
    ));
    const kdjFields = {'K': 'K', 'D': 'D', 'J': 'J'};
    for (final e in kdjFields.entries) {
      out.add(TradeVariableDef(
        variableId: kdjFieldId(kn, e.key),
        displayName: 'K$kn KDJ.${e.key}',
        panel: TradePanel.sub,
        displayKn: kn,
        clockFamily: TradeClockFamily.zsMath,
        evalClock: evalClockForDisplayKn(kn),
        plotClock: TradePlotClock.k0Bar,
        valueType: TradeValueType.numeric,
        readiness: TradeReadiness.registered,
        source: 'MathSeriesFreezeStore.kdj(kn)，与副图 KDJ 同一仓',
        unit: 'kdj',
        futureSafe: true,
        availabilityNote: '冻结仓该格有数才可读；没有仓或空格=不可用，不现场重算',
        groupKey: 'kdj',
        groupLabel: 'KDJ',
        fieldLabel: e.value,
        description: '读冻结仓 KDJ.${e.key}，金叉死叉用 CROSS 表达',
      ));
    }
  }

  // 结构事件：发现边沿，不是持续状态。计算钟一律 K0（发现当根）。
  for (var kn = 0; kn <= hi; kn++) {
    const bs = [
      ('BUY1', '一类买点', 'buy1History 会话冻结，稳定身份首次发现'),
      ('SELL1', '一类卖点', 'sell1History 会话冻结，稳定身份首次发现'),
      ('BUY2', '二类买点', 'buy2History 会话冻结，发现边沿'),
      ('SELL2', '二类卖点', 'sell2History 会话冻结，发现边沿'),
    ];
    for (final e in bs) {
      out.add(TradeVariableDef(
        variableId: 'STRUCTURE.K$kn.${e.$1}',
        displayName: 'K$kn ${e.$2}',
        panel: TradePanel.structure,
        displayKn: kn,
        clockFamily: TradeClockFamily.zsMath,
        evalClock: TradeEvalClock.k0Bar,
        plotClock: TradePlotClock.k0Bar,
        valueType: TradeValueType.event,
        readiness: TradeReadiness.registered,
        source: e.$3,
        unit: 'event',
        futureSafe: true,
        availabilityNote: '首次发现当根才出现一次；动态段后续 x 不重复出交易事件',
        groupKey: 'bsN',
        groupLabel: 'N类BS',
        fieldLabel: e.$1,
        description: 'EVENT_EXISTS；禁止比较/穿越',
        searchEventBuyPool: e.$1.startsWith('BUY'),
        searchEventSellPool: e.$1.startsWith('SELL'),
      ));
    }
    for (var cls = kTradeMinBsClass; cls <= kTradeUiMaxBsClass; cls++) {
      out.add(TradeVariableDef(
        variableId: buyNVarId(kn, cls),
        displayName: 'K$kn ${tradeBsClassCn(cls)}类买点',
        panel: TradePanel.structure,
        displayKn: kn,
        clockFamily: TradeClockFamily.zsMath,
        evalClock: TradeEvalClock.k0Bar,
        plotClock: TradePlotClock.k0Bar,
        valueType: TradeValueType.event,
        readiness: TradeReadiness.registered,
        source: 'buyNHistory 会话冻结，按 class=$cls 过滤；发现边沿',
        unit: 'event',
        futureSafe: true,
        availabilityNote: '首次发现当根才出现一次；动态段后续 x 不重复出交易事件',
        groupKey: 'bsN',
        groupLabel: 'N类BS',
        fieldLabel: '${tradeBsClassCn(cls)}买',
        description: 'BUY_N(class=$cls) EVENT_EXISTS；禁止比较/穿越',
        searchEventBuyPool: true,
      ));
      out.add(TradeVariableDef(
        variableId: sellNVarId(kn, cls),
        displayName: 'K$kn ${tradeBsClassCn(cls)}类卖点',
        panel: TradePanel.structure,
        displayKn: kn,
        clockFamily: TradeClockFamily.zsMath,
        evalClock: TradeEvalClock.k0Bar,
        plotClock: TradePlotClock.k0Bar,
        valueType: TradeValueType.event,
        readiness: TradeReadiness.registered,
        source: 'sellNHistory 会话冻结，按 class=$cls 过滤；发现边沿',
        unit: 'event',
        futureSafe: true,
        availabilityNote: '首次发现当根才出现一次；动态段后续 x 不重复出交易事件',
        groupKey: 'bsN',
        groupLabel: 'N类BS',
        fieldLabel: '${tradeBsClassCn(cls)}卖',
        description: 'SELL_N(class=$cls) EVENT_EXISTS；禁止比较/穿越',
        searchEventSellPool: true,
      ));
    }
    out.add(TradeVariableDef(
      variableId: 'SUB.K$kn.FRACTAL_CONFIRM',
      displayName: 'K$kn 分型确认',
      panel: TradePanel.sub,
      displayKn: kn,
      clockFamily: TradeClockFamily.line,
      evalClock: TradeEvalClock.k0Bar,
      plotClock: TradePlotClock.k0Bar,
      valueType: TradeValueType.event,
      readiness: TradeReadiness.registered,
      source: kn == 0
          ? 'k0ConfirmSignals 首次确认'
          : 'LevelBundle.level==kn confirms 首次确认',
      unit: 'event',
      futureSafe: true,
      availabilityNote: '每颗确认当根出一次；连着的第二颗也出，不按假变真吞掉',
      groupKey: 'fxConfirm',
      groupLabel: '分型确认',
      fieldLabel: '确认',
        description: 'EVENT_EXISTS；当根脉冲；连线钟，不能和布林直接比；AND/OR 可跨层，须同一根 K0 刚发生',
        searchEventBuyPool: true,
        searchEventSellPool: true,
      ));
    out.add(TradeVariableDef(
      variableId: fractalJudgmentId(kn),
      displayName: 'K$kn 分型判断',
      panel: TradePanel.sub,
      displayKn: kn,
      clockFamily: TradeClockFamily.line,
      evalClock: TradeEvalClock.k0Bar,
      plotClock: TradePlotClock.k0Bar,
      valueType: TradeValueType.event,
      readiness: TradeReadiness.registered,
      source: 'judgmentHistory 会话冻结；尚未确认分型的首次可判边沿',
      unit: 'event',
      futureSafe: true,
      availabilityNote: '同一分型首次判断当根出一次；离开窗后续 x 不重复出交易事件',
      groupKey: 'fxJudge',
      groupLabel: '分型判断',
      fieldLabel: '判断',
      description: 'EVENT_EXISTS；连线钟，不能和布林直接比；AND/OR 可跨层，须同一根 K0 刚发生',
      searchEventBuyPool: true,
      searchEventSellPool: true,
    ));
    // 分型判断方向符号：顶=+1 / 底=-1（脉冲，仅分型当根有值）；配合 ==1 / ==-1 过滤顶/底
    out.add(TradeVariableDef(
      variableId: fractalJudgmentSignId(kn),
      displayName: 'K$kn 分型判断·方向',
      panel: TradePanel.sub,
      displayKn: kn,
      clockFamily: TradeClockFamily.line,
      evalClock: TradeEvalClock.k0Bar,
      plotClock: TradePlotClock.k0Bar,
      valueType: TradeValueType.numeric,
      readiness: TradeReadiness.registered,
      source: 'judgmentHistory 会话冻结；fx=TOP→+1，fx=BOTTOM→-1',
      unit: 'sign',
      futureSafe: true,
      availabilityNote: '该根不是分型判断当根则为不可用（不填 0、不沿用上一根）',
      groupKey: 'fxJudge',
      groupLabel: '分型判断',
      fieldLabel: '方向(±1)',
      description:
          '顶分型=+1，底分型=-1；仅分型当根有值。配合「==1」选顶、「==-1」选底；不破坏原有 EVENT_EXISTS',
    ));
    // 分型确认方向符号：顶=+1 / 底=-1（脉冲，仅分型当根有值）
    out.add(TradeVariableDef(
      variableId: fractalConfirmSignId(kn),
      displayName: 'K$kn 分型确认·方向',
      panel: TradePanel.sub,
      displayKn: kn,
      clockFamily: TradeClockFamily.line,
      evalClock: TradeEvalClock.k0Bar,
      plotClock: TradePlotClock.k0Bar,
      valueType: TradeValueType.numeric,
      readiness: TradeReadiness.registered,
      source: kn == 0
          ? 'k0ConfirmSignals.value（向上=+1/向下=-1）'
          : 'LevelBundle.confirms.value（向上=+1/向下=-1）',
      unit: 'sign',
      futureSafe: true,
      availabilityNote: '该根不是分型确认当根则为不可用（不填 0、不沿用上一根）',
      groupKey: 'fxConfirm',
      groupLabel: '分型确认',
      fieldLabel: '方向(±1)',
      description:
          '顶分型=+1，底分型=-1；仅分型当根有值。配合「==1」选顶、「==-1」选底；不破坏原有 EVENT_EXISTS',
    ));
    out.add(TradeVariableDef(
      variableId: 'SUB.K$kn.ZS_CONFIRM',
      displayName: 'K$kn 中枢确认',
      panel: TradePanel.sub,
      displayKn: kn,
      clockFamily: TradeClockFamily.zsMath,
      evalClock: TradeEvalClock.k0Bar,
      plotClock: TradePlotClock.k0Bar,
      valueType: TradeValueType.event,
      readiness: TradeReadiness.registered,
      source: 'zsConfirmHistory 会话冻结，is_sure 首次',
      unit: 'event',
      futureSafe: true,
      availabilityNote: '首次确认事件；高低走 ZS.CURRENT 投影，不和事件混用',
      groupKey: 'zsConfirm',
      groupLabel: '中枢确认',
      fieldLabel: '确认',
        description: 'EVENT_EXISTS；AND/OR 可跨层，须同一根 K0 刚发生',
        searchEventBuyPool: true,
        searchEventSellPool: true,
    ));
    // 中枢确认方向符号：上个中枢空间趋势 抬高(升)=+1 / 下移(降)=-1（脉冲，仅确认当根有值）
    out.add(TradeVariableDef(
      variableId: zsConfirmSignId(kn),
      displayName: 'K$kn 中枢确认·方向',
      panel: TradePanel.sub,
      displayKn: kn,
      clockFamily: TradeClockFamily.zsMath,
      evalClock: TradeEvalClock.k0Bar,
      plotClock: TradePlotClock.k0Bar,
      valueType: TradeValueType.numeric,
      readiness: TradeReadiness.registered,
      source: 'zsConfirmHistory 会话冻结；dir>=0→+1（抬高/升），dir<0→-1（下移/降）',
      unit: 'sign',
      futureSafe: true,
      availabilityNote: '该根不是中枢确认当根则为不可用（不填 0、不沿用上一根）',
      groupKey: 'zsConfirm',
      groupLabel: '中枢确认',
      fieldLabel: '方向(±1)',
      description:
          '抬高(升)=+1，下移(降)=-1；仅中枢确认当根有值。配合「==1」选升、「==-1」选降；不破坏原有 EVENT_EXISTS',
    ));
    out.add(TradeVariableDef(
      variableId: zsJudgmentId(kn),
      displayName: 'K$kn 中枢判断',
      panel: TradePanel.sub,
      displayKn: kn,
      clockFamily: TradeClockFamily.zsMath,
      evalClock: TradeEvalClock.k0Bar,
      plotClock: TradePlotClock.k0Bar,
      valueType: TradeValueType.event,
      readiness: TradeReadiness.registered,
      source: 'zsJudgmentHistory 会话冻结；尚未确认中枢的首次可判边沿',
      unit: 'event',
      futureSafe: true,
      availabilityNote: '同一未确认框首次判断当根出一次；离开窗后续 x 不重复出交易事件',
      groupKey: 'zsJudge',
      groupLabel: '中枢判断',
      fieldLabel: '判断',
      description: 'EVENT_EXISTS；AND/OR 可跨层，须同一根 K0 刚发生',
      searchEventBuyPool: true,
      searchEventSellPool: true,
    ));
    // 中枢判断方向符号：上个中枢空间趋势 抬高(升)=+1 / 下移(降)=-1（脉冲，仅判断当根有值）
    out.add(TradeVariableDef(
      variableId: zsJudgmentSignId(kn),
      displayName: 'K$kn 中枢判断·方向',
      panel: TradePanel.sub,
      displayKn: kn,
      clockFamily: TradeClockFamily.zsMath,
      evalClock: TradeEvalClock.k0Bar,
      plotClock: TradePlotClock.k0Bar,
      valueType: TradeValueType.numeric,
      readiness: TradeReadiness.registered,
      source: 'zsJudgmentHistory 会话冻结；dir>=0→+1（抬高/升），dir<0→-1（下移/降）',
      unit: 'sign',
      futureSafe: true,
      availabilityNote: '该根不是中枢判断当根则为不可用（不填 0、不沿用上一根）',
      groupKey: 'zsJudge',
      groupLabel: '中枢判断',
      fieldLabel: '方向(±1)',
      description:
          '抬高(升)=+1，下移(降)=-1；仅中枢判断当根有值。配合「==1」选升、「==-1」选降；不破坏原有 EVENT_EXISTS',
    ));
    // 确认中枢数值：先解析 CURRENT_CONFIRMED_ZS 的稳定 objectId，再投影
    const zsFields = [
      ('HIGH', '高'),
      ('LOW', '低'),
      ('CENTER', '中轴'),
    ];
    for (final f in zsFields) {
      out.add(TradeVariableDef(
        variableId: zsCurrentVarId(kn, f.$1),
        displayName: 'K$kn确认中枢${f.$2}',
        panel: TradePanel.structure,
        displayKn: kn,
        clockFamily: TradeClockFamily.zsMath,
        evalClock: evalClockForDisplayKn(kn),
        plotClock: TradePlotClock.k0Bar,
        valueType: TradeValueType.objectProjection,
        readiness: TradeReadiness.registered,
        source:
            'ZhongshuObjectStore.resolveCurrentConfirmedZs → ${f.$1}；只读现有中枢帧快照',
        unit: 'price',
        futureSafe: true,
        availabilityNote: '该层当时还没有已确认中枢则为不可用，不会填 0',
        groupKey: 'zsCurrent',
        groupLabel: '确认中枢',
        fieldLabel: f.$2,
        description:
            'CURRENT_CONFIRMED_ZS 的 ${f.$2}；动态延伸同一 objectId，历史 asOf 不跟末态改',
      ));
    }
    for (final f in zsFields) {
      out.add(TradeVariableDef(
        variableId: zsActiveVarId(kn, f.$1),
        displayName: 'K$kn未确认中枢${f.$2}',
        panel: TradePanel.structure,
        displayKn: kn,
        clockFamily: TradeClockFamily.zsMath,
        evalClock: evalClockForDisplayKn(kn),
        plotClock: TradePlotClock.k0Bar,
        valueType: TradeValueType.objectProjection,
        readiness: TradeReadiness.registered,
        source:
            'ZhongshuObjectStore.resolveCurrentActiveZs → ${f.$1}；只读当时未确认框快照',
        unit: 'price',
        futureSafe: true,
        availabilityNote: '这根 K 没有盖住的未确认中枢则为不可用，不会填 0、不沿用上一根',
        groupKey: 'zsActive',
        groupLabel: '未确认中枢',
        fieldLabel: f.$2,
        description:
            'ACTIVE 未确认框的 ${f.$2}；当步冻结；框外为空；确认后改走 CURRENT',
      ));
    }
    out.add(TradeVariableDef(
      variableId: lineSlopeId(kn),
      displayName: 'K$kn 连线斜率',
      panel: TradePanel.sub,
      displayKn: kn,
      clockFamily: TradeClockFamily.line,
      evalClock: TradeEvalClock.k0Bar,
      plotClock: TradePlotClock.k0Bar,
      valueType: TradeValueType.numeric,
      readiness: TradeReadiness.registered,
      source: 'lineSlopeHistory 会话历史，与副图 Kn连线斜率同一份',
      unit: 'slope',
      futureSafe: true,
      availabilityNote: '该步还没有末根连线则为不可用；连线钟，不能和布林比',
      groupKey: 'lineSlope',
      groupLabel: '连线斜率',
      fieldLabel: '斜率',
      description: '连线钟数值；可与同层比例比，不能和布林直接比；AND/OR 可跨层，须同一根 K0 刚发生',
    ));
    out.add(TradeVariableDef(
      variableId: adjacentRatioId(kn),
      displayName: 'K$kn 比例',
      panel: TradePanel.sub,
      displayKn: kn,
      clockFamily: TradeClockFamily.line,
      evalClock: TradeEvalClock.k0Bar,
      plotClock: TradePlotClock.k0Bar,
      valueType: TradeValueType.numeric,
      readiness: TradeReadiness.registered,
      source: 'adjacentRatioHistory 会话历史，虚实都算',
      unit: 'ratio',
      futureSafe: true,
      availabilityNote: '还不够两根子线则为不可用；连线钟，不能和布林比',
      groupKey: 'adjRatio',
      groupLabel: '相邻比例',
      fieldLabel: '比例',
      description: '连线钟数值；可与同层斜率比，不能和布林直接比；AND/OR 可跨层，须同一根 K0 刚发生',
    ));
    out.add(TradeVariableDef(
      variableId: stepRhythmId(kn),
      displayName: 'K$kn 节奏',
      panel: TradePanel.main,
      displayKn: kn,
      clockFamily: TradeClockFamily.line,
      evalClock: TradeEvalClock.k0Bar,
      plotClock: TradePlotClock.k0Bar,
      valueType: TradeValueType.numeric,
      readiness: TradeReadiness.registered,
      source: 'stepRhythmHistory 会话历史；关窗后持上个名字续写已算进这份历史',
      unit: 'price',
      futureSafe: true,
      availabilityNote: '这根没有节奏线则为不可用；不另造持值',
      groupKey: 'rhythm',
      groupLabel: '节奏',
      fieldLabel: '投影价',
      description: '读会话已写下的投影价（含关窗持值）；连线钟，不能和布林直接比；AND/OR 可跨层，须同一根 K0 刚发生',
    ));
    if (kn >= 1) {
      out.add(TradeVariableDef(
        variableId: knVolumeId(kn),
        displayName: 'K$kn成交量',
        panel: TradePanel.sub,
        displayKn: kn,
        clockFamily: TradeClockFamily.zsMath,
        evalClock: evalClockForDisplayKn(kn),
        plotClock: TradePlotClock.k0Bar,
        valueType: TradeValueType.numeric,
        readiness: TradeReadiness.registered,
        source: 'computeAllKnVolumeSeries 铺平层序列，按该层计算钟取样（与 MACD 同构）',
        unit: 'volume',
        futureSafe: true,
        availabilityNote: '该层还没有确认门控量则为不可用',
        groupKey: 'volume',
        groupLabel: '成交量',
        fieldLabel: '成交量',
        description: 'K1+ 是铺平后的层序列，不是虚拟K样本总量；条件只在计算钟样本右端跳',
      ));
      out.add(TradeVariableDef(
        variableId: knTickCountId(kn),
        displayName: 'K$kn区间笔数',
        panel: TradePanel.sub,
        displayKn: kn,
        clockFamily: TradeClockFamily.zsMath,
        evalClock: evalClockForDisplayKn(kn),
        plotClock: TradePlotClock.k0Bar,
        valueType: TradeValueType.numeric,
        readiness: TradeReadiness.registered,
        source: 'computeAllKnTickCountSeries 铺平层序列，按该层计算钟取样',
        unit: 'count',
        futureSafe: true,
        availabilityNote: '该虚拟 K 区间内尚无 K0 笔数累加则为不可用（不等确认门控）',
        groupKey: 'tickCount',
        groupLabel: '笔数',
        fieldLabel: '区间笔数',
        description: '与 Kn 成交量同一套铺平取样',
      ));
    }
    out.add(TradeVariableDef(
      variableId: fxTripleVarId(kn),
      displayName: 'K$kn三极平行价',
      panel: TradePanel.main,
      displayKn: kn,
      clockFamily: TradeClockFamily.zsMath,
      evalClock: evalClockForDisplayKn(kn),
      plotClock: TradePlotClock.k0Bar,
      valueType: TradeValueType.objectProjection,
      readiness: TradeReadiness.registered,
      source: 'Lookup/十字已冻的 fx_triple_price；无仓则按 asOf 前缀现算投影',
      unit: 'price',
      futureSafe: true,
      availabilityNote: '这根没有三极平行延长线落到价位则为不可用',
      groupKey: 'fxTriple',
      groupLabel: '三极平行',
      fieldLabel: '价',
      description: '线→价投影，可与同层收盘/布林比',
    ));
    out.add(TradeVariableDef(
      variableId: fxQuadVarId(kn, 'TOP'),
      displayName: 'K$kn顶底对弦上',
      panel: TradePanel.main,
      displayKn: kn,
      clockFamily: TradeClockFamily.zsMath,
      evalClock: evalClockForDisplayKn(kn),
      plotClock: TradePlotClock.k0Bar,
      valueType: TradeValueType.objectProjection,
      readiness: TradeReadiness.registered,
      source: 'Lookup 已冻的 fx_quad_top_price',
      unit: 'price',
      futureSafe: true,
      availabilityNote: '这根没有顶底对弦上沿价则为不可用',
      groupKey: 'fxQuad',
      groupLabel: '顶底对弦',
      fieldLabel: '上',
      description: '线→价投影，可与同层收盘/布林比',
    ));
    out.add(TradeVariableDef(
      variableId: fxQuadVarId(kn, 'BOTTOM'),
      displayName: 'K$kn顶底对弦下',
      panel: TradePanel.main,
      displayKn: kn,
      clockFamily: TradeClockFamily.zsMath,
      evalClock: evalClockForDisplayKn(kn),
      plotClock: TradePlotClock.k0Bar,
      valueType: TradeValueType.objectProjection,
      readiness: TradeReadiness.registered,
      source: 'Lookup 已冻的 fx_quad_bottom_price',
      unit: 'price',
      futureSafe: true,
      availabilityNote: '这根没有顶底对弦下沿价则为不可用',
      groupKey: 'fxQuad',
      groupLabel: '顶底对弦',
      fieldLabel: '下',
      description: '线→价投影，可与同层收盘/布林比',
    ));
    out.add(TradeVariableDef(
      variableId: fxChordTranslatedVarId(kn),
      displayName: 'K$kn对弦平移价',
      panel: TradePanel.main,
      displayKn: kn,
      clockFamily: TradeClockFamily.zsMath,
      evalClock: evalClockForDisplayKn(kn),
      plotClock: TradePlotClock.k0Bar,
      valueType: TradeValueType.objectProjection,
      readiness: TradeReadiness.registered,
      source: 'Lookup/十字已冻的 fx_chord_translated_price；无仓则按 asOf 前缀现算投影',
      unit: 'price',
      futureSafe: true,
      availabilityNote: '这根没有对弦平移延长线落到价位则为不可用',
      groupKey: 'fxChordTranslated',
      groupLabel: '对弦平移',
      fieldLabel: '价',
      description: 'ab 斜率平移到 c 点后的价投影，可与同层收盘/布林比',
    ));
    out.add(TradeVariableDef(
      variableId: wnmrSegmentVarId(kn, 'BUY'),
      displayName: 'K$kn无脑买入线段买',
      panel: TradePanel.main,
      displayKn: kn,
      clockFamily: TradeClockFamily.zsMath,
      evalClock: evalClockForDisplayKn(kn),
      plotClock: TradePlotClock.k0Bar,
      valueType: TradeValueType.objectProjection,
      readiness: TradeReadiness.registered,
      source: '截至当前已完成线段；相邻两段价格区间完全向上分开时取后段低点',
      unit: 'price',
      futureSafe: true,
      availabilityNote: '这根不是向上缺口交界则为不可用',
      groupKey: 'wnmrSegment',
      groupLabel: '无脑买入线段',
      fieldLabel: '买',
      description: '相邻两段价格区间完全向上分开才有值，两段碰上或相接为空',
    ));
    out.add(TradeVariableDef(
      variableId: wnmrSegmentVarId(kn, 'SELL'),
      displayName: 'K$kn无脑买入线段卖',
      panel: TradePanel.main,
      displayKn: kn,
      clockFamily: TradeClockFamily.zsMath,
      evalClock: evalClockForDisplayKn(kn),
      plotClock: TradePlotClock.k0Bar,
      valueType: TradeValueType.objectProjection,
      readiness: TradeReadiness.registered,
      source: '截至当前已完成线段；相邻两段价格区间完全向下分开时取后段高点',
      unit: 'price',
      futureSafe: true,
      availabilityNote: '这根不是向下缺口交界则为不可用',
      groupKey: 'wnmrSegment',
      groupLabel: '无脑买入线段',
      fieldLabel: '卖',
      description: '相邻两段价格区间完全向下分开才有值，两段碰上或相接为空',
    ));
    out.add(TradeVariableDef(
      variableId: trendLineVarId(kn, 'SUPPORT'),
      displayName: 'K$kn趋势支撑',
      panel: TradePanel.main,
      displayKn: kn,
      clockFamily: TradeClockFamily.zsMath,
      evalClock: evalClockForDisplayKn(kn),
      plotClock: TradePlotClock.k0Bar,
      valueType: TradeValueType.objectProjection,
      readiness: TradeReadiness.registered,
      source: 'Lookup 已冻的 trend_support_price',
      unit: 'price',
      futureSafe: true,
      availabilityNote: '这根没有趋势支撑价则为不可用',
      groupKey: 'trendLine',
      groupLabel: '趋势线',
      fieldLabel: '支撑',
      description: '线→价投影，可与同层收盘/布林比',
    ));
    out.add(TradeVariableDef(
      variableId: trendLineVarId(kn, 'RESIST'),
      displayName: 'K$kn趋势压力',
      panel: TradePanel.main,
      displayKn: kn,
      clockFamily: TradeClockFamily.zsMath,
      evalClock: evalClockForDisplayKn(kn),
      plotClock: TradePlotClock.k0Bar,
      valueType: TradeValueType.objectProjection,
      readiness: TradeReadiness.registered,
      source: 'Lookup 已冻的 trend_resist_price',
      unit: 'price',
      futureSafe: true,
      availabilityNote: '这根没有趋势压力价则为不可用',
      groupKey: 'trendLine',
      groupLabel: '趋势线',
      fieldLabel: '压力',
      description: '线→价投影，可与同层收盘/布林比',
    ));
    if (kn <= hi - 2) {
      out.add(TradeVariableDef(
        variableId: fxBottomSnugVarId(kn),
        displayName: 'K$kn底极贴合价',
        panel: TradePanel.main,
        displayKn: kn,
        clockFamily: TradeClockFamily.zsMath,
        evalClock: evalClockForDisplayKn(kn),
        plotClock: TradePlotClock.k0Bar,
        valueType: TradeValueType.objectProjection,
        readiness: TradeReadiness.registered,
        source: 'Lookup/十字已冻的 fx_bottom_snug_price；无仓则按 asOf 前缀现算投影',
        unit: 'price',
        futureSafe: true,
        availabilityNote: '这根没有底极贴合延长线落到价位则为不可用',
        groupKey: 'fxBottomSnug',
        groupLabel: '底极贴合',
        fieldLabel: '价',
        description: '上升父段内底极点拟合线→价投影，可与同层收盘/布林比',
      ));
      out.add(TradeVariableDef(
        variableId: fxTopSnugVarId(kn),
        displayName: 'K$kn顶极贴合价',
        panel: TradePanel.main,
        displayKn: kn,
        clockFamily: TradeClockFamily.zsMath,
        evalClock: evalClockForDisplayKn(kn),
        plotClock: TradePlotClock.k0Bar,
        valueType: TradeValueType.objectProjection,
        readiness: TradeReadiness.registered,
        source: 'Lookup/十字已冻的 fx_top_snug_price；无仓则按 asOf 前缀现算投影',
        unit: 'price',
        futureSafe: true,
        availabilityNote: '这根没有顶极贴合延长线落到价位则为不可用',
        groupKey: 'fxTopSnug',
        groupLabel: '顶极贴合',
        fieldLabel: '价',
        description: '下降父段内顶极点拟合线→价投影，可与同层收盘/布林比',
      ));
    }
    out.add(TradeVariableDef(
      variableId: diverExistsId(kn),
      displayName: 'K$kn 背驰出现',
      panel: TradePanel.structure,
      displayKn: kn,
      clockFamily: TradeClockFamily.zsMath,
      evalClock: TradeEvalClock.k0Bar,
      plotClock: TradePlotClock.k0Bar,
      valueType: TradeValueType.event,
      readiness: TradeReadiness.registered,
      source: 'DivergenceRelationStore EXISTS；引用比较对象，不按当前K猜',
      unit: 'event',
      futureSafe: true,
      availabilityNote: '确认背驰首次发现当根出现一次；确认翻转后再确认才是新事件',
      groupKey: 'diver',
      groupLabel: '背驰',
      fieldLabel: '出现',
      description: 'EVENT_EXISTS；禁止比较/穿越；默认 MACD 面积',
      searchEventBuyPool: true,
      searchEventSellPool: true,
    ));
    out.add(TradeVariableDef(
      variableId: diverRatioId(kn),
      displayName: 'K$kn 背驰力度比',
      panel: TradePanel.structure,
      displayKn: kn,
      clockFamily: TradeClockFamily.zsMath,
      evalClock: evalClockForDisplayKn(kn),
      plotClock: TradePlotClock.k0Bar,
      valueType: TradeValueType.relationProjection,
      readiness: TradeReadiness.registered,
      source: 'DivergenceRelation.ratio（面积 out/in）；历史 asOf 不回写',
      unit: 'ratio',
      futureSafe: true,
      availabilityNote: '没有当时可见的确认背驰关系则为不可用，不是 0',
      groupKey: 'diver',
      groupLabel: '背驰',
      fieldLabel: '力度比',
      description: '关系投影；可与同层 RSI/收盘比较，不能 CROSS 整个背驰对象',
    ));
    out.add(TradeVariableDef(
      variableId: diverDirectionId(kn),
      displayName: 'K$kn 背驰方向',
      panel: TradePanel.structure,
      displayKn: kn,
      clockFamily: TradeClockFamily.zsMath,
      evalClock: evalClockForDisplayKn(kn),
      plotClock: TradePlotClock.k0Bar,
      valueType: TradeValueType.enumeration,
      readiness: TradeReadiness.registered,
      source: 'DivergenceRelation.direction（离开段方向）',
      unit: 'enum',
      futureSafe: true,
      availabilityNote: '没有当时可见的确认背驰关系则为不可用',
      groupKey: 'diver',
      groupLabel: '背驰',
      fieldLabel: '方向',
      description: '枚举 向上/向下；只能等于，不能比大小或穿越',
    ));
  }
  return out;
}

/// 能画、但身份未收口，暂不进公式。
List<TradeVariableDef> inventoryOnlyTradeVariables() {
  TradeVariableDef stub({
    required String pattern,
    required String name,
    required TradePanel panel,
    required TradeClockFamily clock,
    required TradeValueType type,
    required String why,
  }) {
    return TradeVariableDef(
      variableId: pattern,
      displayName: name,
      panel: panel,
      displayKn: null,
      clockFamily: clock,
      valueType: type,
      readiness: TradeReadiness.inventoryOnly,
      source: '仅盘点',
      unit: '',
      futureSafe: true,
      availabilityNote: '未进公式',
      blockedReason: why,
      idPattern: pattern,
    );
  }

  return [
    stub(
      pattern: 'STRUCTURE.K{n}.ZS.CURRENT',
      name: 'Kn确认中枢（整对象）',
      panel: TradePanel.structure,
      clock: TradeClockFamily.zsMath,
      type: TradeValueType.objectProjection,
      why: '整对象不能比大小；请用 ZS.CURRENT.HIGH/LOW/CENTER 投影',
    ),
    stub(
      pattern: 'STRUCTURE.K{n}.ZS.HIGH',
      name: 'Kn中枢高（未指定哪一框）',
      panel: TradePanel.structure,
      clock: TradeClockFamily.zsMath,
      type: TradeValueType.numeric,
      why: '请用 ZS.CURRENT.HIGH 或 ZS.ACTIVE.HIGH。未指定哪一框不能进公式',
    ),
    stub(
      pattern: 'STRUCTURE.K{n}.ZS.LOW',
      name: 'Kn中枢低（未指定哪一框）',
      panel: TradePanel.structure,
      clock: TradeClockFamily.zsMath,
      type: TradeValueType.numeric,
      why: '请用 ZS.CURRENT.LOW 或 ZS.ACTIVE.LOW',
    ),
    stub(
      pattern: 'STRUCTURE.K{n}.DIVERGENCE',
      name: 'Kn背驰关系（整对象）',
      panel: TradePanel.structure,
      clock: TradeClockFamily.zsMath,
      type: TradeValueType.relationProjection,
      why: '整段背驰关系不能比大小或穿越；请用 EXISTS / RATIO / DIRECTION 投影',
    ),
    stub(
      pattern: 'SUB.K{n}.DIVERGENCE',
      name: 'Kn背驰（未指定关系）',
      panel: TradePanel.sub,
      clock: TradeClockFamily.zsMath,
      type: TradeValueType.numeric,
      why: '请用 STRUCTURE.K{n}.DIVERGENCE.EXISTS/RATIO/DIRECTION；背驰是关系不是一根 double',
    ),
    stub(
      pattern: 'SUB.K{n}.CHIP.PEAK',
      name: 'Kn筹码峰（非K0）',
      panel: TradePanel.sub,
      clock: TradeClockFamily.zsMath,
      type: TradeValueType.numeric,
      why: '筹码峰只做 K0：请用 SUB.K0.CHIP.PEAK / PEAK.M1 / PEAK.P1，和开高低收比',
    ),
    stub(
      pattern: 'SUB.K{n}.TICK.PEAK',
      name: 'Kn笔数峰（非K0）',
      panel: TradePanel.sub,
      clock: TradeClockFamily.zsMath,
      type: TradeValueType.numeric,
      why: '笔数峰只做 K0：请用 SUB.K0.TICK.PEAK / PEAK.M1 / PEAK.P1',
    ),
  ];
}

/// 在已登记表里找；找不到再看盘点模板。CHAN. 前缀与 STRUCTURE. 同义。
TradeVariableDef? lookupTradeVariable(String variableId, {int maxKn = 8}) {
  final id = canonicalizeTradeVarId(variableId);
  for (final d in buildRegisteredTradeVariables(maxKn)) {
    if (d.variableId == id) return d;
  }
  final n = parseClassNVarId(id);
  if (n != null && n.cls <= kTradeMaxBsClass && n.kn <= (maxKn < 0 ? 0 : maxKn)) {
    return _classNDef(n.kn, n.cls, buy: n.buy);
  }
  final ma = parseMaVarId(id);
  if (ma != null && ma.kn <= (maxKn < 0 ? 0 : maxKn)) {
    return _maDef(ma.kn, ma.period);
  }
  final ch = parseRegressVarId(id);
  if (ch != null && ch.kn <= (maxKn < 0 ? 0 : maxKn)) {
    return _regressDef(ch.kn, ch.band);
  }
  final peakTrade = parseChipPeakTradeVarId(id);
  if (peakTrade != null && peakTrade.kn == 0) {
    if (peakTrade.field != null) {
      return _chipPeakDerivedDef(
        kind: peakTrade.kind,
        token: chipPeakTokenOfSuffix(peakTrade.suffix),
        field: peakTrade.field!,
      );
    }
    return _chipPeakDef(kind: peakTrade.kind, suffix: peakTrade.suffix);
  }
  for (final d in inventoryOnlyTradeVariables()) {
    if (d.matchesId(id)) return d;
  }
  return null;
}

TradeVariableDef _classNDef(int kn, int cls, {required bool buy}) {
  final all = isChanBsAllClass(cls);
  final side = buy ? '买' : '卖';
  return TradeVariableDef(
    variableId: buy ? buyNVarId(kn, cls) : sellNVarId(kn, cls),
    displayName: all ? 'K$kn 全部${side}点' : 'K$kn ${tradeBsClassCn(cls)}类${side}点',
    panel: TradePanel.structure,
    displayKn: kn,
    clockFamily: TradeClockFamily.zsMath,
    evalClock: TradeEvalClock.k0Bar,
    plotClock: TradePlotClock.k0Bar,
    valueType: TradeValueType.event,
    readiness: TradeReadiness.registered,
    source: all
        ? (buy
            ? 'buy1+buy2+buyN 会话冻结，该侧全部类号；发现边沿'
            : 'sell1+sell2+sellN 会话冻结，该侧全部类号；发现边沿')
        : (buy
            ? 'buyNHistory 会话冻结，按 class=$cls 过滤；发现边沿'
            : 'sellNHistory 会话冻结，按 class=$cls 过滤；发现边沿'),
    unit: 'event',
    futureSafe: true,
    availabilityNote: '首次发现当根才出现一次；动态段后续 x 不重复出交易事件',
    groupKey: 'bsN',
    groupLabel: 'N类BS',
    fieldLabel: all ? '全$side' : '${tradeBsClassCn(cls)}$side',
    description: all
        ? '${buy ? "BUY_N" : "SELL_N"}(class=0/-1) 一类+二类+三类及以上 EVENT_EXISTS；禁止比较/穿越'
        : '${buy ? "BUY_N" : "SELL_N"}(class=$cls) EVENT_EXISTS；禁止比较/穿越',
    searchEventBuyPool: buy,
    searchEventSellPool: !buy,
  );
}

TradeVariableDef _maDef(int kn, int period) {
  return TradeVariableDef(
    variableId: maVarId(kn, period),
    displayName: 'K$kn均线$period',
    panel: TradePanel.main,
    displayKn: kn,
    clockFamily: TradeClockFamily.zsMath,
    evalClock: evalClockForDisplayKn(kn),
    plotClock: TradePlotClock.k0Bar,
    valueType: TradeValueType.numeric,
    readiness: TradeReadiness.registered,
    source: 'MathSeriesFreezeStore.mean(kn)[$period]，与图上均线同一仓',
    unit: 'price',
    futureSafe: true,
    availabilityNote: '冻结仓该格有数才可读；没有仓或空格=不可用，不现场重算',
    groupKey: 'ma',
    groupLabel: '均线',
    fieldLabel: '$period',
    description: '读冻结仓均线$period，禁止现场另算',
  );
}

TradeVariableDef _regressDef(int kn, String band) {
  final isMid = band == 'MID';
  final isUp = band == 'UP';
  return TradeVariableDef(
    variableId: regressVarId(kn, band),
    displayName: 'K$kn回归通道${isMid ? "中" : isUp ? "上" : "下"}',
    panel: TradePanel.main,
    displayKn: kn,
    clockFamily: TradeClockFamily.zsMath,
    evalClock: evalClockForDisplayKn(kn),
    plotClock: TradePlotClock.k0Bar,
    valueType: TradeValueType.numeric,
    readiness: TradeReadiness.registered,
    source:
        'computeRegressionChannelForLevel（父层连线段，按 eval asOf 现算；与主图/十字同源）',
    unit: 'price',
    futureSafe: true,
    availabilityNote: '回归通道当前父层连线段有数才可读；段未成形或基线外=不可用',
    groupKey: 'regress',
    groupLabel: '回归通道',
    fieldLabel: isMid ? '中轨' : isUp ? '上轨' : '下轨',
    description: '按当步 asOf 现算回归通道（中/上/下轨），不进冻结仓',
  );
}

TradeVariableDef _demarkCompleteDef(int kn, {required bool buy}) {
  return TradeVariableDef(
    variableId: demarkCompleteId(kn, buy: buy),
    displayName: 'K$kn Demark德马克${buy ? "买" : "卖"}',
    panel: TradePanel.main,
    displayKn: kn,
    clockFamily: TradeClockFamily.zsMath,
    evalClock: TradeEvalClock.k0Bar,
    plotClock: TradePlotClock.k0Bar,
    valueType: TradeValueType.event,
    readiness: TradeReadiness.registered,
    source: 'computeDemarkForLevel（按 asOf 现算 TD 完成标记边沿）',
    unit: 'event',
    futureSafe: true,
    availabilityNote: '德马克买/德马克卖当根出一次；持值阶梯不重复出事件',
    groupKey: 'demark',
    groupLabel: 'Demark',
    fieldLabel: buy ? '德马克买' : '德马克卖',
    description: 'EVENT_EXISTS；AND/OR 可跨层，须同一根 K0 刚发生',
    searchEventBuyPool: buy,
    searchEventSellPool: !buy,
  );
}

TradeVariableDef _chipPeakDef({
  required String kind,
  required String suffix,
}) {
  final isTick = kind == 'tick';
  final prefix = isTick ? 'K0笔数峰' : 'K0筹码峰';
  final token = chipPeakTokenOfSuffix(suffix);
  final displaySuffix = suffix.isEmpty
      ? ''
      : suffix.startsWith('IN')
          ? '·框内${suffix.substring(2)}'
          : suffix;
  return TradeVariableDef(
    variableId: chipPeakVarId(kind: kind, token: token),
    displayName: '$prefix$displaySuffix',
    panel: TradePanel.sub,
    displayKn: 0,
    clockFamily: TradeClockFamily.zsMath,
    evalClock: TradeEvalClock.k0Bar,
    plotClock: TradePlotClock.k0Bar,
    valueType: TradeValueType.numeric,
    readiness: TradeReadiness.registered,
    source: isTick
        ? 'TickDistProfileCompute + classifyProfilePeaks；与十字笔数峰同一套编号'
        : 'ChipProfileCompute + classifyProfilePeaks；与十字筹码峰同一套编号',
    unit: 'price',
    futureSafe: true,
    availabilityNote: '这根没有对应编号的峰则为不可用，不会填 0、不沿用上一根',
    groupKey: isTick ? 'tickPeakPrice' : 'chipPeakPrice',
    groupLabel: isTick ? '笔数峰·价' : '筹码峰·价',
    fieldLabel: chipPeakFieldLabel(suffix),
    description:
        '峰价。空间序：外侧离边界近、框内离收盘近；量级序：各区内按筹码量从大到小。可与 K0 开高低收比',
  );
}

TradeVariableDef _chipPeakDerivedDef({
  required String kind,
  required String token,
  required String field,
}) {
  final isTick = kind == 'tick';
  final prefix = isTick ? 'K0笔数峰' : 'K0筹码峰';
  final suffix = chipPeakSuffixOfToken(token);
  final nameSuffix = suffix.isEmpty
      ? ''
      : suffix.startsWith('IN')
          ? '·框内${suffix.substring(2)}'
          : suffix;
  final fieldCn = switch (field) {
    'DIST' => '距收盘',
    'EXISTS' => '有无',
    'BS' => '多空比',
    _ => field,
  };
  String groupKey;
  String groupLabel;
  String unit;
  String availability;
  String desc;
  switch (field) {
    case 'DIST':
      groupKey = isTick ? 'tickPeakDist' : 'chipPeakDist';
      groupLabel = isTick ? '笔数峰·距收盘' : '筹码峰·距收盘';
      unit = 'price';
      availability = '无该峰则不可用；DIST=收盘-峰价，正=收盘在峰上方';
      desc = '收盘减峰价（元）。距某价带内请用 EXISTS==1 且 DIST 上下界';
      break;
    case 'EXISTS':
      groupKey = isTick ? 'tickPeakExists' : 'chipPeakExists';
      groupLabel = isTick ? '笔数峰·有无' : '筹码峰·有无';
      unit = 'count';
      availability = '恒为 1 或 0，永远可比较；无峰为 0 不是不可用';
      desc = '有对应编号峰为 1，无为 0；请写 ==1，勿当布尔叶子';
      break;
    case 'BS':
      groupKey = isTick ? 'tickPeakBs' : 'chipPeakBs';
      groupLabel = isTick ? '笔数峰·多空比' : '筹码峰·多空比';
      unit = 'ratio';
      availability = '无峰或卖量为 0 则不可用；b/s 无上界';
      desc = '峰位桶买量/卖量；>1 偏多';
      break;
    default:
      groupKey = isTick ? 'tickPeakPrice' : 'chipPeakPrice';
      groupLabel = isTick ? '笔数峰' : '筹码峰';
      unit = 'price';
      availability = '';
      desc = '';
  }
  return TradeVariableDef(
    variableId: chipPeakDerivedVarId(kind: kind, token: token, field: field),
    displayName: '$prefix$nameSuffix·$fieldCn',
    panel: TradePanel.sub,
    displayKn: 0,
    clockFamily: TradeClockFamily.zsMath,
    evalClock: TradeEvalClock.k0Bar,
    plotClock: TradePlotClock.k0Bar,
    valueType: TradeValueType.numeric,
    readiness: TradeReadiness.registered,
    source: isTick
        ? 'TickDistProfileCompute 峰位桶派生'
        : 'ChipProfileCompute 峰位桶派生',
    unit: unit,
    futureSafe: true,
    availabilityNote: availability,
    groupKey: groupKey,
    groupLabel: groupLabel,
    fieldLabel: '${chipPeakFieldLabel(suffix)}·$field',
    description: desc,
  );
}
