# 机器人验证（专属执行逻辑 · 高优先级）

> **权限（2026-10-10 起 · 用户明确要求放开；2026-11-24 再放开关闭权限）**：**默认全自动化，由 agent 全程负责**。
> **agent 拥有关闭并编译的权限**：探测到 `chan_kline` 已在运行（含用户手动在用）时，agent 可直接结束该进程再编译启动，无需再问；仍建议先记录 PID 与启动时间备查。
> 与 [`AGENTS.md`](AGENTS.md) 关系：**总则见 `AGENTS.md`**（含确认门禁、编译与重启、提交与推送）；本文件只管**机器人验证专属**的启停、界面与验收口径。  
> **编译与启动按 `AGENTS.md`「完成后 · 编译与重启」节执行**：由智能体后台（detached）跑 `build_rust.ps1`，它会自动杀旧 App、编译，并在编译成功后自动拉起新 App。

## 硬性要求：套件必须适配当下代码改动（2026-12-15 用户明确）

> **禁止**每次都拿一个与当前改动无关的旧通用套件（如 `e2e_20261010`）跑一遍就宣称「本轮机器人验证通过」。旧套件只能证明既有链路没被破坏，**不能**证明本轮新逻辑正确。

1. 每次任务开工先判断本轮改了什么，对照「当前登记套件」表：若没有覆盖本轮改动点的套件，**必须新建/更新专项套件**（suiteId 带日期，如 `chip_base_20261215`），把针对本轮新增/修改逻辑的 in-process 断言写进去。
2. 新套件必须登记在册：① `robot_verify_registry.dart` 分发；② `robot_verify_suite_meta.dart` 能力开关（是否挂 `continuous_step_freeze`）；③ 本文件「当前登记套件」表补一行说明验什么。
3. 只有旧套件确实覆盖本轮改动时才可复用，且结论里须写明复用理由。
4. 验收前核对 `last_report.json` 的 `suiteId` == 本轮套件；不一致视为验证无效，必须重跑。
5. 结论必须区分「既有失败（基线复现）」与「本轮回归」，不得用前者掩盖后者，也不得用后者否定前者。

## 人机协同（**全自动**）分工

| 步骤 | 执行者 |
|------|--------|
| 写/更新 `session.json`（`active:true` + `suiteId`） | **智能体**（默认自动，无需逐次授权） |
| **编译** | **智能体**（后台 `build_rust.ps1`，见 `AGENTS.md` 编译与重启节） |
| **打开 App**（自动进入机器人验证模式） | **智能体**（脚本编译成功后自动拉起） |
| App 内点「开始」、跑完整套件 | **App 自动** |
| 轮询 `status.json` 等待 `phase=done` | **智能体** |
| **关闭 App** | **智能体**（`robot_verify_auto.ps1` 自动关；`-NoClose` 可保留窗口） |
| 读取报告（`last_report.json` 优先，剪贴板兜底） | **智能体** |
| **分析报告、产出验收结论**（逐条列出失败项） | **智能体** |
| 是否 push | **智能体**（验收通过后可直接 push；**不通过必须如实报告，不得放宽判据放行**） |

> **已在运行的 App（2026-11-24 起）**：探测到 `chan_kline` 已在运行时，agent 有权直接关闭再编译（用户已明确授权），无需提示；`-Force` 参数保留但不再是必须。

## 界面行为

1. **启用即可见**：独立「机器人验证」窗口，步骤清单 + 进度条，确认模式已开启。  
2. **结束后**：界面**仅**显示「验证已完成」、通过/失败摘要、剪贴板提示；**不展示**报告全文。  
3. **可自动退出**：agent 全自动模式下由脚本关闭；人工旁观时仍可手动关窗。  

验证：`flutter test`（indicator_search，JSON 汇总）+ 进程内自检 + **连续单步冻结对拍**（002003 1m/tick，与主图步进同管道）；报告为 **单行 UTF-8 JSON**（剪贴板 / `last_report.json` / `last_report.txt` 同内容），`status.json` 仍为摘要。

## 覆盖边界（必读 · 2026-10-10 实测补充）

**机器人验证走的是 `RobotVerifyApp`，完全绕过主界面。**
`main.dart:123` 里 `_robotVerifyEnabled()` 为真时 `main()` 直接返回 `RobotVerifyApp(...)`，
**根本不会构建 `ChanKlineApp` / `KlineHomePage`**。

因此：

> **「E2E ALL PASS」不能作为主界面正常的证据。**

要验主界面，必须先 `a_Data/robot_verify/session.json` → `active:false`，再直接启动 exe。

**判定主界面是否崩，不用眼睛**（崩了必退进程 + 必打堆栈）：

1. `session.json` 置 `active:false`；
2. 启动 exe 并**把 stdout/stderr 重定向到文件**；
3. 等 30~60 秒，看：① 进程是否还活着 ② `Responding` 是否 `True`
   ③ 日志里有无 `EXCEPTION` / `Null check operator`。

2026-10-10 实测：进程存活 256 秒、`Responding=True`、日志无异常 → **主界面不崩**。
`widget_test` 那次空指针是**测试环境无数据源、K 线图未挂载**导致的假崩溃。

## 启用条件

1. **默认由智能体自行启用**，无需用户在场；`session.json` → `active: true` 即可。
2. 套件按当前任务选（见「当前登记套件」），**为本轮改动新建/复用的套件须登记在册**。
3. 下一任务开始前由 agent 默认把 `session.json` → `active: false`；同一 `suiteId` 可保留套件定义。

## 一键全自动化（推荐入口）

```powershell
# 写 session.json -> 后台编译 -> 启动 App -> 轮询 -> 自动关 App -> 读报告 -> 打印结论
powershell -NoProfile -File CHAN_RUST/scripts/robot_verify_auto.ps1 -SuiteId <suiteId>
```

