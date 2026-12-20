import Foundation
import HostCollector

enum MemoryPressureState: String, Sendable, Equatable {
    case unknown = "Unknown"
    case normal = "Normal"
    case warning = "Warning"
    case critical = "Critical"

    init(level: Int32) {
        switch level {
        case 1: self = .normal
        case 2: self = .warning
        case 4: self = .critical
        default: self = .unknown
        }
    }

    var level: Int32 {
        switch self {
        case .normal: 1
        case .warning: 2
        case .critical: 4
        case .unknown: 0
        }
    }
}

struct DiskCapacity: Sendable, Equatable {
    let volumeName: String?
    let totalBytes: Int64?
    let availableBytes: Int64?
    let importantAvailableBytes: Int64?
    let isInternal: Bool?
    let updatedAt: Date?

    static let empty = DiskCapacity(volumeName: nil, totalBytes: nil, availableBytes: nil,
                                    importantAvailableBytes: nil, isInternal: nil,
                                    updatedAt: nil)

    var usedBytes: Int64? {
        guard let totalBytes, let availableBytes else { return nil }
        return max(0, totalBytes - availableBytes)
    }

    var usedFraction: Double? {
        guard let totalBytes, totalBytes > 0, let usedBytes else { return nil }
        return Double(usedBytes) / Double(totalBytes)
    }
}

enum DiskCapacityReader {
    static func read(path: String = "/") -> DiskCapacity {
        let url = URL(fileURLWithPath: path)
        let keys: Set<URLResourceKey> = [
            .volumeNameKey,
            .volumeTotalCapacityKey,
            .volumeAvailableCapacityKey,
            .volumeAvailableCapacityForImportantUsageKey,
            .volumeIsInternalKey,
        ]
        guard let values = try? url.resourceValues(forKeys: keys) else {
            return DiskCapacity(volumeName: nil, totalBytes: nil, availableBytes: nil,
                                importantAvailableBytes: nil, isInternal: nil,
                                updatedAt: .now)
        }
        return DiskCapacity(
            volumeName: values.volumeName,
            totalBytes: values.volumeTotalCapacity.map(Int64.init),
            availableBytes: values.volumeAvailableCapacity.map(Int64.init),
            importantAvailableBytes: values.volumeAvailableCapacityForImportantUsage,
            isInternal: values.volumeIsInternal,
            updatedAt: .now
        )
    }
}

struct HostRates: Sendable, Equatable {
    let swapInBytesPerSecond: Double?
    let swapOutBytesPerSecond: Double?
    let physicalRxBytesPerSecond: Double?
    let physicalTxBytesPerSecond: Double?
    let virtualRxBytesPerSecond: Double?
    let virtualTxBytesPerSecond: Double?
    let elapsedSeconds: Double?
    let isGap: Bool

    static let empty = HostRates(
        swapInBytesPerSecond: nil, swapOutBytesPerSecond: nil,
        physicalRxBytesPerSecond: nil, physicalTxBytesPerSecond: nil,
        virtualRxBytesPerSecond: nil, virtualTxBytesPerSecond: nil,
        elapsedSeconds: nil, isGap: false
    )
}

enum HostRateCalculator {
    static let maxGapSeconds: TimeInterval = 2.5

