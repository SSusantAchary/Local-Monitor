import SwiftUI

struct LiveActivityView: View {
    let monitor: Monitor
    let workspace: WorkspaceMode
    @Bindable var menuBarSettings: MenuBarSettings

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                PageHeader("Live Activity", subtitle: "Monitor jobs across language, vision, audio and other local generation pipelines") {
                    if workspace.isDemo {
                        IllustrativeChip()
                    }
                    StatusChip(label: "All modalities", color: LMTheme.secondary,
                               icon: "line.3.horizontal.decrease.circle")
                    StatusChip(label: monitor.isPaused ? "Paused" : "Monitoring",
                               color: monitor.isPaused ? LMTheme.thermal : LMTheme.inference,
                               icon: "circle.fill")
                }
                if workspace.isDemo {
                    demoContent
                } else {
                    liveContent
                }
                HStack {
                    Text("External modality examples are not claims of mlx-one support.")
                    Spacer()
                    Text("Connected adapters determine metrics")
                }
                .font(.system(size: 11))
                .foregroundStyle(LMTheme.secondary)
                .padding(.top, 2)
            }
            .padding(24)
            .frame(maxWidth: 1320)
            .frame(maxWidth: .infinity)
        }
    }

    // MARK: - Demo workspace

    private var demoContent: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack(spacing: 12) {
                MetricCard(title: "Active jobs", value: "3", detail: "Across connected runtimes",
                           accent: LMTheme.inference)
                MetricCard(title: "Queued jobs", value: "1", detail: "Runtime-reported",
                           accent: LMTheme.thermal)
                MetricCard(title: "Loaded models", value: "4", detail: "2 native · 2 external",
                           accent: LMTheme.compute)
                MetricCard(title: "System headroom", value: "7.2", unit: "GiB",
                           detail: "Estimate · memory pressure moderate", accent: LMTheme.memory)
            }
            HStack(alignment: .top, spacing: 16) {
                demoWorkloadsCard
                demoCapabilitiesCard.frame(width: 360)
            }
            HStack(alignment: .top, spacing: 16) {
                demoSelectedWorkloadCard
                demoMenuBarCard.frame(width: 360)
            }
        }
    }

    private var demoWorkloadsCard: some View {
        SectionCard("Active workloads", trailing: "Sort: most recent") {
            VStack(alignment: .leading, spacing: 4) {
                ForEach(DemoData.workloads) { row in
                    workloadRow(modality: row.modality, title: row.title, subtitle: row.subtitle,
                                value: row.value, detail: row.detail, color: row.color)
                    if row.id != DemoData.workloads.last?.id {
                        Divider().overlay(LMTheme.border.opacity(0.5))
                    }
                }
            }
        }
    }

    private func workloadRow(modality: String, title: String, subtitle: String,
                             value: String, detail: String, color: Color) -> some View {
        HStack(spacing: 12) {
            Text(modality)
                .font(.system(size: 10, weight: .bold))
                .foregroundStyle(color)
                .frame(width: 42, height: 34)
                .background(color.opacity(0.14), in: RoundedRectangle(cornerRadius: 8))
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.system(size: 12, weight: .semibold)).lineLimit(1)
                Text(subtitle).font(.system(size: 11)).foregroundStyle(LMTheme.secondary).lineLimit(1)
            }
            Spacer()
            VStack(alignment: .trailing, spacing: 2) {
                Text(value).font(.system(size: 12, weight: .semibold)).monospacedDigit().foregroundStyle(color)
                Text(detail).font(.system(size: 11)).foregroundStyle(LMTheme.secondary).lineLimit(1)
            }
        }
        .padding(.vertical, 7)
    }

    private var demoCapabilitiesCard: some View {
        SectionCard("Modality capabilities", trailing: "Adapter status") {
            VStack(alignment: .leading, spacing: 9) {
                ForEach(DemoData.capabilities) { row in
                    HStack {
                        Text(row.label).font(.system(size: 12))
                        Spacer()
                        Text(row.status)
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundStyle(row.color)
                    }
                }
                Text("Actual support comes from runtime capabilities.")
                    .font(.system(size: 11))
                    .foregroundStyle(LMTheme.secondary)
                    .padding(.top, 4)
            }
        }
    }

    private var demoSelectedWorkloadCard: some View {
        SectionCard("Selected workload · VLM", trailing: "External adapter demo") {
            VStack(alignment: .leading, spacing: 10) {
                Text("Qwen2.5-VL-3B")
                    .font(.system(size: 18, weight: .bold))
                Text("Images 1 · Resolution 1024 × 768 · Visual tokens unavailable")
                    .font(.system(size: 11))
                    .foregroundStyle(LMTheme.secondary)
                VStack(alignment: .leading, spacing: 10) {
                    ForEach(DemoData.selectedWorkloadStages) { stage in
                        BarRow(label: stage.label, value: stage.value,
                               fraction: stage.fraction, color: stage.color,
                               valueColor: stage.fraction > 0 ? LMTheme.text : LMTheme.secondary)
                    }
                }
                .padding(.top, 4)
            }
        }
    }

    private var demoMenuBarCard: some View {
        SectionCard("Menu bar monitor", trailing: "Preview") {
            VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 8) {
                    Image(systemName: "waveform.path.ecg")
                        .font(.system(size: 12))
                        .foregroundStyle(LMTheme.inference)
                    Text("61.1 t/s")
                        .font(.system(size: 12, weight: .semibold))
                        .monospacedDigit()
                    Spacer()
                    Text("GPU 82%")
                        .font(.system(size: 11))
                        .foregroundStyle(LMTheme.secondary)
                    Text("24.8 GiB")
                        .font(.system(size: 11))
                        .foregroundStyle(LMTheme.secondary)
                }
                .padding(10)
                .background(LMTheme.elevated, in: RoundedRectangle(cornerRadius: 8))
                VStack(alignment: .leading, spacing: 4) {
                    Text("Display metric")
                        .font(.system(size: 11))
                        .foregroundStyle(LMTheme.secondary)
                    HStack {
                        Text("Current workload speed")
                            .font(.system(size: 12, weight: .semibold))
                        Spacer()
                        Image(systemName: "chevron.down")
                            .font(.system(size: 9, weight: .semibold))
                            .foregroundStyle(LMTheme.secondary)
                    }
                    .padding(.horizontal, 10)
                    .padding(.vertical, 7)
                    .background(LMTheme.elevated, in: RoundedRectangle(cornerRadius: 7))
                    .overlay(RoundedRectangle(cornerRadius: 7).stroke(LMTheme.border, lineWidth: 1))
                }
                VStack(alignment: .leading, spacing: 4) {
                    Text("Refresh interval")
                        .font(.system(size: 11))
                        .foregroundStyle(LMTheme.secondary)
                    Text("1 second · adaptive when idle")
                        .font(.system(size: 12, weight: .semibold))
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 7)
                        .background(LMTheme.elevated, in: RoundedRectangle(cornerRadius: 7))
                        .overlay(RoundedRectangle(cornerRadius: 7).stroke(LMTheme.border, lineWidth: 1))
                }
                Text("Show unavailable rather than inventing metrics.")
                    .font(.system(size: 11))
                    .foregroundStyle(LMTheme.secondary)
            }
        }
    }

    // MARK: - Live telemetry

    private var liveContent: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack(spacing: 12) {
                MetricCard(title: "Active jobs", value: "\(liveActiveJobs)",
                           detail: "Across connected runtimes", accent: LMTheme.inference)
                MetricCard(title: "Queued jobs", value: "\(liveQueuedJobs)",
                           detail: "Runtime-reported", accent: LMTheme.thermal)
                MetricCard(title: "Loaded models", value: "\(liveLoadedModels)",
                           detail: "mlx-one", accent: LMTheme.compute)
                MetricCard(title: "System headroom", value: liveHeadroomValue,
                           unit: liveHeadroomValue == "—" ? nil : "GiB",
                           detail: "Estimate · memory pressure \(livePressureLabel.lowercased())",
                           accent: livePressureColor)
            }
            HStack(alignment: .top, spacing: 16) {
                liveWorkloadsCard
                liveCapabilitiesCard.frame(width: 360)
            }
            HStack(alignment: .top, spacing: 16) {
                liveSelectedWorkloadCard
                liveMenuBarCard.frame(width: 360)
            }
        }
    }

    private var liveWorkloadsCard: some View {
        SectionCard("Active workloads", trailing: "Sort: most recent") {
            VStack(alignment: .leading, spacing: 4) {
                if let active = monitor.activeRequest {
                    workloadRow(
                        modality: "LLM",
                        title: monitor.runtimeModelID ?? "Model",
                        subtitle: "mlx-one · \(phaseLabel(active.phase))",
                        value: LMFormat.tokenRate(active.decodeTokensPerSecond),
                        detail: "\(LMFormat.count(active.generatedTokens)) / \(LMFormat.count(active.maxTokens)) tokens generated",
                        color: LMTheme.inference
                    )
                }
                let recent = monitor.connectedRuntime?.recentRequests ?? []
                if recent.isEmpty && monitor.activeRequest == nil {
                    Text("No active workloads. Completed requests will appear here.")
                        .font(.system(size: 12))
                        .foregroundStyle(LMTheme.secondary)
                        .padding(.vertical, 8)
                } else {
                    ForEach(Array(recent.prefix(4).enumerated()), id: \.offset) { _, request in
                        workloadRow(
                            modality: "LLM",
                            title: request.modelID ?? "Model",
                            subtitle: "mlx-one · \(request.status ?? "Done")",
                            value: LMFormat.tokenRate(request.decodeRate),
                            detail: "\(LMFormat.count(request.generatedTokens)) tokens · \(LMFormat.ms(request.durationMs))",
                            color: request.status == "Cancelled" ? LMTheme.thermal : LMTheme.inference
                        )
                    }
                }
            }
        }
    }

    private var liveCapabilitiesCard: some View {
        SectionCard("Modality capabilities", trailing: "Adapter status") {
            VStack(alignment: .leading, spacing: 9) {
                capabilityRow("Text / LLM", connected: monitor.runtimeIsConnected)
                capabilityRow("Vision / VLM", connected: false)
                capabilityRow("ASR / Speech", connected: false)
                capabilityRow("TTS / Audio", connected: false)
                capabilityRow("Image generation", connected: false)
                capabilityRow("Video generation", connected: false)
                capabilityRow("Embeddings / OCR", connected: false)
                Text("Actual support comes from runtime capabilities.")
                    .font(.system(size: 11))
                    .foregroundStyle(LMTheme.secondary)
                    .padding(.top, 4)
            }
        }
    }

    private func capabilityRow(_ label: String, connected: Bool) -> some View {
        HStack {
            Text(label).font(.system(size: 12))
            Spacer()
            Text(connected ? "Connected" : "Not connected")
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(connected ? LMTheme.inference : LMTheme.secondary)
        }
    }

    private var liveSelectedWorkloadCard: some View {
        SectionCard("Selected workload", trailing: monitor.activeRequest == nil ? "Latest completed" : "Active") {
            if let active = monitor.activeRequest {
                VStack(alignment: .leading, spacing: 8) {
                    Text(monitor.runtimeModelID ?? "Model").font(.system(size: 18, weight: .bold))
                    Text("mlx-one · \(phaseLabel(active.phase)) · request \(active.requestID?.prefix(12) ?? "—")")
                        .font(.system(size: 11))
                        .foregroundStyle(LMTheme.secondary)
                    if let generated = active.generatedTokens, let maximum = active.maxTokens, maximum > 0 {
                        BarRow(label: "Generated tokens", value: "\(generated) / \(maximum)",
                               fraction: Double(generated) / Double(maximum), color: LMTheme.inference)
                    }
                    LabeledContent("Prompt tokens", value: LMFormat.count(active.promptTokens))
                    LabeledContent("Reused prefix tokens", value: LMFormat.count(active.reusedPromptTokens))
                    LabeledContent("Context tokens", value: LMFormat.count(active.contextUsed))
                    LabeledContent("Decode", value: LMFormat.tokenRate(active.decodeTokensPerSecond))
                    LabeledContent("Prefill", value: LMFormat.tokenRate(active.prefillTokensPerSecond))
                    LabeledContent("Model TTFT", value: LMFormat.ms(active.timeToFirstTokenMs))
                    LabeledContent("Queue wait", value: LMFormat.ms(active.queueMs))
                }
                .font(.system(size: 12))
                .monospacedDigit()
            } else if let request = monitor.connectedRuntime?.recentRequests.first {
                VStack(alignment: .leading, spacing: 8) {
                    Text(request.modelID ?? "Model").font(.system(size: 18, weight: .bold))
                    Text("mlx-one · \(request.status ?? "Done") · \(request.finishReason ?? "—")")
                        .font(.system(size: 11))
                        .foregroundStyle(LMTheme.secondary)
                    LabeledContent("Input / reused / evaluated", value: "\(LMFormat.count(request.promptTokens)) / \(LMFormat.count(request.reusedTokens)) / \(LMFormat.count(request.actualPrefillTokens))")
                    LabeledContent("Output", value: LMFormat.count(request.generatedTokens))
                    LabeledContent("Decode", value: LMFormat.tokenRate(request.decodeRate))
                    LabeledContent("TTFT", value: LMFormat.ms(request.timeToFirstTokenMs))
                    LabeledContent("Queue", value: LMFormat.ms(request.queueMs))
                    LabeledContent("Duration", value: LMFormat.ms(request.durationMs))
                }
                .font(.system(size: 12))
                .monospacedDigit()
            } else {
                Text("No workload selected. Start an MLX-One request to see live phase and token counts.")
                    .font(.system(size: 12))
                    .foregroundStyle(LMTheme.secondary)
            }
        }
    }

    private var liveMenuBarCard: some View {
        SectionCard("Menu bar monitor", trailing: "Preview") {
            VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 8) {
                    Image(systemName: "waveform.path.ecg")
                        .font(.system(size: 12))
                        .foregroundStyle(LMTheme.inference)
                    Text(menuBarSettings.metric.value(monitor: monitor, workspace: workspace))
                        .font(.system(size: 12, weight: .semibold))
                        .monospacedDigit()
                    Spacer()
                    Text("CPU \(LMFormat.percent(monitor.cpuHistory.last?.percent))")
                        .font(.system(size: 11))
                        .foregroundStyle(LMTheme.secondary)
                    Text(LMFormat.gib(monitor.deviceInfo.memoryBytes))
                        .font(.system(size: 11))
                        .foregroundStyle(LMTheme.secondary)
                }
                .padding(10)
                .background(LMTheme.elevated, in: RoundedRectangle(cornerRadius: 8))
                VStack(alignment: .leading, spacing: 4) {
                    Text("Display metric")
                        .font(.system(size: 11))
                        .foregroundStyle(LMTheme.secondary)
                    Picker("Display metric", selection: $menuBarSettings.metric) {
                        ForEach(MenuBarMetric.allCases) { metric in
                            Text(metric.label).tag(metric)
                        }
                    }
                    .labelsHidden()
                    .pickerStyle(.menu)
                }
                Text("Refresh interval: 1 second · adaptive when idle")
                    .font(.system(size: 11))
                    .foregroundStyle(LMTheme.secondary)
                Text("Show unavailable rather than inventing metrics.")
                    .font(.system(size: 11))
                    .foregroundStyle(LMTheme.secondary)
            }
        }
    }

    private var liveActiveJobs: Int {
        (monitor.activeRequest == nil ? 0 : 1) + liveQueuedJobs
    }

    private var liveQueuedJobs: Int {
        monitor.connectedRuntime?.scheduler?.queueDepth ?? 0
    }

    private var liveLoadedModels: Int {
        monitor.connectedRuntime?.model == nil ? 0 : 1
    }

    private var liveHeadroomValue: String {
        let total = Double(monitor.deviceInfo.memoryBytes)
        guard total > 0 else { return "—" }
        let used = Double(monitor.snapshot?.memory_used_bytes ?? 0)
        let headroom = max(0, total - used) / 1_073_741_824
        return headroom.formatted(.number.precision(.fractionLength(1)))
    }

    private var livePressureLabel: String {
        switch monitor.memoryPressureState {
        case .normal: "Normal"
        case .warning: "Moderate"
        case .critical: "Critical"
        case .unknown: "Unknown"
        }
    }

    private var livePressureColor: Color {
        switch monitor.memoryPressureState {
        case .normal: LMTheme.inference
        case .warning: LMTheme.thermal
        case .critical: LMTheme.critical
        case .unknown: LMTheme.secondary
        }
    }

    private func phaseLabel(_ phase: String?) -> String {
        switch phase?.lowercased() {
        case "prefill": "Prefill"
        case "generating": "Decoding"
        case "reasoning": "Reasoning"
        case "queued": "Queued"
        default: "Running; phase unavailable"
        }
    }
}
