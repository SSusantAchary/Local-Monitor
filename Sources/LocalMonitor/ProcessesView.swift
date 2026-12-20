import SwiftUI

enum ProcessViewMode: String, CaseIterable, Identifiable {
    case all = "All processes"
    case grouped = "Grouped"

    var id: Self { self }
}

struct ProcessesView: View {
    let monitor: Monitor
    var showHeader = true
    @State private var search = ""
    @State private var mode: ProcessViewMode = .all
    @State private var selection: ProcessIdentity?
    @State private var sortOrder = [KeyPathComparator(\ProcessRow.cpuPercent, order: .reverse)]
    @State private var expandedGroups: Set<ProcessGroup> = [.localAI, .editor]

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            if showHeader {
                header
            }
            HSplitView {
                Group {
                    switch mode {
                    case .all:
                        allTable
                    case .grouped:
                        groupedList
                    }
                }
                .frame(minWidth: 520)
                if selectedRow != nil {
                    inspector
                        .frame(minWidth: 220, idealWidth: 250, maxWidth: 300)
                }
            }
        }
        .padding(20)
        .frame(minWidth: 760, minHeight: 480)
    }

    private var header: some View {
        HStack(alignment: .firstTextBaseline, spacing: 12) {
            Label("Processes", systemImage: "list.bullet.rectangle")
                .font(.largeTitle.bold())
            Spacer()
            if let updated = monitor.processUpdatedAt {
                Text("Updated \(updated.formatted(date: .omitted, time: .standard))")
                    .font(.callout.monospacedDigit())
                    .foregroundStyle(.secondary)
            }
            TextField("Search name, path, group, PID", text: $search)
                .textFieldStyle(.roundedBorder)
                .frame(width: 220)
            Picker("View", selection: $mode) {
                ForEach(ProcessViewMode.allCases) { mode in
                    Text(mode.rawValue).tag(mode)
                }
            }
            .pickerStyle(.segmented)
            .frame(width: 220)
        }
    }

    private var allTable: some View {
        Group {
            if filteredRows.isEmpty {
                ContentUnavailableView("No process samples", systemImage: "list.bullet.rectangle",
                                       description: Text("Waiting for the next process sample."))
            } else {
                Table(filteredRows, selection: $selection, sortOrder: $sortOrder) {
                    TableColumn("Process", value: \.name) { row in
                        VStack(alignment: .leading, spacing: 2) {
                            Text(row.name).lineLimit(1)
                            Text(row.group.rawValue)
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    }
                    TableColumn("PID", value: \.pid) { row in
                        Text(String(row.pid)).monospacedDigit()
                    }
                    TableColumn("Group", value: \.group.rawValue) { row in
                        Text(row.group.rawValue)
                    }
                    TableColumn("CPU %", value: \.cpuSortValue) { row in
                        Text(formatPercent(row.cpuPercent)).monospacedDigit()
                    }
                    TableColumn("Footprint", value: \.footprintSortValue) { row in
                        Text(formatBytes(row.footprintBytes)).monospacedDigit()
                    }
                    TableColumn("Disk read", value: \.diskReadSortValue) { row in
                        Text(formatRate(row.diskReadRate)).monospacedDigit()
                    }
                    TableColumn("Disk write", value: \.diskWriteSortValue) { row in
                        Text(formatRate(row.diskWriteRate)).monospacedDigit()
                    }
                }
            }
        }
    }

    private var groupedList: some View {
        Group {
            if filteredRows.isEmpty {
                ContentUnavailableView("No process samples", systemImage: "list.bullet.rectangle",
                                       description: Text("Waiting for the next process sample."))
            } else {
                List(selection: $selection) {
                    ForEach(ProcessGroup.allCases) { group in
                        let rows = filteredRows.filter { $0.group == group }
                        if !rows.isEmpty {
                            DisclosureGroup(isExpanded: binding(for: group)) {
                                ForEach(rows) { row in
                                    ProcessRowSummary(row: row).tag(row.id)
                                }
                            } label: {
                                ProcessGroupHeader(group: group, rows: rows)
                            }
                        }
                    }
                }
            }
        }
    }

    private var inspector: some View {
        GroupBox("Process inspector") {
            if let row = selectedRow {
                ProcessInspector(row: row)
            } else {
                Text("Select a process to inspect attribution, footprint, RSS, and disk I/O.")
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            }
        }
    }

    private var filteredRows: [ProcessRow] {
        let query = search.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let rows = monitor.processRows.filter { row in
            query.isEmpty
                || row.name.lowercased().contains(query)
                || row.path.lowercased().contains(query)
                || row.group.rawValue.lowercased().contains(query)
                || row.attribution.lowercased().contains(query)
                || String(row.pid).contains(query)
        }
        return rows.sorted(using: sortOrder)
    }

    private var selectedRow: ProcessRow? {
        guard let selection else { return nil }
        return monitor.processRows.first { $0.id == selection }
    }

    private func binding(for group: ProcessGroup) -> Binding<Bool> {
        Binding(
            get: { expandedGroups.contains(group) },
            set: { expanded in
                if expanded {
                    expandedGroups.insert(group)
                } else {
                    expandedGroups.remove(group)
                }
            }
        )
    }

    private func formatPercent(_ value: Double?) -> String {
        guard let value, value.isFinite, value >= 0 else { return "—" }
        return value.formatted(.number.precision(.fractionLength(1))) + "%"
    }

    private func formatBytes(_ value: UInt64?) -> String {
        guard let value else { return "—" }
        return ByteCountFormatter.string(fromByteCount: Int64(clamping: value), countStyle: .memory)
    }

    private func formatRate(_ value: Double?) -> String {
        guard let value, value.isFinite, value >= 0 else { return "—" }
        let bytes = ByteCountFormatter.string(fromByteCount: Int64(max(0, value)),
                                              countStyle: .file)
        return bytes + "/s"
    }
}

