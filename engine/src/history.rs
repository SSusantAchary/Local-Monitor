use std::collections::BTreeMap;
use std::ffi::{c_char, c_int, c_void, CStr, CString};
use std::fs;
use std::ptr;
use std::sync::Mutex;
use std::time::{SystemTime, UNIX_EPOCH};

#[repr(C)]
struct sqlite3 { _private: [u8; 0] }
#[repr(C)]
struct sqlite3_stmt { _private: [u8; 0] }

const SQLITE_TRANSIENT: isize = -1;

const SQLITE_OK: c_int = 0;
const SQLITE_ROW: c_int = 100;
const SQLITE_DONE: c_int = 101;
const SQLITE_CORRUPT: c_int = 11;
const SQLITE_FULL: c_int = 13;
const SQLITE_NOTADB: c_int = 26;
const SQLITE_OPEN_READWRITE: c_int = 0x0000_0002;
const SQLITE_OPEN_CREATE: c_int = 0x0000_0004;
const SQLITE_OPEN_FULLMUTEX: c_int = 0x0001_0000;
const SQLITE_NULL: c_int = 5;

#[link(name = "sqlite3")]
extern "C" {
    fn sqlite3_open_v2(filename: *const c_char, pp_db: *mut *mut sqlite3,
                       flags: c_int, z_vfs: *const c_char) -> c_int;
    fn sqlite3_close(db: *mut sqlite3) -> c_int;
    fn sqlite3_errmsg(db: *mut sqlite3) -> *const c_char;
    fn sqlite3_exec(db: *mut sqlite3, sql: *const c_char,
                    callback: Option<unsafe extern "C" fn(*mut c_void, c_int, *mut *mut c_char, *mut *mut c_char) -> c_int>,
                    arg: *mut c_void, errmsg: *mut *mut c_char) -> c_int;
    fn sqlite3_free(ptr: *mut c_void);
    fn sqlite3_prepare_v2(db: *mut sqlite3, z_sql: *const c_char, n_byte: c_int,
                          pp_stmt: *mut *mut sqlite3_stmt, pz_tail: *mut *const c_char) -> c_int;
    fn sqlite3_finalize(stmt: *mut sqlite3_stmt) -> c_int;
    fn sqlite3_step(stmt: *mut sqlite3_stmt) -> c_int;
    fn sqlite3_reset(stmt: *mut sqlite3_stmt) -> c_int;
    fn sqlite3_clear_bindings(stmt: *mut sqlite3_stmt) -> c_int;
    fn sqlite3_bind_null(stmt: *mut sqlite3_stmt, idx: c_int) -> c_int;
    fn sqlite3_bind_int64(stmt: *mut sqlite3_stmt, idx: c_int, value: i64) -> c_int;
    fn sqlite3_bind_double(stmt: *mut sqlite3_stmt, idx: c_int, value: f64) -> c_int;
    fn sqlite3_bind_text(stmt: *mut sqlite3_stmt, idx: c_int, value: *const c_char,
                         n: c_int, destructor: isize) -> c_int;
    fn sqlite3_column_type(stmt: *mut sqlite3_stmt, col: c_int) -> c_int;
    fn sqlite3_column_int64(stmt: *mut sqlite3_stmt, col: c_int) -> i64;
    fn sqlite3_column_double(stmt: *mut sqlite3_stmt, col: c_int) -> f64;
    fn sqlite3_column_text(stmt: *mut sqlite3_stmt, col: c_int) -> *const u8;
    fn sqlite3_column_bytes(stmt: *mut sqlite3_stmt, col: c_int) -> c_int;
    fn sqlite3_busy_timeout(db: *mut sqlite3, ms: c_int) -> c_int;
    fn sqlite3_last_insert_rowid(db: *mut sqlite3) -> i64;
    fn sqlite3_changes(db: *mut sqlite3) -> c_int;
}

pub const LM_HISTORY_OK: i32 = 0;
pub const LM_HISTORY_BUFFER_TOO_SMALL: i32 = 1;
pub const LM_HISTORY_UNAVAILABLE: i32 = -1;
pub const LM_HISTORY_FULL: i32 = -2;
pub const LM_HISTORY_CORRUPT: i32 = -3;

#[repr(C)]
#[derive(Clone, Copy)]
pub struct LMHistoryConfig {
    pub abi_version: u32,
    pub struct_size: u32,
    pub raw_retention_hours: f64,
    pub rollup_1m_retention_days: f64,
    pub rollup_5m_retention_days: f64,
    pub request_retention_days: f64,
    pub max_database_bytes: u64,
    pub store_process_names: u8,
    pub reserved: [u8; 7],
}

#[repr(C)]
#[derive(Clone, Copy)]
pub struct LMHostHistoryRow {
    pub abi_version: u32,
    pub struct_size: u32,
    pub ts_utc: f64,
    pub ts_mono: f64,
    pub session_id: i64,
    pub cpu_percent: f64,
    pub memory_pressure: i32,
    pub compressed_bytes: u64,
    pub swap_used_bytes: u64,
    pub swap_total_bytes: u64,
    pub swap_in_bps: f64,
    pub swap_out_bps: f64,
    pub disk_total_bytes: u64,
    pub disk_available_bytes: u64,
    pub disk_used_bytes: u64,
    pub disk_read_bps: f64,
    pub disk_write_bps: f64,
    pub net_physical_rx_bps: f64,
    pub net_physical_tx_bps: f64,
    pub net_virtual_rx_bps: f64,
    pub net_virtual_tx_bps: f64,
    pub thermal_state: i32,
    pub gap: u8,
    pub cpu_available: u8,
    pub memory_available: u8,
    pub swap_available: u8,
    pub disk_available: u8,
    pub network_available: u8,
    pub reserved: [u8; 2],
}

#[repr(C)]
#[derive(Clone, Copy)]
pub struct LMRequestHistoryRow {
    pub abi_version: u32,
    pub struct_size: u32,
    pub request_id: [c_char; 64],
    pub runtime_instance_id: [c_char; 64],
    pub model_id: [c_char; 128],
    pub started_at_utc: f64,
    pub finished_at_utc: f64,
    pub received_at_utc: f64,
    pub status: [c_char; 32],
    pub finish_reason: [c_char; 32],
    pub prompt_tokens: i64,
    pub reused_tokens: i64,
    pub actual_prefill_tokens: i64,
    pub generated_tokens: i64,
    pub decode_rate: f64,
    pub duration_ms: f64,
    pub time_to_first_token_ms: f64,
    pub queue_ms: f64,
    pub prefill_ms: f64,
    pub decode_ms: f64,
    pub prefill_tokens_per_second: f64,
    pub tokens_per_second: f64,
    pub context_used: i64,
    pub memory_used_bytes: i64,
    pub memory_peak_bytes: i64,
    pub cache_bytes: i64,
    pub cache_backend: [c_char; 32],
    pub alignment_uncertainty_ms: f64,
}

#[repr(C)]
#[derive(Clone, Copy)]
pub struct LMProcessHistoryRow {
    pub abi_version: u32,
    pub struct_size: u32,
    pub ts_utc: f64,
    pub pid: u32,
    pub start_time_us: u64,
    pub name: [c_char; 64],
    pub group_name: [c_char; 32],
    pub attribution: [c_char; 32],
    pub cpu_percent: f64,
    pub footprint_bytes: u64,
    pub disk_read_bps: f64,
    pub disk_write_bps: f64,
    pub pinned: u8,
    pub cpu_available: u8,
    pub memory_available: u8,
    pub disk_io_available: u8,
}

#[repr(C)]
#[derive(Clone, Copy)]
pub struct LMMarkerRow {
    pub abi_version: u32,
    pub struct_size: u32,
    pub ts_utc: f64,
    pub kind: [c_char; 32],
    pub label: [c_char; 128],
    pub request_id: [c_char; 64],
    pub severity: i32,
}

#[repr(C)]
#[derive(Clone, Copy)]
pub struct LMRollupRow {
    pub abi_version: u32,
    pub struct_size: u32,
    pub bucket_start_utc: i64,
    pub bucket_seconds: i32,
    pub metric: [c_char; 32],
    pub valid_count: i64,
    pub covered_seconds: f64,
    pub min: f64,
    pub mean: f64,
    pub max: f64,
    pub gap: u8,
    pub reserved: [u8; 7],
}

#[repr(C)]
#[derive(Clone, Copy)]
pub struct LMHistoryStats {
    pub abi_version: u32,
    pub struct_size: u32,
    pub database_bytes: u64,
    pub wal_bytes: u64,
    pub host_samples: u64,
    pub requests: u64,
    pub process_samples: u64,
    pub markers: u64,
    pub rollups: u64,
    pub current_session_id: i64,
    pub last_error_code: i32,
    pub last_error: [c_char; 256],
}

struct HistoryStore {
    db: *mut sqlite3,
    path: String,
    config: LMHistoryConfig,
    session_id: i64,
    last_error: String,
}

unsafe impl Send for HistoryStore {}

impl HistoryStore {
    fn set_error(&mut self, code: c_int) {
        let message = unsafe {
            let ptr = sqlite3_errmsg(self.db);
            if ptr.is_null() { format!("sqlite error {code}") }
            else { CStr::from_ptr(ptr).to_string_lossy().into_owned() }
        };
        self.last_error = message;
    }

    fn exec(&mut self, sql: &str) -> Result<(), c_int> {
        let c_sql = CString::new(sql).map_err(|_| SQLITE_CORRUPT)?;
        let mut errmsg: *mut c_char = ptr::null_mut();
        let code = unsafe { sqlite3_exec(self.db, c_sql.as_ptr(), None, ptr::null_mut(), &mut errmsg) };
        if !errmsg.is_null() { unsafe { sqlite3_free(errmsg as *mut c_void) }; }
        if code != SQLITE_OK { self.set_error(code); return Err(code); }
        Ok(())
    }

    fn prepare(&mut self, sql: &str) -> Result<*mut sqlite3_stmt, c_int> {
        let c_sql = CString::new(sql).map_err(|_| SQLITE_CORRUPT)?;
        let mut stmt: *mut sqlite3_stmt = ptr::null_mut();
        let code = unsafe { sqlite3_prepare_v2(self.db, c_sql.as_ptr(), -1, &mut stmt, ptr::null_mut()) };
        if code != SQLITE_OK { self.set_error(code); return Err(code); }
        Ok(stmt)
    }

