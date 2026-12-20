import XCTest
@testable import LocalMonitor

final class FixtureURLProtocol: URLProtocol, @unchecked Sendable {
    struct Stub: Sendable {
        let statusCode: Int
        let data: Data
        let delay: TimeInterval
        let headers: [String: String]
        let error: URLError?

        init(statusCode: Int = 200, data: Data = Data(), delay: TimeInterval = 0,
             headers: [String: String] = [:], error: URLError? = nil) {
            self.statusCode = statusCode
            self.data = data
            self.delay = delay
            self.headers = headers
            self.error = error
        }
    }

    nonisolated(unsafe) static var stub: Stub?
    private let lock = NSLock()
    private var stopped = false

    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }

    override func startLoading() {
        guard let stub = Self.stub else {
            client?.urlProtocol(self, didFailWithError: URLError(.badServerResponse))
            return
        }
        let deliver: @Sendable () -> Void = { [weak self] in
            guard let self else { return }
            self.lock.lock()
            let stopped = self.stopped
            self.lock.unlock()
            guard !stopped else { return }
            if let error = stub.error {
                self.client?.urlProtocol(self, didFailWithError: error)
                return
            }
            guard let url = self.request.url,
                  let response = HTTPURLResponse(url: url, statusCode: stub.statusCode,
                                                 httpVersion: "HTTP/1.1",
                                                 headerFields: stub.headers) else {
                self.client?.urlProtocol(self, didFailWithError: URLError(.badServerResponse))
                return
            }
            self.client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
            if !stub.data.isEmpty {
                self.client?.urlProtocol(self, didLoad: stub.data)
            }
            self.client?.urlProtocolDidFinishLoading(self)
        }
        if stub.delay > 0 {
            DispatchQueue.global().asyncAfter(deadline: .now() + stub.delay, execute: deliver)
        } else {
            deliver()
        }
    }

    override func stopLoading() {
        lock.lock()
        stopped = true
        lock.unlock()
    }
}

final class MLXOneTests: XCTestCase {
    private func fixture(_ name: String) throws -> Data {
        guard let url = Bundle.module.url(forResource: name, withExtension: "json",
                                          subdirectory: "Fixtures") else {
            throw XCTSkip("Missing fixture \(name).json")
        }
        return try Data(contentsOf: url)
    }

    private func makeRuntime(data: Data, statusCode: Int = 200, delay: TimeInterval = 0,
                             headers: [String: String] = [:], timeout: TimeInterval = 2,
                             error: URLError? = nil) -> MLXOne {
        FixtureURLProtocol.stub = .init(statusCode: statusCode, data: data, delay: delay,
                                        headers: headers, error: error)
        return MLXOne(port: 8888, key: "test-key", protocolClasses: [FixtureURLProtocol.self],
                      requestTimeout: timeout, resourceTimeout: timeout + 0.5)
    }

