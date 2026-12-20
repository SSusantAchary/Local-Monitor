#pragma once

#include <stdbool.h>
#include <stddef.h>
#include <stdint.h>

#ifdef __cplusplus
extern "C" {
#endif

typedef struct {
    uint64_t cpu_busy_ticks;
    uint64_t cpu_idle_ticks;
    uint64_t wired_bytes;
    uint64_t compressed_bytes;
    uint64_t app_bytes;
    uint64_t cached_bytes;
    uint64_t memory_used_bytes;
    uint64_t swap_used_bytes;
    uint64_t swap_total_bytes;
    uint64_t swap_free_bytes;
    uint64_t swap_in_pages;
    uint64_t swap_out_pages;
    uint64_t page_size;
    uint64_t net_physical_rx_bytes;
    uint64_t net_physical_tx_bytes;
    uint64_t net_virtual_rx_bytes;
    uint64_t net_virtual_tx_bytes;
    double gpu_utilization_percent;
    uint64_t gpu_allocated_bytes;
    uint64_t gpu_in_use_bytes;
    double soc_power_watts;
    double cpu_power_watts;
    double gpu_power_watts;
    double ane_power_watts;
    double dram_power_watts;
    double memory_bandwidth_gbps;
    double gpu_bandwidth_gbps;
    int32_t memory_pressure_level;
    bool cpu_available;
    bool memory_available;
    bool swap_available;
    bool swap_activity_available;
    bool network_available;
    bool memory_pressure_available;
    bool gpu_available;
    bool power_available;
    bool bandwidth_available;
} LMHostSnapshot;

LMHostSnapshot lm_read_host(void);
double lm_cpu_percent(uint64_t previous_busy, uint64_t previous_idle,
                      uint64_t current_busy, uint64_t current_idle);
double lm_counter_rate(uint64_t previous, uint64_t current,
                       double elapsed_seconds, double max_gap_seconds);
double lm_process_cpu_percent(uint32_t previous_pid, uint64_t previous_start,
                              uint64_t previous_cpu_ns, uint32_t current_pid,
                              uint64_t current_start, uint64_t current_cpu_ns,
                              double elapsed_seconds, double max_gap_seconds);
double lm_process_io_rate(uint32_t previous_pid, uint64_t previous_start,
                          uint64_t previous_bytes, uint32_t current_pid,
                          uint64_t current_start, uint64_t current_bytes,
                          double elapsed_seconds, double max_gap_seconds);

#define LM_PROCESS_ABI_VERSION 1

typedef struct {
    uint32_t abi_version;
    uint32_t struct_size;
    uint32_t pid;
    uint32_t ppid;
    uint64_t start_time_us;
    uint64_t cpu_time_ns;
    uint64_t footprint_bytes;
    uint64_t resident_bytes;
    uint64_t disk_read_bytes;
    uint64_t disk_write_bytes;
    uint8_t cpu_available;
    uint8_t memory_available;
    uint8_t disk_io_available;
    uint8_t reserved;
    char name[64];
    char path[256];
} LMProcessSample;

typedef enum {
    LM_PROCESS_OK = 0,
    LM_PROCESS_BUFFER_TOO_SMALL = 1,
    LM_PROCESS_UNAVAILABLE = -1
} LMProcessResult;

int32_t lm_read_processes(LMProcessSample *buffer, uint32_t capacity,
                          uint32_t *out_count, uint32_t *out_total);

#ifdef __cplusplus
}
#endif

#define LM_HISTORY_ABI_VERSION 1
#define LM_HISTORY_OK 0
#define LM_HISTORY_BUFFER_TOO_SMALL 1
#define LM_HISTORY_UNAVAILABLE -1
#define LM_HISTORY_FULL -2
#define LM_HISTORY_CORRUPT -3

typedef struct {
    uint32_t abi_version;
    uint32_t struct_size;
    double raw_retention_hours;
    double rollup_1m_retention_days;
    double rollup_5m_retention_days;
    double request_retention_days;
    uint64_t max_database_bytes;
    uint8_t store_process_names;
    uint8_t reserved[7];
} LMHistoryConfig;