    fn create_schema(&mut self) -> Result<(), c_int> {
        self.exec(
            "CREATE TABLE IF NOT EXISTS meta (key TEXT PRIMARY KEY, value TEXT NOT NULL);
             CREATE TABLE IF NOT EXISTS sessions (
               id INTEGER PRIMARY KEY AUTOINCREMENT, started_at_utc REAL NOT NULL,
               started_mono REAL NOT NULL, ended_at_utc REAL, ended_mono REAL, reason TEXT);
             CREATE TABLE IF NOT EXISTS host_samples (
               id INTEGER PRIMARY KEY AUTOINCREMENT, ts_utc REAL NOT NULL, ts_mono REAL NOT NULL,
               session_id INTEGER NOT NULL, cpu_percent REAL, memory_pressure INTEGER,
               compressed_bytes INTEGER, swap_used_bytes INTEGER, swap_total_bytes INTEGER,
               swap_in_bps REAL, swap_out_bps REAL, disk_total_bytes INTEGER,
               disk_available_bytes INTEGER, disk_used_bytes INTEGER, disk_read_bps REAL,
               disk_write_bps REAL, net_physical_rx_bps REAL, net_physical_tx_bps REAL,
               net_virtual_rx_bps REAL, net_virtual_tx_bps REAL, thermal_state INTEGER,
               gap INTEGER NOT NULL DEFAULT 0);
             CREATE INDEX IF NOT EXISTS idx_host_samples_ts ON host_samples(ts_utc);
             CREATE TABLE IF NOT EXISTS host_rollups (
               bucket_start_utc INTEGER NOT NULL, bucket_seconds INTEGER NOT NULL,
               metric TEXT NOT NULL, valid_count INTEGER NOT NULL, covered_seconds REAL NOT NULL,
               min REAL NOT NULL, mean REAL NOT NULL, max REAL NOT NULL,
               gap INTEGER NOT NULL DEFAULT 0,
               PRIMARY KEY (bucket_start_utc, bucket_seconds, metric));
             CREATE INDEX IF NOT EXISTS idx_host_rollups_metric_ts
               ON host_rollups(metric, bucket_seconds, bucket_start_utc);
             CREATE TABLE IF NOT EXISTS requests (
               request_id TEXT PRIMARY KEY, runtime_instance_id TEXT, model_id TEXT,
               started_at_utc REAL, finished_at_utc REAL, received_at_utc REAL,
               status TEXT, finish_reason TEXT, prompt_tokens INTEGER, reused_tokens INTEGER,
               actual_prefill_tokens INTEGER, generated_tokens INTEGER, decode_rate REAL,
               duration_ms REAL, time_to_first_token_ms REAL, queue_ms REAL, prefill_ms REAL,
               decode_ms REAL, prefill_tokens_per_second REAL, tokens_per_second REAL,
               context_used INTEGER, memory_used_bytes INTEGER, memory_peak_bytes INTEGER,
               cache_bytes INTEGER, cache_backend TEXT, alignment_uncertainty_ms REAL);
             CREATE INDEX IF NOT EXISTS idx_requests_finished ON requests(finished_at_utc);
             CREATE INDEX IF NOT EXISTS idx_requests_model ON requests(model_id, finished_at_utc);
             CREATE TABLE IF NOT EXISTS process_samples (
               id INTEGER PRIMARY KEY AUTOINCREMENT, ts_utc REAL NOT NULL, pid INTEGER NOT NULL,
               start_time_us INTEGER NOT NULL, name TEXT, group_name TEXT, attribution TEXT,
               cpu_percent REAL, footprint_bytes INTEGER, disk_read_bps REAL,
               disk_write_bps REAL, pinned INTEGER NOT NULL DEFAULT 0);
             CREATE INDEX IF NOT EXISTS idx_process_samples_ts ON process_samples(ts_utc);
             CREATE TABLE IF NOT EXISTS markers (
               id INTEGER PRIMARY KEY AUTOINCREMENT, ts_utc REAL NOT NULL, kind TEXT NOT NULL,
               label TEXT, request_id TEXT, severity INTEGER NOT NULL DEFAULT 0);
             CREATE INDEX IF NOT EXISTS idx_markers_ts ON markers(ts_utc);
             INSERT OR IGNORE INTO meta(key, value) VALUES ('schema_version', '1');",
        )
    }

    fn start_session(&mut self) -> Result<(), c_int> {
        let stmt = self.prepare(
            "INSERT INTO sessions(started_at_utc, started_mono, reason) VALUES (?, ?, 'startup')",
        )?;
        let code = unsafe {
            sqlite3_bind_double(stmt, 1, unix_now());
            sqlite3_bind_double(stmt, 2, 0.0);
            let step = sqlite3_step(stmt);
            sqlite3_finalize(stmt);
            step
        };
        if code != SQLITE_DONE { self.set_error(code); return Err(code); }
        self.session_id = unsafe { sqlite3_last_insert_rowid(self.db) };
        Ok(())
    }

    fn insert_host_sample(&mut self, row: &LMHostHistoryRow) -> Result<(), c_int> {
        let stmt = self.prepare(
            "INSERT INTO host_samples(
               ts_utc, ts_mono, session_id, cpu_percent, memory_pressure, compressed_bytes,
               swap_used_bytes, swap_total_bytes, swap_in_bps, swap_out_bps,
               disk_total_bytes, disk_available_bytes, disk_used_bytes, disk_read_bps,
               disk_write_bps, net_physical_rx_bps, net_physical_tx_bps,
               net_virtual_rx_bps, net_virtual_tx_bps, thermal_state, gap)
             VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)",
        )?;
        let cpu = if row.cpu_available != 0 && row.cpu_percent >= 0.0 { Some(row.cpu_percent) } else { None };
        let pressure = if row.memory_pressure > 0 { Some(row.memory_pressure as i64) } else { None };
        let compressed = if row.memory_available != 0 { Some(row.compressed_bytes as i64) } else { None };
        let swap_used = if row.swap_available != 0 { Some(row.swap_used_bytes as i64) } else { None };
        let swap_total = if row.swap_available != 0 { Some(row.swap_total_bytes as i64) } else { None };
        let swap_in = if row.swap_available != 0 { non_negative_f64(row.swap_in_bps) } else { None };
        let swap_out = if row.swap_available != 0 { non_negative_f64(row.swap_out_bps) } else { None };
        let disk_total = if row.disk_available != 0 { Some(row.disk_total_bytes as i64) } else { None };
        let disk_avail = if row.disk_available != 0 { Some(row.disk_available_bytes as i64) } else { None };
        let disk_used = if row.disk_available != 0 { Some(row.disk_used_bytes as i64) } else { None };
        let disk_read = if row.disk_available != 0 { non_negative_f64(row.disk_read_bps) } else { None };
        let disk_write = if row.disk_available != 0 { non_negative_f64(row.disk_write_bps) } else { None };
        let net_rx = if row.network_available != 0 { non_negative_f64(row.net_physical_rx_bps) } else { None };
        let net_tx = if row.network_available != 0 { non_negative_f64(row.net_physical_tx_bps) } else { None };
        let vnet_rx = if row.network_available != 0 { non_negative_f64(row.net_virtual_rx_bps) } else { None };
        let vnet_tx = if row.network_available != 0 { non_negative_f64(row.net_virtual_tx_bps) } else { None };
        let thermal = if row.thermal_state >= 0 { Some(row.thermal_state as i64) } else { None };
        let code = unsafe {
            sqlite3_bind_double(stmt, 1, row.ts_utc);
            sqlite3_bind_double(stmt, 2, row.ts_mono);
            sqlite3_bind_int64(stmt, 3, self.session_id);
            bind_opt_f64(stmt, 4, cpu);
            bind_opt_i64(stmt, 5, pressure);
            bind_opt_i64(stmt, 6, compressed);
            bind_opt_i64(stmt, 7, swap_used);
            bind_opt_i64(stmt, 8, swap_total);
            bind_opt_f64(stmt, 9, swap_in);
            bind_opt_f64(stmt, 10, swap_out);
            bind_opt_i64(stmt, 11, disk_total);
            bind_opt_i64(stmt, 12, disk_avail);
            bind_opt_i64(stmt, 13, disk_used);
            bind_opt_f64(stmt, 14, disk_read);
            bind_opt_f64(stmt, 15, disk_write);
            bind_opt_f64(stmt, 16, net_rx);
            bind_opt_f64(stmt, 17, net_tx);
            bind_opt_f64(stmt, 18, vnet_rx);
            bind_opt_f64(stmt, 19, vnet_tx);
            bind_opt_i64(stmt, 20, thermal);
            sqlite3_bind_int64(stmt, 21, if row.gap != 0 { 1 } else { 0 });
            let step = sqlite3_step(stmt);
            sqlite3_finalize(stmt);
            step
        };
        if code != SQLITE_DONE { self.set_error(code); return Err(code); }
        Ok(())
    }

    fn insert_request(&mut self, row: &LMRequestHistoryRow) -> Result<(), c_int> {
        let stmt = self.prepare(
            "INSERT OR REPLACE INTO requests(
               request_id, runtime_instance_id, model_id, started_at_utc, finished_at_utc,
               received_at_utc, status, finish_reason, prompt_tokens, reused_tokens,
               actual_prefill_tokens, generated_tokens, decode_rate, duration_ms,
               time_to_first_token_ms, queue_ms, prefill_ms, decode_ms,
               prefill_tokens_per_second, tokens_per_second, context_used,
               memory_used_bytes, memory_peak_bytes, cache_bytes, cache_backend,
               alignment_uncertainty_ms)
             VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)",
        )?;
        let request_id = c_array_string(&row.request_id);
        let runtime_id = c_array_string(&row.runtime_instance_id);
        let model_id = c_array_string(&row.model_id);
        let status = c_array_string(&row.status);
        let finish_reason = c_array_string(&row.finish_reason);
        let cache_backend = c_array_string(&row.cache_backend);
        let code = unsafe {
            bind_text(stmt, 1, &request_id);
            bind_text(stmt, 2, &runtime_id);
            bind_text(stmt, 3, &model_id);
            bind_opt_f64(stmt, 4, positive(row.started_at_utc));
            bind_opt_f64(stmt, 5, positive(row.finished_at_utc));
            bind_opt_f64(stmt, 6, positive(row.received_at_utc));
            bind_text(stmt, 7, &status);
            bind_text(stmt, 8, &finish_reason);
            bind_opt_i64(stmt, 9, non_negative(row.prompt_tokens));
            bind_opt_i64(stmt, 10, non_negative(row.reused_tokens));
            bind_opt_i64(stmt, 11, non_negative(row.actual_prefill_tokens));
            bind_opt_i64(stmt, 12, non_negative(row.generated_tokens));
            bind_opt_f64(stmt, 13, non_negative_f64(row.decode_rate));
            bind_opt_f64(stmt, 14, non_negative_f64(row.duration_ms));
            bind_opt_f64(stmt, 15, non_negative_f64(row.time_to_first_token_ms));
            bind_opt_f64(stmt, 16, non_negative_f64(row.queue_ms));
            bind_opt_f64(stmt, 17, non_negative_f64(row.prefill_ms));
            bind_opt_f64(stmt, 18, non_negative_f64(row.decode_ms));
            bind_opt_f64(stmt, 19, non_negative_f64(row.prefill_tokens_per_second));
            bind_opt_f64(stmt, 20, non_negative_f64(row.tokens_per_second));
            bind_opt_i64(stmt, 21, non_negative(row.context_used));
            bind_opt_i64(stmt, 22, non_negative(row.memory_used_bytes));
            bind_opt_i64(stmt, 23, non_negative(row.memory_peak_bytes));
            bind_opt_i64(stmt, 24, non_negative(row.cache_bytes));
            bind_text(stmt, 25, &cache_backend);
            bind_opt_f64(stmt, 26, non_negative_f64(row.alignment_uncertainty_ms));
            let step = sqlite3_step(stmt);
            sqlite3_finalize(stmt);
            step
        };
        if code != SQLITE_DONE { self.set_error(code); return Err(code); }
        Ok(())
    }

    fn insert_process_samples(&mut self, rows: &[LMProcessHistoryRow]) -> Result<(), c_int> {
        if rows.is_empty() { return Ok(()); }
        self.exec("BEGIN IMMEDIATE")?;
        let result = (|| -> Result<(), c_int> {
            let stmt = self.prepare(
                "INSERT INTO process_samples(
                   ts_utc, pid, start_time_us, name, group_name, attribution,
                   cpu_percent, footprint_bytes, disk_read_bps, disk_write_bps, pinned)
                 VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)",
            )?;
            for row in rows {
                let name = c_array_string(&row.name);
                let group = c_array_string(&row.group_name);
                let attribution = c_array_string(&row.attribution);
                let code = unsafe {
                    sqlite3_reset(stmt);
                    sqlite3_clear_bindings(stmt);
                    sqlite3_bind_double(stmt, 1, row.ts_utc);
                    sqlite3_bind_int64(stmt, 2, row.pid as i64);
                    sqlite3_bind_int64(stmt, 3, row.start_time_us as i64);
                    bind_text(stmt, 4, &name);
                    bind_text(stmt, 5, &group);
                    bind_text(stmt, 6, &attribution);
                    bind_opt_f64(stmt, 7, if row.cpu_available != 0 { non_negative_f64(row.cpu_percent) } else { None });
                    bind_opt_i64(stmt, 8, if row.memory_available != 0 { Some(row.footprint_bytes as i64) } else { None });
                    bind_opt_f64(stmt, 9, if row.disk_io_available != 0 { non_negative_f64(row.disk_read_bps) } else { None });
                    bind_opt_f64(stmt, 10, if row.disk_io_available != 0 { non_negative_f64(row.disk_write_bps) } else { None });
                    sqlite3_bind_int64(stmt, 11, if row.pinned != 0 { 1 } else { 0 });
                    sqlite3_step(stmt)
                };
                if code != SQLITE_DONE {
                    unsafe { sqlite3_finalize(stmt) };
                    self.set_error(code);
                    return Err(code);
                }
            }
            unsafe { sqlite3_finalize(stmt) };
            Ok(())
        })();
        if result.is_err() { let _ = self.exec("ROLLBACK"); return result; }
        self.exec("COMMIT")
    }

    fn insert_marker(&mut self, row: &LMMarkerRow) -> Result<(), c_int> {
        let stmt = self.prepare(
            "INSERT INTO markers(ts_utc, kind, label, request_id, severity) VALUES (?, ?, ?, ?, ?)",
        )?;
        let kind = c_array_string(&row.kind);
        let label = c_array_string(&row.label);
        let request_id = c_array_string(&row.request_id);
        let code = unsafe {
            sqlite3_bind_double(stmt, 1, row.ts_utc);
            bind_text(stmt, 2, &kind);
            bind_text(stmt, 3, &label);
            bind_text(stmt, 4, &request_id);
            sqlite3_bind_int64(stmt, 5, row.severity as i64);
            let step = sqlite3_step(stmt);
            sqlite3_finalize(stmt);
            step
        };
        if code != SQLITE_DONE { self.set_error(code); return Err(code); }
        Ok(())
    }

    fn insert_rollups(&mut self, rows: &[LMRollupRow]) -> Result<(), c_int> {
        if rows.is_empty() { return Ok(()); }
        self.exec("BEGIN IMMEDIATE")?;
        let result = (|| -> Result<(), c_int> {
            let stmt = self.prepare(
                "INSERT OR REPLACE INTO host_rollups(
                   bucket_start_utc, bucket_seconds, metric, valid_count, covered_seconds,
                   min, mean, max, gap)
                 VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?)",
            )?;
            for row in rows {
                let metric = c_array_string(&row.metric);
                let code = unsafe {
                    sqlite3_reset(stmt);
                    sqlite3_clear_bindings(stmt);
                    sqlite3_bind_int64(stmt, 1, row.bucket_start_utc);
                    sqlite3_bind_int64(stmt, 2, row.bucket_seconds as i64);
                    bind_text(stmt, 3, &metric);
                    sqlite3_bind_int64(stmt, 4, row.valid_count);
                    sqlite3_bind_double(stmt, 5, row.covered_seconds);
                    sqlite3_bind_double(stmt, 6, row.min);
                    sqlite3_bind_double(stmt, 7, row.mean);
                    sqlite3_bind_double(stmt, 8, row.max);
                    sqlite3_bind_int64(stmt, 9, if row.gap != 0 { 1 } else { 0 });
                    sqlite3_step(stmt)
                };
                if code != SQLITE_DONE {
                    unsafe { sqlite3_finalize(stmt) };
                    self.set_error(code);
                    return Err(code);
                }
            }
            unsafe { sqlite3_finalize(stmt) };
            Ok(())
        })();
        if result.is_err() { let _ = self.exec("ROLLBACK"); return result; }
        self.exec("COMMIT")
    }
}

