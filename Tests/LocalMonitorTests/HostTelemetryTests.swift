import XCTest
import HostCollector
@testable import LocalMonitor

final class HostRateCalculatorTests: XCTestCase {
    private func snapshot() -> LMHostSnapshot {
        var value = LMHostSnapshot()
        value.page_size = 4096
        value.swap_activity_available = true
        value.network_available = true
        return value
    }

    func testNormalRatesAndMeasuredZero() {
        var previous = snapshot()
        previous.swap_in_pages = 10
        previous.swap_out_pages = 5
        previous.net_physical_rx_bytes = 1000
        previous.net_physical_tx_bytes = 2000
        previous.net_virtual_rx_bytes = 300
        previous.net_virtual_tx_bytes = 400
        var current = snapshot()
        current.swap_in_pages = 20
        current.swap_out_pages = 5
        current.net_physical_rx_bytes = 3000
        current.net_physical_tx_bytes = 2000
        current.net_virtual_rx_bytes = 300
        current.net_virtual_tx_bytes = 800
        let rates = HostRateCalculator.rates(previous: previous, current: current, elapsed: 2.0)
        XCTAssertEqual(rates.swapInBytesPerSecond ?? -1, 20_480, accuracy: 0.001)
        XCTAssertEqual(rates.swapOutBytesPerSecond ?? -1, 0.0, accuracy: 0.001)
        XCTAssertEqual(rates.physicalRxBytesPerSecond ?? -1, 1000, accuracy: 0.001)
        XCTAssertEqual(rates.physicalTxBytesPerSecond ?? -1, 0.0, accuracy: 0.001)
        XCTAssertEqual(rates.virtualRxBytesPerSecond ?? -1, 0.0, accuracy: 0.001)
        XCTAssertEqual(rates.virtualTxBytesPerSecond ?? -1, 200, accuracy: 0.001)
        XCTAssertFalse(rates.isGap)
    }

    func testGapAndUnavailableMetrics() {
        var previous = snapshot()
        previous.net_physical_rx_bytes = 1000
        var current = snapshot()
        current.net_physical_rx_bytes = 2000
        let gap = HostRateCalculator.rates(previous: previous, current: current, elapsed: 10.0)
        XCTAssertTrue(gap.isGap)
        XCTAssertNil(gap.physicalRxBytesPerSecond)
        XCTAssertNil(gap.swapInBytesPerSecond)
        current.network_available = false
        current.swap_activity_available = false
        let unavailable = HostRateCalculator.rates(previous: previous, current: current, elapsed: 1.0)
        XCTAssertNil(unavailable.physicalRxBytesPerSecond)
        XCTAssertNil(unavailable.swapInBytesPerSecond)
        XCTAssertFalse(unavailable.isGap)
    }

    func testCounterRegressionIsUnavailable() {
        var previous = snapshot()
        previous.net_physical_rx_bytes = 2000
        var current = snapshot()
        current.net_physical_rx_bytes = 1000
        let rates = HostRateCalculator.rates(previous: previous, current: current, elapsed: 1.0)
        XCTAssertNil(rates.physicalRxBytesPerSecond)
    }
}

final class ProcessRateCalculatorTests: XCTestCase {
    private func reading(pid: UInt32 = 42, start: UInt64 = 1000, cpu: UInt64 = 0,
                         footprint: UInt64 = 100, resident: UInt64 = 80,
                         read: UInt64 = 0, write: UInt64 = 0,
                         cpuAvailable: Bool = true, memoryAvailable: Bool = true,
                         diskIOAvailable: Bool = true, name: String = "worker",
                         path: String = "/usr/bin/worker", ppid: UInt32 = 1) -> ProcessReading {
        ProcessReading(
            identity: ProcessIdentity(pid: pid, startTimeUS: start),
            ppid: ppid,
            name: name,
            path: path,
            cpuTimeNs: cpu,
            footprintBytes: footprint,
            residentBytes: resident,
            diskReadBytes: read,
            diskWriteBytes: write,
            cpuAvailable: cpuAvailable,
            memoryAvailable: memoryAvailable,
            diskIOAvailable: diskIOAvailable
        )
    }

