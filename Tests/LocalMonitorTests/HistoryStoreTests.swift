import XCTest
import HostCollector
@testable import LocalMonitor

final class HistoryStoreTests: XCTestCase {
    private func tempURL() -> URL {
        FileManager.default.temporaryDirectory
            .appendingPathComponent("LocalMonitorTests-\(UUID().uuidString)", isDirectory: true)
            .appendingPathComponent("history.sqlite3")
    }

    private func hostRow(ts: Double, cpu: Double? = 10, pressure: Int32 = 1,
                         compressed: UInt64 = 1000, swapUsed: UInt64 = 100,
                         swapTotal: UInt64 = 1000, swapIn: Double? = 0,
                         swapOut: Double? = 0, diskTotal: UInt64 = 10_000,
                         diskAvailable: UInt64 = 5000, diskUsed: UInt64 = 5000,
                         diskRead: Double? = 0, diskWrite: Double? = 0,
                         netRx: Double? = 0, netTx: Double? = 0,
                         vnetRx: Double? = 0, vnetTx: Double? = 0,
                         thermal: Int32 = 0, gap: Bool = false) -> LMHostHistoryRow {
        var row = LMHostHistoryRow()
        row.abi_version = 1
        row.struct_size = UInt32(MemoryLayout<LMHostHistoryRow>.size)
        row.ts_utc = ts
        row.ts_mono = ts
        row.session_id = 0
        row.cpu_percent = cpu ?? -1
        row.memory_pressure = pressure
        row.compressed_bytes = compressed
        row.swap_used_bytes = swapUsed
        row.swap_total_bytes = swapTotal
        row.swap_in_bps = swapIn ?? -1
        row.swap_out_bps = swapOut ?? -1
        row.disk_total_bytes = diskTotal
        row.disk_available_bytes = diskAvailable
        row.disk_used_bytes = diskUsed
        row.disk_read_bps = diskRead ?? -1
        row.disk_write_bps = diskWrite ?? -1
        row.net_physical_rx_bps = netRx ?? -1
        row.net_physical_tx_bps = netTx ?? -1
        row.net_virtual_rx_bps = vnetRx ?? -1
        row.net_virtual_tx_bps = vnetTx ?? -1
        row.thermal_state = thermal
        row.gap = gap ? 1 : 0
        row.cpu_available = cpu != nil ? 1 : 0
        row.memory_available = 1
        row.swap_available = swapIn != nil ? 1 : 0
        row.disk_available = 1
        row.network_available = netRx != nil ? 1 : 0
        return row
    }

    private func requestRow(id: String, model: String = "Qwen/Qwen2.5-0.5B",
                            start: Double, end: Double, status: String = "Done",
                            finishReason: String = "stop", prompt: Int64 = 100,
                            reused: Int64 = 0, actualPrefill: Int64 = 100,
                            generated: Int64 = 20, decodeRate: Double = 40,
                            queueMs: Double = 5, ttft: Double = 100,
                            prefillMs: Double = 80, decodeMs: Double = 500,
                            prefillRate: Double = 1250, tokensPerSecond: Double = 40,
                            contextUsed: Int64 = 120) -> LMRequestHistoryRow {
        var row = LMRequestHistoryRow()
        row.abi_version = 1
        row.struct_size = UInt32(MemoryLayout<LMRequestHistoryRow>.size)
        setCString(&row.request_id, id)
        setCString(&row.runtime_instance_id, "runtime-1")
        setCString(&row.model_id, model)
        row.started_at_utc = start
        row.finished_at_utc = end
        row.received_at_utc = end
        setCString(&row.status, status)
        setCString(&row.finish_reason, finishReason)
        row.prompt_tokens = prompt
        row.reused_tokens = reused
        row.actual_prefill_tokens = actualPrefill
        row.generated_tokens = generated
        row.decode_rate = decodeRate
        row.duration_ms = (end - start) * 1000
        row.time_to_first_token_ms = ttft
        row.queue_ms = queueMs
        row.prefill_ms = prefillMs
        row.decode_ms = decodeMs
        row.prefill_tokens_per_second = prefillRate
        row.tokens_per_second = tokensPerSecond
        row.context_used = contextUsed
        row.memory_used_bytes = 1_000_000
        row.memory_peak_bytes = 1_200_000
        row.cache_bytes = 500_000
        setCString(&row.cache_backend, "dense")
        row.alignment_uncertainty_ms = 5
        return row
    }