| 参数 | 作用 |
| --- | --- |
| `-SuiteId` | 要跑哪个套件（写入 `session.json`）；默认取 `session.json` 里已有值 |
| `-SkipBuild` | 跳过编译（App 已是本轮最新产物时用，省时间） |
| `-NoClose` | 跑完**不关 App**（人工旁观时用） |
| `-TimeoutSec` | 轮询超时上限，默认 1800 秒 |
| `-Json` | 只把报告 JSON 打到标准输出，便于 agent 解析 |

**报告读取优先级**：`last_report.json` → `last_report.txt` → 剪贴板。
**结论判定**：agent 读 `ok` 字段；任一 phase `ok:false` 即整体不通过，
`skipped` 视同通过（但要在结论里如实注明「被跳过的项」）。

## 启动方式

- 首次启用：复制 `a_Data/robot_verify/session.json.example` → `session.json`（后者仅本机，已 gitignore），再将 `active` 设为 `true`。  
- `session.json` 为 `active: true` 时，启动 App 即进入机器人验证。  
- 可选环境变量：`CHAN_REPO_ROOT`、`CHAN_KLINE_ROOT`。

## 可选：仅重试取报告（不启动 App）

```powershell
powershell -NoProfile -File CHAN_RUST/scripts/robot_verify_agent_finish.ps1 -NoClose
```

（默认脚本也不关 App；`-Close` 才会结束进程。全自动场景请直接用上面的 `robot_verify_auto.ps1`。）

## 当前登记套件

