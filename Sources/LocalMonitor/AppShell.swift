import SwiftUI

enum AppPage: String, CaseIterable, Identifiable {
    case overview
    case liveActivity
    case models
    case runtimes
    case analytics
    case performance
    case agents
    case benchmarks
    case hardware
    case modelFit
    case storage
    case reports
    case settings

    var id: Self { self }

    var title: String {
        switch self {
        case .overview: "Overview"
        case .liveActivity: "Live Activity"
        case .models: "Models"
        case .runtimes: "Runtimes"
        case .analytics: "Analytics"
        case .performance: "Performance"
        case .agents: "Agents & Tools"
        case .benchmarks: "Benchmarks"
        case .hardware: "Hardware"
        case .modelFit: "Model Fit"
        case .storage: "Storage"
        case .reports: "Reports"
        case .settings: "Settings"
        }
    }

    var icon: String {
        switch self {
        case .overview: "square.grid.2x2"
        case .liveActivity: "waveform.path.ecg"
        case .models: "cube"
        case .runtimes: "server.rack"
        case .analytics: "chart.bar.xaxis"
        case .performance: "gauge.with.dots.needle.67percent"
        case .agents: "wrench.and.screwdriver"
        case .benchmarks: "chart.bar.doc.horizontal"
        case .hardware: "cpu"
        case .modelFit: "arrow.left.and.right.square"
        case .storage: "internaldrive"
        case .reports: "doc.text"
        case .settings: "gearshape"
        }
    }

    static let monitorPages: [AppPage] = [.overview, .liveActivity, .models, .runtimes]
    static let insightPages: [AppPage] = [.analytics, .agents, .performance, .benchmarks]
    static let systemPages: [AppPage] = [.hardware, .modelFit, .storage, .reports]
}

struct AppShell: View {
    let monitor: Monitor
    let settings: RuntimeSettings
    let menuBarSettings: MenuBarSettings
    let workspace: WorkspaceMode
    @State private var selection: AppPage? = .overview

    var body: some View {
        NavigationSplitView {
            sidebar
                .navigationSplitViewColumnWidth(min: 210, ideal: 220, max: 240)
        } detail: {
            detailView
                .background(LMTheme.canvas.ignoresSafeArea())
        }
        .navigationSplitViewStyle(.balanced)
        .frame(minWidth: 1120, minHeight: 720)
    }

