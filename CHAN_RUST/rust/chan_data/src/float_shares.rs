//! 流通股本/换手率数据：用通达信协议直接取「最新流通股本 + 历史股本变动」，
//! 落盘缓存成「日期 → 流通股本（股）」时间线，供换手率和筹码衰减使用。
//!
//! 数据来源（与项目已有的通达信行情链路同一组服务器）：
//! * 0x0010 财务信息：最新流通股本/总股本（万股）。
//! * 0x000f 除权除息：每次股本变动的前/后流通股本（万股）。

use std::fs;
use std::path::{Path, PathBuf};
use std::time::{SystemTime, UNIX_EPOCH};

use serde::{Deserialize, Serialize};

use crate::error::{ChanDataError, Result};
use crate::tdx_daily::{market_of_code, TdxSession, XdxrEvent};

/// 财务/除权取数主机（新协议握手已验证可用）。
const FINANCE_HOSTS: &[&str] = &[
    "180.153.18.170",
    "119.97.185.59",
    "101.33.225.16",
    "110.41.147.114",
];

/// 缓存有效期：7 天；过期后优先刷新，刷新失败仍回退旧缓存。
const CACHE_MAX_AGE_SECS: i64 = 7 * 86_400;

#[derive(Debug, Clone, Serialize, Deserialize, PartialEq)]
pub struct FloatSharePoint {
    /// YYYYMMDD（当日生效）
    pub date: i32,
    /// 流通股本（股）
    pub float_shares: f64,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct FloatSharesData {
    pub code: String,
    /// 拉取时间（Unix 秒）
    pub fetched_at: i64,
    /// 最新流通股本（股）
    pub latest_float_shares: f64,
    /// 最新总股本（股）
    pub latest_total_shares: f64,
    /// 最早一条股本记录之前的流通股本（股）
    pub initial_float_shares: f64,
    /// 按日期升序的股本变动时间线（股）
    pub timeline: Vec<FloatSharePoint>,
    #[serde(default)]
    pub source: String,
}

impl FloatSharesData {
    /// 某交易日（YYYYMMDD）生效的流通股本（股）。
    pub fn float_shares_at(&self, date: i32) -> f64 {
        if self.timeline.is_empty() {
            return self.latest_float_shares;
        }
        if date < self.timeline[0].date {
            return if self.initial_float_shares > 0.0 {
                self.initial_float_shares
            } else {
                self.timeline[0].float_shares
            };
        }
        // 二分：最后一个 date <= 查询日的点
        let mut lo = 0usize;
        let mut hi = self.timeline.len();
        while lo < hi {
            let mid = (lo + hi) / 2;
            if self.timeline[mid].date <= date {
                lo = mid + 1;
            } else {
                hi = mid;
            }
        }
        let idx = lo.saturating_sub(1);
        let v = self.timeline[idx].float_shares;
        if v > 0.0 {
            v
        } else {
            self.latest_float_shares
        }
    }
}

pub fn now_unix_secs() -> i64 {
    SystemTime::now()
        .duration_since(UNIX_EPOCH)
        .map(|d| d.as_secs() as i64)
        .unwrap_or(0)
}

pub fn cache_path(data_root: &Path, code: &str) -> PathBuf {
    data_root
        .join(".float_share_cache")
        .join(format!("{code}.json"))
}

fn validate_code(code: &str) -> Result<()> {
    if code.len() != 6 || !code.chars().all(|c| c.is_ascii_digit()) {
        return Err(ChanDataError::msg(format!(
            "流通股本只支持 6 位数字股票代码: {code}"
        )));
    }
    Ok(())
}

/// 从通达信实时拉取财务信息 + 除权除息记录并构造时间线。
pub fn fetch_float_shares_live(code: &str) -> Result<FloatSharesData> {
    validate_code(code)?;
    let market = market_of_code(code);
    let mut last_err: Option<ChanDataError> = None;
    for host in FINANCE_HOSTS {
        let attempt = (|| -> Result<(FinanceInfoLite, Vec<XdxrEvent>)> {
            let mut s = TdxSession::connect(host)?;
            let fin = s.finance_info(market, code)?;
            let xdxr = s.xdxr_rows(market, code)?;
            Ok((
                FinanceInfoLite {
                    float_shares_wan: fin.float_shares_wan as f64,
                    total_shares_wan: fin.total_shares_wan as f64,
                    updated_date: fin.updated_date,
                    ipo_date: fin.ipo_date,
                },
                xdxr,
            ))
        })();
        match attempt {
            Ok((fin, xdxr)) => {
                return Ok(build_float_shares_data(
                    code,
                    &fin,
                    &xdxr,
                    now_unix_secs(),
                ));
            }
            Err(e) => last_err = Some(e),
        }
    }
    Err(last_err.unwrap_or_else(|| ChanDataError::msg(format!("无法获取 {code} 的流通股本"))))
}

struct FinanceInfoLite {
    float_shares_wan: f64,
    total_shares_wan: f64,
    updated_date: i32,
    ipo_date: i32,
}

/// 由财务快照 + 除权除息记录拼出「日期 → 流通股本（股）」时间线。
pub fn build_float_shares_data(
    code: &str,
    fin: &impl FinanceView,
    xdxr: &[XdxrEvent],
    fetched_at: i64,
) -> FloatSharesData {
    let latest_float = (fin.float_shares_wan() * 10_000.0).max(0.0);
    let latest_total = (fin.total_shares_wan() * 10_000.0).max(0.0);

    // 只保留带「前/后流通股本」的股本变动记录（送配股上市、股本变化、回购等）。
    let mut raw: Vec<(i32, f64, f64)> = xdxr
        .iter()
        .filter(|e| (2..=10).contains(&e.category))
        .filter_map(|e| {
            let post = e.post_float_wan as f64 * 10_000.0;
            let prev = e.prev_float_wan as f64 * 10_000.0;
            if e.date > 0 && post.is_finite() && post > 0.0 {
                Some((e.date, if prev.is_finite() && prev > 0.0 { prev } else { 0.0 }, post))
            } else {
                None
            }
        })
        .collect();
    raw.sort_by_key(|x| x.0);

    // 同一天多条记录取最后一条（例如 10送转 的 category=1 与送配股上市 category=2 同日）。
    let mut dedup: Vec<(i32, f64, f64)> = Vec::with_capacity(raw.len());
    for row in raw {
        if let Some(last) = dedup.last_mut() {
            if last.0 == row.0 {
                *last = row;
                continue;
            }
        }
        dedup.push(row);
    }

    let initial_float = dedup
        .first()
        .map(|(_, prev, post)| if *prev > 0.0 { *prev } else { *post })
        .unwrap_or(latest_float);

    let mut timeline: Vec<FloatSharePoint> = Vec::with_capacity(dedup.len());
    for (date, _, post) in dedup {
        let changed = timeline
            .last()
            .map(|p| (p.float_shares - post).abs() > 0.5)
            .unwrap_or(true);
        if changed {
            timeline.push(FloatSharePoint {
                date,
                float_shares: post,
            });
        }
    }

    if timeline.is_empty() && latest_float > 0.0 {
        let date = if fin.ipo_date() > 0 { fin.ipo_date() } else { 19900101 };
        timeline.push(FloatSharePoint {
            date,
            float_shares: latest_float,
        });
    } else if latest_float > 0.0 {
        let last_diff = timeline
            .last()
            .map(|p| (p.float_shares - latest_float).abs())
            .unwrap_or(f64::INFINITY);
        // 最新财务快照和最后一条除权记录对不上（例如新公告变动还没进 xdxr）→ 补一点。
        if last_diff > latest_float * 0.005 {
            let date = if fin.updated_date() > 0 {
                fin.updated_date()
            } else {
                today_date8()
            };
            if let Some(last) = timeline.last_mut() {
                if last.date == date {
                    last.float_shares = latest_float;
                } else if date > last.date {
                    timeline.push(FloatSharePoint {
                        date,
                        float_shares: latest_float,
                    });
                }
            }
        }
    }

    FloatSharesData {
        code: code.to_string(),
        fetched_at,
        latest_float_shares: latest_float,
        latest_total_shares: latest_total,
        initial_float_shares: if initial_float > 0.0 {
            initial_float
        } else {
            latest_float
        },
        timeline,
        source: "tdx".to_string(),
    }
}

pub trait FinanceView {
    fn float_shares_wan(&self) -> f64;
    fn total_shares_wan(&self) -> f64;
    fn updated_date(&self) -> i32;
    fn ipo_date(&self) -> i32;
}

impl FinanceView for FinanceInfoLite {
    fn float_shares_wan(&self) -> f64 {
        self.float_shares_wan
    }
    fn total_shares_wan(&self) -> f64 {
        self.total_shares_wan
    }
    fn updated_date(&self) -> i32 {
        self.updated_date
    }
    fn ipo_date(&self) -> i32 {
        self.ipo_date
    }
}

fn today_date8() -> i32 {
    use chrono::Datelike;
    let now = chrono::Local::now();
    now.year() * 10000 + now.month() as i32 * 100 + now.day() as i32
}

/// 读取本地缓存（不联网）。
pub fn read_float_shares_cache(data_root: &Path, code: &str) -> Option<FloatSharesData> {
    let path = cache_path(data_root, code);
    let text = fs::read_to_string(path).ok()?;
    serde_json::from_str::<FloatSharesData>(&text).ok()
}

/// 获取流通股本时间线：优先本地缓存；过期/缺失时联网刷新，失败时回退旧缓存。
pub fn load_float_shares(
    data_root: &Path,
    code: &str,
    refresh: bool,
) -> Result<FloatSharesData> {
    validate_code(code)?;
    let cached = read_float_shares_cache(data_root, code);
    let now = now_unix_secs();
    if !refresh {
        if let Some(c) = cached.as_ref() {
            if now - c.fetched_at <= CACHE_MAX_AGE_SECS && c.latest_float_shares > 0.0 {
                return Ok(c.clone());
            }
        }
    }
    match fetch_float_shares_live(code) {
        Ok(data) => {
            let _ = write_float_shares_cache(data_root, &data);
            Ok(data)
        }
        Err(e) => {
            if let Some(c) = cached {
                Ok(c)
            } else {
                Err(e)
            }
        }
    }
}

pub fn write_float_shares_cache(data_root: &Path, data: &FloatSharesData) -> Result<PathBuf> {
    let path = cache_path(data_root, &data.code);
    if let Some(dir) = path.parent() {
        fs::create_dir_all(dir)?;
    }
    let text = serde_json::to_string_pretty(data)
        .map_err(|e| ChanDataError::msg(format!("流通股本缓存序列化失败: {e}")))?;
    let tmp = path.with_extension("json.tmp");
    fs::write(&tmp, text)?;
    fs::rename(&tmp, &path)?;
    Ok(path)
}

#[cfg(test)]
mod tests {
    use super::*;