    func testNormalRatesAndMeasuredZero() {
        let previous = [UInt32(42): reading(cpu: 0, read: 0, write: 0)]
        let current = [reading(cpu: 1_000_000_000, read: 4096, write: 0)]
        let rows = ProcessRateCalculator.rows(previous: previous, current: current, elapsed: 1.0)
        let row = rows[0]
        XCTAssertEqual(row.cpuPercent ?? -1, 100.0, accuracy: 0.001)
        XCTAssertEqual(row.diskReadRate ?? -1, 4096.0, accuracy: 0.001)
        XCTAssertEqual(row.diskWriteRate ?? -1, 0.0, accuracy: 0.001)
        XCTAssertEqual(row.footprintBytes, 100)
        XCTAssertEqual(row.residentBytes, 80)
    }

    func testPidReuseResetsRates() {
        let previous = [UInt32(42): reading(start: 1000, cpu: 0, read: 0)]
        let current = [reading(start: 1001, cpu: 1_000_000_000, read: 4096)]
        let rows = ProcessRateCalculator.rows(previous: previous, current: current, elapsed: 1.0)
        XCTAssertNil(rows[0].cpuPercent)
        XCTAssertNil(rows[0].diskReadRate)
        XCTAssertEqual(rows[0].identity.startTimeUS, 1001)
    }

    func testProcessExitRemovesRow() {
        let previous = [UInt32(42): reading()]
        let rows = ProcessRateCalculator.rows(previous: previous, current: [], elapsed: 1.0)
        XCTAssertTrue(rows.isEmpty)
    }

    func testSleepGapResetsRates() {
        let previous = [UInt32(42): reading(cpu: 0, read: 0)]
        let current = [reading(cpu: 1_000_000_000, read: 4096)]
        let rows = ProcessRateCalculator.rows(previous: previous, current: current, elapsed: 10.0)
        XCTAssertNil(rows[0].cpuPercent)
        XCTAssertNil(rows[0].diskReadRate)
    }

    func testMeasuredZeroVersusUnavailable() {
        let previous = [UInt32(42): reading(read: 4096, write: 4096)]
        let measuredZero = [reading(read: 4096, write: 4096)]
        let zeroRows = ProcessRateCalculator.rows(previous: previous, current: measuredZero, elapsed: 1.0)
        XCTAssertEqual(zeroRows[0].diskReadRate ?? -1, 0.0, accuracy: 0.001)
        XCTAssertEqual(zeroRows[0].diskWriteRate ?? -1, 0.0, accuracy: 0.001)
        let unavailable = [reading(read: 4096, write: 4096, memoryAvailable: false,
                                   diskIOAvailable: false)]
        let unavailableRows = ProcessRateCalculator.rows(previous: previous, current: unavailable,
                                                         elapsed: 1.0)
        XCTAssertNil(unavailableRows[0].diskReadRate)
        XCTAssertNil(unavailableRows[0].diskWriteRate)
        XCTAssertNil(unavailableRows[0].footprintBytes)
        XCTAssertNil(unavailableRows[0].residentBytes)
        XCTAssertFalse(unavailableRows[0].diskIOAvailable)
        XCTAssertFalse(unavailableRows[0].memoryAvailable)
    }
}

final class ProcessGrouperTests: XCTestCase {
    private func reading(name: String, path: String, ppid: UInt32 = 1) -> ProcessReading {
        ProcessReading(
            identity: ProcessIdentity(pid: 7, startTimeUS: 1),
            ppid: ppid,
            name: name,
            path: path,
            cpuTimeNs: 0,
            footprintBytes: 0,
            residentBytes: 0,
            diskReadBytes: 0,
            diskWriteBytes: 0,
            cpuAvailable: true,
            memoryAvailable: true,
            diskIOAvailable: true
        )
    }