    func testReadyFixtureDecodesModelSchedulerCacheAndActiveRequest() async throws {
        let runtime = makeRuntime(data: try fixture("ready"))
        defer { runtime.close() }
        let state = await runtime.sample()
        guard case .connected(let data) = state else {
            return XCTFail("Expected connected state, got \(state)")
        }
        XCTAssertEqual(data.backend, "mlx")
        XCTAssertEqual(data.model?.id, "Qwen/Qwen2.5-0.5B")
        XCTAssertEqual(data.model?.architecture, "qwen2")
        XCTAssertEqual(data.model?.contextLength, 32768)
        XCTAssertEqual(data.scheduler?.activeSlots, 1)
        XCTAssertEqual(data.scheduler?.parallelSlots, 2)
        XCTAssertEqual(data.scheduler?.queueDepth, 1)
        XCTAssertEqual(data.scheduler?.queueCapacity, 4)
        XCTAssertEqual(data.scheduler?.completedRequests, 1)
        XCTAssertEqual(data.cache?.physicalBytes, 3145728)
        XCTAssertEqual(data.cache?.budgetBytes, 536870912)
        XCTAssertEqual(data.cache?.prefixEntries, 2)
        XCTAssertEqual(data.cache?.prefixHitRate ?? -1, 0.5, accuracy: 0.001)
        XCTAssertEqual(data.activeRequest?.requestID, "req-active-0001")
        XCTAssertEqual(data.activeRequest?.modelID, "Qwen/Qwen2.5-0.5B")
        XCTAssertEqual(data.activeRequest?.phase, "generating")
        XCTAssertEqual(data.activeRequest?.decodeTokensPerSecond ?? -1, 45.0, accuracy: 0.001)
        XCTAssertEqual(data.activeRequest?.prefillTokensPerSecond ?? -1, 71.9, accuracy: 0.001)
        XCTAssertEqual(data.activeRequest?.prefillMs ?? -1, 278.3, accuracy: 0.001)
        XCTAssertEqual(data.activeRequest?.timeToFirstTokenMs ?? -1, 286.4, accuracy: 0.001)
        XCTAssertEqual(data.activeRequest?.queueMs ?? -1, 3.2, accuracy: 0.001)
        XCTAssertEqual(data.activeRequest?.generatedTokens, 12)
        XCTAssertEqual(data.activeRequest?.maxTokens, 64)
        XCTAssertEqual(data.activeRequest?.actualPrefillTokens, 20)
        XCTAssertEqual(data.completed.timeToFirstTokenMs ?? -1, 286.4, accuracy: 0.001)
        XCTAssertEqual(data.completed.queueMs ?? -1, 3.2, accuracy: 0.001)
        XCTAssertEqual(data.completed.decodeTokensPerSecond ?? -1, 45.0, accuracy: 0.001)
        XCTAssertEqual(data.completedTTFT ?? -1, 286.4, accuracy: 0.001)
        XCTAssertEqual(data.completedNewlyEvaluatedTokens, 20)
        XCTAssertEqual(data.completed.draftedTokens, 6)
        XCTAssertEqual(data.completed.acceptedDraftTokens, 4)
        XCTAssertEqual(data.completed.rejectedDraftTokens, 2)
        XCTAssertEqual(data.latestFinishReason, "stop")
        XCTAssertEqual(data.phase, .generating)
        XCTAssertFalse(data.isIdle)
        XCTAssertEqual(data.recentRequests.count, 2)
        let first = try XCTUnwrap(data.recentRequests.first)
        XCTAssertEqual(first.requestID, "req-done-0001")
        XCTAssertEqual(first.runtimeInstanceID, "runtime-instance-0001")
        XCTAssertEqual(first.modelID, "Qwen/Qwen2.5-0.5B")
        XCTAssertEqual(first.status, "Done")
        XCTAssertEqual(first.finishReason, "stop")
        XCTAssertEqual(first.decodeRate ?? -1, 44.5, accuracy: 0.001)
        XCTAssertEqual(first.durationMs ?? -1, 720.0, accuracy: 0.001)
        XCTAssertEqual(first.timeToFirstTokenMs ?? -1, 286.4, accuracy: 0.001)
        XCTAssertEqual(first.queueMs ?? -1, 3.2, accuracy: 0.001)
        XCTAssertEqual(first.prefillMs ?? -1, 250.0, accuracy: 0.001)
        XCTAssertEqual(first.decodeMs ?? -1, 466.8, accuracy: 0.001)
        XCTAssertEqual(first.prefillTokensPerSecond ?? -1, 72.0, accuracy: 0.001)
        XCTAssertEqual(first.tokensPerSecond ?? -1, 44.4, accuracy: 0.001)
        XCTAssertEqual(first.contextUsed, 50)
        XCTAssertEqual(first.actualPrefillTokens, 18)
        XCTAssertEqual(first.memoryUsedBytes, 991211272)
        XCTAssertEqual(first.memoryPeakBytes, 1036962748)
        XCTAssertEqual(first.cacheBytes, 3145728)
        XCTAssertEqual(first.cacheBackend, "dense")
        let second = try XCTUnwrap(data.recentRequests.last)
        XCTAssertEqual(second.finishReason, "length")
        XCTAssertEqual(second.reusedTokens, 16)
        XCTAssertEqual(second.actualPrefillTokens, 4)
    }

