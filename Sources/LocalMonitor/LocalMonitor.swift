import AppKit
import Charts
import HostCollector
import SwiftUI

final class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.regular)
        NSApp.activate(ignoringOtherApps: true)
    }
}

@main
struct LocalMonitorApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    @State private var monitor = Monitor()
    @State private var settings = RuntimeSettings()
    @State private var menuBarSettings = MenuBarSettings()
    @State private var workspace = WorkspaceMode()

    var body: some Scene {
        Window("localMonitor", id: "dashboard") {
            AppShell(monitor: monitor, settings: settings,
                     menuBarSettings: menuBarSettings, workspace: workspace)
                .task { await monitor.sampleWhileVisible() }
                .task(id: settings.revision) { await monitor.sampleRuntime(settings.makeRuntime()) }
        }
        .windowStyle(.hiddenTitleBar)
        .defaultSize(width: 1250, height: 820)

        MenuBarExtra {
            MenuBarPopover(monitor: monitor, settings: menuBarSettings, workspace: workspace)
        } label: {
            HStack(spacing: 4) {
                Image(systemName: "waveform.path.ecg")
                Text(menuBarSettings.metric.value(monitor: monitor, workspace: workspace))
            }
        }
        .menuBarExtraStyle(.window)

        Settings {
            RuntimeSettingsView(settings: settings,
                                historySettings: monitor.historySettings,
                                monitor: monitor)
        }
    }
}

@MainActor @Observable
final class Monitor {
    struct CPUPoint: Identifiable {
        let id: UInt64
        let percent: Double?
    }

    var snapshot: LMHostSnapshot?
    var thermalState = ProcessInfo.processInfo.thermalState
    var lastSample: Date?
    var cpuHistory: [CPUPoint] = []
    var gpuHistory: [Double?] = []
    var powerHistory: [Double?] = []
    var bandwidthHistory: [Double?] = []
    var decodeHistory: [Double?] = []
    var ttftHistory: [Double?] = []
    var hostRates = HostRates.empty
    var diskCapacity = DiskCapacity.empty
    var memoryPressureState: MemoryPressureState = .unknown
    var processRows: [ProcessRow] = []
    var processUpdatedAt: Date?
    var runtimeState: MLXOne.State = .connecting
    var runtimeLatencyMs: Double?
    var isPaused = false
    let deviceInfo = DeviceInfo.read()
    var tokenHistory = TokenHistory()
    let historySettings = HistorySettings()
    var historyError: String?
    var historyStats: HistoryStats?

    var runtimeUpdatedAt: Date?

    private let historyURL: URL
    private var historyStore: HistoryStore?
    private var lastRuntimeInstanceID: String?
    private var lastRuntimeConnected = false
    private var lastMemoryPressureMarker: MemoryPressureState = .unknown
    private var lastMaintenance: Date?
    private var lastHistorySettingsRevision = -1
    private var monotonicStart = ContinuousClock.now
    private var recordedRequestIDs: Set<String> = []

    init(historyURL: URL = HistoryStore.defaultURL()) {
        self.historyURL = historyURL
    }

    var connectedRuntime: MLXRuntime? {
        if case .connected(let runtime) = runtimeState { return runtime }
        return nil
    }

    var activeRequest: MLXRuntime.ActiveRequest? {
        connectedRuntime?.activeRequest
    }

    var runtimeModelID: String? {
        connectedRuntime?.model?.id
    }

    var runtimeIsConnected: Bool {
        if case .connected = runtimeState { return true }
        return false
    }

    func togglePause() {
        isPaused.toggle()
    }

