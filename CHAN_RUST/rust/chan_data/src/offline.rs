use std::collections::BTreeMap;
use std::path::{Path, PathBuf};

use chrono::{Datelike, NaiveDate, NaiveDateTime, NaiveTime, TimeZone, Timelike, Utc};

use crate::error::{ChanDataError, Result};
use crate::kline::{KlineBar, KlinePeriod};
use crate::tick::{assign_intramute_times, normalize_native, read_tick_file, TickQuality, TickRow};

/// 默认 a_Data：优先 `chan.py/a_Data`（CHAN_RUST 的上一级），其次 `CHAN_RUST/a_Data`。
pub fn default_data_root() -> PathBuf {
    let chan_rust = PathBuf::from(env!("CARGO_MANIFEST_DIR"))
        .join("..")
        .join("..");
    let candidates = [
        chan_rust.join("..").join("a_Data"),
        chan_rust.join("a_Data"),
    ];
    for c in &candidates {
        if c.is_dir() {
            return c.canonicalize().unwrap_or_else(|_| c.clone());
        }
    }
    candidates[0].clone()
}

/// 解析数据根目录：优先入参，否则默认相对路径。
pub fn resolve_data_root(raw: Option<&str>) -> PathBuf {
    raw.map(PathBuf::from).unwrap_or_else(default_data_root)
}

/// 测试股白名单目录（非六位数字代码）。
const TEST_STOCK_FOLDER: &str = "test";

/// 是否允许作为 a_Data 子目录的证券标识。
fn is_allowed_stock_key(key: &str) -> bool {
    (key.len() == 6 && key.chars().all(|c| c.is_ascii_digit()))
        || key == TEST_STOCK_FOLDER
}

/// `a_Data/test/custom.ohlc.csv` 路径。
pub fn test_ohlc_csv_path(data_root: &Path) -> PathBuf {
    data_root.join(TEST_STOCK_FOLDER).join("custom.ohlc.csv")
}

pub fn test_minute_csv_path(data_root: &Path) -> PathBuf {
    data_root.join(TEST_STOCK_FOLDER).join("custom.1m.csv")
}

/// `a_Data/test/default_data.txt`：test 股「默认数据」标记（内容 `minute` / `tick`）。
pub fn test_default_data_path(data_root: &Path) -> PathBuf {
    data_root.join(TEST_STOCK_FOLDER).join("default_data.txt")
}

/// test 股默认数据：K 线画板的 1 分钟文件 / 分笔画板的 tick 文件 / 未设置（沿用旧规则：有 1m 就用 1m）。
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum TestDefaultData {
    Unset,
    Minute,
    Tick,
}

pub fn read_test_default_data(data_root: &Path) -> TestDefaultData {
    match std::fs::read_to_string(test_default_data_path(data_root)) {
        Ok(s) => match s.trim().to_ascii_lowercase().as_str() {
            "minute" => TestDefaultData::Minute,
            "tick" => TestDefaultData::Tick,
            _ => TestDefaultData::Unset,
        },
        Err(_) => TestDefaultData::Unset,
    }
}

pub fn write_test_default_data(data_root: &Path, value: TestDefaultData) -> Result<()> {
    let path = test_default_data_path(data_root);
    match value {
        TestDefaultData::Unset => {
            if path.is_file() {
                std::fs::remove_file(&path).map_err(|e| {
                    ChanDataError::msg(format!("删除默认数据标记失败 {}: {e}", path.display()))
                })?;
            }
            Ok(())
        }
        TestDefaultData::Minute | TestDefaultData::Tick => {
            if let Some(parent) = path.parent() {
                std::fs::create_dir_all(parent).map_err(|e| {
                    ChanDataError::msg(format!("创建目录失败 {}: {e}", parent.display()))
                })?;
            }
            let text = if value == TestDefaultData::Minute {
                "minute\n"
            } else {
                "tick\n"
            };
            std::fs::write(&path, text).map_err(|e| {
                ChanDataError::msg(format!("写入默认数据标记失败 {}: {e}", path.display()))
            })
        }
    }
}

/// 证券代码 → 目录名（六位数字或测试白名单 `test`）。
pub fn folder_from_code(code: &str) -> String {
    let trimmed = code.trim();
    if trimmed.eq_ignore_ascii_case(TEST_STOCK_FOLDER) {
        return TEST_STOCK_FOLDER.to_string();
    }
    let digits: String = trimmed.chars().filter(|c| c.is_ascii_digit()).collect();
    if digits.len() >= 6 {
        digits[digits.len() - 6..].to_string()
    } else {
        format!("{:0>6}", digits)
    }
}

#[derive(Clone, Copy)]
enum BoundKind {
    Begin,
    End,
}

/// 解析区间端点：支持 YYYY/MM/DD、YYYY/MM/DD HH:MM、YYYY/MM/DD HH:MM:SS。
fn parse_datetime_bound(raw: &str, kind: BoundKind) -> Result<NaiveDateTime> {
    let s = raw.trim().replace('/', "-");
    if s.is_empty() {
        return Err(ChanDataError::msg("日期不能为空"));
    }
    for fmt in ["%Y-%m-%d %H:%M:%S", "%Y-%m-%d %H:%M"] {
        if let Ok(dt) = NaiveDateTime::parse_from_str(&s, fmt) {
            return Ok(dt);
        }
    }
    let date_part = if s.len() >= 10 { &s[..10] } else { s.as_str() };
    if let Ok(d) = NaiveDate::parse_from_str(date_part, "%Y-%m-%d") {
        let time = match kind {
            BoundKind::Begin => NaiveTime::from_hms_opt(0, 0, 0).unwrap(),
            BoundKind::End => NaiveTime::from_hms_opt(23, 59, 59).unwrap(),
        };
        return Ok(NaiveDateTime::new(d, time));
    }
    let compact = s.replace('-', "");
    if compact.len() == 8 && compact.chars().all(|c| c.is_ascii_digit()) {
        let y: i32 = compact[0..4].parse()?;
        let mo: u32 = compact[4..6].parse()?;
        let d: u32 = compact[6..8].parse()?;
        let date = NaiveDate::from_ymd_opt(y, mo, d)
            .ok_or_else(|| ChanDataError::msg(format!("非法日期: {raw}")))?;
        let time = match kind {
            BoundKind::Begin => NaiveTime::from_hms_opt(0, 0, 0).unwrap(),
            BoundKind::End => NaiveTime::from_hms_opt(23, 59, 59).unwrap(),
        };
        return Ok(NaiveDateTime::new(date, time));
    }
    Err(ChanDataError::msg(format!(
        "日期格式应为 YYYY/MM/DD 或 YYYY/MM/DD HH:MM:SS: {raw}"
    )))
}

fn date8_from_datetime(dt: NaiveDateTime) -> i32 {
    dt.year() * 10000 + (dt.month() as i32) * 100 + dt.day() as i32
}

fn list_tick_paths(folder: &Path, code_key: &str, begin8: i32, end8: i32) -> Result<Vec<PathBuf>> {
    if !is_allowed_stock_key(code_key) {
        return Err(ChanDataError::msg("证券代码需为 6 位数字或 test"));
    }
    if !folder.is_dir() {
        return Ok(Vec::new());
    }
    let suffix = format!("_{code_key}.txt");
    let mut out = Vec::new();
    for entry in std::fs::read_dir(folder)? {
        let entry = entry?;
        let name = entry.file_name().to_string_lossy().to_string();
        if !name.ends_with(&suffix) {
            continue;
        }
        let d8 = name
            .split('_')
            .next()
            .and_then(|s| s.parse::<i32>().ok())
            .unwrap_or(0);
        if (begin8..=end8).contains(&d8) {
            out.push((d8, entry.path()));
        }
    }
    out.sort_by_key(|(d, _)| *d);
    Ok(out.into_iter().map(|(_, p)| p).collect())
}

