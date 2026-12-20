mod history;

/// Returns a percentage for two successive aggregate CPU counter readings.
/// A negative result means the interval has no valid counter delta.
#[no_mangle]
pub extern "C" fn lm_cpu_percent(
    previous_busy: u64,
    previous_idle: u64,
    current_busy: u64,
    current_idle: u64,
) -> f64 {
    let Some(busy) = current_busy.checked_sub(previous_busy) else {
        return -1.0;
    };
    let Some(idle) = current_idle.checked_sub(previous_idle) else {
        return -1.0;
    };
    let total = busy as f64 + idle as f64;
    if total == 0.0 {
        return -1.0;
    }
    100.0 * busy as f64 / total
}

/// Returns a per-second rate for two successive monotonic counters.
/// A negative result means the interval is invalid, regressed, or crossed a gap.
#[no_mangle]
pub extern "C" fn lm_counter_rate(
    previous: u64,
    current: u64,
    elapsed_seconds: f64,
    max_gap_seconds: f64,
) -> f64 {
    if !elapsed_seconds.is_finite()
        || elapsed_seconds <= 0.0
        || !max_gap_seconds.is_finite()
        || max_gap_seconds <= 0.0
        || elapsed_seconds > max_gap_seconds
    {
        return -1.0;
    }
    let Some(delta) = current.checked_sub(previous) else {
        return -1.0;
    };
    delta as f64 / elapsed_seconds
}

/// Returns process CPU percent for two samples with the same PID and start time.
/// A negative result means the process identity changed, the interval is invalid,
/// or the counters regressed.
#[no_mangle]
pub extern "C" fn lm_process_cpu_percent(
    previous_pid: u32,
    previous_start: u64,
    previous_cpu_ns: u64,
    current_pid: u32,
    current_start: u64,
    current_cpu_ns: u64,
    elapsed_seconds: f64,
    max_gap_seconds: f64,
) -> f64 {
    if previous_pid == 0 || previous_pid != current_pid || previous_start != current_start {
        return -1.0;
    }
    let rate = lm_counter_rate(previous_cpu_ns, current_cpu_ns, elapsed_seconds, max_gap_seconds);
    if rate < 0.0 {
        return -1.0;
    }
    rate / 1_000_000_000.0 * 100.0
}

/// Returns process disk I/O bytes per second for two samples with the same identity.
#[no_mangle]
pub extern "C" fn lm_process_io_rate(
    previous_pid: u32,
    previous_start: u64,
    previous_bytes: u64,
    current_pid: u32,
    current_start: u64,
    current_bytes: u64,
    elapsed_seconds: f64,
    max_gap_seconds: f64,
) -> f64 {
    if previous_pid == 0 || previous_pid != current_pid || previous_start != current_start {
        return -1.0;
    }
    lm_counter_rate(previous_bytes, current_bytes, elapsed_seconds, max_gap_seconds)
}

#[cfg(test)]
mod tests {
    use super::{
        lm_counter_rate, lm_cpu_percent, lm_process_cpu_percent, lm_process_io_rate,
    };

    #[test]
    fn handles_idle_busy_and_invalid_intervals() {
        assert_eq!(lm_cpu_percent(10, 10, 10, 20), 0.0);
        assert_eq!(lm_cpu_percent(10, 10, 15, 15), 50.0);
        assert_eq!(lm_cpu_percent(10, 10, 20, 10), 100.0);
        assert_eq!(lm_cpu_percent(10, 10, 10, 10), -1.0);
        assert_eq!(lm_cpu_percent(10, 10, 9, 20), -1.0);
        assert_eq!(lm_cpu_percent(10, 10, 20, 9), -1.0);
    }

    #[test]
    fn counter_rate_handles_zero_regression_and_gap() {
        assert_eq!(lm_counter_rate(100, 200, 2.0, 2.5), 50.0);
        assert_eq!(lm_counter_rate(100, 100, 2.0, 2.5), 0.0);
        assert_eq!(lm_counter_rate(200, 100, 2.0, 2.5), -1.0);
        assert_eq!(lm_counter_rate(100, 200, 0.0, 2.5), -1.0);
        assert_eq!(lm_counter_rate(100, 200, 10.0, 2.5), -1.0);
        assert_eq!(lm_counter_rate(100, 200, f64::NAN, 2.5), -1.0);
    }

    #[test]
    fn process_cpu_rate_handles_pid_reuse_and_gap() {
        assert_eq!(lm_process_cpu_percent(42, 1000, 0, 42, 1000, 1_000_000_000, 1.0, 2.5), 100.0);
        assert_eq!(lm_process_cpu_percent(42, 1000, 0, 42, 1001, 1_000_000_000, 1.0, 2.5), -1.0);
        assert_eq!(lm_process_cpu_percent(42, 1000, 0, 43, 1000, 1_000_000_000, 1.0, 2.5), -1.0);
        assert_eq!(lm_process_cpu_percent(42, 1000, 0, 42, 1000, 1_000_000_000, 10.0, 2.5), -1.0);
        assert_eq!(lm_process_cpu_percent(0, 0, 0, 0, 0, 1_000_000_000, 1.0, 2.5), -1.0);
    }

    #[test]
    fn process_io_rate_handles_pid_reuse_and_measured_zero() {
        assert_eq!(lm_process_io_rate(42, 1000, 0, 42, 1000, 4096, 2.0, 2.5), 2048.0);
        assert_eq!(lm_process_io_rate(42, 1000, 4096, 42, 1000, 4096, 2.0, 2.5), 0.0);
        assert_eq!(lm_process_io_rate(42, 1000, 0, 42, 1001, 4096, 2.0, 2.5), -1.0);
        assert_eq!(lm_process_io_rate(42, 1000, 4096, 42, 1000, 0, 2.0, 2.5), -1.0);
    }
}
