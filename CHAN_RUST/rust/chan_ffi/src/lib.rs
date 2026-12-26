//! Flutter `dart:ffi` 桥：返回 JSON 字符串指针，调用方负责 `chan_free_string`。

use std::collections::{HashMap, VecDeque};
use std::ffi::{c_char, CStr, CString};
use std::path::PathBuf;
use std::ptr;
use std::sync::{Condvar, Mutex, OnceLock};

use chan_data::{
    build_kline_combine_bundle_from_state, build_kline_combine_bundle_with, chip_profile,
    default_data_root, list_stock_codes, load_klines, load_klines_with_source, load_test_ohlc_csv,
    load_float_shares,
    ml_predict_dense, read_test_default_data, resolve_data_root, save_test_minute, save_test_ohlc,
    test_minute_csv_path, test_ohlc_csv_path, write_test_default_data, KlineBar, KlinePeriod,
    LoadKlinesOut, PipelineOptions, load_klines_with_options, QuoteMode, QuoteOptions, // MARKET_PATCH_20261208
    PipelineState, TestDefaultData, TickSource, ZSConfig,
};
use serde::{Deserialize, Serialize};

#[derive(Serialize)]
struct ApiOk<T> {
    ok: bool,
    data: T,
}

#[derive(Serialize)]
struct ApiErr {
    ok: bool,
    error: String,
}

fn to_json_ok<T: Serialize>(data: T) -> *mut c_char {
    match serde_json::to_string(&ApiOk { ok: true, data }) {
        Ok(s) => CString::new(s).map(|c| c.into_raw()).unwrap_or(ptr::null_mut()),
        Err(e) => to_json_err(&e.to_string()),
    }
}

fn to_json_err(msg: &str) -> *mut c_char {
    match serde_json::to_string(&ApiErr {
        ok: false,
        error: msg.to_string(),
    }) {
        Ok(s) => CString::new(s).map(|c| c.into_raw()).unwrap_or(ptr::null_mut()),
        Err(_) => ptr::null_mut(),
    }
}

fn cstr_to_str<'a>(ptr: *const c_char) -> Option<&'a str> {
    if ptr.is_null() {
        None
    } else {
        unsafe { CStr::from_ptr(ptr).to_str().ok() }
    }
}

/// 动态库协议号：必须与 Flutter `kChanFfiAbiVersion` 相同。
/// 改管道 JSON / 冻结语义时两边一起加一，禁止静默混用旧库。
pub const CHAN_FFI_ABI_VERSION: u32 = 10; // 2026-12-21：新增稀疏步进 Delta 与批量 append

/// 返回协议号（裸 u32，不走 JSON）。缺此符号=旧库，界面应停机。
#[no_mangle]
pub extern "C" fn chan_ffi_abi_version() -> u32 {
    CHAN_FFI_ABI_VERSION
}

/// 释放 `chan_*` 返回的字符串。
#[no_mangle]
pub extern "C" fn chan_free_string(s: *mut c_char) {
    if s.is_null() {
        return;
    }
    unsafe {
        drop(CString::from_raw(s));
    }
}

/// 默认 a_Data 绝对路径（JSON `{ok,data}`）。
#[no_mangle]
pub extern "C" fn chan_default_data_root() -> *mut c_char {
    let p = default_data_root();
    to_json_ok(p.to_string_lossy().to_string())
}

/// 枚举股票代码列表。`data_root` 可空。
#[no_mangle]
pub extern "C" fn chan_list_stock_codes(data_root: *const c_char) -> *mut c_char {
    let root_s = cstr_to_str(data_root).map(|s| s.to_string());
    let root = resolve_data_root(root_s.as_deref());
    match list_stock_codes(&root) {
        Ok(codes) => to_json_ok(codes),
        Err(e) => to_json_err(&e.to_string()),
    }
}

/// 加载 K 线。period 示例：tick / 1m / 5m / 2h / 3d / 1mon / 3y。
#[no_mangle]
pub extern "C" fn chan_load_klines(
    data_root: *const c_char,
    code: *const c_char,
    begin_date: *const c_char,
    end_date: *const c_char,
    period: *const c_char,
) -> *mut c_char {
    let Some(code) = cstr_to_str(code) else {
        return to_json_err("code 不能为空");
    };
    let Some(begin_date) = cstr_to_str(begin_date) else {
        return to_json_err("begin_date 不能为空");
    };
    let Some(end_date) = cstr_to_str(end_date) else {
        return to_json_err("end_date 不能为空");
    };
    let period_s = cstr_to_str(period)
        .map(|s| s.to_string())
        .unwrap_or_else(|| "day".to_string());
    let Some(period_enum) = KlinePeriod::parse(&period_s) else {
        return to_json_err(&format!("不支持的周期: {period_s}"));
    };

    let root_s = cstr_to_str(data_root).map(|s| s.to_string());
    let root = resolve_data_root(root_s.as_deref());

    match load_klines(
        &root,
        &code,
        &begin_date,
        &end_date,
        period_enum,
    ) {
        Ok(bars) => to_json_ok(bars),
        Err(e) => to_json_err(&e.to_string()),
    }
}

