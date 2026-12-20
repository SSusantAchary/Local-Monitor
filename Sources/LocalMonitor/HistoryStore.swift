import Foundation
import HostCollector

struct HistoryConfig: Sendable, Equatable {
    var rawRetentionHours: Double = 24
    var rollup1mRetentionDays: Double = 7
    var rollup5mRetentionDays: Double = 30
    var requestRetentionDays: Double = 7
    var maxDatabaseBytes: UInt64 = 100 * 1024 * 1024
    var storeProcessNames: Bool = true

    func toC() -> LMHistoryConfig {
        var value = LMHistoryConfig()
        value.abi_version = 1
        value.struct_size = UInt32(MemoryLayout<LMHistoryConfig>.size)
        value.raw_retention_hours = rawRetentionHours
        value.rollup_1m_retention_days = rollup1mRetentionDays
        value.rollup_5m_retention_days = rollup5mRetentionDays
        value.request_retention_days = requestRetentionDays
        value.max_database_bytes = maxDatabaseBytes
        value.store_process_names = storeProcessNames ? 1 : 0
        return value
    }
}

struct HistoryStats: Sendable, Equatable {
    let databaseBytes: UInt64
    let walBytes: UInt64
    let hostSamples: UInt64
    let requests: UInt64
    let processSamples: UInt64
    let markers: UInt64
    let rollups: UInt64
    let currentSessionID: Int64
    let lastError: String

    var totalBytes: UInt64 { databaseBytes + walBytes }
}

enum HistoryStoreError: Error, LocalizedError, Equatable {
    case openFailed(Int32)
    case operationFailed(Int32)
    case bufferTooSmall
    case decodingFailed

    var errorDescription: String? {
        switch self {
        case .openFailed(let code): "History store could not open (code \(code))."
        case .operationFailed(let code): "History operation failed (code \(code))."
        case .bufferTooSmall: "History query result exceeded the buffer."
        case .decodingFailed: "History query returned invalid data."
        }
    }
}

final class HistoryStore: @unchecked Sendable {
    private var handle: UnsafeMutableRawPointer?
    private let lock = NSLock()

