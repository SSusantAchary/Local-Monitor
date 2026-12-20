import XCTest
@testable import LocalMonitor

@MainActor
final class MonitorTests: XCTestCase {
    func testHostSamplingContinuesWhenRuntimeIsOffline() async throws {
        FixtureURLProtocol.stub = .init(error: URLError(.cannotConnectToHost))
        let historyURL = FileManager.default.temporaryDirectory
            .appendingPathComponent("LocalMonitorMonitorTests-\(UUID().uuidString).sqlite3")
        defer { try? FileManager.default.removeItem(at: historyURL) }
        let monitor = Monitor(historyURL: historyURL)
        let runtime = MLXOne(port: 8888, key: nil, protocolClasses: [FixtureURLProtocol.self],
                             requestTimeout: 0.2, resourceTimeout: 0.3)
        let hostTask = Task { await monitor.sampleWhileVisible() }
        let runtimeTask = Task { await monitor.sampleRuntime(runtime) }
        try await Task.sleep(for: .milliseconds(2300))
        hostTask.cancel()
        runtimeTask.cancel()
        await hostTask.value
        await runtimeTask.value
        XCTAssertNotNil(monitor.lastSample)
        XCTAssertGreaterThanOrEqual(monitor.cpuHistory.count, 2)
        guard case .offline = monitor.runtimeState else {
            return XCTFail("Expected offline runtime state, got \(monitor.runtimeState)")
        }
    }

    func testLiveHostSamplingContinuesAfterRuntimeStops() async throws {
        guard let portString = ProcessInfo.processInfo.environment["LOCALMONITOR_LIVE_PORT"],
              let port = UInt16(portString),
              ProcessInfo.processInfo.environment["LOCALMONITOR_LIVE_STOP_TEST"] == "1" else {
            throw XCTSkip("Set LOCALMONITOR_LIVE_PORT and LOCALMONITOR_LIVE_STOP_TEST=1 to run the live stop check.")
        }
        let key = ProcessInfo.processInfo.environment["LOCALMONITOR_LIVE_KEY"]
        let historyURL = FileManager.default.temporaryDirectory
            .appendingPathComponent("LocalMonitorMonitorTests-\(UUID().uuidString).sqlite3")
        defer { try? FileManager.default.removeItem(at: historyURL) }
        let monitor = Monitor(historyURL: historyURL)
        let runtime = MLXOne(port: port, key: key)
        let hostTask = Task { await monitor.sampleWhileVisible() }
        let runtimeTask = Task { await monitor.sampleRuntime(runtime) }
        defer {
            hostTask.cancel()
            runtimeTask.cancel()
        }
        let clock = ContinuousClock()
        let connectedDeadline = clock.now + .seconds(10)
        while clock.now < connectedDeadline {
            if case .connected = monitor.runtimeState { break }
            try await Task.sleep(for: .milliseconds(100))
        }
        guard case .connected = monitor.runtimeState else {
            return XCTFail("Expected connected runtime state, got \(monitor.runtimeState)")
        }
        let offlineDeadline = clock.now + .seconds(20)
        while clock.now < offlineDeadline {
            if case .offline = monitor.runtimeState { break }
            try await Task.sleep(for: .milliseconds(100))
        }
        guard case .offline = monitor.runtimeState else {
            return XCTFail("Expected offline runtime state after server stop, got \(monitor.runtimeState)")
        }
        let sampleAtOffline = monitor.lastSample
        let countAtOffline = monitor.cpuHistory.count
        try await Task.sleep(for: .milliseconds(2300))
        XCTAssertNotNil(monitor.lastSample)
        XCTAssertGreaterThan(monitor.lastSample ?? .distantPast, sampleAtOffline ?? .distantPast)
        XCTAssertGreaterThan(monitor.cpuHistory.count, countAtOffline)
        hostTask.cancel()
        runtimeTask.cancel()
        await hostTask.value
        await runtimeTask.value
    }
}
