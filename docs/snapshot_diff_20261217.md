# 2026-12-17 默认 002269 日线展示轨快照新旧差异（旧真包络 vs 新框沿）

## 复现与哈希
- 数据：`a_Data/.kline_cache/002269/1d_20260901093000_20261216093000.csv`（3076 B，md5 `8bc8df0f32be6607e96e55edb37c78e1`，70 根）
- 旧 DLL（改动前 HEAD `7842281a`，真包络）：md5 `927c5398307b3618d0d0454735361650`，快照 JSON 字节数 **304356**，FNV-1a32 **2322327508**
- 新 DLL（去真包络、框沿比较，生成本快照时）：md5 `5f1441e47ea3e9acd15a00b84d562c60`，快照 JSON 字节数 **318667**，FNV-1a32 **2747396583**
- 当前磁盘三处 DLL（08:51 补 Rust 单测后重编：`rust/target/release`、`windows/native`、`build/.../Debug` 同一份，判定代码未变，仅新增 `#[cfg(test)]` 单测）：md5 **`221a6c744e9e6b56128bdf13c0971c2d`**；大小 1508352 B。
- 记录总数 700（70 步 × 2 视图 × 5 层）；不同记录 **386**，相同 **314**；差异仅出现在 `frames`（142 条）与 `views`（全部 386 条）。

## 第一处差异与因果链
- 步 0/1/2 全部 30 条记录逐一相等（idx 0..29）。**第一处差异：记录 idx=30，step=3，subWindow=true，unitLevel=0**（同 step 的 idx=35 是它在 subWindow=false 的镜像）。
  - `views`：旧 `[idx0 0..3 open1.47 high1.52 low1.46 close1.47 confirmX4 dir1]` → 新 `[idx0 0..2 … confirmX3 dir1, idx1 2..3 open1.52 high1.52 low1.46 close1.46 confirmX4 dir-1]`。
  - `frames`：旧 1 条 `0..3 UNKNOWN(h1.52,l1.46) count=1 beforeFirstStandardFx=true` → 新同框 `count=2`（K0 首确认 TOP@3[0..2] 使首单元分裂成 1 根已确认腿 + 1 根进行中腿）。
- 根因：step=3 新内核 `try_pair_fx_before_first` 用高高框沿 `(1.52,1.47)` vs 右组 `(1.50,1.46)` 判出 `TOP@3[0..2]`；旧真包络 `(1.52,1.46)` 的 low 与右组相等，判不出（`k0Confirms` 旧空、新 `TOP@3[0..2]`；`k0Lines` 旧空、新 `idx0 0..2→0..2 dir1`）。
- 因果证明：
  1. 源码差异只有一个判定入口：`try_pair_fx_before_first` 对比值由 real 包络改为合并框 `high/low`（及删除开关）；无其它独立分支。
  2. 旧/新 bundle 逐 step 对拍：step 0..2 的 `frames/k0Confirms/k0Lines/levels(0..3)` 全等；step=3 首次出现差异且正是 `TOP@3[0..2]`。
  3. 影响范围按依赖深度逐层传导，且起点时间严格后移：unitLevel 0/1 自 step 3；unitLevel 2 自 step 12（K3 窗首次受 K1 层分型/单位影响）；unitLevel 3 自 step 69（K4 窗首次随 K2 层联动）；unitLevel 4 全 70 步不变。每层首次差异的 step 不早于其下层首次差异的 step，且所有差异记录都属于这组由 K0 首分型 TOP@3 起的派生层。
  4. 由于 `bundle.frames/k0Confirms/k0Lines/levels` 均为前缀输入的确定性函数，且 step>=3 每步的旧/新状态除首分型 TOP@3 及其下游外无其它输入/分支差异，后续 frames/views 差异均由该首分型及其上层传导导致。

## 按步汇总（逐条见下节）

| step | 差异记录数 | 差异 unitLevel | frames 差 | views 差 | 记录下标 idx |
|---|---|---|---|---|---|
| 3 | 4 | 0,1 | 4 | 4 | 30,31,35,36 |
| 4 | 4 | 0,1 | 4 | 4 | 40,41,45,46 |
| 5 | 4 | 0,1 | 3 | 4 | 50,51,55,56 |
| 6 | 4 | 0,1 | 3 | 4 | 60,61,65,66 |
| 7 | 4 | 0,1 | 2 | 4 | 70,71,75,76 |
| 8 | 4 | 0,1 | 2 | 4 | 80,81,85,86 |
| 9 | 4 | 0,1 | 2 | 4 | 90,91,95,96 |
| 10 | 4 | 0,1 | 2 | 4 | 100,101,105,106 |
| 11 | 4 | 0,1 | 2 | 4 | 110,111,115,116 |
| 12 | 6 | 0,1,2 | 2 | 6 | 120,121,122,125,126,127 |
| 13 | 6 | 0,1,2 | 2 | 6 | 130,131,132,135,136,137 |
| 14 | 6 | 0,1,2 | 2 | 6 | 140,141,142,145,146,147 |
| 15 | 6 | 0,1,2 | 2 | 6 | 150,151,152,155,156,157 |
| 16 | 6 | 0,1,2 | 2 | 6 | 160,161,162,165,166,167 |
| 17 | 6 | 0,1,2 | 2 | 6 | 170,171,172,175,176,177 |
| 18 | 6 | 0,1,2 | 2 | 6 | 180,181,182,185,186,187 |
| 19 | 6 | 0,1,2 | 2 | 6 | 190,191,192,195,196,197 |
| 20 | 6 | 0,1,2 | 2 | 6 | 200,201,202,205,206,207 |
| 21 | 6 | 0,1,2 | 2 | 6 | 210,211,212,215,216,217 |
| 22 | 6 | 0,1,2 | 2 | 6 | 220,221,222,225,226,227 |
| 23 | 6 | 0,1,2 | 2 | 6 | 230,231,232,235,236,237 |
| 24 | 6 | 0,1,2 | 2 | 6 | 240,241,242,245,246,247 |
| 25 | 6 | 0,1,2 | 2 | 6 | 250,251,252,255,256,257 |
| 26 | 6 | 0,1,2 | 2 | 6 | 260,261,262,265,266,267 |
| 27 | 6 | 0,1,2 | 2 | 6 | 270,271,272,275,276,277 |
| 28 | 6 | 0,1,2 | 2 | 6 | 280,281,282,285,286,287 |
| 29 | 6 | 0,1,2 | 2 | 6 | 290,291,292,295,296,297 |
| 30 | 6 | 0,1,2 | 2 | 6 | 300,301,302,305,306,307 |
| 31 | 6 | 0,1,2 | 2 | 6 | 310,311,312,315,316,317 |
| 32 | 6 | 0,1,2 | 2 | 6 | 320,321,322,325,326,327 |
| 33 | 6 | 0,1,2 | 2 | 6 | 330,331,332,335,336,337 |
| 34 | 6 | 0,1,2 | 2 | 6 | 340,341,342,345,346,347 |
| 35 | 6 | 0,1,2 | 2 | 6 | 350,351,352,355,356,357 |
| 36 | 6 | 0,1,2 | 2 | 6 | 360,361,362,365,366,367 |
| 37 | 6 | 0,1,2 | 2 | 6 | 370,371,372,375,376,377 |
| 38 | 6 | 0,1,2 | 2 | 6 | 380,381,382,385,386,387 |
| 39 | 6 | 0,1,2 | 2 | 6 | 390,391,392,395,396,397 |
| 40 | 6 | 0,1,2 | 2 | 6 | 400,401,402,405,406,407 |
| 41 | 6 | 0,1,2 | 2 | 6 | 410,411,412,415,416,417 |
| 42 | 6 | 0,1,2 | 2 | 6 | 420,421,422,425,426,427 |
| 43 | 6 | 0,1,2 | 2 | 6 | 430,431,432,435,436,437 |
| 44 | 6 | 0,1,2 | 2 | 6 | 440,441,442,445,446,447 |
| 45 | 6 | 0,1,2 | 2 | 6 | 450,451,452,455,456,457 |
| 46 | 6 | 0,1,2 | 2 | 6 | 460,461,462,465,466,467 |
| 47 | 6 | 0,1,2 | 2 | 6 | 470,471,472,475,476,477 |
| 48 | 6 | 0,1,2 | 2 | 6 | 480,481,482,485,486,487 |
| 49 | 6 | 0,1,2 | 2 | 6 | 490,491,492,495,496,497 |
| 50 | 6 | 0,1,2 | 2 | 6 | 500,501,502,505,506,507 |
| 51 | 6 | 0,1,2 | 2 | 6 | 510,511,512,515,516,517 |
| 52 | 6 | 0,1,2 | 2 | 6 | 520,521,522,525,526,527 |
| 53 | 6 | 0,1,2 | 2 | 6 | 530,531,532,535,536,537 |
| 54 | 6 | 0,1,2 | 2 | 6 | 540,541,542,545,546,547 |
| 55 | 6 | 0,1,2 | 2 | 6 | 550,551,552,555,556,557 |
| 56 | 6 | 0,1,2 | 2 | 6 | 560,561,562,565,566,567 |
| 57 | 6 | 0,1,2 | 2 | 6 | 570,571,572,575,576,577 |
| 58 | 6 | 0,1,2 | 2 | 6 | 580,581,582,585,586,587 |
| 59 | 6 | 0,1,2 | 2 | 6 | 590,591,592,595,596,597 |
| 60 | 6 | 0,1,2 | 2 | 6 | 600,601,602,605,606,607 |
| 61 | 6 | 0,1,2 | 2 | 6 | 610,611,612,615,616,617 |
| 62 | 6 | 0,1,2 | 2 | 6 | 620,621,622,625,626,627 |
| 63 | 6 | 0,1,2 | 2 | 6 | 630,631,632,635,636,637 |
| 64 | 6 | 0,1,2 | 2 | 6 | 640,641,642,645,646,647 |
| 65 | 6 | 0,1,2 | 2 | 6 | 650,651,652,655,656,657 |
| 66 | 6 | 0,1,2 | 2 | 6 | 660,661,662,665,666,667 |
| 67 | 6 | 0,1,2 | 2 | 6 | 670,671,672,675,676,677 |
| 68 | 6 | 0,1,2 | 2 | 6 | 680,681,682,685,686,687 |
| 69 | 8 | 0,1,2,3 | 4 | 8 | 690,691,692,693,695,696,697,698 |

## 逐条差异（全部 386 条；完整旧/新值见 `docs/snapshot_diff_20261217.json`）

