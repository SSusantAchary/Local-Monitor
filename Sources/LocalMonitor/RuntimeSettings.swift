import Security
import SwiftUI

@MainActor @Observable
final class RuntimeSettings {
    private static let portPreference = "MLXOneLoopbackPort"
    private static let keychainQuery: [String: Any] = [
        kSecClass as String: kSecClassGenericPassword,
        kSecAttrService as String: "LocalMonitor.MLXOne",
        kSecAttrAccount as String: "loopback-runtime"
    ]

    private(set) var port: UInt16
    private(set) var revision = 0
    private(set) var credentialError: String?
    private var savedKey: String?

    init() {
        let configuredPort = UInt16(exactly: UserDefaults.standard.integer(forKey: Self.portPreference))
        let environmentPort = ProcessInfo.processInfo.environment["LOCALMONITOR_MLX_PORT"]
            .flatMap(UInt16.init)
        port = [configuredPort, environmentPort].compactMap { $0 }.first { $0 > 0 } ?? 8888

        var item: CFTypeRef?
        let query = Self.keychainQuery.merging([kSecReturnData as String: true]) { _, new in new }
        let status = SecItemCopyMatching(query as CFDictionary, &item)
        if status == errSecSuccess, let data = item as? Data {
            savedKey = String(data: data, encoding: .utf8)
        } else if status != errSecItemNotFound {
            credentialError = "The saved credential could not be read from Keychain."
        }
    }

    var hasSavedKey: Bool { savedKey != nil }

    func makeRuntime() -> MLXOne {
        MLXOne(port: port, key: savedKey ?? ProcessInfo.processInfo.environment["MLX_ONE_API_KEY"])
    }

    func makeRuntime(port: UInt16, enteredKey: String, removeSavedKey: Bool) -> MLXOne {
        let key: String?
        if removeSavedKey {
            key = nil
        } else if !enteredKey.isEmpty {
            key = enteredKey
        } else {
            key = savedKey ?? ProcessInfo.processInfo.environment["MLX_ONE_API_KEY"]
        }
        return MLXOne(port: port, key: key)
    }

    func save(port: UInt16, newKey: String?, removeKey: Bool) -> Bool {
        let query = Self.keychainQuery
        if removeKey {
            let status = SecItemDelete(query as CFDictionary)
            guard status == errSecSuccess || status == errSecItemNotFound else {
                credentialError = "Keychain could not remove the credential."
                return false
            }
            savedKey = nil
        } else if let newKey {
            let attributes = [kSecValueData as String: Data(newKey.utf8)]
            var status = SecItemUpdate(query as CFDictionary, attributes as CFDictionary)
            if status == errSecItemNotFound {
                status = SecItemAdd(query.merging(attributes) { _, new in new } as CFDictionary, nil)
            }
            guard status == errSecSuccess else {
                credentialError = "Keychain could not save the credential."
                return false
            }
            savedKey = newKey
        }
        credentialError = nil
        self.port = port
        UserDefaults.standard.set(Int(port), forKey: Self.portPreference)
        revision += 1
        return true
    }
}

struct RuntimeSettingsView: View {
    let settings: RuntimeSettings
    @Bindable var historySettings: HistorySettings
    let monitor: Monitor
    @State private var port = ""
    @State private var key = ""
    @State private var removeKey = false
    @State private var isTesting = false
    @State private var testMessage: String?
    @State private var testSucceeded = false
    @State private var testTask: Task<Void, Never>?
    @State private var showDeleteHistory = false

    private var validatedPort: UInt16? {
        UInt16(port).flatMap { $0 > 0 ? $0 : nil }
    }