    private var sidebar: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 10) {
                ZStack {
                    RoundedRectangle(cornerRadius: 9)
                        .fill(LMTheme.inference.opacity(0.16))
                    Image(systemName: "waveform.path.ecg")
                        .font(.system(size: 15, weight: .bold))
                        .foregroundStyle(LMTheme.inference)
                }
                .frame(width: 34, height: 34)
                VStack(alignment: .leading, spacing: 1) {
                    Text("localMonitor")
                        .font(.system(size: 18, weight: .bold))
                        .foregroundStyle(LMTheme.text)
                    Text("AI OBSERVABILITY")
                        .font(.system(size: 8, weight: .semibold))
                        .tracking(1.2)
                        .foregroundStyle(LMTheme.inference)
                }
                Spacer()
            }
            .padding(.horizontal, 16)
            .padding(.top, 38)
            .padding(.bottom, 14)

            ScrollView {
                VStack(alignment: .leading, spacing: 2) {
                    sidebarSection("MONITOR", pages: AppPage.monitorPages)
                    sidebarSection("INSIGHTS", pages: AppPage.insightPages)
                    sidebarSection("SYSTEM", pages: AppPage.systemPages)
                }
                .padding(.horizontal, 10)
            }

            Spacer(minLength: 0)

            VStack(alignment: .leading, spacing: 8) {
                sidebarRow(.settings)
                Divider().overlay(LMTheme.border.opacity(0.7))
                VStack(alignment: .leading, spacing: 2) {
                    Text(workspace.isDemo ? DemoData.deviceChip : monitor.deviceInfo.chip)
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(LMTheme.text)
                        .lineLimit(1)
                    Text(workspace.isDemo
                         ? DemoData.deviceSubtitle
                         : "\(monitor.deviceInfo.cores) cores · \(LMFormat.gib(monitor.deviceInfo.memoryBytes))")
                        .font(.system(size: 11))
                        .foregroundStyle(LMTheme.secondary)
                        .lineLimit(1)
                    Text(workspace.isDemo ? "DEMO WORKSPACE" : "LIVE MONITORING")
                        .font(.system(size: 9, weight: .semibold))
                        .tracking(0.6)
                        .foregroundStyle(LMTheme.secondary)
                        .padding(.top, 3)
                }
                .padding(.horizontal, 8)
                .padding(.bottom, 4)
            }
            .padding(.horizontal, 10)
            .padding(.bottom, 12)
        }
        .background(LMTheme.sidebar)
    }

    private func sidebarSection(_ title: String, pages: [AppPage]) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title)
                .font(.system(size: 9, weight: .semibold))
                .tracking(0.7)
                .foregroundStyle(LMTheme.secondary)
                .padding(.horizontal, 10)
                .padding(.top, 14)
                .padding(.bottom, 4)
            ForEach(pages) { page in
                sidebarRow(page)
            }
        }
    }

    private func sidebarRow(_ page: AppPage) -> some View {
        let selected = (selection ?? .overview) == page
        return Button {
            selection = page
        } label: {
            HStack(spacing: 9) {
                Image(systemName: page.icon)
                    .font(.system(size: 12, weight: .medium))
                    .frame(width: 18)
                Text(page.title)
                    .font(.system(size: 13, weight: selected ? .semibold : .medium))
                Spacer()
            }
            .foregroundStyle(selected ? LMTheme.inference : LMTheme.text.opacity(0.78))
            .padding(.horizontal, 10)
            .padding(.vertical, 7)
            .background(selected ? LMTheme.inference.opacity(0.14) : Color.clear,
                        in: RoundedRectangle(cornerRadius: 8))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    @ViewBuilder
    private var detailView: some View {
        switch selection ?? .overview {
        case .overview:
            OverviewView(monitor: monitor, workspace: workspace,
                         onOpenSettings: { selection = .settings },
                         onOpenModels: { selection = .models },
                         onOpenRuntimes: { selection = .runtimes })
        case .liveActivity:
            LiveActivityView(monitor: monitor, workspace: workspace,
                             menuBarSettings: menuBarSettings)
        case .models:
            ModelsView(monitor: monitor, settings: settings)
        case .runtimes:
            RuntimesView(monitor: monitor, settings: settings,
                         onOpenSettings: { selection = .settings })
        case .analytics:
            AnalyticsView(monitor: monitor, workspace: workspace)
        case .performance:
            PerformanceView(monitor: monitor, workspace: workspace)
        case .hardware:
            HardwareView(monitor: monitor)
        case .settings:
            SettingsPageView(settings: settings,
                             historySettings: monitor.historySettings,
                             monitor: monitor,
                             workspace: workspace)
        case .agents:
            AgentsToolsView(monitor: monitor, workspace: workspace)
        case .benchmarks:
            BenchmarksView(monitor: monitor, settings: settings, workspace: workspace)
        case .modelFit:
            ModelFitView(monitor: monitor, settings: settings, workspace: workspace)
        case .storage:
            StorageView(monitor: monitor, workspace: workspace)
        case .reports:
            ReportsView(workspace: workspace, onOpenAnalytics: { selection = .analytics })
        }
    }
}

struct UnavailablePageView: View {
    let title: String
    let message: String

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            PageHeader(title, subtitle: "Planned capability")
            CapabilityNotice(title: "\(title) is not available in this build",
                             message: message,
                             icon: "clock.badge.exclamationmark")
        }
        .padding(24)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }
}

struct SettingsPageView: View {
    let settings: RuntimeSettings
    @Bindable var historySettings: HistorySettings
    let monitor: Monitor
    let workspace: WorkspaceMode

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                PageHeader("Settings", subtitle: "Runtime connection, local history and monitoring preferences")
                SectionCard("Workspace", trailing: workspace.isDemo ? "Demo workspace" : "Live monitoring") {
                    VStack(alignment: .leading, spacing: 10) {
                        Toggle(isOn: Binding(
                            get: { workspace.isDemo },
                            set: { workspace.isDemo = $0 }
                        )) {
                            VStack(alignment: .leading, spacing: 2) {
                                Text("Demo workspace (illustrative data)")
                                    .font(.system(size: 13, weight: .semibold))
                                Text("Turn on to view the design fixtures with an explicit Illustrative data banner. Off shows this Mac's real telemetry.")
                                    .font(.system(size: 11))
                                    .foregroundStyle(LMTheme.secondary)
                            }
                        }
                        .toggleStyle(.switch)
                        Text(workspace.isDemo
                             ? "Demo workspace is active. No fixture value is presented as a real measurement."
                             : "Live monitoring is active. Unavailable metrics are shown as unavailable, not invented.")
                            .font(.system(size: 11))
                            .foregroundStyle(LMTheme.secondary)
                    }
                }
                RuntimeSettingsView(settings: settings,
                                    historySettings: historySettings,
                                    monitor: monitor)
                    .frame(maxWidth: 760, alignment: .leading)
            }
            .padding(24)
            .frame(maxWidth: 1320, alignment: .leading)
        }
    }
}