/// 加载 K 线（带分笔来源与质量）。tick_source：file / protocol。
/// 返回 `{ bars, quality }`；test 股即使 protocol 也走文件。
#[no_mangle]
pub extern "C" fn chan_load_klines_ex(
    data_root: *const c_char,
    code: *const c_char,
    begin_date: *const c_char,
    end_date: *const c_char,
    period: *const c_char,
    tick_source: *const c_char,
) -> *mut c_char {
    let Some(code) = cstr_to_str(code) else {
        return to_json_err("code 不能为空");
    };
    let Some(begin_date) = cstr_to_str(begin_date) else {
        return to_json_err("begin_date 不能为空");
    };
    let Some(end_date) = cstr_to_str(end_date) else {
        return to_json_err("end_date 不能为空");
    };
    let period_s = cstr_to_str(period)
        .map(|s| s.to_string())
        .unwrap_or_else(|| "day".to_string());
    let Some(period_enum) = KlinePeriod::parse(&period_s) else {
        return to_json_err(&format!("不支持的周期: {period_s}"));
    };
    let source = TickSource::parse(cstr_to_str(tick_source));

    let root_s = cstr_to_str(data_root).map(|s| s.to_string());
    let root = resolve_data_root(root_s.as_deref());

    match load_klines_with_source(
        &root,
        code,
        begin_date,
        end_date,
        period_enum,
        source,
    ) {
        Ok(LoadKlinesOut { bars, quality }) => to_json_ok(serde_json::json!({
            "bars": bars,
            "quality": quality,
        })),
        Err(e) => to_json_err(&e.to_string()),
    }
}

/// 加载 K 线（带行情选项）。 // MARKET_PATCH_20261208
/// options_json：`{"mode":"tick|native","first_n_ticks":N,"first_n_bars":N,"full_history":bool}`；
/// mode=native → 非分笔周期直拉通达信原生 K 线；first_n_ticks>0 → 从上市日起只取前 N 根分笔；
/// first_n_bars>0 → 从上市日起只取前 N 根原生 K；full_history → 原生日线全量（上市日至最新）。
/// 优先级：full_history > first_n_bars > first_n_ticks。
/// 返回 `{ bars, quality }`，与 `chan_load_klines_ex` 相同。
#[no_mangle]
pub extern "C" fn chan_load_klines_ex2(
    data_root: *const c_char,
    code: *const c_char,
    begin_date: *const c_char,
    end_date: *const c_char,
    period: *const c_char,
    tick_source: *const c_char,
    options_json: *const c_char,
) -> *mut c_char {
    let Some(code) = cstr_to_str(code) else {
        return to_json_err("code 不能为空");
    };
    let Some(begin_date) = cstr_to_str(begin_date) else {
        return to_json_err("begin_date 不能为空");
    };
    let Some(end_date) = cstr_to_str(end_date) else {
        return to_json_err("end_date 不能为空");
    };
    let period_s = cstr_to_str(period)
        .map(|s| s.to_string())
        .unwrap_or_else(|| "day".to_string());
    let Some(period_enum) = KlinePeriod::parse(&period_s) else {
        return to_json_err(&format!("不支持的周期: {period_s}"));
    };
    let source = TickSource::parse(cstr_to_str(tick_source));

    #[derive(Deserialize, Default)]
    struct QuoteOptsReq {
        #[serde(default)]
        mode: String,
        #[serde(default)]
        first_n_ticks: u64,
        #[serde(default)]
        first_n_bars: u64,
        #[serde(default)]
        full_history: bool,
    }
    let req: QuoteOptsReq = match cstr_to_str(options_json) {
        Some(raw) if !raw.trim().is_empty() => match serde_json::from_str(raw) {
            Ok(v) => v,
            Err(e) => return to_json_err(&format!("行情选项解析失败: {e}")),
        },
        _ => QuoteOptsReq::default(),
    };
    let opts = QuoteOptions {
        mode: QuoteMode::parse(Some(req.mode.as_str())),
        first_n_ticks: req.first_n_ticks as usize,
        first_n_bars: req.first_n_bars as usize,
        full_history: req.full_history,
    };

    let root_s = cstr_to_str(data_root).map(|s| s.to_string());
    let root = resolve_data_root(root_s.as_deref());

    match load_klines_with_options(
        &root,
        code,
        begin_date,
        end_date,
        period_enum,
        source,
        opts,
    ) {
        Ok(LoadKlinesOut { bars, quality }) => to_json_ok(serde_json::json!({
            "bars": bars,
            "quality": quality,
        })),
        Err(e) => to_json_err(&e.to_string()),
    }
}

