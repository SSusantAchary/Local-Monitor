import AppKit
import SwiftUI

enum MenuBarMetric: String, CaseIterable, Identifiable {
    case decodeTPS
    case activeCount
    case memoryPressure
    case cpu

    var id: Self { self }

    var label: String {
        switch self {
        case .decodeTPS: "Decode TPS"
        case .activeCount: "Active count"
        case .memoryPressure: "Memory pressure"
        case .cpu: "CPU"
        }
    }

    @MainActor
    func value(monitor: Monitor, workspace: WorkspaceMode? = nil) -> String {
        if workspace?.isDemo == true {
            switch self {
            case .decodeTPS: return "61.1 t/s"
            case .activeCount: return "3 active"
            case .memoryPressure: return "Moderate"
            case .cpu: return "24%"
            }
        }
        switch self {
        case .decodeTPS:
            if let rate = monitor.activeRequest?.decodeTokensPerSecond {
                return "\(rate.formatted(.number.precision(.fractionLength(0...1)))) t/s"
            }
            if let rate = monitor.connectedRuntime?.completed.decodeTokensPerSecond {
                return "\(rate.formatted(.number.precision(.fractionLength(0...1)))) t/s"
            }
            return monitor.runtimeIsConnected ? "Idle" : "—"
        case .activeCount:
            let active = (monitor.activeRequest == nil ? 0 : 1)
                + (monitor.connectedRuntime?.scheduler?.queueDepth ?? 0)
            return active == 0 ? "Idle" : "\(active) active"
        case .memoryPressure:
            switch monitor.memoryPressureState {
            case .normal: return "Normal"
            case .warning: return "Warning"
            case .critical: return "Critical"
            case .unknown: return "—"
            }
        case .cpu:
            return LMFormat.percent(monitor.cpuHistory.last?.percent)
        }
    }
}

@MainActor @Observable
final class MenuBarSettings {
    private static let key = "LocalMonitor.MenuBar.Metric"
    var metric: MenuBarMetric {
        didSet { UserDefaults.standard.set(metric.rawValue, forKey: Self.key) }
    }

    init() {
        let stored = UserDefaults.standard.string(forKey: Self.key)
        metric = stored.flatMap(MenuBarMetric.init(rawValue:)) ?? .decodeTPS
    }
}

struct MenuBarPopover: View {
    let monitor: Monitor
    @Bindable var settings: MenuBarSettings
    let workspace: WorkspaceMode
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Label("localMonitor", systemImage: "waveform.path.ecg")
                    .font(.headline)
                Spacer()
                if workspace.isDemo {
                    IllustrativeChip()
                } else {
                    StatusChip(label: monitor.isPaused ? "Paused" : "Monitoring",
                               color: monitor.isPaused ? LMTheme.thermal : LMTheme.inference,
                               icon: "circle.fill")
                }
            }
            Divider()
            if workspace.isDemo {
                demoContent
            } else if let active = monitor.activeRequest {
                VStack(alignment: .leading, spacing: 3) {
                    Text(monitor.runtimeModelID ?? "Model").font(.callout.weight(.semibold)).lineLimit(1)
                    Text("\(phaseLabel(active.phase)) · \(LMFormat.count(active.generatedTokens)) / \(LMFormat.count(active.maxTokens)) tokens")
                        .font(.caption)
                        .foregroundStyle(LMTheme.secondary)
                    Text(LMFormat.tokenRate(active.decodeTokensPerSecond))
                        .font(.callout.weight(.semibold))
                        .foregroundStyle(LMTheme.inference)
                        .monospacedDigit()
                }
            } else if monitor.runtimeIsConnected {
                Text("Idle · no active workload")
                    .font(.callout.weight(.semibold))
                Text(monitor.runtimeModelID ?? "No model loaded")
                    .font(.caption)
                    .foregroundStyle(LMTheme.secondary)
            } else {
                Text("Runtime unavailable")
                    .font(.callout.weight(.semibold))
                Text("Host monitoring continues independently.")
                    .font(.caption)
                    .foregroundStyle(LMTheme.secondary)
            }
            if workspace.isDemo {
                EmptyView()
            } else {
                Sparkline(values: monitor.cpuHistory.map(\.percent), color: LMTheme.inference, height: 28)
                ProgressRow(label: "Memory pressure", value: pressureLabel,
                            fraction: pressureFraction, color: pressureColor)
                ProgressRow(label: "CPU", value: LMFormat.percent(monitor.cpuHistory.last?.percent),
                            fraction: monitor.cpuHistory.last?.percent.map { $0 / 100 }, color: LMTheme.inference)
                HStack {
                    Text("Runtime").foregroundStyle(LMTheme.secondary)
                    Spacer()
                    Text(monitor.runtimeIsConnected ? "mlx-one connected" : "mlx-one offline")
                        .foregroundStyle(monitor.runtimeIsConnected ? LMTheme.inference : LMTheme.secondary)
                }
                .font(.caption)
            }
            Picker("Menu bar value", selection: $settings.metric) {
                ForEach(MenuBarMetric.allCases) { metric in
                    Text(metric.label).tag(metric)
                }
            }
            Divider()
            HStack {
                Button("Open Dashboard") {
                    openWindow(id: "dashboard")
                    NSApp.activate(ignoringOtherApps: true)
                }
                Spacer()
                Button(monitor.isPaused ? "Resume Monitoring" : "Pause Monitoring") {
                    monitor.togglePause()
                }
            }
            Text("Local data only · no prompt or response content captured")
                .font(.caption2)
                .foregroundStyle(LMTheme.secondary)
        }
        .padding(14)
        .frame(width: 310)
    }

    @ViewBuilder
    private var demoContent: some View {
        VStack(alignment: .leading, spacing: 3) {
            Text("Qwen3-0.6B · Q8").font(.callout.weight(.semibold)).lineLimit(1)
            Text("Decoding · 384 / 512 tokens")
                .font(.caption)
                .foregroundStyle(LMTheme.secondary)
            Text("61.1 tok/s")
                .font(.callout.weight(.semibold))
                .foregroundStyle(LMTheme.inference)
                .monospacedDigit()
        }
        Sparkline(values: DemoData.decodeSpark, color: LMTheme.inference, height: 28)
        ProgressRow(label: "Memory pressure", value: "Moderate", fraction: 0.78, color: LMTheme.thermal)
        ProgressRow(label: "CPU", value: "24%", fraction: 0.24, color: LMTheme.inference)
        HStack {
            Text("Runtime").foregroundStyle(LMTheme.secondary)
            Spacer()
            Text("mlx-one · demo")
                .foregroundStyle(LMTheme.inference)
        }
        .font(.caption)
    }

    private var pressureLabel: String {
        switch monitor.memoryPressureState {
        case .normal: "Normal"
        case .warning: "Warning"
        case .critical: "Critical"
        case .unknown: "Unknown"
        }
    }

    private var pressureColor: Color {
        switch monitor.memoryPressureState {
        case .normal: LMTheme.inference
        case .warning: LMTheme.thermal
        case .critical: LMTheme.critical
        case .unknown: LMTheme.secondary
        }
    }

    private var pressureFraction: Double? {
        switch monitor.memoryPressureState {
        case .normal: 0.25
        case .warning: 0.65
        case .critical: 1.0
        case .unknown: nil
        }
    }

    private func phaseLabel(_ phase: String?) -> String {
        switch phase?.lowercased() {
        case "prefill": "Prefill"
        case "generating": "Decoding"
        case "reasoning": "Reasoning"
        case "queued": "Queued"
        default: "Running"
        }
    }
}