/// 枚举 a_Data 下已有股票目录（六位代码 + 测试目录 `test`）。
pub fn list_stock_codes(data_root: &Path) -> Result<Vec<String>> {
    if !data_root.is_dir() {
        return Ok(Vec::new());
    }
    let mut codes = Vec::new();
    for entry in std::fs::read_dir(data_root)? {
        let entry = entry?;
        if !entry.file_type()?.is_dir() {
            continue;
        }
        let name = entry.file_name().to_string_lossy().to_string();
        if is_allowed_stock_key(&name) {
            codes.push(name);
        }
    }
    codes.sort();
    Ok(codes)
}

pub fn load_klines(
    data_root: &Path,
    code: &str,
    begin_date: &str,
    end_date: &str,
    period: KlinePeriod,
) -> Result<Vec<KlineBar>> {
    Ok(load_klines_with_source(data_root, code, begin_date, end_date, period, TickSource::File)?.bars)
}

/// 分笔从哪来：file=本地 txt（单测/test 股）；protocol=通达信 7709（APP 默认）。
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum TickSource {
    File,
    Protocol,
}

impl TickSource {
    pub fn parse(raw: Option<&str>) -> Self {
        match raw.unwrap_or("").trim().to_ascii_lowercase().as_str() {
            "protocol" | "tdx" => Self::Protocol,
            _ => Self::File,
        }
    }

    pub fn as_str(self) -> &'static str {
        match self {
            Self::File => "file",
            Self::Protocol => "protocol",
        }
    }
}

/// 加载结果：K 线 + 分笔质量（给界面弹窗用）。
#[derive(Clone, Debug)]
pub struct LoadKlinesOut {
    pub bars: Vec<KlineBar>,
    pub quality: TickQuality,
}

/// 按数据源加载。test 股即使请求 protocol 也走文件（含 custom.ohlc.csv）。
pub fn load_klines_with_source(
    data_root: &Path,
    code: &str,
    begin_date: &str,
    end_date: &str,
    period: KlinePeriod,
    source: TickSource,
) -> Result<LoadKlinesOut> {
    let code_key = folder_from_code(code);
    let begin_dt = parse_datetime_bound(begin_date, BoundKind::Begin)?;
    let end_dt = parse_datetime_bound(end_date, BoundKind::End)?;
    if end_dt < begin_dt {
        return Err(ChanDataError::msg(format!(
            "结束时间不能早于开始时间：{begin_date}~{end_date}"
        )));
    }

    // test：custom.ohlc.csv 即分笔数据源。
    // - 分笔(tick)周期：一行一笔直接返回（O=H=L=C 一字线）；
    // - 其它周期：把每行当作一笔分笔，按分笔规则聚合（1m → 目标周期），
    //   与真实分笔数据同构，无需再选模板。
    if code_key == TEST_STOCK_FOLDER {
        let minute_path = test_minute_csv_path(data_root);
        // 默认数据 = tick 且分笔文件在时，跳过 1 分钟文件：两份数据可同时存在，
        // 由 `default_data.txt` 决定主图加载哪一份；未设置时仍是旧规则（有 1m 就用 1m）。
        let prefer_tick = read_test_default_data(data_root) == TestDefaultData::Tick
            && test_ohlc_csv_path(data_root).is_file();
        if minute_path.is_file() && !prefer_tick {
            if period.is_tick() {
                return Err(ChanDataError::msg(
                    "自定义 1 分钟文件不能按分笔周期加载，请选 1 分钟或更大周期",
                ));
            }
            let raw = load_test_ohlc_csv(&minute_path)?;
            let bars_1m = raw
                .into_iter()
                .filter_map(|b| {
                    let dt = parse_datetime_bound(&b.time_text, BoundKind::Begin).ok()?;
                    Some(Bar1m {
                        dt,
                        open: b.open,
                        high: b.high,
                        low: b.low,
                        close: b.close,
                        volume: b.volume,
                        amount: b.amount,
                    })
                })
                .collect::<Vec<_>>();
            if bars_1m.is_empty() {
                return Err(ChanDataError::msg("自定义 1 分钟文件没有有效 K 线"));
            }
            let bars = filter_bars_by_datetime(rows_to_period(bars_1m, period)?, begin_dt, end_dt);
            if bars.is_empty() {
                return Err(ChanDataError::msg(format!(
                    "区间内无 K 线：{begin_date}~{end_date}"
                )));
            }
            return Ok(LoadKlinesOut {
                bars,
                quality: TickQuality {
                    source: "1m".into(),
                    skip_prompts: true,
                    ..TickQuality::default()
                },
            });
        }
        let ohlc_path = test_ohlc_csv_path(data_root);
        if ohlc_path.is_file() {
            let bars = load_test_ohlc_csv(&ohlc_path)?;
            if period.is_tick() {
                let bars = filter_bars_by_datetime(bars, begin_dt, end_dt);
                if bars.is_empty() {
                    return Err(ChanDataError::msg(format!(
                        "区间内无 K 线：{begin_date}~{end_date}"
                    )));
                }
                return Ok(LoadKlinesOut {
                    bars,
                    quality: TickQuality {
                        source: "ohlc".into(),
                        skip_prompts: true,
                        ..TickQuality::default()
                    },
                });
            }
            let rows: Vec<TickRow> = bars
                .iter()
                .map(|b| TickRow {
                    dt: parse_datetime_bound(&b.time_text, BoundKind::Begin)
                        .unwrap_or(begin_dt),
                    price: b.close,
                    vol: b.volume,
                    side: String::new(),
                    has_bs: false,
                    price_lo: Some(b.low),
                    price_hi: Some(b.high),
                    ticks: 0.0,
                })
                .collect();
            let (bars, used_rows) = bars_from_tick_rows(
                rows, begin_dt, end_dt, period, begin_date, end_date,
            )?;
            let mut quality = TickQuality::from_rows(&used_rows, "ohlc");
            quality.skip_prompts = true;
            return Ok(LoadKlinesOut { bars, quality });
        }
    }

    let source = if code_key == TEST_STOCK_FOLDER {
        TickSource::File
    } else {
        source
    };

    let rows = match source {
        TickSource::File => {
            let folder = data_root.join(&code_key);
            let b8 = date8_from_datetime(begin_dt);
            let e8 = date8_from_datetime(end_dt);
            let paths = list_tick_paths(&folder, &code_key, b8, e8)?;
            if paths.is_empty() {
                return Err(ChanDataError::msg(format!(
                    "未找到离线分笔：{folder:?} 区间 {begin_date}~{end_date}"
                )));
            }
            let mut rows = Vec::new();
            for p in paths {
                rows.extend(read_tick_file(&p)?);
            }
            rows
        }
        TickSource::Protocol => crate::tdx::load_protocol_ticks(data_root, &code_key, begin_dt, end_dt)?,
    };

    let (bars, used_rows) = bars_from_tick_rows(rows, begin_dt, end_dt, period, begin_date, end_date)?;
    Ok(LoadKlinesOut {
        bars,
        quality: TickQuality::from_rows(&used_rows, source.as_str()),
    })
}

// ===================== 行情获取模式 / 上市日起前 N 笔 ===================== // MARKET_PATCH_20261208

/// 行情获取模式（设置「行情获取模式」）。
#[derive(Clone, Copy, Debug, Default, PartialEq, Eq)]
pub enum QuoteMode {
    /// 默认：分笔 → 聚合出各周期。
    #[default]
    Tick,
    /// 直拉通达信原生 K 线（日/周/月/分钟…），不经分笔聚合；分笔周期仍走分笔。
    Native,
}

impl QuoteMode {
    pub fn parse(raw: Option<&str>) -> Self {
        match raw.unwrap_or("").trim().to_ascii_lowercase().as_str() {
            "native" | "kline" | "原生" => Self::Native,
            _ => Self::Tick,
        }
    }
}