impl HistoryStore {
    fn record_gap(&mut self, ts_utc: f64, ts_mono: f64, reason: &str) -> Result<(), c_int> {
        let row = LMHostHistoryRow {
            abi_version: 1,
            struct_size: std::mem::size_of::<LMHostHistoryRow>() as u32,
            ts_utc, ts_mono, session_id: self.session_id,
            cpu_percent: -1.0, memory_pressure: 0, compressed_bytes: 0,
            swap_used_bytes: 0, swap_total_bytes: 0, swap_in_bps: -1.0, swap_out_bps: -1.0,
            disk_total_bytes: 0, disk_available_bytes: 0, disk_used_bytes: 0,
            disk_read_bps: -1.0, disk_write_bps: -1.0,
            net_physical_rx_bps: -1.0, net_physical_tx_bps: -1.0,
            net_virtual_rx_bps: -1.0, net_virtual_tx_bps: -1.0,
            thermal_state: -1, gap: 1, cpu_available: 0, memory_available: 0,
            swap_available: 0, disk_available: 0, network_available: 0, reserved: [0; 2],
        };
        self.insert_host_sample(&row)?;
        let marker = LMMarkerRow {
            abi_version: 1,
            struct_size: std::mem::size_of::<LMMarkerRow>() as u32,
            ts_utc, kind: fixed_bytes("gap"), label: fixed_bytes(reason),
            request_id: [0; 64], severity: 2,
        };
        self.insert_marker(&marker)
    }

    fn rollup(&mut self, now_utc: f64) -> Result<(), c_int> {
        let cutoff = now_utc - self.config.raw_retention_hours.max(1.0) * 3600.0;
        let mut buckets: BTreeMap<i64, BTreeMap<&'static str, Agg>> = BTreeMap::new();
        let mut bucket_gap: BTreeMap<i64, bool> = BTreeMap::new();
        {
            let stmt = self.prepare(
                "SELECT ts_utc, cpu_percent, memory_pressure, compressed_bytes, swap_used_bytes,
                        swap_in_bps, swap_out_bps, disk_available_bytes, disk_used_bytes,
                        disk_read_bps, disk_write_bps, net_physical_rx_bps, net_physical_tx_bps,
                        net_virtual_rx_bps, net_virtual_tx_bps, thermal_state, gap
                 FROM host_samples WHERE ts_utc >= ? ORDER BY ts_utc",
            )?;
            unsafe { sqlite3_bind_double(stmt, 1, cutoff) };
            loop {
                let code = unsafe { sqlite3_step(stmt) };
                if code == SQLITE_DONE { break; }
                if code != SQLITE_ROW {
                    unsafe { sqlite3_finalize(stmt) };
                    self.set_error(code);
                    return Err(code);
                }
                let ts = unsafe { sqlite3_column_double(stmt, 0) };
                let bucket = ((ts / 60.0).floor() as i64) * 60;
                if unsafe { sqlite3_column_int64(stmt, 16) } != 0 {
                    bucket_gap.insert(bucket, true);
                }
                let metrics: [(&'static str, Option<f64>); 15] = unsafe { [
                    ("cpu_percent", column_opt_f64(stmt, 1)),
                    ("memory_pressure", column_opt_f64(stmt, 2)),
                    ("compressed_bytes", column_opt_f64(stmt, 3)),
                    ("swap_used_bytes", column_opt_f64(stmt, 4)),
                    ("swap_in_bps", column_opt_f64(stmt, 5)),
                    ("swap_out_bps", column_opt_f64(stmt, 6)),
                    ("disk_available_bytes", column_opt_f64(stmt, 7)),
                    ("disk_used_bytes", column_opt_f64(stmt, 8)),
                    ("disk_read_bps", column_opt_f64(stmt, 9)),
                    ("disk_write_bps", column_opt_f64(stmt, 10)),
                    ("net_physical_rx_bps", column_opt_f64(stmt, 11)),
                    ("net_physical_tx_bps", column_opt_f64(stmt, 12)),
                    ("net_virtual_rx_bps", column_opt_f64(stmt, 13)),
                    ("net_virtual_tx_bps", column_opt_f64(stmt, 14)),
                    ("thermal_state", column_opt_f64(stmt, 15)),
                ] };
                let entry = buckets.entry(bucket).or_default();
                for (name, value) in metrics {
                    if let Some(value) = value {
                        entry.entry(name).or_insert_with(Agg::new).add(value);
                    }
                }
            }
            unsafe { sqlite3_finalize(stmt) };
        }
        let mut rows = Vec::new();
        for (bucket, metrics) in &buckets {
            let gap = bucket_gap.get(bucket).copied().unwrap_or(false);
            for (metric, agg) in metrics {
                rows.push(LMRollupRow {
                    abi_version: 1,
                    struct_size: std::mem::size_of::<LMRollupRow>() as u32,
                    bucket_start_utc: *bucket, bucket_seconds: 60,
                    metric: fixed_bytes(metric), valid_count: agg.count,
                    covered_seconds: agg.count as f64, min: agg.min,
                    mean: agg.sum / agg.count as f64, max: agg.max,
                    gap: if gap { 1 } else { 0 }, reserved: [0; 7],
                });
            }
        }
        self.insert_rollups(&rows)?;

        let mut five_minute: BTreeMap<(i64, String), Agg> = BTreeMap::new();
        let mut five_gap: BTreeMap<i64, bool> = BTreeMap::new();
        {
            let stmt = self.prepare(
                "SELECT bucket_start_utc, metric, valid_count, covered_seconds, min, mean, max, gap
                 FROM host_rollups WHERE bucket_seconds = 60 AND bucket_start_utc >= ?
                 ORDER BY bucket_start_utc, metric",
            )?;
            unsafe { sqlite3_bind_double(stmt, 1, cutoff) };
            loop {
                let code = unsafe { sqlite3_step(stmt) };
                if code == SQLITE_DONE { break; }
                if code != SQLITE_ROW {
                    unsafe { sqlite3_finalize(stmt) };
                    self.set_error(code);
                    return Err(code);
                }
                let bucket = unsafe { sqlite3_column_int64(stmt, 0) };
                let metric = unsafe { column_string(stmt, 1) };
                let valid_count = unsafe { sqlite3_column_int64(stmt, 2) };
                let covered = unsafe { sqlite3_column_double(stmt, 3) };
                let min = unsafe { sqlite3_column_double(stmt, 4) };
                let mean = unsafe { sqlite3_column_double(stmt, 5) };
                let max = unsafe { sqlite3_column_double(stmt, 6) };
                let gap = unsafe { sqlite3_column_int64(stmt, 7) } != 0;
                let target = (bucket / 300) * 300;
                if gap { five_gap.insert(target, true); }
                let agg = five_minute.entry((target, metric)).or_insert_with(Agg::new);
                agg.merge(valid_count, covered, min, mean, max);
            }
            unsafe { sqlite3_finalize(stmt) };
        }
        let mut five_rows = Vec::new();
        for ((bucket, metric), agg) in &five_minute {
            let gap = five_gap.get(bucket).copied().unwrap_or(false);
            five_rows.push(LMRollupRow {
                abi_version: 1,
                struct_size: std::mem::size_of::<LMRollupRow>() as u32,
                bucket_start_utc: *bucket, bucket_seconds: 300,
                metric: fixed_bytes(metric), valid_count: agg.count,
                covered_seconds: agg.covered, min: agg.min,
                mean: if agg.count > 0 { agg.sum / agg.count as f64 } else { 0.0 },
                max: agg.max, gap: if gap { 1 } else { 0 }, reserved: [0; 7],
            });
        }
        self.insert_rollups(&five_rows)
    }

    fn prune(&mut self, now_utc: f64) -> Result<(), c_int> {
        self.rollup(now_utc)?;
        let raw_cutoff = now_utc - self.config.raw_retention_hours.max(1.0) * 3600.0;
        let one_min_cutoff = now_utc - self.config.rollup_1m_retention_days.max(1.0) * 86400.0;
        let five_min_cutoff = now_utc - self.config.rollup_5m_retention_days.max(1.0) * 86400.0;
        let request_cutoff = now_utc - self.config.request_retention_days.max(1.0) * 86400.0;
        self.exec(&format!(
            "DELETE FROM host_samples WHERE ts_utc < {raw_cutoff};
             DELETE FROM process_samples WHERE ts_utc < {raw_cutoff};
             DELETE FROM requests WHERE COALESCE(finished_at_utc, received_at_utc, started_at_utc) < {request_cutoff};
             DELETE FROM markers WHERE ts_utc < {five_min_cutoff};
             DELETE FROM host_rollups WHERE bucket_seconds = 60 AND bucket_start_utc < {one_min_cutoff};
             DELETE FROM host_rollups WHERE bucket_seconds = 300 AND bucket_start_utc < {five_min_cutoff};"
        ))?;
        let max_bytes = self.config.max_database_bytes.max(1024 * 1024);
        for _ in 0..256 {
            let (db_bytes, wal_bytes) = self.file_sizes();
            if db_bytes + wal_bytes <= max_bytes { break; }
            let deleted = self.delete_oldest_batch()?;
            if deleted == 0 { break; }
        }
        let _ = self.exec("PRAGMA wal_checkpoint(TRUNCATE)");
        Ok(())
    }