    func sampleRuntime(_ runtime: MLXOne) async {
        defer { runtime.close() }
        runtimeState = .connecting
        runtimeUpdatedAt = nil
        while !Task.isCancelled {
            if isPaused {
                do { try await Task.sleep(for: .seconds(1)) } catch { return }
                continue
            }
            let clock = ContinuousClock()
            let started = clock.now
            let next = await runtime.sample()
            let elapsed = clock.now - started
            runtimeLatencyMs = Double(elapsed.components.seconds) * 1000
                + Double(elapsed.components.attoseconds) / 1e15
            guard !Task.isCancelled else { return }
            runtimeState = next
            switch next {
            case .connected(let runtimeData):
                runtimeUpdatedAt = .now
                tokenHistory.ingest(runtimeData.recentRequests)
                decodeHistory.append(runtimeData.activeRequest?.decodeTokensPerSecond
                    ?? runtimeData.completed.decodeTokensPerSecond)
                if decodeHistory.count > 60 { decodeHistory.removeFirst() }
                ttftHistory.append(runtimeData.completed.timeToFirstTokenMs)
                if ttftHistory.count > 60 { ttftHistory.removeFirst() }
                recordRuntimeConnected(runtimeData)
                recordRequests(runtimeData.recentRequests)
            case .offline:
                recordRuntimeDisconnected(kind: "runtime_offline", label: "Runtime offline")
            case .timedOut:
                recordRuntimeDisconnected(kind: "runtime_timed_out", label: "Runtime timed out")
            case .unauthorized:
                recordRuntimeDisconnected(kind: "runtime_unauthorized", label: "Runtime authentication required")
            case .incompatible:
                recordRuntimeDisconnected(kind: "runtime_incompatible", label: "Runtime telemetry unavailable")
            case .connecting:
                break
            }
            let delay: Int
            if case .connected = next { delay = 2 } else { delay = 8 }
            do {
                try await Task.sleep(for: .seconds(delay))
            } catch {
                return
            }
        }
    }

    func timeline(start: Date, end: Date, maxPoints: Int = 2000) throws -> TimelineData {
        guard let historyStore else { throw HistoryStoreError.operationFailed(-1) }
        return try historyStore.timeline(start: start, end: end, maxPoints: maxPoints)
    }

    func exportHistory(start: Date, end: Date, includeProcessNames: Bool,
                       includeModelIDs: Bool) throws -> Data {
        guard let historyStore else { throw HistoryStoreError.operationFailed(-1) }
        return try historyStore.export(start: start, end: end,
                                       includeProcessNames: includeProcessNames,
                                       includeModelIDs: includeModelIDs)
    }

    func deleteHistory() throws {
        guard let historyStore else { throw HistoryStoreError.operationFailed(-1) }
        try historyStore.deleteAll()
        historyStats = historyStore.stats()
    }

    func refreshHistoryStats() {
        historyStats = historyStore?.stats()
    }

    func historyStoreForQueries() -> HistoryStore? {
        historyStore
    }

    private func openHistoryIfNeeded() {
        guard historyStore == nil else { return }
        do {
            historyStore = try HistoryStore(path: historyURL,
                                            config: historySettings.config)
            historyStats = historyStore?.stats()
            historyError = nil
        } catch {
            historyError = error.localizedDescription
        }
    }

    private func recordRuntimeConnected(_ runtime: MLXRuntime) {
        if !lastRuntimeConnected {
            insertMarker(kind: "runtime_connected", label: "MLX-One connected",
                         requestID: nil, severity: 0)
            lastRuntimeConnected = true
        }
        if let instanceID = runtime.recentRequests.first?.runtimeInstanceID {
            if let lastRuntimeInstanceID, lastRuntimeInstanceID != instanceID {
                insertMarker(kind: "runtime_restart", label: "Runtime instance changed",
                             requestID: nil, severity: 1)
            }
            lastRuntimeInstanceID = instanceID
        }
    }

    private func recordRuntimeDisconnected(kind: String, label: String) {
        if lastRuntimeConnected {
            insertMarker(kind: kind, label: label, requestID: nil, severity: 1)
            lastRuntimeConnected = false
        }
    }

