import AppKit
import SwiftUI
import UniformTypeIdentifiers

struct BenchmarksView: View {
    let monitor: Monitor
    let settings: RuntimeSettings
    let workspace: WorkspaceMode
    @State private var selectedProfile = BenchmarkProfile.all[0]
    @State private var results: [BenchmarkResult] = []
    @State private var isRunning = false
    @State private var runMessage: String?
    @State private var runTask: Task<Void, Never>?
    @State private var fitModel = "Qwen3.5-0.8B"
    @State private var fitPrecision = "Q4"
    @State private var fitContext = 32768
    @State private var fitKV = "Q8"

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 8) {
                PageHeader("Benchmark Lab", subtitle: "Controlled local inference tests with visible provenance") {
                    if workspace.isDemo {
                        IllustrativeChip()
                    } else {
                        StatusChip(label: "Measured only", color: LMTheme.inference, icon: "checkmark.seal")
                    }
                    HeaderPopoverButton(title: "Test profiles",
                                        options: BenchmarkProfile.all.map(\.title)) { title in
                        if let profile = BenchmarkProfile.all.first(where: { $0.title == title }) {
                            selectedProfile = profile
                        }
                    }
                    if isRunning {
                        HeaderButton(title: "Cancel") {
                            runTask?.cancel()
                            runMessage = "Cancelling benchmark…"
                        }
                    }
                    PrimaryButton(title: isRunning ? "Running…" : "Run benchmark", icon: "play.fill") {
                        runBenchmark()
                    }
                    .disabled(isRunning)
                }
                if workspace.isDemo {
                    demoContent
                } else {
                    liveContent
                }
                HStack {
                    Text("Match model revision, token counts, cache, concurrency and thermal conditions")
                    Spacer()
                    Text("Data provenance visible on every result")
                }
                .font(.system(size: 11))
                .foregroundStyle(LMTheme.secondary)
                .padding(.top, 2)
            }
            .padding(20)
            .frame(maxWidth: 1320)
            .frame(maxWidth: .infinity)
        }
    }

    // MARK: - Demo workspace

    private var demoContent: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 12) {
                MetricCard(title: "Device", value: "M4 Air", detail: "32 GiB unified memory",
                           accent: LMTheme.inference, compact: true)
                MetricCard(title: "Test profile", value: "B1", detail: "Single request",
                           accent: LMTheme.compute, compact: true)
                MetricCard(title: "Input / output", value: "128 / 16", detail: "Tokens",
                           accent: LMTheme.memory, compact: true)
                MetricCard(title: "Cache state", value: "Unknown", detail: "Re-qualify baseline",
                           accent: LMTheme.thermal, compact: true)
            }
            HStack(alignment: .top, spacing: 16) {
                demoDecodeThroughputCard
                demoModelFitCard.frame(width: 360)
            }
            demoComparisonCard
        }
    }

    private var demoDecodeThroughputCard: some View {
        SectionCard("Decode throughput", trailing: "Decode / Prefill / TTFT") {
            VStack(alignment: .leading, spacing: 10) {
                Text("Prior user-reported baseline examples · tokens/sec")
                    .font(.system(size: 11))
                    .foregroundStyle(LMTheme.secondary)
                VStack(alignment: .leading, spacing: 6) {
                    ForEach(DemoData.decodeBars) { bar in
                        horizontalBar(label: bar.label, value: bar.value,
                                      maximum: 156.5, color: bar.color,
                                      valueText: bar.value.formatted(.number.precision(.fractionLength(1))))
                    }
                }
                .padding(.top, 4)
                Text("Re-run the benchmark to produce a qualified result.")
                    .font(.system(size: 10))
                    .foregroundStyle(LMTheme.secondary)
                    .padding(.top, 2)
            }
        }
    }

    private func horizontalBar(label: String, value: Double, maximum: Double,
                               color: Color, valueText: String) -> some View {
        HStack(spacing: 10) {
            Text(label)
                .font(.system(size: 11, weight: .semibold))
                .frame(width: 132, alignment: .leading)
                .lineLimit(1)
            GeometryReader { geometry in
                ZStack(alignment: .leading) {
                    Capsule().fill(LMTheme.elevated)
                    Capsule().fill(color)
                        .frame(width: max(4, geometry.size.width * min(1, value / max(maximum, 1))))
                }
            }
            .frame(height: 8)
            Text(valueText)
                .font(.system(size: 11, weight: .semibold))
                .monospacedDigit()
                .frame(width: 44, alignment: .trailing)
        }
    }

    private var demoModelFitCard: some View {
        SectionCard("Model Fit", trailing: "Estimate") {
            VStack(alignment: .leading, spacing: 10) {
                selectField("Model", value: fitModel, options: ModelFitEstimator.specs.map(\.displayName)) { fitModel = $0 }
                selectField("Precision", value: fitPrecision, options: ModelFitEstimator.precisions) { fitPrecision = $0 }
                selectField("Target context", value: contextLabel(fitContext),
                            options: ModelFitEstimator.contexts.map(contextLabel)) { label in
                    if let value = ModelFitEstimator.contexts.first(where: { contextLabel($0) == label }) {
                        fitContext = value
                    }
                }
                selectField("KV precision", value: fitKV, options: ModelFitEstimator.kvPrecisions) { fitKV = $0 }
                Divider().overlay(LMTheme.border.opacity(0.6))
                if let estimate = ModelFitEstimator.estimate(
                    modelID: fitModel, precision: fitPrecision, context: fitContext,
                    kvPrecision: fitKV, availableGiB: DemoData.memoryTotalGiB) {
                    HStack(alignment: .firstTextBaseline) {
                        VStack(alignment: .leading, spacing: 3) {
                            Text("Estimated allocation")
                                .font(.system(size: 11))
                                .foregroundStyle(LMTheme.secondary)
                            Text("\(estimate.lowerGiB.formatted(.number.precision(.fractionLength(1))))–\(estimate.upperGiB.formatted(.number.precision(.fractionLength(1)))) GiB")
                                .font(.system(size: 24, weight: .bold))
                                .monospacedDigit()
                        }
                        Spacer()
                        Text(estimate.verdict + "*")
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundStyle(estimate.verdictColor)
                    }
                }
                Text("*Fixture only; calculate from model architecture.")
                    .font(.system(size: 10))
                    .foregroundStyle(LMTheme.secondary)
            }
        }
    }

    private func selectField(_ label: String, value: String, options: [String],
                             onSelect: @escaping (String) -> Void) -> some View {
        SelectField(label: label, value: value, options: options, onSelect: onSelect)
    }

    private func contextLabel(_ value: Int) -> String {
        value >= 1024 ? "\(value / 1024)K" : "\(value)"
    }

    private var demoComparisonCard: some View {
        SectionCard("Model comparison", trailing: "Prior baselines · no live test executed") {
            VStack(alignment: .leading, spacing: 0) {
                HStack(spacing: 8) {
                    Text("MODEL").frame(maxWidth: .infinity, alignment: .leading)
                    Text("RUNTIME").frame(width: 64, alignment: .leading)
                    Text("QUANT").frame(width: 48, alignment: .leading)
                    Text("TTFT").frame(width: 58, alignment: .trailing)
                    Text("PREFILL (t/s)").frame(width: 82, alignment: .trailing)
                    Text("DECODE (t/s)").frame(width: 82, alignment: .trailing)
                    Text("PEAK MLX").frame(width: 76, alignment: .trailing)
                    Text("VERIFICATION").frame(width: 96, alignment: .trailing)
                }
                .font(.system(size: 9, weight: .semibold))
                .tracking(0.4)
                .foregroundStyle(LMTheme.secondary)
                .padding(.bottom, 8)
                ForEach(DemoData.benchmarkRows) { row in
                    HStack(spacing: 8) {
                        Text(row.model)
                            .font(.system(size: 12, weight: .semibold))
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .lineLimit(1)
                        Text(row.runtime).frame(width: 64, alignment: .leading)
                        Text(row.quant).frame(width: 48, alignment: .leading)
                        Text(row.ttft).frame(width: 58, alignment: .trailing)
                        Text(row.prefill).frame(width: 82, alignment: .trailing)
                        Text(row.decode).frame(width: 82, alignment: .trailing)
                        Text(row.peak).frame(width: 76, alignment: .trailing)
                        Text(row.verification)
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundStyle(row.verificationColor)
                            .frame(width: 96, alignment: .trailing)
                    }
                    .font(.system(size: 11))
                    .monospacedDigit()
                    .foregroundStyle(LMTheme.text)
                    .padding(.vertical, 2)
                    Divider().overlay(LMTheme.border.opacity(0.6))
                }
            }
        }
    }

    // MARK: - Live telemetry

    private var liveContent: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 12) {
                MetricCard(title: "Device", value: monitor.deviceInfo.chip,
                           detail: "\(LMFormat.gib(monitor.deviceInfo.memoryBytes)) unified memory",
                           accent: LMTheme.inference, compact: true)
                MetricCard(title: "Test profile", value: selectedProfile.id,
                           detail: selectedProfile.label, accent: LMTheme.compute, compact: true)
                MetricCard(title: "Input / output", value: selectedProfile.tokenSummary,
                           detail: "Tokens", accent: LMTheme.memory, compact: true)
                MetricCard(title: "Cache state", value: "Unknown",
                           detail: "Re-qualify baseline", accent: LMTheme.thermal, compact: true)
            }
            if let runMessage {
                Label(runMessage, systemImage: isRunning ? "hourglass" : "info.circle")
                    .font(.system(size: 12))
                    .foregroundStyle(isRunning ? LMTheme.secondary : LMTheme.thermal)
            }
            HStack(alignment: .top, spacing: 16) {
                liveDecodeThroughputCard
                liveModelFitCard.frame(width: 360)
            }
            liveComparisonCard
        }
    }

    private var liveDecodeThroughputCard: some View {
        let measured = results.filter { $0.status == "Measured" && $0.decodeTokensPerSecond != nil }
        let maximum = measured.compactMap(\.decodeTokensPerSecond).max() ?? 1
        return SectionCard("Decode throughput", trailing: "Measured runs") {
            VStack(alignment: .leading, spacing: 10) {
                if measured.isEmpty {
                    Text("No measured decode results yet. Choose a profile and click Run benchmark.")
                        .font(.system(size: 12))
                        .foregroundStyle(LMTheme.secondary)
                } else {
                    VStack(alignment: .leading, spacing: 12) {
                        ForEach(measured) { result in
                            horizontalBar(
                                label: "\(result.model) · \(result.profileID)",
                                value: result.decodeTokensPerSecond ?? 0,
                                maximum: maximum,
                                color: LMTheme.inference,
                                valueText: (result.decodeTokensPerSecond ?? 0).formatted(.number.precision(.fractionLength(1)))
                            )
                        }
                    }
                }
                if !results.isEmpty {
                    Button("Export manifest") { exportManifest() }
                        .buttonStyle(.plain)
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(LMTheme.inference)
                }
                Text("Runs execute only on explicit click. Failed and timed-out runs stay visible.")
                    .font(.system(size: 10))
                    .foregroundStyle(LMTheme.secondary)
            }
        }
    }

    private var liveModelFitCard: some View {
        let model = monitor.runtimeModelID ?? fitModel
        let estimate = ModelFitEstimator.estimate(
            modelID: model, precision: fitPrecision, context: fitContext,
            kvPrecision: fitKV, availableGiB: Double(monitor.deviceInfo.memoryBytes) / 1_073_741_824)
        return SectionCard("Model Fit", trailing: "Estimate") {
            VStack(alignment: .leading, spacing: 10) {
                selectField("Model", value: model, options: modelOptions) { fitModel = $0 }
                selectField("Precision", value: fitPrecision, options: ModelFitEstimator.precisions) { fitPrecision = $0 }
                selectField("Target context", value: contextLabel(fitContext),
                            options: ModelFitEstimator.contexts.map(contextLabel)) { label in
                    if let value = ModelFitEstimator.contexts.first(where: { contextLabel($0) == label }) {
                        fitContext = value
                    }
                }
                selectField("KV precision", value: fitKV, options: ModelFitEstimator.kvPrecisions) { fitKV = $0 }
                Divider().overlay(LMTheme.border.opacity(0.6))
                if let estimate {
                    HStack(alignment: .firstTextBaseline) {
                        VStack(alignment: .leading, spacing: 3) {
                            Text("Estimated allocation")
                                .font(.system(size: 11))
                                .foregroundStyle(LMTheme.secondary)
                            Text("\(estimate.lowerGiB.formatted(.number.precision(.fractionLength(1))))–\(estimate.upperGiB.formatted(.number.precision(.fractionLength(1)))) GiB")
                                .font(.system(size: 24, weight: .bold))
                                .monospacedDigit()
                        }
                        Spacer()
                        Text(estimate.verdict)
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundStyle(estimate.verdictColor)
                    }
                } else {
                    Text("Estimate unavailable for this model architecture.")
                        .font(.system(size: 11))
                        .foregroundStyle(LMTheme.thermal)
                }
                Text("Range includes runtime buffers and system headroom.")
                    .font(.system(size: 10))
                    .foregroundStyle(LMTheme.secondary)
            }
        }
    }

    private var modelOptions: [String] {
        var options = ModelFitEstimator.specs.map(\.displayName)
        if let connected = monitor.runtimeModelID, !options.contains(connected) {
            options.insert(connected, at: 0)
        }
        return options
    }

    private var liveComparisonCard: some View {
        SectionCard("Model comparison", trailing: "\(results.count) measured run\(results.count == 1 ? "" : "s")") {
            if results.isEmpty {
                Text("No benchmark runs yet. Prior examples are not shown in live mode; run a profile to produce a measured result.")
                    .font(.system(size: 12))
                    .foregroundStyle(LMTheme.secondary)
                    .padding(.vertical, 6)
            } else {
                VStack(alignment: .leading, spacing: 0) {
                    HStack(spacing: 8) {
                        Text("MODEL").frame(maxWidth: .infinity, alignment: .leading)
                        Text("PROFILE").frame(width: 54, alignment: .leading)
                        Text("QUANT").frame(width: 48, alignment: .leading)
                        Text("TTFT").frame(width: 58, alignment: .trailing)
                        Text("PREFILL (t/s)").frame(width: 82, alignment: .trailing)
                        Text("DECODE (t/s)").frame(width: 82, alignment: .trailing)
                        Text("PEAK MLX").frame(width: 76, alignment: .trailing)
                        Text("VERIFICATION").frame(width: 96, alignment: .trailing)
                    }
                    .font(.system(size: 9, weight: .semibold))
                    .tracking(0.4)
                    .foregroundStyle(LMTheme.secondary)
                    .padding(.bottom, 8)
                    ForEach(results) { result in
                        HStack(spacing: 8) {
                            Text(result.model)
                                .font(.system(size: 12, weight: .semibold))
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .lineLimit(1)
                            Text(result.profileID).frame(width: 54, alignment: .leading)
                            Text(result.quant ?? "—").frame(width: 48, alignment: .leading)
                            Text(result.ttftMs.map { "\($0.formatted(.number.precision(.fractionLength(0)))) ms" } ?? "—")
                                .frame(width: 58, alignment: .trailing)
                            Text(result.prefillTokensPerSecond.map { $0.formatted(.number.precision(.fractionLength(0))) } ?? "—")
                                .frame(width: 82, alignment: .trailing)
                            Text(result.decodeTokensPerSecond.map { $0.formatted(.number.precision(.fractionLength(1))) } ?? "—")
                                .frame(width: 82, alignment: .trailing)
                            Text(LMFormat.gib(result.memoryPeakBytes))
                                .frame(width: 76, alignment: .trailing)
                            Text(result.status)
                                .font(.system(size: 11, weight: .semibold))
                                .foregroundStyle(result.status == "Measured" ? LMTheme.inference : LMTheme.thermal)
                                .frame(width: 96, alignment: .trailing)
                        }
                        .font(.system(size: 11))
                        .monospacedDigit()
                        .foregroundStyle(LMTheme.text)
                        .padding(.vertical, 7)
                        if let error = result.error {
                            Text(error)
                                .font(.system(size: 10))
                                .foregroundStyle(LMTheme.thermal)
                                .padding(.bottom, 4)
                        }
                        Divider().overlay(LMTheme.border.opacity(0.6))
                    }
                }
            }
        }
    }

    private func runBenchmark() {
        guard !workspace.isDemo else {
            runMessage = "Illustrative workspace: exit demo mode to run a real benchmark against the connected runtime."
            return
        }
        guard monitor.memoryPressureState != .critical else {
            runMessage = "Critical memory pressure: benchmark cancelled before starting."
            return
        }
        guard let model = monitor.runtimeModelID else {
            runMessage = "No connected model. Start MLX-One and load a model before running a benchmark."
            return
        }
        let runtime = settings.makeRuntime()
        let port = runtime.port
        let key = runtime.key
        runtime.close()
        let quant = monitor.connectedRuntime?.model?.quantization?.bits.map { "Q\($0)" }
        let profile = selectedProfile
        isRunning = true
        runMessage = "Running \(profile.title) on \(model)…"
        runTask = Task {
            let runner = BenchmarkRunner(port: port, key: key, model: model, quant: quant)
            let result = await runner.run(profile: profile)
            guard !Task.isCancelled else {
                isRunning = false
                runMessage = "Benchmark cancelled."
                return
            }
            results.insert(result, at: 0)
            isRunning = false
            if result.status == "Measured" {
                runMessage = "Measured \(profile.title): \(result.decodeTokensPerSecond.map { $0.formatted(.number.precision(.fractionLength(1))) } ?? "—") tok/s decode."
            } else {
                runMessage = "\(result.status): \(result.error ?? "Benchmark did not complete.")"
            }
        }
    }

    private func exportManifest() {
        let manifest: [String: Any] = [
            "generated_at": ISO8601DateFormatter().string(from: Date()),
            "device": monitor.deviceInfo.chip,
            "memory_bytes": monitor.deviceInfo.memoryBytes,
            "runtime": "mlx-one",
            "port": settings.port,
            "results": results.map { result -> [String: Any] in
                [
                    "timestamp": ISO8601DateFormatter().string(from: result.timestamp),
                    "model": result.model,
                    "runtime": result.runtime,
                    "quant": result.quant ?? "",
                    "profile_id": result.profileID,
                    "requested_input_tokens": result.requestedInputTokens,
                    "requested_output_tokens": result.requestedOutputTokens,
                    "prompt_tokens": result.promptTokens ?? -1,
                    "generated_tokens": result.generatedTokens ?? -1,
                    "finish_reason": result.finishReason ?? "",
                    "ttft_ms": result.ttftMs ?? -1,
                    "prefill_tokens_per_second": result.prefillTokensPerSecond ?? -1,
                    "decode_tokens_per_second": result.decodeTokensPerSecond ?? -1,
                    "wall_ms": result.wallMs,
                    "memory_peak_bytes": result.memoryPeakBytes ?? -1,
                    "status": result.status,
                    "error": result.error ?? "",
                    "verification": result.verification,
                ]
            },
        ]
        guard let json = try? JSONSerialization.data(withJSONObject: manifest, options: [.prettyPrinted, .sortedKeys]) else { return }
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.json]
        panel.nameFieldStringValue = "LocalMonitor-benchmark-manifest.json"
        if panel.runModal() == .OK, let url = panel.url {
            try? json.write(to: url)
        }
    }
}