    private func markerRow(ts: Double, kind: String, label: String,
                           requestID: String = "", severity: Int32 = 0) -> LMMarkerRow {
        var row = LMMarkerRow()
        row.abi_version = 1
        row.struct_size = UInt32(MemoryLayout<LMMarkerRow>.size)
        row.ts_utc = ts
        setCString(&row.kind, kind)
        setCString(&row.label, label)
        setCString(&row.request_id, requestID)
        row.severity = severity
        return row
    }

    private func processRow(ts: Double, pid: UInt32, name: String,
                            cpu: Double = 10, footprint: UInt64 = 1000) -> LMProcessHistoryRow {
        var row = LMProcessHistoryRow()
        row.abi_version = 1
        row.struct_size = UInt32(MemoryLayout<LMProcessHistoryRow>.size)
        row.ts_utc = ts
        row.pid = pid
        row.start_time_us = 1000
        setCString(&row.name, name)
        setCString(&row.group_name, "Local AI workers")
        setCString(&row.attribution, "name match")
        row.cpu_percent = cpu
        row.footprint_bytes = footprint
        row.disk_read_bps = 100
        row.disk_write_bps = 50
        row.pinned = 0
        row.cpu_available = 1
        row.memory_available = 1
        row.disk_io_available = 1
        return row
    }

