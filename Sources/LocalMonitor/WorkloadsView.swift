import SwiftUI

struct WorkloadsView: View {
    let state: MLXOne.State
    let updatedAt: Date?
    let history: TokenHistory
    let onOpenCalculator: () -> Void

    var body: some View {
        Group {
            switch state {
            case .connecting:
                ContentUnavailableView("Connecting to MLX-One", systemImage: "bolt.horizontal")
            case .offline:
                unavailable("Local runtime unavailable", description: "Start MLX-One or check the port in Settings.")
            case .timedOut:
                unavailable("MLX-One timed out", description: "The runtime did not answer before the request deadline. Host monitoring continues.")
            case .unauthorized:
                unavailable("MLX-One requires authentication", description: "Update the API key in Settings.")
            case .incompatible:
                unavailable("Runtime telemetry unavailable", description: "Check that this port serves a compatible MLX-One runtime.")
            case .connected(let runtime):
                ScrollView {
                    VStack(alignment: .leading, spacing: 20) {
                        HStack(alignment: .firstTextBaseline) {
                            Text("Workloads").font(.largeTitle.bold())
                            Spacer()
                            Button {
                                onOpenCalculator()
                            } label: {
                                Label("Token Calculator", systemImage: "number")
                            }
                            if let updatedAt {
                                Text("Updated \(updatedAt, format: .dateTime.hour().minute().second())")
                                    .font(.callout.monospacedDigit())
                                    .foregroundStyle(.secondary)
                            }
                        }
                        modelSection(runtime)
                        schedulerSection(runtime)
                        cacheSection(runtime)
                        activeRequestSection(runtime)
                        completedSection(runtime)
                        recentRequestsSection(runtime)
                        tokenHistorySection(history)
                    }
                    .padding(24)
                    .frame(maxWidth: 920)
                    .frame(maxWidth: .infinity)
                }
            }
        }
        .frame(minWidth: 570, minHeight: 450)
    }

    private func unavailable(_ title: String, description: String) -> some View {
        ContentUnavailableView {
            Label(title, systemImage: "bolt.slash")
        } description: {
            Text(description)
        } actions: {
            SettingsLink { Text("Connection Settings") }
        }
    }

