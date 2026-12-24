import 'dart:async';

import 'package:flutter/foundation.dart';

import '../models/kline_combine_bundle.dart';
import 'kline_viewport.dart';

/// 十字线联动口径。
///
/// - [levelIdx]：层级分窗专用。owner = 层号，各窗 bars 同源同长，
///   bar 下标直接套用；**只广播坐标，绝不接管/还原任何窗视口**。
/// - [timeMs]：K线画板跨周期专用。owner = 槽位（画板四窗 displayLevel
///   可能相同，不能用层号），广播带时点，各窗按 timeMs 在自己 bars 上
///   找「同一时刻」的 K；同样绝不改视口。
///
/// 两套口径互不干扰：main.dart 层级窗与分笔画板不传新参数，默认走 levelIdx。
enum CrosshairMatchMode { levelIdx, timeMs }

/// 十字 as-of 查找缓存：同一帧内多窗共用一份。
///
/// 原本每个 [KlineChart] 各存一份 `_incAsOfByIdx`；分窗后 10 个窗会把同一段
/// asOf 前缀重算 10 遍（纯 CPU，但会被十字线逐像素移动放大）。抽出来共享后，
/// 同一 `(asOf, engine.gen)` 只算一次。
class AsOfLookupCache {
  int? asOf;
  int gen = -1;
  Map<int, Map<String, dynamic>>? byIdx;
  int totalLevels = 0;
  int maxBsClass = 9;

  bool matches(int targetAsOf, int targetGen) =>
      asOf == targetAsOf && gen == targetGen && byIdx != null;

  void clear() {
    asOf = null;
    gen = -1;
    byIdx = null;
    totalLevels = 0;
    maxBsClass = 9;
  }
}

/// 层级分窗联动控制器（2026-12-24 口径）。
///
/// - 每窗各自一份 [KlineViewport]：放大/缩小/平移互不牵连；
/// - 主副比例仍全窗共用一份：拖任一窗分割线，所有窗几何一起变；
/// - 十字线：任一窗都能开启。只广播 bar/价格/信息开关，**绝不接管、平移、
///   还原任何窗的视口**；开启窗保持自己的缩放，关闭后各窗也原样不动；
/// - 分窗十字信息窗停在开启它的那一格 K 线图上，不搬去独立停靠面板；
/// - as-of 结构（中枢/合并/连线）全窗同源，禁止非主窗看见末态未来数据。
class ChartSyncController extends ChangeNotifier {
  ChartSyncController({double mainFraction = kDefaultMainFraction})
      : _mainFraction = mainFraction;

  /// 主图占「主+副」区域比例的默认值（与单图口径一致）。
  static const double kDefaultMainFraction = 0.79;

  /// 每窗一份视口，键由调用方给。
  ///
  /// 注意：主图分窗里键就是层号（层级不重复）；但**K线画板不能用层号**——
  /// 左上(K0/1m)、左下(5m)、右下(15m)三个窗的 displayLevel 都是 0，
  /// 用层号会让它们共用同一个 KlineViewport：15m 窗聚合后只剩 1 根 K，
  /// 把共享视口的 allXMax 改成 0、xSpan 复位成 1，于是缩放被掐死、
  /// 其余窗的 K 线间距被撑成几百像素。画板改传 slot 作键（见 KlineChart.viewportKey）。
  final Map<int, KlineViewport> _viewports = <int, KlineViewport>{};

  /// 取某窗视口；没有就现建一份（重建同窗时沿用原缩放）。
  KlineViewport viewportFor(int key) =>
      _viewports.putIfAbsent(key, () => KlineViewport());

  /// 全窗共享的 as-of 查找缓存。
  final AsOfLookupCache asOfCache = AsOfLookupCache();

