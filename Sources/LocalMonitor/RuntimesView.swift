import SwiftUI

struct RuntimesView: View {
    let monitor: Monitor
    let settings: RuntimeSettings
    let onOpenSettings: () -> Void
    @State private var testMessage: String?
    @State private var isTesting = false

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                PageHeader("Runtimes", subtitle: "Connected local inference runtimes") {
                    Button("Configure", action: onOpenSettings)
                }
                mlxOneCard
                SectionCard("Other runtimes", trailing: "Adapters not implemented") {
                    VStack(alignment: .leading, spacing: 10) {
                        runtimePlaceholder("llama.cpp", detail: "Version-aware server adapter not implemented in this build.")
                        runtimePlaceholder("Ollama", detail: "Official loaded-model and timing adapter not implemented in this build.")
                        runtimePlaceholder("MLX-LM", detail: "Python wrapper hooks not implemented in this build.")
                        runtimePlaceholder("LM Studio", detail: "Documented REST adapter not implemented in this build.")
                    }
                }
                Text("Localhost only by default. Secrets are stored in Keychain. No broad network scanning is performed.")
                    .font(.caption)
                    .foregroundStyle(LMTheme.secondary)
            }
            .padding(24)
            .frame(maxWidth: 1280)
            .frame(maxWidth: .infinity)
        }
    }

    private var mlxOneCard: some View {
        SectionCard("mlx-one", trailing: "First-class runtime") {
            VStack(alignment: .leading, spacing: 12) {
                HStack(alignment: .firstTextBaseline) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("MLX-One").font(.title3.bold())
                        Text("http://127.0.0.1:\(settings.port)")
                            .font(.callout.monospaced())
                            .foregroundStyle(LMTheme.secondary)
                    }
                    Spacer()
                    StatusChip(label: stateLabel, color: stateColor, icon: stateIcon)
                }
                Grid(alignment: .leading, horizontalSpacing: 24, verticalSpacing: 8) {
                    GridRow {
                        Text("Version").foregroundStyle(LMTheme.secondary)
                        Text("Loaded model").foregroundStyle(LMTheme.secondary)
                        Text("Active / queued").foregroundStyle(LMTheme.secondary)
                        Text("Last seen").foregroundStyle(LMTheme.secondary)
                    }
                    .font(.caption)
                    GridRow {
                        Text("Not reported by runtime")
                        Text(monitor.runtimeModelID ?? "—")
                        Text("\(monitor.connectedRuntime?.scheduler?.activeSlots.map(String.init) ?? "—") / \(monitor.connectedRuntime?.scheduler?.queueDepth.map(String.init) ?? "—")")
                        Text(monitor.runtimeUpdatedAt?.formatted(date: .omitted, time: .standard) ?? "—")
                    }
                    .font(.callout)
                    .monospacedDigit()
                }
                HStack(spacing: 12) {
                    Label("Text / LLM", systemImage: "text.alignleft")
                        .foregroundStyle(monitor.runtimeIsConnected ? LMTheme.inference : LMTheme.secondary)
                    Label("Vision / audio", systemImage: "eye")
                        .foregroundStyle(LMTheme.secondary)
                    Label("Tools", systemImage: "wrench.and.screwdriver")
                        .foregroundStyle(LMTheme.secondary)
                    Spacer()
                    if let latency = monitor.runtimeLatencyMs {
                        Text("Poll \(latency.formatted(.number.precision(.fractionLength(0...1)))) ms")
                            .font(.caption)
                            .foregroundStyle(LMTheme.secondary)
                    }
                }
                .font(.caption)
                HStack {
                    Button("Test Connection") {
                        testConnection()
                    }
                    .disabled(isTesting)
                    if isTesting {
                        ProgressView().controlSize(.small)
                    }
                    Button("Open Settings", action: onOpenSettings)
                    Spacer()
                    if let testMessage {
                        Text(testMessage).font(.caption).foregroundStyle(LMTheme.secondary)
                    }
                }
                Text("Connection tests read runtime telemetry only; they do not load or run a model.")
                    .font(.caption)
                    .foregroundStyle(LMTheme.secondary)
            }
        }
    }

    private func runtimePlaceholder(_ name: String, detail: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                Text(name).font(.callout.weight(.semibold))
                Text(detail).font(.caption).foregroundStyle(LMTheme.secondary)
            }
            Spacer()
            StatusChip(label: "Not connected", color: LMTheme.secondary)
        }
        .padding(.vertical, 4)
    }

    private var stateLabel: String {
        switch monitor.runtimeState {
        case .connecting: "Connecting"
        case .offline: "Offline"
        case .timedOut: "Timed out"
        case .unauthorized: "Authentication required"
        case .incompatible: "Incompatible telemetry"
        case .connected: "Connected"
        }
    }

    private var stateColor: Color {
        switch monitor.runtimeState {
        case .connected: LMTheme.inference
        case .connecting: LMTheme.secondary
        case .offline, .timedOut, .unauthorized, .incompatible: LMTheme.thermal
        }
    }

    private var stateIcon: String {
        switch monitor.runtimeState {
        case .connected: "checkmark.circle.fill"
        case .connecting: "arrow.triangle.2.circlepath"
        case .offline, .timedOut, .unauthorized, .incompatible: "exclamationmark.triangle"
        }
    }

    private func testConnection() {
        isTesting = true
        testMessage = nil
        let runtime = settings.makeRuntime()
        Task {
            defer { runtime.close() }
            let state = await runtime.sample()
            isTesting = false
            switch state {
            case .connected(let data):
                testMessage = "Connected · \(data.model?.id ?? "no model loaded")"
            case .offline:
                testMessage = "No runtime is listening on 127.0.0.1:\(settings.port)."
            case .timedOut:
                testMessage = "Runtime timed out."
            case .unauthorized:
                testMessage = "Runtime rejected the API key."
            case .incompatible:
                testMessage = "Endpoint did not return compatible MLX-One telemetry."
            case .connecting:
                testMessage = "Connecting."
            }
        }
    }
}