    static func defaultURL() -> URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory,
                                            in: .userDomainMask).first
            ?? URL(fileURLWithPath: NSHomeDirectory())
                .appendingPathComponent("Library/Application Support", isDirectory: true)
        return base.appendingPathComponent("LocalMonitor", isDirectory: true)
            .appendingPathComponent("history.sqlite3")
    }

    init(path: URL = HistoryStore.defaultURL(), config: HistoryConfig = HistoryConfig()) throws {
        try FileManager.default.createDirectory(at: path.deletingLastPathComponent(),
                                                withIntermediateDirectories: true)
        var configC = config.toC()
        var opened: UnsafeMutableRawPointer?
        let code = path.path.withCString { pointer in
            lm_history_open(pointer, &configC, &opened)
        }
        guard code == 0, let opened else { throw HistoryStoreError.openFailed(code) }
        handle = opened
    }

    deinit {
        close()
    }

    func close() {
        lock.lock()
        defer { lock.unlock() }
        if let handle {
            lm_history_close(handle)
            self.handle = nil
        }
    }

    func insertHostSample(_ row: LMHostHistoryRow) throws {
        var row = row
        try withHandle { handle in
            let code = lm_history_insert_host_sample(handle, &row)
            if code != 0 { throw HistoryStoreError.operationFailed(code) }
        }
    }

    func insertRequest(_ row: LMRequestHistoryRow) throws {
        var row = row
        try withHandle { handle in
            let code = lm_history_insert_request(handle, &row)
            if code != 0 { throw HistoryStoreError.operationFailed(code) }
        }
    }

    func insertProcessSamples(_ rows: [LMProcessHistoryRow]) throws {
        guard !rows.isEmpty else { return }
        try withHandle { handle in
            let code = rows.withUnsafeBufferPointer { buffer in
                lm_history_insert_process_samples(handle, buffer.baseAddress, UInt32(buffer.count))
            }
            if code != 0 { throw HistoryStoreError.operationFailed(code) }
        }
    }

    func insertMarker(_ row: LMMarkerRow) throws {
        var row = row
        try withHandle { handle in
            let code = lm_history_insert_marker(handle, &row)
            if code != 0 { throw HistoryStoreError.operationFailed(code) }
        }
    }

    func insertRollups(_ rows: [LMRollupRow]) throws {
        guard !rows.isEmpty else { return }
        try withHandle { handle in
            let code = rows.withUnsafeBufferPointer { buffer in
                lm_history_insert_rollups(handle, buffer.baseAddress, UInt32(buffer.count))
            }
            if code != 0 { throw HistoryStoreError.operationFailed(code) }
        }
    }

    func recordGap(tsUtc: Double, tsMono: Double, reason: String) throws {
        try withHandle { handle in
            let code = reason.withCString { pointer in
                lm_history_record_gap(handle, tsUtc, tsMono, pointer)
            }
            if code != 0 { throw HistoryStoreError.operationFailed(code) }
        }
    }

    func updateConfig(_ config: HistoryConfig) throws {
        var configC = config.toC()
        try withHandle { handle in
            let code = lm_history_update_config(handle, &configC)
            if code != 0 { throw HistoryStoreError.operationFailed(code) }
        }
    }

    func rollup(now: Date = .now) throws {
        try withHandle { handle in
            let code = lm_history_rollup(handle, now.timeIntervalSince1970)
            if code != 0 { throw HistoryStoreError.operationFailed(code) }
        }
    }

    func prune(now: Date = .now) throws {
        try withHandle { handle in
            let code = lm_history_prune(handle, now.timeIntervalSince1970)
            if code != 0 { throw HistoryStoreError.operationFailed(code) }
        }
    }

    func deleteAll() throws {
        try withHandle { handle in
            let code = lm_history_delete_all(handle)
            if code != 0 { throw HistoryStoreError.operationFailed(code) }
        }
    }

    func stats() -> HistoryStats? {
        lock.lock()
        defer { lock.unlock() }
        guard let handle else { return nil }
        var stats = LMHistoryStats()
        guard lm_history_stats(handle, &stats) == 0 else { return nil }
        return HistoryStats(
            databaseBytes: stats.database_bytes,
            walBytes: stats.wal_bytes,
            hostSamples: stats.host_samples,
            requests: stats.requests,
            processSamples: stats.process_samples,
            markers: stats.markers,
            rollups: stats.rollups,
            currentSessionID: stats.current_session_id,
            lastError: historyCString(stats.last_error)
        )
    }

    func timeline(start: Date, end: Date, maxPoints: Int = 2000) throws -> TimelineData {
        let data = try queryJSON { handle, buffer, capacity, length in
            lm_history_query_timeline(handle, start.timeIntervalSince1970,
                                      end.timeIntervalSince1970, UInt32(maxPoints),
                                      buffer, capacity, length)
        }
        let decoder = JSONDecoder()
        decoder.keyDecodingStrategy = .convertFromSnakeCase
        do {
            return try decoder.decode(TimelineData.self, from: data)
        } catch {
            throw HistoryStoreError.decodingFailed
        }
    }

    func export(start: Date, end: Date, includeProcessNames: Bool,
                includeModelIDs: Bool) throws -> Data {
        try queryJSON { handle, buffer, capacity, length in
            lm_history_export(handle, start.timeIntervalSince1970, end.timeIntervalSince1970,
                              includeProcessNames ? 1 : 0, includeModelIDs ? 1 : 0,
                              buffer, capacity, length)
        }
    }

    func processes(start: Date, end: Date, limit: Int = 50) throws -> [TimelineProcess] {
        let data = try queryJSON { handle, buffer, capacity, length in
            lm_history_query_processes(handle, start.timeIntervalSince1970,
                                       end.timeIntervalSince1970, UInt32(limit),
                                       buffer, capacity, length)
        }
        let decoder = JSONDecoder()
        decoder.keyDecodingStrategy = .convertFromSnakeCase
        do {
            return try decoder.decode(TimelineProcessResponse.self, from: data).processes
        } catch {
            throw HistoryStoreError.decodingFailed
        }
    }

    private func withHandle(_ body: (UnsafeMutableRawPointer) throws -> Void) throws {
        lock.lock()
        defer { lock.unlock() }
        guard let handle else { throw HistoryStoreError.operationFailed(-1) }
        try body(handle)
    }

    private func queryJSON(_ call: (UnsafeMutableRawPointer, UnsafeMutablePointer<CChar>?,
                                    Int, UnsafeMutablePointer<Int>) -> Int32) throws -> Data {
        lock.lock()
        defer { lock.unlock() }
        guard let handle else { throw HistoryStoreError.operationFailed(-1) }
        var length = 0
        var status = call(handle, nil, 0, &length)
        if status == 0 { return Data() }
        guard status == 1 else { throw HistoryStoreError.operationFailed(status) }
        for _ in 0..<4 {
            var buffer = [CChar](repeating: 0, count: length + 1)
            status = buffer.withUnsafeMutableBufferPointer { pointer in
                call(handle, pointer.baseAddress, pointer.count, &length)
            }
            if status == 0 { return Data(bytes: buffer, count: length) }
            if status != 1 { throw HistoryStoreError.operationFailed(status) }
        }
        throw HistoryStoreError.bufferTooSmall
    }
}

