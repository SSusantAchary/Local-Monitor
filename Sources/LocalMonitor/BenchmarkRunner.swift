import Foundation

struct BenchmarkProfile: Identifiable, Hashable, Sendable {
    let id: String
    let label: String
    let inputTokens: Int
    let outputTokens: Int

    var title: String { "\(id) · \(label)" }
    var tokenSummary: String { "\(inputTokens) / \(outputTokens)" }

    static let all: [BenchmarkProfile] = [
        .init(id: "B1", label: "Single request", inputTokens: 128, outputTokens: 16),
        .init(id: "B2", label: "2K context", inputTokens: 2048, outputTokens: 128),
        .init(id: "B3", label: "4K context", inputTokens: 4096, outputTokens: 128),
        .init(id: "B4", label: "8K context", inputTokens: 8192, outputTokens: 128),
        .init(id: "B5", label: "16K context", inputTokens: 16384, outputTokens: 128),
        .init(id: "B6", label: "32K context", inputTokens: 32768, outputTokens: 128),
    ]
}

struct BenchmarkResult: Identifiable, Codable, Sendable {
    let id: UUID
    let timestamp: Date
    let model: String
    let runtime: String
    let quant: String?
    let profileID: String
    let requestedInputTokens: Int
    let requestedOutputTokens: Int
    let promptTokens: Int?
    let generatedTokens: Int?
    let finishReason: String?
    let ttftMs: Double?
    let prefillTokensPerSecond: Double?
    let decodeTokensPerSecond: Double?
    let wallMs: Double
    let memoryPeakBytes: Int64?
    let status: String
    let error: String?
    let verification: String
}

struct BenchmarkRunner: Sendable {
    let port: UInt16
    let key: String?
    let model: String
    let quant: String?

    func run(profile: BenchmarkProfile) async -> BenchmarkResult {
        let started = Date()
        let prompt = Self.prompt(inputTokens: profile.inputTokens)
        let body: [String: Any] = [
            "model": model,
            "messages": [
                ["role": "user", "content": prompt + "\nReply with a short confirmation."],
            ],
            "temperature": 0,
            "max_tokens": profile.outputTokens,
            "seed": 0,
            "stream": false,
        ]
        guard let url = URL(string: "http://127.0.0.1:\(port)/v1/chat/completions") else {
            return failure(profile: profile, started: started, status: "Failed", error: "Invalid runtime URL.")
        }
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        if let key, !key.isEmpty {
            request.setValue("Bearer " + key, forHTTPHeaderField: "Authorization")
        }
        guard let payload = try? JSONSerialization.data(withJSONObject: body) else {
            return failure(profile: profile, started: started, status: "Failed", error: "Could not encode benchmark request.")
        }
        request.httpBody = payload

        let configuration = URLSessionConfiguration.ephemeral
        configuration.timeoutIntervalForRequest = 180
        configuration.timeoutIntervalForResource = 300
        configuration.httpShouldSetCookies = false
        configuration.connectionProxyDictionary = [:]
        configuration.urlCache = nil
        let session = URLSession(configuration: configuration)
        defer { session.invalidateAndCancel() }

        do {
            let (data, response) = try await session.data(for: request)
            let wallMs = Date().timeIntervalSince(started) * 1000
            guard let http = response as? HTTPURLResponse else {
                return failure(profile: profile, started: started, status: "Failed", error: "Runtime returned a non-HTTP response.")
            }
            if http.statusCode == 401 || http.statusCode == 403 {
                return failure(profile: profile, started: started, status: "Failed", error: "Runtime authentication required.")
            }
            guard http.statusCode == 200 else {
                let message = Self.errorMessage(data) ?? "Runtime returned HTTP \(http.statusCode)."
                return failure(profile: profile, started: started, status: "Failed", error: message)
            }
            guard let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
                return failure(profile: profile, started: started, status: "Failed", error: "Runtime returned an unreadable response.")
            }
            let usage = object["usage"] as? [String: Any]
            let mlx = object["mlx"] as? [String: Any]
            let choices = object["choices"] as? [[String: Any]]
            let finishReason = choices?.first?["finish_reason"] as? String
            let promptTokens = Self.int(usage?["prompt_tokens"]) ?? Self.int(mlx?["prompt_tokens"])
            let generatedTokens = Self.int(usage?["completion_tokens"]) ?? Self.int(mlx?["generated_tokens"])
            let ttft = Self.double(mlx?["time_to_first_token_ms"])
            let prefill = Self.double(mlx?["prefill_tokens_per_second"])
                ?? Self.double(mlx?["prompt_tokens_per_second"])
            let decode = Self.double(mlx?["decode_tokens_per_second"])
            let peak = Self.int64(mlx?["memory_peak_bytes"])
            return BenchmarkResult(
                id: UUID(), timestamp: Date(), model: model, runtime: "mlx-one", quant: quant,
                profileID: profile.id, requestedInputTokens: profile.inputTokens,
                requestedOutputTokens: profile.outputTokens, promptTokens: promptTokens,
                generatedTokens: generatedTokens, finishReason: finishReason,
                ttftMs: ttft, prefillTokensPerSecond: prefill, decodeTokensPerSecond: decode,
                wallMs: wallMs, memoryPeakBytes: peak, status: "Measured", error: nil,
                verification: "Measured"
            )
        } catch is CancellationError {
            return failure(profile: profile, started: started, status: "Cancelled", error: "Benchmark cancelled by user.")
        } catch let error as URLError where error.code == .cancelled {
            return failure(profile: profile, started: started, status: "Cancelled", error: "Benchmark cancelled by user.")
        } catch let error as URLError where error.code == .timedOut {
            return failure(profile: profile, started: started, status: "Timed out", error: "Benchmark request timed out.")
        } catch {
            return failure(profile: profile, started: started, status: "Failed", error: "Runtime unavailable.")
        }
    }

    private func failure(profile: BenchmarkProfile, started: Date, status: String, error: String) -> BenchmarkResult {
        BenchmarkResult(
            id: UUID(), timestamp: Date(), model: model, runtime: "mlx-one", quant: quant,
            profileID: profile.id, requestedInputTokens: profile.inputTokens,
            requestedOutputTokens: profile.outputTokens, promptTokens: nil, generatedTokens: nil,
            finishReason: nil, ttftMs: nil, prefillTokensPerSecond: nil, decodeTokensPerSecond: nil,
            wallMs: Date().timeIntervalSince(started) * 1000, memoryPeakBytes: nil,
            status: status, error: error, verification: "Failed"
        )
    }

    static func prompt(inputTokens: Int) -> String {
        let repeats = max(1, inputTokens / 10)
        return String(repeating: "The quick brown fox jumps over the lazy dog. ", count: repeats)
    }

    private static func double(_ value: Any?) -> Double? {
        if let number = value as? NSNumber { return number.doubleValue }
        if let string = value as? String { return Double(string) }
        return nil
    }

    private static func int(_ value: Any?) -> Int? {
        if let number = value as? NSNumber { return number.intValue }
        if let string = value as? String { return Int(string) }
        return nil
    }

    private static func int64(_ value: Any?) -> Int64? {
        if let number = value as? NSNumber { return number.int64Value }
        if let string = value as? String { return Int64(string) }
        return nil
    }

    private static func errorMessage(_ data: Data) -> String? {
        guard let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let error = object["error"] as? [String: Any],
              let message = error["message"] as? String, !message.isEmpty else { return nil }
        return String(message.prefix(240))
    }
}