| suiteId | 用途 | 连续单步冻结对拍 |
|---------|------|------------------|
| `indicator_search_opt_20260930` | 寻优枚举 2026-09-30 批次 | **是** |
| `jiyou_keypoint_20261001` | **计优**（关键点位指标统计）2026-10-01 批次 | **是** |
| **`e2e_20261010`** | **本轮 E2E**（S3 当下性 + 线型签名 + 工程治理），见下节 | **是** |
| **`early_dynamic_20261105`** | **层级早生成动态单元**（预锚）2026-11-05 批次，见下节 | **是** |
| **`chip_base_20261215`** | **筹码全历史底座 + 直方图显示优化/右侧双列并排专项**（默认 listing / test 股底座 / 同周期 / 负下标拼接 / 可见价段重采样 / 峰线+直方图同显）2026-12-15，见下节 | 否 |
| **`chip_decay_20261216`** | **筹码换手衰减 + 流通股本时间线 + FFI 测试库路径/配色测试修复专项**（衰减公式与 k 系数、配置开关默认/夹取/API 键、流通股本按日期二分、ABI 6 + chan_load_float_shares 符号、`flutter test` 无 LD_LIBRARY_PATH 跑通）2026-12-16 | 否 |
| **`crawler_levels_20261216`** | **百度价位爬虫指标专项**（ANDROID_RUST_爬虫 一期：支撑/压力短长+多空止损单槽线段；防未来 effective_date=crawl_date+1、生效日前不显示、有数据才画一槽空档不连线、止损步进未到不出现、catalog/默认开）2026-12-16 | 否 |
| **`kline_cache_20261216`** | **K 线缓存本地化专项**（移除 APP 内 GitHub 云同步开关/代理/自动 push/加载时 pull；加载后的 CSV 缓存写进仓库目录随正常提交上传；加载优先读本地缓存、其它机器 pull 后可直接命中）2026-12-16 | 否 |
| **`k1_candle_gate_20261216`** | **K1 窗口 K 蜡烛闸门修复专项**（`_withK2Dynamic` 与合并框轨共用同一判据：K1 窗口/关闭档不追加父层续接腿或动态 K，种子框档不补第二根动态 K；默认 002269 日线真实 painter 展示轨断言 K1 实际画出 25 根蜡烛并与 3 只合并框对齐）2026-12-16 | 否 |
| **`open_tip_latest_frame_20261216`** | **构建中连线开口端点新口径专项**（末段开口虚线终点改为最后盖章框之后最右一只合并框内取开口方向极值首现根，含交界 K、跳过起点同根、无更新框旧兜底；默认 002269 日线真实 painter 展示轨锁步进 66/67/68/69 的 K1 开口端点，步进 67 应为 `53@1.05 -> 67@1.14` 而非 `57@1.22`）2026-12-16 | 否 |
| **`display_track_extract_20261216`** | **步骤 A · 展示框与承载单元公共入口抽取专项**（`DisplayTrackComputer` 承接主图私有展示轨逻辑，`kline_chart` 只做委托；默认 002269 日线 70 步 × 单图/分窗 × 5 层新入口输出与旧逻辑快照逐字节一致）2026-12-16 | 否 |
| **`open_tip_pole_units_20261216`** | **步骤 B · 开口端点按承载单元取价 + 同根极点去重边界专项**（同根交界 K 推进最后盖章框身份/方向/起点端点；更新框必须是未盖章框；开口终点优先取最新框内承载单元端点，完整单元优先、仅起点同根返回 null、无单元才退回 K0；默认 002269 日线 K1 仍 `53@1.05 -> 67@1.14`，K2+ 落单元端点且不来回跳）2026-12-16 | 否 |
| **`display_track_unify_20261216`** | **步骤 C · 比值/斜率/步进节奏/回归基准/回测共用统一展示轨专项**（透传 displayFrames + poleUnits；冻结仓比值/斜率/节奏缓存版本号失效重算；默认 002269 日线产物校验 + 002003 分笔耗时对比）2026-12-16 | 否 |
| **`k0_box_edge_fx_20261217`** | **首分型前分型对比统一基于合并框边界（去掉真包络）专项**（Rust `engine.rs` 删除 `real_high`/`real_low`/`pre_first_merged`/`pre_first_fx_real`/`fx_high_low`，两元素分型直接比合并框高/低框沿；默认 002269 日线 idx=3 盖 `TOP@3[0..2]` 且 idx3 独立成框、idx=5 为 `0..2 TOP` + `3..4 BOTTOM`；默认快照按新口径重新定基）2026-12-17 | 否 |
| **`baidu_panel_20261217`** | **百度母类面板与配色专项**（「百度价位」改名「百度」母类与延伸/均线/筹码峰同级，下含短期支撑/短期压力/长期支撑/长期压力/多头止损/空头止损六项独立指标，**六项默认关闭**；指标面板展开后直接显示 Kn 层级与各母类标题行、无需再点 Kn，母类内部默认全部收起、点母类箭头才展开指标项；分窗百度并入本层区块不冒 K0 区块、各层窗口开关互相独立（本窗本地开启集，默认全关，展开百度后点击任一指标项可在本窗选中/取消且不影响其它层）；顶部名称条/图例顺序与面板从上到下一致（百度在分窗本层排最后、不前置），**图例只留图形+名称不含数值**（分窗按各层窗本地开启集并集保留「百度」组，不得删图例），**数值改在窗内指标栏对应指标名后与面板项右侧显示**（取当前步及之前最近一组已生效快照）；**十字信息含百度六项读数**且与指标栏同源；标记改版：短期三角（支撑朝上/压力朝下）、长期菱形（正方形旋转 45°）、止损空心点，三角/菱形按朝向顶点点对齐价位线；配色统一支撑侧红 `0xFFFF1744` / 压力侧绿 `0xFF00C853`）2026-12-17 | 否 |
| **`crosshair_history_20261217`** | **Ctrl + 十字线向左移动：图表不变、仅十字信息窗口随线读历史专项**（恢复 Ctrl 图表冻结：`_crosshairPaintAsOfIdx` 用按下 Ctrl 时的 `_frozenAsOf`/`_frozenBarIdx`，窗内百度/副图读数同锚冻结根；十字信息窗口不拍快照，`_tooltipRowsAllLevels` 用当前十字线 `bar.idx` 作为历史 as-of 动态重算，K0 idx 0..9 与 K1/K2/KN 各窗各自读取本层历史；Ctrl 拖线仍只移线不平移视口；多窗联动广播冻结时刻 + 移动 barIdx/timeMs）2026-12-17 | 否 |
| **`margin_20261217`** | **两融副图爬虫指标专项**（第二个爬虫指标，照百度正确模型：母类「两融」下融资净买入柱/融资余额占比线/融券余额线三项独立指标，只挂 K0、**默认全关**；防未来 effective_date=trade_date+1 自然日写死导出、每行只对齐到生效日首根 K、步进未到不显示、空值断线不填充；单图全局集、分窗每窗本地开启集互不影响且全局集两融不串窗，面板每窗入口并入本层不冒 K0 区块、母类默认折叠、项右侧数值；chip 已开启+数值，顶栏图例合成一组「两融」只图形+名称、分窗取各窗并集；十字信息含两融三项读数与指标栏同源、与开关解耦）2026-12-17 | 否 |
| **`billboard_20261217`** | **龙虎榜主图事件标记专项**（第三个爬虫指标，照百度正确模型：母类「龙虎榜」下涨幅偏离三角/跌幅偏离倒三角/振幅菱形/换手率圆点/其他方块五项独立指标，只挂 K0、**默认全关**，分类导出写死 category 列 APP 不猜；防未来 effective_date=trade_date+1 自然日写死导出、事件只对齐到生效日首根 K 不回画上榜当日、步进未到不显示不读数、同日多事件不丢横向错开纵向叠层；颜色分方向净买红贴最低价下方/净卖绿贴最高价上方/净额零灰；单图全局集、分窗每窗本地开启集互不影响且全局集不串窗，面板每窗入口并入本层不冒 K0 区块、母类默认折叠、项右侧数值；chip 已开启+数值，顶栏图例合成一组「龙虎榜」只图形+名称、分窗取各窗并集；十字信息含最近已生效事件日期/类型/净额与指标栏同源、与开关解耦）2026-12-17 | 否 |
| **`baidu_all_20261217`** | **百度全部指标批量接入专项**（用户指令统一添加、后续统一调整：主图母类「百度」新增目标价均/高/低空心五角星价格标记 + 技术事件四类经典三角/蜡烛体/指标菱形/摆动圆点形状分类型、颜色分方向看涨红贴最低价下方/看跌绿贴最高价上方/其他灰、同根多事件横向错开纵向叠层；副图五母类四十项百度评分12/百度分析4/百度资金13净额柱/百度情绪7/百度股东4，每字段独立开关、只挂 K0、**默认全关**；防未来快照 effective=crawl+1、事件 effective=event+1 自然日写死导出、只对齐生效日首根 K、步进未到不显示不读数、快照孤立点断线不连假曲线、副图多字段各自量纲归一；单图全局集、分窗每窗本地开启集互不影响且全局集不串窗，面板每窗入口并入本层、项右侧数值；chip 已开启+数值，顶栏图例百度组+副图五母类只图形+名称、分窗取各窗并集；十字读数分组汇总纳入全部字段与指标栏同源、与开关解耦）2026-12-17（2026-12-18 起断言同步为统一嵌入百度母类+二级分组、首根前事件对齐首根） | 否 |
| **`baidu_embed_20261218`** | **百度爬虫指标统一整理专项**（用户「都改」+ 追加要求：① 主图四类标记共享同根槽位列布局 `crawler_marker_columns`，目标价图外贴边+外指箭头+价位文字；② 40 副图字段改为黄金角独立配色、柱正负同色相不同透明度、十字短标签；③ 首根前快照/事件四处统一对齐首根；④ 指标选择面板：新增指标全部嵌入「百度」母类下嵌套二级子分组（主图价位/目标价/技术事件/龙虎榜，副图评分/分析/资金/情绪/股东），选择列表只显示名称不显示变量读数；⑤ 副图两融+百度每项独立面板，热路径缓存/单遍序列，main.dart 单次 load；含 `crawler_marker_columns_test.dart`、`baidu_all_picker_toggle_test.dart` 面板嵌套与去值断言、`crawler_baidu_test.dart`、`crawler_billboard_test.dart`）2026-12-18 | 否 |
| **`eastmoney_20261218`** | **东财爬虫指标接入专项**（照百度正确模型 lessons_learned 第 41 条：母类「东财」嵌套二级子分组，主图价位三项主力成本/研报目标价/大宗成交价价格标记+事件七类业绩预告/增减持/解禁/分红除权/公告/研报/涨跌停池形状分类型颜色分方向，副图六子分组二十六项千股千评/估值/诊断/财务/质押/一致预期一字段一块面板独立 y 轴；每项独立开关只挂 K0 默认全关，单图全局集分窗每窗本地集隔离，面板只显示名称无变量值，chip 数值+十字分组短名含概念/诊断文本与开关解耦，图例只图形+名称 caption 并集；每字段黄金角唯一色与百度 40 色跨源不撞；主图标记并入共享列 eastmoneyPrices/eastmoneyEvents，价格出图贴边+箭头+价位文字且箭头 y 加 plotTop 修复；防未来 effective 导出写死、首根对齐统一、步进未到不画不读、未来解禁不提前；含 `crawler_eastmoney_test.dart`、`eastmoney_picker_toggle_test.dart`、`crawler_marker_columns_test.dart` 东财 family）2026-12-18 | 否 |
| **`holder_num_20261218`** | **东财股东户数接入专项**（pachong q_holder_num 字段映射修复 HOLDER_TOTAL_NUM/TOTAL_NUM_RATIO/AVG_FREE_SHARES 后全市场回填；东财母类新增「股东户数」子分组三项股东户数/户数变化率/户均持股，副图独立开关只挂 K0 默认全关；防未来 effective=公告日 notice_date+1 严禁用报告期 end_date 提前，公告日当根不读次根读；chip/十字分组「东财股东户数」读数、图例组；含 `crawler_eastmoney_test.dart`、`eastmoney_picker_toggle_test.dart`）2026-12-18 | 否 |
| **`tv_rating_20261218`** | **TV 技术评级接入专项**（来源 TradingView，照百度/东财正确模型 lessons_learned 第 41 条：母类「TV评级」直属综合/均线/振荡器三项 + 嵌套子分组「多周期」15分钟/1小时/4小时/周线/月线综合五项，副图一字段一块面板固定量程 -1~1、五档区间红涨绿跌着色、0轴与±0.5/±0.1分界、孤立点+槽宽短段不连线；每项独立开关只挂 K0 默认全关，单图全局集分窗每窗本地集隔离，面板只显示名称无变量值，chip 数值「评分 等级」+十字分组短名与开关解耦，图例只图形+名称 caption 并集；字段黄金角唯一色与百度/东财跨源不撞；防未来 effective=snapshot_date+1 导出写死、12-15 快照 12-16 根才出现、步进截断、首根对齐统一；等级映射 >0.5强买/0.1~0.5买入/-0.1~0.1中性/-0.5~-0.1卖出/<-0.5强卖；q_tv_rating 的 rsi/macd 与原生重复不接入；含 `crawler_tv_test.dart`、`tv_picker_toggle_test.dart`）2026-12-18 | 否 |
| **`tech_settings_20261220`** | **安卓设置科技风专项**（设置外壳去五色糖果轮换改青蓝渐变 #2FE6D8→#6C8CFF + 中性灰阶、玻璃卡顶部高光+深色外发光、弹性切换/按压缩放/列表错落入场、搜索聚焦青色描边、细线箭头、渐变消隐分割线；共性组件安卓分支：下拉改底部玻璃抽屉选择器（选中辉光、>8 项搜索）、时间改滚轮年月日时分秒底部抽屉（高亮带/触感/返回值不变）、选择卡片 2~4 项改分段控制器滑动指示块、开关改渐变轨道辉光、滑杆科技风主题；桌面分支原组件不变；含 `tech_settings_controls_test.dart`、`mobile_settings_nav_test.dart`）2026-12-20 | 否 |
| **`subwindow_step_candle_20261218`** | **子窗口步进末态 K 蜡烛与十字线末根同源修复专项**（`DisplayTrackComputer._baseVirtualUnits` 统一基础虚拟单元：子窗口 `segAsOf==null` 也按 `bars.last.idx` 走 `asOfLevelVirtualK1Bars(includeBuilding:true)`，不再退回引擎 `unitBars+activeUnit`；全层 K1/K2/…/Kn 同构，默认 002269 日线 70 步 × 5 层 × 高高低低/种子框/关闭档：OFF 与 ON=末根 的 frames/views 逐项一致；步进 69 的 K2 首单元为 `0..5` 而非 `0..11`，K2 合并框保持 `0..53 TOP + 53..69 UNKNOWN`；含 `subwindow_step_candle_asof_parity_test.dart`、`display_track_extract_20261216_test.dart` 新快照定基、`k1_candle_gate_20261216_test.dart`）2026-12-18 | 否 |
| **`pipeline_state_cache_20261221`** | **缠论流水线持久状态与随机 as-of 检查点恢复专项**（校验缓存键覆盖数据/参数、只恢复不晚于目标长度的检查点、主步进会话不受历史查询回退、异步有界写盘、旧版本与临时缓存清理、恢复后各层与全量计算一致；含 `pipeline_state_cache_store_test.dart` 与 FFI 对拍）2026-12-21 | 否 |