    private func recordRequests(_ requests: [MLXRuntime.CompletedRequest]) {
        let receivedAt = Date()
        for row in requests {
            guard let requestID = row.requestID, !requestID.isEmpty,
                  !recordedRequestIDs.contains(requestID) else { continue }
            recordedRequestIDs.insert(requestID)
            insertRequestHistory(row, receivedAt: receivedAt)
        }
    }

    private func insertRequestHistory(_ row: MLXRuntime.CompletedRequest,
                                      receivedAt: Date) {
        guard let historyStore, let requestID = row.requestID else { return }
        let received = receivedAt.timeIntervalSince1970
        let finished = row.finishedAt ?? received
        let duration = row.durationMs ?? 0
        let started = row.finishedAt != nil ? finished - duration / 1000.0
            : received - duration / 1000.0
        var history = LMRequestHistoryRow()
        history.abi_version = 1
        history.struct_size = UInt32(MemoryLayout<LMRequestHistoryRow>.size)
        setCString(&history.request_id, requestID)
        setCString(&history.runtime_instance_id, row.runtimeInstanceID ?? "")
        setCString(&history.model_id, row.modelID ?? "")
        history.started_at_utc = started
        history.finished_at_utc = finished
        history.received_at_utc = received
        setCString(&history.status, row.status ?? "")
        setCString(&history.finish_reason, row.finishReason ?? "")
        history.prompt_tokens = Int64(row.promptTokens ?? -1)
        history.reused_tokens = Int64(row.reusedTokens ?? -1)
        history.actual_prefill_tokens = Int64(row.actualPrefillTokens ?? -1)
        history.generated_tokens = Int64(row.generatedTokens ?? -1)
        history.decode_rate = row.decodeRate ?? -1
        history.duration_ms = row.durationMs ?? -1
        history.time_to_first_token_ms = row.timeToFirstTokenMs ?? -1
        history.queue_ms = row.queueMs ?? -1
        history.prefill_ms = row.prefillMs ?? -1
        history.decode_ms = row.decodeMs ?? -1
        history.prefill_tokens_per_second = row.prefillTokensPerSecond ?? -1
        history.tokens_per_second = row.tokensPerSecond ?? -1
        history.context_used = Int64(row.contextUsed ?? -1)
        history.memory_used_bytes = Int64(row.memoryUsedBytes ?? -1)
        history.memory_peak_bytes = Int64(row.memoryPeakBytes ?? -1)
        history.cache_bytes = Int64(row.cacheBytes ?? -1)
        setCString(&history.cache_backend, row.cacheBackend ?? "")
        history.alignment_uncertainty_ms = row.finishedAt.map {
            abs(received - $0) * 1000.0
        } ?? 1000.0
        try? historyStore.insertRequest(history)

        insertMarker(kind: "request_start",
                     label: "\(row.modelID ?? "Model") request started",
                     requestID: requestID, severity: 0, ts: started)
        if let queue = row.queueMs, queue > 0 {
            insertMarker(kind: "queue_end", label: "Queue wait \(Int(queue)) ms",
                         requestID: requestID, severity: 0, ts: started + queue / 1000.0)
        }
        if let ttft = row.timeToFirstTokenMs {
            insertMarker(kind: "first_token", label: "First token",
                         requestID: requestID, severity: 0, ts: started + ttft / 1000.0)
            if let reused = row.reusedTokens, reused > 0 {
                insertMarker(kind: "warm_decode",
                             label: "Warm decode (reused \(reused) tokens)",
                             requestID: requestID, severity: 1, ts: started + ttft / 1000.0)
            }
        }
        insertMarker(kind: "request_end",
                     label: "\(row.status ?? "Done") · \(row.finishReason ?? "")",
                     requestID: requestID, severity: 0, ts: finished)
    }

    private func insertMarker(kind: String, label: String, requestID: String?,
                              severity: Int32, ts: Double? = nil) {
        guard let historyStore else { return }
        var marker = LMMarkerRow()
        marker.abi_version = 1
        marker.struct_size = UInt32(MemoryLayout<LMMarkerRow>.size)
        marker.ts_utc = ts ?? Date().timeIntervalSince1970
        setCString(&marker.kind, kind)
        setCString(&marker.label, label)
        setCString(&marker.request_id, requestID ?? "")
        marker.severity = severity
        try? historyStore.insertMarker(marker)
    }