  /// 全窗共享的 as-of 中枢 bundle（sessionAsOfBundle 未命中历史时避免每窗都打 FFI）。
  int? zsAsOfKey;
  KlineCombineBundle? zsAsOfBundle;
  /// 共享槽对应的数据序列身份（bars 引用）；换股/换周期/重载时随 key 一起失效。
  Object? zsAsOfDataKey;

  double _mainFraction;
  double get mainFraction => _mainFraction;

  /// 主/副分割比例变化：任一窗都能拖，其余窗跟着变。
  void setMainFraction(double v) {
    if ((v - _mainFraction).abs() < 1e-6) return;
    _mainFraction = v;
    notifyListeners();
  }

  /// 副图顶部「副图指标胶囊条」占位高度。
  ///
  /// 各窗副图内区必须同高：有胶囊条的窗量完上报，其余窗照抄。
  /// 取「历史最大值」而不是最后一次写入：不同层胶囊条换行数不同，
  /// 互相覆盖会让各窗高度来回跳，反而更不对齐。
  double subChipBand = KlineViewport.subIndicatorChipBand;

  bool _crosshairOn = false;
  int? _crosshairBarIdx;
  double? _crosshairPrice;
  int? _crosshairOwnerLevel;
  /// 真实窗口身份：画板传 slot（0/1/2/3），旧层级窗为 null（回退 ownerLevel）。
  int? _crosshairOwnerKey;
  /// 联动口径：默认旧层级行为，画板跨周期窗传 timeMs。
  CrosshairMatchMode _crosshairMatchMode = CrosshairMatchMode.levelIdx;
  /// 主窗十字线所在 K 的时间戳，供其它周期窗按时刻对位。
  int? _crosshairBarTimeMs;

  /// 十字信息是否打开（第二次滚轮单击）。
  /// 各窗只看这一份：鼠标进到哪个窗，信息就由那个窗算、那个窗显示。
  bool _crosshairTooltip = false;

  /// Ctrl 冻结：数据/面板停在冻结那一刻，但线在各窗照常同步跟手（2026-12-11 用户确认）。
  bool _crosshairDataFrozen = false;
  /// 冻结那根 K 的时间戳：各窗按它各自拍一份 as-of 与面板行快照。
  int? _crosshairFrozenTimeMs;
  /// 轮盘「向后移动」松手后留下的冻结起点竖线时间戳；null=没有锚点线。
  int? _crosshairAnchorTimeMs;

  /// 每次「十字线开启 / 换主窗」自增；窗用它判断要不要重算联动状态。
  int _crosshairTakeoverSeq = 0;

  /// 十字线坐标窄通知源：只移动十字线（bar/价格变化、开关/主窗/冻结/视口都没变）
  /// 时不要 notifyListeners 让全部分窗 rebuild；各窗监听本通知，仅重画十字线层，
  /// 换根后各自防抖刷新底图。
  final ValueNotifier<int> _crosshairVisualRevision = ValueNotifier<int>(0);
  Listenable get crosshairVisualListenable => _crosshairVisualRevision;
  int get crosshairVisualRevision => _crosshairVisualRevision.value;
  void _notifyCrosshairVisual() => _crosshairVisualRevision.value++;

  bool get crosshairOn => _crosshairOn;
  int? get crosshairBarIdx => _crosshairBarIdx;
  double? get crosshairPrice => _crosshairPrice;
  int? get crosshairOwnerLevel => _crosshairOwnerLevel;
  int? get crosshairOwnerKey => _crosshairOwnerKey;
  CrosshairMatchMode get crosshairMatchMode => _crosshairMatchMode;
  int? get crosshairBarTimeMs => _crosshairBarTimeMs;
  bool get crosshairTooltip => _crosshairTooltip;
  bool get crosshairDataFrozen => _crosshairDataFrozen;
  int? get crosshairFrozenTimeMs => _crosshairFrozenTimeMs;
  int? get crosshairAnchorTimeMs => _crosshairAnchorTimeMs;
  int get crosshairTakeoverSeq => _crosshairTakeoverSeq;