- 注册表：`lib/robot_verify/robot_verify_registry.dart`
- 能力开关：`lib/robot_verify/robot_verify_suite_meta.dart`（`continuousStepFreeze: true` 时自动挂载 `continuous_step_freeze` 阶段）
- 对拍实现（**已保存、可单独调用**）：`lib/robot_verify/continuous_step_verify.dart` → `runContinuousStepFreezePhase`
- 计优套件实现（**已保存、可单独调用**）：`lib/robot_verify/suites/jiyou_keypoint_20261001.dart` → `runJiyouKeyPointInProcess`

### 本轮 E2E 套件（`e2e_20261010` · 2026-10-10 增补）

| 阶段 | id | 验什么 |
|------|----|--------|
| 1 | `flutter_test_e2e` | `kn_clock_causality_test.dart`（采样钟因果，含 S3 两条）+ `indicator_legend_test.dart`（线型签名） |
| 2 | **`inprocess_s3_presence`** | **本轮核心**：走**回测出信号的那条链**（`readEvalClockSeries`），逐 `asOf` 与「只喂 `bars[0..asOf]` 重算」的前缀重放对拍；另钉死「该层无段时刻不得提前报值」，并反向断言「旧最终态口径此处确实报了值」防止探针失效 |
| 3 | `inprocess_legend_signature` | 布林 `中实/上实/下虚`、唐奇安 `中长虚/上点虚/下实`、回归全虚 —— 三类签名互不相同；且**同层必须同色**（颜色不同反而说明层色体系被破坏） |
| 4 | `continuous_step_freeze` | 002003 1m + 分笔 连续单步 vs 走完瘦包 对拍（自动挂载） |

