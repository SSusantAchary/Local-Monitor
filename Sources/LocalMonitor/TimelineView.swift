import AppKit
import Charts
import SwiftUI
import UniformTypeIdentifiers

enum TimelineRange: String, CaseIterable, Identifiable {
    case hour = "1h"
    case day = "24h"
    case week = "7d"
    case month = "30d"

    var id: Self { self }

    var seconds: TimeInterval {
        switch self {
        case .hour: 3600
        case .day: 86400
        case .week: 7 * 86400
        case .month: 30 * 86400
        }
    }

    var maxPoints: Int {
        switch self {
        case .hour: 1200
        case .day: 1440
        case .week: 2016
        case .month: 2000
        }
    }
}

struct TimelineView: View {
    let monitor: Monitor
    let historySettings: HistorySettings

    @State private var range: TimelineRange = .hour
    @State private var data: TimelineData?
    @State private var isLoading = false
    @State private var errorMessage: String?
    @State private var selectedDate: Date?
    @State private var selectedRequestID: String?
    @State private var queryDurationMs: Double?
    @State private var refreshToken = 0
    @State private var showExport = false
    @State private var showDeleteConfirm = false

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                header
                if let errorMessage {
                    Label(errorMessage, systemImage: "exclamationmark.triangle")
                        .foregroundStyle(.orange)
                }
                if let historyError = monitor.historyError {
                    Label(historyError, systemImage: "externaldrive.badge.exclamationmark")
                        .foregroundStyle(.orange)
                }
                if isLoading && data == nil {
                    ProgressView("Loading history…")
                        .frame(maxWidth: .infinity, minHeight: 220)
                } else if let data {
                    charts(data)
                    scrubber(data)
                    diagnosesSection(data)
                    requestsSection(data)
                    modelRollupsSection(data)
                    processesSection(data)
                    selectedTimeSection(data)
                    selectedRequestSection(data)
                } else {
                    ContentUnavailableView("No history yet", systemImage: "chart.xyaxis.line",
                                           description: Text("LocalMonitor records host and MLX-One metrics while it runs."))
                }
            }
            .padding(20)
            .frame(maxWidth: 1180)
            .frame(maxWidth: .infinity)
        }
        .frame(minWidth: 760, minHeight: 500)
        .task(id: "\(range.rawValue)-\(refreshToken)") {
            await load()
        }
        .sheet(isPresented: $showExport) {
            HistoryExportSheet(monitor: monitor, range: range, isPresented: $showExport)
        }
        .confirmationDialog("Delete all local history?", isPresented: $showDeleteConfirm) {
            Button("Delete History", role: .destructive) {
                deleteHistory()
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("This removes host samples, requests, markers, process samples, and rollups from the local SQLite database.")
        }
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .firstTextBaseline, spacing: 12) {
                Label("Timeline", systemImage: "chart.xyaxis.line")
                    .font(.largeTitle.bold())
                Spacer()
                Picker("Range", selection: $range) {
                    ForEach(TimelineRange.allCases) { range in
                        Text(range.rawValue).tag(range)
                    }
                }
                .pickerStyle(.segmented)
                .frame(width: 220)
                Button {
                    refreshToken += 1
                } label: {
                    Label("Refresh", systemImage: "arrow.clockwise")
                }
                Button {
                    showExport = true
                } label: {
                    Label("Export", systemImage: "square.and.arrow.up")
                }
                Button(role: .destructive) {
                    showDeleteConfirm = true
                } label: {
                    Label("Delete", systemImage: "trash")
                }
            }
            HStack(spacing: 12) {
                if let queryDurationMs {
                    Text("Query \(queryDurationMs.formatted(.number.precision(.fractionLength(0...1)))) ms")
                        .monospacedDigit()
                }
                if let stats = monitor.historyStats {
                    Text("DB \(bytes(Int64(clamping: stats.totalBytes))) · \(stats.hostSamples) host · \(stats.requests) requests")
                        .monospacedDigit()
                }
                Text("Retention: raw \(Int(historySettings.rawRetentionHours))h · 1m \(Int(historySettings.rollup1mRetentionDays))d · 5m \(Int(historySettings.rollup5mRetentionDays))d · requests \(Int(historySettings.requestRetentionDays))d")
            }
            .font(.caption)
            .foregroundStyle(.secondary)
        }
    }

    @ViewBuilder
    private func charts(_ data: TimelineData) -> some View {
        let start = Date(timeIntervalSince1970: data.startUtc)
        let end = Date(timeIntervalSince1970: data.endUtc)
        VStack(alignment: .leading, spacing: 14) {
            chartCard("Requests and markers") {
                requestChart(data, start: start, end: end)
            }
            chartCard("CPU") {
                cpuChart(data, start: start, end: end)
            }
            chartCard("Memory pressure") {
                memoryPressureChart(data, start: start, end: end)
            }
            chartCard("Swap activity") {
                swapChart(data, start: start, end: end)
            }
            chartCard("Disk traffic") {
                diskChart(data, start: start, end: end)
            }
            chartCard("Network throughput") {
                networkChart(data, start: start, end: end)
            }
            chartCard("Thermal state") {
                thermalChart(data, start: start, end: end)
            }
        }
    }

    private func chartCard<Content: View>(_ title: String,
                                          @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title).font(.headline)
            content()
        }
        .padding(12)
        .background(Color(nsColor: .controlBackgroundColor), in: RoundedRectangle(cornerRadius: 10))
    }

    private func requestChart(_ data: TimelineData, start: Date, end: Date) -> some View {
        Chart {
            ForEach(data.requests, id: \.id) { request in
                if let requestStart = request.startDate, let requestEnd = request.endDate {
                    RectangleMark(
                        xStart: .value("Start", requestStart),
                        xEnd: .value("End", requestEnd),
                        yStart: .value("Track", 0),
                        yEnd: .value("Track", 1)
                    )
                    .foregroundStyle(statusColor(request.status))
                    .opacity(0.8)
                }
            }
            ForEach(importantMarkers(data.markers), id: \.id) { marker in
                RuleMark(x: .value("Marker", marker.date))
                    .foregroundStyle(.orange)
                    .lineStyle(StrokeStyle(lineWidth: 1, dash: [3, 3]))
                    .annotation(position: .top, alignment: .leading) {
                        Text(marker.kind)
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                    }
            }
            if let selectedDate {
                RuleMark(x: .value("Selected", selectedDate))
                    .foregroundStyle(.primary.opacity(0.5))
            }
        }
        .chartXScale(domain: start...end)
        .chartYAxis(.hidden)
        .frame(height: 90)
    }

    private func cpuChart(_ data: TimelineData, start: Date, end: Date) -> some View {
        let segments = segments(for: data.host) { $0.cpuPercent }
        return Chart {
            ForEach(segments.indices, id: \.self) { index in
                ForEach(segments[index], id: \.id) { point in
                    if let value = point.cpuPercent {
                        LineMark(x: .value("Time", point.date),
                                 y: .value("CPU", value),
                                 series: .value("Segment", index))
                            .foregroundStyle(.teal)
                        PointMark(x: .value("Time", point.date),
                                  y: .value("CPU", value))
                            .symbolSize(4)
                            .foregroundStyle(.teal)
                    }
                }
            }
            if let selectedDate {
                RuleMark(x: .value("Selected", selectedDate))
                    .foregroundStyle(.secondary)
            }
        }
        .chartXScale(domain: start...end)
        .chartYScale(domain: 0...100)
        .frame(height: 130)
    }

    private func memoryPressureChart(_ data: TimelineData, start: Date, end: Date) -> some View {
        let segments = segments(for: data.host) { point in
            point.memoryPressure.map { Double($0) }
        }
        return Chart {
            ForEach(segments.indices, id: \.self) { index in
                ForEach(segments[index], id: \.id) { point in
                    if let value = point.memoryPressure {
                        LineMark(x: .value("Time", point.date),
                                 y: .value("Pressure", Double(value)),
                                 series: .value("Segment", index))
                            .interpolationMethod(.stepEnd)
                            .foregroundStyle(.orange)
                    }
                }
            }
            if let selectedDate {
                RuleMark(x: .value("Selected", selectedDate))
                    .foregroundStyle(.secondary)
            }
        }
        .chartXScale(domain: start...end)
        .chartYScale(domain: 0...4)
        .frame(height: 100)
    }

    private func swapChart(_ data: TimelineData, start: Date, end: Date) -> some View {
        let inSegments = segments(for: data.host) { $0.swapInBps }
        let outSegments = segments(for: data.host) { $0.swapOutBps }
        return Chart {
            ForEach(inSegments.indices, id: \.self) { index in
                ForEach(inSegments[index], id: \.id) { point in
                    if let value = point.swapInBps {
                        LineMark(x: .value("Time", point.date),
                                 y: .value("Bytes/s", value),
                                 series: .value("Series", "Swap in \(index)"))
                            .foregroundStyle(.orange)
                    }
                }
            }
            ForEach(outSegments.indices, id: \.self) { index in
                ForEach(outSegments[index], id: \.id) { point in
                    if let value = point.swapOutBps {
                        LineMark(x: .value("Time", point.date),
                                 y: .value("Bytes/s", value),
                                 series: .value("Series", "Swap out \(index)"))
                            .foregroundStyle(.red)
                    }
                }
            }
            if let selectedDate {
                RuleMark(x: .value("Selected", selectedDate))
                    .foregroundStyle(.secondary)
            }
        }
        .chartXScale(domain: start...end)
        .frame(height: 100)
    }

    private func diskChart(_ data: TimelineData, start: Date, end: Date) -> some View {
        let readSegments = segments(for: data.host) { $0.diskReadBps }
        let writeSegments = segments(for: data.host) { $0.diskWriteBps }
        return Chart {
            ForEach(readSegments.indices, id: \.self) { index in
                ForEach(readSegments[index], id: \.id) { point in
                    if let value = point.diskReadBps {
                        LineMark(x: .value("Time", point.date),
                                 y: .value("Bytes/s", value),
                                 series: .value("Series", "Read \(index)"))
                            .foregroundStyle(.teal)
                    }
                }
            }
            ForEach(writeSegments.indices, id: \.self) { index in
                ForEach(writeSegments[index], id: \.id) { point in
                    if let value = point.diskWriteBps {
                        LineMark(x: .value("Time", point.date),
                                 y: .value("Bytes/s", value),
                                 series: .value("Series", "Write \(index)"))
                            .foregroundStyle(.blue)
                    }
                }
            }
            if let selectedDate {
                RuleMark(x: .value("Selected", selectedDate))
                    .foregroundStyle(.secondary)
            }
        }
        .chartXScale(domain: start...end)
        .frame(height: 100)
    }

    private func networkChart(_ data: TimelineData, start: Date, end: Date) -> some View {
        let rxSegments = segments(for: data.host) { $0.netPhysicalRxBps }
        let txSegments = segments(for: data.host) { $0.netPhysicalTxBps }
        let vrxSegments = segments(for: data.host) { $0.netVirtualRxBps }
        let vtxSegments = segments(for: data.host) { $0.netVirtualTxBps }
        return Chart {
            ForEach(rxSegments.indices, id: \.self) { index in
                ForEach(rxSegments[index], id: \.id) { point in
                    if let value = point.netPhysicalRxBps {
                        LineMark(x: .value("Time", point.date),
                                 y: .value("Bytes/s", value),
                                 series: .value("Series", "Physical RX \(index)"))
                            .foregroundStyle(.teal)
                    }
                }
            }
            ForEach(txSegments.indices, id: \.self) { index in
                ForEach(txSegments[index], id: \.id) { point in
                    if let value = point.netPhysicalTxBps {
                        LineMark(x: .value("Time", point.date),
                                 y: .value("Bytes/s", value),
                                 series: .value("Series", "Physical TX \(index)"))
                            .foregroundStyle(.blue)
                    }
                }
            }
            ForEach(vrxSegments.indices, id: \.self) { index in
                ForEach(vrxSegments[index], id: \.id) { point in
                    if let value = point.netVirtualRxBps {
                        LineMark(x: .value("Time", point.date),
                                 y: .value("Bytes/s", value),
                                 series: .value("Series", "Virtual RX \(index)"))
                            .foregroundStyle(.orange)
                    }
                }
            }
            ForEach(vtxSegments.indices, id: \.self) { index in
                ForEach(vtxSegments[index], id: \.id) { point in
                    if let value = point.netVirtualTxBps {
                        LineMark(x: .value("Time", point.date),
                                 y: .value("Bytes/s", value),
                                 series: .value("Series", "Virtual TX \(index)"))
                            .foregroundStyle(.red)
                    }
                }
            }
            if let selectedDate {
                RuleMark(x: .value("Selected", selectedDate))
                    .foregroundStyle(.secondary)
            }
        }
        .chartXScale(domain: start...end)
        .frame(height: 100)
    }

    private func thermalChart(_ data: TimelineData, start: Date, end: Date) -> some View {
        let segments = segments(for: data.host) { point in
            point.thermalState.map { Double($0) }
        }
        return Chart {
            ForEach(segments.indices, id: \.self) { index in
                ForEach(segments[index], id: \.id) { point in
                    if let value = point.thermalState {
                        LineMark(x: .value("Time", point.date),
                                 y: .value("Thermal", Double(value)),
                                 series: .value("Segment", index))
                            .interpolationMethod(.stepEnd)
                            .foregroundStyle(.purple)
                    }
                }
            }
            if let selectedDate {
                RuleMark(x: .value("Selected", selectedDate))
                    .foregroundStyle(.secondary)
            }
        }
        .chartXScale(domain: start...end)
        .chartYScale(domain: 0...3)
        .frame(height: 80)
    }

    private func scrubber(_ data: TimelineData) -> some View {
        let start = data.startUtc
        let end = data.endUtc
        let binding = Binding<Double>(
            get: { selectedDate?.timeIntervalSince1970 ?? end },
            set: { selectedDate = Date(timeIntervalSince1970: $0) }
        )
        return VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text("Scrub time").font(.headline)
                Spacer()
                if let selectedDate {
                    Text(selectedDate.formatted(date: .abbreviated, time: .standard))
                        .monospacedDigit()
                        .foregroundStyle(.secondary)
                    Button("Clear") { self.selectedDate = nil }
                        .buttonStyle(.link)
                }
            }
            Slider(value: binding, in: start...max(start + 1, end))
        }
    }

    private func diagnosesSection(_ data: TimelineData) -> some View {
        GroupBox("Explanations") {
            if data.diagnoses.isEmpty {
                Text("No deterministic explanation met the evidence threshold for this window.")
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, alignment: .leading)
            } else {
                VStack(alignment: .leading, spacing: 12) {
                    ForEach(Array(data.diagnoses.enumerated()), id: \.offset) { _, diagnosis in
                        VStack(alignment: .leading, spacing: 4) {
                            Label(diagnosis.title, systemImage: "lightbulb")
                                .font(.headline)
                            Text(diagnosis.summary)
                            Text("Window \(date(diagnosis.windowStartUtc)) – \(date(diagnosis.windowEndUtc)) · Source \(diagnosis.source) · \(diagnosis.relationship) · \(diagnosis.coverage)")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                            Text("Contributing rows: \(diagnosis.contributingRows.joined(separator: ", "))")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                            Text("Experiment: \(diagnosis.experiment)")
                                .font(.callout)
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(10)
                        .background(Color(nsColor: .textBackgroundColor), in: RoundedRectangle(cornerRadius: 8))
                    }
                }
            }
        }
    }

    private func requestsSection(_ data: TimelineData) -> some View {
        GroupBox("Requests") {
            if data.requests.isEmpty {
                Text("No completed requests in this window.")
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, alignment: .leading)
            } else {
                Table(data.requests, selection: $selectedRequestID) {
                    TableColumn("Model", value: \.modelId)
                    TableColumn("Status", value: \.statusSort)
                    TableColumn("Finish", value: \.finishReasonSort)
                    TableColumn("Input") { row in
                        Text(count(row.promptTokens)).monospacedDigit()
                    }
                    TableColumn("Reused") { row in
                        Text(count(row.reusedTokens)).monospacedDigit()
                    }
                    TableColumn("Output") { row in
                        Text(count(row.generatedTokens)).monospacedDigit()
                    }
                    TableColumn("Decode") { row in
                        Text(tokenRate(row.decodeRate)).monospacedDigit()
                    }
                    TableColumn("TTFT") { row in
                        Text(ms(row.timeToFirstTokenMs)).monospacedDigit()
                    }
                    TableColumn("Queue") { row in
                        Text(ms(row.queueMs)).monospacedDigit()
                    }
                    TableColumn("Duration") { row in
                        Text(ms(row.durationMs)).monospacedDigit()
                    }
                }
                .frame(minHeight: 180)
            }
        }
    }

    private func modelRollupsSection(_ data: TimelineData) -> some View {
        GroupBox("Per-model token rollups") {
            if data.modelRollups.isEmpty {
                Text("No model rollups in this window.")
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, alignment: .leading)
            } else {
                Table(data.modelRollups) {
                    TableColumn("Model", value: \.modelId)
                    TableColumn("Requests") { row in
                        Text(row.requestCount.formatted()).monospacedDigit()
                    }
                    TableColumn("Done") { row in
                        Text(row.completedCount.formatted()).monospacedDigit()
                    }
                    TableColumn("Cancelled") { row in
                        Text(row.cancelledCount.formatted()).monospacedDigit()
                    }
                    TableColumn("Failed") { row in
                        Text(row.failedCount.formatted()).monospacedDigit()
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
                    TableColumn("Prefill") { row in
                        Text(tokenRate(row.prefillTokensPerSecond)).monospacedDigit()
                    }
                    TableColumn("Decode") { row in
                        Text(tokenRate(row.decodeTokensPerSecond)).monospacedDigit()
                    }
                }
                .frame(minHeight: 120)
            }
        }
    }

    private func processesSection(_ data: TimelineData) -> some View {
        GroupBox("Top processes in window") {
            if data.processes.isEmpty {
                Text("No process samples in this window.")
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, alignment: .leading)
            } else {
                Table(data.processes) {
                    TableColumn("Process", value: \.name)
                    TableColumn("PID") { row in
                        Text(String(row.pid)).monospacedDigit()
                    }
                    TableColumn("Group", value: \.groupSort)
                    TableColumn("Max CPU") { row in
                        Text(percent(row.maxCpuPercent)).monospacedDigit()
                    }
                    TableColumn("Max footprint") { row in
                        Text(bytes(row.maxFootprintBytes)).monospacedDigit()
                    }
                    TableColumn("Disk read") { row in
                        Text(rate(row.diskReadBps)).monospacedDigit()
                    }
                    TableColumn("Disk write") { row in
                        Text(rate(row.diskWriteBps)).monospacedDigit()
                    }
                }
                .frame(minHeight: 140)
            }
        }
    }

    @ViewBuilder
    private func selectedTimeSection(_ data: TimelineData) -> some View {
        if let selectedDate, let point = nearestPoint(to: selectedDate, in: data.host) {
            GroupBox("Selected time") {
                VStack(alignment: .leading, spacing: 6) {
                    Text(selectedDate.formatted(date: .abbreviated, time: .standard))
                        .font(.headline)
                    LabeledContent("CPU", value: percent(point.cpuPercent))
                    LabeledContent("Memory pressure", value: pressureLabel(point.memoryPressure))
                    LabeledContent("Swap used", value: bytes(point.swapUsedBytes))
                    LabeledContent("Swap in / out", value: "\(rate(point.swapInBps)) / \(rate(point.swapOutBps))")
                    LabeledContent("Disk read / write", value: "\(rate(point.diskReadBps)) / \(rate(point.diskWriteBps))")
                    LabeledContent("Network physical RX / TX", value: "\(rate(point.netPhysicalRxBps)) / \(rate(point.netPhysicalTxBps))")
                    LabeledContent("Thermal", value: thermalLabel(point.thermalState))
                    if point.gap {
                        Label("Coverage gap at this sample", systemImage: "exclamationmark.triangle")
                            .foregroundStyle(.orange)
                    }
                    let overlapping = data.requests.filter { request in
                        guard let start = request.startDate, let end = request.endDate else { return false }
                        return selectedDate >= start && selectedDate <= end
                    }
                    if !overlapping.isEmpty {
                        Text("Requests at this time").font(.caption.bold()).foregroundStyle(.secondary)
                        ForEach(overlapping, id: \.id) { request in
                            Text("\(request.modelId) · \(request.status ?? "—") · \(count(request.generatedTokens)) output")
                                .font(.callout)
                        }
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .monospacedDigit()
            }
        }
    }

    @ViewBuilder
    private func selectedRequestSection(_ data: TimelineData) -> some View {
        if let selectedRequestID, let request = data.requests.first(where: { $0.id == selectedRequestID }) {
            GroupBox("Selected request") {
                VStack(alignment: .leading, spacing: 6) {
                    Text(request.modelId).font(.headline)
                    LabeledContent("Request ID", value: request.requestId)
                    LabeledContent("Status", value: request.status ?? "—")
                    LabeledContent("Finish reason", value: request.finishReason ?? "—")
                    LabeledContent("Input / reused / evaluated", value: "\(count(request.promptTokens)) / \(count(request.reusedTokens)) / \(count(request.actualPrefillTokens))")
                    LabeledContent("Output", value: count(request.generatedTokens))
                    LabeledContent("Decode", value: tokenRate(request.decodeRate))
                    LabeledContent("TTFT", value: ms(request.timeToFirstTokenMs))
                    LabeledContent("Queue", value: ms(request.queueMs))
                    LabeledContent("Prefill / decode time", value: "\(ms(request.prefillMs)) / \(ms(request.decodeMs))")
                    LabeledContent("Duration", value: ms(request.durationMs))
                    LabeledContent("Context used", value: count(request.contextUsed))
                    LabeledContent("Memory used / peak", value: "\(bytes(request.memoryUsedBytes)) / \(bytes(request.memoryPeakBytes))")
                    LabeledContent("Cache", value: "\(bytes(request.cacheBytes)) · \(request.cacheBackend ?? "—")")
                    LabeledContent("Alignment uncertainty", value: ms(request.alignmentUncertaintyMs))
                    if let start = request.startDate, let end = request.endDate {
                        let window = data.host.filter { $0.date >= start && $0.date <= end }
                        if !window.isEmpty {
                            Text("Host samples during request").font(.caption.bold()).foregroundStyle(.secondary)
                            ForEach(Array(window.prefix(6)), id: \.id) { point in
                                Text("\(date(point.tsUtc)) · CPU \(percent(point.cpuPercent)) · pressure \(pressureLabel(point.memoryPressure)) · swap-in \(rate(point.swapInBps))")
                                    .font(.caption)
                                    .monospacedDigit()
                            }
                        }
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .monospacedDigit()
            }
        }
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
        let maxPoints = range.maxPoints
        let clock = ContinuousClock()
        let started = clock.now
        do {
            let result = try await Task.detached(priority: .userInitiated) {
                try store.timeline(start: start, end: end, maxPoints: maxPoints)
            }.value
            let elapsed = clock.now - started
            queryDurationMs = Double(elapsed.components.seconds) * 1000
                + Double(elapsed.components.attoseconds) / 1e15
            data = result
            if selectedDate == nil { selectedDate = end }
            monitor.refreshHistoryStats()
        } catch {
            errorMessage = error.localizedDescription
        }
        isLoading = false
    }

    private func deleteHistory() {
        do {
            try monitor.deleteHistory()
            data = nil
            selectedRequestID = nil
            refreshToken += 1
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private func segments(for points: [TimelineHostPoint],
                          value: (TimelineHostPoint) -> Double?) -> [[TimelineHostPoint]] {
        var result: [[TimelineHostPoint]] = []
        var current: [TimelineHostPoint] = []
        for point in points {
            if point.gap || value(point) == nil {
                if !current.isEmpty {
                    result.append(current)
                    current = []
                }
                continue
            }
            current.append(point)
        }
        if !current.isEmpty { result.append(current) }
        return result
    }

    private func importantMarkers(_ markers: [TimelineMarker]) -> [TimelineMarker] {
        let importantKinds: Set<String> = [
            "startup", "runtime_connected", "runtime_restart", "gap", "warm_decode",
            "memory_pressure_warning", "memory_pressure_critical", "queue_end",
        ]
        return markers.filter { $0.severity >= 1 || importantKinds.contains($0.kind) }.prefix(40).map { $0 }
    }

    private func nearestPoint(to date: Date, in points: [TimelineHostPoint]) -> TimelineHostPoint? {
        points.min { abs($0.tsUtc - date.timeIntervalSince1970) < abs($1.tsUtc - date.timeIntervalSince1970) }
    }

    private func statusColor(_ status: String?) -> Color {
        switch status?.lowercased() {
        case "done": .teal
        case "cancelled": .orange
        case "failed", "timed out": .red
        default: .gray
        }
    }

    private func count(_ value: Int?) -> String {
        guard let value, value >= 0 else { return "—" }
        return value.formatted()
    }

    private func bytes(_ value: Int64?) -> String {
        guard let value, value >= 0 else { return "—" }
        return ByteCountFormatter.string(fromByteCount: value, countStyle: .memory)
    }

    private func rate(_ value: Double?) -> String {
        guard let value, value.isFinite, value >= 0 else { return "—" }
        return ByteCountFormatter.string(fromByteCount: Int64(max(0, value)), countStyle: .file) + "/s"
    }

    private func tokenRate(_ value: Double?) -> String {
        guard let value, value.isFinite, value >= 0 else { return "—" }
        return value.formatted(.number.precision(.fractionLength(0...1))) + " tok/s"
    }

    private func percent(_ value: Double?) -> String {
        guard let value, value.isFinite, value >= 0 else { return "—" }
        return value.formatted(.number.precision(.fractionLength(1))) + "%"
    }

    private func ms(_ value: Double?) -> String {
        guard let value, value.isFinite, value >= 0 else { return "—" }
        return value.formatted(.number.precision(.fractionLength(0...1))) + " ms"
    }

    private func pressureLabel(_ value: Int?) -> String {
        switch value {
        case 1: "Normal"
        case 2: "Warning"
        case 4: "Critical"
        default: "Unavailable"
        }
    }

    private func thermalLabel(_ value: Int?) -> String {
        switch value {
        case 0: "Nominal"
        case 1: "Fair"
        case 2: "Serious"
        case 3: "Critical"
        default: "Unavailable"
        }
    }

    private func date(_ timestamp: Double) -> String {
        Date(timeIntervalSince1970: timestamp).formatted(date: .abbreviated, time: .standard)
    }
}

struct HistoryExportSheet: View {
    let monitor: Monitor
    let range: TimelineRange
    @Binding var isPresented: Bool

    @State private var includeProcessNames = false
    @State private var includeModelIDs = false
    @State private var preview = ""
    @State private var exportData: Data?
    @State private var errorMessage: String?
    @State private var isLoading = false

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Label("Export history", systemImage: "square.and.arrow.up")
                    .font(.title2.bold())
                Spacer()
                Text(range.rawValue).foregroundStyle(.secondary)
            }
            Text("Prompts, completions, environment values, command arguments, and credentials are never stored or exported. Process names and model IDs are redacted by default.")
                .font(.callout)
                .foregroundStyle(.secondary)
            Toggle("Include process names", isOn: $includeProcessNames)
            Toggle("Include model IDs", isOn: $includeModelIDs)
            HStack {
                Button("Refresh Preview") {
                    Task { await loadPreview() }
                }
                .disabled(isLoading)
                if isLoading {
                    ProgressView().controlSize(.small)
                }
                Spacer()
                Button("Save…") {
                    save()
                }
                .disabled(exportData == nil)
                Button("Close") {
                    isPresented = false
                }
            }
            if let errorMessage {
                Label(errorMessage, systemImage: "exclamationmark.triangle")
                    .foregroundStyle(.orange)
            }
            ScrollView {
                Text(preview.isEmpty ? "No preview yet." : preview)
                    .font(.caption.monospaced())
                    .textSelection(.enabled)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(10)
            }
            .background(Color(nsColor: .textBackgroundColor), in: RoundedRectangle(cornerRadius: 8))
        }
        .padding(20)
        .frame(width: 760, height: 580)
        .task { await loadPreview() }
        .onChange(of: includeProcessNames) { _, _ in Task { await loadPreview() } }
        .onChange(of: includeModelIDs) { _, _ in Task { await loadPreview() } }
    }

    private func loadPreview() async {
        isLoading = true
        errorMessage = nil
        guard let store = monitor.historyStoreForQueries() else {
            errorMessage = "History store is unavailable."
            isLoading = false
            return
        }
        let end = Date()
        let start = end.addingTimeInterval(-range.seconds)
        let names = includeProcessNames
        let models = includeModelIDs
        do {
            let data = try await Task.detached(priority: .userInitiated) {
                try store.export(start: start, end: end,
                                 includeProcessNames: names, includeModelIDs: models)
            }.value
            exportData = data
            preview = String(decoding: data.prefix(24_000), as: UTF8.self)
        } catch {
            errorMessage = error.localizedDescription
            exportData = nil
            preview = ""
        }
        isLoading = false
    }

    private func save() {
        guard let exportData else { return }
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.json]
        panel.nameFieldStringValue = "LocalMonitor-history-\(range.rawValue).json"
        panel.canCreateDirectories = true
        if panel.runModal() == .OK, let url = panel.url {
            do {
                try exportData.write(to: url)
            } catch {
                errorMessage = error.localizedDescription
            }
        }
    }
}