/// 保存 test 自定义 OHLC 到 `a_Data/test/custom.ohlc.csv`。
/// 入参 JSON：`{ "data_root": "...?", "bars": [KlineBar...] }`
#[no_mangle]
pub extern "C" fn chan_save_test_ohlc(req_json: *const c_char) -> *mut c_char {
    let Some(raw) = cstr_to_str(req_json) else {
        return to_json_err("req_json 不能为空");
    };
    #[derive(Deserialize)]
    struct SaveReq {
        #[serde(default)]
        data_root: Option<String>,
        bars: Vec<KlineBar>,
    }
    #[derive(Serialize)]
    struct SaveOut {
        path: String,
        count: usize,
    }
    let req: SaveReq = match serde_json::from_str(raw) {
        Ok(v) => v,
        Err(e) => return to_json_err(&format!("save_test_ohlc 解析失败: {e}")),
    };
    let root = resolve_data_root(req.data_root.as_deref());
    match save_test_ohlc(&root, &req.bars) {
        Ok(()) => {
            let path = root.join("test").join("custom.ohlc.csv");
            to_json_ok(SaveOut {
                path: path.to_string_lossy().to_string(),
                count: req.bars.len(),
            })
        }
        Err(e) => to_json_err(&e.to_string()),
    }
}

/// 保存 K 线画板的 1 分钟源文件到 `a_Data/test/custom.1m.csv`。
#[no_mangle]
pub extern "C" fn chan_save_test_minute(req_json: *const c_char) -> *mut c_char {
    let Some(raw) = cstr_to_str(req_json) else {
        return to_json_err("req_json 不能为空");
    };
    #[derive(Deserialize)]
    struct SaveReq {
        #[serde(default)]
        data_root: Option<String>,
        bars: Vec<KlineBar>,
    }
    #[derive(Serialize)]
    struct SaveOut {
        path: String,
        count: usize,
    }
    let req: SaveReq = match serde_json::from_str(raw) {
        Ok(v) => v,
        Err(e) => return to_json_err(&format!("save_test_minute 解析失败: {e}")),
    };
    let root = resolve_data_root(req.data_root.as_deref());
    match save_test_minute(&root, &req.bars) {
        Ok(()) => {
            let path = root.join("test").join("custom.1m.csv");
            to_json_ok(SaveOut {
                path: path.to_string_lossy().to_string(),
                count: req.bars.len(),
            })
        }
        Err(e) => to_json_err(&e.to_string()),
    }
}

/// 读取 test 股某一份自定义数据文件（不经周期聚合、不受默认数据影响）。
/// 入参 JSON：`{ "data_root": "...?", "kind": "minute" | "tick" }`；文件不存在返回空数组。
#[no_mangle]
pub extern "C" fn chan_load_test_csv(req_json: *const c_char) -> *mut c_char {
    let Some(raw) = cstr_to_str(req_json) else {
        return to_json_err("req_json 不能为空");
    };
    #[derive(Deserialize)]
    struct Req {
        #[serde(default)]
        data_root: Option<String>,
        kind: String,
    }
    let req: Req = match serde_json::from_str(raw) {
        Ok(v) => v,
        Err(e) => return to_json_err(&format!("load_test_csv 解析失败: {e}")),
    };
    let root = resolve_data_root(req.data_root.as_deref());
    let path = match req.kind.as_str() {
        "minute" => test_minute_csv_path(&root),
        "tick" => test_ohlc_csv_path(&root),
        other => return to_json_err(&format!("kind 非法: {other}")),
    };
    if !path.is_file() {
        return to_json_ok(Vec::<KlineBar>::new());
    }
    match load_test_ohlc_csv(&path) {
        Ok(bars) => to_json_ok(bars),
        Err(e) => to_json_err(&e.to_string()),
    }
}

/// 读 / 写 test 股「默认数据」标记。
/// 入参 JSON：`{ "data_root": "...?", "set": "minute" | "tick" | "" }`（`set` 可省=只读；"" 清除标记）。
/// 返回 `{ "value": "minute" | "tick" | "" }`。
#[no_mangle]
pub extern "C" fn chan_test_default_data(req_json: *const c_char) -> *mut c_char {
    let Some(raw) = cstr_to_str(req_json) else {
        return to_json_err("req_json 不能为空");
    };
    #[derive(Deserialize)]
    struct Req {
        #[serde(default)]
        data_root: Option<String>,
        #[serde(default)]
        set: Option<String>,
    }
    let req: Req = match serde_json::from_str(raw) {
        Ok(v) => v,
        Err(e) => return to_json_err(&format!("test_default_data 解析失败: {e}")),
    };
    let root = resolve_data_root(req.data_root.as_deref());
    if let Some(s) = req.set.as_deref() {
        let v = match s {
            "minute" => TestDefaultData::Minute,
            "tick" => TestDefaultData::Tick,
            "" => TestDefaultData::Unset,
            other => return to_json_err(&format!("set 非法: {other}")),
        };
        if let Err(e) = write_test_default_data(&root, v) {
            return to_json_err(&e.to_string());
        }
    }
    let value = match read_test_default_data(&root) {
        TestDefaultData::Minute => "minute",
        TestDefaultData::Tick => "tick",
        TestDefaultData::Unset => "",
    };
    to_json_ok(serde_json::json!({ "value": value }))
}