    func testReplayTraceMarkersGapsRedactedExportRestartRecoveryAndDelete() throws {
        let url = tempURL()
        let now = Date().timeIntervalSince1970
        let start = now - 120
        let store = try HistoryStore(path: url)
        for offset in stride(from: 0.0, through: 100.0, by: 10.0) {
            let pressure: Int32 = offset >= 60 ? 2 : 1
            let swapIn: Double = offset >= 60 ? 4096 : 0
            try store.insertHostSample(hostRow(ts: start + offset, cpu: 20 + offset / 5,
                                               pressure: pressure, swapIn: swapIn,
                                               diskRead: 1000, diskWrite: 500,
                                               netRx: 2000, netTx: 1000))
        }
        try store.insertHostSample(hostRow(ts: start + 55, gap: true))
        try store.insertRequest(requestRow(id: "req-startup", start: start + 5, end: start + 15,
                                           decodeRate: 50, queueMs: 2))
        try store.insertRequest(requestRow(id: "req-queued", start: start + 20, end: start + 35,
                                           decodeRate: 48, queueMs: 250))
        try store.insertRequest(requestRow(id: "req-warm", start: start + 40, end: start + 55,
                                           reused: 80, actualPrefill: 20, decodeRate: 45,
                                           queueMs: 3))
        try store.insertRequest(requestRow(id: "req-pressure", start: start + 65, end: start + 85,
                                           decodeRate: 18, queueMs: 5))
        try store.insertMarker(markerRow(ts: start, kind: "startup", label: "App started"))
        try store.insertMarker(markerRow(ts: start + 5, kind: "runtime_connected",
                                         label: "MLX-One connected"))
        try store.insertMarker(markerRow(ts: start + 40, kind: "warm_decode",
                                         label: "Warm decode", requestID: "req-warm", severity: 1))
        try store.insertMarker(markerRow(ts: start + 60, kind: "memory_pressure_warning",
                                         label: "Memory pressure Warning", severity: 2))
        try store.insertProcessSamples([
            processRow(ts: start + 10, pid: 42, name: "mlx-one", cpu: 80, footprint: 2_000_000),
            processRow(ts: start + 10, pid: 43, name: "Code Helper", cpu: 10, footprint: 500_000),
        ])
        try store.rollup(now: Date(timeIntervalSince1970: now))
        try store.prune(now: Date(timeIntervalSince1970: now))

        let timeline = try store.timeline(start: Date(timeIntervalSince1970: start),
                                          end: Date(timeIntervalSince1970: now))
        XCTAssertGreaterThanOrEqual(timeline.host.count, 10)
        XCTAssertEqual(timeline.requests.count, 4)
        XCTAssertTrue(timeline.markers.contains { $0.kind == "warm_decode" })
        XCTAssertTrue(timeline.markers.contains { $0.kind == "memory_pressure_warning" })
        XCTAssertTrue(timeline.host.contains { $0.gap })
        XCTAssertEqual(timeline.modelRollups.count, 1)
        XCTAssertEqual(timeline.modelRollups.first?.requestCount, 4)
        XCTAssertEqual(timeline.modelRollups.first?.reusedTokens, 80)
        XCTAssertTrue(timeline.diagnoses.contains { $0.title.contains("Decode throughput") })
        XCTAssertTrue(timeline.diagnoses.contains { $0.title.contains("Queue wait") })
        XCTAssertTrue(timeline.diagnoses.allSatisfy { $0.relationship == "temporal" })
        XCTAssertTrue(timeline.processes.contains { $0.name == "mlx-one" })

        let redacted = try store.export(start: Date(timeIntervalSince1970: start),
                                        end: Date(timeIntervalSince1970: now),
                                        includeProcessNames: false,
                                        includeModelIDs: false)
        let object = try XCTUnwrap(JSONSerialization.jsonObject(with: redacted) as? [String: Any])
        let redaction = try XCTUnwrap(object["redaction"] as? [String: Any])
        XCTAssertEqual(redaction["include_process_names"] as? Bool, false)
        XCTAssertEqual(redaction["include_model_ids"] as? Bool, false)
        XCTAssertEqual(redaction["prompts_included"] as? Bool, false)
        let text = String(decoding: redacted, as: UTF8.self)
        XCTAssertFalse(text.contains("mlx-one"))
        XCTAssertFalse(text.contains("Qwen/Qwen2.5-0.5B"))
        XCTAssertTrue(text.contains("process-42"))
        XCTAssertTrue(text.contains("model-"))
        XCTAssertFalse(text.contains("prompt\":\""))

        let stats = try XCTUnwrap(store.stats())
        XCTAssertGreaterThan(stats.hostSamples, 0)
        XCTAssertGreaterThan(stats.requests, 0)
        store.close()

        let reopened = try HistoryStore(path: url)
        let recovered = try reopened.timeline(start: Date(timeIntervalSince1970: start),
                                              end: Date(timeIntervalSince1970: now))
        XCTAssertEqual(recovered.requests.count, 4)
        XCTAssertTrue(recovered.markers.contains { $0.kind == "startup" })
        try reopened.deleteAll()
        let afterDelete = try XCTUnwrap(reopened.stats())
        XCTAssertEqual(afterDelete.hostSamples, 0)
        XCTAssertEqual(afterDelete.requests, 0)
        reopened.close()
    }

    func testRetentionPrunesOldRows() throws {
        let url = tempURL()
        let now = Date().timeIntervalSince1970
        let store = try HistoryStore(path: url)
        try store.insertHostSample(hostRow(ts: now - 48 * 3600))
        try store.insertHostSample(hostRow(ts: now - 60))
        try store.insertRequest(requestRow(id: "old", start: now - 10 * 86400,
                                           end: now - 10 * 86400 + 10))
        try store.insertRequest(requestRow(id: "new", start: now - 60, end: now - 50))
        try store.prune(now: Date(timeIntervalSince1970: now))
        let stats = try XCTUnwrap(store.stats())
        XCTAssertEqual(stats.hostSamples, 1)
        XCTAssertEqual(stats.requests, 1)
        store.close()
    }

