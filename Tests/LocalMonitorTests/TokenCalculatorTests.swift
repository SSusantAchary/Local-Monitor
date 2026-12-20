import XCTest
@testable import LocalMonitor

final class CountingURLProtocol: URLProtocol, @unchecked Sendable {
    struct Stub: Sendable {
        let statusCode: Int
        let data: Data
        let delay: TimeInterval

        init(statusCode: Int = 200, data: Data, delay: TimeInterval = 0) {
            self.statusCode = statusCode
            self.data = data
            self.delay = delay
        }
    }

    nonisolated(unsafe) static var handler: (@Sendable (URLRequest) -> Stub)?

    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }

    override func startLoading() {
        guard let handler = Self.handler else {
            client?.urlProtocol(self, didFailWithError: URLError(.badServerResponse))
            return
        }
        let stub = handler(request)
        let deliver: @Sendable () -> Void = { [weak self] in
            guard let self, let url = self.request.url,
                  let response = HTTPURLResponse(url: url, statusCode: stub.statusCode,
                                                 httpVersion: "HTTP/1.1", headerFields: nil) else {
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

    override func stopLoading() {}
}

private func requestBodyData(_ request: URLRequest) -> Data {
    if let body = request.httpBody { return body }
    guard let stream = request.httpBodyStream else { return Data() }
    stream.open()
    defer { stream.close() }
    var data = Data()
    var buffer = [UInt8](repeating: 0, count: 4096)
    while stream.hasBytesAvailable {
        let read = stream.read(&buffer, maxLength: buffer.count)
        if read <= 0 { break }
        data.append(buffer, count: read)
    }
    return data
}

final class TokenBudgetTests: XCTestCase {
    func testExactFit() {
        let budget = TokenBudget(inputTokens: 100, outputReserve: 20, contextLimit: 120,
                                 isOverride: false)
        XCTAssertEqual(budget.availableForInput, 100)
        XCTAssertEqual(budget.remaining, 0)
        XCTAssertEqual(budget.overflow, 0)
        XCTAssertTrue(budget.fits)
        XCTAssertTrue(budget.isExactFit)
    }

    func testOneTokenOverflow() {
        let budget = TokenBudget(inputTokens: 101, outputReserve: 20, contextLimit: 120,
                                 isOverride: false)
        XCTAssertEqual(budget.remaining, -1)
        XCTAssertEqual(budget.overflow, 1)
        XCTAssertFalse(budget.fits)
        XCTAssertFalse(budget.isExactFit)
    }

    func testReserveExceedingLimit() {
        let budget = TokenBudget(inputTokens: 0, outputReserve: 200, contextLimit: 120,
                                 isOverride: true)
        XCTAssertEqual(budget.availableForInput, 0)
        XCTAssertEqual(budget.remaining, -80)
        XCTAssertEqual(budget.overflow, 80)
        XCTAssertFalse(budget.fits)
        XCTAssertTrue(budget.isOverride)
    }
}

@MainActor
final class TokenCalculatorModelTests: XCTestCase {
    private func tokenizerJSON() -> Data {
        Data("""
        {
          "object": "list",
          "data": [
            {
              "id": "qwen",
              "architecture": "qwen2",
              "context_length": 10,
              "revision": "qwen-revision",
              "tokenizer_identity": "qwen-identity",
              "tools_supported": false,
              "chat_template_available": true
            },
            {
              "id": "lfm",
              "architecture": "lfm2",
              "context_length": 20,
              "revision": "lfm-revision",
              "tokenizer_identity": "lfm-identity",
              "tools_supported": false,
              "chat_template_available": true
            },
            {
              "id": "gpt",
              "architecture": "gpt_oss",
              "context_length": 30,
              "revision": "gpt-revision",
              "tokenizer_identity": "gpt-identity",
              "tools_supported": true,
              "chat_template_available": true
            }
          ]
        }
        """.utf8)
    }

    private func countJSON(model: String, count: Int) -> Data {
        let architecture = model == "qwen" ? "qwen2" : model == "lfm" ? "lfm2" : "gpt_oss"
        let context = model == "qwen" ? 10 : model == "lfm" ? 20 : 30
        return Data("""
        {
          "model": "\(model)",
          "architecture": "\(architecture)",
          "tokenizer_revision": "\(model)-revision",
          "tokenizer_identity": "\(model)-identity",
          "context_length": \(context),
          "mode": "plain",
          "token_count": \(count),
          "special_tokens_policy": "none",
          "add_generation_prompt": false,
          "tools_supported": \(model == "gpt" ? "true" : "false"),
          "chat_template_available": true,
          "breakdown": []
        }
        """.utf8)
    }

    private func makeModel(delay: TimeInterval = 0) -> TokenCalculatorModel {
        let tokenizerData = tokenizerJSON()
        let qwenData = countJSON(model: "qwen", count: 5)
        let lfmData = countJSON(model: "lfm", count: 7)
        let gptData = countJSON(model: "gpt", count: 9)
        CountingURLProtocol.handler = { request in
            let path = request.url?.path ?? ""
            if path == "/v1/tokenizers" {
                return .init(data: tokenizerData)
            }
            if path == "/v1/tokenize" {
                let body = requestBodyData(request)
                let object = (try? JSONSerialization.jsonObject(with: body)) as? [String: Any]
                let model = object?["model"] as? String ?? "qwen"
                let data = model == "qwen" ? qwenData : model == "lfm" ? lfmData : gptData
                return .init(data: data, delay: delay)
            }
            return .init(statusCode: 404, data: Data())
        }
        let model = TokenCalculatorModel()
        model.configure {
            MLXOne(port: 8888, key: nil, protocolClasses: [CountingURLProtocol.self],
                   requestTimeout: 2, resourceTimeout: 3)
        }
        return model
    }

    func testCountsAndSwitchesModels() async throws {
        let model = makeModel()
        await model.loadTokenizers()
        XCTAssertEqual(model.tokenizers.map(\.id), ["qwen", "lfm", "gpt"])
        XCTAssertEqual(model.selectedModelID, "qwen")
        model.plainText = "hello"
        try await Task.sleep(for: .milliseconds(600))
        XCTAssertEqual(model.countState, .exact)
        XCTAssertEqual(model.result?.model, "qwen")
        XCTAssertEqual(model.result?.tokenCount, 5)
        model.selectedModelID = "lfm"
        try await Task.sleep(for: .milliseconds(600))
        XCTAssertEqual(model.countState, .exact)
        XCTAssertEqual(model.result?.model, "lfm")
        XCTAssertEqual(model.result?.tokenCount, 7)
        model.cancel()
    }

    func testModelSwitchCancelsStaleCount() async throws {
        let model = makeModel(delay: 0.5)
        await model.loadTokenizers()
        model.plainText = "hello"
        try await Task.sleep(for: .milliseconds(350))
        model.selectedModelID = "lfm"
        try await Task.sleep(for: .milliseconds(900))
        XCTAssertEqual(model.countState, .exact)
        XCTAssertEqual(model.result?.model, "lfm")
        XCTAssertEqual(model.result?.tokenCount, 7)
        model.cancel()
    }

    func testBudgetExactFitAndOverflow() async throws {
        let model = makeModel()
        await model.loadTokenizers()
        model.plainText = "hello"
        try await Task.sleep(for: .milliseconds(600))
        model.outputReserveText = "5"
        XCTAssertEqual(model.budget?.remaining, 0)
        XCTAssertEqual(model.budget?.isExactFit, true)
        model.outputReserveText = "4"
        XCTAssertEqual(model.budget?.remaining, 1)
        model.outputReserveText = "6"
        XCTAssertEqual(model.budget?.remaining, -1)
        XCTAssertEqual(model.budget?.overflow, 1)
        model.overrideContextLimit = true
        model.contextLimitText = "12"
        XCTAssertEqual(model.budget?.contextLimit, 12)
        XCTAssertEqual(model.budget?.isOverride, true)
        model.cancel()
    }

    func testUnavailableToolsAndInvalidToolsJSON() async throws {
        let model = makeModel()
        await model.loadTokenizers()
        model.mode = .chat
        model.messages = [MLXChatMessage(role: "user", content: "hello")]
        model.toolsJSON = "[{\"type\":\"function\",\"function\":{\"name\":\"f\",\"parameters\":{\"type\":\"object\"}}}]"
        try await Task.sleep(for: .milliseconds(100))
        guard case .unavailable(let message) = model.countState else {
            return XCTFail("Expected unavailable tools state, got \(model.countState)")
        }
        XCTAssertTrue(message.contains("Tools are not supported"))
        model.selectedModelID = "gpt"
        model.toolsJSON = "not json"
        try await Task.sleep(for: .milliseconds(100))
        guard case .unavailable(let invalid) = model.countState else {
            return XCTFail("Expected invalid tools state, got \(model.countState)")
        }
        XCTAssertTrue(invalid.contains("Tools JSON is invalid"))
        model.cancel()
    }
}