/// 对已加载 K 线做 Kn 流水线。
/// 入参两种：
/// 1) 纯 bars 数组（兼容旧调用，截断默认开）
/// 2) `{ "bars": [...], "truncation_check": true/false, "early_dynamic_unit": true/false }`
#[no_mangle]
pub extern "C" fn chan_kline_combine_frames(bars_json: *const c_char) -> *mut c_char {
    let Some(raw) = cstr_to_str(bars_json) else {
        return to_json_err("bars_json 不能为空");
    };
    match parse_combine_request(raw) {
        Ok((bars, opt)) => to_json_ok(build_kline_combine_bundle_with(&bars, &opt)),
        Err(e) => to_json_err(&e),
    }
}

#[derive(Debug, Deserialize)]
struct CombineRequest {
    bars: Vec<KlineBar>,
    /// 缺省=开启截断（与 PipelineOptions::default 一致）
    #[serde(default)]
    truncation_check: Option<bool>,
    /// 缺省=开启层级预锚动态单元（与 PipelineOptions::default 一致）
    #[serde(default)]
    early_dynamic_unit: Option<bool>,
    /// 缺省=高高（与 PipelineOptions::default 一致）；false=低低
    #[serde(default)]
    pre_first_high_high: Option<bool>,
    /// 缺省=中枢共用配置（need_combine/combine_mode）
    #[serde(default)]
    zs_config: Option<ZSConfig>,
}

fn parse_combine_request(raw: &str) -> Result<(Vec<KlineBar>, PipelineOptions), String> {
    let trimmed = raw.trim_start();
    if trimmed.starts_with('[') {
        let bars: Vec<KlineBar> =
            serde_json::from_str(raw).map_err(|e| format!("bars_json 解析失败: {e}"))?;
        return Ok((bars, PipelineOptions::default()));
    }
    let req: CombineRequest =
        serde_json::from_str(raw).map_err(|e| format!("combine 请求解析失败: {e}"))?;
    let mut opt = PipelineOptions::default();
    if let Some(v) = req.truncation_check {
        opt.truncation_check = v;
    }
    if let Some(v) = req.early_dynamic_unit {
        opt.early_dynamic_unit = v;
    }
    if let Some(v) = req.pre_first_high_high {
        opt.pre_first_high_high = v;
    }
    if let Some(z) = req.zs_config {
        opt.zs_config = z;
    }
    Ok((req.bars, opt))
}

// ========== Phase 1.5：PipelineHandle 会话（Rust 持 PipelineState，Flutter 只持 handle）==========

struct PipelineRegistry {
    next_id: u64,
    map: HashMap<u64, PipelineState>,
}

fn pipeline_registry() -> &'static Mutex<PipelineRegistry> {
    static REG: OnceLock<Mutex<PipelineRegistry>> = OnceLock::new();
    REG.get_or_init(|| {
        Mutex::new(PipelineRegistry {
            next_id: 1,
            map: HashMap::new(),
        })
    })
}

struct PipelineCacheSaveJob {
    snapshot: PipelineState,
    path: PathBuf,
    data_key: String,
}

type PipelineCacheSaveQueue = (Mutex<VecDeque<PipelineCacheSaveJob>>, Condvar);

const PIPELINE_CACHE_SAVE_QUEUE_LIMIT: usize = 128;

fn pipeline_cache_save_queue() -> &'static PipelineCacheSaveQueue {
    static QUEUE: OnceLock<PipelineCacheSaveQueue> = OnceLock::new();
    QUEUE.get_or_init(|| (Mutex::new(VecDeque::new()), Condvar::new()))
}

fn pipeline_cache_save_worker_loop() {
    let (lock, cv) = pipeline_cache_save_queue();
    loop {
        let job = {
            let mut queue = match lock.lock() {
                Ok(g) => g,
                Err(poisoned) => poisoned.into_inner(),
            };
            while queue.is_empty() {
                queue = match cv.wait(queue) {
                    Ok(g) => g,
                    Err(poisoned) => poisoned.into_inner(),
                };
            }
            queue.pop_front()
        };
        if let Some(mut job) = job {
            let _ = job.snapshot.save_cache_file(&job.path, &job.data_key);
        }
    }
}

fn ensure_pipeline_cache_save_worker() -> bool {
    static READY: OnceLock<bool> = OnceLock::new();
    *READY.get_or_init(|| {
        let _ = pipeline_cache_save_queue();
        std::thread::Builder::new()
            .name("chan-pipeline-cache-save".into())
            .spawn(pipeline_cache_save_worker_loop)
            .is_ok()
    })
}