    var body: some View {
        Form {
            Section("MLX-One connection") {
                LabeledContent("Host", value: "127.0.0.1")
                TextField("Port", text: $port)
                LabeledContent("Credential", value: settings.hasSavedKey ? "Saved in Keychain" : "Not saved")
                SecureField(settings.hasSavedKey ? "Replace saved API key" : "API key", text: $key)
                    .disabled(removeKey)
                if settings.hasSavedKey {
                    Toggle("Remove saved API key", isOn: $removeKey)
                }
                if validatedPort == nil {
                    Text("Enter a port from 1 to 65535.").foregroundStyle(.secondary)
                }
                if let error = settings.credentialError {
                    Text(error).foregroundStyle(.red)
                }
                HStack {
                    Button("Test Connection") {
                        testConnection()
                    }
                    .disabled(validatedPort == nil || isTesting)
                    if isTesting {
                        ProgressView().controlSize(.small)
                    }
                }
                if let testMessage {
                    Label(testMessage, systemImage: testSucceeded ? "checkmark.circle" : "exclamationmark.triangle")
                        .foregroundStyle(testSucceeded ? .primary : .secondary)
                        .accessibilityLabel(testSucceeded ? "Connection test passed: \(testMessage)" : "Connection test failed: \(testMessage)")
                }
                Button("Save and Reconnect") {
                    guard let validatedPort else { return }
                    if settings.save(port: validatedPort, newKey: key.isEmpty ? nil : key,
                                     removeKey: removeKey) {
                        key = ""
                        removeKey = false
                    }
                }
                .disabled(validatedPort == nil)
            }
            Section("History") {
                TextField("Raw retention (hours)", value: $historySettings.rawRetentionHours,
                          format: .number.precision(.fractionLength(0...1)))
                TextField("1-minute rollup retention (days)", value: $historySettings.rollup1mRetentionDays,
                          format: .number.precision(.fractionLength(0...1)))
                TextField("5-minute rollup retention (days)", value: $historySettings.rollup5mRetentionDays,
                          format: .number.precision(.fractionLength(0...1)))
                TextField("Request retention (days)", value: $historySettings.requestRetentionDays,
                          format: .number.precision(.fractionLength(0...1)))
                TextField("Database cap (MiB)", value: $historySettings.maxDatabaseMiB, format: .number)
                Toggle("Store process names", isOn: $historySettings.storeProcessNames)
                if let stats = monitor.historyStats {
                    LabeledContent("Database", value: ByteCountFormatter.string(
                        fromByteCount: Int64(clamping: stats.totalBytes), countStyle: .file))
                    LabeledContent("Rows", value: "\(stats.hostSamples) host · \(stats.requests) requests · \(stats.rollups) rollups")
                }
                if let error = monitor.historyError {
                    Text(error).foregroundStyle(.orange)
                }
                Button("Delete History", role: .destructive) {
                    showDeleteHistory = true
                }
                Text("History is stored locally in SQLite. Prompts, completions, environment values, command arguments, and credentials are excluded.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
        .frame(width: 560)
        .onAppear {
            port = String(settings.port)
            monitor.refreshHistoryStats()
        }
        .confirmationDialog("Delete all local history?", isPresented: $showDeleteHistory) {
            Button("Delete History", role: .destructive) {
                do {
                    try monitor.deleteHistory()
                } catch {
                    // The history error is surfaced through monitor.historyError.
                }
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("This removes host samples, requests, markers, process samples, and rollups from the local SQLite database.")
        }
        .onDisappear {
            key = ""
            testTask?.cancel()
            testTask = nil
        }
    }

    private func testConnection() {
        guard let validatedPort else { return }
        testTask?.cancel()
        isTesting = true
        testMessage = nil
        let runtime = settings.makeRuntime(port: validatedPort, enteredKey: key,
                                           removeSavedKey: removeKey)
        testTask = Task {
            defer { runtime.close() }
            let state = await runtime.sample()
            guard !Task.isCancelled else { return }
            let result = connectionResult(state)
            isTesting = false
            testSucceeded = result.ok
            testMessage = result.message
        }
    }

    private func connectionResult(_ state: MLXOne.State) -> (message: String, ok: Bool) {
        switch state {
        case .connecting:
            return ("Connecting to MLX-One.", false)
        case .offline:
            return ("No runtime is listening on 127.0.0.1:\(validatedPort ?? 0).", false)
        case .timedOut:
            return ("The runtime did not respond before the timeout.", false)
        case .unauthorized:
            return ("The runtime rejected the API key (401 or 403).", false)
        case .incompatible:
            return ("The endpoint did not return compatible MLX-One telemetry.", false)
        case .connected(let runtime):
            let model = runtime.model?.id ?? "no model loaded"
            let active = runtime.scheduler?.activeSlots.map(String.init) ?? "—"
            let parallel = runtime.scheduler?.parallelSlots.map(String.init) ?? "—"
            return ("Connected to \(model) · slots \(active)/\(parallel)", true)
        }
    }
}