/// 行情选项。优先级：full_history > first_n_bars > first_n_ticks。
/// - `first_n_ticks > 0`：忽略起止区间，从上市日起只取前 N 根分笔（仅分笔聚合）。
/// - `first_n_bars > 0`：忽略起止区间，从上市日起只取前 N 根原生 K 线（仅原生直拉）。
/// - `full_history`：从上市日拉到最新（仅原生直拉 + 日线）。
#[derive(Clone, Copy, Debug, Default, PartialEq, Eq)]
pub struct QuoteOptions {
    pub mode: QuoteMode,
    pub first_n_ticks: usize,
    pub first_n_bars: usize,
    pub full_history: bool,
}

/// 原生 K 线拿到后的二次加工（只在通达信没有对应原生周期时用）。
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
enum NativePost {
    Raw,
    Minutes(u32),
    NDay(usize),
    Months(u32),
    Years(u32),
}

/// 周期 → (通达信 category, 二次加工)。分笔周期没有原生 K 线，返回 None。
fn native_plan(period: KlinePeriod) -> Option<(u16, NativePost)> {
    Some(match period {
        KlinePeriod::Tick => return None,
        KlinePeriod::M1 => (8, NativePost::Raw),
        KlinePeriod::M3 => (8, NativePost::Minutes(3)),
        KlinePeriod::M5 => (0, NativePost::Raw),
        KlinePeriod::M15 => (1, NativePost::Raw),
        KlinePeriod::M30 => (2, NativePost::Raw),
        KlinePeriod::M60 => (3, NativePost::Raw),
        KlinePeriod::H2 => (3, NativePost::Minutes(120)),
        KlinePeriod::H4 => (3, NativePost::Minutes(240)),
        KlinePeriod::Day => (9, NativePost::Raw),
        KlinePeriod::Day3 => (9, NativePost::NDay(3)),
        KlinePeriod::Week => (5, NativePost::Raw),
        KlinePeriod::Month => (6, NativePost::Raw),
        KlinePeriod::Month3 | KlinePeriod::Quarter => (10, NativePost::Raw),
        KlinePeriod::Month6 => (6, NativePost::Months(6)),
        KlinePeriod::Month9 => (6, NativePost::Months(9)),
        KlinePeriod::Month12 => (6, NativePost::Months(12)),
        KlinePeriod::Year => (11, NativePost::Raw),
        KlinePeriod::Year3 => (11, NativePost::Years(3)),
        KlinePeriod::Year6 => (11, NativePost::Years(6)),
    })
}

fn native_to_klines(raw: Vec<crate::tdx_daily::NativeBar>, post: NativePost) -> Vec<KlineBar> {
    let bars: Vec<Bar1m> = raw
        .into_iter()
        .map(|b| Bar1m {
            dt: b.dt,
            open: b.open,
            high: b.high,
            low: b.low,
            close: b.close,
            volume: b.volume,
            amount: b.amount,
        })
        .collect();
    let bars = match post {
        NativePost::Raw => bars,
        NativePost::Minutes(m) => resample_minutes(&bars, m),
        NativePost::NDay(n) => nday_from_daily(&bars, n),
        NativePost::Months(s) => multi_month_from_daily(&bars, s),
        NativePost::Years(s) => multi_year_from_daily(&bars, s),
    };
    bars.into_iter()
        .enumerate()
        .map(|(i, b)| {
            let mut k = bar_to_kline(b);
            k.idx = i as i32;
            k
        })
        .collect()
}

/// 带行情选项加载。test 股一律走原有文件逻辑；
/// 原生模式只管非分笔周期；`first_n_ticks` 只管走分笔聚合的情形。
pub fn load_klines_with_options(
    data_root: &Path,
    code: &str,
    begin_date: &str,
    end_date: &str,
    period: KlinePeriod,
    source: TickSource,
    opts: QuoteOptions,
) -> Result<LoadKlinesOut> {
    let code_key = folder_from_code(code);
    if code_key != TEST_STOCK_FOLDER {
        if opts.mode == QuoteMode::Native && !period.is_tick() {
            // 优先级：全量 > 前 N 根 K > 按起止区间
            if opts.full_history && period == KlinePeriod::Day {
                return load_full_native_history(data_root, &code_key);
            }
            if opts.first_n_bars > 0 {
                return load_first_n_bars(data_root, &code_key, period, opts.first_n_bars);
            }
            return load_native_klines(&code_key, begin_date, end_date, period);
        }
        if opts.first_n_ticks > 0 {
            return load_first_n_ticks(data_root, &code_key, period, source, opts.first_n_ticks);
        }
    }
    load_klines_with_source(data_root, code, begin_date, end_date, period, source)
}

/// 原生 K 线：从上市日起取前 N 根（忽略界面起止区间）。
/// 先按日线拿到上市日，再从上市日开始拉目标周期的原生 K，按根数截断。
fn load_first_n_bars(
    data_root: &Path,
    code_key: &str,
    period: KlinePeriod,
    n: usize,
) -> Result<LoadKlinesOut> {
    let list8 = crate::tdx::listing_date8(data_root, code_key)?;
    let begin = NaiveDate::from_ymd_opt(list8 / 10000, (list8 / 100 % 100) as u32, (list8 % 100) as u32)
        .ok_or_else(|| ChanDataError::msg(format!("上市日非法 {list8}")))?
        .and_hms_opt(0, 0, 0)
        .unwrap();
    let (category, post) = native_plan(period)
        .ok_or_else(|| ChanDataError::msg("分笔周期没有原生 K 线"))?;
    let raw = crate::tdx::fetch_native_bars(code_key, category, begin)?;
    let mut bars = native_to_klines(raw, post);
    if bars.is_empty() {
        return Err(ChanDataError::msg("上市日起没有取到原生 K 线"));
    }
    bars.truncate(n);
    Ok(LoadKlinesOut {
        bars,
        quality: TickQuality {
            source: "native".into(),
            skip_prompts: true,
            ..TickQuality::default()
        },
    })
}

/// 原生日线全量：上市日至最新一次性拉全（忽略界面起止区间）。
fn load_full_native_history(data_root: &Path, code_key: &str) -> Result<LoadKlinesOut> {
    let list8 = crate::tdx::listing_date8(data_root, code_key)?;
    let begin = NaiveDate::from_ymd_opt(list8 / 10000, (list8 / 100 % 100) as u32, (list8 % 100) as u32)
        .ok_or_else(|| ChanDataError::msg(format!("上市日非法 {list8}")))?
        .and_hms_opt(0, 0, 0)
        .unwrap();
    let raw = crate::tdx::fetch_native_bars(code_key, 9, begin)?;
    let bars = native_to_klines(raw, NativePost::Raw);
    if bars.is_empty() {
        return Err(ChanDataError::msg("上市日起没有取到原生日 K"));
    }
    Ok(LoadKlinesOut {
        bars,
        quality: TickQuality {
            source: "native".into(),
            skip_prompts: true,
            ..TickQuality::default()
        },
    })
}

/// 通达信原生 K 线直拉（不依赖分笔聚合）。
fn load_native_klines(
    code_key: &str,
    begin_date: &str,
    end_date: &str,
    period: KlinePeriod,
) -> Result<LoadKlinesOut> {
    let begin_dt = parse_datetime_bound(begin_date, BoundKind::Begin)?;
    let end_dt = parse_datetime_bound(end_date, BoundKind::End)?;
    if end_dt < begin_dt {
        return Err(ChanDataError::msg(format!(
            "结束时间不能早于开始时间：{begin_date}~{end_date}"
        )));
    }
    if code_key.len() != 6 {
        return Err(ChanDataError::msg(format!(
            "原生 K 线模式只支持 6 位 A 股代码（{code_key} 无通达信标准行情）"
        )));
    }
    let Some((category, post)) = native_plan(period) else {
        return Err(ChanDataError::msg("分笔周期没有原生 K 线"));
    };
    let raw = crate::tdx::fetch_native_bars(code_key, category, begin_dt)?;
    let bars = filter_bars_by_datetime(native_to_klines(raw, post), begin_dt, end_dt);
    if bars.is_empty() {
        return Err(ChanDataError::msg(format!(
            "区间内无原生 K 线：{begin_date}~{end_date}"
        )));
    }
    Ok(LoadKlinesOut {
        bars,
        quality: TickQuality {
            source: "native".into(),
            skip_prompts: true,
            ..TickQuality::default()
        },
    })
}