  /// 副图胶囊条高度上报（只增不减）；超过上限按上限算。
  void setSubChipBand(double h) {
    final next = h.clamp(
      KlineViewport.subIndicatorChipBand,
      KlineViewport.subIndicatorChipMaxBand,
    );
    if (next <= subChipBand + 0.5) return;
    subChipBand = next;
    notifyListeners();
  }

  /// 滚轮缩放方向胶囊（2026-12-10）。
  ///
  /// 各窗方向独立：按 owner 各存一份；顶栏胶囊只跟随最后交互的那窗。
  /// 平时不显示，任一窗滚轮时 [pulseZoomBadge] 亮出，2.4 秒后自动隐藏。
  final Map<int, bool> _zoomHorizontalByOwner = <int, bool>{};
  int? _zoomBadgeOwner;
  bool _zoomBadgeVisible = false;
  Timer? _zoomBadgeTimer;

  /// 缩放角标专用通知源：角标只是顶栏视觉提示，和十字线 / 视口无关。
  /// 不能走 [notifyListeners]，否则每滚一格都会让全部分窗 KlineChart rebuild+repaint。
  final ValueNotifier<int> _zoomBadgeRevision = ValueNotifier<int>(0);
  Listenable get zoomBadgeListenable => _zoomBadgeRevision;
  void _notifyZoomBadge() => _zoomBadgeRevision.value++;

  /// 胶囊当前代表的窗（滚轮最近触发的那窗）。
  int get zoomBadgeOwner => _zoomBadgeOwner ?? 0;

  /// 胶囊当前是否可见（仅滚轮后短暂亮出）。
  bool get zoomBadgeVisible => _zoomBadgeVisible;

  /// 胶囊当前代表窗的缩放方向：true=横向，false=竖向。
  bool get zoomBadgeHorizontal =>
      _zoomHorizontalByOwner[_zoomBadgeOwner ?? 0] ?? true;

  /// 取某窗的缩放方向（默认横向）。
  bool zoomHorizontalFor(int owner) => _zoomHorizontalByOwner[owner] ?? true;

  /// 滚轮触发：记下当前 owner、亮出胶囊并起自动隐藏计时。
  void pulseZoomBadge(int owner) {
    _zoomBadgeOwner = owner;
    _zoomBadgeTimer?.cancel();
    if (!_zoomBadgeVisible) _zoomBadgeVisible = true;
    _zoomBadgeTimer = Timer(const Duration(milliseconds: 2400), () {
      _zoomBadgeVisible = false;
      _notifyZoomBadge();
    });
    _notifyZoomBadge();
  }

  /// 切换指定窗的横/竖方向；胶囊同时锚定到该窗。
  void toggleZoomHorizontal(int owner) {
    _zoomHorizontalByOwner[owner] = !zoomHorizontalFor(owner);
    _zoomBadgeOwner = owner;
    _notifyZoomBadge();
  }

  /// 窗口数量/层级变了，胶囊条占位重新从默认值量起。
  void resetSubChipBand() {
    if ((subChipBand - KlineViewport.subIndicatorChipBand).abs() < 0.5) return;
    subChipBand = KlineViewport.subIndicatorChipBand;
    notifyListeners();
  }