    fn delete_oldest_batch(&mut self) -> Result<usize, c_int> {
        let mut deleted = 0usize;
        for sql in [
            "DELETE FROM host_samples WHERE id IN (SELECT id FROM host_samples ORDER BY ts_utc LIMIT 500)",
            "DELETE FROM process_samples WHERE id IN (SELECT id FROM process_samples ORDER BY ts_utc LIMIT 500)",
            "DELETE FROM requests WHERE request_id IN (SELECT request_id FROM requests ORDER BY COALESCE(finished_at_utc, received_at_utc, started_at_utc) LIMIT 200)",
            "DELETE FROM markers WHERE id IN (SELECT id FROM markers ORDER BY ts_utc LIMIT 200)",
            "DELETE FROM host_rollups WHERE rowid IN (SELECT rowid FROM host_rollups ORDER BY bucket_start_utc LIMIT 500)",
        ] {
            self.exec(sql)?;
            deleted += unsafe { sqlite3_changes(self.db) }.max(0) as usize;
        }
        Ok(deleted)
    }

    fn file_sizes(&self) -> (u64, u64) {
        let db_bytes = fs::metadata(&self.path).map(|m| m.len()).unwrap_or(0);
        let wal_bytes = fs::metadata(format!("{}-wal", self.path)).map(|m| m.len()).unwrap_or(0);
        (db_bytes, wal_bytes)
    }

    fn stats(&self) -> LMHistoryStats {
        let (db_bytes, wal_bytes) = self.file_sizes();
        let count = |table: &str| -> u64 {
            let sql = format!("SELECT COUNT(*) FROM {table}");
            let Ok(c_sql) = CString::new(sql) else { return 0 };
            let mut stmt: *mut sqlite3_stmt = ptr::null_mut();
            let code = unsafe { sqlite3_prepare_v2(self.db, c_sql.as_ptr(), -1, &mut stmt, ptr::null_mut()) };
            if code != SQLITE_OK { return 0; }
            let value = if unsafe { sqlite3_step(stmt) } == SQLITE_ROW {
                unsafe { sqlite3_column_int64(stmt, 0) as u64 }
            } else { 0 };
            unsafe { sqlite3_finalize(stmt) };
            value
        };
        LMHistoryStats {
            abi_version: 1,
            struct_size: std::mem::size_of::<LMHistoryStats>() as u32,
            database_bytes: db_bytes, wal_bytes,
            host_samples: count("host_samples"), requests: count("requests"),
            process_samples: count("process_samples"), markers: count("markers"),
            rollups: count("host_rollups"), current_session_id: self.session_id,
            last_error_code: 0, last_error: fixed_bytes(&self.last_error),
        }
    }

    fn delete_all(&mut self) -> Result<(), c_int> {
        self.exec(
            "DELETE FROM host_samples; DELETE FROM host_rollups; DELETE FROM requests;
             DELETE FROM process_samples; DELETE FROM markers; DELETE FROM sessions;
             DELETE FROM sqlite_sequence;",
        )?;
        self.start_session()
    }
}

#[derive(Clone, Copy)]
struct Agg { count: i64, covered: f64, min: f64, max: f64, sum: f64 }

impl Agg {
    fn new() -> Self {
        Self { count: 0, covered: 0.0, min: f64::INFINITY, max: f64::NEG_INFINITY, sum: 0.0 }
    }
    fn add(&mut self, value: f64) {
        self.count += 1; self.covered += 1.0;
        self.min = self.min.min(value); self.max = self.max.max(value); self.sum += value;
    }
    fn merge(&mut self, count: i64, covered: f64, min: f64, mean: f64, max: f64) {
        if count <= 0 { return; }
        self.count += count; self.covered += covered;
        self.min = self.min.min(min); self.max = self.max.max(max);
        self.sum += mean * count as f64;
    }
}

fn unix_now() -> f64 {
    SystemTime::now().duration_since(UNIX_EPOCH).map(|d| d.as_secs_f64()).unwrap_or(0.0)
}
fn positive(value: f64) -> Option<f64> {
    if value.is_finite() && value > 0.0 { Some(value) } else { None }
}
fn non_negative_f64(value: f64) -> Option<f64> {
    if value.is_finite() && value >= 0.0 { Some(value) } else { None }
}
fn non_negative(value: i64) -> Option<i64> { if value >= 0 { Some(value) } else { None } }

fn fixed_bytes<const N: usize>(value: &str) -> [c_char; N] {
    let mut out = [0 as c_char; N];
    let bytes = value.as_bytes();
    let count = bytes.len().min(N.saturating_sub(1));
    for (index, byte) in bytes[..count].iter().enumerate() { out[index] = *byte as c_char; }
    out
}

fn c_array_string<const N: usize>(value: &[c_char; N]) -> String {
    let bytes: Vec<u8> = value.iter().take_while(|c| **c != 0).map(|c| *c as u8).collect();
    String::from_utf8_lossy(&bytes).into_owned()
}

unsafe fn bind_text(stmt: *mut sqlite3_stmt, index: c_int, value: &str) {
    let cleaned = value.replace('\0', "");
    let c_value = CString::new(cleaned).unwrap_or_else(|_| CString::new("").unwrap());
    sqlite3_bind_text(stmt, index, c_value.as_ptr(), -1, SQLITE_TRANSIENT);
}

unsafe fn bind_opt_f64(stmt: *mut sqlite3_stmt, index: c_int, value: Option<f64>) {
    match value {
        Some(value) if value.is_finite() => { sqlite3_bind_double(stmt, index, value); }
        _ => { sqlite3_bind_null(stmt, index); }
    }
}

unsafe fn bind_opt_i64(stmt: *mut sqlite3_stmt, index: c_int, value: Option<i64>) {
    match value {
        Some(value) => { sqlite3_bind_int64(stmt, index, value); }
        None => { sqlite3_bind_null(stmt, index); }
    }
}

unsafe fn column_opt_f64(stmt: *mut sqlite3_stmt, col: c_int) -> Option<f64> {
    if sqlite3_column_type(stmt, col) == SQLITE_NULL { None }
    else { Some(sqlite3_column_double(stmt, col)) }
}

unsafe fn column_opt_i64(stmt: *mut sqlite3_stmt, col: c_int) -> Option<i64> {
    if sqlite3_column_type(stmt, col) == SQLITE_NULL { None }
    else { Some(sqlite3_column_int64(stmt, col)) }
}

unsafe fn column_string(stmt: *mut sqlite3_stmt, col: c_int) -> String {
    if sqlite3_column_type(stmt, col) == SQLITE_NULL { return String::new(); }
    let ptr = sqlite3_column_text(stmt, col);
    if ptr.is_null() { return String::new(); }
    let len = sqlite3_column_bytes(stmt, col).max(0) as usize;
    let bytes = std::slice::from_raw_parts(ptr, len);
    String::from_utf8_lossy(bytes).into_owned()
}

fn open_store(path: &str, config: LMHistoryConfig) -> Result<HistoryStore, c_int> {
    let c_path = CString::new(path).map_err(|_| SQLITE_CORRUPT)?;
    let mut db: *mut sqlite3 = ptr::null_mut();
    let flags = SQLITE_OPEN_READWRITE | SQLITE_OPEN_CREATE | SQLITE_OPEN_FULLMUTEX;
    let code = unsafe { sqlite3_open_v2(c_path.as_ptr(), &mut db, flags, ptr::null()) };
    if code != SQLITE_OK {
        if !db.is_null() { unsafe { sqlite3_close(db) }; }
        return Err(code);
    }
    unsafe { sqlite3_busy_timeout(db, 1000) };
    let mut store = HistoryStore {
        db, path: path.to_string(), config, session_id: 0, last_error: String::new(),
    };
    let setup = (|| -> Result<(), c_int> {
        store.exec("PRAGMA journal_mode=WAL;")?;
        store.exec("PRAGMA synchronous=NORMAL;")?;
        store.exec("PRAGMA foreign_keys=ON;")?;
        store.create_schema()?;
        store.start_session()
    })();
    if let Err(code) = setup {
        unsafe { sqlite3_close(store.db) };
        return Err(code);
    }
    Ok(store)
}

fn open_with_recovery(path: &str, config: LMHistoryConfig) -> Result<HistoryStore, c_int> {
    match open_store(path, config) {
        Ok(store) => Ok(store),
        Err(code) if code == SQLITE_CORRUPT || code == SQLITE_NOTADB => {
            let stamp = SystemTime::now().duration_since(UNIX_EPOCH)
                .map(|d| d.as_secs()).unwrap_or(0);
            let backup = format!("{path}.corrupt-{stamp}");
            let _ = fs::rename(path, &backup);
            let _ = fs::remove_file(format!("{path}-wal"));
            let _ = fs::remove_file(format!("{path}-shm"));
            open_store(path, config)
        }
        Err(code) => Err(code),
    }
}

fn map_error(code: c_int) -> i32 {
    if code == SQLITE_FULL { LM_HISTORY_FULL }
    else if code == SQLITE_CORRUPT || code == SQLITE_NOTADB { LM_HISTORY_CORRUPT }
    else { LM_HISTORY_UNAVAILABLE }
}

fn default_config() -> LMHistoryConfig {
    LMHistoryConfig {
        abi_version: 1,
        struct_size: std::mem::size_of::<LMHistoryConfig>() as u32,
        raw_retention_hours: 24.0,
        rollup_1m_retention_days: 7.0,
        rollup_5m_retention_days: 30.0,
        request_retention_days: 7.0,
        max_database_bytes: 100 * 1024 * 1024,
        store_process_names: 1,
        reserved: [0; 7],
    }
}

unsafe fn store_from_handle<'a>(handle: *mut c_void) -> Option<&'a Mutex<HistoryStore>> {
    if handle.is_null() { None } else { Some(&*(handle as *const Mutex<HistoryStore>)) }
}

#[no_mangle]
pub extern "C" fn lm_history_open(
    path: *const c_char,
    config: *const LMHistoryConfig,
    out_handle: *mut *mut c_void,
) -> i32 {
    if path.is_null() || out_handle.is_null() { return LM_HISTORY_UNAVAILABLE; }
    let path_str = unsafe { CStr::from_ptr(path) }.to_string_lossy().into_owned();
    let config_value = if config.is_null() { default_config() } else { unsafe { *config } };
    match open_with_recovery(&path_str, config_value) {
        Ok(store) => {
            let boxed = Box::new(Mutex::new(store));
            unsafe { *out_handle = Box::into_raw(boxed) as *mut c_void; }
            LM_HISTORY_OK
        }
        Err(code) => map_error(code),
    }
}

#[no_mangle]
pub extern "C" fn lm_history_close(handle: *mut c_void) {
    let Some(store) = (unsafe { store_from_handle(handle) }) else { return; };
    if let Ok(mut store) = store.lock() {
        if !store.db.is_null() {
            unsafe { sqlite3_close(store.db) };
            store.db = ptr::null_mut();
        }
    }
    unsafe { drop(Box::from_raw(handle as *mut Mutex<HistoryStore>)); }
}

#[no_mangle]
pub extern "C" fn lm_history_insert_host_sample(
    handle: *mut c_void,
    row: *const LMHostHistoryRow,
) -> i32 {
    if row.is_null() { return LM_HISTORY_UNAVAILABLE; }
    let Some(store) = (unsafe { store_from_handle(handle) }) else { return LM_HISTORY_UNAVAILABLE; };
    let Ok(mut store) = store.lock() else { return LM_HISTORY_UNAVAILABLE; };
    match store.insert_host_sample(unsafe { &*row }) {
        Ok(()) => LM_HISTORY_OK,
        Err(code) => map_error(code),
    }
}