| idx | step | subWindow | unitLevel | 差异摘要（首差处 old→new） |
|---|---|---|---|---|
| 30 | 3 | true | 0 | frames: len 1→1; 首差 frame[0] 字段count: {"count": [1, 2]}; views: len 1→2; 首差 unit[0].x2+confirmX: {"x2": [3, 2], "confirmX": [4, 3]} |
| 31 | 3 | true | 1 | frames: len 0→1; 首差 frame[0] 新增; views: len 0→1; 首差 unit[0] 新增 |
| 35 | 3 | false | 0 | frames: len 1→1; 首差 frame[0] 字段count: {"count": [1, 2]}; views: len 1→2; 首差 unit[0].x2+confirmX: {"x2": [3, 2], "confirmX": [4, 3]} |
| 36 | 3 | false | 1 | frames: len 0→1; 首差 frame[0] 新增; views: len 0→1; 首差 unit[0] 新增 |
| 40 | 4 | true | 0 | frames: len 1→1; 首差 frame[0] 字段count: {"count": [1, 2]}; views: len 1→2; 首差 unit[0].x2+close+confirmX: {"x2": [4, 2], "close": [1.49, 1.47], "confirmX": [5, 4]} |
| 41 | 4 | true | 1 | frames: len 0→1; 首差 frame[0] 新增; views: len 0→1; 首差 unit[0] 新增 |
| 45 | 4 | false | 0 | frames: len 1→1; 首差 frame[0] 字段count: {"count": [1, 2]}; views: len 1→2; 首差 unit[0].x2+close+confirmX: {"x2": [4, 2], "close": [1.49, 1.47], "confirmX": [5, 4]} |
| 46 | 4 | false | 1 | frames: len 0→1; 首差 frame[0] 新增; views: len 0→1; 首差 unit[0] 新增 |
| 50 | 5 | true | 0 | frames: len 1→1; 首差 frame[0] 字段count: {"count": [2, 3]}; views: len 2→3; 首差 unit[0].x2+close+confirmX: {"x2": [4, 2], "close": [1.49, 1.47], "confirmX": [5, 3]} |
| 51 | 5 | true | 1 | views: len 1→1; 首差 unit[0].close: {"close": [1.54, 1.53]} |
| 55 | 5 | false | 0 | frames: len 1→1; 首差 frame[0] 字段x2+high+count: {"x2": [2, 5], "high": [1.52, 1.54], "count": [1, 3]}; views: len 1→3; 首差 unit[0].confirmX: {"confirmX": [6, 3]} |
| 56 | 5 | false | 1 | frames: len 0→1; 首差 frame[0] 新增; views: len 0→1; 首差 unit[0] 新增 |
| 60 | 6 | true | 0 | frames: len 1→1; 首差 frame[0] 字段count: {"count": [2, 3]}; views: len 2→3; 首差 unit[0].x2+close+confirmX: {"x2": [4, 2], "close": [1.49, 1.47], "confirmX": [6, 3]} |
| 61 | 6 | true | 1 | views: len 1→1; 首差 unit[0].close: {"close": [1.54, 1.52]} |
| 65 | 6 | false | 0 | frames: len 1→1; 首差 frame[0] 字段x2+high+count: {"x2": [2, 6], "high": [1.52, 1.54], "count": [1, 3]}; views: len 1→3; 首差 unit[0].confirmX: {"confirmX": [7, 3]} |
| 66 | 6 | false | 1 | frames: len 0→1; 首差 frame[0] 新增; views: len 0→1; 首差 unit[0] 新增 |
| 70 | 7 | true | 0 | frames: len 1→1; 首差 frame[0] 字段count: {"count": [3, 4]}; views: len 3→4; 首差 unit[0].dir+x2+open+confirmX: {"dir": [-1, 1], "x2": [3, 2], "open": [1.52, 1.47], "confirmX": [5, 3]} |
| 71 | 7 | true | 1 | views: len 1→1; 首差 unit[0].open: {"open": [1.52, 1.47]} |
| 75 | 7 | false | 0 | frames: len 1→1; 首差 frame[0] 字段count: {"count": [3, 4]}; views: len 3→4; 首差 unit[0].dir+x2+open+confirmX: {"dir": [-1, 1], "x2": [3, 2], "open": [1.52, 1.47], "confirmX": [5, 3]} |
| 76 | 7 | false | 1 | views: len 1→1; 首差 unit[0].open: {"open": [1.52, 1.47]} |
| 80 | 8 | true | 0 | frames: len 1→1; 首差 frame[0] 字段count: {"count": [3, 4]}; views: len 3→4; 首差 unit[0].dir+x2+open+confirmX: {"dir": [-1, 1], "x2": [3, 2], "open": [1.52, 1.47], "confirmX": [5, 3]} |
| 81 | 8 | true | 1 | views: len 1→1; 首差 unit[0].open: {"open": [1.52, 1.47]} |
| 85 | 8 | false | 0 | frames: len 1→1; 首差 frame[0] 字段count: {"count": [3, 4]}; views: len 3→4; 首差 unit[0].dir+x2+open+confirmX: {"dir": [-1, 1], "x2": [3, 2], "open": [1.52, 1.47], "confirmX": [5, 3]} |
| 86 | 8 | false | 1 | views: len 1→1; 首差 unit[0].open: {"open": [1.52, 1.47]} |
| 90 | 9 | true | 0 | frames: len 1→1; 首差 frame[0] 字段count: {"count": [3, 4]}; views: len 3→4; 首差 unit[0].dir+x2+open+confirmX: {"dir": [-1, 1], "x2": [3, 2], "open": [1.52, 1.47], "confirmX": [5, 3]} |
| 91 | 9 | true | 1 | views: len 1→1; 首差 unit[0].open: {"open": [1.52, 1.47]} |
| 95 | 9 | false | 0 | frames: len 1→1; 首差 frame[0] 字段count: {"count": [3, 4]}; views: len 3→4; 首差 unit[0].dir+x2+open+confirmX: {"dir": [-1, 1], "x2": [3, 2], "open": [1.52, 1.47], "confirmX": [5, 3]} |
| 96 | 9 | false | 1 | views: len 1→1; 首差 unit[0].open: {"open": [1.52, 1.47]} |
| 100 | 10 | true | 0 | frames: len 1→1; 首差 frame[0] 字段count: {"count": [3, 4]}; views: len 3→4; 首差 unit[0].dir+x2+open+confirmX: {"dir": [-1, 1], "x2": [3, 2], "open": [1.52, 1.47], "confirmX": [5, 3]} |
| 101 | 10 | true | 1 | views: len 1→1; 首差 unit[0].open: {"open": [1.52, 1.47]} |
| 105 | 10 | false | 0 | frames: len 1→1; 首差 frame[0] 字段count: {"count": [3, 4]}; views: len 3→4; 首差 unit[0].dir+x2+open+confirmX: {"dir": [-1, 1], "x2": [3, 2], "open": [1.52, 1.47], "confirmX": [5, 3]} |
| 106 | 10 | false | 1 | views: len 1→1; 首差 unit[0].open: {"open": [1.52, 1.47]} |
| 110 | 11 | true | 0 | frames: len 1→1; 首差 frame[0] 字段count: {"count": [3, 4]}; views: len 3→4; 首差 unit[0].dir+x2+open+confirmX: {"dir": [-1, 1], "x2": [3, 2], "open": [1.52, 1.47], "confirmX": [5, 3]} |
| 111 | 11 | true | 1 | views: len 1→1; 首差 unit[0].open: {"open": [1.52, 1.47]} |
| 115 | 11 | false | 0 | frames: len 1→1; 首差 frame[0] 字段count: {"count": [3, 4]}; views: len 3→4; 首差 unit[0].dir+x2+open+confirmX: {"dir": [-1, 1], "x2": [3, 2], "open": [1.52, 1.47], "confirmX": [5, 3]} |
| 116 | 11 | false | 1 | views: len 1→1; 首差 unit[0].open: {"open": [1.52, 1.47]} |
| 120 | 12 | true | 0 | frames: len 2→2; 首差 frame[0] 字段count: {"count": [3, 4]}; views: len 4→5; 首差 unit[0].dir+x2+open+confirmX: {"dir": [-1, 1], "x2": [3, 2], "open": [1.52, 1.47], "confirmX": [5, 3]} |
| 121 | 12 | true | 1 | views: len 2→2; 首差 unit[0].open: {"open": [1.52, 1.47]} |
| 122 | 12 | true | 2 | views: len 1→1; 首差 unit[0].open: {"open": [1.52, 1.47]} |
| 125 | 12 | false | 0 | frames: len 2→2; 首差 frame[0] 字段count: {"count": [3, 4]}; views: len 4→5; 首差 unit[0].dir+x2+open+confirmX: {"dir": [-1, 1], "x2": [3, 2], "open": [1.52, 1.47], "confirmX": [5, 3]} |
| 126 | 12 | false | 1 | views: len 2→2; 首差 unit[0].open: {"open": [1.52, 1.47]} |
| 127 | 12 | false | 2 | views: len 1→1; 首差 unit[0].open: {"open": [1.52, 1.47]} |
| 130 | 13 | true | 0 | frames: len 2→2; 首差 frame[0] 字段count: {"count": [3, 4]}; views: len 4→5; 首差 unit[0].dir+x2+open+confirmX: {"dir": [-1, 1], "x2": [3, 2], "open": [1.52, 1.47], "confirmX": [5, 3]} |
| 131 | 13 | true | 1 | views: len 2→2; 首差 unit[0].open: {"open": [1.52, 1.47]} |
| 132 | 13 | true | 2 | views: len 1→1; 首差 unit[0].open: {"open": [1.52, 1.47]} |
| 135 | 13 | false | 0 | frames: len 2→2; 首差 frame[0] 字段count: {"count": [3, 4]}; views: len 4→5; 首差 unit[0].dir+x2+open+confirmX: {"dir": [-1, 1], "x2": [3, 2], "open": [1.52, 1.47], "confirmX": [5, 3]} |
| 136 | 13 | false | 1 | views: len 2→2; 首差 unit[0].open: {"open": [1.52, 1.47]} |
| 137 | 13 | false | 2 | views: len 1→1; 首差 unit[0].open: {"open": [1.52, 1.47]} |
| 140 | 14 | true | 0 | frames: len 2→2; 首差 frame[0] 字段count: {"count": [3, 4]}; views: len 4→5; 首差 unit[0].dir+x2+open+confirmX: {"dir": [-1, 1], "x2": [3, 2], "open": [1.52, 1.47], "confirmX": [5, 3]} |
| 141 | 14 | true | 1 | views: len 2→2; 首差 unit[0].open: {"open": [1.52, 1.47]} |
| 142 | 14 | true | 2 | views: len 1→1; 首差 unit[0].open: {"open": [1.52, 1.47]} |
| 145 | 14 | false | 0 | frames: len 2→2; 首差 frame[0] 字段count: {"count": [3, 4]}; views: len 4→5; 首差 unit[0].dir+x2+open+confirmX: {"dir": [-1, 1], "x2": [3, 2], "open": [1.52, 1.47], "confirmX": [5, 3]} |
| 146 | 14 | false | 1 | views: len 2→2; 首差 unit[0].open: {"open": [1.52, 1.47]} |
| 147 | 14 | false | 2 | views: len 1→1; 首差 unit[0].open: {"open": [1.52, 1.47]} |
| 150 | 15 | true | 0 | frames: len 2→2; 首差 frame[0] 字段count: {"count": [3, 4]}; views: len 4→5; 首差 unit[0].dir+x2+open+confirmX: {"dir": [-1, 1], "x2": [3, 2], "open": [1.52, 1.47], "confirmX": [5, 3]} |
| 151 | 15 | true | 1 | views: len 2→2; 首差 unit[0].open: {"open": [1.52, 1.47]} |
| 152 | 15 | true | 2 | views: len 1→1; 首差 unit[0].open: {"open": [1.52, 1.47]} |
| 155 | 15 | false | 0 | frames: len 2→2; 首差 frame[0] 字段count: {"count": [3, 4]}; views: len 4→5; 首差 unit[0].dir+x2+open+confirmX: {"dir": [-1, 1], "x2": [3, 2], "open": [1.52, 1.47], "confirmX": [5, 3]} |
| 156 | 15 | false | 1 | views: len 2→2; 首差 unit[0].open: {"open": [1.52, 1.47]} |
| 157 | 15 | false | 2 | views: len 1→1; 首差 unit[0].open: {"open": [1.52, 1.47]} |
| 160 | 16 | true | 0 | frames: len 2→2; 首差 frame[0] 字段count: {"count": [3, 4]}; views: len 5→6; 首差 unit[0].dir+x2+open+confirmX: {"dir": [-1, 1], "x2": [3, 2], "open": [1.52, 1.47], "confirmX": [5, 3]} |
| 161 | 16 | true | 1 | views: len 2→2; 首差 unit[0].open: {"open": [1.52, 1.47]} |
| 162 | 16 | true | 2 | views: len 1→1; 首差 unit[0].open: {"open": [1.52, 1.47]} |
| 165 | 16 | false | 0 | frames: len 2→2; 首差 frame[0] 字段count: {"count": [3, 4]}; views: len 5→6; 首差 unit[0].dir+x2+open+confirmX: {"dir": [-1, 1], "x2": [3, 2], "open": [1.52, 1.47], "confirmX": [5, 3]} |
| 166 | 16 | false | 1 | views: len 2→2; 首差 unit[0].open: {"open": [1.52, 1.47]} |
| 167 | 16 | false | 2 | views: len 1→1; 首差 unit[0].open: {"open": [1.52, 1.47]} |
| 170 | 17 | true | 0 | frames: len 2→2; 首差 frame[0] 字段count: {"count": [3, 4]}; views: len 5→6; 首差 unit[0].dir+x2+open+confirmX: {"dir": [-1, 1], "x2": [3, 2], "open": [1.52, 1.47], "confirmX": [5, 3]} |
| 171 | 17 | true | 1 | views: len 2→2; 首差 unit[0].open: {"open": [1.52, 1.47]} |
| 172 | 17 | true | 2 | views: len 1→1; 首差 unit[0].open: {"open": [1.52, 1.47]} |
| 175 | 17 | false | 0 | frames: len 2→2; 首差 frame[0] 字段count: {"count": [3, 4]}; views: len 5→6; 首差 unit[0].dir+x2+open+confirmX: {"dir": [-1, 1], "x2": [3, 2], "open": [1.52, 1.47], "confirmX": [5, 3]} |
| 176 | 17 | false | 1 | views: len 2→2; 首差 unit[0].open: {"open": [1.52, 1.47]} |
| 177 | 17 | false | 2 | views: len 1→1; 首差 unit[0].open: {"open": [1.52, 1.47]} |
| 180 | 18 | true | 0 | frames: len 2→2; 首差 frame[0] 字段count: {"count": [3, 4]}; views: len 5→6; 首差 unit[0].dir+x2+open+confirmX: {"dir": [-1, 1], "x2": [3, 2], "open": [1.52, 1.47], "confirmX": [5, 3]} |
| 181 | 18 | true | 1 | views: len 2→2; 首差 unit[0].open: {"open": [1.52, 1.47]} |
| 182 | 18 | true | 2 | views: len 1→1; 首差 unit[0].open: {"open": [1.52, 1.47]} |
| 185 | 18 | false | 0 | frames: len 2→2; 首差 frame[0] 字段count: {"count": [3, 4]}; views: len 5→6; 首差 unit[0].dir+x2+open+confirmX: {"dir": [-1, 1], "x2": [3, 2], "open": [1.52, 1.47], "confirmX": [5, 3]} |
| 186 | 18 | false | 1 | views: len 2→2; 首差 unit[0].open: {"open": [1.52, 1.47]} |
| 187 | 18 | false | 2 | views: len 1→1; 首差 unit[0].open: {"open": [1.52, 1.47]} |
| 190 | 19 | true | 0 | frames: len 2→2; 首差 frame[0] 字段count: {"count": [3, 4]}; views: len 5→6; 首差 unit[0].dir+x2+open+confirmX: {"dir": [-1, 1], "x2": [3, 2], "open": [1.52, 1.47], "confirmX": [5, 3]} |
| 191 | 19 | true | 1 | views: len 2→2; 首差 unit[0].open: {"open": [1.52, 1.47]} |
| 192 | 19 | true | 2 | views: len 1→1; 首差 unit[0].open: {"open": [1.52, 1.47]} |
| 195 | 19 | false | 0 | frames: len 2→2; 首差 frame[0] 字段count: {"count": [3, 4]}; views: len 5→6; 首差 unit[0].dir+x2+open+confirmX: {"dir": [-1, 1], "x2": [3, 2], "open": [1.52, 1.47], "confirmX": [5, 3]} |
| 196 | 19 | false | 1 | views: len 2→2; 首差 unit[0].open: {"open": [1.52, 1.47]} |
| 197 | 19 | false | 2 | views: len 1→1; 首差 unit[0].open: {"open": [1.52, 1.47]} |
| 200 | 20 | true | 0 | frames: len 2→2; 首差 frame[0] 字段count: {"count": [3, 4]}; views: len 5→6; 首差 unit[0].dir+x2+open+confirmX: {"dir": [-1, 1], "x2": [3, 2], "open": [1.52, 1.47], "confirmX": [5, 3]} |
| 201 | 20 | true | 1 | views: len 2→2; 首差 unit[0].open: {"open": [1.52, 1.47]} |
| 202 | 20 | true | 2 | views: len 1→1; 首差 unit[0].open: {"open": [1.52, 1.47]} |
| 205 | 20 | false | 0 | frames: len 2→2; 首差 frame[0] 字段count: {"count": [3, 4]}; views: len 5→6; 首差 unit[0].dir+x2+open+confirmX: {"dir": [-1, 1], "x2": [3, 2], "open": [1.52, 1.47], "confirmX": [5, 3]} |
| 206 | 20 | false | 1 | views: len 2→2; 首差 unit[0].open: {"open": [1.52, 1.47]} |
| 207 | 20 | false | 2 | views: len 1→1; 首差 unit[0].open: {"open": [1.52, 1.47]} |
| 210 | 21 | true | 0 | frames: len 2→2; 首差 frame[0] 字段count: {"count": [3, 4]}; views: len 6→7; 首差 unit[0].dir+x2+open+confirmX: {"dir": [-1, 1], "x2": [3, 2], "open": [1.52, 1.47], "confirmX": [5, 3]} |
| 211 | 21 | true | 1 | views: len 2→2; 首差 unit[0].open: {"open": [1.52, 1.47]} |
| 212 | 21 | true | 2 | views: len 1→1; 首差 unit[0].open: {"open": [1.52, 1.47]} |
| 215 | 21 | false | 0 | frames: len 2→2; 首差 frame[0] 字段count: {"count": [3, 4]}; views: len 6→7; 首差 unit[0].dir+x2+open+confirmX: {"dir": [-1, 1], "x2": [3, 2], "open": [1.52, 1.47], "confirmX": [5, 3]} |
| 216 | 21 | false | 1 | views: len 2→2; 首差 unit[0].open: {"open": [1.52, 1.47]} |
| 217 | 21 | false | 2 | views: len 1→1; 首差 unit[0].open: {"open": [1.52, 1.47]} |
| 220 | 22 | true | 0 | frames: len 2→2; 首差 frame[0] 字段count: {"count": [3, 4]}; views: len 6→7; 首差 unit[0].dir+x2+open+confirmX: {"dir": [-1, 1], "x2": [3, 2], "open": [1.52, 1.47], "confirmX": [5, 3]} |
| 221 | 22 | true | 1 | views: len 2→2; 首差 unit[0].open: {"open": [1.52, 1.47]} |
| 222 | 22 | true | 2 | views: len 1→1; 首差 unit[0].open: {"open": [1.52, 1.47]} |
| 225 | 22 | false | 0 | frames: len 2→2; 首差 frame[0] 字段count: {"count": [3, 4]}; views: len 6→7; 首差 unit[0].dir+x2+open+confirmX: {"dir": [-1, 1], "x2": [3, 2], "open": [1.52, 1.47], "confirmX": [5, 3]} |
| 226 | 22 | false | 1 | views: len 2→2; 首差 unit[0].open: {"open": [1.52, 1.47]} |
| 227 | 22 | false | 2 | views: len 1→1; 首差 unit[0].open: {"open": [1.52, 1.47]} |
| 230 | 23 | true | 0 | frames: len 2→2; 首差 frame[0] 字段count: {"count": [3, 4]}; views: len 6→7; 首差 unit[0].dir+x2+open+confirmX: {"dir": [-1, 1], "x2": [3, 2], "open": [1.52, 1.47], "confirmX": [5, 3]} |
| 231 | 23 | true | 1 | views: len 2→2; 首差 unit[0].open: {"open": [1.52, 1.47]} |
| 232 | 23 | true | 2 | views: len 1→1; 首差 unit[0].open: {"open": [1.52, 1.47]} |
| 235 | 23 | false | 0 | frames: len 2→2; 首差 frame[0] 字段count: {"count": [3, 4]}; views: len 6→7; 首差 unit[0].dir+x2+open+confirmX: {"dir": [-1, 1], "x2": [3, 2], "open": [1.52, 1.47], "confirmX": [5, 3]} |
| 236 | 23 | false | 1 | views: len 2→2; 首差 unit[0].open: {"open": [1.52, 1.47]} |
| 237 | 23 | false | 2 | views: len 1→1; 首差 unit[0].open: {"open": [1.52, 1.47]} |
| 240 | 24 | true | 0 | frames: len 2→2; 首差 frame[0] 字段count: {"count": [3, 4]}; views: len 7→8; 首差 unit[0].dir+x2+open+confirmX: {"dir": [-1, 1], "x2": [3, 2], "open": [1.52, 1.47], "confirmX": [5, 3]} |
| 241 | 24 | true | 1 | views: len 2→2; 首差 unit[0].open: {"open": [1.52, 1.47]} |
| 242 | 24 | true | 2 | views: len 1→1; 首差 unit[0].open: {"open": [1.52, 1.47]} |
| 245 | 24 | false | 0 | frames: len 2→2; 首差 frame[0] 字段count: {"count": [3, 4]}; views: len 7→8; 首差 unit[0].dir+x2+open+confirmX: {"dir": [-1, 1], "x2": [3, 2], "open": [1.52, 1.47], "confirmX": [5, 3]} |
| 246 | 24 | false | 1 | views: len 2→2; 首差 unit[0].open: {"open": [1.52, 1.47]} |
| 247 | 24 | false | 2 | views: len 1→1; 首差 unit[0].open: {"open": [1.52, 1.47]} |
| 250 | 25 | true | 0 | frames: len 2→2; 首差 frame[0] 字段count: {"count": [3, 4]}; views: len 8→9; 首差 unit[0].dir+x2+open+confirmX: {"dir": [-1, 1], "x2": [3, 2], "open": [1.52, 1.47], "confirmX": [5, 3]} |
| 251 | 25 | true | 1 | views: len 2→2; 首差 unit[0].open: {"open": [1.52, 1.47]} |
| 252 | 25 | true | 2 | views: len 1→1; 首差 unit[0].open: {"open": [1.52, 1.47]} |
| 255 | 25 | false | 0 | frames: len 2→2; 首差 frame[0] 字段count: {"count": [3, 4]}; views: len 8→9; 首差 unit[0].dir+x2+open+confirmX: {"dir": [-1, 1], "x2": [3, 2], "open": [1.52, 1.47], "confirmX": [5, 3]} |
| 256 | 25 | false | 1 | views: len 2→2; 首差 unit[0].open: {"open": [1.52, 1.47]} |
| 257 | 25 | false | 2 | views: len 1→1; 首差 unit[0].open: {"open": [1.52, 1.47]} |
| 260 | 26 | true | 0 | frames: len 2→2; 首差 frame[0] 字段count: {"count": [3, 4]}; views: len 9→10; 首差 unit[0].dir+x2+open+confirmX: {"dir": [-1, 1], "x2": [3, 2], "open": [1.52, 1.47], "confirmX": [5, 3]} |
| 261 | 26 | true | 1 | views: len 2→2; 首差 unit[0].open: {"open": [1.52, 1.47]} |
| 262 | 26 | true | 2 | views: len 1→1; 首差 unit[0].open: {"open": [1.52, 1.47]} |
| 265 | 26 | false | 0 | frames: len 2→2; 首差 frame[0] 字段count: {"count": [3, 4]}; views: len 9→10; 首差 unit[0].dir+x2+open+confirmX: {"dir": [-1, 1], "x2": [3, 2], "open": [1.52, 1.47], "confirmX": [5, 3]} |
| 266 | 26 | false | 1 | views: len 2→2; 首差 unit[0].open: {"open": [1.52, 1.47]} |
| 267 | 26 | false | 2 | views: len 1→1; 首差 unit[0].open: {"open": [1.52, 1.47]} |
| 270 | 27 | true | 0 | frames: len 2→2; 首差 frame[0] 字段count: {"count": [3, 4]}; views: len 9→10; 首差 unit[0].dir+x2+open+confirmX: {"dir": [-1, 1], "x2": [3, 2], "open": [1.52, 1.47], "confirmX": [5, 3]} |
| 271 | 27 | true | 1 | views: len 2→2; 首差 unit[0].open: {"open": [1.52, 1.47]} |
| 272 | 27 | true | 2 | views: len 1→1; 首差 unit[0].open: {"open": [1.52, 1.47]} |
| 275 | 27 | false | 0 | frames: len 2→2; 首差 frame[0] 字段count: {"count": [3, 4]}; views: len 9→10; 首差 unit[0].dir+x2+open+confirmX: {"dir": [-1, 1], "x2": [3, 2], "open": [1.52, 1.47], "confirmX": [5, 3]} |
| 276 | 27 | false | 1 | views: len 2→2; 首差 unit[0].open: {"open": [1.52, 1.47]} |
| 277 | 27 | false | 2 | views: len 1→1; 首差 unit[0].open: {"open": [1.52, 1.47]} |
| 280 | 28 | true | 0 | frames: len 2→2; 首差 frame[0] 字段count: {"count": [3, 4]}; views: len 9→10; 首差 unit[0].dir+x2+open+confirmX: {"dir": [-1, 1], "x2": [3, 2], "open": [1.52, 1.47], "confirmX": [5, 3]} |
| 281 | 28 | true | 1 | views: len 2→2; 首差 unit[0].open: {"open": [1.52, 1.47]} |
| 282 | 28 | true | 2 | views: len 1→1; 首差 unit[0].open: {"open": [1.52, 1.47]} |
| 285 | 28 | false | 0 | frames: len 2→2; 首差 frame[0] 字段count: {"count": [3, 4]}; views: len 9→10; 首差 unit[0].dir+x2+open+confirmX: {"dir": [-1, 1], "x2": [3, 2], "open": [1.52, 1.47], "confirmX": [5, 3]} |
| 286 | 28 | false | 1 | views: len 2→2; 首差 unit[0].open: {"open": [1.52, 1.47]} |
| 287 | 28 | false | 2 | views: len 1→1; 首差 unit[0].open: {"open": [1.52, 1.47]} |
| 290 | 29 | true | 0 | frames: len 2→2; 首差 frame[0] 字段count: {"count": [3, 4]}; views: len 9→10; 首差 unit[0].dir+x2+open+confirmX: {"dir": [-1, 1], "x2": [3, 2], "open": [1.52, 1.47], "confirmX": [5, 3]} |
| 291 | 29 | true | 1 | views: len 2→2; 首差 unit[0].open: {"open": [1.52, 1.47]} |
| 292 | 29 | true | 2 | views: len 1→1; 首差 unit[0].open: {"open": [1.52, 1.47]} |
| 295 | 29 | false | 0 | frames: len 2→2; 首差 frame[0] 字段count: {"count": [3, 4]}; views: len 9→10; 首差 unit[0].dir+x2+open+confirmX: {"dir": [-1, 1], "x2": [3, 2], "open": [1.52, 1.47], "confirmX": [5, 3]} |
| 296 | 29 | false | 1 | views: len 2→2; 首差 unit[0].open: {"open": [1.52, 1.47]} |
| 297 | 29 | false | 2 | views: len 1→1; 首差 unit[0].open: {"open": [1.52, 1.47]} |
| 300 | 30 | true | 0 | frames: len 2→2; 首差 frame[0] 字段count: {"count": [3, 4]}; views: len 10→11; 首差 unit[0].dir+x2+open+confirmX: {"dir": [-1, 1], "x2": [3, 2], "open": [1.52, 1.47], "confirmX": [5, 3]} |
| 301 | 30 | true | 1 | views: len 2→2; 首差 unit[0].open: {"open": [1.52, 1.47]} |
| 302 | 30 | true | 2 | views: len 1→1; 首差 unit[0].open: {"open": [1.52, 1.47]} |
| 305 | 30 | false | 0 | frames: len 2→2; 首差 frame[0] 字段count: {"count": [3, 4]}; views: len 10→11; 首差 unit[0].dir+x2+open+confirmX: {"dir": [-1, 1], "x2": [3, 2], "open": [1.52, 1.47], "confirmX": [5, 3]} |
| 306 | 30 | false | 1 | views: len 2→2; 首差 unit[0].open: {"open": [1.52, 1.47]} |
| 307 | 30 | false | 2 | views: len 1→1; 首差 unit[0].open: {"open": [1.52, 1.47]} |
| 310 | 31 | true | 0 | frames: len 2→2; 首差 frame[0] 字段count: {"count": [3, 4]}; views: len 11→12; 首差 unit[0].dir+x2+open+confirmX: {"dir": [-1, 1], "x2": [3, 2], "open": [1.52, 1.47], "confirmX": [5, 3]} |
| 311 | 31 | true | 1 | views: len 2→2; 首差 unit[0].open: {"open": [1.52, 1.47]} |
| 312 | 31 | true | 2 | views: len 1→1; 首差 unit[0].open: {"open": [1.52, 1.47]} |
| 315 | 31 | false | 0 | frames: len 2→2; 首差 frame[0] 字段count: {"count": [3, 4]}; views: len 11→12; 首差 unit[0].dir+x2+open+confirmX: {"dir": [-1, 1], "x2": [3, 2], "open": [1.52, 1.47], "confirmX": [5, 3]} |
| 316 | 31 | false | 1 | views: len 2→2; 首差 unit[0].open: {"open": [1.52, 1.47]} |
| 317 | 31 | false | 2 | views: len 1→1; 首差 unit[0].open: {"open": [1.52, 1.47]} |
| 320 | 32 | true | 0 | frames: len 2→2; 首差 frame[0] 字段count: {"count": [3, 4]}; views: len 11→12; 首差 unit[0].dir+x2+open+confirmX: {"dir": [-1, 1], "x2": [3, 2], "open": [1.52, 1.47], "confirmX": [5, 3]} |
| 321 | 32 | true | 1 | views: len 2→2; 首差 unit[0].open: {"open": [1.52, 1.47]} |
| 322 | 32 | true | 2 | views: len 1→1; 首差 unit[0].open: {"open": [1.52, 1.47]} |
| 325 | 32 | false | 0 | frames: len 2→2; 首差 frame[0] 字段count: {"count": [3, 4]}; views: len 11→12; 首差 unit[0].dir+x2+open+confirmX: {"dir": [-1, 1], "x2": [3, 2], "open": [1.52, 1.47], "confirmX": [5, 3]} |
| 326 | 32 | false | 1 | views: len 2→2; 首差 unit[0].open: {"open": [1.52, 1.47]} |
| 327 | 32 | false | 2 | views: len 1→1; 首差 unit[0].open: {"open": [1.52, 1.47]} |
| 330 | 33 | true | 0 | frames: len 2→2; 首差 frame[0] 字段count: {"count": [3, 4]}; views: len 12→13; 首差 unit[0].dir+x2+open+confirmX: {"dir": [-1, 1], "x2": [3, 2], "open": [1.52, 1.47], "confirmX": [5, 3]} |
| 331 | 33 | true | 1 | views: len 2→2; 首差 unit[0].open: {"open": [1.52, 1.47]} |
| 332 | 33 | true | 2 | views: len 1→1; 首差 unit[0].open: {"open": [1.52, 1.47]} |
| 335 | 33 | false | 0 | frames: len 2→2; 首差 frame[0] 字段count: {"count": [3, 4]}; views: len 12→13; 首差 unit[0].dir+x2+open+confirmX: {"dir": [-1, 1], "x2": [3, 2], "open": [1.52, 1.47], "confirmX": [5, 3]} |
| 336 | 33 | false | 1 | views: len 2→2; 首差 unit[0].open: {"open": [1.52, 1.47]} |
| 337 | 33 | false | 2 | views: len 1→1; 首差 unit[0].open: {"open": [1.52, 1.47]} |
| 340 | 34 | true | 0 | frames: len 2→2; 首差 frame[0] 字段count: {"count": [3, 4]}; views: len 12→13; 首差 unit[0].dir+x2+open+confirmX: {"dir": [-1, 1], "x2": [3, 2], "open": [1.52, 1.47], "confirmX": [5, 3]} |
| 341 | 34 | true | 1 | views: len 2→2; 首差 unit[0].open: {"open": [1.52, 1.47]} |
| 342 | 34 | true | 2 | views: len 1→1; 首差 unit[0].open: {"open": [1.52, 1.47]} |
| 345 | 34 | false | 0 | frames: len 2→2; 首差 frame[0] 字段count: {"count": [3, 4]}; views: len 12→13; 首差 unit[0].dir+x2+open+confirmX: {"dir": [-1, 1], "x2": [3, 2], "open": [1.52, 1.47], "confirmX": [5, 3]} |
| 346 | 34 | false | 1 | views: len 2→2; 首差 unit[0].open: {"open": [1.52, 1.47]} |
| 347 | 34 | false | 2 | views: len 1→1; 首差 unit[0].open: {"open": [1.52, 1.47]} |
| 350 | 35 | true | 0 | frames: len 2→2; 首差 frame[0] 字段count: {"count": [3, 4]}; views: len 12→13; 首差 unit[0].dir+x2+open+confirmX: {"dir": [-1, 1], "x2": [3, 2], "open": [1.52, 1.47], "confirmX": [5, 3]} |
| 351 | 35 | true | 1 | views: len 2→2; 首差 unit[0].open: {"open": [1.52, 1.47]} |
| 352 | 35 | true | 2 | views: len 1→1; 首差 unit[0].open: {"open": [1.52, 1.47]} |
| 355 | 35 | false | 0 | frames: len 2→2; 首差 frame[0] 字段count: {"count": [3, 4]}; views: len 12→13; 首差 unit[0].dir+x2+open+confirmX: {"dir": [-1, 1], "x2": [3, 2], "open": [1.52, 1.47], "confirmX": [5, 3]} |
| 356 | 35 | false | 1 | views: len 2→2; 首差 unit[0].open: {"open": [1.52, 1.47]} |
| 357 | 35 | false | 2 | views: len 1→1; 首差 unit[0].open: {"open": [1.52, 1.47]} |
| 360 | 36 | true | 0 | frames: len 2→2; 首差 frame[0] 字段count: {"count": [3, 4]}; views: len 13→14; 首差 unit[0].dir+x2+open+confirmX: {"dir": [-1, 1], "x2": [3, 2], "open": [1.52, 1.47], "confirmX": [5, 3]} |
| 361 | 36 | true | 1 | views: len 2→2; 首差 unit[0].open: {"open": [1.52, 1.47]} |
| 362 | 36 | true | 2 | views: len 1→1; 首差 unit[0].open: {"open": [1.52, 1.47]} |
| 365 | 36 | false | 0 | frames: len 2→2; 首差 frame[0] 字段count: {"count": [3, 4]}; views: len 13→14; 首差 unit[0].dir+x2+open+confirmX: {"dir": [-1, 1], "x2": [3, 2], "open": [1.52, 1.47], "confirmX": [5, 3]} |
| 366 | 36 | false | 1 | views: len 2→2; 首差 unit[0].open: {"open": [1.52, 1.47]} |
| 367 | 36 | false | 2 | views: len 1→1; 首差 unit[0].open: {"open": [1.52, 1.47]} |
| 370 | 37 | true | 0 | frames: len 2→2; 首差 frame[0] 字段count: {"count": [3, 4]}; views: len 13→14; 首差 unit[0].dir+x2+open+confirmX: {"dir": [-1, 1], "x2": [3, 2], "open": [1.52, 1.47], "confirmX": [5, 3]} |
| 371 | 37 | true | 1 | views: len 2→2; 首差 unit[0].open: {"open": [1.52, 1.47]} |
| 372 | 37 | true | 2 | views: len 1→1; 首差 unit[0].open: {"open": [1.52, 1.47]} |
| 375 | 37 | false | 0 | frames: len 2→2; 首差 frame[0] 字段count: {"count": [3, 4]}; views: len 13→14; 首差 unit[0].dir+x2+open+confirmX: {"dir": [-1, 1], "x2": [3, 2], "open": [1.52, 1.47], "confirmX": [5, 3]} |
| 376 | 37 | false | 1 | views: len 2→2; 首差 unit[0].open: {"open": [1.52, 1.47]} |
| 377 | 37 | false | 2 | views: len 1→1; 首差 unit[0].open: {"open": [1.52, 1.47]} |
| 380 | 38 | true | 0 | frames: len 2→2; 首差 frame[0] 字段count: {"count": [3, 4]}; views: len 13→14; 首差 unit[0].dir+x2+open+confirmX: {"dir": [-1, 1], "x2": [3, 2], "open": [1.52, 1.47], "confirmX": [5, 3]} |
| 381 | 38 | true | 1 | views: len 2→2; 首差 unit[0].open: {"open": [1.52, 1.47]} |
| 382 | 38 | true | 2 | views: len 1→1; 首差 unit[0].open: {"open": [1.52, 1.47]} |
| 385 | 38 | false | 0 | frames: len 2→2; 首差 frame[0] 字段count: {"count": [3, 4]}; views: len 13→14; 首差 unit[0].dir+x2+open+confirmX: {"dir": [-1, 1], "x2": [3, 2], "open": [1.52, 1.47], "confirmX": [5, 3]} |
| 386 | 38 | false | 1 | views: len 2→2; 首差 unit[0].open: {"open": [1.52, 1.47]} |
| 387 | 38 | false | 2 | views: len 1→1; 首差 unit[0].open: {"open": [1.52, 1.47]} |
| 390 | 39 | true | 0 | frames: len 2→2; 首差 frame[0] 字段count: {"count": [3, 4]}; views: len 14→15; 首差 unit[0].dir+x2+open+confirmX: {"dir": [-1, 1], "x2": [3, 2], "open": [1.52, 1.47], "confirmX": [5, 3]} |
| 391 | 39 | true | 1 | views: len 2→2; 首差 unit[0].open: {"open": [1.52, 1.47]} |
| 392 | 39 | true | 2 | views: len 1→1; 首差 unit[0].open: {"open": [1.52, 1.47]} |
| 395 | 39 | false | 0 | frames: len 2→2; 首差 frame[0] 字段count: {"count": [3, 4]}; views: len 14→15; 首差 unit[0].dir+x2+open+confirmX: {"dir": [-1, 1], "x2": [3, 2], "open": [1.52, 1.47], "confirmX": [5, 3]} |
| 396 | 39 | false | 1 | views: len 2→2; 首差 unit[0].open: {"open": [1.52, 1.47]} |
| 397 | 39 | false | 2 | views: len 1→1; 首差 unit[0].open: {"open": [1.52, 1.47]} |
| 400 | 40 | true | 0 | frames: len 2→2; 首差 frame[0] 字段count: {"count": [3, 4]}; views: len 14→15; 首差 unit[0].dir+x2+open+confirmX: {"dir": [-1, 1], "x2": [3, 2], "open": [1.52, 1.47], "confirmX": [5, 3]} |
| 401 | 40 | true | 1 | views: len 2→2; 首差 unit[0].open: {"open": [1.52, 1.47]} |
| 402 | 40 | true | 2 | views: len 1→1; 首差 unit[0].open: {"open": [1.52, 1.47]} |
| 405 | 40 | false | 0 | frames: len 2→2; 首差 frame[0] 字段count: {"count": [3, 4]}; views: len 14→15; 首差 unit[0].dir+x2+open+confirmX: {"dir": [-1, 1], "x2": [3, 2], "open": [1.52, 1.47], "confirmX": [5, 3]} |
| 406 | 40 | false | 1 | views: len 2→2; 首差 unit[0].open: {"open": [1.52, 1.47]} |
| 407 | 40 | false | 2 | views: len 1→1; 首差 unit[0].open: {"open": [1.52, 1.47]} |
| 410 | 41 | true | 0 | frames: len 2→2; 首差 frame[0] 字段count: {"count": [3, 4]}; views: len 14→15; 首差 unit[0].dir+x2+open+confirmX: {"dir": [-1, 1], "x2": [3, 2], "open": [1.52, 1.47], "confirmX": [5, 3]} |
| 411 | 41 | true | 1 | views: len 2→2; 首差 unit[0].open: {"open": [1.52, 1.47]} |
| 412 | 41 | true | 2 | views: len 1→1; 首差 unit[0].open: {"open": [1.52, 1.47]} |
| 415 | 41 | false | 0 | frames: len 2→2; 首差 frame[0] 字段count: {"count": [3, 4]}; views: len 14→15; 首差 unit[0].dir+x2+open+confirmX: {"dir": [-1, 1], "x2": [3, 2], "open": [1.52, 1.47], "confirmX": [5, 3]} |
| 416 | 41 | false | 1 | views: len 2→2; 首差 unit[0].open: {"open": [1.52, 1.47]} |
| 417 | 41 | false | 2 | views: len 1→1; 首差 unit[0].open: {"open": [1.52, 1.47]} |
| 420 | 42 | true | 0 | frames: len 2→2; 首差 frame[0] 字段count: {"count": [3, 4]}; views: len 15→16; 首差 unit[0].dir+x2+open+confirmX: {"dir": [-1, 1], "x2": [3, 2], "open": [1.52, 1.47], "confirmX": [5, 3]} |
| 421 | 42 | true | 1 | views: len 2→2; 首差 unit[0].open: {"open": [1.52, 1.47]} |
| 422 | 42 | true | 2 | views: len 1→1; 首差 unit[0].open: {"open": [1.52, 1.47]} |
| 425 | 42 | false | 0 | frames: len 2→2; 首差 frame[0] 字段count: {"count": [3, 4]}; views: len 15→16; 首差 unit[0].dir+x2+open+confirmX: {"dir": [-1, 1], "x2": [3, 2], "open": [1.52, 1.47], "confirmX": [5, 3]} |
| 426 | 42 | false | 1 | views: len 2→2; 首差 unit[0].open: {"open": [1.52, 1.47]} |
| 427 | 42 | false | 2 | views: len 1→1; 首差 unit[0].open: {"open": [1.52, 1.47]} |
| 430 | 43 | true | 0 | frames: len 2→2; 首差 frame[0] 字段count: {"count": [3, 4]}; views: len 15→16; 首差 unit[0].dir+x2+open+confirmX: {"dir": [-1, 1], "x2": [3, 2], "open": [1.52, 1.47], "confirmX": [5, 3]} |
| 431 | 43 | true | 1 | views: len 2→2; 首差 unit[0].open: {"open": [1.52, 1.47]} |
| 432 | 43 | true | 2 | views: len 1→1; 首差 unit[0].open: {"open": [1.52, 1.47]} |
| 435 | 43 | false | 0 | frames: len 2→2; 首差 frame[0] 字段count: {"count": [3, 4]}; views: len 15→16; 首差 unit[0].dir+x2+open+confirmX: {"dir": [-1, 1], "x2": [3, 2], "open": [1.52, 1.47], "confirmX": [5, 3]} |
| 436 | 43 | false | 1 | views: len 2→2; 首差 unit[0].open: {"open": [1.52, 1.47]} |
| 437 | 43 | false | 2 | views: len 1→1; 首差 unit[0].open: {"open": [1.52, 1.47]} |
| 440 | 44 | true | 0 | frames: len 2→2; 首差 frame[0] 字段count: {"count": [3, 4]}; views: len 15→16; 首差 unit[0].dir+x2+open+confirmX: {"dir": [-1, 1], "x2": [3, 2], "open": [1.52, 1.47], "confirmX": [5, 3]} |
| 441 | 44 | true | 1 | views: len 2→2; 首差 unit[0].open: {"open": [1.52, 1.47]} |
| 442 | 44 | true | 2 | views: len 1→1; 首差 unit[0].open: {"open": [1.52, 1.47]} |
| 445 | 44 | false | 0 | frames: len 2→2; 首差 frame[0] 字段count: {"count": [3, 4]}; views: len 15→16; 首差 unit[0].dir+x2+open+confirmX: {"dir": [-1, 1], "x2": [3, 2], "open": [1.52, 1.47], "confirmX": [5, 3]} |
| 446 | 44 | false | 1 | views: len 2→2; 首差 unit[0].open: {"open": [1.52, 1.47]} |
| 447 | 44 | false | 2 | views: len 1→1; 首差 unit[0].open: {"open": [1.52, 1.47]} |
| 450 | 45 | true | 0 | frames: len 2→2; 首差 frame[0] 字段count: {"count": [3, 4]}; views: len 15→16; 首差 unit[0].dir+x2+open+confirmX: {"dir": [-1, 1], "x2": [3, 2], "open": [1.52, 1.47], "confirmX": [5, 3]} |
| 451 | 45 | true | 1 | views: len 2→2; 首差 unit[0].open: {"open": [1.52, 1.47]} |
| 452 | 45 | true | 2 | views: len 1→1; 首差 unit[0].open: {"open": [1.52, 1.47]} |
| 455 | 45 | false | 0 | frames: len 2→2; 首差 frame[0] 字段count: {"count": [3, 4]}; views: len 15→16; 首差 unit[0].dir+x2+open+confirmX: {"dir": [-1, 1], "x2": [3, 2], "open": [1.52, 1.47], "confirmX": [5, 3]} |
| 456 | 45 | false | 1 | views: len 2→2; 首差 unit[0].open: {"open": [1.52, 1.47]} |
| 457 | 45 | false | 2 | views: len 1→1; 首差 unit[0].open: {"open": [1.52, 1.47]} |
| 460 | 46 | true | 0 | frames: len 2→2; 首差 frame[0] 字段count: {"count": [3, 4]}; views: len 16→17; 首差 unit[0].dir+x2+open+confirmX: {"dir": [-1, 1], "x2": [3, 2], "open": [1.52, 1.47], "confirmX": [5, 3]} |
| 461 | 46 | true | 1 | views: len 2→2; 首差 unit[0].open: {"open": [1.52, 1.47]} |
| 462 | 46 | true | 2 | views: len 1→1; 首差 unit[0].open: {"open": [1.52, 1.47]} |
| 465 | 46 | false | 0 | frames: len 2→2; 首差 frame[0] 字段count: {"count": [3, 4]}; views: len 16→17; 首差 unit[0].dir+x2+open+confirmX: {"dir": [-1, 1], "x2": [3, 2], "open": [1.52, 1.47], "confirmX": [5, 3]} |
| 466 | 46 | false | 1 | views: len 2→2; 首差 unit[0].open: {"open": [1.52, 1.47]} |
| 467 | 46 | false | 2 | views: len 1→1; 首差 unit[0].open: {"open": [1.52, 1.47]} |
| 470 | 47 | true | 0 | frames: len 2→2; 首差 frame[0] 字段count: {"count": [3, 4]}; views: len 17→18; 首差 unit[0].dir+x2+open+confirmX: {"dir": [-1, 1], "x2": [3, 2], "open": [1.52, 1.47], "confirmX": [5, 3]} |
| 471 | 47 | true | 1 | views: len 2→2; 首差 unit[0].open: {"open": [1.52, 1.47]} |
| 472 | 47 | true | 2 | views: len 1→1; 首差 unit[0].open: {"open": [1.52, 1.47]} |
| 475 | 47 | false | 0 | frames: len 2→2; 首差 frame[0] 字段count: {"count": [3, 4]}; views: len 17→18; 首差 unit[0].dir+x2+open+confirmX: {"dir": [-1, 1], "x2": [3, 2], "open": [1.52, 1.47], "confirmX": [5, 3]} |
| 476 | 47 | false | 1 | views: len 2→2; 首差 unit[0].open: {"open": [1.52, 1.47]} |
| 477 | 47 | false | 2 | views: len 1→1; 首差 unit[0].open: {"open": [1.52, 1.47]} |
| 480 | 48 | true | 0 | frames: len 2→2; 首差 frame[0] 字段count: {"count": [3, 4]}; views: len 17→18; 首差 unit[0].dir+x2+open+confirmX: {"dir": [-1, 1], "x2": [3, 2], "open": [1.52, 1.47], "confirmX": [5, 3]} |
| 481 | 48 | true | 1 | views: len 2→2; 首差 unit[0].open: {"open": [1.52, 1.47]} |
| 482 | 48 | true | 2 | views: len 1→1; 首差 unit[0].open: {"open": [1.52, 1.47]} |
| 485 | 48 | false | 0 | frames: len 2→2; 首差 frame[0] 字段count: {"count": [3, 4]}; views: len 17→18; 首差 unit[0].dir+x2+open+confirmX: {"dir": [-1, 1], "x2": [3, 2], "open": [1.52, 1.47], "confirmX": [5, 3]} |
| 486 | 48 | false | 1 | views: len 2→2; 首差 unit[0].open: {"open": [1.52, 1.47]} |
| 487 | 48 | false | 2 | views: len 1→1; 首差 unit[0].open: {"open": [1.52, 1.47]} |
| 490 | 49 | true | 0 | frames: len 2→2; 首差 frame[0] 字段count: {"count": [3, 4]}; views: len 17→18; 首差 unit[0].dir+x2+open+confirmX: {"dir": [-1, 1], "x2": [3, 2], "open": [1.52, 1.47], "confirmX": [5, 3]} |
| 491 | 49 | true | 1 | views: len 2→2; 首差 unit[0].open: {"open": [1.52, 1.47]} |
| 492 | 49 | true | 2 | views: len 1→1; 首差 unit[0].open: {"open": [1.52, 1.47]} |
| 495 | 49 | false | 0 | frames: len 2→2; 首差 frame[0] 字段count: {"count": [3, 4]}; views: len 17→18; 首差 unit[0].dir+x2+open+confirmX: {"dir": [-1, 1], "x2": [3, 2], "open": [1.52, 1.47], "confirmX": [5, 3]} |
| 496 | 49 | false | 1 | views: len 2→2; 首差 unit[0].open: {"open": [1.52, 1.47]} |
| 497 | 49 | false | 2 | views: len 1→1; 首差 unit[0].open: {"open": [1.52, 1.47]} |
| 500 | 50 | true | 0 | frames: len 2→2; 首差 frame[0] 字段count: {"count": [3, 4]}; views: len 17→18; 首差 unit[0].dir+x2+open+confirmX: {"dir": [-1, 1], "x2": [3, 2], "open": [1.52, 1.47], "confirmX": [5, 3]} |
| 501 | 50 | true | 1 | views: len 2→2; 首差 unit[0].open: {"open": [1.52, 1.47]} |
| 502 | 50 | true | 2 | views: len 1→1; 首差 unit[0].open: {"open": [1.52, 1.47]} |
| 505 | 50 | false | 0 | frames: len 2→2; 首差 frame[0] 字段count: {"count": [3, 4]}; views: len 17→18; 首差 unit[0].dir+x2+open+confirmX: {"dir": [-1, 1], "x2": [3, 2], "open": [1.52, 1.47], "confirmX": [5, 3]} |
| 506 | 50 | false | 1 | views: len 2→2; 首差 unit[0].open: {"open": [1.52, 1.47]} |
| 507 | 50 | false | 2 | views: len 1→1; 首差 unit[0].open: {"open": [1.52, 1.47]} |
| 510 | 51 | true | 0 | frames: len 2→2; 首差 frame[0] 字段count: {"count": [3, 4]}; views: len 17→18; 首差 unit[0].dir+x2+open+confirmX: {"dir": [-1, 1], "x2": [3, 2], "open": [1.52, 1.47], "confirmX": [5, 3]} |
| 511 | 51 | true | 1 | views: len 2→2; 首差 unit[0].open: {"open": [1.52, 1.47]} |
| 512 | 51 | true | 2 | views: len 1→1; 首差 unit[0].open: {"open": [1.52, 1.47]} |
| 515 | 51 | false | 0 | frames: len 2→2; 首差 frame[0] 字段count: {"count": [3, 4]}; views: len 17→18; 首差 unit[0].dir+x2+open+confirmX: {"dir": [-1, 1], "x2": [3, 2], "open": [1.52, 1.47], "confirmX": [5, 3]} |
| 516 | 51 | false | 1 | views: len 2→2; 首差 unit[0].open: {"open": [1.52, 1.47]} |
| 517 | 51 | false | 2 | views: len 1→1; 首差 unit[0].open: {"open": [1.52, 1.47]} |
| 520 | 52 | true | 0 | frames: len 2→2; 首差 frame[0] 字段count: {"count": [3, 4]}; views: len 17→18; 首差 unit[0].dir+x2+open+confirmX: {"dir": [-1, 1], "x2": [3, 2], "open": [1.52, 1.47], "confirmX": [5, 3]} |
| 521 | 52 | true | 1 | views: len 2→2; 首差 unit[0].open: {"open": [1.52, 1.47]} |
| 522 | 52 | true | 2 | views: len 1→1; 首差 unit[0].open: {"open": [1.52, 1.47]} |
| 525 | 52 | false | 0 | frames: len 2→2; 首差 frame[0] 字段count: {"count": [3, 4]}; views: len 17→18; 首差 unit[0].dir+x2+open+confirmX: {"dir": [-1, 1], "x2": [3, 2], "open": [1.52, 1.47], "confirmX": [5, 3]} |
| 526 | 52 | false | 1 | views: len 2→2; 首差 unit[0].open: {"open": [1.52, 1.47]} |
| 527 | 52 | false | 2 | views: len 1→1; 首差 unit[0].open: {"open": [1.52, 1.47]} |
| 530 | 53 | true | 0 | frames: len 2→2; 首差 frame[0] 字段count: {"count": [3, 4]}; views: len 17→18; 首差 unit[0].dir+x2+open+confirmX: {"dir": [-1, 1], "x2": [3, 2], "open": [1.52, 1.47], "confirmX": [5, 3]} |
| 531 | 53 | true | 1 | views: len 2→2; 首差 unit[0].open: {"open": [1.52, 1.47]} |
| 532 | 53 | true | 2 | views: len 1→1; 首差 unit[0].open: {"open": [1.52, 1.47]} |
| 535 | 53 | false | 0 | frames: len 2→2; 首差 frame[0] 字段count: {"count": [3, 4]}; views: len 17→18; 首差 unit[0].dir+x2+open+confirmX: {"dir": [-1, 1], "x2": [3, 2], "open": [1.52, 1.47], "confirmX": [5, 3]} |
| 536 | 53 | false | 1 | views: len 2→2; 首差 unit[0].open: {"open": [1.52, 1.47]} |
| 537 | 53 | false | 2 | views: len 1→1; 首差 unit[0].open: {"open": [1.52, 1.47]} |
| 540 | 54 | true | 0 | frames: len 2→2; 首差 frame[0] 字段count: {"count": [3, 4]}; views: len 18→19; 首差 unit[0].dir+x2+open+confirmX: {"dir": [-1, 1], "x2": [3, 2], "open": [1.52, 1.47], "confirmX": [5, 3]} |
| 541 | 54 | true | 1 | views: len 2→2; 首差 unit[0].open: {"open": [1.52, 1.47]} |
| 542 | 54 | true | 2 | views: len 1→1; 首差 unit[0].open: {"open": [1.52, 1.47]} |
| 545 | 54 | false | 0 | frames: len 2→2; 首差 frame[0] 字段count: {"count": [3, 4]}; views: len 18→19; 首差 unit[0].dir+x2+open+confirmX: {"dir": [-1, 1], "x2": [3, 2], "open": [1.52, 1.47], "confirmX": [5, 3]} |
| 546 | 54 | false | 1 | views: len 2→2; 首差 unit[0].open: {"open": [1.52, 1.47]} |
| 547 | 54 | false | 2 | views: len 1→1; 首差 unit[0].open: {"open": [1.52, 1.47]} |
| 550 | 55 | true | 0 | frames: len 2→2; 首差 frame[0] 字段count: {"count": [3, 4]}; views: len 18→19; 首差 unit[0].dir+x2+open+confirmX: {"dir": [-1, 1], "x2": [3, 2], "open": [1.52, 1.47], "confirmX": [5, 3]} |
| 551 | 55 | true | 1 | views: len 2→2; 首差 unit[0].open: {"open": [1.52, 1.47]} |
| 552 | 55 | true | 2 | views: len 1→1; 首差 unit[0].open: {"open": [1.52, 1.47]} |
| 555 | 55 | false | 0 | frames: len 2→2; 首差 frame[0] 字段count: {"count": [3, 4]}; views: len 18→19; 首差 unit[0].dir+x2+open+confirmX: {"dir": [-1, 1], "x2": [3, 2], "open": [1.52, 1.47], "confirmX": [5, 3]} |
| 556 | 55 | false | 1 | views: len 2→2; 首差 unit[0].open: {"open": [1.52, 1.47]} |
| 557 | 55 | false | 2 | views: len 1→1; 首差 unit[0].open: {"open": [1.52, 1.47]} |
| 560 | 56 | true | 0 | frames: len 2→2; 首差 frame[0] 字段count: {"count": [3, 4]}; views: len 18→19; 首差 unit[0].dir+x2+open+confirmX: {"dir": [-1, 1], "x2": [3, 2], "open": [1.52, 1.47], "confirmX": [5, 3]} |
| 561 | 56 | true | 1 | views: len 2→2; 首差 unit[0].open: {"open": [1.52, 1.47]} |
| 562 | 56 | true | 2 | views: len 1→1; 首差 unit[0].open: {"open": [1.52, 1.47]} |
| 565 | 56 | false | 0 | frames: len 2→2; 首差 frame[0] 字段count: {"count": [3, 4]}; views: len 18→19; 首差 unit[0].dir+x2+open+confirmX: {"dir": [-1, 1], "x2": [3, 2], "open": [1.52, 1.47], "confirmX": [5, 3]} |
| 566 | 56 | false | 1 | views: len 2→2; 首差 unit[0].open: {"open": [1.52, 1.47]} |
| 567 | 56 | false | 2 | views: len 1→1; 首差 unit[0].open: {"open": [1.52, 1.47]} |
| 570 | 57 | true | 0 | frames: len 2→2; 首差 frame[0] 字段count: {"count": [3, 4]}; views: len 18→19; 首差 unit[0].dir+x2+open+confirmX: {"dir": [-1, 1], "x2": [3, 2], "open": [1.52, 1.47], "confirmX": [5, 3]} |
| 571 | 57 | true | 1 | views: len 2→2; 首差 unit[0].open: {"open": [1.52, 1.47]} |
| 572 | 57 | true | 2 | views: len 1→1; 首差 unit[0].open: {"open": [1.52, 1.47]} |
| 575 | 57 | false | 0 | frames: len 2→2; 首差 frame[0] 字段count: {"count": [3, 4]}; views: len 18→19; 首差 unit[0].dir+x2+open+confirmX: {"dir": [-1, 1], "x2": [3, 2], "open": [1.52, 1.47], "confirmX": [5, 3]} |
| 576 | 57 | false | 1 | views: len 2→2; 首差 unit[0].open: {"open": [1.52, 1.47]} |
| 577 | 57 | false | 2 | views: len 1→1; 首差 unit[0].open: {"open": [1.52, 1.47]} |
| 580 | 58 | true | 0 | frames: len 2→2; 首差 frame[0] 字段count: {"count": [3, 4]}; views: len 18→19; 首差 unit[0].dir+x2+open+confirmX: {"dir": [-1, 1], "x2": [3, 2], "open": [1.52, 1.47], "confirmX": [5, 3]} |
| 581 | 58 | true | 1 | views: len 2→2; 首差 unit[0].open: {"open": [1.52, 1.47]} |
| 582 | 58 | true | 2 | views: len 1→1; 首差 unit[0].open: {"open": [1.52, 1.47]} |
| 585 | 58 | false | 0 | frames: len 2→2; 首差 frame[0] 字段count: {"count": [3, 4]}; views: len 18→19; 首差 unit[0].dir+x2+open+confirmX: {"dir": [-1, 1], "x2": [3, 2], "open": [1.52, 1.47], "confirmX": [5, 3]} |
| 586 | 58 | false | 1 | views: len 2→2; 首差 unit[0].open: {"open": [1.52, 1.47]} |
| 587 | 58 | false | 2 | views: len 1→1; 首差 unit[0].open: {"open": [1.52, 1.47]} |
| 590 | 59 | true | 0 | frames: len 2→2; 首差 frame[0] 字段count: {"count": [3, 4]}; views: len 18→19; 首差 unit[0].dir+x2+open+confirmX: {"dir": [-1, 1], "x2": [3, 2], "open": [1.52, 1.47], "confirmX": [5, 3]} |
| 591 | 59 | true | 1 | views: len 2→2; 首差 unit[0].open: {"open": [1.52, 1.47]} |
| 592 | 59 | true | 2 | views: len 1→1; 首差 unit[0].open: {"open": [1.52, 1.47]} |
| 595 | 59 | false | 0 | frames: len 2→2; 首差 frame[0] 字段count: {"count": [3, 4]}; views: len 18→19; 首差 unit[0].dir+x2+open+confirmX: {"dir": [-1, 1], "x2": [3, 2], "open": [1.52, 1.47], "confirmX": [5, 3]} |
| 596 | 59 | false | 1 | views: len 2→2; 首差 unit[0].open: {"open": [1.52, 1.47]} |
| 597 | 59 | false | 2 | views: len 1→1; 首差 unit[0].open: {"open": [1.52, 1.47]} |
| 600 | 60 | true | 0 | frames: len 2→2; 首差 frame[0] 字段count: {"count": [3, 4]}; views: len 19→20; 首差 unit[0].dir+x2+open+confirmX: {"dir": [-1, 1], "x2": [3, 2], "open": [1.52, 1.47], "confirmX": [5, 3]} |
| 601 | 60 | true | 1 | views: len 2→2; 首差 unit[0].open: {"open": [1.52, 1.47]} |
| 602 | 60 | true | 2 | views: len 1→1; 首差 unit[0].open: {"open": [1.52, 1.47]} |
| 605 | 60 | false | 0 | frames: len 2→2; 首差 frame[0] 字段count: {"count": [3, 4]}; views: len 19→20; 首差 unit[0].dir+x2+open+confirmX: {"dir": [-1, 1], "x2": [3, 2], "open": [1.52, 1.47], "confirmX": [5, 3]} |
| 606 | 60 | false | 1 | views: len 2→2; 首差 unit[0].open: {"open": [1.52, 1.47]} |
| 607 | 60 | false | 2 | views: len 1→1; 首差 unit[0].open: {"open": [1.52, 1.47]} |
| 610 | 61 | true | 0 | frames: len 2→2; 首差 frame[0] 字段count: {"count": [3, 4]}; views: len 20→21; 首差 unit[0].dir+x2+open+confirmX: {"dir": [-1, 1], "x2": [3, 2], "open": [1.52, 1.47], "confirmX": [5, 3]} |
| 611 | 61 | true | 1 | views: len 2→2; 首差 unit[0].open: {"open": [1.52, 1.47]} |
| 612 | 61 | true | 2 | views: len 1→1; 首差 unit[0].open: {"open": [1.52, 1.47]} |
| 615 | 61 | false | 0 | frames: len 2→2; 首差 frame[0] 字段count: {"count": [3, 4]}; views: len 20→21; 首差 unit[0].dir+x2+open+confirmX: {"dir": [-1, 1], "x2": [3, 2], "open": [1.52, 1.47], "confirmX": [5, 3]} |
| 616 | 61 | false | 1 | views: len 2→2; 首差 unit[0].open: {"open": [1.52, 1.47]} |
| 617 | 61 | false | 2 | views: len 1→1; 首差 unit[0].open: {"open": [1.52, 1.47]} |
| 620 | 62 | true | 0 | frames: len 2→2; 首差 frame[0] 字段count: {"count": [3, 4]}; views: len 21→22; 首差 unit[0].dir+x2+open+confirmX: {"dir": [-1, 1], "x2": [3, 2], "open": [1.52, 1.47], "confirmX": [5, 3]} |
| 621 | 62 | true | 1 | views: len 2→2; 首差 unit[0].open: {"open": [1.52, 1.47]} |
| 622 | 62 | true | 2 | views: len 1→1; 首差 unit[0].open: {"open": [1.52, 1.47]} |
| 625 | 62 | false | 0 | frames: len 2→2; 首差 frame[0] 字段count: {"count": [3, 4]}; views: len 21→22; 首差 unit[0].dir+x2+open+confirmX: {"dir": [-1, 1], "x2": [3, 2], "open": [1.52, 1.47], "confirmX": [5, 3]} |
| 626 | 62 | false | 1 | views: len 2→2; 首差 unit[0].open: {"open": [1.52, 1.47]} |
| 627 | 62 | false | 2 | views: len 1→1; 首差 unit[0].open: {"open": [1.52, 1.47]} |
| 630 | 63 | true | 0 | frames: len 2→2; 首差 frame[0] 字段count: {"count": [3, 4]}; views: len 21→22; 首差 unit[0].dir+x2+open+confirmX: {"dir": [-1, 1], "x2": [3, 2], "open": [1.52, 1.47], "confirmX": [5, 3]} |
| 631 | 63 | true | 1 | views: len 2→2; 首差 unit[0].open: {"open": [1.52, 1.47]} |
| 632 | 63 | true | 2 | views: len 1→1; 首差 unit[0].open: {"open": [1.52, 1.47]} |
| 635 | 63 | false | 0 | frames: len 2→2; 首差 frame[0] 字段count: {"count": [3, 4]}; views: len 21→22; 首差 unit[0].dir+x2+open+confirmX: {"dir": [-1, 1], "x2": [3, 2], "open": [1.52, 1.47], "confirmX": [5, 3]} |
| 636 | 63 | false | 1 | views: len 2→2; 首差 unit[0].open: {"open": [1.52, 1.47]} |
| 637 | 63 | false | 2 | views: len 1→1; 首差 unit[0].open: {"open": [1.52, 1.47]} |
| 640 | 64 | true | 0 | frames: len 2→2; 首差 frame[0] 字段count: {"count": [3, 4]}; views: len 22→23; 首差 unit[0].dir+x2+open+confirmX: {"dir": [-1, 1], "x2": [3, 2], "open": [1.52, 1.47], "confirmX": [5, 3]} |
| 641 | 64 | true | 1 | views: len 2→2; 首差 unit[0].open: {"open": [1.52, 1.47]} |
| 642 | 64 | true | 2 | views: len 1→1; 首差 unit[0].open: {"open": [1.52, 1.47]} |
| 645 | 64 | false | 0 | frames: len 2→2; 首差 frame[0] 字段count: {"count": [3, 4]}; views: len 22→23; 首差 unit[0].dir+x2+open+confirmX: {"dir": [-1, 1], "x2": [3, 2], "open": [1.52, 1.47], "confirmX": [5, 3]} |
| 646 | 64 | false | 1 | views: len 2→2; 首差 unit[0].open: {"open": [1.52, 1.47]} |
| 647 | 64 | false | 2 | views: len 1→1; 首差 unit[0].open: {"open": [1.52, 1.47]} |
| 650 | 65 | true | 0 | frames: len 2→2; 首差 frame[0] 字段count: {"count": [3, 4]}; views: len 22→23; 首差 unit[0].dir+x2+open+confirmX: {"dir": [-1, 1], "x2": [3, 2], "open": [1.52, 1.47], "confirmX": [5, 3]} |
| 651 | 65 | true | 1 | views: len 2→2; 首差 unit[0].open: {"open": [1.52, 1.47]} |
| 652 | 65 | true | 2 | views: len 1→1; 首差 unit[0].open: {"open": [1.52, 1.47]} |
| 655 | 65 | false | 0 | frames: len 2→2; 首差 frame[0] 字段count: {"count": [3, 4]}; views: len 22→23; 首差 unit[0].dir+x2+open+confirmX: {"dir": [-1, 1], "x2": [3, 2], "open": [1.52, 1.47], "confirmX": [5, 3]} |
| 656 | 65 | false | 1 | views: len 2→2; 首差 unit[0].open: {"open": [1.52, 1.47]} |
| 657 | 65 | false | 2 | views: len 1→1; 首差 unit[0].open: {"open": [1.52, 1.47]} |
| 660 | 66 | true | 0 | frames: len 2→2; 首差 frame[0] 字段count: {"count": [3, 4]}; views: len 23→24; 首差 unit[0].dir+x2+open+confirmX: {"dir": [-1, 1], "x2": [3, 2], "open": [1.52, 1.47], "confirmX": [5, 3]} |
| 661 | 66 | true | 1 | views: len 2→2; 首差 unit[0].open: {"open": [1.52, 1.47]} |
| 662 | 66 | true | 2 | views: len 1→1; 首差 unit[0].open: {"open": [1.52, 1.47]} |
| 665 | 66 | false | 0 | frames: len 2→2; 首差 frame[0] 字段count: {"count": [3, 4]}; views: len 23→24; 首差 unit[0].dir+x2+open+confirmX: {"dir": [-1, 1], "x2": [3, 2], "open": [1.52, 1.47], "confirmX": [5, 3]} |
| 666 | 66 | false | 1 | views: len 2→2; 首差 unit[0].open: {"open": [1.52, 1.47]} |
| 667 | 66 | false | 2 | views: len 1→1; 首差 unit[0].open: {"open": [1.52, 1.47]} |
| 670 | 67 | true | 0 | frames: len 3→3; 首差 frame[0] 字段count: {"count": [3, 4]}; views: len 24→25; 首差 unit[0].dir+x2+open+confirmX: {"dir": [-1, 1], "x2": [3, 2], "open": [1.52, 1.47], "confirmX": [5, 3]} |
| 671 | 67 | true | 1 | views: len 3→3; 首差 unit[0].open: {"open": [1.52, 1.47]} |
| 672 | 67 | true | 2 | views: len 2→2; 首差 unit[0].open: {"open": [1.52, 1.47]} |
| 675 | 67 | false | 0 | frames: len 3→3; 首差 frame[0] 字段count: {"count": [3, 4]}; views: len 24→25; 首差 unit[0].dir+x2+open+confirmX: {"dir": [-1, 1], "x2": [3, 2], "open": [1.52, 1.47], "confirmX": [5, 3]} |
| 676 | 67 | false | 1 | views: len 3→3; 首差 unit[0].open: {"open": [1.52, 1.47]} |
| 677 | 67 | false | 2 | views: len 2→2; 首差 unit[0].open: {"open": [1.52, 1.47]} |
| 680 | 68 | true | 0 | frames: len 3→3; 首差 frame[0] 字段count: {"count": [3, 4]}; views: len 24→25; 首差 unit[0].dir+x2+open+confirmX: {"dir": [-1, 1], "x2": [3, 2], "open": [1.52, 1.47], "confirmX": [5, 3]} |
| 681 | 68 | true | 1 | views: len 3→3; 首差 unit[0].open: {"open": [1.52, 1.47]} |
| 682 | 68 | true | 2 | views: len 2→2; 首差 unit[0].open: {"open": [1.52, 1.47]} |
| 685 | 68 | false | 0 | frames: len 3→3; 首差 frame[0] 字段count: {"count": [3, 4]}; views: len 24→25; 首差 unit[0].dir+x2+open+confirmX: {"dir": [-1, 1], "x2": [3, 2], "open": [1.52, 1.47], "confirmX": [5, 3]} |
| 686 | 68 | false | 1 | views: len 3→3; 首差 unit[0].open: {"open": [1.52, 1.47]} |
| 687 | 68 | false | 2 | views: len 2→2; 首差 unit[0].open: {"open": [1.52, 1.47]} |
| 690 | 69 | true | 0 | frames: len 3→3; 首差 frame[0] 字段count: {"count": [3, 4]}; views: len 25→26; 首差 unit[0].dir+x2+open+confirmX: {"dir": [-1, 1], "x2": [3, 2], "open": [1.52, 1.47], "confirmX": [5, 3]} |
| 691 | 69 | true | 1 | views: len 3→3; 首差 unit[0].open: {"open": [1.52, 1.47]} |
| 692 | 69 | true | 2 | views: len 2→2; 首差 unit[0].open: {"open": [1.52, 1.47]} |
| 693 | 69 | true | 3 | views: len 1→1; 首差 unit[0].open: {"open": [1.52, 1.47]} |
| 695 | 69 | false | 0 | frames: len 3→3; 首差 frame[0] 字段count: {"count": [3, 4]}; views: len 25→26; 首差 unit[0].dir+x2+open+confirmX: {"dir": [-1, 1], "x2": [3, 2], "open": [1.52, 1.47], "confirmX": [5, 3]} |
| 696 | 69 | false | 1 | frames: len 0→2; 首差 frame[0] 新增; views: len 0→3; 首差 unit[0] 新增 |
| 697 | 69 | false | 2 | frames: len 1→1; 首差 frame[0] 字段low: {"low": [1.08, 1.05]}; views: len 2→2; 首差 unit[0].open: {"open": [1.52, 1.47]} |
| 698 | 69 | false | 3 | views: len 1→1; 首差 unit[0].open: {"open": [1.52, 1.47]} |