/// 从标的上市日起取前 N 根分笔，再按周期聚合（忽略界面起止区间）。
fn load_first_n_ticks(
    data_root: &Path,
    code_key: &str,
    period: KlinePeriod,
    source: TickSource,
    n: usize,
) -> Result<LoadKlinesOut> {
    let mut rows = match source {
        TickSource::File => {
            let folder = data_root.join(code_key);
            // 文件名按日期升序；凑够 N 根就不再读后面的文件
            let paths = list_tick_paths(&folder, code_key, 0, 99_999_999)?;
            if paths.is_empty() {
                return Err(ChanDataError::msg(format!("未找到离线分笔：{folder:?}")));
            }
            let mut rows: Vec<TickRow> = Vec::new();
            for p in paths {
                rows.extend(read_tick_file(&p)?);
                if rows.len() >= n {
                    break;
                }
            }
            rows
        }
        TickSource::Protocol => crate::tdx::load_protocol_first_ticks(data_root, code_key, n)?,
    };
    rows.sort_by_key(|r| r.dt);
    rows.truncate(n);
    let (Some(first), Some(last)) = (rows.first(), rows.last()) else {
        return Err(ChanDataError::msg("上市日起没有取到分笔"));
    };
    let begin_dt = NaiveDateTime::new(first.dt.date(), NaiveTime::from_hms_opt(0, 0, 0).unwrap());
    let end_dt = NaiveDateTime::new(last.dt.date(), NaiveTime::from_hms_opt(23, 59, 59).unwrap());
    let (bars, used_rows) =
        bars_from_tick_rows(rows, begin_dt, end_dt, period, "上市日", "前N笔")?;
    Ok(LoadKlinesOut {
        bars,
        quality: TickQuality::from_rows(&used_rows, source.as_str()),
    })
}

/// 分笔 → 排序/滤区间/合成秒 → 周期 K → 筹码 bins。
fn bars_from_tick_rows(
    mut rows: Vec<TickRow>,
    begin_dt: NaiveDateTime,
    end_dt: NaiveDateTime,
    period: KlinePeriod,
    begin_date: &str,
    end_date: &str,
) -> Result<(Vec<KlineBar>, Vec<TickRow>)> {
    // 稳定排序：同分钟保留文件/协议行序，便于合成秒
    rows.sort_by_key(|r| r.dt);
    let mut rows = normalize_native(rows);
    rows.retain(|r| r.dt >= begin_dt && r.dt <= end_dt);
    if rows.is_empty() {
        return Err(ChanDataError::msg("所选区间内无有效分笔"));
    }
    assign_intramute_times(&mut rows);

    let mut bars = if period.is_tick() {
        // 默认：每笔一字线 K0（O=H=L=C）
        ticks_to_bars(&rows)
    } else {
        let bars_1m = ticks_to_1m(&rows);
        rows_to_period(bars_1m, period)?
    };
    bars = filter_bars_by_datetime(bars, begin_dt, end_dt);
    if bars.is_empty() {
        return Err(ChanDataError::msg(format!(
            "区间内无 K 线：{begin_date}~{end_date}"
        )));
    }
    // 筹码：分笔价量直加写入 chip_tick_bins（无则前端/profile 走三角兜底）
    crate::chip::enrich_bars_with_chip_tick_bins(&mut bars, &rows, period);
    Ok((bars, rows))
}

/// 校验单根 OHLC：high/low 包住 open/close。
fn validate_ohlc_bar(bar: &KlineBar, row: usize) -> Result<()> {
    let body_hi = bar.open.max(bar.close);
    let body_lo = bar.open.min(bar.close);
    if bar.high < body_hi {
        return Err(ChanDataError::msg(format!(
            "第{}行 high 必须 >= max(open,close)",
            row + 1
        )));
    }
    if bar.low > body_lo {
        return Err(ChanDataError::msg(format!(
            "第{}行 low 必须 <= min(open,close)",
            row + 1
        )));
    }
    Ok(())
}

fn validate_ohlc_bars(bars: &[KlineBar]) -> Result<()> {
    if bars.is_empty() {
        return Err(ChanDataError::msg("自定义 OHLC 不能为空"));
    }
    for (i, b) in bars.iter().enumerate() {
        validate_ohlc_bar(b, i)?;
        if i > 0 && bars[i].time_ms <= bars[i - 1].time_ms {
            return Err(ChanDataError::msg(format!(
                "第{}行时间必须严格晚于前一行",
                i + 1
            )));
        }
    }
    Ok(())
}

/// 由 time 文本生成 KlineBar（amount 默认 0）。
fn bar_from_ohlc_fields(
    time_raw: &str,
    open: f64,
    high: f64,
    low: f64,
    close: f64,
    volume: f64,
    idx: i32,
) -> Result<KlineBar> {
    let dt = parse_datetime_bound(time_raw, BoundKind::Begin)?;
    let time_ms = Utc.from_utc_datetime(&dt).timestamp_millis();
    let time_text = format!(
        "{:04}/{:02}/{:02} {:02}:{:02}:{:02}",
        dt.year(),
        dt.month(),
        dt.day(),
        dt.hour(),
        dt.minute(),
        dt.second()
    );
    Ok(KlineBar {
        idx,
        time_ms,
        time_text,
        open,
        high,
        low,
        close,
        volume,
        amount: 0.0,
        metrics: serde_json::Map::new(),
    })
}

/// 读取 test 自定义 OHLC CSV（表头 time,open,high,low,close,volume）。
pub fn load_test_ohlc_csv(path: &Path) -> Result<Vec<KlineBar>> {
    let text = std::fs::read_to_string(path).map_err(|e| {
        ChanDataError::msg(format!("读取自定义 OHLC 失败 {}: {e}", path.display()))
    })?;
    let mut bars = Vec::new();
    for (line_no, raw) in text.lines().enumerate() {
        let line = raw.trim();
        if line.is_empty() {
            continue;
        }
        // 跳过表头
        if line_no == 0 && line.to_ascii_lowercase().starts_with("time") {
            continue;
        }
        let cols: Vec<&str> = line.split(',').map(|s| s.trim()).collect();
        if cols.len() < 5 {
            return Err(ChanDataError::msg(format!(
                "第{}行列数不足（需 time,open,high,low,close[,volume]）",
                line_no + 1
            )));
        }
        let open: f64 = cols[1]
            .parse()
            .map_err(|_| ChanDataError::msg(format!("第{}行 open 非法", line_no + 1)))?;
        let high: f64 = cols[2]
            .parse()
            .map_err(|_| ChanDataError::msg(format!("第{}行 high 非法", line_no + 1)))?;
        let low: f64 = cols[3]
            .parse()
            .map_err(|_| ChanDataError::msg(format!("第{}行 low 非法", line_no + 1)))?;
        let close: f64 = cols[4]
            .parse()
            .map_err(|_| ChanDataError::msg(format!("第{}行 close 非法", line_no + 1)))?;
        let volume: f64 = if cols.len() >= 6 && !cols[5].is_empty() {
            cols[5]
                .parse()
                .map_err(|_| ChanDataError::msg(format!("第{}行 volume 非法", line_no + 1)))?
        } else {
            0.0
        };
        let bar = bar_from_ohlc_fields(cols[0], open, high, low, close, volume, bars.len() as i32)?;
        bars.push(bar);
    }
    validate_ohlc_bars(&bars)?;
    Ok(bars)
}