**阶段 2 为什么必须走 `readEvalClockSeries`**：`lookupTradeNumeric`（取值/tooltip）与
`readEvalClockSeries`（出信号）是**两条不同的链**，只验前者会漏掉真正的求值路径。
**前缀侧必须带自己的时钟**，否则两侧采样格点不同，比的是采样密度而不是因果性
（`lessons_learned` 第 13 条）。

### 层级早生成动态单元套件（`early_dynamic_20261105` · 2026-11-05 增补）

| 阶段 | id | 验什么 |
|------|----|--------|
| 1 | `flutter_test_early_dynamic` | `early_dynamic_unit_test.dart` + `k0_building_line_same_price_test.dart`（同价位合并框端点固定首次出现根）+ `kn_clock_causality_test.dart` |
| 2 | **`inprocess_early_dynamic_unit`** | 002003 1m 前缀构建：bar0 出现 K1 idx=0 动态；K0 首确认当根 K1 idx=0 冻结、idx=1 动态，同根 K2 idx=0 预锚；K1 首确认当根 K2 确认 + K3 idx=0 预锚；**预锚单元高低取「高高」**（区间 `[起点极点, 当步K]` 内 high=最高 high、low=最高 low，`pre_anchor_high_high_level0/level1`）；**无未来**（短前缀预锚单元与长前缀同 bar 快照逐字段一致，`pre_anchor_no_future_snapshot`）；**确认当根恢复真实 OHLC**（`confirmed_handoff_real_ohlc`，low=经典 `min(段身最低, open)`，不是动态期高高）；预锚单元只服务 K 蜡烛，不参与本层构建中连线/相邻比例；采样钟只记一次 idx=0；关闭开关后以上全部回到经典且确认结构逐层一致 |
| 3 | `continuous_step_freeze` | 002003 1m + 分笔 连续单步 vs 走完瘦包 对拍（自动挂载） |

无 `a_Data/002003` 时阶段 2/3 `skipped`（`skipReason: no_verify_data`），总评仍可通过。

### 筹码全历史底座 + 直方图显示优化专项套件（`chip_base_20261215` · 2026-12-15 增补）

> 本套件因 2026-12-15 筹码口径改动而新建，同日追加「直方图显示优化」与「右侧双列并排（峰线内 + 直方图外，可同时显示）」专项断言：**旧通用套件不覆盖本轮改动**，按本文硬性要求必须专项适配。

| 阶段 | id | 验什么 |
|------|----|--------|
| 1 | `flutter_test_chip_base` | `chip_config_test.dart`（默认 listing / JSON 往返 / 旧配置回退）+ `chenhao_chip_compute_test.dart`（负下标底座 / 未来根不改写历史快照）+ `chip_histogram_painter_test.dart`（直方图可见价段重采样 / 拉伸 gamma / 红绿分色与价签槽像素断言）+ `agent_api/agent_api_config_test.dart`（chip_base_mode 落地）。**不纳入** `chip_profile_test.dart`：其 2 条 catalog 断言在 HEAD 即失败、与本轮底座改动无关，负下标覆盖已由阶段 2 硬断言完整承接。 |
| 2 | `inprocess_chip_base` | 17 条硬断言：①默认 baseMode=listing；②旧 JSON 缺键回退 listing；③底座(负idx)参与累计 `cutoff=0` 总量=610；④`cutoff=1` 不含未来根总量=630；⑤区间口径对照只含 10；⑥陈浩吃负下标底座且未来根不改写 idx=0 快照；⑦底座缓存键按周期独立；⑧底座无 bins 三角兜底；⑨本地缓存 CSV 解析按时间排序并 idx 重排；⑪直方图档数配置默认 200、越界夹取 32..200；⑫档数驱动可见价段重采样（40/200 条、条数有限且非零）；⑬远端历史大筹码（30 元 1e9）不压扁可见柱、剖面不退化为整块色块（峰位/非零柱/拉伸比例范围）；⑭右侧窗格双列并排：单列保持 88、双列各 88 共 176 且同源共用纵轴；⑮分窗窄格（426 宽）总宽封顶窗口 38%、两列等比缩不低于单列基准。 |

连续单步对拍**不挂载**（`continuousStepFreeze: false`）——该阶段验缠论结构冻结，与本轮筹码改动无关。

### 筹码换手衰减 + 流通股本专项套件（`chip_decay_20261216` · 2026-12-16 增补）