    struct Fin(f64, f64, i32, i32);
    impl FinanceView for Fin {
        fn float_shares_wan(&self) -> f64 { self.0 }
        fn total_shares_wan(&self) -> f64 { self.1 }
        fn updated_date(&self) -> i32 { self.2 }
        fn ipo_date(&self) -> i32 { self.3 }
    }

    fn ev(date: i32, cat: u8, prev: f32, post: f32) -> XdxrEvent {
        XdxrEvent {
            date,
            category: cat,
            songzhuangu: 0.0,
            prev_float_wan: prev,
            prev_total_wan: 0.0,
            post_float_wan: post,
            post_total_wan: 0.0,
        }
    }

    #[test]
    fn timeline_uses_share_changes_and_falls_back_to_initial() {
        let fin = Fin(234372.9, 251250.0, 20261028, 20080828);
        let xdxr = vec![
            ev(20080828, 5, 0.0, 5600.0),
            ev(20150512, 1, 0.0, 0.0),
            ev(20150512, 2, 100500.0, 251250.0),
            ev(20251231, 5, 251250.0, 234372.9),
        ];
        let d = build_float_shares_data("002269", &fin, &xdxr, 1);
        assert_eq!(d.timeline.len(), 3);
        assert_eq!(d.timeline[0].date, 20080828);
        assert!((d.timeline[0].float_shares - 56_000_000.0).abs() < 1.0);
        assert!((d.float_shares_at(20100101) - 56_000_000.0).abs() < 1.0);
        assert!((d.float_shares_at(20150512) - 2_512_500_000.0).abs() < 1.0);
        assert!((d.float_shares_at(20260101) - 2_343_729_000.0).abs() < 100.0);
        assert!((d.float_shares_at(19900101) - 56_000_000.0).abs() < 1.0);
    }
}
