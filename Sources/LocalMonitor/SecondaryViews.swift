import AppKit
import Charts
import SwiftUI
import UniformTypeIdentifiers

private struct AgentToolCall: Identifiable {
    let id = UUID()
    let ts: Double
    let tool: String
    let session: String
    let model: String
    let latencyMs: Double
    let success: Bool
}

private struct AgentSessionInfo: Identifiable {
    let id = UUID()
    let name: String
    let model: String
    let calls: Int
    let durationSeconds: Double
    let state: String
}

private struct AgentEventInfo: Identifiable {
    let id = UUID()
    let ts: Double
    let session: String
    let label: String
    let latencyMs: Double
}

private struct AgentToolPayload: Decodable {
    let tool: String
    let session: String
    let model: String
    let latencyMs: Double
    let success: Bool
}

private struct AgentSessionPayload: Decodable {
    let name: String
    let model: String
    let calls: Int
    let durationS: Double
    let state: String
}

private struct AgentEventPayload: Decodable {
    let session: String
    let label: String
    let latencyMs: Double
}

private struct AgentToolSeries: Identifiable {
    let id: String
    let name: String
    let values: [Double]
    let color: Color
}

private struct AgentToolBreakdownItem: Identifiable {
    let id: String
    let name: String
    let count: Int
    let color: Color
}

private struct AgentsToolsSnapshot {
    let activeAgents: Int
    let toolCalls: Int
    let successRate: Double
    let medianLatencyMs: Double
    let days: [Date]
    let series: [AgentToolSeries]
    let breakdown: [AgentToolBreakdownItem]
    let sessions: [AgentSessionInfo]
    let selectedSession: AgentSessionInfo?
    let selectedEvents: [AgentEventInfo]
}

private func decodeAgentPayload<T: Decodable>(_ type: T.Type, from label: String?) -> T? {
    guard let label, let data = label.data(using: .utf8) else { return nil }
    let decoder = JSONDecoder()
    decoder.keyDecodingStrategy = .convertFromSnakeCase
    return try? decoder.decode(type, from: data)
}

private func formatAgentDuration(_ seconds: Double) -> String {
    let total = Int(seconds.rounded())
    if total >= 60 {
        return "\(total / 60)m \(total % 60)s"
    }
    return "\(total)s"
}

private func formatAgentLatency(_ ms: Double) -> String {
    if ms >= 1000 {
        return (ms / 1000).formatted(.number.precision(.fractionLength(2))) + " s"
    }
    return Int(ms.rounded()).formatted() + " ms"
}