fn parse_pipeline_opt(raw: &str) -> Result<PipelineOptions, String> {
    if raw.trim().is_empty() || raw.trim() == "{}" {
        return Ok(PipelineOptions::default());
    }
    #[derive(Deserialize)]
    struct OptReq {
        #[serde(default)]
        truncation_check: Option<bool>,
        #[serde(default)]
        early_dynamic_unit: Option<bool>,
        #[serde(default)]
        pre_first_high_high: Option<bool>,
        #[serde(default)]
        zs_config: Option<ZSConfig>,
    }
    let req: OptReq =
        serde_json::from_str(raw).map_err(|e| format!("pipeline opt 解析失败: {e}"))?;
    let mut opt = PipelineOptions::default();
    if let Some(v) = req.truncation_check {
        opt.truncation_check = v;
    }
    if let Some(v) = req.early_dynamic_unit {
        opt.early_dynamic_unit = v;
    }
    if let Some(v) = req.pre_first_high_high {
        opt.pre_first_high_high = v;
    }
    if let Some(z) = req.zs_config {
        opt.zs_config = z;
    }
    Ok(opt)
}

/// 创建流水线会话。入参 JSON：`{ truncation_check?, early_dynamic_unit?, zs_config? }`（可空/`{}`）。
/// 返回 `{ ok, data: { handle: u64 } }`
#[no_mangle]
pub extern "C" fn chan_pipeline_create(opt_json: *const c_char) -> *mut c_char {
    let raw = cstr_to_str(opt_json).unwrap_or("{}");
    let opt = match parse_pipeline_opt(raw) {
        Ok(o) => o,
        Err(e) => return to_json_err(&e),
    };
    #[derive(Deserialize, Default)]
    struct CacheArgs {
        cache_path: Option<String>,
        cache_key: Option<String>,
        #[serde(default)]
        max_len: Option<usize>,
    }
    let cache_args = match serde_json::from_str::<CacheArgs>(raw) {
        Ok(v) => v,
        Err(e) => return to_json_err(&format!("pipeline cache 参数解析失败: {e}")),
    };
    let mut state = PipelineState::new(opt.clone());
    let mut cache_hit = false;
    if let (Some(path), Some(key)) = (&cache_args.cache_path, &cache_args.cache_key) {
        if let Ok(Some(loaded)) = PipelineState::load_cache_file(
            std::path::Path::new(path),
            key,
            &opt,
        ) {
            let within_limit = cache_args.max_len.map(|m| loaded.len() <= m).unwrap_or(true);
            if within_limit {
                state = loaded;
                cache_hit = true;
            }
        }
    }
    let mut reg = match pipeline_registry().lock() {
        Ok(g) => g,
        Err(_) => return to_json_err("pipeline registry lock poisoned"),
    };
    let handle = reg.next_id;
    reg.next_id = reg.next_id.wrapping_add(1).max(1);
    let len = state.len();
    reg.map.insert(handle, state);
    #[derive(Serialize)]
    struct Out {
        handle: u64,
        len: usize,
        cache_hit: bool,
    }
    to_json_ok(Out {
        handle,
        len,
        cache_hit,
    })
}

/// 将当前流水线状态原子写入 app-owned gzip JSON 缓存。
/// 入参 `{ path, data_key }`；状态只包含已经 append 的前缀。
#[no_mangle]
pub extern "C" fn chan_pipeline_save_cache(
    handle: u64,
    cache_json: *const c_char,
) -> *mut c_char {
    #[derive(Deserialize)]
    struct Req {
        path: String,
        data_key: String,
    }
    let Some(raw) = cstr_to_str(cache_json) else {
        return to_json_err("pipeline cache 参数不能为空");
    };
    let req = match serde_json::from_str::<Req>(raw) {
        Ok(v) => v,
        Err(e) => return to_json_err(&format!("pipeline cache 参数解析失败: {e}")),
    };
    let mut reg = match pipeline_registry().lock() {
        Ok(g) => g,
        Err(_) => return to_json_err("pipeline registry lock poisoned"),
    };
    let Some(state) = reg.map.get_mut(&handle) else {
        return to_json_err(&format!("invalid pipeline handle: {handle}"));
    };
    if let Err(e) = state.save_cache_file(std::path::Path::new(&req.path), &req.data_key) {
        return to_json_err(&e);
    }
    #[derive(Serialize)]
    struct Out {
        len: usize,
    }
    to_json_ok(Out { len: state.len() })
}