    private func insertHostHistory(reading: LMHostSnapshot, percent: Double?,
                                   rates: HostRates, disk: DiskCapacity,
                                   pressure: MemoryPressureState,
                                   diskReadBps: Double?, diskWriteBps: Double?,
                                   tsUTC: Double, tsMono: Double) {
        guard let historyStore else { return }
        var row = LMHostHistoryRow()
        row.abi_version = 1
        row.struct_size = UInt32(MemoryLayout<LMHostHistoryRow>.size)
        row.ts_utc = tsUTC
        row.ts_mono = tsMono
        row.session_id = 0
        row.cpu_percent = percent ?? -1
        row.memory_pressure = pressure.level
        row.compressed_bytes = reading.compressed_bytes
        row.swap_used_bytes = reading.swap_used_bytes
        row.swap_total_bytes = reading.swap_total_bytes
        row.swap_in_bps = rates.swapInBytesPerSecond ?? -1
        row.swap_out_bps = rates.swapOutBytesPerSecond ?? -1
        row.disk_total_bytes = UInt64(max(0, disk.totalBytes ?? 0))
        row.disk_available_bytes = UInt64(max(0, disk.availableBytes ?? 0))
        row.disk_used_bytes = UInt64(max(0, disk.usedBytes ?? 0))
        row.disk_read_bps = diskReadBps ?? -1
        row.disk_write_bps = diskWriteBps ?? -1
        row.net_physical_rx_bps = rates.physicalRxBytesPerSecond ?? -1
        row.net_physical_tx_bps = rates.physicalTxBytesPerSecond ?? -1
        row.net_virtual_rx_bps = rates.virtualRxBytesPerSecond ?? -1
        row.net_virtual_tx_bps = rates.virtualTxBytesPerSecond ?? -1
        row.thermal_state = thermalLevel
        row.gap = rates.isGap ? 1 : 0
        row.cpu_available = percent != nil ? 1 : 0
        row.memory_available = reading.memory_available ? 1 : 0
        row.swap_available = reading.swap_available ? 1 : 0
        row.disk_available = disk.totalBytes != nil ? 1 : 0
        row.network_available = reading.network_available ? 1 : 0
        try? historyStore.insertHostSample(row)
    }

    private func insertProcessHistory(rows: [ProcessRow], tsUTC: Double) {
        guard let historyStore else { return }
        let top = ProcessHistorySelector.topContributors(rows, limit: 8)
        let storeNames = historySettings.storeProcessNames
        let historyRows = top.map { row -> LMProcessHistoryRow in
            var history = LMProcessHistoryRow()
            history.abi_version = 1
            history.struct_size = UInt32(MemoryLayout<LMProcessHistoryRow>.size)
            history.ts_utc = tsUTC
            history.pid = row.pid
            history.start_time_us = row.identity.startTimeUS
            setCString(&history.name, storeNames ? row.name : "process-\(row.pid)")
            setCString(&history.group_name, row.group.rawValue)
            setCString(&history.attribution, row.attribution)
            history.cpu_percent = row.cpuPercent ?? -1
            history.footprint_bytes = row.footprintBytes ?? 0
            history.disk_read_bps = row.diskReadRate ?? -1
            history.disk_write_bps = row.diskWriteRate ?? -1
            history.pinned = 0
            history.cpu_available = row.cpuAvailable ? 1 : 0
            history.memory_available = row.memoryAvailable ? 1 : 0
            history.disk_io_available = row.diskIOAvailable ? 1 : 0
            return history
        }
        try? historyStore.insertProcessSamples(historyRows)
    }