    static func rates(previous: LMHostSnapshot?, current: LMHostSnapshot,
                      elapsed: TimeInterval?) -> HostRates {
        guard let previous, let elapsed, elapsed > 0, elapsed <= maxGapSeconds else {
            let isGap = previous != nil && (elapsed ?? 0) > maxGapSeconds
            return HostRates(
                swapInBytesPerSecond: nil, swapOutBytesPerSecond: nil,
                physicalRxBytesPerSecond: nil, physicalTxBytesPerSecond: nil,
                virtualRxBytesPerSecond: nil, virtualTxBytesPerSecond: nil,
                elapsedSeconds: elapsed, isGap: isGap
            )
        }
        func rate(_ previousValue: UInt64, _ currentValue: UInt64) -> Double? {
            let value = lm_counter_rate(previousValue, currentValue, elapsed, maxGapSeconds)
            return value >= 0 ? value : nil
        }
        let pageSize = Double(current.page_size)
        let swapAvailable = current.swap_activity_available
            && previous.swap_activity_available && pageSize > 0
        let swapIn = swapAvailable
            ? rate(previous.swap_in_pages, current.swap_in_pages).map { $0 * pageSize }
            : nil
        let swapOut = swapAvailable
            ? rate(previous.swap_out_pages, current.swap_out_pages).map { $0 * pageSize }
            : nil
        let networkAvailable = current.network_available && previous.network_available
        return HostRates(
            swapInBytesPerSecond: swapIn,
            swapOutBytesPerSecond: swapOut,
            physicalRxBytesPerSecond: networkAvailable
                ? rate(previous.net_physical_rx_bytes, current.net_physical_rx_bytes) : nil,
            physicalTxBytesPerSecond: networkAvailable
                ? rate(previous.net_physical_tx_bytes, current.net_physical_tx_bytes) : nil,
            virtualRxBytesPerSecond: networkAvailable
                ? rate(previous.net_virtual_rx_bytes, current.net_virtual_rx_bytes) : nil,
            virtualTxBytesPerSecond: networkAvailable
                ? rate(previous.net_virtual_tx_bytes, current.net_virtual_tx_bytes) : nil,
            elapsedSeconds: elapsed,
            isGap: false
        )
    }
}

struct ProcessIdentity: Hashable, Sendable {
    let pid: UInt32
    let startTimeUS: UInt64
}

struct ProcessReading: Sendable, Equatable {
    let identity: ProcessIdentity
    let ppid: UInt32
    let name: String
    let path: String
    let cpuTimeNs: UInt64
    let footprintBytes: UInt64
    let residentBytes: UInt64
    let diskReadBytes: UInt64
    let diskWriteBytes: UInt64
    let cpuAvailable: Bool
    let memoryAvailable: Bool
    let diskIOAvailable: Bool
}

enum ProcessGroup: String, CaseIterable, Sendable, Identifiable, Hashable {
    case localAI = "Local AI workers"
    case editor = "Editors and helpers"
    case other = "Other"

    var id: Self { self }

    var sortOrder: Int {
        switch self {
        case .localAI: 0
        case .editor: 1
        case .other: 2
        }
    }
}

struct ProcessRow: Identifiable, Sendable, Equatable {
    let identity: ProcessIdentity
    let pid: UInt32
    let ppid: UInt32
    let name: String
    let path: String
    let group: ProcessGroup
    let attribution: String
    let cpuPercent: Double?
    let footprintBytes: UInt64?
    let residentBytes: UInt64?
    let diskReadRate: Double?
    let diskWriteRate: Double?
    let cpuAvailable: Bool
    let memoryAvailable: Bool
    let diskIOAvailable: Bool

    var id: ProcessIdentity { identity }

    var cpuSortValue: Double { cpuPercent ?? -1 }
    var footprintSortValue: UInt64 { footprintBytes ?? 0 }
    var diskReadSortValue: Double { diskReadRate ?? -1 }
    var diskWriteSortValue: Double { diskWriteRate ?? -1 }
}

enum ProcessGrouper {
    struct Classification: Sendable, Equatable {
        let group: ProcessGroup
        let attribution: String
    }