/// 快照复制后在原生 worker 上完成 JSON、gzip 和磁盘写入。
/// 入参 `{ path, data_key, expected_len }`；同一时间最多运行一个写盘任务。
#[no_mangle]
pub extern "C" fn chan_pipeline_save_cache_async(
    handle: u64,
    cache_json: *const c_char,
) -> *mut c_char {
    #[derive(Deserialize)]
    struct Req {
        path: String,
        data_key: String,
        expected_len: usize,
    }
    #[derive(Serialize)]
    struct Out {
        queued: bool,
        len: usize,
    }

    let Some(raw) = cstr_to_str(cache_json) else {
        return to_json_err("pipeline cache 参数不能为空");
    };
    let req = match serde_json::from_str::<Req>(raw) {
        Ok(v) => v,
        Err(e) => return to_json_err(&format!("pipeline async cache 参数解析失败: {e}")),
    };
    if req.data_key.is_empty() || req.expected_len == 0 {
        return to_json_err("pipeline async cache data_key / expected_len 无效");
    }
    let snapshot = {
        let mut reg = match pipeline_registry().lock() {
            Ok(g) => g,
            Err(_) => return to_json_err("pipeline registry lock poisoned"),
        };
        let Some(state) = reg.map.get_mut(&handle) else {
            return to_json_err(&format!("invalid pipeline handle: {handle}"));
        };
        if state.len() != req.expected_len {
            return to_json_err(&format!(
                "pipeline cache expected len {}, got {}",
                req.expected_len,
                state.len()
            ));
        }
        state.ensure_k0_verdict_frames();
        state.clone()
    };

    if !ensure_pipeline_cache_save_worker() {
        return to_json_err("pipeline cache worker 启动失败");
    }
    let path = PathBuf::from(req.path);
    let data_key = req.data_key;
    let len = snapshot.len();
    let (lock, cv) = pipeline_cache_save_queue();
    {
        let mut queue = match lock.lock() {
            Ok(g) => g,
            Err(poisoned) => poisoned.into_inner(),
        };
        if queue.len() >= PIPELINE_CACHE_SAVE_QUEUE_LIMIT {
            return to_json_ok(Out {
                queued: false,
                len,
            });
        }
        queue.push_back(PipelineCacheSaveJob {
            snapshot,
            path,
            data_key,
        });
    }
    cv.notify_one();
    to_json_ok(Out { queued: true, len })
}

/// 只恢复不超过 max_len 的同数据、同参数、同缓存版本检查点。
#[no_mangle]
pub extern "C" fn chan_pipeline_restore_cache(
    handle: u64,
    cache_json: *const c_char,
) -> *mut c_char {
    #[derive(Deserialize)]
    struct Req {
        path: String,
        data_key: String,
        max_len: usize,
    }
    let Some(raw) = cstr_to_str(cache_json) else {
        return to_json_err("pipeline cache 参数不能为空");
    };
    let req = match serde_json::from_str::<Req>(raw) {
        Ok(v) => v,
        Err(e) => return to_json_err(&format!("pipeline cache 参数解析失败: {e}")),
    };
    let mut reg = match pipeline_registry().lock() {
        Ok(g) => g,
        Err(_) => return to_json_err("pipeline registry lock poisoned"),
    };
    let Some(state) = reg.map.get_mut(&handle) else {
        return to_json_err(&format!("invalid pipeline handle: {handle}"));
    };
    let opt = state.options().clone();
    let loaded = PipelineState::load_cache_file(
        std::path::Path::new(&req.path),
        &req.data_key,
        &opt,
    )
    .ok()
    .flatten()
    .filter(|s| s.len() <= req.max_len);
    let restored = loaded.is_some();
    if let Some(loaded) = loaded {
        *state = loaded;
    }
    #[derive(Serialize)]
    struct Out {
        restored: bool,
        len: usize,
    }
    to_json_ok(Out {
        restored,
        len: state.len(),
    })
}

/// 逐根 append。入参 JSON：单根 KlineBar 或 `{ "bar": {...} }`。
/// 返回完整 `KlineCombineBundle`（与 `chan_kline_combine_frames` 同构）。
#[no_mangle]
pub extern "C" fn chan_pipeline_append(handle: u64, bar_json: *const c_char) -> *mut c_char {
    let Some(raw) = cstr_to_str(bar_json) else {
        return to_json_err("bar_json 不能为空");
    };
    let bar = match parse_one_bar(raw) {
        Ok(b) => b,
        Err(e) => return to_json_err(&e),
    };
    let mut reg = match pipeline_registry().lock() {
        Ok(g) => g,
        Err(_) => return to_json_err("pipeline registry lock poisoned"),
    };
    let Some(state) = reg.map.get_mut(&handle) else {
        return to_json_err(&format!("invalid pipeline handle: {handle}"));
    };
    state.append(bar);
    to_json_ok(build_kline_combine_bundle_from_state(state))
}