    private func maintainHistoryIfNeeded() {
        guard let historyStore else { return }
        let now = Date()
        if let lastMaintenance, now.timeIntervalSince(lastMaintenance) < 60 { return }
        lastMaintenance = now
        do {
            if lastHistorySettingsRevision != historySettings.revision {
                try historyStore.updateConfig(historySettings.config)
                lastHistorySettingsRevision = historySettings.revision
            }
            try historyStore.rollup(now: now)
            try historyStore.prune(now: now)
            historyStats = historyStore.stats()
            historyError = nil
        } catch {
            historyError = error.localizedDescription
        }
    }

    private func recordGap(reason: String) {
        guard let historyStore else { return }
        let now = Date()
        let mono = seconds(ContinuousClock().now - monotonicStart)
        try? historyStore.recordGap(tsUtc: now.timeIntervalSince1970,
                                    tsMono: mono, reason: reason)
    }

    private var thermalLevel: Int32 {
        switch thermalState {
        case .nominal: 0
        case .fair: 1
        case .serious: 2
        case .critical: 3
        @unknown default: -1
        }
    }

    private var previousHost: LMHostSnapshot?
    private var previousSampleTime: ContinuousClock.Instant?
    private var processSampler = ProcessSampler()
    private var memoryPressureSource: DispatchSourceMemoryPressure?
    private var lastDiskSample: Date?
    private var sequence: UInt64 = 0

    func sampleWhileVisible() async {
        openHistoryIfNeeded()
        startMemoryPressureEvents()
        previousHost = nil
        previousSampleTime = nil
        processSampler.reset()
        while !Task.isCancelled {
            if isPaused {
                do { try await Task.sleep(for: .seconds(1)) } catch { return }
                continue
            }
            let clock = ContinuousClock()
            let started = clock.now
            let elapsed = previousSampleTime.map { seconds(started - $0) }
            let reading = await Task.detached(priority: .utility) { lm_read_host() }.value
            guard !Task.isCancelled else { return }
            var percent: Double?
            if let previousHost, previousHost.cpu_available, reading.cpu_available {
                let value = lm_cpu_percent(previousHost.cpu_busy_ticks, previousHost.cpu_idle_ticks,
                                           reading.cpu_busy_ticks, reading.cpu_idle_ticks)
                if value >= 0 { percent = value }
            }
            hostRates = HostRateCalculator.rates(previous: previousHost, current: reading,
                                                 elapsed: elapsed)
            previousHost = reading
            previousSampleTime = started
            snapshot = reading
            gpuHistory.append(reading.gpu_available ? reading.gpu_utilization_percent : nil)
            if gpuHistory.count > 60 { gpuHistory.removeFirst() }
            powerHistory.append(reading.power_available ? reading.soc_power_watts : nil)
            if powerHistory.count > 60 { powerHistory.removeFirst() }
            bandwidthHistory.append(reading.bandwidth_available ? reading.memory_bandwidth_gbps : nil)
            if bandwidthHistory.count > 60 { bandwidthHistory.removeFirst() }
            if reading.memory_pressure_available {
                memoryPressureState = MemoryPressureState(level: reading.memory_pressure_level)
            }
            if lastDiskSample == nil || Date().timeIntervalSince(lastDiskSample!) >= 5 {
                diskCapacity = DiskCapacityReader.read()
                lastDiskSample = .now
            }
            let sampler = processSampler
            let (rows, updatedSampler) = await Task.detached(priority: .utility) {
                var copy = sampler
                let rows = copy.sample()
                return (rows, copy)
            }.value
            guard !Task.isCancelled else { return }
            processSampler = updatedSampler
            processRows = rows
            let sampleDate = Date()
            let tsUTC = sampleDate.timeIntervalSince1970
            let tsMono = seconds(started - monotonicStart)
            processUpdatedAt = sampleDate
            thermalState = ProcessInfo.processInfo.thermalState
            let diskRead = rows.compactMap(\.diskReadRate).reduce(0, +)
            let diskWrite = rows.compactMap(\.diskWriteRate).reduce(0, +)
            let hasDiskTraffic = rows.contains {
                $0.diskIOAvailable && ($0.diskReadRate != nil || $0.diskWriteRate != nil)
            }
            insertHostHistory(reading: reading, percent: percent, rates: hostRates,
                              disk: diskCapacity, pressure: memoryPressureState,
                              diskReadBps: hasDiskTraffic ? diskRead : nil,
                              diskWriteBps: hasDiskTraffic ? diskWrite : nil,
                              tsUTC: tsUTC, tsMono: tsMono)
            insertProcessHistory(rows: rows, tsUTC: tsUTC)
            if hostRates.isGap {
                insertMarker(kind: "gap", label: "Sampling gap", requestID: nil,
                             severity: 2, ts: tsUTC)
            }
            if memoryPressureState != lastMemoryPressureMarker {
                if memoryPressureState != .unknown {
                    let severity: Int32 = memoryPressureState == .critical ? 3
                        : memoryPressureState == .warning ? 2 : 0
                    insertMarker(kind: "memory_pressure_\(memoryPressureState.rawValue.lowercased())",
                                 label: "Memory pressure \(memoryPressureState.rawValue)",
                                 requestID: nil, severity: severity, ts: tsUTC)
                }
                lastMemoryPressureMarker = memoryPressureState
            }
            maintainHistoryIfNeeded()
            lastSample = sampleDate
            sequence += 1
            cpuHistory.append(CPUPoint(id: sequence, percent: percent))
            if cpuHistory.count > 60 { cpuHistory.removeFirst() }
            do {
                try await clock.sleep(until: started.advanced(by: .seconds(1)),
                                      tolerance: .milliseconds(100))
                if clock.now - started > .seconds(2) {
                    previousHost = nil
                    previousSampleTime = nil
                    processSampler.reset()
                    recordGap(reason: "sleep_gap")
                }
            } catch {
                return
            }
        }
    }