    func testIdleFixtureIsIdleWithCompletedMetricsStillAvailable() async throws {
        let runtime = makeRuntime(data: try fixture("idle"))
        defer { runtime.close() }
        let state = await runtime.sample()
        guard case .connected(let data) = state else {
            return XCTFail("Expected connected state, got \(state)")
        }
        XCTAssertTrue(data.isIdle)
        XCTAssertNil(data.activeRequest)
        XCTAssertEqual(data.scheduler?.activeSlots, 0)
        XCTAssertEqual(data.scheduler?.queueDepth, 0)
        XCTAssertEqual(data.completedTTFT ?? -1, 286.4, accuracy: 0.001)
        XCTAssertTrue(data.recentRequests.isEmpty)
    }

    func testMalformedFixtureIsIncompatible() async throws {
        let runtime = makeRuntime(data: try fixture("malformed"))
        defer { runtime.close() }
        let state = await runtime.sample()
        guard case .incompatible = state else {
            return XCTFail("Expected incompatible state, got \(state)")
        }
    }

    func testUnauthorizedFixtureIsUnauthorized() async throws {
        let runtime = makeRuntime(data: try fixture("unauthorized"), statusCode: 401)
        defer { runtime.close() }
        let state = await runtime.sample()
        guard case .unauthorized = state else {
            return XCTFail("Expected unauthorized state, got \(state)")
        }
    }

    func testDelayedFixtureTimesOut() async throws {
        let runtime = makeRuntime(data: try fixture("delayed"), delay: 0.5, timeout: 0.1)
        defer { runtime.close() }
        let state = await runtime.sample()
        guard case .timedOut = state else {
            return XCTFail("Expected timedOut state, got \(state)")
        }
    }

    func testVersionDriftAndAbsentFieldsAreTolerated() async throws {
        let runtime = makeRuntime(data: try fixture("version_drift"))
        defer { runtime.close() }
        let state = await runtime.sample()
        guard case .connected(let data) = state else {
            return XCTFail("Expected connected state, got \(state)")
        }
        XCTAssertNil(data.backend)
        XCTAssertEqual(data.model?.id, "org/future-model")
        XCTAssertEqual(data.model?.quantization?.bits, 4)
        XCTAssertEqual(data.scheduler?.activeSlots, 1)
        XCTAssertNil(data.scheduler?.parallelSlots)
        XCTAssertEqual(data.scheduler?.queueDepth, 0)
        XCTAssertNil(data.cache?.physicalBytes)
        XCTAssertEqual(data.cache?.prefixEntries, 3)
        XCTAssertEqual(data.completed.timeToFirstTokenMs ?? -1, 123.4, accuracy: 0.001)
        XCTAssertEqual(data.completed.decodeTokensPerSecond ?? -1, 55.5, accuracy: 0.001)
        XCTAssertEqual(data.completed.queueMs ?? -1, 4.2, accuracy: 0.001)
        XCTAssertEqual(data.activeRequest?.decodeTokensPerSecond ?? -1, 12.5, accuracy: 0.001)
        XCTAssertEqual(data.phase, .other("warming"))
        XCTAssertEqual(data.recentRequests.count, 1)
    }

    func testMalformedShapesAreRejected() {
        XCTAssertNil(MLXRuntime.decode(Data("{}".utf8)))
        XCTAssertNil(MLXRuntime.decode(Data("[]".utf8)))
        XCTAssertNil(MLXRuntime.decode(Data("{\"backend\":\"other\"}".utf8)))
        XCTAssertNil(MLXRuntime.decode(Data("{\"error\":\"not runtime telemetry\"}".utf8)))
        XCTAssertNil(MLXRuntime.decode(Data("{\"model\":\"wrong-type\"}".utf8)))
    }

    func testRedirectIsRejected() async {
        let runtime = makeRuntime(data: Data(), statusCode: 302,
                                  headers: ["Location": "http://127.0.0.1:9999/v1/runtime"])
        defer { runtime.close() }
        let state = await runtime.sample()
        guard case .incompatible = state else {
            return XCTFail("Expected incompatible state for redirect, got \(state)")
        }
    }

    func testOversizedPayloadIsRejected() async {
        let oversized = Data(repeating: 0x20, count: 512 * 1024 + 1)
        let runtime = makeRuntime(data: oversized)
        defer { runtime.close() }
        let state = await runtime.sample()
        guard case .incompatible = state else {
            return XCTFail("Expected incompatible state for oversized payload, got \(state)")
        }
    }