/// 批量 append 历史 K 线：一次 FFI 调用喂入多根，避免逐根 JSON/合并开销。
/// 入参 JSON：`{ "bars": [...], "with_bundle": bool }` 或直接 `[...]`。
/// `with_bundle=true` 只返回末态完整 bundle；中间批可传 false，仅同步 Rust 状态。
#[no_mangle]
pub extern "C" fn chan_pipeline_append_batch(
    handle: u64,
    batch_json: *const c_char,
) -> *mut c_char {
    #[derive(Deserialize)]
    struct Req {
        bars: Vec<KlineBar>,
        #[serde(default = "default_true")]
        with_bundle: bool,
        /// 十字 asOf 专用：只回结构，省掉整段历史 bar_features 的 JSON 编解码。
        #[serde(default)]
        slim: bool,
    }
    fn default_true() -> bool {
        true
    }
    #[derive(Serialize)]
    struct Out {
        len: usize,
        #[serde(skip_serializing_if = "Option::is_none")]
        bundle: Option<chan_data::KlineCombineBundle>,
    }
    let Some(raw) = cstr_to_str(batch_json) else {
        return to_json_err("batch_json 不能为空");
    };
    let trimmed = raw.trim_start();
    let (bars, with_bundle, slim) = if trimmed.starts_with('[') {
        (match serde_json::from_str::<Vec<KlineBar>>(raw) {
            Ok(v) => v,
            Err(e) => return to_json_err(&format!("batch_json 解析失败: {e}")),
        }, true, false)
    } else {
        let req = match serde_json::from_str::<Req>(raw) {
            Ok(v) => v,
            Err(e) => return to_json_err(&format!("batch_json 解析失败: {e}")),
        };
        (req.bars, req.with_bundle, req.slim)
    };
    let mut reg = match pipeline_registry().lock() {
        Ok(g) => g,
        Err(_) => return to_json_err("pipeline registry lock poisoned"),
    };
    let Some(state) = reg.map.get_mut(&handle) else {
        return to_json_err(&format!("invalid pipeline handle: {handle}"));
    };
    for bar in bars {
        state.append(bar);
    }
    let bundle = if with_bundle {
        let mut b = build_kline_combine_bundle_from_state(state);
        state.prime_sparse_base(&b);
        if slim {
            b.bar_features = std::sync::Arc::new(Vec::new());
        }
        Some(b)
    } else {
        None
    };
    to_json_ok(Out {
        len: state.len(),
        bundle,
    })
}

/// 稀疏步进：只返回 bar_feature + 变化字段的后缀补丁（`sparse:true`）。
/// 旧全量 `chan_pipeline_append_delta` 保留兼容；新会话优先走本接口。
#[no_mangle]
pub extern "C" fn chan_pipeline_append_sparse(
    handle: u64,
    bar_json: *const c_char,
) -> *mut c_char {
    let Some(raw) = cstr_to_str(bar_json) else {
        return to_json_err("bar_json 不能为空");
    };
    let bar = match parse_one_bar(raw) {
        Ok(b) => b,
        Err(e) => return to_json_err(&e),
    };
    let mut reg = match pipeline_registry().lock() {
        Ok(g) => g,
        Err(_) => return to_json_err("pipeline registry lock poisoned"),
    };
    let Some(state) = reg.map.get_mut(&handle) else {
        return to_json_err(&format!("invalid pipeline handle: {handle}"));
    };
    to_json_ok(state.append_sparse_delta(bar))
}

/// 逐根 append，返回 `PipelineDelta`（历史 bar_features 不重复发送）。
/// Full Snapshot 仍走 `chan_pipeline_append` / `chan_pipeline_snapshot`，本接口不替代。
#[no_mangle]
pub extern "C" fn chan_pipeline_append_delta(handle: u64, bar_json: *const c_char) -> *mut c_char {
    let Some(raw) = cstr_to_str(bar_json) else {
        return to_json_err("bar_json 不能为空");
    };
    let bar = match parse_one_bar(raw) {
        Ok(b) => b,
        Err(e) => return to_json_err(&e),
    };
    let mut reg = match pipeline_registry().lock() {
        Ok(g) => g,
        Err(_) => return to_json_err("pipeline registry lock poisoned"),
    };
    let Some(state) = reg.map.get_mut(&handle) else {
        return to_json_err(&format!("invalid pipeline handle: {handle}"));
    };
    to_json_ok(state.append_delta(bar))
}

fn parse_one_bar(raw: &str) -> Result<KlineBar, String> {
    let trimmed = raw.trim_start();
    if trimmed.starts_with('{') {
        // 允许 { "bar": {...} } 或直接 KlineBar
        #[derive(Deserialize)]
        struct Wrap {
            bar: Option<KlineBar>,
        }
        if let Ok(w) = serde_json::from_str::<Wrap>(raw) {
            if let Some(b) = w.bar {
                return Ok(b);
            }
        }
        return serde_json::from_str(raw).map_err(|e| format!("bar_json 解析失败: {e}"));
    }
    Err("bar_json 须为对象".into())
}

/// 非消费快照：当前已喂入前缀的 bundle。
#[no_mangle]
pub extern "C" fn chan_pipeline_snapshot(handle: u64) -> *mut c_char {
    let mut reg = match pipeline_registry().lock() {
        Ok(g) => g,
        Err(_) => return to_json_err("pipeline registry lock poisoned"),
    };
    let Some(state) = reg.map.get_mut(&handle) else {
        return to_json_err(&format!("invalid pipeline handle: {handle}"));
    };
    to_json_ok(build_kline_combine_bundle_from_state(state))
}

/// 非消费结构快照：不含历史 bar_features（十字 asOf 用，调用方按前缀补回）。
#[no_mangle]
pub extern "C" fn chan_pipeline_snapshot_slim(handle: u64) -> *mut c_char {
    let mut reg = match pipeline_registry().lock() {
        Ok(g) => g,
        Err(_) => return to_json_err("pipeline registry lock poisoned"),
    };
    let Some(state) = reg.map.get_mut(&handle) else {
        return to_json_err(&format!("invalid pipeline handle: {handle}"));
    };
    let mut b = build_kline_combine_bundle_from_state(state);
    b.bar_features = std::sync::Arc::new(Vec::new());
    to_json_ok(b)
}

