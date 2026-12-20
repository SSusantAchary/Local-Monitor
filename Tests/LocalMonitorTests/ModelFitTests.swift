import XCTest
@testable import LocalMonitor

final class ModelFitTests: XCTestCase {
    func testQwenFixtureMatchesDesignRange() throws {
        let estimate = try XCTUnwrap(ModelFitEstimator.estimate(
            modelID: "Qwen3.5-0.8B", precision: "Q4", context: 32768,
            kvPrecision: "Q8", availableGiB: 32))
        XCTAssertEqual(estimate.lowerGiB, 2.1, accuracy: 0.06)
        XCTAssertEqual(estimate.upperGiB, 3.4, accuracy: 0.06)
        XCTAssertEqual(estimate.verdict, "Likely fits")
        XCTAssertTrue(estimate.assumptions.contains { $0.contains("KV: 2 × 32,768 tokens") })
    }

    func testUnknownModelReturnsUnavailable() {
        XCTAssertNil(ModelFitEstimator.estimate(
            modelID: "totally-unknown-model", precision: "Q4", context: 8192,
            kvPrecision: "Q8", availableGiB: 32))
    }

    func testSlidingWindowCapsKVTokens() throws {
        let short = try XCTUnwrap(ModelFitEstimator.estimate(
            modelID: "Gemma 3 1B", precision: "Q4", context: 512,
            kvPrecision: "FP16", availableGiB: 32))
        let long = try XCTUnwrap(ModelFitEstimator.estimate(
            modelID: "Gemma 3 1B", precision: "Q4", context: 32768,
            kvPrecision: "FP16", availableGiB: 32))
        XCTAssertEqual(short.kvGiB, long.kvGiB, accuracy: 0.0001)
        XCTAssertTrue(long.assumptions.contains { $0.contains("Sliding-window") })
    }

    func testHybridModelUsesAttentionLayers() throws {
        let estimate = try XCTUnwrap(ModelFitEstimator.estimate(
            modelID: "LFM2-350M", precision: "Q4", context: 8192,
            kvPrecision: "Q8", availableGiB: 32))
        XCTAssertTrue(estimate.assumptions.contains { $0.contains("6 attention layers") })
    }

    func testTightAndUnlikelyVerdicts() throws {
        let tight = try XCTUnwrap(ModelFitEstimator.estimate(
            modelID: "Qwen3.5-0.8B", precision: "Q4", context: 32768,
            kvPrecision: "Q8", availableGiB: 3.0))
        XCTAssertEqual(tight.verdict, "Tight fit")
        let unlikely = try XCTUnwrap(ModelFitEstimator.estimate(
            modelID: "Qwen3.5-0.8B", precision: "Q4", context: 32768,
            kvPrecision: "Q8", availableGiB: 1.0))
        XCTAssertEqual(unlikely.verdict, "Unlikely to fit")
    }

    func testDemoFixturesAreConsistent() {
        XCTAssertEqual(DemoData.modalityShares.map(\.percent).reduce(0, +), 100)
        XCTAssertEqual(DemoData.benchmarkRows.count, 7)
        XCTAssertEqual(DemoData.connectedModels.count, 3)
        XCTAssertEqual(DemoData.workloads.count, 4)
        let totalTokens = DemoData.tokenDays.reduce(0) { $0 + $1.input + $1.output }
        XCTAssertEqual(totalTokens, 6.0, accuracy: 0.1)
        XCTAssertEqual(DemoData.toolSeries.reduce(0) { $0 + $1.values.reduce(0, +) }, 333)
    }

    func testBenchmarkProfilesAreUniqueAndPositive() {
        let ids = BenchmarkProfile.all.map(\.id)
        XCTAssertEqual(Set(ids).count, ids.count)
        XCTAssertTrue(BenchmarkProfile.all.allSatisfy { $0.inputTokens > 0 && $0.outputTokens > 0 })
        XCTAssertEqual(BenchmarkProfile.all.first?.tokenSummary, "128 / 16")
    }
}