/// 写入 test 自定义 OHLC CSV（覆盖）。
pub fn save_test_ohlc_csv(path: &Path, bars: &[KlineBar]) -> Result<()> {
    // 保存前按 time_text 规范化 time_ms，保证校验口径一致
    let mut normalized = Vec::with_capacity(bars.len());
    for (i, b) in bars.iter().enumerate() {
        let nb = bar_from_ohlc_fields(
            &b.time_text,
            b.open,
            b.high,
            b.low,
            b.close,
            b.volume,
            i as i32,
        )?;
        normalized.push(nb);
    }
    validate_ohlc_bars(&normalized)?;
    if let Some(parent) = path.parent() {
        std::fs::create_dir_all(parent).map_err(|e| {
            ChanDataError::msg(format!("创建目录失败 {}: {e}", parent.display()))
        })?;
    }
    let mut out = String::from("time,open,high,low,close,volume\n");
    for b in &normalized {
        out.push_str(&format!(
            "{},{},{},{},{},{}\n",
            b.time_text, b.open, b.high, b.low, b.close, b.volume
        ));
    }
    std::fs::write(path, out).map_err(|e| {
        ChanDataError::msg(format!("写入自定义 OHLC 失败 {}: {e}", path.display()))
    })?;
    Ok(())
}

/// 保存到 `data_root/test/custom.ohlc.csv`。
pub fn save_test_ohlc(data_root: &Path, bars: &[KlineBar]) -> Result<()> {
    save_test_ohlc_csv(&test_ohlc_csv_path(data_root), bars)
}

pub fn save_test_minute(data_root: &Path, bars: &[KlineBar]) -> Result<()> {
    save_test_ohlc_csv(&test_minute_csv_path(data_root), bars)
}

#[derive(Clone)]
struct Bar1m {
    dt: NaiveDateTime,
    open: f64,
    high: f64,
    low: f64,
    close: f64,
    volume: f64,
    amount: f64,
}

fn ticks_to_1m(rows: &[TickRow]) -> Vec<Bar1m> {
    // 分钟桶：首价开、末价收、高低扩、量额累加（合成秒不影响分钟键）
    let mut buck: BTreeMap<(i32, u32, u32, u32, u32), [f64; 6]> = BTreeMap::new();
    for row in rows {
        let key = (
            row.dt.year(),
            row.dt.month(),
            row.dt.day(),
            row.dt.hour(),
            row.dt.minute(),
        );
        let price = row.price;
        let hi = row.hi();
        let lo = row.lo();
        let vol = row.vol;
        let amt = price * vol;
        buck.entry(key)
            .and_modify(|cur| {
                cur[1] = price;
                cur[2] = cur[2].max(hi);
                cur[3] = cur[3].min(lo);
                cur[4] += vol;
                cur[5] += amt;
            })
            .or_insert([price, price, hi, lo, vol, amt]);
    }
    let mut out = Vec::with_capacity(buck.len());
    for ((y, mo, d, hh, mm), v) in buck {
        let dt = NaiveDate::from_ymd_opt(y, mo, d)
            .and_then(|date| NaiveTime::from_hms_opt(hh, mm, 0).map(|t| NaiveDateTime::new(date, t)))
            .unwrap();
        out.push(Bar1m {
            dt,
            open: v[0],
            high: v[2],
            low: v[3],
            close: v[1],
            volume: v[4],
            amount: v[5],
        });
    }
    out
}

/// 逐笔 → 一字线 K0（O=H=L=C=价）。
fn ticks_to_bars(rows: &[TickRow]) -> Vec<KlineBar> {
    rows.iter()
        .enumerate()
        .map(|(i, r)| {
            let p = r.price;
            let mut k = datetime_to_kline(r.dt, p, p, p, p, r.vol, p * r.vol, true);
            k.idx = i as i32;
            // 逐笔方向（""|"B"|"S"），Flutter K0 成交量直接着色（涨红跌绿之外灰）
            k.metrics
                .insert("tick_side".to_string(), serde_json::json!(r.side));
            k
        })
        .collect()
}

fn merge_bars(bars: &[Bar1m]) -> Bar1m {
    let first = &bars[0];
    let last = &bars[bars.len() - 1];
    Bar1m {
        dt: last.dt,
        open: first.open,
        high: bars.iter().map(|b| b.high).fold(f64::NEG_INFINITY, f64::max),
        low: bars.iter().map(|b| b.low).fold(f64::INFINITY, f64::min),
        close: last.close,
        volume: bars.iter().map(|b| b.volume).sum(),
        amount: bars.iter().map(|b| b.amount).sum(),
    }
}

fn resample_minutes(bars: &[Bar1m], period_m: u32) -> Vec<Bar1m> {
    if period_m <= 1 {
        return bars.to_vec();
    }
    let mut buck: BTreeMap<(i32, u32, u32, u32), Vec<Bar1m>> = BTreeMap::new();
    for b in bars {
        let slot = (b.dt.hour() * 60 + b.dt.minute()) / period_m;
        let key = (b.dt.year(), b.dt.month(), b.dt.day(), slot);
        buck.entry(key).or_default().push(b.clone());
    }
    buck.values()
        .map(|lst| {
            let mut sorted = lst.clone();
            sorted.sort_by_key(|b| b.dt);
            merge_bars(&sorted)
        })
        .collect()
}

fn daily_from_1m(bars: &[Bar1m]) -> Vec<Bar1m> {
    let mut buck: BTreeMap<(i32, u32, u32), Vec<Bar1m>> = BTreeMap::new();
    for b in bars {
        let key = (b.dt.year(), b.dt.month(), b.dt.day());
        buck.entry(key).or_default().push(b.clone());
    }
    let mut out = Vec::new();
    for ((y, mo, d), lst) in buck {
        let mut sorted = lst;
        sorted.sort_by_key(|b| b.dt);
        let mut m = merge_bars(&sorted);
        m.dt = NaiveDate::from_ymd_opt(y, mo, d)
            .and_then(|date| NaiveTime::from_hms_opt(15, 0, 0).map(|t| NaiveDateTime::new(date, t)))
            .unwrap();
        out.push(m);
    }
    out.sort_by_key(|b| b.dt);
    out
}

fn weekly_from_daily(bars: &[Bar1m]) -> Vec<Bar1m> {
    let mut buck: BTreeMap<(i32, u32), Vec<Bar1m>> = BTreeMap::new();
    for b in bars {
        let date = b.dt.date();
        let iso = date.iso_week();
        buck.entry((iso.year(), iso.week())).or_default().push(b.clone());
    }
    buck.values()
        .map(|lst| {
            let mut sorted = lst.clone();
            sorted.sort_by_key(|b| b.dt);
            merge_bars(&sorted)
        })
        .collect()
}

fn monthly_from_daily(bars: &[Bar1m]) -> Vec<Bar1m> {
    let mut buck: BTreeMap<(i32, u32), Vec<Bar1m>> = BTreeMap::new();
    for b in bars {
        buck.entry((b.dt.year(), b.dt.month()))
            .or_default()
            .push(b.clone());
    }
    buck.values()
        .map(|lst| {
            let mut sorted = lst.clone();
            sorted.sort_by_key(|b| b.dt);
            merge_bars(&sorted)
        })
        .collect()
}

fn yearly_from_daily(bars: &[Bar1m]) -> Vec<Bar1m> {
    let mut buck: BTreeMap<i32, Vec<Bar1m>> = BTreeMap::new();
    for b in bars {
        buck.entry(b.dt.year()).or_default().push(b.clone());
    }
    buck.values()
        .map(|lst| {
            let mut sorted = lst.clone();
            sorted.sort_by_key(|b| b.dt);
            merge_bars(&sorted)
        })
        .collect()
}

