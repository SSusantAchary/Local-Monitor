import SwiftUI

struct TokenBudget: Sendable, Equatable {
    let inputTokens: Int
    let outputReserve: Int
    let contextLimit: Int
    let isOverride: Bool

    var availableForInput: Int {
        max(0, contextLimit - outputReserve)
    }

    var remaining: Int {
        contextLimit - inputTokens - outputReserve
    }

    var overflow: Int {
        max(0, -remaining)
    }

    var fits: Bool {
        remaining >= 0
    }

    var isExactFit: Bool {
        remaining == 0
    }
}

enum TokenInputMode: String, CaseIterable, Identifiable {
    case plain = "Plain text"
    case chat = "Chat request"

    var id: Self { self }
}

enum TokenSpecialTokensPolicy: String, CaseIterable, Identifiable {
    case none = "none"
    case tokenizer = "tokenizer"
    case completion = "completion"

    var id: Self { self }

    var label: String {
        switch self {
        case .none: "None"
        case .tokenizer: "Tokenizer default"
        case .completion: "Completion path"
        }
    }
}

enum TokenToolChoice: String, CaseIterable, Identifiable {
    case auto = "auto"
    case none = "none"

    var id: Self { self }
}

enum TokenizerCatalogState: Equatable {
    case idle
    case loading
    case loaded
    case unavailable(String)
}

enum TokenCountState: Equatable {
    case idle
    case counting
    case exact
    case unavailable(String)
}

@MainActor @Observable
final class TokenCalculatorModel {
    var tokenizers: [MLXTokenizerInfo] = []
    var selectedModelID: String? {
        didSet { if isConfigured, oldValue != selectedModelID { scheduleCount() } }
    }
    var tokenizerState: TokenizerCatalogState = .idle
    var mode: TokenInputMode = .plain {
        didSet { if isConfigured, oldValue != mode { scheduleCount() } }
    }
    var plainText = "" {
        didSet { if isConfigured, oldValue != plainText { scheduleCount() } }
    }
    var messages: [MLXChatMessage] = [MLXChatMessage(role: "user", content: "")] {
        didSet { if isConfigured, oldValue != messages { scheduleCount() } }
    }
    var toolsJSON = "" {
        didSet { if isConfigured, oldValue != toolsJSON { scheduleCount() } }
    }
    var toolChoice: TokenToolChoice = .auto {
        didSet { if isConfigured, oldValue != toolChoice { scheduleCount() } }
    }
    var specialTokens: TokenSpecialTokensPolicy = .none {
        didSet { if isConfigured, oldValue != specialTokens { scheduleCount() } }
    }
    var outputReserveText = "512"
    var overrideContextLimit = false
    var contextLimitText = ""
    var result: MLXTokenCountResult?
    var countState: TokenCountState = .idle

    private var runtimeProvider: (() -> MLXOne)?
    private var isConfigured = false
    private var countTask: Task<Void, Never>?
    private var requestGeneration = 0

    var selectedTokenizer: MLXTokenizerInfo? {
        tokenizers.first { $0.id == selectedModelID }
    }

    var outputReserve: Int? {
        guard let value = Int(outputReserveText.trimmingCharacters(in: .whitespacesAndNewlines)),
              value >= 0 else { return nil }
        return value
    }

    var effectiveContextLimit: Int? {
        if overrideContextLimit {
            guard let value = Int(contextLimitText.trimmingCharacters(in: .whitespacesAndNewlines)),
                  value > 0 else { return nil }
            return value
        }
        return selectedTokenizer?.contextLength
    }

    var budget: TokenBudget? {
        guard let result, let outputReserve, let effectiveContextLimit else { return nil }
        return TokenBudget(inputTokens: result.tokenCount, outputReserve: outputReserve,
                           contextLimit: effectiveContextLimit, isOverride: overrideContextLimit)
    }

    var inputByteCount: Int {
        switch mode {
        case .plain:
            return plainText.utf8.count
        case .chat:
            let messageBytes = messages.reduce(0) { $0 + $1.content.utf8.count }
            return messageBytes + toolsJSON.utf8.count
        }
    }

