import SwiftUI

struct ModelArchitectureSpec: Sendable {
    let key: String
    let displayName: String
    let parameters: Double
    let layers: Int
    let attentionLayers: Int
    let kvHeads: Int
    let headDim: Int
    let defaultContext: Int
    let slidingWindow: Int?
    let note: String?
}

struct ModelFitEstimate: Sendable {
    let modelName: String
    let precision: String
    let context: Int
    let kvPrecision: String
    let weightGiB: Double
    let kvGiB: Double
    let lowerGiB: Double
    let upperGiB: Double
    let verdict: String
    let verdictColor: Color
    let assumptions: [String]
}

enum ModelFitEstimator {
    static let specs: [ModelArchitectureSpec] = [
        .init(key: "qwen3.5-0.8b", displayName: "Qwen3.5-0.8B", parameters: 0.8,
              layers: 24, attentionLayers: 24, kvHeads: 8, headDim: 128,
              defaultContext: 32768, slidingWindow: nil, note: nil),
        .init(key: "qwen3-0.6b", displayName: "Qwen3-0.6B", parameters: 0.6,
              layers: 28, attentionLayers: 28, kvHeads: 8, headDim: 128,
              defaultContext: 32768, slidingWindow: nil, note: nil),
        .init(key: "qwen2.5-0.5b", displayName: "Qwen2.5-0.5B", parameters: 0.49,
              layers: 24, attentionLayers: 24, kvHeads: 2, headDim: 64,
              defaultContext: 32768, slidingWindow: nil, note: nil),
        .init(key: "qwen2.5-1.5b", displayName: "Qwen2.5-1.5B", parameters: 1.54,
              layers: 28, attentionLayers: 28, kvHeads: 2, headDim: 128,
              defaultContext: 32768, slidingWindow: nil, note: nil),
        .init(key: "lfm2-350m", displayName: "LFM2-350M", parameters: 0.35,
              layers: 16, attentionLayers: 6, kvHeads: 8, headDim: 64,
              defaultContext: 32768, slidingWindow: nil,
              note: "Hybrid conv/attention: KV estimate uses 6 attention layers."),
        .init(key: "smollm2-1.7b", displayName: "SmolLM2-1.7B", parameters: 1.7,
              layers: 24, attentionLayers: 24, kvHeads: 32, headDim: 64,
              defaultContext: 8192, slidingWindow: nil, note: nil),
        .init(key: "llama-3.2-1b", displayName: "Llama 3.2 1B", parameters: 1.24,
              layers: 16, attentionLayers: 16, kvHeads: 8, headDim: 64,
              defaultContext: 131072, slidingWindow: nil, note: nil),
        .init(key: "gemma-3-1b", displayName: "Gemma 3 1B", parameters: 1.0,
              layers: 26, attentionLayers: 26, kvHeads: 1, headDim: 256,
              defaultContext: 32768, slidingWindow: 512,
              note: "Sliding-window attention: KV estimate caps at 512 tokens."),
        .init(key: "phi-3-mini", displayName: "Phi-3 Mini 4K", parameters: 3.8,
              layers: 32, attentionLayers: 32, kvHeads: 32, headDim: 96,
              defaultContext: 4096, slidingWindow: nil, note: nil),
    ]

    static let precisions = ["BF16", "FP16", "Q8", "Q6", "Q5", "Q4", "Q3", "Q2"]
    static let kvPrecisions = ["FP16", "Q8", "Q4"]
    static let contexts = [4096, 8192, 16384, 32768, 65536, 131072]

    static func spec(for modelID: String) -> ModelArchitectureSpec? {
        let lower = modelID.lowercased()
            .replacingOccurrences(of: " ", with: "-")
            .replacingOccurrences(of: "_", with: "-")
        return specs.first { lower.contains($0.key) }
    }

