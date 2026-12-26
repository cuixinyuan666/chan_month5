/// 套件能力登记：机器人验证按 suiteId 决定是否挂载各阶段（逻辑保留在 lib，按需调用）。
class RobotVerifySuiteMeta {
  const RobotVerifySuiteMeta({
    required this.id,
    this.continuousStepFreeze = false,
  });

  final String id;

  /// 是否运行 [runContinuousStepFreezePhase]（连续单步 vs 走完瘦包，数据对拍）。
  final bool continuousStepFreeze;
}

const Map<String, RobotVerifySuiteMeta> kRobotVerifySuiteMetas = {
  'indicator_search_opt_20260930': RobotVerifySuiteMeta(
    id: 'indicator_search_opt_20260930',
    continuousStepFreeze: true,
  ),
  'jiyou_keypoint_20261001': RobotVerifySuiteMeta(
    id: 'jiyou_keypoint_20261001',
    continuousStepFreeze: true,
  ),
  // 本轮（S3 当下性 + 线型签名 + 工程治理）端到端验收
  'e2e_20261010': RobotVerifySuiteMeta(
    id: 'e2e_20261010',
    continuousStepFreeze: true,
  ),
  // 层级早生成动态单元（预锚）验收
  'early_dynamic_20261105': RobotVerifySuiteMeta(
    id: 'early_dynamic_20261105',
    continuousStepFreeze: true,
  ),
  // 2026-12-15 筹码全历史底座专项（不挂连续单步：与筹码改动无关）
  'chip_base_20261215': RobotVerifySuiteMeta(
    id: 'chip_base_20261215',
    continuousStepFreeze: false,
  ),
  // 2026-12-16 筹码换手衰减 + 流通股本 + FFI 测试路径专项
  'chip_decay_20261216': RobotVerifySuiteMeta(
    id: 'chip_decay_20261216',
    continuousStepFreeze: false,
  ),
  // 2026-12-16 百度价位爬虫指标专项（防未来对齐；不挂连续单步）
  'crawler_levels_20261216': RobotVerifySuiteMeta(
    id: 'crawler_levels_20261216',
    continuousStepFreeze: false,
  ),
  // 2026-12-16 K 线缓存本地化（移除 GitHub 云同步）专项
  'kline_cache_20261216': RobotVerifySuiteMeta(
    id: 'kline_cache_20261216',
    continuousStepFreeze: false,
  ),
  // 2026-12-16 K1 窗口 K 蜡烛闸门修复（与合并框轨共用判据）专项
  'k1_candle_gate_20261216': RobotVerifySuiteMeta(
    id: 'k1_candle_gate_20261216',
    continuousStepFreeze: false,
  ),
  // 2026-12-16 构建中连线开口端点改为在最新合并框内取极值首现根专项
  'open_tip_latest_frame_20261216': RobotVerifySuiteMeta(
    id: 'open_tip_latest_frame_20261216',
    continuousStepFreeze: false,
  ),
  // 2026-12-16 步骤 A：展示框与承载单元公共入口抽取（行为零变化）
  'display_track_extract_20261216': RobotVerifySuiteMeta(
    id: 'display_track_extract_20261216',
    continuousStepFreeze: false,
  ),
  // 2026-12-16 步骤 B：开口端点按承载单元取价 + 同根极点去重边界
  'open_tip_pole_units_20261216': RobotVerifySuiteMeta(
    id: 'open_tip_pole_units_20261216',
    continuousStepFreeze: false,
  ),
  // 2026-12-16 步骤 C：比值/斜率/节奏/回归/回测共用统一展示轨
  'display_track_unify_20261216': RobotVerifySuiteMeta(
    id: 'display_track_unify_20261216',
    continuousStepFreeze: false,
  ),
  // 2026-12-17 首分型前分型对比统一基于合并框边界（去掉真包络）
  'k0_box_edge_fx_20261217': RobotVerifySuiteMeta(
    id: 'k0_box_edge_fx_20261217',
    continuousStepFreeze: false,
  ),
  // 2026-12-17 百度母类面板（六项/母类不折叠/分窗并入本层）+ 统一红绿配色
  'baidu_panel_20261217': RobotVerifySuiteMeta(
    id: 'baidu_panel_20261217',
    continuousStepFreeze: false,
  ),
  // 2026-12-17 两融副图（第二个爬虫指标：母类三项/防未来/分窗本地开关/图例十字）
  'margin_20261217': RobotVerifySuiteMeta(
    id: 'margin_20261217',
    continuousStepFreeze: false,
  ),
  // 2026-12-17 龙虎榜主图事件标记（第三个爬虫指标：母类五项/防未来/分窗本地开关/图例十字）
  'billboard_20261217': RobotVerifySuiteMeta(
    id: 'billboard_20261217',
    continuousStepFreeze: false,
  ),
  // 2026-12-17 百度全部指标批量接入（主图目标价/技术事件 + 副图五母类四十项/防未来/分窗本地开关/图例十字）
  'baidu_all_20261217': RobotVerifySuiteMeta(
    id: 'baidu_all_20261217',
    continuousStepFreeze: false,
  ),
  // 2026-12-17 Ctrl+十字线向左移动动态读取各窗历史十字信息（不再冻结数据）
  'crosshair_history_20261217': RobotVerifySuiteMeta(
    id: 'crosshair_history_20261217',
    continuousStepFreeze: false,
  ),
  // 2026-12-18 百度爬虫指标统一整理（嵌套子分组/去选择面板变量值/主图共享列/副图分面板/40色）
  'baidu_embed_20261218': RobotVerifySuiteMeta(
    id: 'baidu_embed_20261218',
    continuousStepFreeze: false,
  ),
  // 2026-12-18 东财爬虫指标接入（母类东财嵌套子分组/唯一色跨源不撞/共享列/首根统一/面板无变量值/分窗隔离）
  'eastmoney_20261218': RobotVerifySuiteMeta(
    id: 'eastmoney_20261218',
    continuousStepFreeze: false,
  ),
  // 2026-12-18 东财股东户数接入（字段映射修复回填/股东户数子分组三项/公告日+1防未来）
  'holder_num_20261218': RobotVerifySuiteMeta(
    id: 'holder_num_20261218',
    continuousStepFreeze: false,
  ),
  // 2026-12-18 TV 技术评级接入（母类TV评级直属三项+多周期五项/防未来/孤立点/等级映射/分窗隔离）
  'tv_rating_20261218': RobotVerifySuiteMeta(
    id: 'tv_rating_20261218',
    continuousStepFreeze: false,
  ),
  // 2026-12-20 安卓设置科技风（青蓝渐变/玻璃卡/底部选择器/滚轮时间/分段/辉光开关，桌面不变）
  'tech_settings_20261220': RobotVerifySuiteMeta(
    id: 'tech_settings_20261220',
    continuousStepFreeze: false,
  ),
  // 2026-12-18 子窗口步进末态 K 蜡烛与十字线末根同源修复（全层 0..5 不再误用引擎 0..11）
  'subwindow_step_candle_20261218': RobotVerifySuiteMeta(
    id: 'subwindow_step_candle_20261218',
    continuousStepFreeze: false,
  ),
  // 2026-12-21 缠论流水线状态持久缓存 + as-of 检查点恢复（全层前缀对拍）。
  'pipeline_state_cache_20261221': RobotVerifySuiteMeta(
    id: 'pipeline_state_cache_20261221',
    continuousStepFreeze: false,
  ),
};

RobotVerifySuiteMeta? metaForSuite(String suiteId) =>
    kRobotVerifySuiteMetas[suiteId];
