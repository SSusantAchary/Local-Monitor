import AppKit
import Charts
import SwiftUI
import UniformTypeIdentifiers

private enum AnalyticsModality: String, CaseIterable, Identifiable {
    case text, vision, audio, image, embeddings

    var id: String { rawValue }

    var label: String {
        switch self {
        case .text: "Text / LLM"
        case .vision: "Vision"
        case .audio: "Audio"
        case .image: "Image"
        case .embeddings: "Embeddings"
        }
    }

    var color: Color {
        switch self {
        case .text: LMTheme.inference
        case .vision: LMTheme.memory
        case .audio: LMTheme.compute
        case .image: LMTheme.thermal
        case .embeddings: LMTheme.vision
        }
    }

    static func classify(_ modelId: String) -> AnalyticsModality {
        let id = modelId.lowercased()
        if id.contains("whisper") || id.contains("audio") || id.contains("asr")
            || id.contains("tts") || id.contains("kokoro") {
            return .audio
        }
        if id.contains("flux") || id.contains("image") || id.contains("diffusion")
            || id.contains("sdxl") || id.contains("stable-diffusion") {
            return .image
        }
        if id.contains("embed") || id.contains("bge") || id.contains("e5-")
            || id.contains("colbert") || id.contains("rerank") {
            return .embeddings
        }
        if id.contains("vl") || id.contains("vision") || id.contains("vlm")
            || id.contains("smolvlm") || id.contains("llava") {
            return .vision
        }
        return .text
    }
}

private struct ModelSeries: Identifiable {
    let id: String
    let name: String
    let values: [Double]
    let color: Color
}

private func compactTokenCount(_ value: Double) -> String {
    if value >= 1_000_000 {
        return (value / 1_000_000).formatted(.number.precision(.fractionLength(0...1))) + "M"
    }
    if value >= 1_000 {
        return (value / 1_000).formatted(.number.precision(.fractionLength(0...1))) + "K"
    }
    return Int(value.rounded()).formatted()
}

private struct MultiSeriesChart: View {
    let series: [ModelSeries]
    let days: [Date]
    var subtitle: String?
    var height: CGFloat = 160

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            if let subtitle {
                Text(subtitle)
                    .font(.system(size: 11))
                    .foregroundStyle(LMTheme.secondary)
            }
            Chart {
                ForEach(series) { item in
                    ForEach(Array(item.values.enumerated()), id: \.offset) { index, value in
                        LineMark(x: .value("Day", index),
                                 y: .value("Tokens", value),
                                 series: .value("Model", item.name))
                            .foregroundStyle(item.color)
                            .lineStyle(StrokeStyle(lineWidth: 2, lineCap: .round, lineJoin: .round))
                            .interpolationMethod(.catmullRom)
                    }
                }
            }
            .chartYAxis {
                AxisMarks(position: .leading, values: .automatic(desiredCount: 4)) { value in
                    AxisGridLine().foregroundStyle(LMTheme.border.opacity(0.5))
                    AxisValueLabel {
                        if let number = value.as(Double.self) {
                            Text(compactTokenCount(number))
                                .font(.system(size: 10))
                                .foregroundStyle(LMTheme.secondary)
                        }
                    }
                }
            }
            .chartXAxis {
                AxisMarks(values: .automatic(desiredCount: 7)) { value in
                    AxisValueLabel {
                        if let index = value.as(Int.self), index < days.count {
                            Text(days[index].formatted(.dateTime.month(.abbreviated).day()))
                                .font(.system(size: 10))
                                .foregroundStyle(LMTheme.secondary)
                        }
                    }
                }
            }
            .frame(height: height)
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 120), alignment: .leading)],
                      alignment: .leading, spacing: 6) {
                ForEach(series) { item in
                    HStack(spacing: 6) {
                        RoundedRectangle(cornerRadius: 2).fill(item.color).frame(width: 8, height: 8)
                        Text(item.name)
                            .font(.system(size: 10))
                            .foregroundStyle(LMTheme.secondary)
                            .lineLimit(1)
                    }
                }
            }
        }
    }
}

enum AnalyticsRange: String, CaseIterable, Identifiable {
    case week = "7d"
    case month = "30d"
    case quarter = "90d"