    private static let localAIPatterns = [
        "mlx-one", "mlx_one", "mlx-lm", "mlx_lm", "ollama", "llama-server",
        "llama.cpp", "llama-cli", "vllm", "text-generation-launcher", "lm studio",
        "lmstudio", "jan", "gpt4all", "localai", "koboldcpp", "comfyui", "mflux",
        "whisper.cpp", "whisper-server", "stable-diffusion", "a1111", "webui",
    ]
    private static let localAIPathPatterns = [
        "/mlx-one/", "/mlx_one/", "/venvs/mlx/", "/ollama/", "/lm studio/",
        "/lmstudio/", "/jan/", "/gpt4all/", "/localai/", "/comfyui/", "/mflux/",
    ]
    private static let editorPatterns = [
        "code helper", "cursor helper", "electron", "language_server", "rust-analyzer",
        "clangd", "pyright", "pylance", "gopls", "typescript-language-server", "eslint",
        "prettier", "sourcekit-lsp", "swift-frontend", "xcodebuild", "sourcekitservice",
        "jdtls", "kotlin-language-server", "yaml-language-server", "json-language-server",
        "esbuild", "tsserver", "visual studio code", "vscode", "cursor", "zed",
        "windsurf", "xcode", "android studio", "idea", "pycharm", "webstorm", "goland",
        "clion", "rubymine", "phpstorm", "rider", "fleet",
    ]
    private static let editorPathPatterns = [
        "/visual studio code.app/", "/cursor.app/", "/zed.app/", "/windsurf.app/",
        "/xcode.app/", "/android studio.app/", "/jetbrains/",
    ]

    static func classify(_ reading: ProcessReading, parentName: String?) -> Classification {
        let name = reading.name.lowercased()
        let path = reading.path.lowercased()
        if matches(name, patterns: localAIPatterns) {
            return Classification(group: .localAI, attribution: "name match")
        }
        if matches(path, patterns: localAIPathPatterns) {
            return Classification(group: .localAI, attribution: "path match")
        }
        if matches(name, patterns: editorPatterns) {
            return Classification(group: .editor, attribution: "name match")
        }
        if matches(path, patterns: editorPathPatterns) {
            return Classification(group: .editor, attribution: "path match")
        }
        if let parentName {
            let parent = parentName.lowercased()
            if matches(parent, patterns: localAIPatterns) {
                return Classification(group: .localAI, attribution: "parent match")
            }
            if matches(parent, patterns: editorPatterns) {
                return Classification(group: .editor, attribution: "parent match")
            }
        }
        return Classification(group: .other, attribution: "unclassified")
    }

    private static func matches(_ value: String, patterns: [String]) -> Bool {
        for pattern in patterns {
            if pattern.count <= 3 {
                if value == pattern || value.hasPrefix(pattern + " ") || value.hasPrefix(pattern + "-") {
                    return true
                }
            } else if value.contains(pattern) {
                return true
            }
        }
        return false
    }
}

enum ProcessRateCalculator {
    static let maxGapSeconds: TimeInterval = 2.5

    static func rows(previous: [UInt32: ProcessReading], current: [ProcessReading],
                     elapsed: TimeInterval?, maxGap: TimeInterval = maxGapSeconds) -> [ProcessRow] {
        let parentNames = Dictionary(uniqueKeysWithValues: current.map { ($0.identity.pid, $0.name) })
        let elapsedValid = elapsed.map { $0 > 0 && $0 <= maxGap } ?? false
        return current.map { reading in
            let prior = previous[reading.identity.pid]
            let sameIdentity = prior?.identity == reading.identity
            let cpu: Double?
            if sameIdentity, elapsedValid, reading.cpuAvailable, let prior, prior.cpuAvailable {
                let value = lm_process_cpu_percent(
                    prior.identity.pid, prior.identity.startTimeUS, prior.cpuTimeNs,
                    reading.identity.pid, reading.identity.startTimeUS, reading.cpuTimeNs,
                    elapsed ?? 0, maxGap)
                cpu = value >= 0 ? value : nil
            } else {
                cpu = nil
            }
            let readRate: Double?
            let writeRate: Double?
            if sameIdentity, elapsedValid, reading.diskIOAvailable, let prior, prior.diskIOAvailable {
                let read = lm_process_io_rate(
                    prior.identity.pid, prior.identity.startTimeUS, prior.diskReadBytes,
                    reading.identity.pid, reading.identity.startTimeUS, reading.diskReadBytes,
                    elapsed ?? 0, maxGap)
                let write = lm_process_io_rate(
                    prior.identity.pid, prior.identity.startTimeUS, prior.diskWriteBytes,
                    reading.identity.pid, reading.identity.startTimeUS, reading.diskWriteBytes,
                    elapsed ?? 0, maxGap)
                readRate = read >= 0 ? read : nil
                writeRate = write >= 0 ? write : nil
            } else {
                readRate = nil
                writeRate = nil
            }
            let classification = ProcessGrouper.classify(reading, parentName: parentNames[reading.ppid])
            return ProcessRow(
                identity: reading.identity,
                pid: reading.identity.pid,
                ppid: reading.ppid,
                name: reading.name,
                path: reading.path,
                group: classification.group,
                attribution: classification.attribution,
                cpuPercent: cpu,
                footprintBytes: reading.memoryAvailable ? reading.footprintBytes : nil,
                residentBytes: reading.memoryAvailable ? reading.residentBytes : nil,
                diskReadRate: readRate,
                diskWriteRate: writeRate,
                cpuAvailable: reading.cpuAvailable,
                memoryAvailable: reading.memoryAvailable,
                diskIOAvailable: reading.diskIOAvailable
            )
        }
    }
}