typedef struct {
    uint32_t abi_version;
    uint32_t struct_size;
    double ts_utc;
    double ts_mono;
    int64_t session_id;
    double cpu_percent;
    int32_t memory_pressure;
    uint64_t compressed_bytes;
    uint64_t swap_used_bytes;
    uint64_t swap_total_bytes;
    double swap_in_bps;
    double swap_out_bps;
    uint64_t disk_total_bytes;
    uint64_t disk_available_bytes;
    uint64_t disk_used_bytes;
    double disk_read_bps;
    double disk_write_bps;
    double net_physical_rx_bps;
    double net_physical_tx_bps;
    double net_virtual_rx_bps;
    double net_virtual_tx_bps;
    int32_t thermal_state;
    uint8_t gap;
    uint8_t cpu_available;
    uint8_t memory_available;
    uint8_t swap_available;
    uint8_t disk_available;
    uint8_t network_available;
    uint8_t reserved[2];
} LMHostHistoryRow;

typedef struct {
    uint32_t abi_version;
    uint32_t struct_size;
    char request_id[64];
    char runtime_instance_id[64];
    char model_id[128];
    double started_at_utc;
    double finished_at_utc;
    double received_at_utc;
    char status[32];
    char finish_reason[32];
    int64_t prompt_tokens;
    int64_t reused_tokens;
    int64_t actual_prefill_tokens;
    int64_t generated_tokens;
    double decode_rate;
    double duration_ms;
    double time_to_first_token_ms;
    double queue_ms;
    double prefill_ms;
    double decode_ms;
    double prefill_tokens_per_second;
    double tokens_per_second;
    int64_t context_used;
    int64_t memory_used_bytes;
    int64_t memory_peak_bytes;
    int64_t cache_bytes;
    char cache_backend[32];
    double alignment_uncertainty_ms;
} LMRequestHistoryRow;

typedef struct {
    uint32_t abi_version;
    uint32_t struct_size;
    double ts_utc;
    uint32_t pid;
    uint64_t start_time_us;
    char name[64];
    char group_name[32];
    char attribution[32];
    double cpu_percent;
    uint64_t footprint_bytes;
    double disk_read_bps;
    double disk_write_bps;
    uint8_t pinned;
    uint8_t cpu_available;
    uint8_t memory_available;
    uint8_t disk_io_available;
} LMProcessHistoryRow;

typedef struct {
    uint32_t abi_version;
    uint32_t struct_size;
    double ts_utc;
    char kind[32];
    char label[128];
    char request_id[64];
    int32_t severity;
} LMMarkerRow;

typedef struct {
    uint32_t abi_version;
    uint32_t struct_size;
    int64_t bucket_start_utc;
    int32_t bucket_seconds;
    char metric[32];
    int64_t valid_count;
    double covered_seconds;
    double min;
    double mean;
    double max;
    uint8_t gap;
    uint8_t reserved[7];
} LMRollupRow;

typedef struct {
    uint32_t abi_version;
    uint32_t struct_size;
    uint64_t database_bytes;
    uint64_t wal_bytes;
    uint64_t host_samples;
    uint64_t requests;
    uint64_t process_samples;
    uint64_t markers;
    uint64_t rollups;
    int64_t current_session_id;
    int32_t last_error_code;
    char last_error[256];
} LMHistoryStats;

int32_t lm_history_open(const char *path, const LMHistoryConfig *config, void **out_handle);
void lm_history_close(void *handle);
int32_t lm_history_insert_host_sample(void *handle, const LMHostHistoryRow *row);
int32_t lm_history_insert_request(void *handle, const LMRequestHistoryRow *row);
int32_t lm_history_insert_process_samples(void *handle, const LMProcessHistoryRow *rows, uint32_t count);
int32_t lm_history_insert_marker(void *handle, const LMMarkerRow *row);
int32_t lm_history_insert_rollups(void *handle, const LMRollupRow *rows, uint32_t count);
int32_t lm_history_record_gap(void *handle, double ts_utc, double ts_mono, const char *reason);
int32_t lm_history_update_config(void *handle, const LMHistoryConfig *config);
int32_t lm_history_rollup(void *handle, double now_utc);
int32_t lm_history_prune(void *handle, double now_utc);
int32_t lm_history_delete_all(void *handle);
int32_t lm_history_stats(void *handle, LMHistoryStats *out_stats);
int32_t lm_history_query_timeline(void *handle, double start_utc, double end_utc, uint32_t max_points,
                                 char *out_json, size_t out_cap, size_t *out_len);
int32_t lm_history_export(void *handle, double start_utc, double end_utc,
                          uint8_t include_process_names, uint8_t include_model_ids,
                          char *out_json, size_t out_cap, size_t *out_len);
int32_t lm_history_query_processes(void *handle, double start_utc, double end_utc, uint32_t limit,
                                   char *out_json, size_t out_cap, size_t *out_len);