    var id: Self { self }
    var seconds: TimeInterval {
        switch self {
        case .week: 7 * 86400
        case .month: 30 * 86400
        case .quarter: 90 * 86400
        }
    }
}

struct AnalyticsView: View {
    let monitor: Monitor
    let workspace: WorkspaceMode
    @State private var range: AnalyticsRange = .week
    @State private var data: TimelineData?
    @State private var previousData: TimelineData?
    @State private var isLoading = false
    @State private var errorMessage: String?
    @State private var refreshToken = 0

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                PageHeader("Usage Analytics", subtitle: "Historical inference usage across connected runtimes and applications") {
                    if workspace.isDemo {
                        IllustrativeChip()
                    }
                    Picker("Range", selection: $range) {
                        ForEach(AnalyticsRange.allCases) { range in
                            Text(range.rawValue).tag(range)
                        }
                    }
                    .pickerStyle(.segmented)
                    .labelsHidden()
                    .frame(width: 150)
                    HeaderButton(title: "Export CSV", icon: "square.and.arrow.up") {
                        exportCSV()
                    }
                    .disabled(!workspace.isDemo && (data?.requests.isEmpty ?? true))
                }
                if workspace.isDemo {
                    demoContent
                } else {
                    liveContent
                }
                HStack {
                    Text("Local history · uninstrumented requests excluded")
                    Spacer()
                    Text(workspace.isDemo ? "Dec 13–19, 2026 · illustrative" : "UTC storage · local timezone buckets")
                }
                .font(.system(size: 11))
                .foregroundStyle(LMTheme.secondary)
                .padding(.top, 2)
            }
            .padding(20)
            .frame(maxWidth: 1320)
            .frame(maxWidth: .infinity)
        }
        .task(id: "\(range.rawValue)-\(refreshToken)") {
            if !workspace.isDemo { await load() }
        }
    }

    // MARK: - Demo workspace

    private var demoContent: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 12) {
                MetricCard(title: "Input tokens", value: "4.8M", detail: "↑ 12% vs prior period",
                           accent: LMTheme.memory)
                MetricCard(title: "Output tokens", value: "1.2M", detail: "↑ 8% vs prior period",
                           accent: LMTheme.inference)
                MetricCard(title: "Requests", value: "864", detail: "99.1% completed",
                           accent: LMTheme.compute)
                MetricCard(title: "Inference time", value: "11.8", unit: "h",
                           detail: "Across all modalities", accent: LMTheme.thermal)
            }
            HStack(alignment: .top, spacing: 16) {
                demoTokenConsumptionCard
                demoModalityCard.frame(width: 360)
            }
            HStack(alignment: .top, spacing: 16) {
                demoModelUsageCard
                demoAgentToolsCard.frame(width: 360)
            }
        }
    }

    private var demoTokenConsumptionCard: some View {
        SectionCard("Token consumption", trailing: "Tokens / Requests / Time") {
            VStack(alignment: .leading, spacing: 10) {
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    Text("6.0M")
                        .font(.system(size: 26, weight: .bold))
                        .monospacedDigit()
                    Text("tokens · Dec 13–19")
                        .font(.system(size: 11))
                        .foregroundStyle(LMTheme.secondary)
                }
                Chart {
                    ForEach(DemoData.tokenDays) { day in
                        BarMark(x: .value("Day", day.label),
                                y: .value("Tokens", day.input),
                                width: .fixed(12))
                            .foregroundStyle(by: .value("Series", "Input"))
                            .position(by: .value("Series", "Input"))
                        BarMark(x: .value("Day", day.label),
                                y: .value("Tokens", day.output),
                                width: .fixed(12))
                            .foregroundStyle(by: .value("Series", "Output"))
                            .position(by: .value("Series", "Output"))
                    }
                }
                .chartForegroundStyleScale(["Input": LMTheme.memory, "Output": LMTheme.inference])
                .chartYScale(domain: 0...1.0)
                .chartYAxis {
                    AxisMarks(position: .leading, values: [0, 0.5, 1.0]) { value in
                        AxisGridLine().foregroundStyle(LMTheme.border.opacity(0.5))
                        AxisValueLabel {
                            if let number = value.as(Double.self) {
                                Text("\(number.formatted(.number.precision(.fractionLength(0...1))))M")
                                    .font(.system(size: 10))
                                    .foregroundStyle(LMTheme.secondary)
                            }
                        }
                    }
                }
                .chartXAxis {
                    AxisMarks { value in
                        AxisValueLabel {
                            if let label = value.as(String.self) {
                                Text(label)
                                    .font(.system(size: 10))
                                    .foregroundStyle(LMTheme.secondary)
                            }
                        }
                    }
                }
                .chartLegend(position: .bottom, alignment: .leading, spacing: 8)
                .frame(height: 160)
            }
        }
    }

    private var demoModalityCard: some View {
        SectionCard("Usage by modality", trailing: "Active execution time") {
            VStack(alignment: .leading, spacing: 10) {
                Chart {
                    ForEach(DemoData.modalityShares) { share in
                        SectorMark(angle: .value("Share", share.percent),
                                   innerRadius: .ratio(0.64),
                                   angularInset: 1.5)
                            .foregroundStyle(share.color)
                            .cornerRadius(3)
                    }
                }
                .frame(height: 110)
                .overlay {
                    VStack(spacing: 1) {
                        Text("11.8 h")
                            .font(.system(size: 20, weight: .bold))
                            .monospacedDigit()
                        Text("active time")
                            .font(.system(size: 10))
                            .foregroundStyle(LMTheme.secondary)
                    }
                }
                VStack(alignment: .leading, spacing: 6) {
                    ForEach(DemoData.modalityShares) { share in
                        HStack(spacing: 6) {
                            Circle().fill(share.color).frame(width: 7, height: 7)
                            Text(share.label).font(.system(size: 11))
                            Spacer()
                            Text("\(Int(share.percent))%")
                                .font(.system(size: 11, weight: .semibold))
                                .monospacedDigit()
                        }
                    }
                }
                Text("External integration fixtures included.")
                    .font(.system(size: 10))
                    .foregroundStyle(LMTheme.secondary)
                Text("Distribution by time, not mixed output units.")
                    .font(.system(size: 10))
                    .foregroundStyle(LMTheme.secondary)
            }
        }
    }

    private var demoModelUsageCard: some View {
        SectionCard("Usage by model", trailing: "By model / Runtime / App") {
            VStack(alignment: .leading, spacing: 8) {
                Text("Top connected models · generated tokens (thousands)")
                    .font(.system(size: 11))
                    .foregroundStyle(LMTheme.secondary)
                Chart {
                    ForEach(DemoData.modelSeries) { series in
                        ForEach(Array(series.values.enumerated()), id: \.offset) { index, value in
                            LineMark(x: .value("Day", index),
                                     y: .value("Tokens", value),
                                     series: .value("Model", series.name))
                                .foregroundStyle(series.color)
                                .lineStyle(StrokeStyle(lineWidth: 2, lineCap: .round, lineJoin: .round))
                                .interpolationMethod(.catmullRom)
                        }
                    }
                }
                .chartForegroundStyleScale([
                    "Qwen3-0.6B": LMTheme.inference,
                    "LFM2-350M": LMTheme.memory,
                    "Qwen2.5-0.5B": LMTheme.compute,
                    "SmolLM2-1.7B": LMTheme.thermal,
                ])
                .chartYScale(domain: 0...60)
                .chartYAxis {
                    AxisMarks(position: .leading, values: [0, 20, 40, 60]) { value in
                        AxisGridLine().foregroundStyle(LMTheme.border.opacity(0.5))
                        AxisValueLabel {
                            if let number = value.as(Int.self) {
                                Text("\(number)").font(.system(size: 10)).foregroundStyle(LMTheme.secondary)
                            }
                        }
                    }
                }
                .chartXAxis {
                    AxisMarks(values: Array(0..<7)) { value in
                        AxisValueLabel {
                            if let index = value.as(Int.self) {
                                Text("\(13 + index)").font(.system(size: 10)).foregroundStyle(LMTheme.secondary)
                            }
                        }
                    }
                }
                .chartLegend(position: .bottom, alignment: .leading, spacing: 8)
                .frame(height: 140)
            }
        }
    }

    private var demoAgentToolsCard: some View {
        SectionCard("Agent & tool activity", trailing: "Connected clients only") {
            VStack(alignment: .leading, spacing: 8) {
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    Text("333")
                        .font(.system(size: 26, weight: .bold))
                        .monospacedDigit()
                    Text("tool calls")
                        .font(.system(size: 11))
                        .foregroundStyle(LMTheme.secondary)
                }
                Chart {
                    ForEach(DemoData.toolSeries) { series in
                        ForEach(Array(series.values.enumerated()), id: \.offset) { index, value in
                            LineMark(x: .value("Day", index),
                                     y: .value("Calls", value),
                                     series: .value("Tool", series.name))
                                .foregroundStyle(series.color)
                                .lineStyle(StrokeStyle(lineWidth: 2, lineCap: .round, lineJoin: .round))
                                .interpolationMethod(.catmullRom)
                        }
                    }
                }
                .chartForegroundStyleScale([
                    "Files": LMTheme.memory,
                    "Terminal": LMTheme.thermal,
                    "Retrieval": LMTheme.inference,
                ])
                .chartYScale(domain: 0...60)
                .chartYAxis {
                    AxisMarks(position: .leading, values: [0, 20, 40, 60]) { value in
                        AxisGridLine().foregroundStyle(LMTheme.border.opacity(0.5))
                        AxisValueLabel {
                            if let number = value.as(Int.self) {
                                Text("\(number)").font(.system(size: 10)).foregroundStyle(LMTheme.secondary)
                            }
                        }
                    }
                }
                .chartXAxis {
                    AxisMarks(values: Array(0..<7)) { value in
                        AxisValueLabel {
                            if let index = value.as(Int.self) {
                                Text("\(13 + index)").font(.system(size: 10)).foregroundStyle(LMTheme.secondary)
                            }
                        }
                    }
                }
                .chartLegend(position: .bottom, alignment: .leading, spacing: 8)
                .frame(height: 110)
            }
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
            ProgressView("Loading analytics…")
                .frame(maxWidth: .infinity, minHeight: 220)
        } else if let data {
            summaryCards(data)
            if data.requests.isEmpty {
                CapabilityNotice(title: "No usage history for this range",
                                 message: "Run MLX-One requests while LocalMonitor is monitoring, or choose a wider range. Unobserved time is shown as no data, not zero.",
                                 icon: "chart.bar.xaxis")
            } else {
                HStack(alignment: .top, spacing: 16) {
                    tokenConsumptionCard(data)
                    modalityCard(data).frame(width: 360)
                }
                HStack(alignment: .top, spacing: 16) {
                    modelUsageCard(data)
                    agentToolsCard(data).frame(width: 360)
                }
                HStack(alignment: .top, spacing: 16) {
                    latencyCard(data)
                    errorTrendCard(data)
                }
            }
        }
    }

    private func summaryCards(_ data: TimelineData) -> some View {
        let input = data.requests.compactMap(\.promptTokens).reduce(0, +)
        let output = data.requests.compactMap(\.generatedTokens).reduce(0, +)
        let requests = data.requests.count
        let inferenceMs = data.requests.compactMap(\.durationMs).reduce(0, +)
        let previousInput = previousData?.requests.compactMap(\.promptTokens).reduce(0, +) ?? 0
        let previousOutput = previousData?.requests.compactMap(\.generatedTokens).reduce(0, +) ?? 0
        let previousRequests = previousData?.requests.count ?? 0
        let previousInference = previousData?.requests.compactMap(\.durationMs).reduce(0, +) ?? 0
        return HStack(spacing: 12) {
            MetricCard(title: "Input tokens", value: input.formatted(),
                       detail: delta(input, previousInput), accent: LMTheme.memory)
            MetricCard(title: "Output tokens", value: output.formatted(),
                       detail: delta(output, previousOutput), accent: LMTheme.inference)
            MetricCard(title: "Requests", value: requests.formatted(),
                       detail: delta(requests, previousRequests), accent: LMTheme.compute)
            MetricCard(title: "Inference time", value: (inferenceMs / 1000).formatted(.number.precision(.fractionLength(1))),
                       unit: "s", detail: delta(inferenceMs, previousInference), accent: LMTheme.thermal)
        }
    }

    private func tokenConsumptionCard(_ data: TimelineData) -> some View {
        let buckets = dayBuckets(data)
        let totalInput = buckets.reduce(0) { $0 + $1.input }
        let totalOutput = buckets.reduce(0) { $0 + $1.output }
        let total = totalInput + totalOutput
        let rangeLabel: String = {
            guard let first = buckets.first?.day, let last = buckets.last?.day else { return "no data" }
            return "\(first.formatted(.dateTime.month(.abbreviated).day()))–\(last.formatted(.dateTime.month(.abbreviated).day()))"
        }()
        return SectionCard("Token consumption", trailing: "Tokens / Requests / Time") {
            VStack(alignment: .leading, spacing: 10) {
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    Text(compactTokens(Double(total)))
                        .font(.system(size: 26, weight: .bold))
                        .monospacedDigit()
                    Text("tokens · \(rangeLabel)")
                        .font(.system(size: 11))
                        .foregroundStyle(LMTheme.secondary)
                }
                Chart {
                    ForEach(buckets, id: \.day) { bucket in
                        BarMark(x: .value("Day", bucket.day, unit: .day),
                                y: .value("Tokens", bucket.input),
                                width: .fixed(12))
                            .foregroundStyle(by: .value("Series", "Input"))
                            .position(by: .value("Series", "Input"))
                        BarMark(x: .value("Day", bucket.day, unit: .day),
                                y: .value("Tokens", bucket.output),
                                width: .fixed(12))
                            .foregroundStyle(by: .value("Series", "Output"))
                            .position(by: .value("Series", "Output"))
                    }
                }
                .chartForegroundStyleScale(["Input": LMTheme.memory, "Output": LMTheme.inference])
                .chartYAxis {
                    AxisMarks(position: .leading) { value in
                        AxisGridLine().foregroundStyle(LMTheme.border.opacity(0.5))
                        AxisValueLabel {
                            if let number = value.as(Double.self) {
                                Text(compactTokens(number))
                                    .font(.system(size: 10))
                                    .foregroundStyle(LMTheme.secondary)
                            }
                        }
                    }
                }
                .chartXAxis {
                    AxisMarks(values: .stride(by: .day)) { value in
                        AxisValueLabel {
                            if let date = value.as(Date.self) {
                                Text(date.formatted(.dateTime.month(.abbreviated).day()))
                                    .font(.system(size: 10))
                                    .foregroundStyle(LMTheme.secondary)
                            }
                        }
                    }
                }
                .chartLegend(position: .bottom, alignment: .leading, spacing: 8)
                .frame(height: 160)
            }
        }
    }

    private func modalityCard(_ data: TimelineData) -> some View {
        let total = data.requests.count
        var counts: [AnalyticsModality: Int] = [:]
        for request in data.requests {
            counts[AnalyticsModality.classify(request.modelId), default: 0] += 1
        }
        let shares = AnalyticsModality.allCases.map { modality in
            (modality: modality, count: counts[modality] ?? 0)
        }
        let activeCount = shares.filter { $0.count > 0 }.count
        return SectionCard("Usage by modality", trailing: "Active execution time") {
            VStack(alignment: .leading, spacing: 10) {
                if total > 0 {
                    Chart {
                        ForEach(shares, id: \.modality) { share in
                            if share.count > 0 {
                                SectorMark(angle: .value("Requests", share.count),
                                           innerRadius: .ratio(0.64),
                                           angularInset: 1.5)
                                    .foregroundStyle(share.modality.color)
                                    .cornerRadius(3)
                            }
                        }
                    }
                    .frame(height: 110)
                    .overlay {
                        VStack(spacing: 1) {
                            Text(compactTokenCount(Double(total)))
                                .font(.system(size: 18, weight: .bold))
                                .monospacedDigit()
                            Text("requests").font(.system(size: 10)).foregroundStyle(LMTheme.secondary)
                        }
                    }
                }
                VStack(alignment: .leading, spacing: 6) {
                    ForEach(shares, id: \.modality) { share in
                        modalityRow(label: share.modality.label,
                                    value: share.count > 0
                                        ? "\(Int((Double(share.count) / Double(max(total, 1)) * 100).rounded()))%"
                                        : "Not connected",
                                    color: share.modality.color,
                                    active: share.count > 0)
                    }
                }
                Text(activeCount > 1
                     ? "Distribution by time, not mixed output units."
                     : "Other modalities are not connected in this build.")
                    .font(.system(size: 10))
                    .foregroundStyle(LMTheme.secondary)
            }
        }
    }

    private func modalityRow(label: String, value: String, color: Color, active: Bool) -> some View {
        HStack(spacing: 6) {
            Circle().fill(color.opacity(active ? 1 : 0.45)).frame(width: 7, height: 7)
            Text(label).font(.system(size: 11)).foregroundStyle(active ? LMTheme.text : LMTheme.secondary)
            Spacer()
            Text(value)
                .font(.system(size: 11, weight: .semibold))
                .monospacedDigit()
                .foregroundStyle(active ? LMTheme.text : LMTheme.secondary)
        }
    }

    private func modelUsageCard(_ data: TimelineData) -> some View {
        let days = rangeDays(data)
        let series = modelDaySeries(data, days: days)
        return SectionCard("Usage by model", trailing: "By model / Runtime / App") {
            if series.isEmpty || days.isEmpty {
                Text("No model usage in this range.").foregroundStyle(LMTheme.secondary)
            } else {
                MultiSeriesChart(series: series, days: days,
                                 subtitle: "Top connected models · generated tokens",
                                 height: 160)
            }
        }
    }

    private func agentToolsCard(_ data: TimelineData) -> some View {
        let days = rangeDays(data)
        let toolMarkers = data.markers.filter { $0.kind == "tool_call" }
        let total = toolMarkers.count
        let toolNames = ["Files", "Terminal", "Retrieval"]
        let colors: [String: Color] = [
            "Files": LMTheme.memory,
            "Terminal": LMTheme.thermal,
            "Retrieval": LMTheme.inference,
        ]
        let calendar = Calendar.current
        var map: [String: [Date: Double]] = [:]
        for marker in toolMarkers {
            let day = calendar.startOfDay(for: marker.date)
            let label = marker.label ?? "Other"
            map[label, default: [:]][day, default: 0] += 1
        }
        let series = toolNames.map { name in
            ModelSeries(id: name, name: name,
                        values: days.map { map[name]?[$0] ?? 0 },
                        color: colors[name] ?? LMTheme.secondary)
        }
        return SectionCard("Agent & tool activity", trailing: "Connected clients only") {
            if total == 0 {
                VStack(alignment: .leading, spacing: 8) {
                    HStack(alignment: .firstTextBaseline, spacing: 6) {
                        Text("0")
                            .font(.system(size: 26, weight: .bold))
                            .monospacedDigit()
                        Text("tool calls")
                            .font(.system(size: 11))
                            .foregroundStyle(LMTheme.secondary)
                    }
                    Text("No tool activity recorded in this range.")
                        .font(.system(size: 11))
                        .foregroundStyle(LMTheme.secondary)
                    Text("Tool calls are shown only when a connected client reports them.")
                        .font(.system(size: 10))
                        .foregroundStyle(LMTheme.secondary)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            } else {
                VStack(alignment: .leading, spacing: 8) {
                    HStack(alignment: .firstTextBaseline, spacing: 6) {
                        Text(total.formatted())
                            .font(.system(size: 26, weight: .bold))
                            .monospacedDigit()
                        Text("tool calls")
                            .font(.system(size: 11))
                            .foregroundStyle(LMTheme.secondary)
                    }
                    MultiSeriesChart(series: series, days: days, subtitle: nil, height: 110)
                }
            }
        }
    }

    private func latencyCard(_ data: TimelineData) -> some View {
        let ttft = data.requests.compactMap(\.timeToFirstTokenMs)
        let decode = data.requests.compactMap(\.decodeRate)
        let failed = data.requests.filter { $0.status == "Failed" || $0.status == "Timed out" }.count
        let cancelled = data.requests.filter { $0.status == "Cancelled" }.count
        return SectionCard("Latency and outcomes", trailing: "\(data.requests.count) requests") {
            VStack(alignment: .leading, spacing: 10) {
                LabeledContent("TTFT p50 / p95", value: "\(LMFormat.ms(percentile(ttft, 0.5))) / \(LMFormat.ms(percentile(ttft, 0.95)))")
                LabeledContent("Decode p50 / p95", value: "\(LMFormat.tokenRate(percentile(decode, 0.5))) / \(LMFormat.tokenRate(percentile(decode, 0.95)))")
                LabeledContent("Failed / timed out", value: failed.formatted())
                LabeledContent("Cancelled", value: cancelled.formatted())
                LabeledContent("Completed", value: data.requests.filter { $0.status == "Done" }.count.formatted())
                Text("Percentiles use raw eligible request samples; sample count is shown by the request total.")
                    .font(.system(size: 10))
                    .foregroundStyle(LMTheme.secondary)
            }
            .font(.system(size: 12))
            .monospacedDigit()
        }
    }

    private func errorTrendCard(_ data: TimelineData) -> some View {
        let buckets = dayBuckets(data)
        return SectionCard("Error and cancellation trend", trailing: "Requests / day") {
            Chart {
                ForEach(buckets, id: \.day) { bucket in
                    BarMark(x: .value("Day", bucket.day, unit: .day),
                            y: .value("Failed", bucket.failed))
                        .foregroundStyle(by: .value("Series", "Failed"))
                    BarMark(x: .value("Day", bucket.day, unit: .day),
                            y: .value("Cancelled", bucket.cancelled))
                        .foregroundStyle(by: .value("Series", "Cancelled"))
                }
            }
            .chartForegroundStyleScale(["Failed": LMTheme.critical, "Cancelled": LMTheme.thermal])
            .chartLegend(position: .bottom, alignment: .leading)
            .frame(height: 140)
        }
    }

    private struct DayBucket {
        let day: Date
        let input: Int
        let output: Int
        let failed: Int
        let cancelled: Int
    }

    private func rangeDays(_ data: TimelineData) -> [Date] {
        let calendar = Calendar.current
        let start = calendar.startOfDay(for: Date(timeIntervalSince1970: data.startUtc))
        let end = calendar.startOfDay(for: Date(timeIntervalSince1970: data.endUtc))
        guard start <= end else { return [] }
        var days: [Date] = []
        var cursor = start
        while cursor <= end {
            days.append(cursor)
            guard let next = calendar.date(byAdding: .day, value: 1, to: cursor) else { break }
            cursor = next
        }
        return days
    }

    private func dayBuckets(_ data: TimelineData) -> [DayBucket] {
        let calendar = Calendar.current
        var map: [Date: (Int, Int, Int, Int)] = [:]
        for request in data.requests {
            guard let timestamp = request.finishedAtUtc ?? request.receivedAtUtc ?? request.startedAtUtc else { continue }
            let day = calendar.startOfDay(for: Date(timeIntervalSince1970: timestamp))
            var value = map[day] ?? (0, 0, 0, 0)
            value.0 += request.promptTokens ?? 0
            value.1 += request.generatedTokens ?? 0
            if request.status == "Failed" || request.status == "Timed out" { value.2 += 1 }
            if request.status == "Cancelled" { value.3 += 1 }
            map[day] = value
        }
        return rangeDays(data).map { day in
            let value = map[day] ?? (0, 0, 0, 0)
            return DayBucket(day: day, input: value.0, output: value.1,
                             failed: value.2, cancelled: value.3)
        }
    }

    private func modelDaySeries(_ data: TimelineData, days: [Date]) -> [ModelSeries] {
        let calendar = Calendar.current
        let rollups = data.modelRollups.sorted { $0.generatedTokens > $1.generatedTokens }
        var selected: [String] = []
        for modality in AnalyticsModality.allCases {
            if let top = rollups.first(where: { AnalyticsModality.classify($0.modelId) == modality }),
               !selected.contains(top.modelId) {
                selected.append(top.modelId)
            }
        }
        for rollup in rollups where selected.count < 6 && !selected.contains(rollup.modelId) {
            selected.append(rollup.modelId)
        }
        let palette: [Color] = [LMTheme.inference, LMTheme.memory, LMTheme.compute,
                                LMTheme.thermal, LMTheme.vision, LMTheme.secondary]
        var map: [String: [Date: Double]] = [:]
        for request in data.requests {
            guard let timestamp = request.finishedAtUtc ?? request.receivedAtUtc ?? request.startedAtUtc else { continue }
            let day = calendar.startOfDay(for: Date(timeIntervalSince1970: timestamp))
            map[request.modelId, default: [:]][day, default: 0] += Double(request.generatedTokens ?? 0)
        }
        return selected.enumerated().map { index, model in
            ModelSeries(id: model, name: model,
                        values: days.map { map[model]?[$0] ?? 0 },
                        color: palette[index % palette.count])
        }
    }

    private func compactTokens(_ value: Double) -> String {
        compactTokenCount(value)
    }

    private func percentile(_ values: [Double], _ fraction: Double) -> Double? {
        guard !values.isEmpty else { return nil }
        let sorted = values.sorted()
        let index = Int(Double(sorted.count - 1) * fraction)
        return sorted[index]
    }

    private func delta(_ current: Int, _ previous: Int) -> String {
        guard previous > 0 else { return "No prior data" }
        let change = Double(current - previous) / Double(previous) * 100
        let arrow = change >= 0 ? "↑" : "↓"
        return "\(arrow) \(abs(change).formatted(.number.precision(.fractionLength(0...1))))% vs prior period"
    }

    private func delta(_ current: Double, _ previous: Double) -> String {
        guard previous > 0 else { return "No prior data" }
        let change = (current - previous) / previous * 100
        let arrow = change >= 0 ? "↑" : "↓"
        return "\(arrow) \(abs(change).formatted(.number.precision(.fractionLength(0...1))))% vs prior period"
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
        let start = end.addingTimeInterval(-range.seconds)
        let previousStart = start.addingTimeInterval(-range.seconds)
        do {
            let result = try await Task.detached(priority: .userInitiated) {
                let current = try store.timeline(start: start, end: end, maxPoints: 500)
                let previous = try store.timeline(start: previousStart, end: start, maxPoints: 200)
                return (current, previous)
            }.value
            data = result.0
            previousData = result.1
        } catch {
            errorMessage = error.localizedDescription
        }
        isLoading = false
    }

    private func exportCSV() {
        if workspace.isDemo {
            exportDemoCSV()
            return
        }
        guard let data else { return }
        var lines = ["request_id,model_id,status,finish_reason,started_at_utc,finished_at_utc,prompt_tokens,reused_tokens,actual_prefill_tokens,generated_tokens,decode_rate,duration_ms,time_to_first_token_ms,queue_ms,prefill_ms,decode_ms,context_used"]
        for request in data.requests {
            let fields: [String] = [
                request.requestId,
                request.modelId,
                request.status ?? "",
                request.finishReason ?? "",
                request.startedAtUtc.map { String($0) } ?? "",
                request.finishedAtUtc.map { String($0) } ?? "",
                request.promptTokens.map(String.init) ?? "",
                request.reusedTokens.map(String.init) ?? "",
                request.actualPrefillTokens.map(String.init) ?? "",
                request.generatedTokens.map(String.init) ?? "",
                request.decodeRate.map { String($0) } ?? "",
                request.durationMs.map { String($0) } ?? "",
                request.timeToFirstTokenMs.map { String($0) } ?? "",
                request.queueMs.map { String($0) } ?? "",
                request.prefillMs.map { String($0) } ?? "",
                request.decodeMs.map { String($0) } ?? "",
                request.contextUsed.map(String.init) ?? "",
            ]
            lines.append(fields.map(csvEscape).joined(separator: ","))
        }
        saveCSV(lines: lines, name: "LocalMonitor-analytics-\(range.rawValue).csv")
    }

    private func exportDemoCSV() {
        var lines = ["day,input_tokens_millions,output_tokens_millions"]
        for day in DemoData.tokenDays {
            lines.append("\(day.label),\(day.input),\(day.output)")
        }
        saveCSV(lines: lines, name: "LocalMonitor-illustrative-analytics-\(range.rawValue).csv")
    }

    private func saveCSV(lines: [String], name: String) {
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.commaSeparatedText]
        panel.nameFieldStringValue = name
        if panel.runModal() == .OK, let url = panel.url {
            try? lines.joined(separator: "\n").write(to: url, atomically: true, encoding: .utf8)
        }
    }

    private func csvEscape(_ value: String) -> String {
        if value.contains(",") || value.contains("\"") || value.contains("\n") {
            return "\"" + value.replacingOccurrences(of: "\"", with: "\"\"") + "\""
        }
        return value
    }
}