    func testPhaseMapping() {
        XCTAssertEqual(MLXGenerationPhase(rawValue: "prefill"), .prefill)
        XCTAssertEqual(MLXGenerationPhase(rawValue: "generating"), .generating)
        XCTAssertEqual(MLXGenerationPhase(rawValue: "reasoning"), .reasoning)
        XCTAssertEqual(MLXGenerationPhase(rawValue: "queued"), .queued)
        XCTAssertEqual(MLXGenerationPhase(rawValue: "warming"), .other("warming"))
        XCTAssertEqual(MLXGenerationPhase(rawValue: nil), .unavailable)
        XCTAssertTrue(MLXGenerationPhase.generating.isDecoding)
        XCTAssertTrue(MLXGenerationPhase.reasoning.isDecoding)
        XCTAssertFalse(MLXGenerationPhase.prefill.isDecoding)
    }

    func testTokenHistoryDeduplicatesRepeatedPolls() async throws {
        let runtime = try XCTUnwrap(MLXRuntime.decode(try fixture("ready")))
        var history = TokenHistory()
        history.ingest(runtime.recentRequests)
        let first = history.totals
        history.ingest(runtime.recentRequests)
        XCTAssertEqual(history.totals, first)
        let key = TokenHistory.Key(modelID: "Qwen/Qwen2.5-0.5B",
                                   runtimeInstanceID: "runtime-instance-0001")
        let totals = try XCTUnwrap(history.totals[key])
        XCTAssertEqual(totals.requestCount, 2)
        XCTAssertEqual(totals.completedCount, 2)
        XCTAssertEqual(totals.cancelledCount, 0)
        XCTAssertEqual(totals.failedCount, 0)
        XCTAssertEqual(totals.promptTokens, 38)
        XCTAssertEqual(totals.reusedTokens, 16)
        XCTAssertEqual(totals.generatedTokens, 36)
        XCTAssertEqual(totals.actualPrefillTokens, 22)
        XCTAssertEqual(totals.prefillMs, 300.0, accuracy: 0.001)
        XCTAssertEqual(totals.decodeMs, 566.8, accuracy: 0.001)
        XCTAssertEqual(totals.prefillTokensPerSecond ?? -1, 22.0 * 1000 / 300.0, accuracy: 0.001)
        XCTAssertEqual(totals.decodeTokensPerSecond ?? -1, 36.0 * 1000 / 566.8, accuracy: 0.001)
    }

    func testTokenHistorySeparatesModelsAndRuntimeInstances() async throws {
        let ready = try XCTUnwrap(MLXRuntime.decode(try fixture("ready")))
        let incomplete = try XCTUnwrap(MLXRuntime.decode(try fixture("incomplete")))
        var history = TokenHistory()
        history.ingest(ready.recentRequests)
        history.ingest(incomplete.recentRequests)
        XCTAssertEqual(history.entries.count, 2)
        XCTAssertFalse(history.hasUnidentifiedRows)
    }

    func testTokenHistorySkipsRowsWithoutStableID() async throws {
        let drift = try XCTUnwrap(MLXRuntime.decode(try fixture("version_drift")))
        var history = TokenHistory()
        history.ingest(drift.recentRequests)
        XCTAssertTrue(history.entries.isEmpty)
        XCTAssertTrue(history.hasUnidentifiedRows)
    }

    func testIncompleteTelemetryRemainsUnavailable() async throws {
        let runtime = try XCTUnwrap(MLXRuntime.decode(try fixture("incomplete")))
        let row = try XCTUnwrap(runtime.recentRequests.first)
        XCTAssertNil(row.timeToFirstTokenMs)
        XCTAssertNil(row.prefillTokensPerSecond)
        XCTAssertNil(row.decodeRate)
        XCTAssertNil(row.actualPrefillTokens)
        XCTAssertNil(row.prefillMs)
        XCTAssertNil(row.decodeMs)
        var history = TokenHistory()
        history.ingest(runtime.recentRequests)
        let totals = try XCTUnwrap(history.totals.values.first)
        XCTAssertEqual(totals.requestCount, 1)
        XCTAssertEqual(totals.promptTokenSamples, 1)
        XCTAssertEqual(totals.generatedTokenSamples, 1)
        XCTAssertEqual(totals.reusedTokenSamples, 0)
        XCTAssertEqual(totals.actualPrefillTokenSamples, 0)
        XCTAssertNil(totals.prefillTokensPerSecond)
        XCTAssertNil(totals.decodeTokensPerSecond)
    }

