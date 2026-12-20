import Foundation
import HostCollector

private func cString<T>(_ value: T) -> String {
    withUnsafeBytes(of: value) { raw in
        let bytes = raw.bindMemory(to: CChar.self)
        let end = bytes.firstIndex(of: 0) ?? bytes.count
        let utf8 = bytes[..<end].map { UInt8(bitPattern: $0) }
        return String(decoding: utf8, as: UTF8.self)
    }
}

private func readProcesses() -> [[String: Any]] {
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
            [
                "pid": sample.pid,
                "ppid": sample.ppid,
                "start_time_us": sample.start_time_us,
                "cpu_time_ns": sample.cpu_time_ns,
                "footprint_bytes": sample.footprint_bytes,
                "resident_bytes": sample.resident_bytes,
                "disk_read_bytes": sample.disk_read_bytes,
                "disk_write_bytes": sample.disk_write_bytes,
                "cpu_available": sample.cpu_available != 0,
                "memory_available": sample.memory_available != 0,
                "disk_io_available": sample.disk_io_available != 0,
                "name": cString(sample.name),
                "path": cString(sample.path),
            ]
        }
    }
}

private func readDisk() -> [String: Any] {
    let url = URL(fileURLWithPath: "/")
    let keys: Set<URLResourceKey> = [
        .volumeNameKey,
        .volumeTotalCapacityKey,
        .volumeAvailableCapacityKey,
        .volumeAvailableCapacityForImportantUsageKey,
        .volumeIsInternalKey,
    ]
    guard let values = try? url.resourceValues(forKeys: keys) else {
        return ["available": false]
    }
    var result: [String: Any] = ["available": true]
    if let name = values.volumeName { result["volume_name"] = name }
    if let total = values.volumeTotalCapacity { result["total_bytes"] = total }
    if let available = values.volumeAvailableCapacity { result["available_bytes"] = available }
    if let important = values.volumeAvailableCapacityForImportantUsage {
        result["important_available_bytes"] = important
    }
    if let internalVolume = values.volumeIsInternal { result["is_internal"] = internalVolume }
    return result
}

var host = lm_read_host()
if CommandLine.arguments.contains("--sample") {
    Thread.sleep(forTimeInterval: 1.0)
    host = lm_read_host()
}
let payload: [String: Any] = [
    "host": [
        "cpu_busy_ticks": host.cpu_busy_ticks,
        "cpu_idle_ticks": host.cpu_idle_ticks,
        "wired_bytes": host.wired_bytes,
        "compressed_bytes": host.compressed_bytes,
        "app_bytes": host.app_bytes,
        "cached_bytes": host.cached_bytes,
        "memory_used_bytes": host.memory_used_bytes,
        "swap_used_bytes": host.swap_used_bytes,
        "swap_total_bytes": host.swap_total_bytes,
        "swap_free_bytes": host.swap_free_bytes,
        "swap_in_pages": host.swap_in_pages,
        "swap_out_pages": host.swap_out_pages,
        "page_size": host.page_size,
        "net_physical_rx_bytes": host.net_physical_rx_bytes,
        "net_physical_tx_bytes": host.net_physical_tx_bytes,
        "net_virtual_rx_bytes": host.net_virtual_rx_bytes,
        "net_virtual_tx_bytes": host.net_virtual_tx_bytes,
        "gpu_utilization_percent": host.gpu_utilization_percent,
        "gpu_allocated_bytes": host.gpu_allocated_bytes,
        "gpu_in_use_bytes": host.gpu_in_use_bytes,
        "gpu_available": host.gpu_available,
        "soc_power_watts": host.soc_power_watts,
        "cpu_power_watts": host.cpu_power_watts,
        "gpu_power_watts": host.gpu_power_watts,
        "ane_power_watts": host.ane_power_watts,
        "dram_power_watts": host.dram_power_watts,
        "memory_bandwidth_gbps": host.memory_bandwidth_gbps,
        "gpu_bandwidth_gbps": host.gpu_bandwidth_gbps,
        "power_available": host.power_available,
        "bandwidth_available": host.bandwidth_available,
        "memory_pressure_level": host.memory_pressure_level,
        "cpu_available": host.cpu_available,
        "memory_available": host.memory_available,
        "swap_available": host.swap_available,
        "swap_activity_available": host.swap_activity_available,
        "network_available": host.network_available,
        "memory_pressure_available": host.memory_pressure_available,
    ],
    "disk": readDisk(),
    "processes": readProcesses(),
]
let data = try JSONSerialization.data(withJSONObject: payload,
                                      options: [.prettyPrinted, .sortedKeys])
FileHandle.standardOutput.write(data)
FileHandle.standardOutput.write(Data("\n".utf8))