struct ProcessSampler: Sendable {
    private var previous: [UInt32: ProcessReading] = [:]
    private var lastSampleTime: ContinuousClock.Instant?

    mutating func reset() {
        previous.removeAll()
        lastSampleTime = nil
    }

    mutating func sample(now: ContinuousClock.Instant? = nil) -> [ProcessRow] {
        let current = now ?? ContinuousClock().now
        let readings = Self.readReadings()
        let elapsed: TimeInterval?
        if let lastSampleTime {
            let duration = current - lastSampleTime
            elapsed = Double(duration.components.seconds)
                + Double(duration.components.attoseconds) / 1e18
        } else {
            elapsed = nil
        }
        let rows = ProcessRateCalculator.rows(previous: previous, current: readings,
                                              elapsed: elapsed)
        previous = Dictionary(uniqueKeysWithValues: readings.map { ($0.identity.pid, $0) })
        lastSampleTime = current
        return rows
    }

    static func readReadings() -> [ProcessReading] {
        var capacity: UInt32 = 2048
        while true {
            var buffer = [LMProcessSample](repeating: LMProcessSample(), count: Int(capacity))
            var count: UInt32 = 0
            var total: UInt32 = 0
            let result = buffer.withUnsafeMutableBufferPointer { pointer in
                lm_read_processes(pointer.baseAddress, capacity, &count, &total)
            }
            if result == 1 && total > capacity {
                capacity = total + 64
                continue
            }
            guard result == 0 || result == 1 else { return [] }
            return buffer.prefix(Int(count)).map { sample in
                ProcessReading(
                    identity: ProcessIdentity(pid: sample.pid, startTimeUS: sample.start_time_us),
                    ppid: sample.ppid,
                    name: cString(sample.name),
                    path: cString(sample.path),
                    cpuTimeNs: sample.cpu_time_ns,
                    footprintBytes: sample.footprint_bytes,
                    residentBytes: sample.resident_bytes,
                    diskReadBytes: sample.disk_read_bytes,
                    diskWriteBytes: sample.disk_write_bytes,
                    cpuAvailable: sample.cpu_available != 0,
                    memoryAvailable: sample.memory_available != 0,
                    diskIOAvailable: sample.disk_io_available != 0
                )
            }
        }
    }
}

private func cString<T>(_ value: T) -> String {
    withUnsafeBytes(of: value) { raw in
        let bytes = raw.bindMemory(to: CChar.self)
        let end = bytes.firstIndex(of: 0) ?? bytes.count
        let utf8 = bytes[..<end].map { UInt8(bitPattern: $0) }
        return String(decoding: utf8, as: UTF8.self)
    }
}