private struct AgentToolActivityChart: View {
    let series: [AgentToolSeries]
    let days: [Date]

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Chart {
                ForEach(series) { item in
                    ForEach(Array(item.values.enumerated()), id: \.offset) { index, value in
                        LineMark(x: .value("Day", index),
                                 y: .value("Calls", value),
                                 series: .value("Tool", item.name))
                            .foregroundStyle(item.color)
                            .lineStyle(StrokeStyle(lineWidth: 2, lineCap: .round, lineJoin: .round))
                            .interpolationMethod(.catmullRom)
                    }
                }
            }
            .chartYAxis {
                AxisMarks(position: .leading, values: .automatic(desiredCount: 5)) { value in
                    AxisGridLine().foregroundStyle(LMTheme.border.opacity(0.5))
                    AxisValueLabel {
                        if let number = value.as(Double.self) {
                            Text(number.formatted(.number.precision(.fractionLength(0))))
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
            .frame(height: 180)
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

private struct AgentToolBreakdownChart: View {
    let breakdown: [AgentToolBreakdownItem]
    let total: Int

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Chart {
                ForEach(breakdown) { item in
                    if item.count > 0 {
                        SectorMark(angle: .value("Calls", item.count),
                                   innerRadius: .ratio(0.64),
                                   angularInset: 1.5)
                            .foregroundStyle(item.color)
                            .cornerRadius(3)
                    }
                }
            }
            .frame(height: 120)
            .overlay {
                VStack(spacing: 1) {
                    Text(total.formatted())
                        .font(.system(size: 20, weight: .bold))
                        .monospacedDigit()
                    Text("tool calls")
                        .font(.system(size: 10))
                        .foregroundStyle(LMTheme.secondary)
                }
            }
            VStack(alignment: .leading, spacing: 6) {
                ForEach(breakdown) { item in
                    HStack(spacing: 6) {
                        Circle().fill(item.color).frame(width: 7, height: 7)
                        Text(item.name).font(.system(size: 11))
                        Spacer()
                        Text(total > 0
                             ? "\(Int((Double(item.count) / Double(total) * 100).rounded()))%"
                             : "0%")
                            .font(.system(size: 11, weight: .semibold))
                            .monospacedDigit()
                    }
                }
            }
        }
    }
}

struct AgentsToolsView: View {
    let monitor: Monitor
    let workspace: WorkspaceMode
    @State private var range: AnalyticsRange = .week
    @State private var data: TimelineData?
    @State private var isLoading = false
    @State private var errorMessage: String?

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                PageHeader("Agents & Tools", subtitle: "Inspect connected agent sessions and tool execution") {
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
                    HeaderButton(title: "Export", icon: "square.and.arrow.up") {
                        exportCSV()
                    }
                    .disabled(workspace.isDemo || liveToolCalls.isEmpty)
                }
                if workspace.isDemo {
                    dashboard(demoSnapshot)
                } else {
                    liveContent
                }
                HStack {
                    Text("Local metadata only · tool arguments are not recorded")
                    Spacer()
                    Text(workspace.isDemo ? "Dec 14–20, 2026 · illustrative" : "UTC storage · local timezone buckets")
                }
                .font(.system(size: 11))
                .foregroundStyle(LMTheme.secondary)
                .padding(.top, 2)
            }
            .padding(20)
            .frame(maxWidth: 1320)
            .frame(maxWidth: .infinity)
        }
        .task(id: "\(range.rawValue)-\(workspace.isDemo)") {
            if !workspace.isDemo { await load() }
        }
    }

    @ViewBuilder
    private var liveContent: some View {
        if let errorMessage {
            Label(errorMessage, systemImage: "exclamationmark.triangle")
                .foregroundStyle(LMTheme.thermal)
        }
        if isLoading && data == nil {
            ProgressView("Loading agent activity…")
                .frame(maxWidth: .infinity, minHeight: 220)
        } else if liveToolCalls.isEmpty {
            CapabilityNotice(title: "Agent traces are not connected",
                             message: "Agent and tool spans require instrumented client traces. No agent adapter is connected in this build, so no tool activity is inferred.",
                             icon: "wrench.and.screwdriver")
        } else {
            dashboard(liveSnapshot)
        }
    }

    private var liveToolCalls: [AgentToolCall] {
        guard let data else { return [] }
        return data.markers.compactMap { marker in
            guard marker.kind == "agent_tool",
                  let payload = decodeAgentPayload(AgentToolPayload.self, from: marker.label) else {
                return nil
            }
            return AgentToolCall(ts: marker.tsUtc, tool: payload.tool, session: payload.session,
                                 model: payload.model, latencyMs: payload.latencyMs,
                                 success: payload.success)
        }
    }

    private var liveSessions: [AgentSessionInfo] {
        guard let data else { return [] }
        return data.markers.compactMap { marker in
            guard marker.kind == "agent_session",
                  let payload = decodeAgentPayload(AgentSessionPayload.self, from: marker.label) else {
                return nil
            }
            return AgentSessionInfo(name: payload.name, model: payload.model, calls: payload.calls,
                                    durationSeconds: payload.durationS, state: payload.state)
        }
    }

    private var liveEvents: [AgentEventInfo] {
        guard let data else { return [] }
        return data.markers.compactMap { marker in
            guard marker.kind == "agent_event",
                  let payload = decodeAgentPayload(AgentEventPayload.self, from: marker.label) else {
                return nil
            }
            return AgentEventInfo(ts: marker.tsUtc, session: payload.session,
                                  label: payload.label, latencyMs: payload.latencyMs)
        }
    }