#[no_mangle]
pub extern "C" fn lm_history_insert_request(
    handle: *mut c_void,
    row: *const LMRequestHistoryRow,
) -> i32 {
    if row.is_null() { return LM_HISTORY_UNAVAILABLE; }
    let Some(store) = (unsafe { store_from_handle(handle) }) else { return LM_HISTORY_UNAVAILABLE; };
    let Ok(mut store) = store.lock() else { return LM_HISTORY_UNAVAILABLE; };
    match store.insert_request(unsafe { &*row }) {
        Ok(()) => LM_HISTORY_OK,
        Err(code) => map_error(code),
    }
}

#[no_mangle]
pub extern "C" fn lm_history_insert_process_samples(
    handle: *mut c_void,
    rows: *const LMProcessHistoryRow,
    count: u32,
) -> i32 {
    if rows.is_null() || count == 0 { return LM_HISTORY_OK; }
    let Some(store) = (unsafe { store_from_handle(handle) }) else { return LM_HISTORY_UNAVAILABLE; };
    let Ok(mut store) = store.lock() else { return LM_HISTORY_UNAVAILABLE; };
    let slice = unsafe { std::slice::from_raw_parts(rows, count as usize) };
    match store.insert_process_samples(slice) {
        Ok(()) => LM_HISTORY_OK,
        Err(code) => map_error(code),
    }
}

#[no_mangle]
pub extern "C" fn lm_history_insert_marker(
    handle: *mut c_void,
    row: *const LMMarkerRow,
) -> i32 {
    if row.is_null() { return LM_HISTORY_UNAVAILABLE; }
    let Some(store) = (unsafe { store_from_handle(handle) }) else { return LM_HISTORY_UNAVAILABLE; };
    let Ok(mut store) = store.lock() else { return LM_HISTORY_UNAVAILABLE; };
    match store.insert_marker(unsafe { &*row }) {
        Ok(()) => LM_HISTORY_OK,
        Err(code) => map_error(code),
    }
}

#[no_mangle]
pub extern "C" fn lm_history_insert_rollups(
    handle: *mut c_void,
    rows: *const LMRollupRow,
    count: u32,
) -> i32 {
    if rows.is_null() || count == 0 { return LM_HISTORY_OK; }
    let Some(store) = (unsafe { store_from_handle(handle) }) else { return LM_HISTORY_UNAVAILABLE; };
    let Ok(mut store) = store.lock() else { return LM_HISTORY_UNAVAILABLE; };
    let slice = unsafe { std::slice::from_raw_parts(rows, count as usize) };
    match store.insert_rollups(slice) {
        Ok(()) => LM_HISTORY_OK,
        Err(code) => map_error(code),
    }
}

#[no_mangle]
pub extern "C" fn lm_history_record_gap(
    handle: *mut c_void,
    ts_utc: f64,
    ts_mono: f64,
    reason: *const c_char,
) -> i32 {
    let Some(store) = (unsafe { store_from_handle(handle) }) else { return LM_HISTORY_UNAVAILABLE; };
    let Ok(mut store) = store.lock() else { return LM_HISTORY_UNAVAILABLE; };
    let reason = if reason.is_null() { "gap".to_string() }
        else { unsafe { CStr::from_ptr(reason) }.to_string_lossy().into_owned() };
    match store.record_gap(ts_utc, ts_mono, &reason) {
        Ok(()) => LM_HISTORY_OK,
        Err(code) => map_error(code),
    }
}

#[no_mangle]
pub extern "C" fn lm_history_update_config(
    handle: *mut c_void,
    config: *const LMHistoryConfig,
) -> i32 {
    if config.is_null() { return LM_HISTORY_UNAVAILABLE; }
    let Some(store) = (unsafe { store_from_handle(handle) }) else { return LM_HISTORY_UNAVAILABLE; };
    let Ok(mut store) = store.lock() else { return LM_HISTORY_UNAVAILABLE; };
    store.config = unsafe { *config };
    LM_HISTORY_OK
}

#[no_mangle]
pub extern "C" fn lm_history_rollup(handle: *mut c_void, now_utc: f64) -> i32 {
    let Some(store) = (unsafe { store_from_handle(handle) }) else { return LM_HISTORY_UNAVAILABLE; };
    let Ok(mut store) = store.lock() else { return LM_HISTORY_UNAVAILABLE; };
    match store.rollup(now_utc) {
        Ok(()) => LM_HISTORY_OK,
        Err(code) => map_error(code),
    }
}

#[no_mangle]
pub extern "C" fn lm_history_prune(handle: *mut c_void, now_utc: f64) -> i32 {
    let Some(store) = (unsafe { store_from_handle(handle) }) else { return LM_HISTORY_UNAVAILABLE; };
    let Ok(mut store) = store.lock() else { return LM_HISTORY_UNAVAILABLE; };
    match store.prune(now_utc) {
        Ok(()) => LM_HISTORY_OK,
        Err(code) => map_error(code),
    }
}

#[no_mangle]
pub extern "C" fn lm_history_delete_all(handle: *mut c_void) -> i32 {
    let Some(store) = (unsafe { store_from_handle(handle) }) else { return LM_HISTORY_UNAVAILABLE; };
    let Ok(mut store) = store.lock() else { return LM_HISTORY_UNAVAILABLE; };
    match store.delete_all() {
        Ok(()) => LM_HISTORY_OK,
        Err(code) => map_error(code),
    }
}

#[no_mangle]
pub extern "C" fn lm_history_stats(handle: *mut c_void, out_stats: *mut LMHistoryStats) -> i32 {
    if out_stats.is_null() { return LM_HISTORY_UNAVAILABLE; }
    let Some(store) = (unsafe { store_from_handle(handle) }) else { return LM_HISTORY_UNAVAILABLE; };
    let Ok(store) = store.lock() else { return LM_HISTORY_UNAVAILABLE; };
    unsafe { *out_stats = store.stats(); }
    LM_HISTORY_OK
}

#[derive(Clone)]
struct HostPoint {
    ts: f64,
    cpu: Option<f64>,
    cpu_max: Option<f64>,
    pressure: Option<i64>,
    compressed: Option<i64>,
    swap_used: Option<i64>,
    swap_in: Option<f64>,
    swap_out: Option<f64>,
    disk_avail: Option<i64>,
    disk_used: Option<i64>,
    disk_read: Option<f64>,
    disk_write: Option<f64>,
    net_rx: Option<f64>,
    net_tx: Option<f64>,
    vnet_rx: Option<f64>,
    vnet_tx: Option<f64>,
    thermal: Option<i64>,
    gap: bool,
}

impl HostPoint {
    fn empty(ts: f64) -> Self {
        Self {
            ts, cpu: None, cpu_max: None, pressure: None, compressed: None,
            swap_used: None, swap_in: None, swap_out: None, disk_avail: None,
            disk_used: None, disk_read: None, disk_write: None, net_rx: None,
            net_tx: None, vnet_rx: None, vnet_tx: None, thermal: None, gap: false,
        }
    }
}

#[derive(Clone)]
struct RequestRow {
    request_id: String,
    runtime_instance_id: String,
    model_id: String,
    started_at_utc: Option<f64>,
    finished_at_utc: Option<f64>,
    received_at_utc: Option<f64>,
    status: String,
    finish_reason: String,
    prompt_tokens: Option<i64>,
    reused_tokens: Option<i64>,
    actual_prefill_tokens: Option<i64>,
    generated_tokens: Option<i64>,
    decode_rate: Option<f64>,
    duration_ms: Option<f64>,
    time_to_first_token_ms: Option<f64>,
    queue_ms: Option<f64>,
    prefill_ms: Option<f64>,
    decode_ms: Option<f64>,
    prefill_tokens_per_second: Option<f64>,
    tokens_per_second: Option<f64>,
    context_used: Option<i64>,
    memory_used_bytes: Option<i64>,
    memory_peak_bytes: Option<i64>,
    cache_bytes: Option<i64>,
    cache_backend: String,
    alignment_uncertainty_ms: Option<f64>,
}

#[derive(Clone)]
struct MarkerRow {
    ts: f64,
    kind: String,
    label: String,
    request_id: String,
    severity: i64,
}

#[derive(Clone)]
struct ProcessAgg {
    pid: u32,
    start_time_us: u64,
    name: String,
    group: String,
    attribution: String,
    max_cpu: Option<f64>,
    max_footprint: Option<i64>,
    disk_read_bps: f64,
    disk_write_bps: f64,
    samples: i64,
}

fn query_host_points(store: &mut HistoryStore, start: f64, end: f64,
                     max_points: u32) -> Result<Vec<HostPoint>, c_int> {
    let range = (end - start).max(0.0);
    let mut points: Vec<HostPoint> = Vec::new();
    if range <= 7200.0 {
        let stmt = store.prepare(
            "SELECT ts_utc, cpu_percent, memory_pressure, compressed_bytes, swap_used_bytes,
                    swap_in_bps, swap_out_bps, disk_available_bytes, disk_used_bytes,
                    disk_read_bps, disk_write_bps, net_physical_rx_bps, net_physical_tx_bps,
                    net_virtual_rx_bps, net_virtual_tx_bps, thermal_state, gap
             FROM host_samples WHERE ts_utc >= ? AND ts_utc <= ? ORDER BY ts_utc",
        )?;
        unsafe {
            sqlite3_bind_double(stmt, 1, start);
            sqlite3_bind_double(stmt, 2, end);
        }
        loop {
            let code = unsafe { sqlite3_step(stmt) };
            if code == SQLITE_DONE { break; }
            if code != SQLITE_ROW {
                unsafe { sqlite3_finalize(stmt) };
                store.set_error(code);
                return Err(code);
            }
            let cpu = unsafe { column_opt_f64(stmt, 1) };
            points.push(HostPoint {
                ts: unsafe { sqlite3_column_double(stmt, 0) },
                cpu, cpu_max: cpu,
                pressure: unsafe { column_opt_i64(stmt, 2) },
                compressed: unsafe { column_opt_i64(stmt, 3) },
                swap_used: unsafe { column_opt_i64(stmt, 4) },
                swap_in: unsafe { column_opt_f64(stmt, 5) },
                swap_out: unsafe { column_opt_f64(stmt, 6) },
                disk_avail: unsafe { column_opt_i64(stmt, 7) },
                disk_used: unsafe { column_opt_i64(stmt, 8) },
                disk_read: unsafe { column_opt_f64(stmt, 9) },
                disk_write: unsafe { column_opt_f64(stmt, 10) },
                net_rx: unsafe { column_opt_f64(stmt, 11) },
                net_tx: unsafe { column_opt_f64(stmt, 12) },
                vnet_rx: unsafe { column_opt_f64(stmt, 13) },
                vnet_tx: unsafe { column_opt_f64(stmt, 14) },
                thermal: unsafe { column_opt_i64(stmt, 15) },
                gap: unsafe { sqlite3_column_int64(stmt, 16) } != 0,
            });
        }
        unsafe { sqlite3_finalize(stmt) };
    } else {
        let bucket_seconds: i64 = if range <= 2.0 * 86400.0 { 60 } else { 300 };
        let stmt = store.prepare(
            "SELECT bucket_start_utc, metric, mean, max, gap FROM host_rollups
             WHERE bucket_seconds = ? AND bucket_start_utc >= ? AND bucket_start_utc <= ?
             ORDER BY bucket_start_utc, metric",
        )?;
        unsafe {
            sqlite3_bind_int64(stmt, 1, bucket_seconds);
            sqlite3_bind_double(stmt, 2, start);
            sqlite3_bind_double(stmt, 3, end);
        }
        let mut map: BTreeMap<i64, HostPoint> = BTreeMap::new();
        loop {
            let code = unsafe { sqlite3_step(stmt) };
            if code == SQLITE_DONE { break; }
            if code != SQLITE_ROW {
                unsafe { sqlite3_finalize(stmt) };
                store.set_error(code);
                return Err(code);
            }
            let bucket = unsafe { sqlite3_column_int64(stmt, 0) };
            let metric = unsafe { column_string(stmt, 1) };
            let mean = unsafe { sqlite3_column_double(stmt, 2) };
            let max = unsafe { sqlite3_column_double(stmt, 3) };
            let gap = unsafe { sqlite3_column_int64(stmt, 4) } != 0;
            let point = map.entry(bucket).or_insert_with(|| HostPoint::empty(bucket as f64));
            point.gap |= gap;
            match metric.as_str() {
                "cpu_percent" => { point.cpu = Some(mean); point.cpu_max = Some(max); }
                "memory_pressure" => point.pressure = Some(mean.round() as i64),
                "compressed_bytes" => point.compressed = Some(mean.round() as i64),
                "swap_used_bytes" => point.swap_used = Some(mean.round() as i64),
                "swap_in_bps" => point.swap_in = Some(mean),
                "swap_out_bps" => point.swap_out = Some(mean),
                "disk_available_bytes" => point.disk_avail = Some(mean.round() as i64),
                "disk_used_bytes" => point.disk_used = Some(mean.round() as i64),
                "disk_read_bps" => point.disk_read = Some(mean),
                "disk_write_bps" => point.disk_write = Some(mean),
                "net_physical_rx_bps" => point.net_rx = Some(mean),
                "net_physical_tx_bps" => point.net_tx = Some(mean),
                "net_virtual_rx_bps" => point.vnet_rx = Some(mean),
                "net_virtual_tx_bps" => point.vnet_tx = Some(mean),
                "thermal_state" => point.thermal = Some(mean.round() as i64),
                _ => {}
            }
        }
        unsafe { sqlite3_finalize(stmt) };
        points = map.into_values().collect();
    }
    let limit = max_points.max(1) as usize;
    if points.len() > limit {
        let step = (points.len() + limit - 1) / limit;
        points = points.into_iter().step_by(step).collect();
    }
    Ok(points)
}