    static func estimate(modelID: String, precision: String, context: Int,
                         kvPrecision: String, availableGiB: Double) -> ModelFitEstimate? {
        guard let spec = spec(for: modelID) else { return nil }
        let weightBits = bits(for: precision)
        let kvBytes = kvElementBytes(for: kvPrecision)
        let effectiveTokens = spec.slidingWindow.map { min(context, $0) } ?? context
        let weightGiB = spec.parameters * 1_000_000_000 * weightBits / 8 / 1_073_741_824
        let kvGiB = 2 * Double(effectiveTokens) * Double(spec.attentionLayers)
            * Double(spec.kvHeads) * Double(spec.headDim) * kvBytes / 1_073_741_824
        let lower = weightGiB + kvGiB + 0.15
        let upper = weightGiB * 1.08 + kvGiB * 1.15 + 1.25
        let verdict: String
        let color: Color
        if upper <= availableGiB * 0.85 {
            verdict = "Likely fits"
            color = LMTheme.inference
        } else if lower <= availableGiB * 0.85 {
            verdict = "Tight fit"
            color = LMTheme.thermal
        } else {
            verdict = "Unlikely to fit"
            color = LMTheme.critical
        }
        var assumptions = [
            "Weights: \(spec.parameters.formatted(.number.precision(.fractionLength(2))))B parameters × \(weightBits.formatted(.number.precision(.fractionLength(1)))) effective bits.",
            "KV: 2 × \(effectiveTokens.formatted()) tokens × \(spec.attentionLayers) layers × \(spec.kvHeads) KV heads × \(spec.headDim) head dim × \(kvBytes.formatted(.number.precision(.fractionLength(1)))) bytes.",
            "Range adds runtime buffers and system headroom; it is an estimate, not a measured allocation.",
        ]
        if let note = spec.note { assumptions.insert(note, at: 0) }
        if context > spec.defaultContext {
            assumptions.append("Requested context exceeds the model's \(spec.defaultContext.formatted()) token default.")
        }
        return ModelFitEstimate(
            modelName: spec.displayName, precision: precision, context: context,
            kvPrecision: kvPrecision, weightGiB: weightGiB, kvGiB: kvGiB,
            lowerGiB: lower, upperGiB: upper, verdict: verdict, verdictColor: color,
            assumptions: assumptions
        )
    }

    static func bits(for precision: String) -> Double {
        switch precision {
        case "BF16", "FP16": 16
        case "Q8": 8.5
        case "Q6": 6.5
        case "Q5": 5.5
        case "Q4": 4.5
        case "Q3": 3.5
        case "Q2": 2.5
        default: 4.5
        }
    }

    static func kvElementBytes(for precision: String) -> Double {
        switch precision {
        case "FP16": 2
        case "Q8": 1
        case "Q4": 0.5
        default: 1
        }
    }
}