func setCString<T>(_ tuple: inout T, _ value: String) {
    withUnsafeMutableBytes(of: &tuple) { raw in
        let buffer = raw.bindMemory(to: CChar.self)
        guard !buffer.isEmpty else { return }
        let bytes = Array(value.utf8.prefix(buffer.count - 1))
        for (index, byte) in bytes.enumerated() {
            buffer[index] = CChar(bitPattern: byte)
        }
        buffer[bytes.count] = 0
    }
}

func historyCString<T>(_ tuple: T) -> String {
    withUnsafeBytes(of: tuple) { raw in
        let bytes = raw.bindMemory(to: CChar.self)
        let end = bytes.firstIndex(of: 0) ?? bytes.count
        let utf8 = bytes[..<end].map { UInt8(bitPattern: $0) }
        return String(decoding: utf8, as: UTF8.self)
    }
}

struct TimelineData: Decodable, Sendable {
    let startUtc: Double
    let endUtc: Double
    let generatedAtUtc: Double
    let host: [TimelineHostPoint]
    let requests: [TimelineRequest]
    let markers: [TimelineMarker]
    let modelRollups: [ModelTokenRollup]
    let diagnoses: [TimelineDiagnosis]
    let processes: [TimelineProcess]
}

struct TimelineHostPoint: Decodable, Identifiable, Sendable {
    let tsUtc: Double
    let cpuPercent: Double?
    let cpuMax: Double?
    let memoryPressure: Int?
    let compressedBytes: Int64?
    let swapUsedBytes: Int64?
    let swapInBps: Double?
    let swapOutBps: Double?
    let diskAvailableBytes: Int64?
    let diskUsedBytes: Int64?
    let diskReadBps: Double?
    let diskWriteBps: Double?
    let netPhysicalRxBps: Double?
    let netPhysicalTxBps: Double?
    let netVirtualRxBps: Double?
    let netVirtualTxBps: Double?
    let thermalState: Int?
    let gap: Bool

    var id: Double { tsUtc }
    var date: Date { Date(timeIntervalSince1970: tsUtc) }
}

struct TimelineRequest: Decodable, Identifiable, Sendable {
    let requestId: String
    let runtimeInstanceId: String?
    let modelId: String
    let startedAtUtc: Double?
    let finishedAtUtc: Double?
    let receivedAtUtc: Double?
    let status: String?
    let finishReason: String?
    let promptTokens: Int?
    let reusedTokens: Int?
    let actualPrefillTokens: Int?
    let generatedTokens: Int?
    let decodeRate: Double?
    let durationMs: Double?
    let timeToFirstTokenMs: Double?
    let queueMs: Double?
    let prefillMs: Double?
    let decodeMs: Double?
    let prefillTokensPerSecond: Double?
    let tokensPerSecond: Double?
    let contextUsed: Int?
    let memoryUsedBytes: Int64?
    let memoryPeakBytes: Int64?
    let cacheBytes: Int64?
    let cacheBackend: String?
    let alignmentUncertaintyMs: Double?

    var id: String { requestId }
    var startDate: Date? { startedAtUtc.map { Date(timeIntervalSince1970: $0) } }
    var endDate: Date? { finishedAtUtc.map { Date(timeIntervalSince1970: $0) } }
    var statusSort: String { status ?? "" }
    var finishReasonSort: String { finishReason ?? "" }
    var promptTokensSort: Int { promptTokens ?? -1 }
    var reusedTokensSort: Int { reusedTokens ?? -1 }
    var generatedTokensSort: Int { generatedTokens ?? -1 }
    var decodeRateSort: Double { decodeRate ?? -1 }
    var ttftSort: Double { timeToFirstTokenMs ?? -1 }
    var queueSort: Double { queueMs ?? -1 }
    var durationSort: Double { durationMs ?? -1 }
}

struct TimelineMarker: Decodable, Identifiable, Sendable {
    let tsUtc: Double
    let kind: String
    let label: String?
    let requestId: String?
    let severity: Int

    var id: String { "\(tsUtc)-\(kind)-\(requestId ?? "")-\(label ?? "")" }
    var date: Date { Date(timeIntervalSince1970: tsUtc) }
}

struct ModelTokenRollup: Decodable, Identifiable, Sendable {
    let modelId: String
    let requestCount: Int
    let completedCount: Int
    let cancelledCount: Int
    let failedCount: Int
    let promptTokens: Int
    let reusedTokens: Int
    let generatedTokens: Int
    let actualPrefillTokens: Int
    let prefillTokensPerSecond: Double?
    let decodeTokensPerSecond: Double?
    let promptSamples: Int
    let generatedSamples: Int
    let prefillSamples: Int
    let decodeSamples: Int

    var id: String { modelId }
    var prefillSort: Double { prefillTokensPerSecond ?? -1 }
    var decodeSort: Double { decodeTokensPerSecond ?? -1 }
}