    func testGroupsLocalAIWorkersAndEditorHelpers() {
        let mlx = ProcessGrouper.classify(
            reading(name: "mlx-one", path: "/opt/homebrew/bin/mlx-one"), parentName: "launchd")
        XCTAssertEqual(mlx.group, .localAI)
        XCTAssertEqual(mlx.attribution, "name match")

        let python = ProcessGrouper.classify(
            reading(name: "python3", path: "/Users/x/venvs/mlx/bin/python3"), parentName: "zsh")
        XCTAssertEqual(python.group, .localAI)
        XCTAssertEqual(python.attribution, "path match")

        let helper = ProcessGrouper.classify(
            reading(name: "Code Helper (Renderer)",
                    path: "/Applications/Visual Studio Code.app/Contents/Frameworks/Code Helper"),
            parentName: "Code")
        XCTAssertEqual(helper.group, .editor)
        XCTAssertEqual(helper.attribution, "name match")

        let child = ProcessGrouper.classify(
            reading(name: "node", path: "/usr/local/bin/node"), parentName: "Cursor")
        XCTAssertEqual(child.group, .editor)
        XCTAssertEqual(child.attribution, "parent match")

        let other = ProcessGrouper.classify(
            reading(name: "python3", path: "/usr/bin/python3"), parentName: "launchd")
        XCTAssertEqual(other.group, .other)
        XCTAssertEqual(other.attribution, "unclassified")
    }
}

final class MemoryPressureAndDiskTests: XCTestCase {
    func testMemoryPressureLevelMapping() {
        XCTAssertEqual(MemoryPressureState(level: 1), .normal)
        XCTAssertEqual(MemoryPressureState(level: 2), .warning)
        XCTAssertEqual(MemoryPressureState(level: 4), .critical)
        XCTAssertEqual(MemoryPressureState(level: 0), .unknown)
        XCTAssertEqual(MemoryPressureState(level: 99), .unknown)
    }

    func testDiskCapacityReader() {
        let capacity = DiskCapacityReader.read()
        XCTAssertNotNil(capacity.totalBytes)
        XCTAssertGreaterThan(capacity.totalBytes ?? 0, 0)
        XCTAssertNotNil(capacity.availableBytes)
        XCTAssertGreaterThanOrEqual(capacity.availableBytes ?? -1, 0)
        if let fraction = capacity.usedFraction {
            XCTAssertGreaterThanOrEqual(fraction, 0)
            XCTAssertLessThanOrEqual(fraction, 1)
        }
    }
}

final class ProcessSamplerLiveTests: XCTestCase {
    func testProcessExitAndCpuLoad() async throws {
        let sleeper = Process()
        sleeper.executableURL = URL(fileURLWithPath: "/bin/sleep")
        sleeper.arguments = ["0.4"]
        try sleeper.run()
        let sleeperPID = UInt32(sleeper.processIdentifier)
        var sampler = ProcessSampler()
        let first = sampler.sample()
        XCTAssertTrue(first.contains { $0.pid == sleeperPID })
        sleeper.waitUntilExit()
        try await Task.sleep(for: .milliseconds(150))
        let afterExit = sampler.sample()
        XCTAssertFalse(afterExit.contains { $0.pid == sleeperPID })

        let burner = Process()
        burner.executableURL = URL(fileURLWithPath: "/usr/bin/yes")
        burner.standardOutput = FileHandle.nullDevice
        try burner.run()
        let burnerPID = UInt32(burner.processIdentifier)
        defer {
            if burner.isRunning {
                burner.terminate()
                burner.waitUntilExit()
            }
        }
        _ = sampler.sample()
        try await Task.sleep(for: .milliseconds(600))
        let loaded = sampler.sample()
        let row = try XCTUnwrap(loaded.first { $0.pid == burnerPID })
        let cpuPercent = try XCTUnwrap(row.cpuPercent)
        XCTAssertGreaterThan(cpuPercent, 20, "A continuously busy core should exceed 20% CPU")
        XCTAssertLessThanOrEqual(cpuPercent, 110, "A single-threaded burner should use at most one core")
        burner.terminate()
        burner.waitUntilExit()
        try await Task.sleep(for: .milliseconds(150))
        let afterBurner = sampler.sample()
        XCTAssertFalse(afterBurner.contains { $0.pid == burnerPID })
    }
}
