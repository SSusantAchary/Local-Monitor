import SwiftUI

struct ModelsView: View {
    let monitor: Monitor
    let settings: RuntimeSettings
    @State private var tokenizers: [MLXTokenizerInfo] = []
    @State private var tokenizerError: String?
    @State private var recentModels: [ModelTokenRollup] = []
    @State private var showCalculator = false

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                PageHeader("Models", subtitle: "Installed, loaded and recently used models") {
                    Button {
                        showCalculator = true
                    } label: {
                        Label("Token Calculator", systemImage: "number")
                    }
                }
                loadedModelCard
                tokenizerCatalogCard
                recentModelsCard
                Text("Model catalog discovery is limited to runtime-reported models and tokenizer artifacts in this build. No model weights are read into memory.")
                    .font(.caption)
                    .foregroundStyle(LMTheme.secondary)
            }
            .padding(24)
            .frame(maxWidth: 1280)
            .frame(maxWidth: .infinity)
        }
        .task(id: settings.revision) {
            await loadTokenizers()
        }
        .task {
            await loadRecentModels()
        }
        .sheet(isPresented: $showCalculator) {
            TokenCalculatorView(settings: settings)
                .frame(minWidth: 900, minHeight: 700)
        }
    }

    private var loadedModelCard: some View {
        SectionCard("Loaded model", trailing: monitor.runtimeIsConnected ? "mlx-one" : "No runtime") {
            if let runtime = monitor.connectedRuntime, let model = runtime.model {
                VStack(alignment: .leading, spacing: 10) {
                    HStack(alignment: .firstTextBaseline) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(model.id ?? "Model ID unavailable").font(.title3.bold())
                            Text("\(model.architecture ?? "architecture unavailable") · \(model.quantization?.bits.map { "\($0)-bit" } ?? "precision unavailable")")
                                .font(.callout)
                                .foregroundStyle(LMTheme.secondary)
                        }
                        Spacer()
                        StatusChip(label: runtime.isIdle ? "Ready" : "Active",
                                   color: runtime.isIdle ? LMTheme.secondary : LMTheme.inference,
                                   icon: runtime.isIdle ? "pause.circle" : "waveform")
                    }
                    Grid(alignment: .leading, horizontalSpacing: 24, verticalSpacing: 8) {
                        GridRow {
                            Text("Context capacity").foregroundStyle(LMTheme.secondary)
                            Text("Revision").foregroundStyle(LMTheme.secondary)
                            Text("Runtime").foregroundStyle(LMTheme.secondary)
                        }
                        .font(.caption)
                        GridRow {
                            Text(LMFormat.count(runtime.contextCapacity)).monospacedDigit()
                            Text(model.revision.map { String($0.prefix(12)) } ?? "—").monospacedDigit()
                            Text("mlx-one").monospacedDigit()
                        }
                        .font(.callout)
                    }
                    Text("Loaded model metadata is reported by the connected runtime. Tokenizer artifacts are listed below.")
                        .font(.caption)
                        .foregroundStyle(LMTheme.secondary)
                }
            } else {
                VStack(alignment: .leading, spacing: 8) {
                    Text("No connected model").font(.headline)
                    Text("Start MLX-One or check the connection settings to see the loaded model.")
                        .font(.callout)
                        .foregroundStyle(LMTheme.secondary)
                }
            }
        }
    }

    private var tokenizerCatalogCard: some View {
        SectionCard("Tokenizer catalog", trailing: "\(tokenizers.count) available") {
            if let tokenizerError {
                Label(tokenizerError, systemImage: "exclamationmark.triangle")
                    .foregroundStyle(LMTheme.thermal)
            } else if tokenizers.isEmpty {
                Text("No tokenizer artifacts reported by the runtime.")
                    .font(.callout)
                    .foregroundStyle(LMTheme.secondary)
            } else {
                VStack(alignment: .leading, spacing: 8) {
                    ForEach(tokenizers) { tokenizer in
                        HStack(alignment: .firstTextBaseline, spacing: 12) {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(tokenizer.id).font(.callout.weight(.semibold)).lineLimit(1)
                                Text("\(tokenizer.architecture) · context \(LMFormat.count(tokenizer.contextLength)) · revision \(tokenizer.revision.map { String($0.prefix(12)) } ?? "—")")
                                    .font(.caption)
                                    .foregroundStyle(LMTheme.secondary)
                            }
                            Spacer()
                            StatusChip(label: tokenizer.chatTemplateAvailable ? "Chat template" : "No template",
                                       color: tokenizer.chatTemplateAvailable ? LMTheme.inference : LMTheme.secondary)
                            StatusChip(label: tokenizer.toolsSupported ? "Tools" : "No tools",
                                       color: tokenizer.toolsSupported ? LMTheme.compute : LMTheme.secondary)
                        }
                        .padding(.vertical, 4)
                    }
                }
            }
        }
    }

    private var recentModelsCard: some View {
        SectionCard("Recently used models", trailing: "Last 7 days") {
            if recentModels.isEmpty {
                Text("No recent model usage in local history.")
                    .font(.callout)
                    .foregroundStyle(LMTheme.secondary)
            } else {
                Table(recentModels) {
                    TableColumn("Model", value: \.modelId)
                    TableColumn("Requests") { row in
                        Text(row.requestCount.formatted()).monospacedDigit()
                    }
                    TableColumn("Input") { row in
                        Text(row.promptTokens.formatted()).monospacedDigit()
                    }
                    TableColumn("Reused") { row in
                        Text(row.reusedTokens.formatted()).monospacedDigit()
                    }
                    TableColumn("Output") { row in
                        Text(row.generatedTokens.formatted()).monospacedDigit()
                    }
                    TableColumn("Decode") { row in
                        Text(LMFormat.tokenRate(row.decodeTokensPerSecond)).monospacedDigit()
                    }
                }
                .frame(minHeight: 120)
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
        case .failure(let error):
            tokenizers = []
            tokenizerError = error.message
        }
    }

    private func loadRecentModels() async {
        guard let store = monitor.historyStoreForQueries() else { return }
        let end = Date()
        let start = end.addingTimeInterval(-7 * 86400)
        do {
            let data = try await Task.detached(priority: .utility) {
                try store.timeline(start: start, end: end, maxPoints: 200)
            }.value
            recentModels = data.modelRollups
        } catch {
            recentModels = []
        }
    }
}