    private func startMemoryPressureEvents() {
        guard memoryPressureSource == nil else { return }
        let source = DispatchSource.makeMemoryPressureSource(
            eventMask: [.normal, .warning, .critical], queue: .main)
        source.setEventHandler { [weak self] in
            let event = source.data
            if event.contains(.critical) {
                self?.memoryPressureState = .critical
            } else if event.contains(.warning) {
                self?.memoryPressureState = .warning
            } else if event.contains(.normal) {
                self?.memoryPressureState = .normal
            }
        }
        source.resume()
        memoryPressureSource = source
    }

    private func seconds(_ duration: Duration) -> TimeInterval {
        Double(duration.components.seconds) + Double(duration.components.attoseconds) / 1e18
    }

    var thermalLabel: String {
        switch thermalState {
        case .nominal: "Nominal"
        case .fair: "Fair"
        case .serious: "Serious"
        case .critical: "Critical"
        @unknown default: "Unavailable"
        }
    }
}

private struct Dashboard: View {
    let monitor: Monitor
    @Environment(\.colorScheme) private var colorScheme

    private var card: Color { Color(nsColor: .controlBackgroundColor) }
    private var accent: Color {
        colorScheme == .dark ? Color(red: 0.35, green: 0.85, blue: 0.72) : .teal
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                HStack {
                    Label("Overview", systemImage: "waveform.path")
                        .font(.largeTitle.bold())
                    Spacer()
                    if let lastSample = monitor.lastSample {
                        Text("Updated \(lastSample.formatted(date: .omitted, time: .standard))")
                            .foregroundStyle(.secondary)
                            .font(.callout.monospacedDigit())
                    }
                }
                HStack(spacing: 12) {
                    metric("CPU", icon: "cpu", value: cpuLabel, detail: "Across all cores")
                    metric("Memory", icon: "memorychip",
                           value: bytes(ProcessInfo.processInfo.physicalMemory),
                           detail: memoryDetail)
                    metric("Thermal state", icon: "thermometer.medium",
                           value: monitor.thermalLabel, detail: "Reported by macOS")
                }
                HStack(spacing: 12) {
                    metric("Memory pressure", icon: "gauge.medium",
                           value: monitor.memoryPressureState.rawValue,
                           detail: memoryPressureDetail)
                    metric("Disk", icon: "internaldrive",
                           value: diskValue, detail: diskDetail)
                    metric("Network", icon: "network",
                           value: networkValue, detail: networkDetail)
                }
                runtimeCard
                VStack(alignment: .leading, spacing: 12) {
                    Text("CPU history").font(.headline)
                    if monitor.cpuHistory.compactMap(\.percent).isEmpty {
                        Text("Waiting for two CPU samples")
                            .foregroundStyle(.secondary)
                            .frame(maxWidth: .infinity, minHeight: 185)
                    } else {
                        Chart {
                            ForEach(cpuSegments.indices, id: \.self) { index in
                                ForEach(cpuSegments[index]) { point in
                                    if let percent = point.percent {
                                        LineMark(x: .value("Sample", point.id),
                                                 y: .value("CPU percent", percent),
                                                 series: .value("Interval", index))
                                            .foregroundStyle(accent)
                                        PointMark(x: .value("Sample", point.id),
                                                  y: .value("CPU percent", percent))
                                            .symbolSize(8)
                                            .foregroundStyle(accent)
                                    }
                                }
                            }
                        }
                        .chartYScale(domain: 0...100)
                        .chartYAxis {
                            AxisMarks(values: [0, 25, 50, 75, 100]) { mark in
                                AxisGridLine()
                                AxisValueLabel {
                                    if let value = mark.as(Int.self) { Text("\(value)%") }
                                }
                            }
                        }
                        .chartXAxis(.hidden)
                        .accessibilityLabel("Recent CPU samples")
                        .frame(height: 185)
                    }
                }
                .padding(18)
                .background(card, in: RoundedRectangle(cornerRadius: 12))
            }
            .padding(24)
        }
        .frame(minWidth: 690, minHeight: 450)
        .background(Color(nsColor: .windowBackgroundColor))
    }

    private var runtimeCard: some View {
        VStack(alignment: .leading, spacing: 8) {
            Label("MLX-One", systemImage: "bolt.horizontal").font(.headline)
            switch monitor.runtimeState {
            case .connecting:
                Text("Connecting to the local runtime")
            case .offline:
                Text("Local runtime unavailable")
            case .timedOut:
                Text("Local runtime timed out")
            case .unauthorized:
                Text("Runtime authentication required")
            case .incompatible:
                Text("Runtime telemetry unavailable")
            case .connected(let runtime):
                Text(runtime.model?.id ?? "No model loaded")
                    .font(.title3.bold())
                    .textSelection(.enabled)
                let active = runtime.scheduler?.activeSlots.map(String.init) ?? "—"
                let queue = runtime.scheduler?.queueDepth.map(String.init) ?? "—"
                let cache = runtime.cache?.physicalBytes
                    .flatMap { UInt64(exactly: $0) }.map(bytes) ?? "—"
                Text("\(runtime.isIdle ? "Idle" : "Active")   ·   Active slots \(active)   ·   Queued \(queue)   ·   KV cache \(cache)")
                    .foregroundStyle(.secondary)
                if let rate = runtime.activeRequest?.decodeTokensPerSecond,
                   rate.isFinite, rate >= 0 {
                    Text("Active decode \(rate.formatted(.number.precision(.fractionLength(1)))) tok/s")
                        .monospacedDigit()
                }
                if let ttft = runtime.completed.timeToFirstTokenMs,
                   ttft.isFinite, ttft >= 0 {
                    Text("Latest completed TTFT \(ttft.formatted(.number.precision(.fractionLength(0...1)))) ms")
                        .monospacedDigit()
                        .foregroundStyle(.secondary)
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(18)
        .background(card, in: RoundedRectangle(cornerRadius: 12))
    }

    private var cpuSegments: [[Monitor.CPUPoint]] {
        var segments: [[Monitor.CPUPoint]] = [[]]
        for point in monitor.cpuHistory {
            if point.percent == nil {
                if segments.last?.isEmpty == false { segments.append([]) }
            } else {
                segments[segments.count - 1].append(point)
            }
        }
        return segments
    }

    private var cpuLabel: String {
        if let value = monitor.cpuHistory.last?.percent {
            return value.formatted(.number.precision(.fractionLength(1))) + "%"
        }
        return "—"
    }

    private var memoryDetail: String {
        guard let snapshot = monitor.snapshot else { return "Collecting samples" }
        let vm = snapshot.memory_available
            ? "\(bytes(snapshot.memory_used_bytes)) used · \(bytes(snapshot.app_bytes)) app · \(bytes(snapshot.wired_bytes)) wired · \(bytes(snapshot.compressed_bytes)) compressed"
            : "VM counters unavailable"
        let swap = snapshot.swap_available ? "\(bytes(snapshot.swap_used_bytes)) swap used" : "Swap unavailable"
        return vm + "\n" + swap
    }

    private var memoryPressureDetail: String {
        guard let snapshot = monitor.snapshot else { return "Collecting samples" }
        let compressed = snapshot.memory_available ? bytes(snapshot.compressed_bytes) : "—"
        let swap = snapshot.swap_available
            ? "\(bytes(snapshot.swap_used_bytes)) / \(bytes(snapshot.swap_total_bytes))"
            : "—"
        let swapIn = rate(monitor.hostRates.swapInBytesPerSecond)
        let swapOut = rate(monitor.hostRates.swapOutBytesPerSecond)
        return "Compressed \(compressed)\nSwap \(swap) · in \(swapIn) · out \(swapOut)"
    }

    private var diskValue: String {
        guard let available = monitor.diskCapacity.availableBytes else { return "—" }
        return bytes(available)
    }

    private var diskDetail: String {
        guard let total = monitor.diskCapacity.totalBytes,
              monitor.diskCapacity.usedBytes != nil else {
            return "Capacity unavailable"
        }
        let usedPercent = monitor.diskCapacity.usedFraction
            .map { $0.formatted(.percent.precision(.fractionLength(0))) } ?? "—"
        let important = monitor.diskCapacity.importantAvailableBytes.map { bytes($0) } ?? "—"
        return "of \(bytes(total)) · used \(usedPercent)\nImportant usage available \(important)"
    }

    private var networkValue: String {
        let rx = rate(monitor.hostRates.physicalRxBytesPerSecond)
        let tx = rate(monitor.hostRates.physicalTxBytesPerSecond)
        return "Physical ↓ \(rx) · ↑ \(tx)"
    }

    private var networkDetail: String {
        let rx = rate(monitor.hostRates.virtualRxBytesPerSecond)
        let tx = rate(monitor.hostRates.virtualTxBytesPerSecond)
        return "Virtual ↓ \(rx) · ↑ \(tx)\nPhysical and virtual are separate"
    }

    private func metric(_ title: String, icon: String, value: String, detail: String) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Label(title, systemImage: icon).font(.headline)
            Text(value).font(.title.bold().monospacedDigit())
            Text(detail).font(.callout).foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, minHeight: 110, alignment: .topLeading)
        .padding(16)
        .background(card, in: RoundedRectangle(cornerRadius: 12))
    }

    private func bytes(_ value: UInt64) -> String {
        bytes(Int64(clamping: value))
    }

    private func bytes(_ value: Int64) -> String {
        ByteCountFormatter.string(fromByteCount: value, countStyle: .memory)
    }

    private func rate(_ value: Double?) -> String {
        guard let value, value.isFinite, value >= 0 else { return "—" }
        return ByteCountFormatter.string(fromByteCount: Int64(max(0, value)),
                                         countStyle: .file) + "/s"
    }
}