fn query_requests(store: &mut HistoryStore, start: f64, end: f64) -> Result<Vec<RequestRow>, c_int> {
    let stmt = store.prepare(
        "SELECT request_id, runtime_instance_id, model_id, started_at_utc, finished_at_utc,
                received_at_utc, status, finish_reason, prompt_tokens, reused_tokens,
                actual_prefill_tokens, generated_tokens, decode_rate, duration_ms,
                time_to_first_token_ms, queue_ms, prefill_ms, decode_ms,
                prefill_tokens_per_second, tokens_per_second, context_used,
                memory_used_bytes, memory_peak_bytes, cache_bytes, cache_backend,
                alignment_uncertainty_ms
         FROM requests
         WHERE COALESCE(finished_at_utc, received_at_utc, started_at_utc) >= ?
           AND COALESCE(finished_at_utc, received_at_utc, started_at_utc) <= ?
         ORDER BY COALESCE(finished_at_utc, received_at_utc, started_at_utc)",
    )?;
    unsafe {
        sqlite3_bind_double(stmt, 1, start);
        sqlite3_bind_double(stmt, 2, end);
    }
    let mut rows = Vec::new();
    loop {
        let code = unsafe { sqlite3_step(stmt) };
        if code == SQLITE_DONE { break; }
        if code != SQLITE_ROW {
            unsafe { sqlite3_finalize(stmt) };
            store.set_error(code);
            return Err(code);
        }
        rows.push(RequestRow {
            request_id: unsafe { column_string(stmt, 0) },
            runtime_instance_id: unsafe { column_string(stmt, 1) },
            model_id: unsafe { column_string(stmt, 2) },
            started_at_utc: unsafe { column_opt_f64(stmt, 3) },
            finished_at_utc: unsafe { column_opt_f64(stmt, 4) },
            received_at_utc: unsafe { column_opt_f64(stmt, 5) },
            status: unsafe { column_string(stmt, 6) },
            finish_reason: unsafe { column_string(stmt, 7) },
            prompt_tokens: unsafe { column_opt_i64(stmt, 8) },
            reused_tokens: unsafe { column_opt_i64(stmt, 9) },
            actual_prefill_tokens: unsafe { column_opt_i64(stmt, 10) },
            generated_tokens: unsafe { column_opt_i64(stmt, 11) },
            decode_rate: unsafe { column_opt_f64(stmt, 12) },
            duration_ms: unsafe { column_opt_f64(stmt, 13) },
            time_to_first_token_ms: unsafe { column_opt_f64(stmt, 14) },
            queue_ms: unsafe { column_opt_f64(stmt, 15) },
            prefill_ms: unsafe { column_opt_f64(stmt, 16) },
            decode_ms: unsafe { column_opt_f64(stmt, 17) },
            prefill_tokens_per_second: unsafe { column_opt_f64(stmt, 18) },
            tokens_per_second: unsafe { column_opt_f64(stmt, 19) },
            context_used: unsafe { column_opt_i64(stmt, 20) },
            memory_used_bytes: unsafe { column_opt_i64(stmt, 21) },
            memory_peak_bytes: unsafe { column_opt_i64(stmt, 22) },
            cache_bytes: unsafe { column_opt_i64(stmt, 23) },
            cache_backend: unsafe { column_string(stmt, 24) },
            alignment_uncertainty_ms: unsafe { column_opt_f64(stmt, 25) },
        });
    }
    unsafe { sqlite3_finalize(stmt) };
    Ok(rows)
}

fn query_markers(store: &mut HistoryStore, start: f64, end: f64) -> Result<Vec<MarkerRow>, c_int> {
    let stmt = store.prepare(
        "SELECT ts_utc, kind, label, request_id, severity FROM markers
         WHERE ts_utc >= ? AND ts_utc <= ? ORDER BY ts_utc",
    )?;
    unsafe {
        sqlite3_bind_double(stmt, 1, start);
        sqlite3_bind_double(stmt, 2, end);
    }
    let mut rows = Vec::new();
    loop {
        let code = unsafe { sqlite3_step(stmt) };
        if code == SQLITE_DONE { break; }
        if code != SQLITE_ROW {
            unsafe { sqlite3_finalize(stmt) };
            store.set_error(code);
            return Err(code);
        }
        rows.push(MarkerRow {
            ts: unsafe { sqlite3_column_double(stmt, 0) },
            kind: unsafe { column_string(stmt, 1) },
            label: unsafe { column_string(stmt, 2) },
            request_id: unsafe { column_string(stmt, 3) },
            severity: unsafe { sqlite3_column_int64(stmt, 4) },
        });
    }
    unsafe { sqlite3_finalize(stmt) };
    Ok(rows)
}

fn query_process_aggregates(store: &mut HistoryStore, start: f64, end: f64,
                            limit: u32) -> Result<Vec<ProcessAgg>, c_int> {
    let stmt = store.prepare(
        "SELECT pid, start_time_us, name, group_name, attribution, cpu_percent,
                footprint_bytes, disk_read_bps, disk_write_bps
         FROM process_samples WHERE ts_utc >= ? AND ts_utc <= ?",
    )?;
    unsafe {
        sqlite3_bind_double(stmt, 1, start);
        sqlite3_bind_double(stmt, 2, end);
    }
    let mut map: BTreeMap<(u32, u64), ProcessAgg> = BTreeMap::new();
    loop {
        let code = unsafe { sqlite3_step(stmt) };
        if code == SQLITE_DONE { break; }
        if code != SQLITE_ROW {
            unsafe { sqlite3_finalize(stmt) };
            store.set_error(code);
            return Err(code);
        }
        let pid = unsafe { sqlite3_column_int64(stmt, 0) } as u32;
        let start_time_us = unsafe { sqlite3_column_int64(stmt, 1) } as u64;
        let name = unsafe { column_string(stmt, 2) };
        let group = unsafe { column_string(stmt, 3) };
        let attribution = unsafe { column_string(stmt, 4) };
        let cpu = unsafe { column_opt_f64(stmt, 5) };
        let footprint = unsafe { column_opt_i64(stmt, 6) };
        let read = unsafe { column_opt_f64(stmt, 7) }.unwrap_or(0.0);
        let write = unsafe { column_opt_f64(stmt, 8) }.unwrap_or(0.0);
        let entry = map.entry((pid, start_time_us)).or_insert_with(|| ProcessAgg {
            pid, start_time_us, name, group, attribution,
            max_cpu: None, max_footprint: None, disk_read_bps: 0.0,
            disk_write_bps: 0.0, samples: 0,
        });
        entry.samples += 1;
        if let Some(cpu) = cpu {
            entry.max_cpu = Some(entry.max_cpu.map_or(cpu, |v| v.max(cpu)));
        }
        if let Some(footprint) = footprint {
            entry.max_footprint = Some(entry.max_footprint.map_or(footprint, |v| v.max(footprint)));
        }
        entry.disk_read_bps += read;
        entry.disk_write_bps += write;
    }
    unsafe { sqlite3_finalize(stmt) };
    let mut rows: Vec<ProcessAgg> = map.into_values().collect();
    rows.sort_by(|a, b| {
        b.max_cpu.unwrap_or(-1.0).partial_cmp(&a.max_cpu.unwrap_or(-1.0))
            .unwrap_or(std::cmp::Ordering::Equal)
            .then_with(|| b.max_footprint.unwrap_or(0).cmp(&a.max_footprint.unwrap_or(0)))
    });
    rows.truncate(limit.max(1) as usize);
    Ok(rows)
}

enum Json {
    Null,
    Bool(bool),
    Int(i64),
    Num(f64),
    Str(String),
    Arr(Vec<Json>),
    Obj(Vec<(String, Json)>),
}

fn json_escape(value: &str) -> String {
    let mut out = String::with_capacity(value.len() + 2);
    out.push('"');
    for ch in value.chars() {
        match ch {
            '"' => out.push_str("\\\""),
            '\\' => out.push_str("\\\\"),
            '\n' => out.push_str("\\n"),
            '\r' => out.push_str("\\r"),
            '\t' => out.push_str("\\t"),
            c if (c as u32) < 0x20 => out.push_str(&format!("\\u{:04x}", c as u32)),
            c => out.push(c),
        }
    }
    out.push('"');
    out
}

fn write_json(value: &Json, out: &mut String) {
    match value {
        Json::Null => out.push_str("null"),
        Json::Bool(v) => out.push_str(if *v { "true" } else { "false" }),
        Json::Int(v) => out.push_str(&v.to_string()),
        Json::Num(v) => {
            if v.is_finite() { out.push_str(&format!("{v}")); } else { out.push_str("null"); }
        }
        Json::Str(v) => out.push_str(&json_escape(v)),
        Json::Arr(items) => {
            out.push('[');
            for (index, item) in items.iter().enumerate() {
                if index > 0 { out.push(','); }
                write_json(item, out);
            }
            out.push(']');
        }
        Json::Obj(fields) => {
            out.push('{');
            for (index, (key, item)) in fields.iter().enumerate() {
                if index > 0 { out.push(','); }
                out.push_str(&json_escape(key));
                out.push(':');
                write_json(item, out);
            }
            out.push('}');
        }
    }
}

fn opt_num(value: Option<f64>) -> Json {
    value.filter(|v| v.is_finite()).map(Json::Num).unwrap_or(Json::Null)
}
fn opt_int(value: Option<i64>) -> Json { value.map(Json::Int).unwrap_or(Json::Null) }
fn opt_str(value: &str) -> Json {
    if value.is_empty() { Json::Null } else { Json::Str(value.to_string()) }
}

fn redact_model_id(model_id: &str) -> String {
    let mut hash: u64 = 0xcbf29ce484222325;
    for byte in model_id.as_bytes() {
        hash ^= *byte as u64;
        hash = hash.wrapping_mul(0x100000001b3);
    }
    format!("model-{hash:016x}")
}