    private func modelSection(_ runtime: MLXRuntime) -> some View {
        GroupBox {
            VStack(alignment: .leading, spacing: 8) {
                Text(runtime.model?.id ?? "No model loaded")
                    .font(.title3.bold())
                    .textSelection(.enabled)
                LabeledContent("State", value: modelState(runtime))
                LabeledContent("Architecture", value: runtime.model?.architecture ?? "—")
                LabeledContent("Context capacity", value: count(runtime.contextCapacity))
                LabeledContent("Quantization", value: quantization(runtime.model?.quantization))
                LabeledContent("Revision", value: shortRevision(runtime.model?.revision))
                LabeledContent("Backend", value: runtime.backend ?? "—")
                LabeledContent("Device", value: runtime.device ?? "—")
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .monospacedDigit()
        } label: {
            Label("Model", systemImage: "cube")
        }
    }

    private func schedulerSection(_ runtime: MLXRuntime) -> some View {
        GroupBox {
            VStack(alignment: .leading, spacing: 8) {
                LabeledContent("Active slots", value: slots(runtime.scheduler))
                LabeledContent("Queue", value: queue(runtime.scheduler))
                LabeledContent("Completed", value: count(runtime.scheduler?.completedRequests))
                LabeledContent("Failed", value: count(runtime.scheduler?.failedRequests))
                LabeledContent("Cancelled", value: count(runtime.scheduler?.cancelledRequests))
                LabeledContent("Timed out", value: count(runtime.scheduler?.timedOutRequests))
                LabeledContent("Rejected", value: count(runtime.scheduler?.rejectedRequests))
                LabeledContent("TTFT p50", value: measure(runtime.scheduler?.ttftP50Ms, unit: "ms"))
                LabeledContent("Latency p50 / p95", value: latency(runtime.scheduler))
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .monospacedDigit()
        } label: {
            Label("Scheduler", systemImage: "square.stack.3d.up")
        }
    }

    private func cacheSection(_ runtime: MLXRuntime) -> some View {
        GroupBox {
            VStack(alignment: .leading, spacing: 8) {
                LabeledContent("Physical KV cache", value: memory(runtime.cache?.physicalBytes))
                LabeledContent("Logical KV cache", value: memory(runtime.cache?.logicalBytes))
                LabeledContent("Allocated KV cache", value: memory(runtime.cache?.allocatedBytes))
                LabeledContent("Cache budget", value: memory(runtime.cache?.budgetBytes))
                LabeledContent("Prefix entries", value: count(runtime.cache?.prefixEntries))
                LabeledContent("Prefix hits / misses", value: prefixLookups(runtime.cache))
                LabeledContent("Prefix hit rate", value: percent(runtime.cache?.prefixHitRate))
                LabeledContent("Reused prefix tokens", value: count(runtime.cache?.prefixTokensReused))
                LabeledContent("Active handles", value: count(runtime.cache?.activeHandles))
                LabeledContent("Backend", value: runtime.cache?.backend ?? runtime.server?.cacheBackend ?? "—")
                LabeledContent("Block size", value: count(runtime.cache?.blockSizeTokens))
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .monospacedDigit()
        } label: {
            Label("KV cache", systemImage: "memorychip")
        }
    }

    private func activeRequestSection(_ runtime: MLXRuntime) -> some View {
        GroupBox("Active request") {
            VStack(alignment: .leading, spacing: 10) {
                if let request = runtime.activeRequest {
                    let phase = runtime.phase
                    Label(phase.label, systemImage: phaseIcon(phase))
                        .font(.headline)
                        .foregroundStyle(phaseColor(phase))
                    Text(phase.detail)
                        .font(.callout)
                        .foregroundStyle(.secondary)
                    if let generated = request.generatedTokens, let maximum = request.maxTokens,
                       maximum > 0 {
                        ProgressView(value: Double(min(generated, maximum)), total: Double(maximum)) {
                            Text("Generated tokens")
                        } currentValueLabel: {
                            Text("\(generated.formatted()) / \(maximum.formatted())")
                        }
                        .accessibilityLabel("Generated tokens")
                        .accessibilityValue("\(generated) of \(maximum)")
                    }
                    LabeledContent("Request ID", value: shortID(request.requestID))
                    LabeledContent("Model", value: request.modelID ?? runtime.model?.id ?? "—")
                    LabeledContent("Phase", value: phase.label)
                    tokenSubheading("Input tokens")
                    LabeledContent("Prompt tokens", value: count(request.promptTokens))
                    LabeledContent("Reused prefix tokens", value: count(request.reusedPromptTokens))
                    LabeledContent("Newly evaluated tokens", value: count(request.actualPrefillTokens))
                    Text("Reused prefix tokens are included in prompt tokens. Newly evaluated tokens are shown only when MLX-One reports actual prefill tokens.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    tokenSubheading("Output tokens")
                    LabeledContent("Generated tokens", value: capacity(request.generatedTokens, request.maxTokens))
                    LabeledContent("Output limit", value: count(request.maxTokens))
                    tokenSubheading("Context occupancy")
                    LabeledContent("Context tokens", value: capacity(request.contextUsed, runtime.contextCapacity))
                    contextWarning(runtime, used: request.contextUsed)
                    tokenSubheading("Speed")
                    LabeledContent("Prefill", value: measure(request.prefillTokensPerSecond, unit: "tok/s"))
                    LabeledContent("Decode", value: measure(request.decodeTokensPerSecond, unit: "tok/s"))
                    tokenSubheading("Latency")
                    LabeledContent("Model TTFT", value: measure(request.timeToFirstTokenMs, unit: "ms"))
                    LabeledContent("Queue wait", value: measure(request.queueMs, unit: "ms"))
                    Text("Live rates are estimates from the active request. Model TTFT is engine execution start to first accepted model output token; queue wait is enqueue to execution admission.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                } else if runtime.isIdle {
                    Label("Idle", systemImage: "pause.circle")
                        .font(.headline)
                    Text("Model loaded; no active or queued requests.")
                        .foregroundStyle(.secondary)
                } else if !runtime.hasModel {
                    Label("No model loaded", systemImage: "cube.transparent")
                        .font(.headline)
                    Text("MLX-One is running without a loaded model.")
                        .foregroundStyle(.secondary)
                } else {
                    Label("Active request details unavailable", systemImage: "questionmark.circle")
                        .font(.headline)
                    Text("The scheduler reports activity, but this runtime build did not include active request fields.")
                        .foregroundStyle(.secondary)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .monospacedDigit()
        }
    }

    private func completedSection(_ runtime: MLXRuntime) -> some View {
        GroupBox("Latest completed request") {
            VStack(alignment: .leading, spacing: 8) {
                if hasCompletedMetrics(runtime.completed) {
                    tokenSubheading("Input tokens")
                    LabeledContent("Prompt tokens", value: count(runtime.completed.promptTokens))
                    LabeledContent("Reused prefix tokens", value: count(runtime.completed.reusedPromptTokens))
                    LabeledContent("Newly evaluated tokens", value: count(runtime.completedNewlyEvaluatedTokens))
                    Text("Reused prefix tokens are included in prompt tokens.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    tokenSubheading("Output tokens")
                    LabeledContent("Generated tokens", value: count(runtime.completed.generatedTokens))
                    LabeledContent("Finish reason", value: runtime.latestFinishReason ?? "—")
                    if runtime.completed.draftedTokens != nil
                        || runtime.completed.acceptedDraftTokens != nil
                        || runtime.completed.rejectedDraftTokens != nil {
                        tokenSubheading("Speculative tokens (separate from emitted output)")
                        LabeledContent("Drafted", value: count(runtime.completed.draftedTokens))
                        LabeledContent("Accepted", value: count(runtime.completed.acceptedDraftTokens))
                        LabeledContent("Rejected", value: count(runtime.completed.rejectedDraftTokens))
                    }
                    tokenSubheading("Context occupancy")
                    LabeledContent("Context tokens", value: capacity(runtime.completed.contextUsed, runtime.contextCapacity))
                    contextWarning(runtime, used: runtime.completed.contextUsed)
                    tokenSubheading("Speed")
                    LabeledContent("Prefill", value: measure(runtime.completed.promptTokensPerSecond, unit: "tok/s"))
                    LabeledContent("Decode", value: measure(runtime.completed.decodeTokensPerSecond, unit: "tok/s"))
                    LabeledContent("Overall", value: measure(runtime.completed.tokensPerSecond, unit: "tok/s"))
                    tokenSubheading("Latency")
                    LabeledContent("Model TTFT", value: measure(runtime.completed.timeToFirstTokenMs, unit: "ms"))
                    LabeledContent("Server text TTFT", value: measure(runtime.completed.serverTextTtftMs, unit: "ms"))
                    LabeledContent("Queue wait", value: measure(runtime.completed.queueMs, unit: "ms"))
                    LabeledContent("End-to-end", value: measure(runtime.completed.generationLatencyMs, unit: "ms"))
                    LabeledContent("Prefill time", value: measure(runtime.completed.prefillMs, unit: "ms"))
                    LabeledContent("Decode time", value: measure(runtime.completed.decodeMs, unit: "ms"))
                    tokenSubheading("Memory and cache")
                    LabeledContent("Memory used", value: memory(runtime.completed.memoryUsedBytes))
                    LabeledContent("Memory peak", value: memory(runtime.completed.memoryPeakBytes))
                    LabeledContent("Cache bytes", value: memory(runtime.completed.cacheBytes))
                    LabeledContent("Cache backend", value: runtime.completed.cacheBackend ?? "—")
                    Text("Model TTFT: engine execution start to first accepted model output token. Server text TTFT: first visible text token. Queue wait: enqueue to execution admission. End-to-end: whole engine request wall time.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                } else {
                    Text("No completed request metrics reported yet.")
                        .foregroundStyle(.secondary)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .monospacedDigit()
        }
    }

    private func recentRequestsSection(_ runtime: MLXRuntime) -> some View {
        GroupBox("Recent requests") {
            VStack(alignment: .leading, spacing: 8) {
                if runtime.recentRequests.isEmpty {
                    Text("No recent requests reported for this connection.")
                        .foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity, alignment: .leading)
                } else {
                    ScrollView(.horizontal, showsIndicators: true) {
                        Grid(alignment: .leading, horizontalSpacing: 14, verticalSpacing: 8) {
                            GridRow {
                                Text("Finished")
                                Text("Status")
                                Text("Finish")
                                Text("Prompt")
                                Text("Reused")
                                Text("New")
                                Text("Output")
                                Text("Prefill")
                                Text("Decode")
                                Text("TTFT")
                                Text("Queue")
                                Text("Duration")
                            }
                            .font(.caption.bold())
                            .foregroundStyle(.secondary)
                            Divider()
                            ForEach(runtime.recentRequests.indices, id: \.self) { index in
                                let request = runtime.recentRequests[index]
                                GridRow {
                                    Text(finished(request.finishedAt))
                                    Text(request.status ?? "—")
                                    Text(request.finishReason ?? "—")
                                    Text(count(request.promptTokens))
                                    Text(count(request.reusedTokens))
                                    Text(count(request.actualPrefillTokens))
                                    Text(count(request.generatedTokens))
                                    Text(measure(request.prefillTokensPerSecond, unit: "tok/s"))
                                    Text(measure(request.decodeRate, unit: "tok/s"))
                                    Text(measure(request.timeToFirstTokenMs, unit: "ms"))
                                    Text(measure(request.queueMs, unit: "ms"))
                                    Text(measure(request.durationMs, unit: "ms"))
                                }
                            }
                        }
                        .monospacedDigit()
                    }
                    Text("Current snapshot only. Token history below deduplicates rows by opaque request ID.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
        }
    }

    private func tokenHistorySection(_ history: TokenHistory) -> some View {
        GroupBox("Token history (this session)") {
            VStack(alignment: .leading, spacing: 8) {
                if history.entries.isEmpty {
                    Text("No completed requests with a stable request ID yet.")
                        .foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity, alignment: .leading)
                } else {
                    ScrollView(.horizontal, showsIndicators: true) {
                        Grid(alignment: .leading, horizontalSpacing: 14, verticalSpacing: 8) {
                            GridRow {
                                Text("Model")
                                Text("Runtime")
                                Text("Requests")
                                Text("Done")
                                Text("Cancelled")
                                Text("Failed")
                                Text("Input")
                                Text("Reused")
                                Text("New")
                                Text("Output")
                                Text("Prefill")
                                Text("Decode")
                                Text("Coverage")
                            }
                            .font(.caption.bold())
                            .foregroundStyle(.secondary)
                            Divider()
                            ForEach(history.entries) { entry in
                                let totals = entry.totals
                                GridRow {
                                    Text(entry.key.modelID)
                                    Text(shortID(entry.key.runtimeInstanceID))
                                    Text(totals.requestCount.formatted())
                                    Text(totals.completedCount.formatted())
                                    Text(totals.cancelledCount.formatted())
                                    Text(totals.failedCount.formatted())
                                    Text(tokenTotal(totals.promptTokens, samples: totals.promptTokenSamples, total: totals.requestCount))
                                    Text(tokenTotal(totals.reusedTokens, samples: totals.reusedTokenSamples, total: totals.requestCount))
                                    Text(tokenTotal(totals.actualPrefillTokens, samples: totals.actualPrefillTokenSamples, total: totals.requestCount))
                                    Text(tokenTotal(totals.generatedTokens, samples: totals.generatedTokenSamples, total: totals.requestCount))
                                    Text(measure(totals.prefillTokensPerSecond, unit: "tok/s"))
                                    Text(measure(totals.decodeTokensPerSecond, unit: "tok/s"))
                                    Text("in \(totals.promptTokenSamples)/\(totals.requestCount) · out \(totals.generatedTokenSamples)/\(totals.requestCount)")
                                }
                            }
                        }
                        .monospacedDigit()
                    }
                }
                if history.hasUnidentifiedRows {
                    Text("Some rows were omitted because the runtime did not supply a stable request ID.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Text("In-memory for this session. Throughput rollups use summed valid tokens divided by summed matching phase durations.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
    }

    private func tokenSubheading(_ title: String) -> some View {
        Text(title)
            .font(.caption.bold())
            .foregroundStyle(.secondary)
            .padding(.top, 2)
    }

    @ViewBuilder
    private func contextWarning(_ runtime: MLXRuntime, used: Int?) -> some View {
        if let used, let capacity = runtime.contextCapacity, capacity > 0 {
            let fraction = Double(used) / Double(capacity)
            if fraction >= 0.9 {
                Label("Near context capacity (\(percent(fraction)))", systemImage: "exclamationmark.triangle")
                    .font(.caption)
                    .foregroundStyle(fraction >= 0.98 ? .red : .orange)
            }
        }
    }

    private func modelState(_ runtime: MLXRuntime) -> String {
        if runtime.activeRequest != nil { return "Active" }
        if (runtime.scheduler?.queueDepth ?? 0) > 0 { return "Queued" }
        if runtime.isIdle { return "Idle" }
        if !runtime.hasModel { return "No model loaded" }
        return "Active"
    }

    private func slots(_ scheduler: MLXRuntime.Scheduler?) -> String {
        capacity(scheduler?.activeSlots, scheduler?.parallelSlots)
    }

    private func queue(_ scheduler: MLXRuntime.Scheduler?) -> String {
        capacity(scheduler?.queueDepth, scheduler?.queueCapacity)
    }

    private func latency(_ scheduler: MLXRuntime.Scheduler?) -> String {
        let p50 = measure(scheduler?.latencyP50Ms, unit: "ms")
        let p95 = measure(scheduler?.latencyP95Ms, unit: "ms")
        if p50 == "—" && p95 == "—" { return "—" }
        return "\(p50) / \(p95)"
    }

    private func prefixLookups(_ cache: MLXRuntime.Cache?) -> String {
        let hits = count(cache?.prefixHits)
        let misses = count(cache?.prefixMisses)
        if hits == "—" && misses == "—" { return "—" }
        return "\(hits) / \(misses)"
    }

    private func capacity(_ value: Int?, _ limit: Int?) -> String {
        guard let limit, limit > 0 else { return count(value) }
        return "\(count(value)) / \(limit.formatted())"
    }

    private func count(_ value: Int?) -> String {
        guard let value, value >= 0 else { return "—" }
        return value.formatted()
    }

    private func memory(_ value: Int64?) -> String {
        guard let value, value >= 0 else { return "—" }
        return ByteCountFormatter.string(fromByteCount: value, countStyle: .memory)
    }

    private func measure(_ value: Double?, unit: String) -> String {
        guard let value, value.isFinite, value >= 0 else { return "—" }
        return value.formatted(.number.precision(.fractionLength(0...1))) + " " + unit
    }

    private func percent(_ value: Double?) -> String {
        guard let value, value.isFinite, value >= 0, value <= 1 else { return "—" }
        return value.formatted(.percent.precision(.fractionLength(0...1)))
    }

    private func quantization(_ quantization: MLXRuntime.Model.Quantization?) -> String {
        guard let bits = quantization?.bits, bits > 0 else { return "—" }
        return "\(bits)-bit"
    }

    private func shortRevision(_ revision: String?) -> String {
        guard let revision, !revision.isEmpty else { return "—" }
        return String(revision.prefix(12))
    }

    private func shortID(_ value: String?) -> String {
        guard let value, !value.isEmpty else { return "—" }
        return String(value.prefix(12))
    }

    private func tokenTotal(_ value: Int, samples: Int, total: Int) -> String {
        guard samples > 0 else { return "—" }
        let formatted = value.formatted()
        if samples == total { return formatted }
        return "\(formatted) (\(samples)/\(total))"
    }

    private func finished(_ timestamp: Double?) -> String {
        guard let timestamp, timestamp.isFinite, timestamp >= 0,
              timestamp <= 253_402_214_400 else { return "—" }
        return Date(timeIntervalSince1970: timestamp)
            .formatted(.dateTime.hour().minute().second())
    }

    private func hasCompletedMetrics(_ metrics: MLXRuntime.CompletedMetrics) -> Bool {
        metrics.promptTokens != nil
            || metrics.generatedTokens != nil
            || metrics.tokensPerSecond != nil
            || metrics.timeToFirstTokenMs != nil
            || metrics.generationLatencyMs != nil
            || metrics.contextUsed != nil
            || metrics.memoryUsedBytes != nil
            || metrics.memoryPeakBytes != nil
            || metrics.reusedPromptTokens != nil
            || metrics.promptTokensPerSecond != nil
            || metrics.decodeTokensPerSecond != nil
            || metrics.interTokenLatencyMs != nil
            || metrics.queueMs != nil
            || metrics.prefillMs != nil
            || metrics.decodeMs != nil
            || metrics.serverTextTtftMs != nil
            || metrics.modelTokenCount != nil
            || metrics.modelTokenGapP50Ms != nil
            || metrics.modelTokenGapP95Ms != nil
            || metrics.actualPrefillTokens != nil
            || metrics.cacheBytes != nil
            || metrics.cacheBackend != nil
            || metrics.draftedTokens != nil
            || metrics.acceptedDraftTokens != nil
            || metrics.rejectedDraftTokens != nil
    }

    private func phaseIcon(_ phase: MLXGenerationPhase) -> String {
        switch phase {
        case .prefill: "doc.text.magnifyingglass"
        case .generating: "waveform"
        case .reasoning: "brain"
        case .queued: "hourglass"
        case .other: "questionmark.circle"
        case .unavailable: "questionmark.circle"
        }
    }

    private func phaseColor(_ phase: MLXGenerationPhase) -> Color {
        switch phase {
        case .generating, .reasoning: .teal
        case .prefill, .queued, .other, .unavailable: Color(nsColor: .secondaryLabelColor)
        }
    }
}