struct TimelineDiagnosis: Decodable, Identifiable, Sendable {
    let id: String
    let title: String
    let summary: String
    let windowStartUtc: Double
    let windowEndUtc: Double
    let source: String
    let contributingRows: [String]
    let experiment: String
    let relationship: String
    let coverage: String
}

struct TimelineProcess: Decodable, Identifiable, Sendable {
    let pid: Int
    let startTimeUs: Int64
    let name: String
    let group: String?
    let attribution: String?
    let maxCpuPercent: Double?
    let maxFootprintBytes: Int64?
    let diskReadBps: Double
    let diskWriteBps: Double
    let samples: Int

    var id: String { "\(pid)-\(startTimeUs)" }
    var groupSort: String { group ?? "" }
    var cpuSort: Double { maxCpuPercent ?? -1 }
    var footprintSort: Int64 { maxFootprintBytes ?? -1 }
}

struct TimelineProcessResponse: Decodable, Sendable {
    let processes: [TimelineProcess]
}

enum ProcessHistorySelector {
    static func topContributors(_ rows: [ProcessRow], limit: Int = 8) -> [ProcessRow] {
        let sorted = rows.sorted { lhs, rhs in
            let leftCPU = lhs.cpuPercent ?? -1
            let rightCPU = rhs.cpuPercent ?? -1
            if leftCPU != rightCPU { return leftCPU > rightCPU }
            let leftFootprint = lhs.footprintBytes ?? 0
            let rightFootprint = rhs.footprintBytes ?? 0
            if leftFootprint != rightFootprint { return leftFootprint > rightFootprint }
            let leftDisk = (lhs.diskReadRate ?? 0) + (lhs.diskWriteRate ?? 0)
            let rightDisk = (rhs.diskReadRate ?? 0) + (rhs.diskWriteRate ?? 0)
            return leftDisk > rightDisk
        }
        return Array(sorted.prefix(max(1, limit)))
    }
}

@MainActor @Observable
final class HistorySettings {
    private static let rawKey = "LocalMonitor.History.RawRetentionHours"
    private static let oneMinKey = "LocalMonitor.History.Rollup1mRetentionDays"
    private static let fiveMinKey = "LocalMonitor.History.Rollup5mRetentionDays"
    private static let requestKey = "LocalMonitor.History.RequestRetentionDays"
    private static let maxKey = "LocalMonitor.History.MaxDatabaseMiB"
    private static let namesKey = "LocalMonitor.History.StoreProcessNames"

    var rawRetentionHours: Double { didSet { persist() } }
    var rollup1mRetentionDays: Double { didSet { persist() } }
    var rollup5mRetentionDays: Double { didSet { persist() } }
    var requestRetentionDays: Double { didSet { persist() } }
    var maxDatabaseMiB: Int { didSet { persist() } }
    var storeProcessNames: Bool { didSet { persist() } }
    private(set) var revision = 0
    private var loading = true

    init() {
        let defaults = UserDefaults.standard
        rawRetentionHours = defaults.object(forKey: Self.rawKey) as? Double ?? 24
        rollup1mRetentionDays = defaults.object(forKey: Self.oneMinKey) as? Double ?? 7
        rollup5mRetentionDays = defaults.object(forKey: Self.fiveMinKey) as? Double ?? 30
        requestRetentionDays = defaults.object(forKey: Self.requestKey) as? Double ?? 7
        maxDatabaseMiB = defaults.object(forKey: Self.maxKey) as? Int ?? 100
        storeProcessNames = defaults.object(forKey: Self.namesKey) as? Bool ?? true
        loading = false
    }

    var config: HistoryConfig {
        HistoryConfig(
            rawRetentionHours: max(1, rawRetentionHours),
            rollup1mRetentionDays: max(1, rollup1mRetentionDays),
            rollup5mRetentionDays: max(1, rollup5mRetentionDays),
            requestRetentionDays: max(1, requestRetentionDays),
            maxDatabaseBytes: UInt64(max(1, maxDatabaseMiB)) * 1024 * 1024,
            storeProcessNames: storeProcessNames
        )
    }

    private func persist() {
        guard !loading else { return }
        let defaults = UserDefaults.standard
        defaults.set(rawRetentionHours, forKey: Self.rawKey)
        defaults.set(rollup1mRetentionDays, forKey: Self.oneMinKey)
        defaults.set(rollup5mRetentionDays, forKey: Self.fiveMinKey)
        defaults.set(requestRetentionDays, forKey: Self.requestKey)
        defaults.set(maxDatabaseMiB, forKey: Self.maxKey)
        defaults.set(storeProcessNames, forKey: Self.namesKey)
        revision += 1
    }
}