private struct ProcessGroupHeader: View {
    let group: ProcessGroup
    let rows: [ProcessRow]

    var body: some View {
        HStack(spacing: 12) {
            Text(group.rawValue).font(.headline)
            Text("\(rows.count)").font(.caption.monospacedDigit()).foregroundStyle(.secondary)
            Spacer()
            Text("CPU \(percent(rows.compactMap(\.cpuPercent).reduce(0, +)))")
            Text("Footprint \(bytes(rows.compactMap(\.footprintBytes).reduce(0, +)))")
            Text("Read \(rate(rows.compactMap(\.diskReadRate).reduce(0, +)))")
            Text("Write \(rate(rows.compactMap(\.diskWriteRate).reduce(0, +)))")
        }
        .font(.caption.monospacedDigit())
    }

    private func percent(_ value: Double) -> String {
        value.formatted(.number.precision(.fractionLength(1))) + "%"
    }

    private func bytes(_ value: UInt64) -> String {
        ByteCountFormatter.string(fromByteCount: Int64(clamping: value), countStyle: .memory)
    }

    private func rate(_ value: Double) -> String {
        ByteCountFormatter.string(fromByteCount: Int64(max(0, value)), countStyle: .file) + "/s"
    }
}

private struct ProcessRowSummary: View {
    let row: ProcessRow

    var body: some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                Text(row.name).lineLimit(1)
                Text("PID \(row.pid) · \(row.attribution)")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Spacer()
            Text(percent(row.cpuPercent)).frame(width: 64, alignment: .trailing)
            Text(bytes(row.footprintBytes)).frame(width: 90, alignment: .trailing)
            Text(rate(row.diskReadRate)).frame(width: 90, alignment: .trailing)
            Text(rate(row.diskWriteRate)).frame(width: 90, alignment: .trailing)
        }
        .font(.callout.monospacedDigit())
    }

    private func percent(_ value: Double?) -> String {
        guard let value, value.isFinite, value >= 0 else { return "—" }
        return value.formatted(.number.precision(.fractionLength(1))) + "%"
    }

    private func bytes(_ value: UInt64?) -> String {
        guard let value else { return "—" }
        return ByteCountFormatter.string(fromByteCount: Int64(clamping: value), countStyle: .memory)
    }

    private func rate(_ value: Double?) -> String {
        guard let value, value.isFinite, value >= 0 else { return "—" }
        return ByteCountFormatter.string(fromByteCount: Int64(max(0, value)),
                                         countStyle: .file) + "/s"
    }
}

private struct ProcessInspector: View {
    let row: ProcessRow

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 8) {
                Text(row.name).font(.title3.bold()).textSelection(.enabled)
                LabeledContent("PID", value: String(row.pid))
                LabeledContent("Parent PID", value: String(row.ppid))
                LabeledContent("Group", value: row.group.rawValue)
                LabeledContent("Attribution", value: row.attribution)
                LabeledContent("CPU", value: cpuText)
                LabeledContent("Footprint", value: memoryText(row.footprintBytes))
                LabeledContent("RSS", value: memoryText(row.residentBytes))
                LabeledContent("Disk read", value: diskText(row.diskReadRate))
                LabeledContent("Disk write", value: diskText(row.diskWriteRate))
                LabeledContent("Started", value: startedText)
                Divider()
                Text("Path").font(.caption.bold()).foregroundStyle(.secondary)
                Text(row.path.isEmpty ? "Unavailable" : row.path)
                    .font(.caption.monospaced())
                    .textSelection(.enabled)
                Text("Disk I/O is available where macOS reports per-process rusage. Unavailable values are shown as Unavailable; measured zero is shown as 0 B/s.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .monospacedDigit()
        }
    }

    private var cpuText: String {
        guard row.cpuAvailable else { return "Unavailable" }
        guard let value = row.cpuPercent, value.isFinite, value >= 0 else { return "Collecting" }
        return value.formatted(.number.precision(.fractionLength(1))) + "%"
    }

    private func memoryText(_ value: UInt64?) -> String {
        guard row.memoryAvailable else { return "Unavailable" }
        guard let value else { return "Collecting" }
        return ByteCountFormatter.string(fromByteCount: Int64(clamping: value), countStyle: .memory)
    }

    private func diskText(_ value: Double?) -> String {
        guard row.diskIOAvailable else { return "Unavailable" }
        guard let value, value.isFinite, value >= 0 else { return "Collecting" }
        return ByteCountFormatter.string(fromByteCount: Int64(max(0, value)),
                                         countStyle: .file) + "/s"
    }

    private var startedText: String {
        let date = Date(timeIntervalSince1970: Double(row.identity.startTimeUS) / 1_000_000)
        return date.formatted(date: .abbreviated, time: .standard)
    }
}