| 阶段 | id | 验什么 |
|------|----|--------|
| 1 | `flutter_test_chip_decay` | `chip_decay_test.dart`（衰减公式/系数/缓存隔离）+ `chip_config_test.dart` + `agent_api/agent_api_config_test.dart` + `chart_level_line_style_test.dart`（主题化基线断言）+ `chan_ffi_abi_test.dart`（不设 `LD_LIBRARY_PATH` 也能加载工程内 `.so`） |
| 2 | `inprocess_chip_decay` | 6 条硬断言：衰减配置默认开启/`k=1.0`/JSON 往返与 0~5 夹取；Agent API `chip_decay`/`chip_decay_k` 解析与越界拒绝；`C_t = C_{t-1}×(1-换手率×k)+当根筹码`（关/开/k=2/cutoff 不含未来）；流通股本时间线按日期二分（上市前/当日/变更/最新）；ABI 6 且 `chan_load_float_shares` 符号可调用（非法代码返回业务错误） |

### K 线缓存本地化专项套件（`kline_cache_20261216` · 2026-12-16 增补）

| 阶段 | id | 验什么 |
|------|----|--------|
| 1 | `flutter_test_kline_cache` | `kline_cache_store_test.dart`（路径命名、CSV 写入、读写往返、`parseCsv` 乱序排序/idx 重排/坏行跳过、空输入不写盘） |
| 2 | `inprocess_kline_cache_local` | 5 条硬断言：①CSV 解析按时间升序并重排 idx；②写盘路径落在 `.kline_cache/<代码>/<周期>_<起>_<止>.csv` 且 `readBars` 读回一致；③仓库内 002269/1d/2024 全年默认缓存可被 `readBars` 命中（其它机器 pull 后可加载）；④缓存路径 `git check-ignore` 返回未忽略（随下次正常提交上传）；⑤云同步服务/设置/脚本文件已删，主界面与工作台面板不再含云同步入口或调用 |

连续单步对拍**不挂载**（`continuousStepFreeze: false`）——衰减/换手率改动不涉及缠论冻结结构。

### K1 窗口 K 蜡烛闸门修复专项套件（`k1_candle_gate_20261216` · 2026-12-16 增补）

| 阶段 | id | 验什么 |
|------|----|--------|
| 1 | `flutter_test_k1_candle_gate` | `k1_candle_gate_20261216_test.dart`（K1 窗口/关闭档/多根/单根/种子框档位的闸门判定，含动态链档位闸门 6 类）+ `k2_box_gate_isomorphism_test.dart` + `k2_dyn_legs_append_test.dart` |
| 2 | `inprocess_k1_candle_gate` | 6 条硬断言：①K1 窗口（`unitLevel=0`）多根与单根闸门均为 `none`；②关闭档（经典口径）K2 及以上多根/单根闸门均为 `none`；③K2 开启档多根走 `appendLegs`、单根且引擎≤1 走 `dynamicSecond`、动态链撑出多根不追加续接腿；④种子框档单根为 `none`（与合并框轨同口径）、多根仍 `appendLegs`，低低档单根可 `dynamicSecond`；⑤源码 `_withK2Dynamic` 三处调用点均传入 `engineUnitCount`、不再传死参数 `unifiedApplied`，入口调用 `preFirstCandleDynamicGate` 且档位闸门已接入 `_levelUnitViewsForLevel`；⑥默认 002269 日线真实数据（缓存缺失直接判失败）：引擎侧 K1 25 个虚拟单元、K2 3 个单元，展示侧跑真实 painter 展示轨，步进/十字 asOf × 分窗/单图四种组合均断言 K1 窗口实际画出 25 根蜡烛、`idx 0..24` 跨度连续覆盖 `0..69` 并与 3 只 K1 合并框对齐 |

连续单步对拍**不挂载**（`continuousStepFreeze: false`）——展示轨闸门修复不涉及缠论冻结结构。

### 构建中连线开口端点新口径专项套件（`open_tip_latest_frame_20261216` · 2026-12-16 增补）

| 阶段 | id | 验什么 |
|------|----|--------|
| 1 | `flutter_test_open_tip_latest_frame` | `open_tip_latest_frame_20261216_test.dart`（底分型/顶分型镜像、同价首现、多未盖章框取最右、交界 K 跳过、最新框只剩起点不画、无更新框旧兜底、首分型前右组框特例 8 例）+ `k2_idx1_right_group_boundary_test.dart` |
| 2 | `inprocess_open_tip_latest_frame` | 6 条硬断言：①源码接线（`linesFromStampedFrames` 调 `latestFrameOpenTipEndpoint`、旧 `preFirstStampedTipEndpoint` 已并入、K0/Kn 两处接多未盖章框调试日志、相邻比值与回归基准已注明旧口径待统一）；②顶分型镜像取最新框最低价首现根；③交界 K 为分型极点时跳过起点同根、取剩余 K 极值；④多只未盖章框取最右 `frames.last`；⑤最后盖章框即最右框保留旧扫价兜底；⑥默认 002269 日线真实 painter 展示轨步进 66/67/68/69：步进 66 为 `5@1.54 -> 53@1.05` 单条开口虚线，步进 67/68/69 为实线 `5@1.54 -> 53@1.05` + 开口虚线 `53@1.05 -> 67@1.14`（不得为 `57@1.22`），缓存缺失直接判失败 |

连续单步对拍**不挂载**（`continuousStepFreeze: false`）——开口端点取点口径修复不涉及缠论冻结结构。

**既有套件断言受影响清单**：`kn_lines_20261203`、`early_dynamic_20261105` 里的 `computeDisplayBuildingLines` 调用**未传 `displayFrames`**，走旧极点链，数值断言不因本轮口径变化（仍保持旧值）；`k1_candle_gate_20261216` 只断言 K1 蜡烛 `views/frames` 数量与对齐，不断言线的端点，预期不变。回归时若上述套件数值变化，先查是否误传了展示框，不要当成本轮正常变化放行。

### Ctrl + 十字线历史十字信息专项套件（`crosshair_history_20261217` · 2026-12-17 增补，二次修正版）