/// 连续交易日每 n 根合并（日 K 已按交易日排序）。
fn nday_from_daily(bars: &[Bar1m], n: usize) -> Vec<Bar1m> {
    if n <= 1 {
        return bars.to_vec();
    }
    let mut out = Vec::new();
    let mut i = 0;
    while i < bars.len() {
        let end = (i + n).min(bars.len());
        out.push(merge_bars(&bars[i..end]));
        i = end;
    }
    out
}

/// 日历多月：年内 floor((m-1)/span)。
fn multi_month_from_daily(bars: &[Bar1m], span: u32) -> Vec<Bar1m> {
    if span <= 1 {
        return monthly_from_daily(bars);
    }
    let mut buck: BTreeMap<(i32, u32), Vec<Bar1m>> = BTreeMap::new();
    for b in bars {
        let slot = (b.dt.month() - 1) / span;
        buck.entry((b.dt.year(), slot))
            .or_default()
            .push(b.clone());
    }
    buck.values()
        .map(|lst| {
            let mut sorted = lst.clone();
            sorted.sort_by_key(|b| b.dt);
            merge_bars(&sorted)
        })
        .collect()
}

/// 日历多年：floor(y/span)*span 对齐。
fn multi_year_from_daily(bars: &[Bar1m], span: u32) -> Vec<Bar1m> {
    if span <= 1 {
        return yearly_from_daily(bars);
    }
    let mut buck: BTreeMap<i32, Vec<Bar1m>> = BTreeMap::new();
    for b in bars {
        let y0 = (b.dt.year().div_euclid(span as i32)) * span as i32;
        buck.entry(y0).or_default().push(b.clone());
    }
    buck.values()
        .map(|lst| {
            let mut sorted = lst.clone();
            sorted.sort_by_key(|b| b.dt);
            merge_bars(&sorted)
        })
        .collect()
}

fn rows_to_period(bars_1m: Vec<Bar1m>, period: KlinePeriod) -> Result<Vec<KlineBar>> {
    if period.is_tick() {
        return Err(ChanDataError::msg("tick 周期不应走 1m 升周期"));
    }
    let bars = if let Some(pm) = period.minute_slot() {
        resample_minutes(&bars_1m, pm)
    } else {
        let daily = daily_from_1m(&bars_1m);
        match period {
            KlinePeriod::Day => daily,
            KlinePeriod::Day3 => nday_from_daily(&daily, 3),
            KlinePeriod::Week => weekly_from_daily(&daily),
            KlinePeriod::Month
            | KlinePeriod::Month3
            | KlinePeriod::Month6
            | KlinePeriod::Month9
            | KlinePeriod::Month12
            | KlinePeriod::Quarter => {
                let span = period.month_span().unwrap_or(1);
                multi_month_from_daily(&daily, span)
            }
            KlinePeriod::Year | KlinePeriod::Year3 | KlinePeriod::Year6 => {
                let span = period.year_span().unwrap_or(1);
                multi_year_from_daily(&daily, span)
            }
            _ => daily,
        }
    };
    Ok(bars
        .into_iter()
        .enumerate()
        .map(|(i, b)| {
            let mut k = bar_to_kline(b);
            k.idx = i as i32;
            k
        })
        .collect())
}

fn filter_bars_by_datetime(
    bars: Vec<KlineBar>,
    begin_dt: NaiveDateTime,
    end_dt: NaiveDateTime,
) -> Vec<KlineBar> {
    let begin_ms = Utc.from_utc_datetime(&begin_dt).timestamp_millis();
    let end_ms = Utc.from_utc_datetime(&end_dt).timestamp_millis();
    bars.into_iter()
        .filter(|b| b.time_ms >= begin_ms && b.time_ms <= end_ms)
        .enumerate()
        .map(|(i, mut b)| {
            b.idx = i as i32;
            b
        })
        .collect()
}

fn bar_to_kline(b: Bar1m) -> KlineBar {
    datetime_to_kline(
        b.dt, b.open, b.high, b.low, b.close, b.volume, b.amount, false,
    )
}