fn host_json(points: &[HostPoint]) -> Json {
    Json::Arr(points.iter().map(|p| Json::Obj(vec![
        ("ts_utc".into(), Json::Num(p.ts)),
        ("cpu_percent".into(), opt_num(p.cpu)),
        ("cpu_max".into(), opt_num(p.cpu_max)),
        ("memory_pressure".into(), opt_int(p.pressure)),
        ("compressed_bytes".into(), opt_int(p.compressed)),
        ("swap_used_bytes".into(), opt_int(p.swap_used)),
        ("swap_in_bps".into(), opt_num(p.swap_in)),
        ("swap_out_bps".into(), opt_num(p.swap_out)),
        ("disk_available_bytes".into(), opt_int(p.disk_avail)),
        ("disk_used_bytes".into(), opt_int(p.disk_used)),
        ("disk_read_bps".into(), opt_num(p.disk_read)),
        ("disk_write_bps".into(), opt_num(p.disk_write)),
        ("net_physical_rx_bps".into(), opt_num(p.net_rx)),
        ("net_physical_tx_bps".into(), opt_num(p.net_tx)),
        ("net_virtual_rx_bps".into(), opt_num(p.vnet_rx)),
        ("net_virtual_tx_bps".into(), opt_num(p.vnet_tx)),
        ("thermal_state".into(), opt_int(p.thermal)),
        ("gap".into(), Json::Bool(p.gap)),
    ]).into()).collect())
}

fn requests_json(requests: &[RequestRow], include_model_ids: bool) -> Json {
    Json::Arr(requests.iter().map(|r| {
        let model = if include_model_ids { r.model_id.clone() } else { redact_model_id(&r.model_id) };
        Json::Obj(vec![
            ("request_id".into(), Json::Str(r.request_id.clone())),
            ("runtime_instance_id".into(), opt_str(&r.runtime_instance_id)),
            ("model_id".into(), Json::Str(model)),
            ("started_at_utc".into(), opt_num(r.started_at_utc)),
            ("finished_at_utc".into(), opt_num(r.finished_at_utc)),
            ("received_at_utc".into(), opt_num(r.received_at_utc)),
            ("status".into(), opt_str(&r.status)),
            ("finish_reason".into(), opt_str(&r.finish_reason)),
            ("prompt_tokens".into(), opt_int(r.prompt_tokens)),
            ("reused_tokens".into(), opt_int(r.reused_tokens)),
            ("actual_prefill_tokens".into(), opt_int(r.actual_prefill_tokens)),
            ("generated_tokens".into(), opt_int(r.generated_tokens)),
            ("decode_rate".into(), opt_num(r.decode_rate)),
            ("duration_ms".into(), opt_num(r.duration_ms)),
            ("time_to_first_token_ms".into(), opt_num(r.time_to_first_token_ms)),
            ("queue_ms".into(), opt_num(r.queue_ms)),
            ("prefill_ms".into(), opt_num(r.prefill_ms)),
            ("decode_ms".into(), opt_num(r.decode_ms)),
            ("prefill_tokens_per_second".into(), opt_num(r.prefill_tokens_per_second)),
            ("tokens_per_second".into(), opt_num(r.tokens_per_second)),
            ("context_used".into(), opt_int(r.context_used)),
            ("memory_used_bytes".into(), opt_int(r.memory_used_bytes)),
            ("memory_peak_bytes".into(), opt_int(r.memory_peak_bytes)),
            ("cache_bytes".into(), opt_int(r.cache_bytes)),
            ("cache_backend".into(), opt_str(&r.cache_backend)),
            ("alignment_uncertainty_ms".into(), opt_num(r.alignment_uncertainty_ms)),
        ])
    }).collect())
}

fn markers_json(markers: &[MarkerRow]) -> Json {
    Json::Arr(markers.iter().map(|m| Json::Obj(vec![
        ("ts_utc".into(), Json::Num(m.ts)),
        ("kind".into(), Json::Str(m.kind.clone())),
        ("label".into(), opt_str(&m.label)),
        ("request_id".into(), opt_str(&m.request_id)),
        ("severity".into(), Json::Int(m.severity)),
    ])).collect())
}

fn processes_json(processes: &[ProcessAgg], include_names: bool) -> Json {
    Json::Arr(processes.iter().map(|p| {
        let name = if include_names { p.name.clone() } else { format!("process-{}", p.pid) };
        Json::Obj(vec![
            ("pid".into(), Json::Int(p.pid as i64)),
            ("start_time_us".into(), Json::Int(p.start_time_us as i64)),
            ("name".into(), Json::Str(name)),
            ("group".into(), opt_str(&p.group)),
            ("attribution".into(), opt_str(&p.attribution)),
            ("max_cpu_percent".into(), opt_num(p.max_cpu)),
            ("max_footprint_bytes".into(), opt_int(p.max_footprint)),
            ("disk_read_bps".into(), Json::Num(p.disk_read_bps)),
            ("disk_write_bps".into(), Json::Num(p.disk_write_bps)),
            ("samples".into(), Json::Int(p.samples)),
        ])
    }).collect())
}

struct ModelAgg {
    request_count: i64,
    completed_count: i64,
    cancelled_count: i64,
    failed_count: i64,
    prompt_tokens: i64,
    reused_tokens: i64,
    generated_tokens: i64,
    actual_prefill_tokens: i64,
    prefill_ms: f64,
    decode_ms: f64,
    prompt_samples: i64,
    generated_samples: i64,
    prefill_samples: i64,
    decode_samples: i64,
}

fn model_rollups(requests: &[RequestRow], include_model_ids: bool) -> Json {
    let mut map: BTreeMap<String, ModelAgg> = BTreeMap::new();
    for request in requests {
        let key = if include_model_ids { request.model_id.clone() } else { redact_model_id(&request.model_id) };
        let agg = map.entry(key).or_insert_with(|| ModelAgg {
            request_count: 0, completed_count: 0, cancelled_count: 0, failed_count: 0,
            prompt_tokens: 0, reused_tokens: 0, generated_tokens: 0,
            actual_prefill_tokens: 0, prefill_ms: 0.0, decode_ms: 0.0,
            prompt_samples: 0, generated_samples: 0, prefill_samples: 0, decode_samples: 0,
        });
        agg.request_count += 1;
        match request.status.to_lowercase().as_str() {
            "done" => agg.completed_count += 1,
            "cancelled" => agg.cancelled_count += 1,
            "failed" | "timed out" => agg.failed_count += 1,
            _ => {}
        }
        if let Some(v) = request.prompt_tokens { agg.prompt_tokens += v; agg.prompt_samples += 1; }
        if let Some(v) = request.reused_tokens { agg.reused_tokens += v; }
        if let Some(v) = request.generated_tokens { agg.generated_tokens += v; agg.generated_samples += 1; }
        if let Some(v) = request.actual_prefill_tokens { agg.actual_prefill_tokens += v; }
        if let Some(v) = request.prefill_ms { agg.prefill_ms += v; agg.prefill_samples += 1; }
        if let Some(v) = request.decode_ms { agg.decode_ms += v; agg.decode_samples += 1; }
    }
    Json::Arr(map.into_iter().map(|(model, agg)| {
        let prefill_rate = if agg.prefill_ms > 0.0 && agg.prefill_samples > 0 {
            Some(agg.actual_prefill_tokens as f64 * 1000.0 / agg.prefill_ms)
        } else { None };
        let decode_rate = if agg.decode_ms > 0.0 && agg.decode_samples > 0 {
            Some(agg.generated_tokens as f64 * 1000.0 / agg.decode_ms)
        } else { None };
        Json::Obj(vec![
            ("model_id".into(), Json::Str(model)),
            ("request_count".into(), Json::Int(agg.request_count)),
            ("completed_count".into(), Json::Int(agg.completed_count)),
            ("cancelled_count".into(), Json::Int(agg.cancelled_count)),
            ("failed_count".into(), Json::Int(agg.failed_count)),
            ("prompt_tokens".into(), Json::Int(agg.prompt_tokens)),
            ("reused_tokens".into(), Json::Int(agg.reused_tokens)),
            ("generated_tokens".into(), Json::Int(agg.generated_tokens)),
            ("actual_prefill_tokens".into(), Json::Int(agg.actual_prefill_tokens)),
            ("prefill_tokens_per_second".into(), opt_num(prefill_rate)),
            ("decode_tokens_per_second".into(), opt_num(decode_rate)),
            ("prompt_samples".into(), Json::Int(agg.prompt_samples)),
            ("generated_samples".into(), Json::Int(agg.generated_samples)),
            ("prefill_samples".into(), Json::Int(agg.prefill_samples)),
            ("decode_samples".into(), Json::Int(agg.decode_samples)),
        ])
    }).collect())
}

struct Diagnosis {
    id: String,
    title: String,
    summary: String,
    window_start: f64,
    window_end: f64,
    source: String,
    contributing_rows: Vec<String>,
    experiment: String,
    relationship: String,
    coverage: String,
}

fn diagnoses(points: &[HostPoint], requests: &[RequestRow], include_model_ids: bool) -> Vec<Diagnosis> {
    let mut out = Vec::new();
    let mut rates: Vec<f64> = requests.iter().filter_map(|r| r.decode_rate).collect();
    rates.sort_by(|a, b| a.partial_cmp(b).unwrap_or(std::cmp::Ordering::Equal));
    if rates.len() >= 2 && points.len() >= 5 {
        let median = rates[rates.len() / 2];
        let mut emitted = 0;
        for request in requests {
            if emitted >= 3 { break; }
            let Some(rate) = request.decode_rate else { continue };
            if rate >= median * 0.8 { continue; }
            let start = request.started_at_utc.unwrap_or(0.0);
            let end = request.finished_at_utc.unwrap_or(start);
            let pressure_points: Vec<&HostPoint> = points.iter().filter(|p| {
                p.ts >= start && p.ts <= end && (p.pressure.unwrap_or(0) >= 2 || p.swap_in.unwrap_or(0.0) > 0.0)
            }).collect();
            if pressure_points.is_empty() { continue; }
            let max_pressure = pressure_points.iter().filter_map(|p| p.pressure).max().unwrap_or(0);
            let max_swap = pressure_points.iter().filter_map(|p| p.swap_in).fold(0.0, f64::max);
            let model = if include_model_ids { request.model_id.clone() } else { redact_model_id(&request.model_id) };
            let mut rows = vec![format!("request:{}", request.request_id)];
            for point in pressure_points.iter().take(3) {
                rows.push(format!("host:{:.0}", point.ts));
            }
            out.push(Diagnosis {
                id: format!("decode-pressure-{}", request.request_id),
                title: "Decode throughput fell during memory pressure".into(),
                summary: format!(
                    "Decode rate for {} was {:.1} tok/s while memory pressure reached {} and swap-in activity reached {:.0} B/s.",
                    model, rate, max_pressure, max_swap
                ),
                window_start: start, window_end: end,
                source: "MLX-One + host".into(),
                contributing_rows: rows,
                experiment: "Compare the same model and workload at lower context or concurrency.".into(),
                relationship: "temporal".into(),
                coverage: format!("{} requests, {} host samples", rates.len(), points.len()),
            });
            emitted += 1;
        }
    }
    if requests.len() >= 2 {
        let mut emitted = 0;
        for request in requests {
            if emitted >= 3 { break; }
            let Some(queue_ms) = request.queue_ms else { continue };
            if queue_ms <= 100.0 { continue; }
            let start = request.started_at_utc.unwrap_or(0.0);
            let end = request.finished_at_utc.unwrap_or(start);
            let model = if include_model_ids { request.model_id.clone() } else { redact_model_id(&request.model_id) };
            out.push(Diagnosis {
                id: format!("queue-wait-{}", request.request_id),
                title: "Queue wait elevated".into(),
                summary: format!("Queue wait reached {:.0} ms for {}.", queue_ms, model),
                window_start: start, window_end: end,
                source: "MLX-One".into(),
                contributing_rows: vec![format!("request:{}", request.request_id)],
                experiment: "Reduce concurrency or increase parallel slots.".into(),
                relationship: "temporal".into(),
                coverage: format!("{} requests", requests.len()),
            });
            emitted += 1;
        }
    }
    if points.len() >= 5 {
        if let Some(point) = points.iter().find(|p| p.pressure.unwrap_or(0) >= 4) {
            out.push(Diagnosis {
                id: "memory-pressure-critical".into(),
                title: "Memory pressure reached critical".into(),
                summary: format!("macOS reported critical memory pressure at {:.0}.", point.ts),
                window_start: point.ts - 30.0, window_end: point.ts + 30.0,
                source: "host".into(),
                contributing_rows: vec![format!("host:{:.0}", point.ts)],
                experiment: "Reduce model context or concurrency and compare swap activity.".into(),
                relationship: "temporal".into(),
                coverage: format!("{} host samples", points.len()),
            });
        }
    }
    out
}