> 本轮口径（用户明确）：开启十字线+十字信息后按住 Ctrl 向左移动十字线时，**十字线所在的 K 线图保持不变**（恢复历史提交 2593ec3a / 1ba85cd5 / e786254e 的 Ctrl 图表冻结效果：图表 as-of 冻在按下 Ctrl 时的根，窗内副图与百度读数同锚冻结根）；**仅十字信息窗口跟随十字线更新**，按当前十字线所在历史根动态重算本层历史信息（K0 idx 0..9、K1/K2/KN 各窗各读本层）；Ctrl 拖线仍只移线不平移视口。

| 阶段 | id | 验什么 |
|------|----|--------|
| 1 | `flutter_test_crosshair_history` | `crosshair_ctrl_history_test.dart`（两例：①chip 轻量模式 Ctrl 向左拖动，十字信息 K0 idx 随当前根变小；②记录 `sessionAsOfBundle` 请求：拖动后同时出现冻结起始根 as-of（图表绘制不变）与当前历史根 as-of（十字信息窗重算））+ `crosshair_level_rows_test.dart`（K0/K1/K2 分窗各读本层行）+ `crosshair_time_align_test.dart`（timeMs 跨周期对位与联动） |
| 2 | `inprocess_crosshair_history` | 5 条硬断言：①源码 `_crosshairPaintAsOfIdx` 在 `_crosshairFrozen` 时返回 `_frozenAsOf`，`dataFrozen/frozenTimeMs` 广播与 `_applySyncedDataFreeze` 已恢复，控制器有 `crosshairDataFrozen/crosshairFrozenTimeMs`；②`_tooltipRowsForBar` 直接按 barIdx 重算、无 `_frozenRows` 快照，`_tooltipRowsAllLevels` 用当前 `bar.idx` 取历史 as-of；③百度/副图 chip 读数用 `_frozenBarIdx` 与图表同冻；④Ctrl 拖线前先 `_syncCrosshairFreezeFromKeyboard()` 且 `_crosshairCtrlDrag=true`/`_panning=false`；⑤联动广播冻结时刻不变而 barIdx/timeMs 随移动更新（5→2），松开 `dataFrozen:false` 清除冻结 |

连续单步对拍**不挂载**（`continuousStepFreeze: false`）——十字线交互修复不涉及缠论冻结结构。

### 计优套件的四个阶段（`jiyou_keypoint_20261001`）

| 阶段 | id | 验什么 |
|------|----|--------|
| 1 | `flutter_test_jiyou` | `flutter test test/jiyou/`（80 例：统计算子 / 关键点位收集 / 编排落盘 / 门控·诊断·差异度·复现参数 / UI 面板与对话框） |
| 2 | `inprocess_jiyou_keypoint` | 002003 1m 连续单步 → 建冻结账 → 收转折点 → 出表；15 项断言（点位去重、只收已确认、分组非空、均值夹在最小最大、中位数夹在四分位、众数命中 ≤ 样本数、同输入重跑逐字节一致、JSON/TSV 可序列化） |
| 3 | **`jiyou_contrast_walk`** | **机器人自己连续单步走到末根** → 收点 → 出表 → 顶底差异度；断言「每步只喂 1 根且步数 = K0 总根数」（`StepFreezeWalkTrace.isOneByOne`，从根上排除「一次性喂满再算」）、差异度降序单调、与手工重算对拍；`details.topContrast` 输出 Top-10 差异清单 |
| 4 | `continuous_step_freeze` | 002003 1m + 分笔 连续单步 vs 走完瘦包 对拍（自动挂载） |

无 `a_Data/002003` 时阶段 2/3/4 `skipped`（`skipReason: no_verify_data`），总评仍可通过。

**阶段 3 为什么存在**：原先「冷启动连续单步走到末根 K → 点计优 → 看顶底差异有没有洞察」只能靠人眼，且规定不许用「一键跳末」代替。现在这条由机器人自己跑完：`StepFreezeParityDriver.walkWithTrace` 在原本的逐根循环里留下轨迹（纯记录，不改任何计算语义），用它证明确实是逐根。**但「有没有洞察」是主观判断、写不成断言** —— 所以只把 Top-N 差异清单原样输出到 JSON，由人看报告判读；机器人负责证明链路正确（逐根走完 → 账是逐根冻的 → 面板第一行确实是差异最大的），不假装能理解洞察。

**计优口径（验收时按这个判）**：关键点位 = 各级别连线**已确认冻结**的转折点（顶/底）；取值 = **转折极点 K 那一行**的指标冻结值（读 `BarFeatureLookup.byIdx[poleX]`，与十字线/ML 同源），`confirmX` 只作审计不参与取值；分组 = 级别 × 顶/底 + 全部汇总；数值型给 均值/中位/标准差/最小/最大/P25/P75/众数（分桶近似，**桶命中占比低于阈值即判「无显著众数」**），类别型给精确众数 + 占比；空样本一律「—」不补 0；默认分组样本下限 3；面板默认按**顶底差异度** `|顶均值−底均值| / RMS(两组标准差)` 降序。

### 连续单步验收：含义与是否「阉割」

**含义（不是截图）**：主图 `_rebuildCombine` 冻结合并已抽到 `lib/step_freeze/step_freeze_merger.dart`（`StepFreezeSessionState` + `StepFreezeMerger`），机器人 `StepFreezeParityDriver` 与主图**同源**。逐根 K `syncTo` 后合并全类冻结仓，再与「走完瘦包」路径做签名对拍；分笔另跑探针 T1/T2（`audit_probe_assertions.dart`）。

**能否 100% 替代你在界面上「连续点单步 + 眼看主图」？** **不能。** 机器人做的是**可重复的数据对拍**，不操作 Widget、不模拟键盘点击。相对主图 `_rebuildCombine` 全链路，当前对拍是**有意收窄的子集**（不是把已有对拍逻辑砍短）：

