import AppKit
import Charts
import SwiftUI
import UniformTypeIdentifiers

struct PerformanceView: View {
    let monitor: Monitor
    let workspace: WorkspaceMode
    @State private var data: TimelineData?
    @State private var selectedRequestID: String?
    @State private var isLoading = false
    @State private var errorMessage: String?

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                PageHeader("Inference Performance", subtitle: "Request trace, context and correlated system telemetry") {
                    if workspace.isDemo {
                        IllustrativeChip()
                    }
                    HeaderButton(title: "Export trace", icon: "square.and.arrow.up") {
                        exportTrace()
                    }
                    .disabled(!workspace.isDemo && selectedRequest == nil)
                }
                if workspace.isDemo {
                    demoContent
                } else {
                    liveContent
                }
                HStack {
                    Text("Local data only · no prompt or response content captured")
                    Spacer()
                    Text(workspace.isDemo ? "Sample UI · not a production reading" : "Spans use runtime-reported durations")
                }
                .font(.system(size: 11))
                .foregroundStyle(LMTheme.secondary)
                .padding(.top, 2)
            }
            .padding(20)
            .frame(maxWidth: 1320)
            .frame(maxWidth: .infinity)
        }
        .task {
            if !workspace.isDemo { await load() }
        }
    }

    // MARK: - Demo workspace

    private var demoContent: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 12) {
                MetricCard(title: "TTFT", value: "420", unit: "ms",
                           detail: "Request → first token", accent: LMTheme.compute)
                MetricCard(title: "Prefill throughput", value: "1,482", unit: "tok/s",
                           detail: "Runtime-reported", accent: LMTheme.memory)
                MetricCard(title: "Decode throughput", value: "61.1", unit: "tok/s",
                           detail: "Runtime-reported", accent: LMTheme.inference)
                MetricCard(title: "Peak allocation", value: "0.82", unit: "GiB",
                           detail: "Runtime allocator", accent: LMTheme.thermal)
            }
            HStack(alignment: .top, spacing: 16) {
                demoRequestTraceCard
                demoContextCard.frame(width: 360)
            }
            HStack(alignment: .top, spacing: 16) {
                demoThroughputCard
                demoBottleneckCard.frame(width: 360)
            }
        }
    }

    private var demoRequestTraceCard: some View {
        SectionCard("Request #0482 · Qwen3-0.6B Q8", trailing: "● Decoding") {
            VStack(alignment: .leading, spacing: 10) {
                Text("mlx-one · 512 newly processed tokens · streaming")
                    .font(.system(size: 11))
                    .foregroundStyle(LMTheme.secondary)
                VStack(alignment: .leading, spacing: 10) {
                    ForEach(DemoData.traceStages) { stage in
                        WaterfallRow(label: stage.label, value: stage.value,
                                     start: stage.start, width: stage.width,
                                     color: stage.label == "Decode" ? stage.color.opacity(0.45) : stage.color)
                    }
                }
                .padding(.top, 4)
                Text("Illustrative stage timeline; decode is shown as a separate ongoing stage.")
                    .font(.system(size: 10))
                    .foregroundStyle(LMTheme.secondary)
                    .padding(.top, 2)
            }
        }
    }

    private var demoContextCard: some View {
        SectionCard("Context & KV cache", trailing: "Q8 cache · estimate") {
            VStack(alignment: .leading, spacing: 10) {
                HStack(alignment: .firstTextBaseline, spacing: 5) {
                    Text("8,192")
                        .font(.system(size: 24, weight: .bold))
                        .monospacedDigit()
                    Text("/ 32,768")
                        .font(.system(size: 12))
                        .foregroundStyle(LMTheme.secondary)
                    Spacer()
                    Text("25%")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(LMTheme.inference)
                }
                GeometryReader { geometry in
                    HStack(spacing: 2) {
                        RoundedRectangle(cornerRadius: 2).fill(LMTheme.secondary.opacity(0.55))
                            .frame(width: geometry.size.width * 0.25)
                        RoundedRectangle(cornerRadius: 2).fill(LMTheme.memory)
                            .frame(width: geometry.size.width * 0.35)
                        RoundedRectangle(cornerRadius: 2).fill(LMTheme.compute)
                            .frame(width: geometry.size.width * 0.15)
                        RoundedRectangle(cornerRadius: 2).fill(LMTheme.inference)
                            .frame(width: geometry.size.width * 0.25)
                    }
                }
                .frame(height: 10)
                LazyVGrid(columns: [GridItem(.flexible(), alignment: .leading),
                                    GridItem(.flexible(), alignment: .leading)],
                          alignment: .leading, spacing: 6) {
                    LegendDot(label: "System", color: LMTheme.secondary.opacity(0.55))
                    LegendDot(label: "Prompt", color: LMTheme.memory)
                    LegendDot(label: "Tools", color: LMTheme.compute)
                    LegendDot(label: "Output", color: LMTheme.inference)
                }
                Divider().overlay(LMTheme.border.opacity(0.6))
                VStack(spacing: 7) {
                    contextRow("KV cache", "142 MiB")
                    contextRow("Session cache hit rate", "78%")
                    contextRow("KV precision", "Q8")
                    contextRow("Reused tokens", "3,584")
                }
            }
        }
    }

    private func contextRow(_ label: String, _ value: String) -> some View {
        HStack {
            Text(label).font(.system(size: 12)).foregroundStyle(LMTheme.secondary)
            Spacer()
            Text(value).font(.system(size: 12, weight: .semibold)).monospacedDigit()
        }
    }

    private var demoThroughputCard: some View {
        SectionCard("Throughput over time", trailing: "Last 30m") {
            VStack(alignment: .leading, spacing: 10) {
                Text("Decode tokens/sec")
                    .font(.system(size: 11))
                    .foregroundStyle(LMTheme.secondary)
                Chart {
                    ForEach(Array(DemoData.decodeTrend.enumerated()), id: \.offset) { index, value in
                        LineMark(x: .value("Minute", index), y: .value("Decode", value))
                            .foregroundStyle(LMTheme.inference)
                            .lineStyle(StrokeStyle(lineWidth: 2, lineCap: .round, lineJoin: .round))
                            .interpolationMethod(.catmullRom)
                    }
                }
                .chartYScale(domain: 0...80)
                .chartYAxis {
                    AxisMarks(position: .leading, values: [0, 40, 80]) { value in
                        AxisGridLine().foregroundStyle(LMTheme.border.opacity(0.5))
                        AxisValueLabel {
                            if let number = value.as(Int.self) {
                                Text("\(number)").font(.system(size: 10)).foregroundStyle(LMTheme.secondary)
                            }
                        }
                    }
                }
                .chartXAxis {
                    AxisMarks(values: [0, 6, 12, 18]) { value in
                        AxisValueLabel {
                            if let index = value.as(Int.self) {
                                Text("\(index)m").font(.system(size: 10)).foregroundStyle(LMTheme.secondary)
                            }
                        }
                    }
                }
                .frame(height: 90)
                Text("System GPU activity (%)")
                    .font(.system(size: 11))
                    .foregroundStyle(LMTheme.secondary)
                Chart {
                    ForEach(Array(DemoData.gpuTrend.enumerated()), id: \.offset) { index, value in
                        LineMark(x: .value("Minute", index), y: .value("GPU", value))
                            .foregroundStyle(LMTheme.memory)
                            .lineStyle(StrokeStyle(lineWidth: 2, lineCap: .round, lineJoin: .round))
                            .interpolationMethod(.catmullRom)
                    }
                }
                .chartYScale(domain: 0...100)
                .chartYAxis {
                    AxisMarks(position: .leading, values: [0, 50, 100]) { value in
                        AxisGridLine().foregroundStyle(LMTheme.border.opacity(0.5))
                        AxisValueLabel {
                            if let number = value.as(Int.self) {
                                Text("\(number)").font(.system(size: 10)).foregroundStyle(LMTheme.secondary)
                            }
                        }
                    }
                }
                .chartXAxis {
                    AxisMarks(values: [0, 6, 12, 18]) { value in
                        AxisValueLabel {
                            if let index = value.as(Int.self) {
                                Text("\(index)m").font(.system(size: 10)).foregroundStyle(LMTheme.secondary)
                            }
                        }
                    }
                }
                .frame(height: 80)
            }
        }
    }

    private var demoBottleneckCard: some View {
        SectionCard("Bottleneck analysis", trailing: "Medium confidence") {
            VStack(alignment: .leading, spacing: 10) {
                VStack(alignment: .leading, spacing: 3) {
                    Text("Possible sustained-load slowdown")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(LMTheme.thermal)
                    Text("Decode fell 37% in this example session.")
                        .font(.system(size: 11))
                        .foregroundStyle(LMTheme.text.opacity(0.85))
                }
                .padding(10)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(LMTheme.thermal.opacity(0.1), in: RoundedRectangle(cornerRadius: 8))
                .overlay(RoundedRectangle(cornerRadius: 8).stroke(LMTheme.thermal.opacity(0.3), lineWidth: 1))
                VStack(spacing: 7) {
                    contextRow("Thermal state", "Fair", valueColor: LMTheme.thermal)
                    contextRow("Memory pressure", "Normal", valueColor: LMTheme.inference)
                    contextRow("GPU activity", "88%")
                    contextRow("Bandwidth attribution", "Unavailable", valueColor: LMTheme.secondary)
                }
                Text("Check frequency and competing workloads.")
                    .font(.system(size: 10))
                    .foregroundStyle(LMTheme.secondary)
                Text("Correlation is not a confirmed root cause.")
                    .font(.system(size: 10))
                    .foregroundStyle(LMTheme.secondary)
            }
        }
    }

    private func contextRow(_ label: String, _ value: String, valueColor: Color = LMTheme.text) -> some View {
        HStack {
            Text(label).font(.system(size: 12)).foregroundStyle(LMTheme.secondary)
            Spacer()
            Text(value).font(.system(size: 12, weight: .semibold)).monospacedDigit().foregroundStyle(valueColor)
        }
    }

    // MARK: - Live telemetry

    @ViewBuilder
    private var liveContent: some View {
        if let errorMessage {
            Label(errorMessage, systemImage: "exclamationmark.triangle")
                .foregroundStyle(LMTheme.thermal)
        }
        if isLoading && data == nil {
            ProgressView("Loading request trace…")
                .frame(maxWidth: .infinity, minHeight: 220)
        } else if let data {
            kpiCards(data)
            HStack(alignment: .top, spacing: 16) {
                requestTraceCard(data)
                contextCard(data).frame(width: 360)
            }
            HStack(alignment: .top, spacing: 16) {
                throughputCard(data)
                bottleneckCard(data).frame(width: 360)
            }
            systemTelemetryCard(data)
        } else {
            CapabilityNotice(title: "No request trace yet",
                             message: "Run an MLX-One request while LocalMonitor is monitoring to inspect queue, prefill, decode and context telemetry.",
                             icon: "gauge.with.dots.needle.67percent")
        }
    }

    private var liveGPUValue: String {
        guard let snapshot = monitor.snapshot, snapshot.gpu_available else { return "—" }
        return snapshot.gpu_utilization_percent.formatted(.number.precision(.fractionLength(0))) + "%"
    }

    private var liveBandwidthValue: String {
        guard let snapshot = monitor.snapshot, snapshot.bandwidth_available else { return "—" }
        return snapshot.memory_bandwidth_gbps.formatted(.number.precision(.fractionLength(1))) + " GB/s"
    }

    private var selectedRequest: TimelineRequest? {
        guard let data else { return nil }
        if let selectedRequestID, let match = data.requests.first(where: { $0.id == selectedRequestID }) {
            return match
        }
        return data.requests.last
    }

    private func kpiCards(_ data: TimelineData) -> some View {
        let request = selectedRequest
        return HStack(spacing: 12) {
            MetricCard(title: "TTFT", value: request?.timeToFirstTokenMs.map { $0.formatted(.number.precision(.fractionLength(0...1))) } ?? "—",
                       unit: request?.timeToFirstTokenMs == nil ? nil : "ms",
                       detail: "Request → first token", accent: LMTheme.compute)
            MetricCard(title: "Prefill throughput", value: request?.prefillTokensPerSecond.map { $0.formatted(.number.precision(.fractionLength(0...1))) } ?? "—",
                       unit: request?.prefillTokensPerSecond == nil ? nil : "tok/s",
                       detail: "Runtime-reported", accent: LMTheme.memory)
            MetricCard(title: "Decode throughput", value: request?.decodeRate.map { $0.formatted(.number.precision(.fractionLength(0...1))) } ?? "—",
                       unit: request?.decodeRate == nil ? nil : "tok/s",
                       detail: "Runtime-reported", accent: LMTheme.inference)
            MetricCard(title: "Peak allocation", value: LMFormat.gib(request?.memoryPeakBytes),
                       detail: "Runtime allocator", accent: LMTheme.thermal)
        }
    }

    private func requestTraceCard(_ data: TimelineData) -> some View {
        SectionCard("Request trace", trailing: selectedRequest?.status ?? "No request") {
            VStack(alignment: .leading, spacing: 10) {
                if !data.requests.isEmpty {
                    Picker("Request", selection: $selectedRequestID) {
                        ForEach(data.requests, id: \.id) { request in
                            Text("\(request.modelId) · \(request.requestId.prefix(8))").tag(Optional(request.requestId))
                        }
                    }
                    .labelsHidden()
                }
                if let request = selectedRequest {
                    Text("\(request.modelId) · \(request.requestId.prefix(12))")
                        .font(.system(size: 14, weight: .semibold))
                    Text("\(request.status ?? "—") · \(request.finishReason ?? "—") · \(LMFormat.count(request.promptTokens)) input / \(LMFormat.count(request.generatedTokens)) output")
                        .font(.system(size: 11))
                        .foregroundStyle(LMTheme.secondary)
                    let maxDuration = max(request.queueMs ?? 0, request.prefillMs ?? 0, request.decodeMs ?? 0, 1)
                    BarRow(label: "Queue", value: LMFormat.ms(request.queueMs),
                           fraction: (request.queueMs ?? 0) / maxDuration, color: LMTheme.secondary)
                    BarRow(label: "Prefill", value: LMFormat.ms(request.prefillMs),
                           fraction: (request.prefillMs ?? 0) / maxDuration, color: LMTheme.compute)
                    BarRow(label: "Decode", value: LMFormat.ms(request.decodeMs),
                           fraction: (request.decodeMs ?? 0) / maxDuration, color: LMTheme.inference)
                    HStack {
                        Text("TTFT marker").font(.system(size: 11)).foregroundStyle(LMTheme.secondary)
                        Spacer()
                        Text(LMFormat.ms(request.timeToFirstTokenMs)).font(.system(size: 11)).monospacedDigit()
                    }
                    Text("Spans use runtime-reported durations. No fabricated stages are shown.")
                        .font(.system(size: 10))
                        .foregroundStyle(LMTheme.secondary)
                } else {
                    Text("No completed request in the last hour.").foregroundStyle(LMTheme.secondary)
                }
            }
        }
    }

    private func contextCard(_ data: TimelineData) -> some View {
        let request = selectedRequest
        let runtime = monitor.connectedRuntime
        let used = request?.contextUsed
        let capacity = runtime?.contextCapacity
        let fraction: Double? = {
            guard let used, let capacity, capacity > 0 else { return nil }
            return Double(used) / Double(capacity)
        }()
        return SectionCard("Context & KV cache", trailing: "Runtime-reported") {
            VStack(alignment: .leading, spacing: 10) {
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    Text(used.map { $0.formatted() } ?? "—")
                        .font(.system(size: 24, weight: .bold))
                        .monospacedDigit()
                    Text("/ \(capacity.map { $0.formatted() } ?? "—")")
                        .font(.system(size: 12))
                        .foregroundStyle(LMTheme.secondary)
                    Spacer()
                    Text(fraction.map { $0.formatted(.percent.precision(.fractionLength(0))) } ?? "—")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(LMTheme.inference)
                }
                BarRow(label: "Context occupancy", value: fraction.map { $0.formatted(.percent.precision(.fractionLength(0))) } ?? "—",
                       fraction: fraction, color: LMTheme.compute)
                contextRow("KV cache", LMFormat.gib(runtime?.cache?.physicalBytes))
                contextRow("Cache backend", runtime?.cache?.backend ?? runtime?.server?.cacheBackend ?? "—")
                contextRow("Reused prefix tokens", LMFormat.count(request?.reusedTokens))
                contextRow("Prefix hit rate", runtime?.cache?.prefixHitRate.map { $0.formatted(.percent.precision(.fractionLength(0...1))) } ?? "—")
                contextRow("Memory used / peak", "\(LMFormat.gib(request?.memoryUsedBytes)) / \(LMFormat.gib(request?.memoryPeakBytes))")
                contextRow("GPU activity", liveGPUValue)
                contextRow("Memory bandwidth", liveBandwidthValue)
            }
        }
    }

    private func throughputCard(_ data: TimelineData) -> some View {
        let points = data.requests.compactMap { request -> (Date, Double)? in
            guard let rate = request.decodeRate, let timestamp = request.finishedAtUtc ?? request.receivedAtUtc ?? request.startedAtUtc else { return nil }
            return (Date(timeIntervalSince1970: timestamp), rate)
        }
        return SectionCard("Throughput over time", trailing: "Last hour") {
            if points.isEmpty {
                Text("No decode samples in the last hour.").foregroundStyle(LMTheme.secondary)
            } else {
                Chart {
                    ForEach(Array(points.enumerated()), id: \.offset) { _, point in
                        LineMark(x: .value("Time", point.0), y: .value("Decode tok/s", point.1))
                            .foregroundStyle(LMTheme.inference)
                        PointMark(x: .value("Time", point.0), y: .value("Decode tok/s", point.1))
                            .foregroundStyle(LMTheme.inference)
                    }
                }
                .frame(height: 180)
            }
        }
    }

    private func bottleneckCard(_ data: TimelineData) -> some View {
        SectionCard("Bottleneck analysis", trailing: "Temporal evidence") {
            if let diagnosis = data.diagnoses.first {
                VStack(alignment: .leading, spacing: 8) {
                    Label(diagnosis.title, systemImage: "exclamationmark.triangle.fill")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(LMTheme.thermal)
                    Text(diagnosis.summary).font(.system(size: 12))
                    Text("Source: \(diagnosis.source) · \(diagnosis.relationship) · \(diagnosis.coverage)")
                        .font(.system(size: 10))
                        .foregroundStyle(LMTheme.secondary)
                    Text("Experiment: \(diagnosis.experiment)")
                        .font(.system(size: 12))
                    Text("Correlation is not a confirmed root cause.")
                        .font(.system(size: 10))
                        .foregroundStyle(LMTheme.secondary)
                }
            } else {
                VStack(alignment: .leading, spacing: 6) {
                    Text("No deterministic explanation met the evidence threshold.")
                        .font(.system(size: 12, weight: .semibold))
                    Text("Run more requests or widen the observation window. Missing evidence is not treated as a healthy result.")
                        .font(.system(size: 10))
                        .foregroundStyle(LMTheme.secondary)
                }
            }
        }
    }

    private func systemTelemetryCard(_ data: TimelineData) -> some View {
        let cpuSegments = segments(data.host) { $0.cpuPercent }
        let pressureSegments = segments(data.host) { $0.memoryPressure.map { Double($0) } }
        return SectionCard("System telemetry", trailing: "Last hour") {
            VStack(alignment: .leading, spacing: 12) {
                Text("CPU").font(.system(size: 11, weight: .semibold)).foregroundStyle(LMTheme.secondary)
                Chart {
                    ForEach(cpuSegments.indices, id: \.self) { index in
                        ForEach(cpuSegments[index], id: \.id) { point in
                            if let value = point.cpuPercent {
                                LineMark(x: .value("Time", point.date), y: .value("CPU", value),
                                         series: .value("Segment", index))
                                    .foregroundStyle(LMTheme.inference)
                            }
                        }
                    }
                }
                .chartYScale(domain: 0...100)
                .frame(height: 80)
                Text("Memory pressure").font(.system(size: 11, weight: .semibold)).foregroundStyle(LMTheme.secondary)
                Chart {
                    ForEach(pressureSegments.indices, id: \.self) { index in
                        ForEach(pressureSegments[index], id: \.id) { point in
                            if let value = point.memoryPressure {
                                LineMark(x: .value("Time", point.date), y: .value("Pressure", Double(value)),
                                         series: .value("Segment", index))
                                    .interpolationMethod(.stepEnd)
                                    .foregroundStyle(LMTheme.thermal)
                            }
                        }
                    }
                }
                .chartYScale(domain: 0...4)
                .frame(height: 80)
            }
        }
    }

    private func segments(_ points: [TimelineHostPoint],
                          value: (TimelineHostPoint) -> Double?) -> [[TimelineHostPoint]] {
        var result: [[TimelineHostPoint]] = []
        var current: [TimelineHostPoint] = []
        for point in points {
            if point.gap || value(point) == nil {
                if !current.isEmpty { result.append(current); current = [] }
                continue
            }
            current.append(point)
        }
        if !current.isEmpty { result.append(current) }
        return result
    }

    private func load() async {
        isLoading = true
        errorMessage = nil
        guard let store = monitor.historyStoreForQueries() else {
            errorMessage = "History store is unavailable."
            isLoading = false
            return
        }
        let end = Date()
        let start = end.addingTimeInterval(-3600)
        do {
            let result = try await Task.detached(priority: .userInitiated) {
                try store.timeline(start: start, end: end, maxPoints: 1200)
            }.value
            data = result
            if selectedRequestID == nil {
                selectedRequestID = result.requests.last?.requestId
            }
        } catch {
            errorMessage = error.localizedDescription
        }
        isLoading = false
    }

    private func exportTrace() {
        if workspace.isDemo {
            exportDemoTrace()
            return
        }
        guard let request = selectedRequest else { return }
        var object: [String: Any] = [
            "request_id": request.requestId,
            "model_id": request.modelId,
            "status": request.status ?? "",
            "finish_reason": request.finishReason ?? "",
            "prompt_tokens": request.promptTokens ?? -1,
            "reused_tokens": request.reusedTokens ?? -1,
            "generated_tokens": request.generatedTokens ?? -1,
            "decode_rate": request.decodeRate ?? -1,
            "duration_ms": request.durationMs ?? -1,
            "time_to_first_token_ms": request.timeToFirstTokenMs ?? -1,
            "queue_ms": request.queueMs ?? -1,
            "prefill_ms": request.prefillMs ?? -1,
            "decode_ms": request.decodeMs ?? -1,
            "context_used": request.contextUsed ?? -1,
            "memory_used_bytes": request.memoryUsedBytes ?? -1,
            "memory_peak_bytes": request.memoryPeakBytes ?? -1,
            "cache_bytes": request.cacheBytes ?? -1,
            "cache_backend": request.cacheBackend ?? "",
        ]
        if let start = request.startDate, let end = request.endDate, let data {
            let host = data.host.filter { $0.date >= start && $0.date <= end }.map { point -> [String: Any] in
                [
                    "ts_utc": point.tsUtc,
                    "cpu_percent": point.cpuPercent ?? -1,
                    "memory_pressure": point.memoryPressure ?? 0,
                    "swap_in_bps": point.swapInBps ?? -1,
                    "swap_out_bps": point.swapOutBps ?? -1,
                    "gap": point.gap,
                ]
            }
            object["host_samples"] = host
        }
        saveJSON(object, name: "LocalMonitor-trace-\(request.requestId.prefix(8)).json")
    }

    private func exportDemoTrace() {
        let object: [String: Any] = [
            "illustrative": true,
            "request_id": "0482",
            "model_id": "Qwen3-0.6B",
            "quantization": "Q8",
            "runtime": "mlx-one",
            "status": "Decoding",
            "prompt_tokens": 512,
            "generated_tokens": 384,
            "time_to_first_token_ms": 420,
            "prefill_tokens_per_second": 1482,
            "decode_tokens_per_second": 61.1,
            "memory_peak_bytes": 880_803_840,
            "context_used": 8192,
            "context_capacity": 32768,
            "kv_cache_bytes": 148_897_792,
            "cache_hit_rate": 0.78,
            "kv_precision": "Q8",
            "reused_tokens": 3584,
            "stages": [
                ["label": "Queue", "ms": 8],
                ["label": "Tokenization", "ms": 21],
                ["label": "Prefix lookup", "ms": 5],
                ["label": "Prefill", "ms": 346],
                ["label": "First token", "ms": 40],
                ["label": "Decode", "status": "running"],
            ],
        ]
        saveJSON(object, name: "LocalMonitor-illustrative-trace-0482.json")
    }

    private func saveJSON(_ object: [String: Any], name: String) {
        guard let json = try? JSONSerialization.data(withJSONObject: object, options: [.prettyPrinted, .sortedKeys]) else { return }
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.json]
        panel.nameFieldStringValue = name
        if panel.runModal() == .OK, let url = panel.url {
            try? json.write(to: url)
        }
    }
}