    private var liveSnapshot: AgentsToolsSnapshot {
        let calls = liveToolCalls
        let sessions = liveSessions.sorted { $0.calls > $1.calls }
        let events = liveEvents
        let days = rangeDays()
        let toolNames = ["File operations", "Terminal", "Retrieval"]
        let colors: [String: Color] = [
            "File operations": LMTheme.inference,
            "Terminal": LMTheme.memory,
            "Retrieval": LMTheme.thermal,
        ]
        let calendar = Calendar.current
        var map: [String: [Date: Double]] = [:]
        for call in calls {
            let day = calendar.startOfDay(for: Date(timeIntervalSince1970: call.ts))
            map[call.tool, default: [:]][day, default: 0] += 1
        }
        let series = toolNames.map { name in
            AgentToolSeries(id: name, name: name,
                            values: days.map { map[name]?[$0] ?? 0 },
                            color: colors[name] ?? LMTheme.secondary)
        }
        let breakdown = toolNames.map { name in
            AgentToolBreakdownItem(id: name, name: name,
                                   count: calls.filter { $0.tool == name }.count,
                                   color: colors[name] ?? LMTheme.secondary)
        }
        let active = sessions.filter { $0.state == "Running" }.count
        let successRate = calls.isEmpty
            ? 0
            : Double(calls.filter(\.success).count) / Double(calls.count) * 100
        let latencies = calls.map(\.latencyMs).sorted()
        let median = latencies.isEmpty ? 0 : latencies[latencies.count / 2]
        let selected = sessions.first
        let selectedEvents = events.filter { $0.session == selected?.name }
        return AgentsToolsSnapshot(activeAgents: active, toolCalls: calls.count,
                                   successRate: successRate, medianLatencyMs: median,
                                   days: days, series: series, breakdown: breakdown,
                                   sessions: sessions, selectedSession: selected,
                                   selectedEvents: selectedEvents)
    }

    private var demoSnapshot: AgentsToolsSnapshot {
        let days = rangeDays()
        let series = [
            AgentToolSeries(id: "File operations", name: "File operations",
                            values: [50, 72, 66, 78, 96, 90, 110], color: LMTheme.inference),
            AgentToolSeries(id: "Terminal", name: "Terminal",
                            values: [20, 31, 28, 36, 46, 42, 54], color: LMTheme.memory),
            AgentToolSeries(id: "Retrieval", name: "Retrieval",
                            values: [12, 18, 16, 20, 28, 25, 30], color: LMTheme.thermal),
        ]
        let breakdown = [
            AgentToolBreakdownItem(id: "File operations", name: "File operations", count: 189, color: LMTheme.inference),
            AgentToolBreakdownItem(id: "Terminal", name: "Terminal", count: 88, color: LMTheme.memory),
            AgentToolBreakdownItem(id: "Retrieval", name: "Retrieval", count: 49, color: LMTheme.thermal),
        ]
        let sessions = [
            AgentSessionInfo(name: "Code review", model: "Qwen3-0.6B", calls: 42, durationSeconds: 192, state: "Completed"),
            AgentSessionInfo(name: "Repo search", model: "Qwen2.5-0.5B", calls: 18, durationSeconds: 84, state: "Running"),
            AgentSessionInfo(name: "Test triage", model: "LFM2-350M", calls: 12, durationSeconds: 48, state: "Completed"),
        ]
        let events = [
            AgentEventInfo(ts: 0, session: "Code review", label: "Model request", latencyMs: 412),
            AgentEventInfo(ts: 1, session: "Code review", label: "Search files", latencyMs: 1180),
            AgentEventInfo(ts: 2, session: "Code review", label: "Read file", latencyMs: 306),
            AgentEventInfo(ts: 3, session: "Code review", label: "Model request", latencyMs: 638),
        ]
        return AgentsToolsSnapshot(activeAgents: 2, toolCalls: 326, successRate: 98.2,
                                   medianLatencyMs: 184, days: days, series: series,
                                   breakdown: breakdown, sessions: sessions,
                                   selectedSession: sessions.first, selectedEvents: events)
    }