    func testCorruptDatabaseRecovers() throws {
        let url = tempURL()
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(),
                                                withIntermediateDirectories: true)
        try Data("not a sqlite database".utf8).write(to: url)
        let store = try HistoryStore(path: url)
        let stats = try XCTUnwrap(store.stats())
        XCTAssertEqual(stats.hostSamples, 0)
        store.close()
        let backups = try FileManager.default.contentsOfDirectory(at: url.deletingLastPathComponent(),
                                                                  includingPropertiesForKeys: nil)
        XCTAssertTrue(backups.contains { $0.lastPathComponent.contains(".corrupt-") })
    }

    func testMeasuredZeroVersusUnavailable() throws {
        let url = tempURL()
        let now = Date().timeIntervalSince1970
        let store = try HistoryStore(path: url)
        try store.insertHostSample(hostRow(ts: now - 10, cpu: 0, swapIn: 0,
                                           diskRead: 0, diskWrite: 0, netRx: 0))
        var unavailable = hostRow(ts: now - 5)
        unavailable.cpu_available = 0
        unavailable.cpu_percent = -1
        unavailable.swap_available = 0
        unavailable.swap_in_bps = -1
        unavailable.network_available = 0
        unavailable.net_physical_rx_bps = -1
        try store.insertHostSample(unavailable)
        let timeline = try store.timeline(start: Date(timeIntervalSince1970: now - 20),
                                          end: Date(timeIntervalSince1970: now))
        let zero = try XCTUnwrap(timeline.host.first { abs($0.tsUtc - (now - 10)) < 0.1 })
        XCTAssertEqual(zero.cpuPercent, 0)
        XCTAssertEqual(zero.swapInBps, 0)
        XCTAssertEqual(zero.netPhysicalRxBps, 0)
        let missing = try XCTUnwrap(timeline.host.first { abs($0.tsUtc - (now - 5)) < 0.1 })
        XCTAssertNil(missing.cpuPercent)
        XCTAssertNil(missing.swapInBps)
        XCTAssertNil(missing.netPhysicalRxBps)
        store.close()
    }

    func testThirtyDayQueryPerformance() throws {
        let url = tempURL()
        let now = Date().timeIntervalSince1970
        let store = try HistoryStore(path: url)
        let metrics = ["cpu_percent", "memory_pressure", "compressed_bytes", "swap_used_bytes",
                       "swap_in_bps", "swap_out_bps", "disk_available_bytes", "disk_used_bytes",
                       "disk_read_bps", "disk_write_bps", "net_physical_rx_bps",
                       "net_physical_tx_bps", "thermal_state"]
        let bucketCount = 30 * 24 * 12
        let startBucket = Int64(now / 300) * 300 - Int64(bucketCount) * 300
        var rows: [LMRollupRow] = []
        rows.reserveCapacity(bucketCount * metrics.count)
        for index in 0..<bucketCount {
            let bucket = startBucket + Int64(index) * 300
            for (metricIndex, metric) in metrics.enumerated() {
                var row = LMRollupRow()
                row.abi_version = 1
                row.struct_size = UInt32(MemoryLayout<LMRollupRow>.size)
                row.bucket_start_utc = bucket
                row.bucket_seconds = 300
                setCString(&row.metric, metric)
                row.valid_count = 300
                row.covered_seconds = 300
                row.min = Double(metricIndex)
                row.mean = Double(metricIndex) + 1
                row.max = Double(metricIndex) + 2
                row.gap = 0
                rows.append(row)
            }
        }
        try store.insertRollups(rows)
        let queryStart = Date(timeIntervalSince1970: Double(startBucket))
        let queryEnd = Date(timeIntervalSince1970: now)
        let clock = ContinuousClock()
        var durations: [Double] = []
        var lastCount = 0
        for _ in 0..<10 {
            let started = clock.now
            let timeline = try store.timeline(start: queryStart, end: queryEnd, maxPoints: 2000)
            let elapsed = clock.now - started
            durations.append(Double(elapsed.components.seconds)
                + Double(elapsed.components.attoseconds) / 1e18)
            lastCount = timeline.host.count
        }
        durations.sort()
        let p95 = durations[Int(Double(durations.count - 1) * 0.95)]
        XCTAssertGreaterThan(lastCount, 1000)
        XCTAssertLessThanOrEqual(lastCount, 2000)
        XCTAssertLessThan(p95, 0.25, "30-day query p95 took \(p95)s")
        store.close()
    }
}