fn diagnoses_json(items: &[Diagnosis]) -> Json {
    Json::Arr(items.iter().map(|d| Json::Obj(vec![
        ("id".into(), Json::Str(d.id.clone())),
        ("title".into(), Json::Str(d.title.clone())),
        ("summary".into(), Json::Str(d.summary.clone())),
        ("window_start_utc".into(), Json::Num(d.window_start)),
        ("window_end_utc".into(), Json::Num(d.window_end)),
        ("source".into(), Json::Str(d.source.clone())),
        ("contributing_rows".into(), Json::Arr(d.contributing_rows.iter().map(|r| Json::Str(r.clone())).collect())),
        ("experiment".into(), Json::Str(d.experiment.clone())),
        ("relationship".into(), Json::Str(d.relationship.clone())),
        ("coverage".into(), Json::Str(d.coverage.clone())),
    ])).collect())
}

fn timeline_json(store: &mut HistoryStore, start: f64, end: f64, max_points: u32) -> Result<String, c_int> {
    let points = query_host_points(store, start, end, max_points)?;
    let requests = query_requests(store, start, end)?;
    let markers = query_markers(store, start, end)?;
    let processes = query_process_aggregates(store, start, end, 20)?;
    let diagnoses = diagnoses(&points, &requests, true);
    let value = Json::Obj(vec![
        ("start_utc".into(), Json::Num(start)),
        ("end_utc".into(), Json::Num(end)),
        ("generated_at_utc".into(), Json::Num(unix_now())),
        ("host".into(), host_json(&points)),
        ("requests".into(), requests_json(&requests, true)),
        ("markers".into(), markers_json(&markers)),
        ("model_rollups".into(), model_rollups(&requests, true)),
        ("diagnoses".into(), diagnoses_json(&diagnoses)),
        ("processes".into(), processes_json(&processes, true)),
    ]);
    let mut out = String::new();
    write_json(&value, &mut out);
    Ok(out)
}

fn export_json(store: &mut HistoryStore, start: f64, end: f64,
               include_process_names: bool, include_model_ids: bool) -> Result<String, c_int> {
    let points = query_host_points(store, start, end, 4000)?;
    let requests = query_requests(store, start, end)?;
    let markers = query_markers(store, start, end)?;
    let processes = query_process_aggregates(store, start, end, 100)?;
    let diagnoses = diagnoses(&points, &requests, include_model_ids);
    let value = Json::Obj(vec![
        ("exported_at_utc".into(), Json::Num(unix_now())),
        ("range".into(), Json::Obj(vec![
            ("start_utc".into(), Json::Num(start)),
            ("end_utc".into(), Json::Num(end)),
        ])),
        ("redaction".into(), Json::Obj(vec![
            ("include_process_names".into(), Json::Bool(include_process_names)),
            ("include_model_ids".into(), Json::Bool(include_model_ids)),
            ("prompts_included".into(), Json::Bool(false)),
            ("completions_included".into(), Json::Bool(false)),
            ("environment_included".into(), Json::Bool(false)),
            ("command_arguments_included".into(), Json::Bool(false)),
            ("credentials_included".into(), Json::Bool(false)),
        ])),
        ("host".into(), host_json(&points)),
        ("requests".into(), requests_json(&requests, include_model_ids)),
        ("markers".into(), markers_json(&markers)),
        ("processes".into(), processes_json(&processes, include_process_names)),
        ("model_rollups".into(), model_rollups(&requests, include_model_ids)),
        ("diagnoses".into(), diagnoses_json(&diagnoses)),
    ]);
    let mut out = String::new();
    write_json(&value, &mut out);
    Ok(out)
}

fn processes_json_only(store: &mut HistoryStore, start: f64, end: f64,
                       limit: u32) -> Result<String, c_int> {
    let processes = query_process_aggregates(store, start, end, limit)?;
    let value = Json::Obj(vec![("processes".into(), processes_json(&processes, true))]);
    let mut out = String::new();
    write_json(&value, &mut out);
    Ok(out)
}

unsafe fn write_json_buffer(json: &str, out: *mut c_char, cap: usize, out_len: *mut usize) -> i32 {
    if out_len.is_null() { return LM_HISTORY_UNAVAILABLE; }
    let bytes = json.as_bytes();
    *out_len = bytes.len();
    if out.is_null() || cap < bytes.len() + 1 { return LM_HISTORY_BUFFER_TOO_SMALL; }
    std::ptr::copy_nonoverlapping(bytes.as_ptr(), out as *mut u8, bytes.len());
    *out.add(bytes.len()) = 0;
    LM_HISTORY_OK
}

#[no_mangle]
pub extern "C" fn lm_history_query_timeline(
    handle: *mut c_void, start_utc: f64, end_utc: f64, max_points: u32,
    out_json: *mut c_char, out_cap: usize, out_len: *mut usize,
) -> i32 {
    let Some(store) = (unsafe { store_from_handle(handle) }) else { return LM_HISTORY_UNAVAILABLE; };
    let Ok(mut store) = store.lock() else { return LM_HISTORY_UNAVAILABLE; };
    match timeline_json(&mut store, start_utc, end_utc, max_points) {
        Ok(json) => unsafe { write_json_buffer(&json, out_json, out_cap, out_len) },
        Err(code) => map_error(code),
    }
}

#[no_mangle]
pub extern "C" fn lm_history_export(
    handle: *mut c_void, start_utc: f64, end_utc: f64,
    include_process_names: u8, include_model_ids: u8,
    out_json: *mut c_char, out_cap: usize, out_len: *mut usize,
) -> i32 {
    let Some(store) = (unsafe { store_from_handle(handle) }) else { return LM_HISTORY_UNAVAILABLE; };
    let Ok(mut store) = store.lock() else { return LM_HISTORY_UNAVAILABLE; };
    match export_json(&mut store, start_utc, end_utc,
                      include_process_names != 0, include_model_ids != 0) {
        Ok(json) => unsafe { write_json_buffer(&json, out_json, out_cap, out_len) },
        Err(code) => map_error(code),
    }
}

#[no_mangle]
pub extern "C" fn lm_history_query_processes(
    handle: *mut c_void, start_utc: f64, end_utc: f64, limit: u32,
    out_json: *mut c_char, out_cap: usize, out_len: *mut usize,
) -> i32 {
    let Some(store) = (unsafe { store_from_handle(handle) }) else { return LM_HISTORY_UNAVAILABLE; };
    let Ok(mut store) = store.lock() else { return LM_HISTORY_UNAVAILABLE; };
    match processes_json_only(&mut store, start_utc, end_utc, limit) {
        Ok(json) => unsafe { write_json_buffer(&json, out_json, out_cap, out_len) },
        Err(code) => map_error(code),
    }
}





#[cfg(test)]
mod tests {
    use super::*;

    fn temp_path(name: &str) -> String {
        let stamp = SystemTime::now().duration_since(UNIX_EPOCH)
            .map(|d| d.as_nanos()).unwrap_or(0);
        std::env::temp_dir()
            .join(format!("localmonitor-history-{name}-{stamp}.sqlite3"))
            .to_string_lossy().into_owned()
    }

    fn host(ts: f64, cpu: f64, gap: bool) -> LMHostHistoryRow {
        LMHostHistoryRow {
            abi_version: 1,
            struct_size: std::mem::size_of::<LMHostHistoryRow>() as u32,
            ts_utc: ts, ts_mono: ts, session_id: 0,
            cpu_percent: cpu, memory_pressure: 1, compressed_bytes: 100,
            swap_used_bytes: 10, swap_total_bytes: 100, swap_in_bps: 0.0,
            swap_out_bps: 0.0, disk_total_bytes: 1000, disk_available_bytes: 500,
            disk_used_bytes: 500, disk_read_bps: 0.0, disk_write_bps: 0.0,
            net_physical_rx_bps: 0.0, net_physical_tx_bps: 0.0,
            net_virtual_rx_bps: 0.0, net_virtual_tx_bps: 0.0,
            thermal_state: 0, gap: if gap { 1 } else { 0 },
            cpu_available: 1, memory_available: 1, swap_available: 1,
            disk_available: 1, network_available: 1, reserved: [0; 2],
        }
    }

    fn scalar(store: &mut HistoryStore, sql: &str) -> i64 {
        let stmt = store.prepare(sql).unwrap();
        let value = if unsafe { sqlite3_step(stmt) } == SQLITE_ROW {
            unsafe { sqlite3_column_int64(stmt, 0) }
        } else { 0 };
        unsafe { sqlite3_finalize(stmt) };
        value
    }

    #[test]
    fn rollup_bucket_boundaries_and_peaks() {
        let path = temp_path("rollup");
        let mut store = open_store(&path, default_config()).unwrap();
        for (ts, cpu, gap) in [
            (59.0, 10.0, false), (60.0, 20.0, false), (119.0, 30.0, false),
            (120.0, 40.0, false), (299.0, 50.0, true), (300.0, 60.0, false),
        ] {
            store.insert_host_sample(&host(ts, cpu, gap)).unwrap();
        }
        store.rollup(360.0).unwrap();
        assert_eq!(scalar(&mut store, "SELECT COUNT(*) FROM host_rollups WHERE bucket_seconds = 60 AND metric = 'cpu_percent'"), 5);
        assert_eq!(scalar(&mut store, "SELECT COUNT(*) FROM host_rollups WHERE bucket_seconds = 300 AND metric = 'cpu_percent'"), 2);
        let stmt = store.prepare(
            "SELECT min, mean, max, gap FROM host_rollups WHERE bucket_seconds = 60 AND metric = 'cpu_percent' AND bucket_start_utc = 60",
        ).unwrap();
        assert_eq!(unsafe { sqlite3_step(stmt) }, SQLITE_ROW);
        assert_eq!(unsafe { sqlite3_column_double(stmt, 0) }, 20.0);
        assert_eq!(unsafe { sqlite3_column_double(stmt, 1) }, 25.0);
        assert_eq!(unsafe { sqlite3_column_double(stmt, 2) }, 30.0);
        assert_eq!(unsafe { sqlite3_column_int64(stmt, 3) }, 0);
        unsafe { sqlite3_finalize(stmt) };
        let gap_stmt = store.prepare(
            "SELECT gap FROM host_rollups WHERE bucket_seconds = 60 AND metric = 'cpu_percent' AND bucket_start_utc = 240",
        ).unwrap();
        assert_eq!(unsafe { sqlite3_step(gap_stmt) }, SQLITE_ROW);
        assert_eq!(unsafe { sqlite3_column_int64(gap_stmt, 0) }, 1);
        unsafe { sqlite3_finalize(gap_stmt) };
        unsafe { sqlite3_close(store.db) };
        let _ = fs::remove_file(&path);
    }

    #[test]
    fn low_disk_full_returns_explicit_error() {
        let path = temp_path("full");
        let mut store = open_store(&path, default_config()).unwrap();
        store.exec("PRAGMA page_size = 1024; VACUUM; PRAGMA max_page_count = 12;").unwrap();
        let mut saw_full = false;
        for index in 0..5000 {
            match store.insert_host_sample(&host(index as f64, 10.0, false)) {
                Ok(()) => {}
                Err(code) => {
                    saw_full = map_error(code) == LM_HISTORY_FULL;
                    break;
                }
            }
        }
        assert!(saw_full, "expected SQLITE_FULL to map to LM_HISTORY_FULL");
        unsafe { sqlite3_close(store.db) };
        let _ = fs::remove_file(&path);
    }
}
