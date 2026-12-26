# 2026-12-17 基线对照与失败分类

## 1. Rust `cargo test -p chan_data`：改动前 HEAD vs 改动后

- 基线方法：`git worktree add` 检出改动前 HEAD `7842281a` 到临时目录；因 worktree 不含未跟踪的 `a_Data` 数据，先用 junction 将 worktree 的 `a_Data` 指向 `D:\2\chan_month5\a_Data`（与改动后同一份数据），独立 `CARGO_TARGET_DIR` 运行 `cargo test -p chan_data`。
- 改动前基线结果：**158 passed / 6 failed / 13 ignored**（`finished in 484.40s`）。
- 改动后结果：**160 passed / 6 failed / 13 ignored**（`finished in 405.38s`；多出的 2 条为本轮新增的 `pre_first_high_high_pair_fx_uses_box_edge`、`pre_first_low_low_pair_fx_uses_box_edge`，均通过）。
- 失败清单逐条一致（6 条完全相同，panic 位置与报错文本一致）：

| # | 失败测试 | 类型 | 改动前基线 panic 信息 | 改动后 |
|---|---|---|---|---|
| 1 | `offline::tests::load_001312_tick_more_bars_than_1m` | 数据缺失 | 未找到离线分笔：`a_Data/001312` 区间 2026/04/21 09:25~09:35 | 同一
| 2 | `offline::tests::load_klines_prefers_custom_ohlc_for_test` | 数据缺失 | 区间内无 K 线：2026/07/10 09:00~10:00 | 同一
| 3 | `offline::tests::load_test_stock_four_1m_bars` | 数据缺失 | 区间内无 K 线：2026/07/10 09:30~09:33:59 | 同一
| 4 | `offline::tests::test_stock_forces_file_even_if_protocol` | 数据缺失 | 区间内无 K 线：2026/07/10 09:00~10:00 | 同一
| 5 | `pipeline::tests::upper_confirm_requires_frozen_lower_unit_688687` | 数据缺失 | 未找到离线分笔：`a_Data/688687` 区间 2024/01/01~01/30 | 同一
| 6 | `buy1::tests::sell1_002003_step25_no_new_step26_1sa_step27_keeps` | 既有逻辑基线 | `buy1.rs:917`: step 43: 段 4 1Sa 的价格被回写 | 同一

**分类口径澄清**：6 条 = **5 条数据缺失类**（offline 4 条 + `pipeline::upper_confirm…_688687`） + **1 条 `buy1::sell1_002003_step25…`**。此前「数据缺失 4 条 + 688687 + buy1」与「5 条数据缺失 + buy1」只是分组表述不同，合计同为这 6 条；无遗漏、无新增失败。

## 2. Flutter 两个测试：改动后 DLL vs 改动前 DLL 对照

改动后（当前 DLL md5 `221a6c744e9e6b56128bdf13c0971c2d`）：4 passed。
改动前 DLL（md5 `927c5398307b3618d0d0454735361650`）跑同一命令失败 3 条：

1. `test/k0_box_edge_fx_20261217_test.dart :: K0 idx=3：框沿比较盖出 TOP@3[0..2]，idx3 独立成框` — Expected `'TOP'`，Actual `'UNKNOWN'`。
2. `test/k0_box_edge_fx_20261217_test.dart :: K0 idx=5：TOP@3[0..2] + BOTTOM@5[3..4]，无 0..4 合并底分型` — Expected `['0..2:TOP', '3..4:BOTTOM', '5..5:UNKNOWN']`，Actual `['0..2:UNKNOWN', '3..4:BOTTOM', '5..5:UNKNOWN']`。
3. `test/display_track_extract_20261216_test.dart :: 步骤 A：公共展示轨入口默认数据全量快照与旧逻辑逐字节一致` — Expected `<318667>`，Actual `<304356>`。
（第 4 条「真包络字段与开关已从内核源码移除」检查的是新源码文本，旧 DLL 下仍通过，不列入行为对照。）

## 3. DLL 指纹说明

- 快照差异生成时所用新 DLL：md5 `5f1441e47ea3e9acd15a00b84d562c60`。
- 08:51 补 Rust 单测后重编的当前磁盘三处 DLL（`CHAN_RUST/rust/target/release`、`windows/native`、`build/.../Debug`）：md5 均为 `221a6c744e9e6b56128bdf13c0971c2d`（1508352 B）；差异仅来自新增 `#[cfg(test)]` 单测后的重编，判定逻辑未变；机器人套件与两 Flutter 测试均用当前 DLL 重跑通过。
