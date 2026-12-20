import SwiftUI

struct OverviewView: View {
    let monitor: Monitor
    let workspace: WorkspaceMode
    let onOpenSettings: () -> Void
    let onOpenModels: () -> Void
    let onOpenRuntimes: () -> Void

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                PageHeader("Overview", subtitle: "Local inference health, memory and hardware at a glance") {
                    if workspace.isDemo {
                        IllustrativeChip()
                    }
                    StatusChip(label: monitor.isPaused ? "Paused" : "Monitoring",
                               color: monitor.isPaused ? LMTheme.thermal : LMTheme.inference,
                               icon: "circle.fill")
                    HeaderButton(title: "Configure", action: onOpenSettings)
                }
                if workspace.isDemo {
                    demoContent
                } else {
                    liveContent
                }
                footer
            }
            .padding(20)
            .frame(maxWidth: 1320)
            .frame(maxWidth: .infinity)
        }
    }

    private var footer: some View {
        HStack {
            Text("Local data only · no prompt or response content captured")
            Spacer()
            Text(workspace.isDemo ? "Sample UI · not a production reading" : "Live telemetry · local only")
        }
        .font(.system(size: 11))
        .foregroundStyle(LMTheme.secondary)
        .padding(.top, 2)
    }

    // MARK: - Demo workspace (design fixture)

    private var demoContent: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .top, spacing: 14) {
                demoHealthCard
                demoMemoryCard.frame(width: 360)
            }
            HStack(spacing: 12) {
                MetricCard(title: "Decode speed", value: "61.1", unit: "tok/s",
                           detail: "Qwen3-0.6B · Q8", accent: LMTheme.inference,
                           sparkline: DemoData.decodeSpark)
                MetricCard(title: "Time to first token", value: "155", unit: "ms",
                           detail: "Last completed request", accent: LMTheme.compute,
                           sparkline: DemoData.ttftSpark)
                MetricCard(title: "GPU activity", value: "82", unit: "%",
                           detail: "System-wide · measured", accent: LMTheme.memory,
                           sparkline: DemoData.gpuSpark)
                MetricCard(title: "SoC power", value: "13.4", unit: "W",
                           detail: "System-wide · optional", accent: LMTheme.thermal,
                           sparkline: DemoData.powerSpark)
            }
            HStack(alignment: .top, spacing: 16) {
                demoModelsCard
                demoHardwareCard.frame(width: 360)
            }
            demoDiagnosticCard
        }
    }

    private var demoHealthCard: some View {
        SectionCard("Inference health", trailing: "3 connected · 1 active") {
            HStack(alignment: .center, spacing: 18) {
                RingGauge(value: 82, color: LMTheme.inference, size: 84)
                VStack(alignment: .leading, spacing: 5) {
                    Text("Healthy · watch memory")
                        .font(.system(size: 16, weight: .semibold))
                        .foregroundStyle(LMTheme.inference)
                    Text("1 active generation · 3 connected models")
                        .font(.system(size: 12))
                        .foregroundStyle(LMTheme.secondary)
                    Text("Memory pressure is moderate. Idle models occupy 1.3 GiB.")
                        .font(.system(size: 12))
                        .foregroundStyle(LMTheme.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                    HStack(spacing: 6) {
                        evidenceChip("SYSTEM MEASURED")
                        evidenceChip("RUNTIME REPORTED")
                    }
                    .padding(.top, 4)
                }
                Spacer(minLength: 0)
            }
        }
    }

    private func evidenceChip(_ text: String) -> some View {
        Text(text)
            .font(.system(size: 9, weight: .semibold))
            .tracking(0.4)
            .foregroundStyle(LMTheme.secondary)
            .padding(.horizontal, 7)
            .padding(.vertical, 3)
            .background(LMTheme.elevated, in: RoundedRectangle(cornerRadius: 5))
            .overlay(RoundedRectangle(cornerRadius: 5).stroke(LMTheme.border, lineWidth: 1))
    }

    private var demoMemoryCard: some View {
        SectionCard("Unified memory") {
            VStack(alignment: .leading, spacing: 10) {
                HStack(alignment: .firstTextBaseline, spacing: 5) {
                    Text("24.8")
                        .font(.system(size: 26, weight: .bold))
                        .monospacedDigit()
                    Text("/ 32 GiB")
                        .font(.system(size: 13))
                        .foregroundStyle(LMTheme.secondary)
                }
                memoryBar(segments: [
                    (8.4, LMTheme.memory),
                    (2.6, LMTheme.compute),
                    (1.4, LMTheme.inference),
                    (12.4, LMTheme.secondary.opacity(0.55)),
                ], total: 32)
                LazyVGrid(columns: [GridItem(.flexible(), alignment: .leading),
                                    GridItem(.flexible(), alignment: .leading)],
                          alignment: .leading, spacing: 6) {
                    LegendDot(label: "Weights", color: LMTheme.memory)
                    LegendDot(label: "KV cache", color: LMTheme.compute)
                    LegendDot(label: "Buffers", color: LMTheme.inference)
                    LegendDot(label: "System / other", color: LMTheme.secondary.opacity(0.55))
                }
                HStack {
                    Text("Headroom 7.2 GiB")
                        .font(.system(size: 11))
                        .foregroundStyle(LMTheme.secondary)
                    Spacer()
                    Text("Moderate pressure")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(LMTheme.thermal)
                }
            }
        }
    }

    private func memoryBar(segments: [(Double, Color)], total: Double) -> some View {
        GeometryReader { geometry in
            HStack(spacing: 2) {
                ForEach(Array(segments.enumerated()), id: \.offset) { _, segment in
                    RoundedRectangle(cornerRadius: 2)
                        .fill(segment.1)
                        .frame(width: max(2, geometry.size.width * segment.0 / total))
                }
                Spacer(minLength: 0)
            }
        }
        .frame(height: 10)
        .background(LMTheme.elevated, in: RoundedRectangle(cornerRadius: 3))
    }

    private var demoModelsCard: some View {
        SectionCard("Connected models", trailing: "mlx-one · 3 loaded") {
            VStack(alignment: .leading, spacing: 0) {
                HStack(spacing: 8) {
                    Text("MODEL / QUANT").frame(maxWidth: .infinity, alignment: .leading)
                    Text("STATE").frame(width: 78, alignment: .leading)
                    Text("CONTEXT").frame(width: 72, alignment: .leading)
                    Text("DECODE").frame(width: 66, alignment: .trailing)
                    Text("ALLOCATED").frame(width: 78, alignment: .trailing)
                }
                .font(.system(size: 9, weight: .semibold))
                .tracking(0.4)
                .foregroundStyle(LMTheme.secondary)
                .padding(.bottom, 8)
                ForEach(DemoData.connectedModels) { row in
                    HStack(spacing: 8) {
                        Text(row.name)
                            .font(.system(size: 12, weight: .semibold))
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .lineLimit(1)
                        HStack(spacing: 5) {
                            Circle().fill(row.stateColor).frame(width: 6, height: 6)
                            Text(row.state)
                                .font(.system(size: 11, weight: .semibold))
                                .foregroundStyle(row.stateColor)
                        }
                        .frame(width: 78, alignment: .leading)
                        Text(row.context).frame(width: 72, alignment: .leading)
                        Text(row.decode).frame(width: 66, alignment: .trailing)
                        Text(row.allocated).frame(width: 78, alignment: .trailing)
                    }
                    .font(.system(size: 11))
                    .monospacedDigit()
                    .foregroundStyle(LMTheme.text)
                    .padding(.vertical, 6)
                    Divider().overlay(LMTheme.border.opacity(0.6))
                }
                VStack(alignment: .leading, spacing: 4) {
                    HStack(spacing: 8) {
                        Text("Runtimes connected")
                            .font(.system(size: 11))
                            .foregroundStyle(LMTheme.secondary)
                        Spacer()
                        Text("mlx-one · native MLX")
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundStyle(LMTheme.inference)
                    }
                    HStack {
                        Spacer()
                        Button("Details →", action: onOpenRuntimes)
                            .buttonStyle(.plain)
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundStyle(LMTheme.secondary)
                    }
                }
                .padding(.top, 8)
            }
        }
    }

    private var demoHardwareCard: some View {
        SectionCard("Hardware activity", trailing: "System-wide") {
            VStack(alignment: .leading, spacing: 10) {
                BarRow(label: "GPU", value: "82%", fraction: 0.82, color: LMTheme.memory)
                BarRow(label: "CPU", value: "24%", fraction: 0.24, color: LMTheme.inference)
                BarRow(label: "Unified memory", value: "77.5%", fraction: 0.775, color: LMTheme.compute)
                BarRow(label: "Bandwidth", value: "Unavailable", fraction: 0.04,
                       color: LMTheme.thermal, valueColor: LMTheme.secondary)
                Divider().overlay(LMTheme.border.opacity(0.6))
                HStack {
                    Text("Thermal state")
                        .font(.system(size: 12))
                        .foregroundStyle(LMTheme.secondary)
                    Spacer()
                    Text("Nominal")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(LMTheme.inference)
                }
            }
        }
    }

    private var demoDiagnosticCard: some View {
        HStack(alignment: .center, spacing: 12) {
            Image(systemName: "exclamationmark.triangle.fill")
                .font(.system(size: 15))
                .foregroundStyle(LMTheme.thermal)
            VStack(alignment: .leading, spacing: 3) {
                Text("Memory pressure detected")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(LMTheme.thermal)
                Text("Review idle models before starting a long context workload. Memory release is runtime-dependent.")
                    .font(.system(size: 12))
                    .foregroundStyle(LMTheme.text.opacity(0.85))
                Text("Evidence: moderate memory pressure · connected idle model allocations · confidence: medium")
                    .font(.system(size: 11))
                    .foregroundStyle(LMTheme.secondary)
            }
            Spacer()
            HeaderButton(title: "Review models", action: onOpenModels)
        }
        .padding(12)
        .background(LMTheme.thermal.opacity(0.08), in: RoundedRectangle(cornerRadius: 12))
        .overlay(RoundedRectangle(cornerRadius: 12).stroke(LMTheme.thermal.opacity(0.3), lineWidth: 1))
    }

    // MARK: - Live telemetry

    private var liveContent: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .top, spacing: 14) {
                liveHealthCard
                liveMemoryCard.frame(width: 360)
            }
            HStack(spacing: 12) {
                MetricCard(title: "Decode speed", value: liveDecodeValue, unit: liveDecodeValue == "—" ? nil : "tok/s",
                           detail: liveDecodeDetail, accent: LMTheme.inference,
                           sparkline: monitor.decodeHistory.isEmpty ? nil : monitor.decodeHistory)
                MetricCard(title: "Time to first token", value: liveTTFTValue, unit: liveTTFTValue == "—" ? nil : "ms",
                           detail: "Last completed request", accent: LMTheme.compute,
                           sparkline: monitor.ttftHistory.isEmpty ? nil : monitor.ttftHistory)
                MetricCard(title: "GPU activity", value: liveGPUValue,
                           unit: liveGPUValue == "—" ? nil : "%",
                           detail: liveGPUDetail, accent: LMTheme.memory,
                           sparkline: monitor.gpuHistory.isEmpty ? nil : monitor.gpuHistory)
                MetricCard(title: "SoC power", value: livePowerValue,
                           unit: livePowerValue == "—" ? nil : "W",
                           detail: livePowerDetail, accent: LMTheme.thermal,
                           sparkline: monitor.powerHistory.isEmpty ? nil : monitor.powerHistory)
            }
            HStack(alignment: .top, spacing: 16) {
                liveModelsCard
                liveHardwareCard.frame(width: 360)
            }
            liveDiagnosticCard
        }
    }

    private var liveGPUValue: String {
        guard let snapshot = monitor.snapshot, snapshot.gpu_available else { return "—" }
        return snapshot.gpu_utilization_percent.formatted(.number.precision(.fractionLength(0)))
    }

    private var liveGPUDetail: String {
        guard let snapshot = monitor.snapshot, snapshot.gpu_available else {
            return "Unavailable in public-only mode"
        }
        return "System-wide · IOAccelerator"
    }

    private var livePowerValue: String {
        guard let snapshot = monitor.snapshot, snapshot.power_available else { return "—" }
        return snapshot.soc_power_watts.formatted(.number.precision(.fractionLength(1)))
    }

    private var livePowerDetail: String {
        guard let snapshot = monitor.snapshot, snapshot.power_available else {
            return "Unavailable in public-only mode"
        }
        return "CPU + GPU + ANE + DRAM · IOReport"
    }

    private var liveBandwidthValue: String {
        guard let snapshot = monitor.snapshot, snapshot.bandwidth_available else { return "Unavailable" }
        return snapshot.memory_bandwidth_gbps.formatted(.number.precision(.fractionLength(1))) + " GB/s"
    }

    private var livePowerFraction: Double? {
        guard let snapshot = monitor.snapshot, snapshot.power_available else { return nil }
        let peak = monitor.deviceInfo.socPowerPeakWatts
        return peak > 0 ? min(1, snapshot.soc_power_watts / peak) : nil
    }

    private var liveBandwidthFraction: Double? {
        guard let snapshot = monitor.snapshot, snapshot.bandwidth_available,
              let peak = monitor.deviceInfo.memoryBandwidthPeakGBps, peak > 0 else { return nil }
        return min(1, snapshot.memory_bandwidth_gbps / peak)
    }

    private var liveHealthCard: some View {
        let score = liveHealthScore
        let title: String
        let note: String
        let color: Color
        switch monitor.memoryPressureState {
        case .critical:
            title = "Critical memory pressure"
            note = "Free memory or stop a loaded model before starting another request."
            color = LMTheme.critical
        case .warning:
            title = "Healthy · watch memory"
            note = "Memory pressure is elevated. Idle models may be holding unified memory."
            color = LMTheme.thermal
        case .normal:
            title = monitor.runtimeIsConnected ? "Healthy" : "Host healthy · runtime offline"
            note = monitor.runtimeIsConnected
                ? "No memory pressure detected. Runtime telemetry is connected."
                : "Host monitoring continues independently of the inference runtime."
            color = LMTheme.inference
        case .unknown:
            title = monitor.runtimeIsConnected ? "Monitoring" : "Host monitoring · runtime offline"
            note = "Memory pressure state is not available yet."
            color = LMTheme.secondary
        }
        return SectionCard("Inference health",
                           trailing: "\(monitor.runtimeIsConnected ? 1 : 0) connected · \(liveActiveCount) active") {
            HStack(alignment: .center, spacing: 18) {
                RingGauge(value: score, color: color, size: 84)
                VStack(alignment: .leading, spacing: 5) {
                    Text(title)
                        .font(.system(size: 16, weight: .semibold))
                        .foregroundStyle(color)
                    Text("\(liveActiveCount) active generation · \(monitor.runtimeIsConnected ? 1 : 0) connected models")
                        .font(.system(size: 12))
                        .foregroundStyle(LMTheme.secondary)
                    Text(note)
                        .font(.system(size: 12))
                        .foregroundStyle(LMTheme.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                    HStack(spacing: 6) {
                        evidenceChip("SYSTEM MEASURED")
                        evidenceChip("RUNTIME REPORTED")
                    }
                    .padding(.top, 4)
                }
                Spacer(minLength: 0)
            }
        }
    }

    private var liveHealthScore: Int {
        var score = 100
        switch monitor.memoryPressureState {
        case .warning: score -= 25
        case .critical: score -= 55
        case .normal, .unknown: break
        }
        switch monitor.thermalState {
        case .fair: score -= 10
        case .serious: score -= 25
        case .critical: score -= 45
        default: break
        }
        if !monitor.runtimeIsConnected { score -= 10 }
        return max(0, min(100, score))
    }

    private var liveActiveCount: Int {
        (monitor.activeRequest == nil ? 0 : 1) + (monitor.connectedRuntime?.scheduler?.queueDepth ?? 0)
    }

    private var liveMemoryCard: some View {
        let total = Double(monitor.deviceInfo.memoryBytes)
        let app = Double(monitor.snapshot?.app_bytes ?? 0)
        let wired = Double(monitor.snapshot?.wired_bytes ?? 0)
        let compressed = Double(monitor.snapshot?.compressed_bytes ?? 0)
        let used = Double(monitor.snapshot?.memory_used_bytes ?? 0)
        let other = max(0, used - app - wired - compressed)
        let usedGiB = used / 1_073_741_824
        let totalGiB = total / 1_073_741_824
        let headroom = max(0, totalGiB - usedGiB)
        let pressure: String
        let pressureColor: Color
        switch monitor.memoryPressureState {
        case .normal: pressure = "Normal pressure"; pressureColor = LMTheme.inference
        case .warning: pressure = "Moderate pressure"; pressureColor = LMTheme.thermal
        case .critical: pressure = "Critical pressure"; pressureColor = LMTheme.critical
        case .unknown: pressure = "Pressure unavailable"; pressureColor = LMTheme.secondary
        }
        return SectionCard("Unified memory") {
            VStack(alignment: .leading, spacing: 10) {
                HStack(alignment: .firstTextBaseline, spacing: 5) {
                    Text(usedGiB.formatted(.number.precision(.fractionLength(1))))
                        .font(.system(size: 26, weight: .bold))
                        .monospacedDigit()
                    Text("/ \(totalGiB.formatted(.number.precision(.fractionLength(0)))) GiB")
                        .font(.system(size: 13))
                        .foregroundStyle(LMTheme.secondary)
                }
                memoryBar(segments: [
                    (app / 1_073_741_824, LMTheme.inference),
                    (wired / 1_073_741_824, LMTheme.memory),
                    (compressed / 1_073_741_824, LMTheme.compute),
                    (other / 1_073_741_824, LMTheme.secondary.opacity(0.55)),
                ], total: max(totalGiB, 1))
                LazyVGrid(columns: [GridItem(.flexible(), alignment: .leading),
                                    GridItem(.flexible(), alignment: .leading)],
                          alignment: .leading, spacing: 6) {
                    LegendDot(label: "App", color: LMTheme.inference)
                    LegendDot(label: "Wired", color: LMTheme.memory)
                    LegendDot(label: "Compressed", color: LMTheme.compute)
                    LegendDot(label: "Other", color: LMTheme.secondary.opacity(0.55))
                }
                HStack {
                    Text("Headroom \(headroom.formatted(.number.precision(.fractionLength(1)))) GiB")
                        .font(.system(size: 11))
                        .foregroundStyle(LMTheme.secondary)
                    Spacer()
                    Text(pressure)
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(pressureColor)
                }
            }
        }
    }

    private var liveDecodeValue: String {
        if let rate = monitor.activeRequest?.decodeTokensPerSecond {
            return rate.formatted(.number.precision(.fractionLength(1)))
        }
        if let rate = monitor.connectedRuntime?.completed.decodeTokensPerSecond {
            return rate.formatted(.number.precision(.fractionLength(1)))
        }
        return "—"
    }

    private var liveDecodeDetail: String {
        if let model = monitor.runtimeModelID {
            let bits = monitor.connectedRuntime?.model?.quantization?.bits
            return bits.map { "\(model) · Q\($0)" } ?? model
        }
        return monitor.runtimeIsConnected ? "No active generation" : "Runtime offline"
    }

    private var liveTTFTValue: String {
        guard let ttft = monitor.connectedRuntime?.completed.timeToFirstTokenMs else { return "—" }
        return ttft.formatted(.number.precision(.fractionLength(0)))
    }

    private var liveModelsCard: some View {
        let runtime = monitor.connectedRuntime
        let model = runtime?.model
        let state = runtime == nil ? "Offline" : (runtime?.isIdle == true ? "Idle" : "Decoding")
        let stateColor = runtime == nil ? LMTheme.secondary : (runtime?.isIdle == true ? LMTheme.secondary : LMTheme.inference)
        return SectionCard("Connected models", trailing: "mlx-one · \(model == nil ? 0 : 1) loaded") {
            VStack(alignment: .leading, spacing: 0) {
                HStack(spacing: 8) {
                    Text("MODEL / QUANT").frame(maxWidth: .infinity, alignment: .leading)
                    Text("STATE").frame(width: 78, alignment: .leading)
                    Text("CONTEXT").frame(width: 72, alignment: .leading)
                    Text("DECODE").frame(width: 66, alignment: .trailing)
                    Text("ALLOCATED").frame(width: 78, alignment: .trailing)
                }
                .font(.system(size: 9, weight: .semibold))
                .tracking(0.4)
                .foregroundStyle(LMTheme.secondary)
                .padding(.bottom, 8)
                if let model {
                    HStack(spacing: 8) {
                        Text(model.id ?? "Model")
                            .font(.system(size: 12, weight: .semibold))
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .lineLimit(1)
                        HStack(spacing: 5) {
                            Circle().fill(stateColor).frame(width: 6, height: 6)
                            Text(state)
                                .font(.system(size: 11, weight: .semibold))
                                .foregroundStyle(stateColor)
                        }
                        .frame(width: 78, alignment: .leading)
                        Text(runtime?.contextCapacity.map { LMFormat.count($0) } ?? "—")
                            .frame(width: 72, alignment: .leading)
                        Text(liveDecodeValue == "—" ? "—" : "\(liveDecodeValue) t/s")
                            .frame(width: 66, alignment: .trailing)
                        Text(LMFormat.gib(monitor.snapshot?.wired_bytes))
                            .frame(width: 78, alignment: .trailing)
                    }
                    .font(.system(size: 11))
                    .monospacedDigit()
                    .foregroundStyle(LMTheme.text)
                    .padding(.vertical, 6)
                    Divider().overlay(LMTheme.border.opacity(0.6))
                } else {
                    Text("No connected model. Start MLX-One or check connection settings.")
                        .font(.system(size: 12))
                        .foregroundStyle(LMTheme.secondary)
                        .padding(.vertical, 10)
                }
                VStack(alignment: .leading, spacing: 4) {
                    HStack(spacing: 8) {
                        Text("Runtimes connected")
                            .font(.system(size: 11))
                            .foregroundStyle(LMTheme.secondary)
                        Spacer()
                        Text(monitor.runtimeIsConnected ? "mlx-one · native MLX" : "mlx-one · offline")
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundStyle(monitor.runtimeIsConnected ? LMTheme.inference : LMTheme.secondary)
                    }
                    HStack {
                        Spacer()
                        Button("Details →", action: onOpenRuntimes)
                            .buttonStyle(.plain)
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundStyle(LMTheme.secondary)
                    }
                }
                .padding(.top, 8)
            }
        }
    }

    private var liveHardwareCard: some View {
        let cpu = monitor.cpuHistory.last?.percent
        let total = Double(monitor.deviceInfo.memoryBytes)
        let used = Double(monitor.snapshot?.memory_used_bytes ?? 0)
        let memoryFraction = total > 0 ? used / total : nil
        let thermal: String
        let thermalColor: Color
        switch monitor.thermalState {
        case .nominal: thermal = "Nominal"; thermalColor = LMTheme.inference
        case .fair: thermal = "Fair"; thermalColor = LMTheme.thermal
        case .serious: thermal = "Serious"; thermalColor = LMTheme.thermal
        case .critical: thermal = "Critical"; thermalColor = LMTheme.critical
        @unknown default: thermal = "Unknown"; thermalColor = LMTheme.secondary
        }
        return SectionCard("Hardware activity", trailing: "System-wide") {
            VStack(alignment: .leading, spacing: 10) {
                BarRow(label: "GPU",
                       value: liveGPUValue == "—" ? "Unavailable" : "\(liveGPUValue)%",
                       fraction: monitor.snapshot?.gpu_available == true
                           ? monitor.snapshot!.gpu_utilization_percent / 100 : nil,
                       color: LMTheme.memory,
                       valueColor: monitor.snapshot?.gpu_available == true ? LMTheme.text : LMTheme.secondary)
                BarRow(label: "CPU", value: LMFormat.percent(cpu), fraction: cpu.map { $0 / 100 },
                       color: LMTheme.inference)
                BarRow(label: "Unified memory",
                       value: memoryFraction.map { $0.formatted(.percent.precision(.fractionLength(1))) } ?? "—",
                       fraction: memoryFraction, color: LMTheme.compute)
                BarRow(label: "Power",
                       value: livePowerValue == "—" ? "Unavailable" : "\(livePowerValue) W",
                       fraction: livePowerFraction,
                       color: LMTheme.thermal,
                       valueColor: monitor.snapshot?.power_available == true ? LMTheme.text : LMTheme.secondary)
                BarRow(label: "Bandwidth", value: liveBandwidthValue,
                       fraction: liveBandwidthFraction,
                       color: LMTheme.thermal,
                       valueColor: monitor.snapshot?.bandwidth_available == true ? LMTheme.text : LMTheme.secondary)
                Divider().overlay(LMTheme.border.opacity(0.6))
                HStack {
                    Text("Thermal state")
                        .font(.system(size: 12))
                        .foregroundStyle(LMTheme.secondary)
                    Spacer()
                    Text(thermal)
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(thermalColor)
                }
            }
        }
    }

    private var liveDiagnosticCard: some View {
        let title: String
        let message: String
        let evidence: String
        let color: Color
        switch monitor.memoryPressureState {
        case .critical:
            title = "Critical memory pressure"
            message = "Stop a loaded model or reduce context before starting another request."
            evidence = "Evidence: critical memory pressure · system-wide · confidence: high"
            color = LMTheme.critical
        case .warning:
            title = "Memory pressure detected"
            message = "Review idle models before starting a long context workload. Memory release is runtime-dependent."
            evidence = "Evidence: moderate memory pressure · system-wide · confidence: medium"
            color = LMTheme.thermal
        default:
            if !monitor.runtimeIsConnected {
                title = "Runtime unavailable"
                message = "Host monitoring continues independently. Start MLX-One or check the connection settings."
                evidence = "Evidence: runtime poll failed · host telemetry still sampling"
                color = LMTheme.thermal
            } else {
                title = "No active bottleneck detected"
                message = "Memory pressure is normal and the connected runtime is reporting telemetry."
                evidence = "Evidence: system memory pressure · runtime poll · confidence: medium"
                color = LMTheme.inference
            }
        }
        return HStack(alignment: .center, spacing: 12) {
            Image(systemName: color == LMTheme.inference ? "checkmark.circle.fill" : "exclamationmark.triangle.fill")
                .font(.system(size: 15))
                .foregroundStyle(color)
            VStack(alignment: .leading, spacing: 3) {
                Text(title)
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(color)
                Text(message)
                    .font(.system(size: 12))
                    .foregroundStyle(LMTheme.text.opacity(0.85))
                Text(evidence)
                    .font(.system(size: 11))
                    .foregroundStyle(LMTheme.secondary)
            }
            Spacer()
            HeaderButton(title: "Review models", action: onOpenModels)
        }
        .padding(12)
        .background(color.opacity(0.08), in: RoundedRectangle(cornerRadius: 12))
        .overlay(RoundedRectangle(cornerRadius: 12).stroke(color.opacity(0.3), lineWidth: 1))
    }
}