struct ModelFitView: View {
    let monitor: Monitor
    let settings: RuntimeSettings
    let workspace: WorkspaceMode
    @State private var modelID = "Qwen3.5-0.8B"
    @State private var precision = "Q4"
    @State private var context = 32768
    @State private var kvPrecision = "Q8"
    @State private var tokenizers: [MLXTokenizerInfo] = []
    @State private var tokenizerError: String?

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                PageHeader("Model Fit", subtitle: "Architecture-aware memory estimate for a model, context and cache precision") {
                    if workspace.isDemo {
                        IllustrativeChip()
                    }
                    StatusChip(label: "Estimate", color: LMTheme.compute, icon: "function")
                }
                if workspace.isDemo {
                    demoContent
                } else {
                    liveContent
                }
                Text(workspace.isDemo
                     ? "*Fixture only; calculate from model architecture."
                     : "Estimates use known architecture metadata and explicit assumptions. Unknown models report unavailable.")
                    .font(.system(size: 11))
                    .foregroundStyle(LMTheme.secondary)
            }
            .padding(24)
            .frame(maxWidth: 1320)
            .frame(maxWidth: .infinity)
        }
        .task(id: settings.revision) {
            if !workspace.isDemo { await loadTokenizers() }
        }
    }

    private var demoContent: some View {
        HStack(alignment: .top, spacing: 16) {
            estimatorCard
            assumptionsCard.frame(width: 420)
        }
    }

    private var liveContent: some View {
        VStack(alignment: .leading, spacing: 16) {
            if let tokenizerError {
                Label(tokenizerError, systemImage: "exclamationmark.triangle")
                    .foregroundStyle(LMTheme.thermal)
            }
            HStack(alignment: .top, spacing: 16) {
                estimatorCard
                assumptionsCard.frame(width: 420)
            }
        }
    }

    private var availableGiB: Double {
        if workspace.isDemo { return DemoData.memoryTotalGiB }
        return Double(monitor.deviceInfo.memoryBytes) / 1_073_741_824
    }

    private var estimate: ModelFitEstimate? {
        ModelFitEstimator.estimate(modelID: modelID, precision: precision,
                                   context: context, kvPrecision: kvPrecision,
                                   availableGiB: availableGiB)
    }

    private var modelOptions: [String] {
        if workspace.isDemo {
            return ["Qwen3.5-0.8B", "Qwen3-0.6B", "Qwen2.5-0.5B", "LFM2-350M", "SmolLM2-1.7B", "Llama 3.2 1B", "Gemma 3 1B", "Phi-3 Mini 4K"]
        }
        var options = tokenizers.map(\.id)
        if let connected = monitor.runtimeModelID, !options.contains(connected) {
            options.insert(connected, at: 0)
        }
        return options
    }

    private var estimatorCard: some View {
        SectionCard("Model Fit", trailing: "Estimate") {
            VStack(alignment: .leading, spacing: 12) {
                selectorRow("Model", selection: $modelID, options: modelOptions)
                selectorRow("Precision", selection: $precision, options: ModelFitEstimator.precisions)
                selectorRow("Target context", selection: $context, options: ModelFitEstimator.contexts,
                            display: { contextLabel($0) })
                selectorRow("KV precision", selection: $kvPrecision, options: ModelFitEstimator.kvPrecisions)
                Divider().overlay(LMTheme.border.opacity(0.6))
                if let estimate {
                    HStack(alignment: .firstTextBaseline) {
                        VStack(alignment: .leading, spacing: 3) {
                            Text("Estimated allocation")
                                .font(.system(size: 11))
                                .foregroundStyle(LMTheme.secondary)
                            Text("\(estimate.lowerGiB.formatted(.number.precision(.fractionLength(1))))–\(estimate.upperGiB.formatted(.number.precision(.fractionLength(1)))) GiB")
                                .font(.system(size: 26, weight: .bold))
                                .monospacedDigit()
                        }
                        Spacer()
                        Text(estimate.verdict + (workspace.isDemo ? "*" : ""))
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundStyle(estimate.verdictColor)
                    }
                    HStack(spacing: 16) {
                        estimateMetric("Weights", LMFormat.gib(estimate.weightGiB * 1_073_741_824))
                        estimateMetric("KV cache", LMFormat.gib(estimate.kvGiB * 1_073_741_824))
                        estimateMetric("Available", LMFormat.gib(availableGiB * 1_073_741_824))
                    }
                } else {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("Estimate unavailable")
                            .font(.system(size: 14, weight: .semibold))
                            .foregroundStyle(LMTheme.thermal)
                        Text("Architecture metadata is unavailable for this model. Select a known model ID or provide checkpoint metadata.")
                            .font(.system(size: 11))
                            .foregroundStyle(LMTheme.secondary)
                    }
                }
            }
        }
    }

    private func estimateMetric(_ label: String, _ value: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(label).font(.system(size: 10)).foregroundStyle(LMTheme.secondary)
            Text(value).font(.system(size: 12, weight: .semibold)).monospacedDigit()
        }
    }

    private func selectorRow<T: Hashable>(_ label: String, selection: Binding<T>,
                                          options: [T], display: ((T) -> String)? = nil) -> some View {
        SelectField(label: label,
                    value: display?(selection.wrappedValue) ?? "\(selection.wrappedValue)",
                    options: options.map { display?($0) ?? "\($0)" }) { chosen in
            if let match = options.first(where: { (display?($0) ?? "\($0)") == chosen }) {
                selection.wrappedValue = match
            }
        }
    }

    private func contextLabel(_ value: Int) -> String {
        if value >= 1024 { return "\(value / 1024)K" }
        return "\(value)"
    }

    private var assumptionsCard: some View {
        SectionCard("Assumptions & evidence", trailing: workspace.isDemo ? "Fixture" : "Known metadata") {
            VStack(alignment: .leading, spacing: 10) {
                if let estimate {
                    ForEach(Array(estimate.assumptions.enumerated()), id: \.offset) { _, assumption in
                        HStack(alignment: .top, spacing: 7) {
                            Circle().fill(LMTheme.compute).frame(width: 5, height: 5).padding(.top, 5)
                            Text(assumption)
                                .font(.system(size: 11))
                                .foregroundStyle(LMTheme.text.opacity(0.85))
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }
                    Divider().overlay(LMTheme.border.opacity(0.6))
                    Text("Known data: model architecture, precision, context and KV precision. Unknown: runtime allocator behavior and concurrent workloads.")
                        .font(.system(size: 10))
                        .foregroundStyle(LMTheme.secondary)
                } else {
                    Text("No architecture metadata matched this model. The estimator refuses to guess rather than returning a false exact fit.")
                        .font(.system(size: 11))
                        .foregroundStyle(LMTheme.secondary)
                }
            }
        }
    }

    private func loadTokenizers() async {
        let runtime = settings.makeRuntime()
        defer { runtime.close() }
        let result = await runtime.tokenizers()
        switch result {
        case .success(let list):
            tokenizers = list
            tokenizerError = nil
            if let first = list.first, !modelOptions.contains(modelID) {
                modelID = first.id
            }
        case .failure(let error):
            tokenizers = []
            tokenizerError = error.message
        }
    }
}