/// reset：清空已喂入 K，保留选项（随后 replay）。
#[no_mangle]
pub extern "C" fn chan_pipeline_reset(handle: u64) -> *mut c_char {
    let mut reg = match pipeline_registry().lock() {
        Ok(g) => g,
        Err(_) => return to_json_err("pipeline registry lock poisoned"),
    };
    let Some(state) = reg.map.get_mut(&handle) else {
        return to_json_err(&format!("invalid pipeline handle: {handle}"));
    };
    state.reset();
    #[derive(Serialize)]
    struct Out {
        handle: u64,
        len: usize,
    }
    to_json_ok(Out {
        handle,
        len: state.len(),
    })
}

/// 当前会话已喂入根数。
#[no_mangle]
pub extern "C" fn chan_pipeline_len(handle: u64) -> *mut c_char {
    let reg = match pipeline_registry().lock() {
        Ok(g) => g,
        Err(_) => return to_json_err("pipeline registry lock poisoned"),
    };
    let Some(state) = reg.map.get(&handle) else {
        return to_json_err(&format!("invalid pipeline handle: {handle}"));
    };
    #[derive(Serialize)]
    struct Out {
        handle: u64,
        len: usize,
    }
    to_json_ok(Out {
        handle,
        len: state.len(),
    })
}

/// 销毁会话，释放 Rust 侧 PipelineState。
#[no_mangle]
pub extern "C" fn chan_pipeline_free(handle: u64) -> *mut c_char {
    let mut reg = match pipeline_registry().lock() {
        Ok(g) => g,
        Err(_) => return to_json_err("pipeline registry lock poisoned"),
    };
    if reg.map.remove(&handle).is_none() {
        return to_json_err(&format!("invalid pipeline handle: {handle}"));
    }
    #[derive(Serialize)]
    struct Out {
        handle: u64,
        freed: bool,
    }
    to_json_ok(Out {
        handle,
        freed: true,
    })
}

/// 流通股本时间线（通达信财务 + 除权除息，按日期缓存到 `<data_root>/.float_share_cache/<code>.json`）。
/// 入参 JSON：`{ "code": "002269", "data_root": "...?", "refresh": false }`
#[no_mangle]
pub extern "C" fn chan_load_float_shares(req_json: *const c_char) -> *mut c_char {
    let Some(raw) = cstr_to_str(req_json) else {
        return to_json_err("req_json 不能为空");
    };
    #[derive(Deserialize)]
    struct Req {
        code: String,
        #[serde(default)]
        data_root: Option<String>,
        #[serde(default)]
        refresh: bool,
    }
    let req: Req = match serde_json::from_str(raw) {
        Ok(v) => v,
        Err(e) => return to_json_err(&format!("load_float_shares 解析失败: {e}")),
    };
    let root = resolve_data_root(req.data_root.as_deref());
    match load_float_shares(&root, &req.code, req.refresh) {
        Ok(data) => to_json_ok(data),
        Err(e) => to_json_err(&e.to_string()),
    }
}

/// 筹码分桶 profile。
/// 入参 JSON：`{ "bars": [...], "cutoff_x": N?, "bucket_step": 0.1? }`
#[no_mangle]
pub extern "C" fn chan_chip_profile(req_json: *const c_char) -> *mut c_char {
    let Some(raw) = cstr_to_str(req_json) else {
        return to_json_err("req_json 不能为空");
    };
    #[derive(Deserialize)]
    struct ChipReq {
        bars: Vec<KlineBar>,
        #[serde(default)]
        cutoff_x: Option<i64>,
        #[serde(default)]
        bucket_step: Option<f64>,
    }
    let req: ChipReq = match serde_json::from_str(raw) {
        Ok(v) => v,
        Err(e) => return to_json_err(&format!("chip_profile 解析失败: {e}")),
    };
    to_json_ok(chip_profile(&req.bars, req.cutoff_x, req.bucket_step))
}

/// ML 预测：`{ "model_path": "...", "dense": [f64...] }` → `{ score }`
/// 对齐 demo6：meta 填稠密向量后打分；支持 chan_ml_v1 / 简化 XGBoost JSON。
#[no_mangle]
pub extern "C" fn chan_ml_predict(req_json: *const c_char) -> *mut c_char {
    let Some(raw) = cstr_to_str(req_json) else {
        return to_json_err("req_json 不能为空");
    };
    #[derive(Deserialize)]
    struct PredReq {
        model_path: String,
        dense: Vec<f64>,
    }
    #[derive(Serialize)]
    struct PredOut {
        score: f64,
    }
    let req: PredReq = match serde_json::from_str(raw) {
        Ok(v) => v,
        Err(e) => return to_json_err(&format!("ml_predict 解析失败: {e}")),
    };
    match ml_predict_dense(&req.model_path, &req.dense) {
        Ok(score) => to_json_ok(PredOut { score }),
        Err(e) => to_json_err(&e),
    }
}
