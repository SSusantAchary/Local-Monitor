import SwiftUI

struct HardwareView: View {
    let monitor: Monitor

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                PageHeader("Hardware", subtitle: "System-only monitoring independent of any runtime") {
                    StatusChip(label: "System measured", color: LMTheme.inference, icon: "checkmark.circle")
                }
                deviceCard
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 180), spacing: 12)], spacing: 12) {
                    MetricCard(title: "CPU", value: LMFormat.percent(monitor.cpuHistory.last?.percent),
                               detail: "Across all cores", icon: "cpu", accent: LMTheme.inference)
                    MetricCard(title: "GPU activity", value: gpuLabel,
                               detail: gpuDetail, icon: "cpu.fill", accent: LMTheme.memory)
                    MetricCard(title: "SoC power", value: powerLabel,
                               detail: powerDetail, icon: "bolt.fill", accent: LMTheme.thermal)
                    MetricCard(title: "Memory bandwidth", value: bandwidthLabel,
                               detail: bandwidthDetail, icon: "arrow.left.arrow.right", accent: LMTheme.thermal)
                    MetricCard(title: "Memory used", value: LMFormat.bytes(monitor.snapshot?.memory_used_bytes),
                               detail: "App + wired + compressed", icon: "memorychip", accent: LMTheme.memory)
                    MetricCard(title: "Memory pressure", value: pressureLabel,
                               detail: "macOS pressure state", icon: "gauge.medium", accent: pressureColor)
                    MetricCard(title: "Swap used", value: LMFormat.bytes(monitor.snapshot?.swap_used_bytes),
                               detail: "of \(LMFormat.bytes(monitor.snapshot?.swap_total_bytes))", icon: "arrow.left.arrow.right", accent: LMTheme.compute)
                    MetricCard(title: "Thermal state", value: thermalLabel,
                               detail: "Reported by macOS", icon: "thermometer.medium", accent: LMTheme.thermal)
                    MetricCard(title: "Disk available", value: LMFormat.bytes(monitor.diskCapacity.availableBytes),
                               detail: "of \(LMFormat.bytes(monitor.diskCapacity.totalBytes))", icon: "internaldrive", accent: LMTheme.memory)
                    MetricCard(title: "Network physical", value: LMFormat.rate(monitor.hostRates.physicalRxBytesPerSecond),
                               detail: "RX · TX \(LMFormat.rate(monitor.hostRates.physicalTxBytesPerSecond))", icon: "network", accent: LMTheme.inference)
                }
                activityCard
                ProcessesView(monitor: monitor, showHeader: false)
                Text("Public-only mode · GPU activity comes from IOAccelerator; power and memory bandwidth come from IOReport when available.")
                    .font(.caption)
                    .foregroundStyle(LMTheme.secondary)
            }
            .padding(24)
            .frame(maxWidth: 1280)
            .frame(maxWidth: .infinity)
        }
    }

    private var deviceCard: some View {
        SectionCard("Device", trailing: "Local machine") {
            Grid(alignment: .leading, horizontalSpacing: 28, verticalSpacing: 8) {
                GridRow {
                    Text("Chip").foregroundStyle(LMTheme.secondary)
                    Text("CPU cores").foregroundStyle(LMTheme.secondary)
                    Text("Unified memory").foregroundStyle(LMTheme.secondary)
                    Text("OS").foregroundStyle(LMTheme.secondary)
                }
                .font(.caption)
                GridRow {
                    Text(monitor.deviceInfo.chip).font(.callout.weight(.semibold))
                    Text("\(monitor.deviceInfo.cores)").font(.callout.weight(.semibold)).monospacedDigit()
                    Text(LMFormat.bytes(monitor.deviceInfo.memoryBytes)).font(.callout.weight(.semibold)).monospacedDigit()
                    Text(monitor.deviceInfo.osVersion).font(.callout.weight(.semibold)).lineLimit(1)
                }
            }
        }
    }

    private var activityCard: some View {
        SectionCard("Hardware activity", trailing: "System-wide") {
            VStack(alignment: .leading, spacing: 10) {
                ProgressRow(label: "CPU", value: LMFormat.percent(monitor.cpuHistory.last?.percent),
                            fraction: monitor.cpuHistory.last?.percent.map { $0 / 100 }, color: LMTheme.inference)
                ProgressRow(label: "Memory pressure", value: pressureLabel,
                            fraction: pressureFraction, color: pressureColor)
                ProgressRow(label: "Disk used", value: diskUsedLabel,
                            fraction: monitor.diskCapacity.usedFraction, color: LMTheme.memory)
                ProgressRow(label: "Thermal state", value: thermalLabel,
                            fraction: thermalFraction, color: LMTheme.thermal)
                ProgressRow(label: "GPU activity", value: gpuLabel,
                            fraction: monitor.snapshot?.gpu_available == true
                                ? monitor.snapshot!.gpu_utilization_percent / 100 : nil,
                            color: LMTheme.memory)
                ProgressRow(label: "Power", value: powerLabel,
                            fraction: powerFraction, color: LMTheme.thermal)
                ProgressRow(label: "Bandwidth", value: bandwidthLabel,
                            fraction: bandwidthFraction, color: LMTheme.thermal)
            }
        }
    }

    private var gpuLabel: String {
        guard let snapshot = monitor.snapshot, snapshot.gpu_available else { return "—" }
        return snapshot.gpu_utilization_percent.formatted(.number.precision(.fractionLength(0))) + "%"
    }

    private var gpuDetail: String {
        guard let snapshot = monitor.snapshot, snapshot.gpu_available else {
            return "Unavailable in public-only mode"
        }
        return "IOAccelerator · \(LMFormat.bytes(snapshot.gpu_in_use_bytes)) in use"
    }

    private var powerLabel: String {
        guard let snapshot = monitor.snapshot, snapshot.power_available else { return "—" }
        return snapshot.soc_power_watts.formatted(.number.precision(.fractionLength(1))) + " W"
    }

    private var powerDetail: String {
        guard let snapshot = monitor.snapshot, snapshot.power_available else {
            return "Unavailable in public-only mode"
        }
        return "CPU \(snapshot.cpu_power_watts.formatted(.number.precision(.fractionLength(1)))) · GPU \(snapshot.gpu_power_watts.formatted(.number.precision(.fractionLength(1)))) · ANE \(snapshot.ane_power_watts.formatted(.number.precision(.fractionLength(1)))) · DRAM \(snapshot.dram_power_watts.formatted(.number.precision(.fractionLength(1))))"
    }

    private var bandwidthLabel: String {
        guard let snapshot = monitor.snapshot, snapshot.bandwidth_available else { return "—" }
        return snapshot.memory_bandwidth_gbps.formatted(.number.precision(.fractionLength(1))) + " GB/s"
    }

    private var bandwidthDetail: String {
        guard let snapshot = monitor.snapshot, snapshot.bandwidth_available else {
            return "Unavailable in public-only mode"
        }
        return "DRAM read + write · AMC Stats"
    }

    private var powerFraction: Double? {
        guard let snapshot = monitor.snapshot, snapshot.power_available else { return nil }
        let peak = monitor.deviceInfo.socPowerPeakWatts
        return peak > 0 ? min(1, snapshot.soc_power_watts / peak) : nil
    }

    private var bandwidthFraction: Double? {
        guard let snapshot = monitor.snapshot, snapshot.bandwidth_available,
              let peak = monitor.deviceInfo.memoryBandwidthPeakGBps, peak > 0 else { return nil }
        return min(1, snapshot.memory_bandwidth_gbps / peak)
    }

    private var pressureLabel: String {
        switch monitor.memoryPressureState {
        case .normal: "Normal"
        case .warning: "Warning"
        case .critical: "Critical"
        case .unknown: "Unknown"
        }
    }

    private var pressureColor: Color {
        switch monitor.memoryPressureState {
        case .normal: LMTheme.inference
        case .warning: LMTheme.thermal
        case .critical: LMTheme.critical
        case .unknown: LMTheme.secondary
        }
    }

    private var pressureFraction: Double? {
        switch monitor.memoryPressureState {
        case .normal: 0.25
        case .warning: 0.65
        case .critical: 1.0
        case .unknown: nil
        }
    }

    private var thermalLabel: String {
        switch monitor.thermalState {
        case .nominal: "Nominal"
        case .fair: "Fair"
        case .serious: "Serious"
        case .critical: "Critical"
        @unknown default: "Unknown"
        }
    }

    private var thermalFraction: Double? {
        switch monitor.thermalState {
        case .nominal: 0.1
        case .fair: 0.4
        case .serious: 0.75
        case .critical: 1.0
        @unknown default: nil
        }
    }

    private var diskUsedLabel: String {
        guard let fraction = monitor.diskCapacity.usedFraction else { return "—" }
        return fraction.formatted(.percent.precision(.fractionLength(0)))
    }
}