    @ViewBuilder
    private func dashboard(_ snapshot: AgentsToolsSnapshot) -> some View {
        HStack(spacing: 12) {
            MetricCard(title: "Active agents", value: snapshot.activeAgents.formatted(),
                       detail: "Running sessions", icon: "person.2", accent: LMTheme.inference)
            MetricCard(title: "Tool calls", value: snapshot.toolCalls.formatted(),
                       detail: "Recorded spans", icon: "square.stack.3d.up", accent: LMTheme.memory)
            MetricCard(title: "Success rate",
                       value: snapshot.successRate.formatted(.number.precision(.fractionLength(1))) + "%",
                       detail: "Completed tool calls", icon: "checkmark.circle", accent: LMTheme.compute)
            MetricCard(title: "Median tool latency",
                       value: snapshot.medianLatencyMs.formatted(.number.precision(.fractionLength(0))),
                       unit: "ms", detail: "p50 across tool calls", icon: "timer", accent: LMTheme.thermal)
        }
        HStack(alignment: .top, spacing: 16) {
            SectionCard("Tool activity", trailing: "Calls / day") {
                AgentToolActivityChart(series: snapshot.series, days: snapshot.days)
            }
            SectionCard("Tool breakdown", trailing: "Share of calls") {
                AgentToolBreakdownChart(breakdown: snapshot.breakdown, total: snapshot.toolCalls)
            }
            .frame(width: 360)
        }
        HStack(alignment: .top, spacing: 16) {
            recentSessionsCard(snapshot)
            selectedSessionCard(snapshot).frame(width: 360)
        }
    }

    private func recentSessionsCard(_ snapshot: AgentsToolsSnapshot) -> some View {
        SectionCard("Recent agent sessions", trailing: "\(snapshot.sessions.count) sessions") {
            VStack(spacing: 0) {
                HStack {
                    Text("Session").frame(maxWidth: .infinity, alignment: .leading)
                    Text("Model").frame(width: 150, alignment: .leading)
                    Text("Calls").frame(width: 50, alignment: .trailing)
                    Text("Duration").frame(width: 70, alignment: .trailing)
                    Text("State").frame(width: 100, alignment: .leading)
                }
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle(LMTheme.secondary)
                .padding(.vertical, 6)
                Divider().overlay(LMTheme.border)
                ForEach(snapshot.sessions) { session in
                    HStack {
                        Text(session.name)
                            .font(.system(size: 12, weight: .semibold))
                            .frame(maxWidth: .infinity, alignment: .leading)
                        Text(session.model)
                            .font(.system(size: 11))
                            .foregroundStyle(LMTheme.secondary)
                            .frame(width: 150, alignment: .leading)
                            .lineLimit(1)
                        Text(session.calls.formatted())
                            .font(.system(size: 12))
                            .monospacedDigit()
                            .frame(width: 50, alignment: .trailing)
                        Text(formatAgentDuration(session.durationSeconds))
                            .font(.system(size: 12))
                            .monospacedDigit()
                            .frame(width: 70, alignment: .trailing)
                        HStack(spacing: 4) {
                            Image(systemName: session.state == "Running" ? "circle" : "checkmark.circle")
                            Text(session.state)
                        }
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(session.state == "Running" ? LMTheme.memory : LMTheme.inference)
                        .frame(width: 100, alignment: .leading)
                    }
                    .padding(.vertical, 8)
                    if session.id != snapshot.sessions.last?.id {
                        Divider().overlay(LMTheme.border.opacity(0.5))
                    }
                }
            }
        }
    }