fn datetime_to_kline(
    dt: NaiveDateTime,
    open: f64,
    high: f64,
    low: f64,
    close: f64,
    volume: f64,
    amount: f64,
    with_seconds: bool,
) -> KlineBar {
    let time_ms = Utc.from_utc_datetime(&dt).timestamp_millis();
    let time_text = if with_seconds {
        format!(
            "{:04}/{:02}/{:02} {:02}:{:02}:{:02}",
            dt.year(),
            dt.month(),
            dt.day(),
            dt.hour(),
            dt.minute(),
            dt.second()
        )
    } else {
        format!(
            "{:04}/{:02}/{:02} {:02}:{:02}",
            dt.year(),
            dt.month(),
            dt.day(),
            dt.hour(),
            dt.minute()
        )
    };
    KlineBar {
        idx: 0,
        time_ms,
        time_text,
        open,
        high,
        low,
        close,
        volume,
        amount,
        metrics: serde_json::Map::new(),
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn parse_datetime_bound_supports_seconds() {
        let begin = parse_datetime_bound("2004/06/25 09:30:15", BoundKind::Begin).unwrap();
        assert_eq!(begin.hour(), 9);
        assert_eq!(begin.minute(), 30);
        assert_eq!(begin.second(), 15);

        let end = parse_datetime_bound("2004/07/29", BoundKind::End).unwrap();
        assert_eq!(end.hour(), 23);
        assert_eq!(end.minute(), 59);
        assert_eq!(end.second(), 59);
    }

    #[test]
    fn filter_bars_by_datetime_trims_edges() {
        let mk = |h, m| {
            let dt = NaiveDate::from_ymd_opt(2004, 6, 25)
                .and_then(|d| NaiveTime::from_hms_opt(h, m, 0).map(|t| NaiveDateTime::new(d, t)))
                .unwrap();
            bar_to_kline(Bar1m {
                dt,
                open: 1.0,
                high: 1.0,
                low: 1.0,
                close: 1.0,
                volume: 1.0,
                amount: 1.0,
            })
        };
        let bars = vec![mk(9, 30), mk(10, 0), mk(10, 30)];
        let begin = parse_datetime_bound("2004/06/25 09:45:00", BoundKind::Begin).unwrap();
        let end = parse_datetime_bound("2004/06/25 10:15:00", BoundKind::End).unwrap();
        let out = filter_bars_by_datetime(bars, begin, end);
        assert_eq!(out.len(), 1);
        assert_eq!(out[0].time_text, "2004/06/25 10:00");
    }

    #[test]
    fn list_codes_non_empty_when_data_exists() {
        let root = default_data_root();
        if root.is_dir() {
            let codes = list_stock_codes(&root).unwrap();
            assert!(!codes.is_empty());
        }
    }

    #[test]
    fn load_test_stock_four_1m_bars() {
        let root = default_data_root();
        let test_dir = root.join(TEST_STOCK_FOLDER);
        if !test_dir.is_dir() {
            return;
        }
        let codes = list_stock_codes(&root).unwrap();
        assert!(codes.iter().any(|c| c == TEST_STOCK_FOLDER));

        // 有 custom.ohlc.csv 时直读（行即 K），区间内根数随 CSV 变化；无 CSV 时回退分笔聚合为 4 根
        let bars = load_klines(
            &root,
            TEST_STOCK_FOLDER,
            "2026/07/10 09:30:00",
            "2026/07/10 09:33:59",
            KlinePeriod::M1,
        )
        .unwrap();
        assert!(!bars.is_empty(), "test 区间应至少有一根K");
        if !test_ohlc_csv_path(&root).is_file() {
            assert_eq!(bars.len(), 4);
            let ohlc: Vec<(f64, f64, f64, f64)> = bars
                .iter()
                .map(|b| (b.open, b.high, b.low, b.close))
                .collect();
            assert_eq!(
                ohlc,
                vec![
                    (3.0, 4.0, 3.0, 4.0),
                    (2.0, 3.0, 2.0, 3.0),
                    (3.0, 4.0, 3.0, 4.0),
                    (1.0, 4.0, 1.0, 4.0)
                ]
            );
        }
    }

    #[test]
    fn kline_period_parse_tick_and_extended() {
        assert_eq!(KlinePeriod::parse("tick"), Some(KlinePeriod::Tick));
        assert_eq!(KlinePeriod::parse("2h"), Some(KlinePeriod::H2));
        assert_eq!(KlinePeriod::parse("3d"), Some(KlinePeriod::Day3));
        assert_eq!(KlinePeriod::parse("3mon"), Some(KlinePeriod::Month3));
        assert_eq!(KlinePeriod::parse("3y"), Some(KlinePeriod::Year3));
        assert_eq!(KlinePeriod::H2.minute_slot(), Some(120));
    }

    #[test]
    fn load_001312_tick_more_bars_than_1m() {
        let root = default_data_root();
        let folder = root.join("001312");
        if !folder.is_dir() {
            return;
        }
        let tick = load_klines(
            &root,
            "001312",
            "2026/04/21 09:25:00",
            "2026/04/21 09:35:00",
            KlinePeriod::Tick,
        )
        .unwrap();
        let m1 = load_klines(
            &root,
            "001312",
            "2026/04/21 09:25:00",
            "2026/04/21 09:35:00",
            KlinePeriod::M1,
        )
        .unwrap();
        assert!(tick.len() > m1.len(), "tick={} m1={}", tick.len(), m1.len());
        // 一字线
        assert!((tick[0].open - tick[0].close).abs() < 1e-12);
        assert!((tick[0].high - tick[0].low).abs() < 1e-12);
        // 同分钟合成秒：time_text 含秒
        assert!(tick.iter().any(|b| b.time_text.matches(':').count() >= 2));
        // time_ms 递增
        for w in tick.windows(2) {
            assert!(w[0].time_ms < w[1].time_ms);
        }
    }

    #[test]
    fn test_ohlc_csv_roundtrip_and_validation() {
        let dir = std::env::temp_dir().join(format!("chan_ohlc_{}", std::process::id()));
        let _ = std::fs::remove_dir_all(&dir);
        std::fs::create_dir_all(&dir).unwrap();
        let path = dir.join("custom.ohlc.csv");

        let bars = vec![
            KlineBar {
                idx: 0,
                time_ms: 0,
                time_text: "2026/07/10 09:30:00".into(),
                open: 3.0,
                high: 4.0,
                low: 3.0,
                close: 4.0,
                volume: 100.0,
                amount: 0.0,
                metrics: Default::default(),
            },
            KlineBar {
                idx: 1,
                time_ms: 0,
                time_text: "2026/07/10 09:31:00".into(),
                open: 2.0,
                high: 3.0,
                low: 2.0,
                close: 3.0,
                volume: 0.0,
                amount: 0.0,
                metrics: Default::default(),
            },
        ];
        save_test_ohlc_csv(&path, &bars).unwrap();
        let loaded = load_test_ohlc_csv(&path).unwrap();
        assert_eq!(loaded.len(), 2);
        assert_eq!(loaded[0].open, 3.0);
        assert_eq!(loaded[1].close, 3.0);
        assert!(loaded[0].time_ms > 0);

        let bad = vec![KlineBar {
            idx: 0,
            time_ms: 0,
            time_text: "2026/07/10 09:30:00".into(),
            open: 5.0,
            high: 4.0,
            low: 3.0,
            close: 4.0,
            volume: 0.0,
            amount: 0.0,
            metrics: Default::default(),
        }];
        assert!(save_test_ohlc_csv(&path, &bad).is_err());
        let _ = std::fs::remove_dir_all(&dir);
    }

    #[test]
    fn load_klines_prefers_custom_ohlc_for_test() {
        let root = std::env::temp_dir().join(format!("chan_ohlc_root_{}", std::process::id()));
        let test_dir = root.join("test");
        let _ = std::fs::remove_dir_all(&root);
        std::fs::create_dir_all(&test_dir).unwrap();
        let bars = vec![KlineBar {
            idx: 0,
            time_ms: 0,
            time_text: "2026/07/10 09:30:00".into(),
            open: 1.0,
            high: 2.0,
            low: 1.0,
            close: 2.0,
            volume: 10.0,
            amount: 0.0,
            metrics: Default::default(),
        }];
        save_test_ohlc(&root, &bars).unwrap();
        let out = load_klines(
            &root,
            "test",
            "2026/07/10 09:00:00",
            "2026/07/10 10:00:00",
            KlinePeriod::Day,
        )
        .unwrap();
        assert_eq!(out.len(), 1);
        assert_eq!(out[0].high, 2.0);
        let _ = std::fs::remove_dir_all(&root);
    }

    #[test]
    fn test_stock_forces_file_even_if_protocol() {
        let root = std::env::temp_dir().join(format!("chan_ohlc_proto_{}", std::process::id()));
        let test_dir = root.join("test");
        let _ = std::fs::remove_dir_all(&root);
        std::fs::create_dir_all(&test_dir).unwrap();
        let bars = vec![KlineBar {
            idx: 0,
            time_ms: 0,
            time_text: "2026/07/10 09:30:00".into(),
            open: 1.0,
            high: 2.0,
            low: 1.0,
            close: 2.0,
            volume: 10.0,
            amount: 0.0,
            metrics: Default::default(),
        }];
        save_test_ohlc(&root, &bars).unwrap();
        let out = load_klines_with_source(
            &root,
            "test",
            "2026/07/10 09:00:00",
            "2026/07/10 10:00:00",
            KlinePeriod::Day,
            TickSource::Protocol,
        )
        .unwrap();
        assert_eq!(out.bars.len(), 1);
        assert!(out.quality.skip_prompts);
        assert_eq!(out.quality.source, "ohlc");
        let _ = std::fs::remove_dir_all(&root);
    }

    #[test]
    fn minute_source_aggregates_without_treating_rows_as_ticks() {
        let root = std::env::temp_dir().join(format!("chan_minute_src_{}", std::process::id()));
        let _ = std::fs::remove_dir_all(&root);
        std::fs::create_dir_all(root.join("test")).unwrap();
        let bars = vec![
            KlineBar {
                idx: 0,
                time_ms: 0,
                time_text: "2026/07/10 09:30:00".into(),
                open: 10.0,
                high: 12.0,
                low: 9.0,
                close: 11.0,
                volume: 1.0,
                amount: 0.0,
                metrics: Default::default(),
            },
            KlineBar {
                idx: 1,
                time_ms: 0,
                time_text: "2026/07/10 09:31:00".into(),
                open: 11.0,
                high: 13.0,
                low: 10.5,
                close: 12.5,
                volume: 2.0,
                amount: 0.0,
                metrics: Default::default(),
            },
        ];
        save_test_minute(&root, &bars).unwrap();
        let out = load_klines_with_source(
            &root,
            "test",
            "2026/07/10 09:00:00",
            "2026/07/10 10:00:00",
            KlinePeriod::M5,
            TickSource::File,
        )
        .unwrap();
        assert_eq!(out.bars.len(), 1);
        assert_eq!(out.bars[0].open, 10.0);
        assert_eq!(out.bars[0].high, 13.0);
        assert_eq!(out.bars[0].low, 9.0);
        assert_eq!(out.bars[0].close, 12.5);
        assert_eq!(out.quality.source, "1m");
        let err = load_klines_with_source(
            &root,
            "test",
            "2026/07/10 09:00:00",
            "2026/07/10 10:00:00",
            KlinePeriod::Tick,
            TickSource::File,
        );
        assert!(err.is_err());
        let _ = std::fs::remove_dir_all(&root);
    }

    /// 2026-11-26：1 分钟文件与分笔文件可同时存在，由 `default_data.txt` 决定 test 股加载哪一份。
    #[test]
    fn test_default_data_decides_which_file_when_both_exist() {
        let root = std::env::temp_dir().join(format!("chan_default_data_{}", std::process::id()));
        let _ = std::fs::remove_dir_all(&root);
        std::fs::create_dir_all(root.join("test")).unwrap();
        let mk = |idx: i32, text: &str, price: f64| KlineBar {
            idx,
            time_ms: 0,
            time_text: text.into(),
            open: price,
            high: price,
            low: price,
            close: price,
            volume: 1.0,
            amount: 0.0,
            metrics: Default::default(),
        };
        // 1 分钟文件收盘 11.0，分笔文件收盘 20.0，便于区分读了哪份
        save_test_minute(&root, &[mk(0, "2026/07/10 09:30:00", 11.0)]).unwrap();
        save_test_ohlc(
            &root,
            &[
                mk(0, "2026/07/10 09:30:00", 20.0),
                mk(1, "2026/07/10 09:30:03", 20.5),
            ],
        )
        .unwrap();
        let load = |p: KlinePeriod| {
            load_klines_with_source(
                &root,
                "test",
                "2026/07/10 09:00:00",
                "2026/07/10 10:00:00",
                p,
                TickSource::File,
            )
        };
        // 未设置：旧规则，有 1 分钟文件就用 1 分钟，分笔周期被拒
        assert_eq!(read_test_default_data(&root), TestDefaultData::Unset);
        assert_eq!(load(KlinePeriod::M1).unwrap().bars[0].close, 11.0);
        assert!(load(KlinePeriod::Tick).is_err());
        // 默认 = minute：与未设置一致
        write_test_default_data(&root, TestDefaultData::Minute).unwrap();
        assert_eq!(read_test_default_data(&root), TestDefaultData::Minute);
        assert_eq!(load(KlinePeriod::M1).unwrap().bars[0].close, 11.0);
        // 默认 = tick：分笔周期读分笔文件，1m 周期由分笔文件聚合
        write_test_default_data(&root, TestDefaultData::Tick).unwrap();
        assert_eq!(read_test_default_data(&root), TestDefaultData::Tick);
        let tick = load(KlinePeriod::Tick).unwrap();
        assert_eq!(tick.bars.len(), 2);
        assert_eq!(tick.bars[0].close, 20.0);
        assert_eq!(tick.quality.source, "ohlc");
        // 1m 周期来自分笔文件（价位都在 20 附近），而不是 1 分钟文件（11.0）
        assert!(load(KlinePeriod::M1).unwrap().bars[0].high > 15.0);
        // 默认 = tick 但分笔文件不存在：回落到 1 分钟文件
        std::fs::remove_file(test_ohlc_csv_path(&root)).unwrap();
        assert_eq!(load(KlinePeriod::M1).unwrap().bars[0].close, 11.0);
        // 清除标记
        write_test_default_data(&root, TestDefaultData::Unset).unwrap();
        assert_eq!(read_test_default_data(&root), TestDefaultData::Unset);
        assert!(!test_default_data_path(&root).exists());
        let _ = std::fs::remove_dir_all(&root);
    }

    #[test]
    fn protocol_source_uses_tdx_cache_not_adata_txt() {
        let root = std::env::temp_dir().join(format!("chan_tdx_root_{}", std::process::id()));
        let _ = std::fs::remove_dir_all(&root);
        std::fs::create_dir_all(root.join("002003")).unwrap();
        // 旧导出 txt 故意写成另一价，协议缓存才是权威
        std::fs::write(
            root.join("002003").join("20180110_002003.txt"),
            " 时间\t价格\t成交\t笔数\n09:30\t1.00\t1\t1\tB\n",
        )
        .unwrap();
        let cache_dir = root.join(".tdx_protocol_cache").join("002003");
        std::fs::create_dir_all(&cache_dir).unwrap();
        std::fs::write(
            cache_dir.join("20180110_002003.txt"),
            "                  20180110 (002003)\n 时间\t    价格\t    成交\t笔数\t\n09:30\t11.5000\t100\t3\tB\n#数据来源:通达信协议\n",
        )
        .unwrap();
        let file_out = load_klines_with_source(
            &root,
            "002003",
            "2018/01/10 09:30:00",
            "2018/01/10 09:30:59",
            KlinePeriod::Tick,
            TickSource::File,
        )
        .unwrap();
        assert!((file_out.bars[0].close - 1.0).abs() < 1e-9);
        let proto = load_klines_with_source(
            &root,
            "002003",
            "2018/01/10 09:30:00",
            "2018/01/10 09:30:59",
            KlinePeriod::Tick,
            TickSource::Protocol,
        )
        .unwrap();
        assert_eq!(proto.quality.source, "protocol");
        assert!((proto.bars[0].close - 11.5).abs() < 1e-9);
        assert!(!proto.quality.zero_tick_count);
        let _ = std::fs::remove_dir_all(&root);
    }
}


#[cfg(test)]
mod quote_options_tests { // MARKET_PATCH_20261208
    use super::*;

    #[test]
    fn six_digit_codes_keep_their_width() {
        assert_eq!(folder_from_code("002003"), "002003");
        assert_eq!(folder_from_code("2003"), "002003");
        assert_eq!(folder_from_code("sz002003"), "002003");
        assert_eq!(folder_from_code("test"), "test");
        assert!(is_allowed_stock_key("002003"));
        assert!(!is_allowed_stock_key("0070"));
    }

    #[test]
    fn quote_mode_parse() {
        assert_eq!(QuoteMode::parse(Some("native")), QuoteMode::Native);
        assert_eq!(QuoteMode::parse(Some(" NATIVE ")), QuoteMode::Native);
        assert_eq!(QuoteMode::parse(Some("tick")), QuoteMode::Tick);
        assert_eq!(QuoteMode::parse(None), QuoteMode::Tick);
    }

    #[test]
    fn native_plan_covers_every_non_tick_period() {
        for p in [
            "1m", "3m", "5m", "15m", "30m", "60m", "2h", "4h", "1d", "3d", "1w", "1mon", "3mon",
            "6mon", "9mon", "12mon", "1y", "3y", "6y",
        ] {
            let period = KlinePeriod::parse(p).unwrap();
            assert!(native_plan(period).is_some(), "{p} 没有原生映射");
        }
        assert!(native_plan(KlinePeriod::Tick).is_none());
        assert_eq!(native_plan(KlinePeriod::Day), Some((9, NativePost::Raw)));
        assert_eq!(native_plan(KlinePeriod::Week), Some((5, NativePost::Raw)));
        assert_eq!(native_plan(KlinePeriod::Month6), Some((6, NativePost::Months(6))));
    }

    #[test]
    fn native_post_builds_half_year_from_monthly() {
        let mk = |y: i32, m: u32, d: u32, o: f64, c: f64| crate::tdx_daily::NativeBar {
            dt: NaiveDate::from_ymd_opt(y, m, d)
                .unwrap()
                .and_hms_opt(15, 0, 0)
                .unwrap(),
            open: o,
            high: o.max(c) + 1.0,
            low: o.min(c) - 1.0,
            close: c,
            volume: 10.0,
            amount: 100.0,
        };
        // 1~6 月 → 一根上半年；7 月 → 下半年第一根
        let raw = vec![
            mk(2024, 1, 31, 10.0, 11.0),
            mk(2024, 2, 29, 11.0, 12.0),
            mk(2024, 3, 29, 12.0, 13.0),
            mk(2024, 4, 30, 13.0, 14.0),
            mk(2024, 5, 31, 14.0, 15.0),
            mk(2024, 6, 28, 15.0, 16.0),
            mk(2024, 7, 31, 16.0, 17.0),
        ];
        let bars = native_to_klines(raw, NativePost::Months(6));
        assert_eq!(bars.len(), 2);
        assert!((bars[0].open - 10.0).abs() < 1e-9);
        assert!((bars[0].close - 16.0).abs() < 1e-9);
        assert!((bars[0].volume - 60.0).abs() < 1e-9);
        assert_eq!(bars[1].idx, 1);
    }
}