    func testLiveTokenAcceptanceWhenConfigured() async throws {
        guard let portString = ProcessInfo.processInfo.environment["LOCALMONITOR_LIVE_PORT"],
              let port = UInt16(portString),
              ProcessInfo.processInfo.environment["LOCALMONITOR_LIVE_TOKEN_ACCEPTANCE"] == "1" else {
            throw XCTSkip("Set LOCALMONITOR_LIVE_PORT and LOCALMONITOR_LIVE_TOKEN_ACCEPTANCE=1 to run the token acceptance check.")
        }
        let key = ProcessInfo.processInfo.environment["LOCALMONITOR_LIVE_KEY"]
        let runtime = MLXOne(port: port, key: key)
        defer { runtime.close() }
        let state = await runtime.sample()
        guard case .connected(let data) = state else {
            return XCTFail("Expected live MLX-One connection, got \(state)")
        }
        XCTAssertEqual(data.model?.id, "Qwen/Qwen2.5-0.5B")
        XCTAssertGreaterThanOrEqual(data.recentRequests.count, 5)
        XCTAssertTrue(data.recentRequests.allSatisfy { $0.requestID?.isEmpty == false })
        XCTAssertTrue(data.recentRequests.contains {
            $0.finishReason == "length" && $0.generatedTokens == 4
        })
        XCTAssertTrue(data.recentRequests.contains { ($0.reusedTokens ?? 0) > 0 })
        XCTAssertTrue(data.recentRequests.contains {
            $0.status == "Cancelled" && $0.finishReason == "cancelled"
        })
        XCTAssertTrue(data.recentRequests.contains { ($0.contextUsed ?? 0) >= 900 })
        XCTAssertTrue(data.recentRequests.contains {
            ($0.timeToFirstTokenMs ?? 0) > 0
                && ($0.prefillTokensPerSecond ?? 0) > 0
                && ($0.decodeRate ?? 0) > 0
        })
        XCTAssertGreaterThan(data.completed.timeToFirstTokenMs ?? 0, 0)
        XCTAssertGreaterThan(data.completed.decodeTokensPerSecond ?? 0, 0)
        var history = TokenHistory()
        history.ingest(data.recentRequests)
        let first = history.totals
        history.ingest(data.recentRequests)
        XCTAssertEqual(history.totals, first)
        XCTAssertFalse(history.entries.isEmpty)
    }

    func testLiveRuntimeWhenConfigured() async throws {
        guard let portString = ProcessInfo.processInfo.environment["LOCALMONITOR_LIVE_PORT"],
              let port = UInt16(portString) else {
            throw XCTSkip("Set LOCALMONITOR_LIVE_PORT to run the live MLX-One check.")
        }
        let key = ProcessInfo.processInfo.environment["LOCALMONITOR_LIVE_KEY"]
        let runtime = MLXOne(port: port, key: key)
        defer { runtime.close() }
        let state = await runtime.sample()
        guard case .connected(let data) = state else {
            return XCTFail("Expected live MLX-One connection, got \(state)")
        }
        XCTAssertNotNil(data.model?.id)
        XCTAssertNotNil(data.scheduler?.parallelSlots)
        XCTAssertNotNil(data.scheduler?.queueDepth)
        XCTAssertNotNil(data.completed.timeToFirstTokenMs)
        XCTAssertGreaterThan(data.completed.timeToFirstTokenMs ?? 0, 0)
        XCTAssertNotNil(data.completed.decodeTokensPerSecond)
        XCTAssertGreaterThan(data.completed.decodeTokensPerSecond ?? 0, 0)
        if let expected = ProcessInfo.processInfo.environment["LOCALMONITOR_LIVE_EXPECT_REQUESTS"]
            .flatMap(Int.init) {
            XCTAssertGreaterThanOrEqual(data.recentRequests.count, expected)
        }
    }
}