    var exactnessLabel: String {
        switch mode {
        case .plain:
            return "Exact — selected model tokenizer"
        case .chat:
            return "Exact — selected model tokenizer and runtime chat template"
        }
    }

    func configure(runtimeProvider: @escaping () -> MLXOne) {
        self.runtimeProvider = runtimeProvider
        isConfigured = true
        scheduleCount()
    }

    func loadTokenizers() async {
        guard let runtime = runtimeProvider?() else {
            tokenizerState = .unavailable("Runtime settings are unavailable.")
            return
        }
        defer { runtime.close() }
        isConfigured = false
        tokenizerState = .loading
        let response = await runtime.tokenizers()
        switch response {
        case .success(let list):
            tokenizers = list
            if let selectedModelID, list.contains(where: { $0.id == selectedModelID }) {
                // Keep the user's selection across refreshes.
            } else {
                selectedModelID = list.first?.id
            }
            if list.isEmpty {
                tokenizerState = .unavailable("No tokenizer is available from this runtime.")
                result = nil
                countState = .unavailable("No tokenizer is available from this runtime.")
            } else {
                tokenizerState = .loaded
            }
        case .failure(let error):
            tokenizers = []
            tokenizerState = .unavailable(error.message)
            result = nil
            countState = .unavailable(error.message)
        }
        isConfigured = true
        scheduleCount()
    }

    func cancel() {
        countTask?.cancel()
        countTask = nil
    }

    func scheduleCount() {
        guard isConfigured else { return }
        countTask?.cancel()
        requestGeneration += 1
        let generation = requestGeneration
        guard let request = buildRequest() else { return }
        countState = .counting
        countTask = Task { [weak self] in
            do {
                try await Task.sleep(for: .milliseconds(300))
            } catch {
                return
            }
            guard !Task.isCancelled, let self else { return }
            await self.performCount(request, generation: generation)
        }
    }

    private func buildRequest() -> MLXTokenCountRequest? {
        guard let selectedModelID, let selectedTokenizer else {
            result = nil
            countState = .unavailable("Select an available tokenizer.")
            return nil
        }
        if inputByteCount > 1024 * 1024 {
            result = nil
            countState = .unavailable("Input exceeds the 1 MiB counting limit.")
            return nil
        }
        switch mode {
        case .plain:
            return MLXTokenCountRequest(
                model: selectedModelID,
                mode: "plain",
                text: plainText,
                messages: nil,
                tools: nil,
                toolChoice: nil,
                parallelToolCalls: nil,
                addGenerationPrompt: false,
                specialTokens: specialTokens.rawValue,
                reasoningEffort: nil,
                includeTokenIDs: false
            )
        case .chat:
            let nonEmpty = messages.filter {
                !$0.content.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            }
            guard !nonEmpty.isEmpty else {
                result = nil
                countState = .unavailable("Add at least one non-empty message.")
                return nil
            }
            var tools: [MLXToolDefinition]?
            let trimmedTools = toolsJSON.trimmingCharacters(in: .whitespacesAndNewlines)
            if !trimmedTools.isEmpty {
                guard selectedTokenizer.toolsSupported else {
                    result = nil
                    countState = .unavailable("Tools are not supported by this tokenizer.")
                    return nil
                }
                do {
                    let decoded = try JSONDecoder().decode(
                        [MLXToolDefinition].self, from: Data(trimmedTools.utf8))
                    tools = decoded.isEmpty ? nil : decoded
                } catch {
                    result = nil
                    countState = .unavailable("Tools JSON is invalid: \(error.localizedDescription)")
                    return nil
                }
            }
            return MLXTokenCountRequest(
                model: selectedModelID,
                mode: "chat",
                text: nil,
                messages: nonEmpty,
                tools: tools,
                toolChoice: tools == nil ? nil : toolChoice.rawValue,
                parallelToolCalls: nil,
                addGenerationPrompt: true,
                specialTokens: "none",
                reasoningEffort: nil,
                includeTokenIDs: false
            )
        }
    }

