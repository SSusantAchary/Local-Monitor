import Foundation

struct TokenHistory: Sendable {
    struct Key: Hashable, Sendable {
        let modelID: String
        let runtimeInstanceID: String
    }

    struct Totals: Sendable, Equatable {
        var requestCount = 0
        var completedCount = 0
        var cancelledCount = 0
        var failedCount = 0
        var promptTokens = 0
        var promptTokenSamples = 0
        var reusedTokens = 0
        var reusedTokenSamples = 0
        var generatedTokens = 0
        var generatedTokenSamples = 0
        var actualPrefillTokens = 0
        var actualPrefillTokenSamples = 0
        var prefillMs = 0.0
        var prefillMsSamples = 0
        var decodeMs = 0.0
        var decodeMsSamples = 0

        var prefillTokensPerSecond: Double? {
            guard prefillMs > 0, actualPrefillTokenSamples > 0 else { return nil }
            return Double(actualPrefillTokens) * 1000 / prefillMs
        }

        var decodeTokensPerSecond: Double? {
            guard decodeMs > 0, generatedTokenSamples > 0 else { return nil }
            return Double(generatedTokens) * 1000 / decodeMs
        }
    }

    struct Entry: Identifiable, Sendable {
        let key: Key
        let totals: Totals
        var id: Key { key }
    }

    private var seen: Set<String> = []
    private(set) var totals: [Key: Totals] = [:]
    private(set) var hasUnidentifiedRows = false

    var entries: [Entry] {
        totals.map { Entry(key: $0.key, totals: $0.value) }
            .sorted { lhs, rhs in
                if lhs.key.modelID != rhs.key.modelID { return lhs.key.modelID < rhs.key.modelID }
                return lhs.key.runtimeInstanceID < rhs.key.runtimeInstanceID
            }
    }

    mutating func ingest(_ requests: [MLXRuntime.CompletedRequest]) {
        for request in requests {
            guard let requestID = request.requestID, !requestID.isEmpty else {
                hasUnidentifiedRows = true
                continue
            }
            guard seen.insert(requestID).inserted else { continue }
            let key = Key(modelID: request.modelID ?? "Unknown model",
                          runtimeInstanceID: request.runtimeInstanceID ?? "Unknown runtime")
            var entryTotals = totals[key] ?? Totals()
            entryTotals.requestCount += 1
            switch request.status?.lowercased() {
            case "done":
                entryTotals.completedCount += 1
            case "cancelled":
                entryTotals.cancelledCount += 1
            case "failed", "timed out":
                entryTotals.failedCount += 1
            default:
                break
            }
            if let prompt = request.promptTokens {
                entryTotals.promptTokens += prompt
                entryTotals.promptTokenSamples += 1
            }
            if let reused = request.reusedTokens {
                entryTotals.reusedTokens += reused
                entryTotals.reusedTokenSamples += 1
            }
            if let generated = request.generatedTokens {
                entryTotals.generatedTokens += generated
                entryTotals.generatedTokenSamples += 1
            }
            if let actual = request.actualPrefillTokens {
                entryTotals.actualPrefillTokens += actual
                entryTotals.actualPrefillTokenSamples += 1
            }
            if let prefillMs = request.prefillMs, prefillMs > 0 {
                entryTotals.prefillMs += prefillMs
                entryTotals.prefillMsSamples += 1
            }
            if let decodeMs = request.decodeMs, decodeMs > 0 {
                entryTotals.decodeMs += decodeMs
                entryTotals.decodeMsSamples += 1
            }
            totals[key] = entryTotals
        }
    }
}