    private func selectedSessionCard(_ snapshot: AgentsToolsSnapshot) -> some View {
        SectionCard("Selected session") {
            if let session = snapshot.selectedSession {
                VStack(alignment: .leading, spacing: 10) {
                    Text(session.name)
                        .font(.system(size: 14, weight: .semibold))
                    Text("\(session.model) · \(session.calls) tool calls · \(formatAgentDuration(session.durationSeconds))")
                        .font(.system(size: 11))
                        .foregroundStyle(LMTheme.secondary)
                    if snapshot.selectedEvents.isEmpty {
                        Text("No session events recorded.")
                            .font(.system(size: 11))
                            .foregroundStyle(LMTheme.secondary)
                    } else {
                        VStack(alignment: .leading, spacing: 10) {
                            ForEach(Array(snapshot.selectedEvents.enumerated()), id: \.element.id) { index, event in
                                HStack(spacing: 8) {
                                    Circle()
                                        .fill(eventColor(index))
                                        .frame(width: 8, height: 8)
                                    Text(event.label)
                                        .font(.system(size: 12))
                                    Spacer()
                                    Text(formatAgentLatency(event.latencyMs))
                                        .font(.system(size: 12))
                                        .monospacedDigit()
                                        .foregroundStyle(LMTheme.secondary)
                                }
                            }
                        }
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            } else {
                Text("No session selected.")
                    .font(.system(size: 11))
                    .foregroundStyle(LMTheme.secondary)
            }
        }
    }

    private func eventColor(_ index: Int) -> Color {
        let palette: [Color] = [LMTheme.compute, LMTheme.inference, LMTheme.thermal, LMTheme.compute]
        return palette[index % palette.count]
    }

    private func rangeDays() -> [Date] {
        let calendar = Calendar.current
        let end: Date
        let start: Date
        if let data {
            end = calendar.startOfDay(for: Date(timeIntervalSince1970: data.endUtc))
            start = calendar.startOfDay(for: Date(timeIntervalSince1970: data.startUtc))
        } else {
            end = calendar.startOfDay(for: Date())
            start = calendar.date(byAdding: .day, value: -6, to: end) ?? end
        }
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
        do {
            let result = try await Task.detached(priority: .userInitiated) {
                try store.timeline(start: start, end: end, maxPoints: 500)
            }.value
            data = result
        } catch {
            errorMessage = error.localizedDescription
        }
        isLoading = false
    }

    private func exportCSV() {
        let calls = liveToolCalls
        guard !calls.isEmpty else { return }
        var lines = ["timestamp_utc,session,model,tool,latency_ms,success"]
        for call in calls {
            let fields = [
                String(call.ts),
                call.session,
                call.model,
                call.tool,
                String(call.latencyMs),
                call.success ? "true" : "false",
            ]
            lines.append(fields.map(csvEscape).joined(separator: ","))
        }
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.commaSeparatedText]
        panel.nameFieldStringValue = "LocalMonitor-agents-\(range.rawValue).csv"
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

struct StorageView: View {
    let monitor: Monitor
    let workspace: WorkspaceMode
    @State private var showDeleteConfirm = false
    @State private var message: String?

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                PageHeader("Storage", subtitle: "Local history database and model storage") {
                    if workspace.isDemo {
                        IllustrativeChip()
                    }
                }
                historyCard
                modelStorageCard
                if let message {
                    Label(message, systemImage: "info.circle")
                        .font(.system(size: 12))
                        .foregroundStyle(LMTheme.secondary)
                }
            }
            .padding(24)
            .frame(maxWidth: 1320)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .confirmationDialog("Delete all local history?", isPresented: $showDeleteConfirm) {
            Button("Delete History", role: .destructive) {
                do {
                    try monitor.deleteHistory()
                    message = "Local history deleted."
                } catch {
                    message = "Could not delete history: \(error.localizedDescription)"
                }
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("This removes host samples, request metadata, process samples and markers from the local database.")
        }
    }

    private var historyCard: some View {
        SectionCard("Local history database", trailing: "Real local data") {
            VStack(alignment: .leading, spacing: 10) {
                if let stats = monitor.historyStats {
                    HStack(spacing: 12) {
                        MetricCard(title: "Database size", value: LMFormat.bytes(stats.totalBytes),
                                   detail: "SQLite + WAL", accent: LMTheme.memory)
                        MetricCard(title: "Host samples", value: stats.hostSamples.formatted(),
                                   detail: "Raw + rollups", accent: LMTheme.inference)
                        MetricCard(title: "Requests", value: stats.requests.formatted(),
                                   detail: "Metadata only", accent: LMTheme.compute)
                        MetricCard(title: "Process samples", value: stats.processSamples.formatted(),
                                   detail: "Names optional", accent: LMTheme.thermal)
                    }
                    Text("Path: \(HistoryStore.defaultURL().path)")
                        .font(.system(size: 11))
                        .foregroundStyle(LMTheme.secondary)
                        .textSelection(.enabled)
                    if !stats.lastError.isEmpty {
                        Text("Last error: \(stats.lastError)")
                            .font(.system(size: 11))
                            .foregroundStyle(LMTheme.thermal)
                    }
                } else {
                    Text("History statistics are not available yet.")
                        .font(.system(size: 12))
                        .foregroundStyle(LMTheme.secondary)
                }
                HStack {
                    Text("Retention: raw \(Int(monitor.historySettings.rawRetentionHours)) h · 1m \(Int(monitor.historySettings.rollup1mRetentionDays)) d · 5m \(Int(monitor.historySettings.rollup5mRetentionDays)) d · requests \(Int(monitor.historySettings.requestRetentionDays)) d")
                        .font(.system(size: 11))
                        .foregroundStyle(LMTheme.secondary)
                    Spacer()
                    HeaderButton(title: "Delete history") {
                        showDeleteConfirm = true
                    }
                }
            }
        }
    }

    private var modelStorageCard: some View {
        SectionCard("Model storage", trailing: workspace.isDemo ? "Illustrative" : "Discovery disabled") {
            if workspace.isDemo {
                VStack(alignment: .leading, spacing: 8) {
                    storageRow("Qwen3-0.6B · Q8", "0.82 GiB", "Loaded")
                    storageRow("LFM2-350M · Q4", "0.33 GiB", "Loaded")
                    storageRow("SmolLM2-1.7B · Q4", "0.94 GiB", "Loaded")
                    Text("Illustrative fixture. No filesystem model scan is performed.")
                        .font(.system(size: 11))
                        .foregroundStyle(LMTheme.secondary)
                }
            } else {
                Text("Model and cache storage discovery is not enabled in this build. No filesystem model scan is performed.")
                    .font(.system(size: 12))
                    .foregroundStyle(LMTheme.secondary)
            }
        }
    }

    private func storageRow(_ name: String, _ size: String, _ state: String) -> some View {
        HStack {
            Text(name).font(.system(size: 12, weight: .semibold))
            Spacer()
            Text(size).font(.system(size: 12)).monospacedDigit().foregroundStyle(LMTheme.secondary)
            Text(state)
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(LMTheme.inference)
                .frame(width: 64, alignment: .trailing)
        }
    }
}

struct ReportsView: View {
    let workspace: WorkspaceMode
    let onOpenAnalytics: () -> Void

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                PageHeader("Reports", subtitle: "Local report export and scheduled summaries") {
                    if workspace.isDemo {
                        IllustrativeChip()
                    }
                }
                if workspace.isDemo {
                    SectionCard("Weekly summary", trailing: "Dec 13–19, 2026 · illustrative") {
                        VStack(alignment: .leading, spacing: 10) {
                            HStack(spacing: 12) {
                                MetricCard(title: "Requests", value: "864", detail: "99.1% completed",
                                           accent: LMTheme.compute)
                                MetricCard(title: "Tokens", value: "6.0M", detail: "4.8M input · 1.2M output",
                                           accent: LMTheme.inference)
                                MetricCard(title: "Inference time", value: "11.8", unit: "h",
                                           detail: "Across all modalities", accent: LMTheme.thermal)
                                MetricCard(title: "Tool calls", value: "333", detail: "Connected clients",
                                           accent: LMTheme.memory)
                            }
                            Text("Illustrative fixture. Scheduled local reports are not enabled in this build.")
                                .font(.system(size: 11))
                                .foregroundStyle(LMTheme.secondary)
                        }
                    }
                } else {
                    CapabilityNotice(title: "Scheduled reports are not enabled",
                                     message: "Scheduled local reports are not available in this build. Use Analytics export for the current range.",
                                     icon: "doc.text")
                }
                HeaderButton(title: "Open Analytics", icon: "chart.bar.xaxis", action: onOpenAnalytics)
            }
            .padding(24)
            .frame(maxWidth: 1320)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }
}