    private func performCount(_ request: MLXTokenCountRequest, generation: Int) async {
        guard let runtime = runtimeProvider?() else {
            result = nil
            countState = .unavailable("Runtime settings are unavailable.")
            return
        }
        defer { runtime.close() }
        let response = await runtime.countTokens(request)
        guard !Task.isCancelled, generation == requestGeneration else { return }
        switch response {
        case .success(let value):
            result = value
            countState = .exact
        case .failure(let error):
            result = nil
            countState = .unavailable(error.message)
        }
    }
}

struct TokenCalculatorView: View {
    let settings: RuntimeSettings
    @State private var model = TokenCalculatorModel()

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                HStack(alignment: .firstTextBaseline) {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("Token Calculator").font(.largeTitle.bold())
                        Text("Counts run locally through MLX-One. Entered text stays in memory only.")
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                    if model.tokenizerState == .loading {
                        ProgressView().controlSize(.small)
                    }
                }
                switch model.tokenizerState {
                case .idle, .loading:
                    ProgressView("Loading tokenizers…")
                        .frame(maxWidth: .infinity, minHeight: 180)
                case .unavailable(let message):
                    ContentUnavailableView {
                        Label("Tokenizer unavailable", systemImage: "textformat.abc")
                    } description: {
                        Text(message)
                    } actions: {
                        Button("Retry") {
                            Task { await model.loadTokenizers() }
                        }
                        SettingsLink { Text("Connection Settings") }
                    }
                case .loaded:
                    modelSection
                    inputSection
                    budgetSection
                    resultsSection
                    privacyNote
                }
            }
            .padding(24)
            .frame(maxWidth: 920)
            .frame(maxWidth: .infinity)
        }
        .frame(minWidth: 570, minHeight: 450)
        .task(id: settings.revision) {
            model.configure { settings.makeRuntime() }
            await model.loadTokenizers()
        }
        .onDisappear { model.cancel() }
    }

    private var modelSection: some View {
        GroupBox {
            VStack(alignment: .leading, spacing: 10) {
                Picker("Model", selection: $model.selectedModelID) {
                    ForEach(model.tokenizers) { tokenizer in
                        Text(tokenizer.id).tag(Optional(tokenizer.id))
                    }
                }
                if let tokenizer = model.selectedTokenizer {
                    LabeledContent("Model ID", value: tokenizer.id)
                    LabeledContent("Architecture", value: tokenizer.architecture)
                    LabeledContent("Tokenizer revision", value: shortRevision(tokenizer.revision))
                    LabeledContent("Tokenizer identity", value: shortRevision(tokenizer.tokenizerIdentity))
                    LabeledContent("Effective context limit", value: contextLimitLabel(tokenizer))
                    LabeledContent("Chat template", value: tokenizer.chatTemplateAvailable ? "Available" : "Unavailable")
                    LabeledContent("Tool definitions", value: tokenizer.toolsSupported ? "Supported" : "Unsupported")
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .monospacedDigit()
        } label: {
            Label("Model", systemImage: "cube")
        }
    }

    private var inputSection: some View {
        GroupBox {
            VStack(alignment: .leading, spacing: 12) {
                Picker("Input mode", selection: $model.mode) {
                    ForEach(TokenInputMode.allCases) { mode in
                        Text(mode.rawValue).tag(mode)
                    }
                }
                .pickerStyle(.segmented)
                switch model.mode {
                case .plain:
                    plainInput
                case .chat:
                    chatInput
                }
                HStack {
                    Text("Input size")
                    Spacer()
                    Text(ByteCountFormatter.string(fromByteCount: Int64(model.inputByteCount), countStyle: .file))
                        .monospacedDigit()
                        .foregroundStyle(model.inputByteCount > 1024 * 1024 ? .red : .secondary)
                }
                .font(.caption)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        } label: {
            Label("Input", systemImage: "text.alignleft")
        }
    }

    private var plainInput: some View {
        VStack(alignment: .leading, spacing: 10) {
            textEditor(text: $model.plainText,
                       placeholder: "Paste or type text to count…",
                       minHeight: 160)
            Picker("Special-token policy", selection: $model.specialTokens) {
                ForEach(TokenSpecialTokensPolicy.allCases) { policy in
                    Text(policy.label).tag(policy)
                }
            }
            Text("Plain text counts the selected tokenizer's encoding. Completion path matches MLX-One's raw completion preparation, including required BOS tokens.")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
    }

    private var chatInput: some View {
        VStack(alignment: .leading, spacing: 12) {
            ForEach($model.messages) { $message in
                VStack(alignment: .leading, spacing: 6) {
                    HStack {
                        Picker("Role", selection: $message.role) {
                            Text("System").tag("system")
                            Text("User").tag("user")
                            Text("Assistant").tag("assistant")
                        }
                        .labelsHidden()
                        .frame(width: 130)
                        Spacer()
                        Button(role: .destructive) {
                            model.messages.removeAll { $0.id == message.id }
                        } label: {
                            Label("Remove", systemImage: "trash")
                        }
                        .labelStyle(.iconOnly)
                        .help("Remove message")
                    }
                    textEditor(text: $message.content,
                               placeholder: "Message content…",
                               minHeight: 72)
                }
                .padding(10)
                .background(Color(nsColor: .controlBackgroundColor), in: RoundedRectangle(cornerRadius: 8))
            }
            Button {
                model.messages.append(MLXChatMessage(role: "user", content: ""))
            } label: {
                Label("Add message", systemImage: "plus")
            }
            VStack(alignment: .leading, spacing: 6) {
                Text("Tool definitions (JSON, optional)").font(.caption.bold()).foregroundStyle(.secondary)
                textEditor(text: $model.toolsJSON,
                           placeholder: "[{\"type\":\"function\",\"function\":{\"name\":\"get_weather\",\"parameters\":{\"type\":\"object\"}}}]",
                           minHeight: 90)
                if let tokenizer = model.selectedTokenizer, !tokenizer.toolsSupported,
                   !model.toolsJSON.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    Label("Tools are not supported by this tokenizer.", systemImage: "exclamationmark.triangle")
                        .font(.caption)
                        .foregroundStyle(.orange)
                }
                Picker("Tool choice", selection: $model.toolChoice) {
                    ForEach(TokenToolChoice.allCases) { choice in
                        Text(choice.rawValue).tag(choice)
                    }
                }
                .disabled(model.toolsJSON.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
            Text("Chat mode uses the same template, options, and generation prefix as MLX-One inference. The final encoded sequence is counted as a whole.")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
    }

    private var budgetSection: some View {
        GroupBox {
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    Text("Output reserve")
                    Spacer()
                    TextField("512", text: $model.outputReserveText)
                        .frame(width: 100)
                        .multilineTextAlignment(.trailing)
                        .monospacedDigit()
                    Text("tokens").foregroundStyle(.secondary)
                }
                Toggle("Override context limit", isOn: $model.overrideContextLimit)
                if model.overrideContextLimit {
                    HStack {
                        Text("Context limit")
                        Spacer()
                        TextField("Planning override", text: $model.contextLimitText)
                            .frame(width: 140)
                            .multilineTextAlignment(.trailing)
                            .monospacedDigit()
                        Text("tokens").foregroundStyle(.secondary)
                    }
                    Label("Planning override — not the model's reported limit.", systemImage: "pencil")
                        .font(.caption)
                        .foregroundStyle(.orange)
                }
                LabeledContent("Effective context limit", value: effectiveLimitLabel)
                if model.outputReserve == nil {
                    Text("Enter a non-negative output reserve.")
                        .font(.caption)
                        .foregroundStyle(.orange)
                }
                if model.overrideContextLimit && model.effectiveContextLimit == nil {
                    Text("Enter a positive context limit override.")
                        .font(.caption)
                        .foregroundStyle(.orange)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .monospacedDigit()
        } label: {
            Label("Budget", systemImage: "slider.horizontal.3")
        }
    }

    private var resultsSection: some View {
        GroupBox {
            VStack(alignment: .leading, spacing: 10) {
                switch model.countState {
                case .idle:
                    Text("Enter text or a chat request to count tokens.")
                        .foregroundStyle(.secondary)
                case .counting:
                    ProgressView("Counting…")
                case .unavailable(let message):
                    Label(message, systemImage: "exclamationmark.triangle")
                        .foregroundStyle(.orange)
                case .exact:
                    if let result = model.result {
                        exactResults(result)
                    }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .monospacedDigit()
        } label: {
            Label("Result", systemImage: "number")
        }
    }

    @ViewBuilder
    private func exactResults(_ result: MLXTokenCountResult) -> some View {
        Label(model.exactnessLabel, systemImage: "checkmark.seal")
            .font(.callout)
            .foregroundStyle(.teal)
        LabeledContent("Input tokens", value: result.tokenCount.formatted())
        LabeledContent("Output reserve", value: model.outputReserve?.formatted() ?? "—")
        LabeledContent("Effective context limit", value: effectiveLimitLabel)
        if let budget = model.budget {
            LabeledContent("Available for input", value: budget.availableForInput.formatted())
            LabeledContent("Remaining context", value: remainingLabel(budget))
            fitLabel(budget)
        } else {
            Text("Enter a valid output reserve and context limit to compute fit.")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        if !result.breakdown.isEmpty {
            Divider()
            Text("Formatted input breakdown").font(.caption.bold()).foregroundStyle(.secondary)
            ForEach(result.breakdown) { item in
                HStack {
                    Text(item.label)
                    if let role = item.role, role != "total" {
                        Text("(\(role))").foregroundStyle(.secondary)
                    }
                    Spacer()
                    Text(item.cumulativeTokens.formatted()).monospacedDigit()
                }
                .font(.callout)
            }
            Text("Counts are cumulative through each message; the final row is the whole formatted input.")
                .font(.caption)
                .foregroundStyle(.secondary)
            if result.breakdownTruncated == true {
                Text("Breakdown is limited to the first 32 messages; the total still covers the full input.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        if let revision = result.tokenizerRevision {
            LabeledContent("Tokenizer revision", value: shortRevision(revision))
                .font(.caption)
                .foregroundStyle(.secondary)
        }
    }

    private var privacyNote: some View {
        Label("Text is kept in memory only. No history, logs, analytics, exports, or clipboard reads.",
              systemImage: "lock")
            .font(.caption)
            .foregroundStyle(.secondary)
    }

    private func textEditor(text: Binding<String>, placeholder: String, minHeight: CGFloat) -> some View {
        ZStack(alignment: .topLeading) {
            if text.wrappedValue.isEmpty {
                Text(placeholder)
                    .foregroundStyle(.tertiary)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 10)
                    .allowsHitTesting(false)
            }
            TextEditor(text: text)
                .font(.body.monospaced())
                .scrollContentBackground(.hidden)
                .padding(4)
                .frame(minHeight: minHeight)
                .background(Color(nsColor: .textBackgroundColor), in: RoundedRectangle(cornerRadius: 6))
                .overlay(RoundedRectangle(cornerRadius: 6).stroke(Color(nsColor: .separatorColor)))
        }
    }

    private var effectiveLimitLabel: String {
        guard let limit = model.effectiveContextLimit else { return "Unavailable" }
        let value = limit.formatted()
        return model.overrideContextLimit ? "\(value) (planning override)" : value
    }

    private func contextLimitLabel(_ tokenizer: MLXTokenizerInfo) -> String {
        guard let limit = tokenizer.contextLength else { return "Unavailable" }
        return limit.formatted()
    }

    private func remainingLabel(_ budget: TokenBudget) -> String {
        if budget.remaining < 0 {
            return "Overflow by \(budget.overflow.formatted())"
        }
        if budget.remaining == 0 {
            return "Exact fit"
        }
        return "\(budget.remaining.formatted()) remaining"
    }

    @ViewBuilder
    private func fitLabel(_ budget: TokenBudget) -> some View {
        if budget.remaining < 0 {
            Label("Overflow by \(budget.overflow.formatted()) tokens", systemImage: "exclamationmark.triangle.fill")
                .foregroundStyle(.red)
        } else if budget.remaining == 0 {
            Label("Exact fit", systemImage: "checkmark.circle.fill")
                .foregroundStyle(.teal)
        } else {
            Label("Fits with \(budget.remaining.formatted()) tokens remaining", systemImage: "checkmark.circle")
                .foregroundStyle(.teal)
        }
    }

    private func shortRevision(_ value: String?) -> String {
        guard let value, !value.isEmpty else { return "—" }
        return String(value.prefix(12))
    }
}