  /// 广播十字线。`barIdx` 是 bars 下标（各窗共享同一份 bars），
  /// `price` 是该像素对应的价格（其余窗用自己的价格区间反算 y）。
  ///
  /// [ownerLevel] 为层级窗身份（旧口径）；[ownerKey] 为真实窗口身份
  /// （K线画板传 slot，因为它的多个周期窗 displayLevel 都是 0）。
  /// [matchMode] 决定用哪套联动语义，默认 [CrosshairMatchMode.levelIdx]；
  /// 两套口径都只广播信息，**绝不碰任何窗视口**。
  /// [barTimeMs] 为主窗十字线那根 K 的时间戳，供其它周期窗对位。
  /// [tooltip] 为十字信息是否打开：鼠标跨窗后信息跟着新主窗走。
  /// [anchorTimeMs] 为轮盘「向后移动」松手留下的冻结起点竖线时间戳。
  void publishCrosshair({
    required bool on,
    int? barIdx,
    double? price,
    int? ownerLevel,
    bool tooltip = false,
    int? ownerKey,
    CrosshairMatchMode? matchMode,
    int? barTimeMs,
    bool dataFrozen = false,
    int? frozenTimeMs,
    int? anchorTimeMs,
  }) {
    if (!on) {
      final changed = _crosshairOn ||
          _crosshairBarIdx != null ||
          _crosshairTooltip ||
          _crosshairAnchorTimeMs != null;
      _crosshairOn = false;
      _crosshairBarIdx = null;
      _crosshairPrice = null;
      _crosshairOwnerLevel = null;
      _crosshairOwnerKey = null;
      _crosshairTooltip = false;
      _crosshairBarTimeMs = null;
      _crosshairDataFrozen = false;
      _crosshairFrozenTimeMs = null;
      _crosshairAnchorTimeMs = null;
      _crosshairMatchMode = CrosshairMatchMode.levelIdx;
      if (changed) notifyListeners();
      return;
    }

    final effectiveOwner = ownerKey ?? ownerLevel;
    final mode = matchMode ?? CrosshairMatchMode.levelIdx;
    final wasOn = _crosshairOn;
    final ownerChanged = effectiveOwner != null &&
        effectiveOwner != _crosshairOwnerKey;
    final modeChanged = mode != _crosshairMatchMode;
    final tooltipChanged = _crosshairTooltip != tooltip;
    final frozenChanged = _crosshairDataFrozen != dataFrozen ||
        _crosshairFrozenTimeMs != frozenTimeMs ||
        _crosshairAnchorTimeMs != anchorTimeMs;
    final visualChanged = !wasOn ||
        _crosshairBarIdx != barIdx ||
        _crosshairPrice != price ||
        _crosshairBarTimeMs != barTimeMs;
    final structuralBefore = !wasOn ||
        ownerChanged ||
        modeChanged ||
        tooltipChanged ||
        frozenChanged;

    _crosshairOn = true;
    _crosshairBarIdx = barIdx;
    _crosshairPrice = price;
    _crosshairTooltip = tooltip;
    _crosshairDataFrozen = dataFrozen;
    _crosshairFrozenTimeMs = frozenTimeMs;
    _crosshairAnchorTimeMs = anchorTimeMs;
    _crosshairOwnerKey = effectiveOwner;
    _crosshairOwnerLevel = effectiveOwner;
    _crosshairMatchMode = mode;
    _crosshairBarTimeMs = barTimeMs;

    // 只广播信息，绝不碰任何窗视口：各窗始终保持自己的缩放/平移。
    // 开启/换主窗只自增序号让被动窗重算，不动任何视口。
    if (effectiveOwner != null && (!wasOn || ownerChanged || modeChanged)) {
      _crosshairTakeoverSeq++;
    }

    if (structuralBefore) {
      notifyListeners();
    } else if (visualChanged) {
      // 仅坐标移动：走窄通知，不触发全窗 setState/build。
      _notifyCrosshairVisual();
    }
  }

  /// 只切换十字信息开关，不改十字线位置、不改主窗（关闭停靠面板用）。
  ///
  /// 关闭钮回调可能落在并不持有十字线的窗上，不能拿那窗的坐标/层号重新
  /// broadcast，否则会偷换主窗并把十字线位置挪走。
  void setCrosshairTooltip(bool show) {
    if (!_crosshairOn || _crosshairTooltip == show) return;
    _crosshairTooltip = show;
    notifyListeners();
  }

  @override
  void dispose() {
    _zoomBadgeTimer?.cancel();
    _zoomBadgeRevision.dispose();
    _crosshairVisualRevision.dispose();
    super.dispose();
  }
}