| 已覆盖（与发布闸门单测一致） | 未覆盖（主图步进仍有、机器人未验） |
|------------------------------|-------------------------------------|
| 管道步进 / 走完瘦包末态一致 | **步退**、换股重载、仅筹码模式 |
| 1/2/N 类买卖、中枢确认/判断、分型判断 | **BS 裁决**（`bsVerdict`）合并 |
| Kn 比例、斜率、节奏会话历史 | **Math/背驰冻结仓**、截断开关 `_truncationCheck` 传入差异 |
| 002003 固定区间 1m + 分笔 | 任意代码/区间、验收探针 T1/T2 锚点（如分笔 77–114 节奏持值） |
| 末态签名 + 半程快照冻段数 | 每一根中间步的「肉眼点位」抽检（只验末态对拍，不逐步列印全历史） |
| **寻优报告头文案 + 结果面板 Tab 计数**（`indicator_search_report_header_test.dart`，含 `testWidgets`） | 报告头在**真实主图会话**下的观感（字号/换行是否溢出，仍需人眼） |
| **「内弱外强不被切点前占仓扭曲」回归**（`indicator_search_slot_distortion_test.dart`：合成信号确定性证明 + 002003 逐候选不变量） | 其它标的/区间上「差异确实发生」的样本量（非固定数据集，差异可能为 0） |
| **取消扫描**（`indicator_search_cancel_test.dart`：Runner 语义 + 真实对话框 tap「取消扫描」→「已取消」） | 取消时**正在落盘的大 TSV** 人工查看是否可读 |

**结论**：`continuous_step_verify` **没有**相对原 `run_to_end_vs_step_freeze_test` 做阉割；**有**相对「主图完整步进语义」的**范围缺口**。若要缩小缺口，应在该文件（或共享 harness）**增补**合并项/场景，而不是改 UI。

### 寻优 UI 层：已可机器人替代的 spot-check（2026-09-30 增补）

原先「请人工开寻优看一眼」的三条，**随第一阶段 `flutter_test_indicator_search` 一并跑**：

| 原人工 spot-check | 现状 | 用例 |
|------------------|------|------|
| 报告头「内外各独立重跑」文案 | ❌ **覆盖已丢失**（见下方警告） | ~~`indicator_search_report_header_test.dart`~~ **已被 `b7d0729d` 删除** |
| 「内弱外强不再被切点前占仓扭曲」 | ✅ 自动：合成信号确定性复现「切点前占仓 → 切点后买点被拒」，并证明独立重跑不拒；002003 逐候选断言外段成交根全 > 切点、笔数 ≥ 旧切单 | `indicator_search_slot_distortion_test.dart` |
| 「取消扫描」→「已已取消」 | ✅ 自动：Runner `requestCancel` 语义 + 真实 `IndicatorSearchDialog` tap「取消扫描」→ 断言阶段「已取消」、按钮消失、保留部分 TSV | `indicator_search_cancel_test.dart` |

> ### ⚠️ 覆盖回退警告（2026-10-10 核实）
>
> `b7d0729d`（2026-10-08「寻优口径切回本地版」）在**重写寻优核心约 2000 行**
> （`search_core.dart` 363 / `search_verdict_views.dart` 227 /
> `result_panel.dart` **1043 行**）的**同一次提交**里，删除了 5 个测试文件约 700 行：
>
> ```
> indicator_search_report_header_test.dart      -243
> indicator_search_inf_payoff_diag_test.dart    -212
> indicator_search_early_stop_parity_test.dart   -63
> indicator_search_oos_slice_test.dart           -88
> indicator_search_parity_test.dart              -66
> ```
>
> 连带后果：`reportHeader()`（`search_env.dart:387`）**失去唯一调用方，已成死代码**；
> 本文件上一版本却仍把它列为「已可机器人替代的 spot-check」—— **文档失真**。
>
> **`robot_verify_full_suite_test.dart` 里 `minExpected = 42` 那个魔数是报警器，
> 不是过期数字**（实测 `test/indicator_search/` 现存 24 例且全过）。
> **不要把它改成 24** —— 那等于拆掉报警器、掩盖覆盖回退。
> 正确处置是**恢复被删的测试**（注意被测 API 已在该提交大改，旧用例未必还能编译）。

仍需人眼的只剩**观感类**：报告头在真实主图会话下的换行/字号是否溢出、取消时那份大 TSV 手工打开是否可读。

> **落地要点（Widget 测试踩坑，务必照做）**
>
> 1. `path_provider` 测试环境无插件 → `pubspec.yaml` 的 `dev_dependencies` 已加
>    `path_provider_platform_interface`，测试内注入指向临时目录的假实现。
> 2. 对话框返回 `AlertDialog`，**必须 `showDialog` 挂载**；直接塞进 `body` 不会
>    渲染出按钮（`find.text('取消扫描')` 恒空）。
> 3. **FakeAsync 两面性，缺一不可**：
>    - 真实 IO / FFI（取路径、落盘、冻结）只在 `tester.runAsync()` 里推进；
>    - 扫描循环挂在 `Future.delayed(Duration.zero)` 上，属 FakeAsync 定时器，
>      **无时长 `pump()` 不会唤醒它**，点完取消后必须改用**带时长** `pump(1ms)`
>      才能推进到循环开头的取消检查。
> 4. `pump(duration)` 会把窗口内零时长定时器**一次性排空** —— 想在扫描中途插
>    手，就用**无时长** `pump()` 逐步推进（配合 `scanYieldEvery: 1`）。
> 5. 为此给生产类加了 4 个**仅测试用、生产路径为 null** 的钩子：
>    `IndicatorSearchDialog.runnerFactory` / `candidateOverride` / `scanYieldEvery`，
>    以及 `IndicatorSearchRunner.onCancelRequested`（证明取消信号真的送达了扫描器）。
>    均为可选命名参数，**不改变任何生产语义**。


无 `a_Data/002003` 时阶段 `skipped`（`skipReason: no_offline_002003`），总评仍可通过；有数据则失败即真失败。

新套件需要连续单步：在 `robot_verify_suite_meta.dart` 登记 `continuousStepFreeze: true` 即可，无需复制对拍代码。

---

*其它协作规则见 [`AGENTS.md`](AGENTS.md)。*
