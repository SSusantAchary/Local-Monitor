import Foundation

enum MLXGenerationPhase: Sendable, Equatable {
    case prefill
    case generating
    case reasoning
    case queued
    case other(String)
    case unavailable

    init(rawValue: String?) {
        guard let raw = rawValue?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased(),
              !raw.isEmpty else {
            self = .unavailable
            return
        }
        switch raw {
        case "prefill", "prefilling":
            self = .prefill
        case "generating", "decode", "decoding":
            self = .generating
        case "reasoning", "thinking":
            self = .reasoning
        case "queued", "queue", "waiting":
            self = .queued
        default:
            self = .other(raw)
        }
    }

    var label: String {
        switch self {
        case .prefill: "Prefill"
        case .generating: "Generating"
        case .reasoning: "Reasoning"
        case .queued: "Queued"
        case .other(let raw): raw.capitalized
        case .unavailable: "Unavailable"
        }
    }

    var detail: String {
        switch self {
        case .prefill: "Processing the prompt before output tokens are accepted."
        case .generating: "Decoding output tokens."
        case .reasoning: "Generating reasoning tokens before the visible answer."
        case .queued: "Waiting for an execution slot."
        case .other: "Phase reported by this runtime build."
        case .unavailable: "This runtime build did not report a generation phase."
        }
    }

    var isDecoding: Bool {
        self == .generating || self == .reasoning
    }
}

struct MLXRuntime: Sendable {
    struct Model: Sendable {
        struct Quantization: Sendable {
            let bits: Int?
        }

        let id: String?
        let architecture: String?
        let contextLength: Int?
        let revision: String?
        let quantization: Quantization?
    }

    struct Scheduler: Sendable {
        let activeSlots: Int?
        let parallelSlots: Int?
        let queueDepth: Int?
        let queueCapacity: Int?
        let submittedRequests: Int?
        let completedRequests: Int?
        let cancelledRequests: Int?
        let timedOutRequests: Int?
        let failedRequests: Int?
        let rejectedRequests: Int?
        let latencyP50Ms: Double?
        let latencyP95Ms: Double?
        let latencyP99Ms: Double?
        let ttftP50Ms: Double?
    }

    struct Cache: Sendable {
        let physicalBytes: Int64?
        let logicalBytes: Int64?
        let allocatedBytes: Int64?
        let budgetBytes: Int64?
        let prefixEntries: Int?
        let prefixHits: Int?
        let prefixMisses: Int?
        let prefixHitRate: Double?
        let prefixTokensReused: Int?
        let activeHandles: Int?
        let backend: String?
        let blockSizeTokens: Int?
    }

    struct ActiveRequest: Sendable {
        let requestID: String?
        let modelID: String?
        let phase: String?
        let decodeTokensPerSecond: Double?
        let prefillTokensPerSecond: Double?
        let prefillMs: Double?
        let timeToFirstTokenMs: Double?
        let queueMs: Double?
        let generatedTokens: Int?
        let maxTokens: Int?
        let promptTokens: Int?
        let reusedPromptTokens: Int?
        let actualPrefillTokens: Int?
        let contextUsed: Int?
    }

    struct CompletedRequest: Sendable {
        let requestID: String?
        let runtimeInstanceID: String?
        let modelID: String?
        let finishedAt: Double?
        let status: String?
        let finishReason: String?
        let promptTokens: Int?
        let reusedTokens: Int?
        let generatedTokens: Int?
        let decodeRate: Double?
        let durationMs: Double?
        let timeToFirstTokenMs: Double?
        let queueMs: Double?
        let prefillMs: Double?
        let decodeMs: Double?
        let prefillTokensPerSecond: Double?
        let tokensPerSecond: Double?
        let contextUsed: Int?
        let actualPrefillTokens: Int?
        let memoryUsedBytes: Int64?
        let memoryPeakBytes: Int64?
        let cacheBytes: Int64?
        let cacheBackend: String?
    }

    struct CompletedMetrics: Sendable, Decodable {
        var promptTokens: Int?
        var generatedTokens: Int?
        var tokensPerSecond: Double?
        var timeToFirstTokenMs: Double?
        var generationLatencyMs: Double?
        var contextUsed: Int?
        var memoryUsedBytes: Int64?
        var memoryPeakBytes: Int64?
        var reusedPromptTokens: Int?
        var promptTokensPerSecond: Double?
        var decodeTokensPerSecond: Double?
        var interTokenLatencyMs: Double?
        var queueMs: Double?
        var prefillMs: Double?
        var decodeMs: Double?
        var serverTextTtftMs: Double?
        var modelTokenCount: Int?
        var modelTokenGapP50Ms: Double?
        var modelTokenGapP95Ms: Double?
        var actualPrefillTokens: Int?
        var cacheBytes: Int64?
        var cacheBackend: String?
        var draftedTokens: Int?
        var acceptedDraftTokens: Int?
        var rejectedDraftTokens: Int?

        init() {}

        init(from decoder: Decoder) throws {
            let container = try decoder.container(keyedBy: CodingKeys.self)
            promptTokens = tolerantInt(container, .promptTokens)
            generatedTokens = tolerantInt(container, .generatedTokens)
            tokensPerSecond = tolerantDouble(container, .tokensPerSecond)
            timeToFirstTokenMs = tolerantDouble(container, .timeToFirstTokenMs)
            generationLatencyMs = tolerantDouble(container, .generationLatencyMs)
            contextUsed = tolerantInt(container, .contextUsed)
            memoryUsedBytes = tolerantInt64(container, .memoryUsedBytes)
            memoryPeakBytes = tolerantInt64(container, .memoryPeakBytes)
            reusedPromptTokens = tolerantInt(container, .reusedPromptTokens)
            promptTokensPerSecond = tolerantDouble(container, .promptTokensPerSecond)
            decodeTokensPerSecond = tolerantDouble(container, .decodeTokensPerSecond)
            interTokenLatencyMs = tolerantDouble(container, .interTokenLatencyMs)
            queueMs = tolerantDouble(container, .queueMs)
            prefillMs = tolerantDouble(container, .prefillMs)
            decodeMs = tolerantDouble(container, .decodeMs)
            serverTextTtftMs = tolerantDouble(container, .serverTextTtftMs)
            modelTokenCount = tolerantInt(container, .modelTokenCount)
            modelTokenGapP50Ms = tolerantDouble(container, .modelTokenGapP50Ms)
            modelTokenGapP95Ms = tolerantDouble(container, .modelTokenGapP95Ms)
            actualPrefillTokens = tolerantInt(container, .actualPrefillTokens)
            cacheBytes = tolerantInt64(container, .cacheBytes)
            cacheBackend = tolerantString(container, .cacheBackend)
            draftedTokens = tolerantInt(container, .draftedTokens)
            acceptedDraftTokens = tolerantInt(container, .acceptedDraftTokens)
            rejectedDraftTokens = tolerantInt(container, .rejectedDraftTokens)
        }

        static func tolerant(from decoder: Decoder) -> CompletedMetrics {
            guard let container = try? decoder.container(keyedBy: CodingKeys.self) else {
                return CompletedMetrics()
            }
            return CompletedMetrics(container: container)
        }

        private init(container: KeyedDecodingContainer<CodingKeys>) {
            promptTokens = tolerantInt(container, .promptTokens)
            generatedTokens = tolerantInt(container, .generatedTokens)
            tokensPerSecond = tolerantDouble(container, .tokensPerSecond)
            timeToFirstTokenMs = tolerantDouble(container, .timeToFirstTokenMs)
            generationLatencyMs = tolerantDouble(container, .generationLatencyMs)
            contextUsed = tolerantInt(container, .contextUsed)
            memoryUsedBytes = tolerantInt64(container, .memoryUsedBytes)
            memoryPeakBytes = tolerantInt64(container, .memoryPeakBytes)
            reusedPromptTokens = tolerantInt(container, .reusedPromptTokens)
            promptTokensPerSecond = tolerantDouble(container, .promptTokensPerSecond)
            decodeTokensPerSecond = tolerantDouble(container, .decodeTokensPerSecond)
            interTokenLatencyMs = tolerantDouble(container, .interTokenLatencyMs)
            queueMs = tolerantDouble(container, .queueMs)
            prefillMs = tolerantDouble(container, .prefillMs)
            decodeMs = tolerantDouble(container, .decodeMs)
            serverTextTtftMs = tolerantDouble(container, .serverTextTtftMs)
            modelTokenCount = tolerantInt(container, .modelTokenCount)
            modelTokenGapP50Ms = tolerantDouble(container, .modelTokenGapP50Ms)
            modelTokenGapP95Ms = tolerantDouble(container, .modelTokenGapP95Ms)
            actualPrefillTokens = tolerantInt(container, .actualPrefillTokens)
            cacheBytes = tolerantInt64(container, .cacheBytes)
            cacheBackend = tolerantString(container, .cacheBackend)
            draftedTokens = tolerantInt(container, .draftedTokens)
            acceptedDraftTokens = tolerantInt(container, .acceptedDraftTokens)
            rejectedDraftTokens = tolerantInt(container, .rejectedDraftTokens)
        }

        func merging(fallback: CompletedMetrics?) -> CompletedMetrics {
            guard let fallback else { return self }
            var result = self
            if result.promptTokens == nil { result.promptTokens = fallback.promptTokens }
            if result.generatedTokens == nil { result.generatedTokens = fallback.generatedTokens }
            if result.tokensPerSecond == nil { result.tokensPerSecond = fallback.tokensPerSecond }
            if result.timeToFirstTokenMs == nil { result.timeToFirstTokenMs = fallback.timeToFirstTokenMs }
            if result.generationLatencyMs == nil { result.generationLatencyMs = fallback.generationLatencyMs }
            if result.contextUsed == nil { result.contextUsed = fallback.contextUsed }
            if result.memoryUsedBytes == nil { result.memoryUsedBytes = fallback.memoryUsedBytes }
            if result.memoryPeakBytes == nil { result.memoryPeakBytes = fallback.memoryPeakBytes }
            if result.reusedPromptTokens == nil { result.reusedPromptTokens = fallback.reusedPromptTokens }
            if result.promptTokensPerSecond == nil { result.promptTokensPerSecond = fallback.promptTokensPerSecond }
            if result.decodeTokensPerSecond == nil { result.decodeTokensPerSecond = fallback.decodeTokensPerSecond }
            if result.interTokenLatencyMs == nil { result.interTokenLatencyMs = fallback.interTokenLatencyMs }
            if result.queueMs == nil { result.queueMs = fallback.queueMs }
            if result.prefillMs == nil { result.prefillMs = fallback.prefillMs }
            if result.decodeMs == nil { result.decodeMs = fallback.decodeMs }
            if result.serverTextTtftMs == nil { result.serverTextTtftMs = fallback.serverTextTtftMs }
            if result.modelTokenCount == nil { result.modelTokenCount = fallback.modelTokenCount }
            if result.modelTokenGapP50Ms == nil { result.modelTokenGapP50Ms = fallback.modelTokenGapP50Ms }
            if result.modelTokenGapP95Ms == nil { result.modelTokenGapP95Ms = fallback.modelTokenGapP95Ms }
            if result.actualPrefillTokens == nil { result.actualPrefillTokens = fallback.actualPrefillTokens }
            if result.cacheBytes == nil { result.cacheBytes = fallback.cacheBytes }
            if result.cacheBackend == nil { result.cacheBackend = fallback.cacheBackend }
            if result.draftedTokens == nil { result.draftedTokens = fallback.draftedTokens }
            if result.acceptedDraftTokens == nil { result.acceptedDraftTokens = fallback.acceptedDraftTokens }
            if result.rejectedDraftTokens == nil { result.rejectedDraftTokens = fallback.rejectedDraftTokens }
            return result
        }

        private enum CodingKeys: String, CodingKey {
            case promptTokens
            case generatedTokens
            case tokensPerSecond
            case timeToFirstTokenMs
            case generationLatencyMs
            case contextUsed
            case memoryUsedBytes
            case memoryPeakBytes
            case reusedPromptTokens
            case promptTokensPerSecond
            case decodeTokensPerSecond
            case interTokenLatencyMs
            case queueMs
            case prefillMs
            case decodeMs
            case serverTextTtftMs
            case modelTokenCount
            case modelTokenGapP50Ms
            case modelTokenGapP95Ms
            case actualPrefillTokens
            case cacheBytes
            case cacheBackend
            case draftedTokens
            case acceptedDraftTokens
            case rejectedDraftTokens
        }
    }

    struct Server: Sendable {
        let contextLength: Int?
        let inferenceMode: String?
        let cacheBackend: String?
        let parallel: Int?
        let queueSize: Int?
        let cacheTypeK: String?
        let cacheTypeV: String?
    }

    struct Inference: Sendable {
        let latestCompletedRequest: CompletedMetrics?
        let memoryPressureState: String?
    }

    let backend: String?
    let device: String?
    let model: Model?
    let scheduler: Scheduler?
    let cache: Cache?
    let server: Server?
    let inference: Inference?
    let activeRequest: ActiveRequest?
    let recentRequests: [CompletedRequest]
    let completed: CompletedMetrics

    static func decode(_ payload: Data) -> Self? {
        guard let object = try? JSONSerialization.jsonObject(with: payload) as? [String: Any] else {
            return nil
        }
        if let backend = object["backend"] {
            guard let backend = backend as? String, backend == "mlx" else { return nil }
        }
        let hasRuntimeShape = object["backend"] is String
            || object["model"] is [String: Any]
            || object["scheduler"] is [String: Any]
            || object["cache"] is [String: Any]
            || object["server"] is [String: Any]
            || object["inference"] is [String: Any]
            || object["active_request"] is [String: Any]
            || object["recent_requests"] is [Any]
        guard hasRuntimeShape else { return nil }
        let decoder = JSONDecoder()
        decoder.keyDecodingStrategy = .convertFromSnakeCase
        return try? decoder.decode(Self.self, from: payload)
    }

    var hasModel: Bool {
        model?.id != nil
    }

    var isIdle: Bool {
        guard hasModel else { return false }
        return activeRequest == nil
            && (scheduler?.activeSlots ?? 0) == 0
            && (scheduler?.queueDepth ?? 0) == 0
    }

    var contextCapacity: Int? {
        server?.contextLength ?? model?.contextLength
    }

    var activeDecodeRate: Double? {
        activeRequest?.decodeTokensPerSecond
    }

    var completedTTFT: Double? {
        completed.timeToFirstTokenMs
    }

    var latestFinishReason: String? {
        recentRequests.first?.finishReason
    }

    var activeNewlyEvaluatedTokens: Int? {
        activeRequest?.actualPrefillTokens
    }

    var completedNewlyEvaluatedTokens: Int? {
        completed.actualPrefillTokens
    }

    var contextFillFraction: Double? {
        guard let used = activeRequest?.contextUsed ?? completed.contextUsed,
              let capacity = contextCapacity, capacity > 0 else { return nil }
        return Double(used) / Double(capacity)
    }

    var phase: MLXGenerationPhase {
        MLXGenerationPhase(rawValue: activeRequest?.phase)
    }
}

extension MLXRuntime: Decodable {
    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        backend = tolerantString(container, .backend)
        device = tolerantString(container, .device)
        model = try? container.decodeIfPresent(Model.self, forKey: .model)
        scheduler = try? container.decodeIfPresent(Scheduler.self, forKey: .scheduler)
        cache = try? container.decodeIfPresent(Cache.self, forKey: .cache)
        server = try? container.decodeIfPresent(Server.self, forKey: .server)
        inference = try? container.decodeIfPresent(Inference.self, forKey: .inference)
        activeRequest = try? container.decodeIfPresent(ActiveRequest.self, forKey: .activeRequest)
        let recent = (try? container.decodeIfPresent([CompletedRequest].self, forKey: .recentRequests)) ?? []
        recentRequests = Array(recent.prefix(24))
        let topLevel = CompletedMetrics.tolerant(from: decoder)
        completed = topLevel.merging(fallback: inference?.latestCompletedRequest)
    }

    private enum CodingKeys: String, CodingKey {
        case backend
        case device
        case model
        case scheduler
        case cache
        case server
        case inference
        case activeRequest
        case recentRequests
    }
}

extension MLXRuntime.Model: Decodable {
    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = tolerantString(container, .id)
        architecture = tolerantString(container, .architecture)
        contextLength = tolerantInt(container, .contextLength)
        revision = tolerantString(container, .revision)
        quantization = try? container.decodeIfPresent(Quantization.self, forKey: .quantization)
    }

    private enum CodingKeys: String, CodingKey {
        case id
        case architecture
        case contextLength
        case revision
        case quantization
    }
}

extension MLXRuntime.Model.Quantization: Decodable {
    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        bits = tolerantInt(container, .bits)
    }

    private enum CodingKeys: String, CodingKey {
        case bits
    }
}

extension MLXRuntime.Scheduler: Decodable {
    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        activeSlots = tolerantInt(container, .activeSlots)
        parallelSlots = tolerantInt(container, .parallelSlots)
        queueDepth = tolerantInt(container, .queueDepth)
        queueCapacity = tolerantInt(container, .queueCapacity)
        submittedRequests = tolerantInt(container, .submittedRequests)
        completedRequests = tolerantInt(container, .completedRequests)
        cancelledRequests = tolerantInt(container, .cancelledRequests)
        timedOutRequests = tolerantInt(container, .timedOutRequests)
        failedRequests = tolerantInt(container, .failedRequests)
        rejectedRequests = tolerantInt(container, .rejectedRequests)
        latencyP50Ms = tolerantDouble(container, .latencyP50Ms)
        latencyP95Ms = tolerantDouble(container, .latencyP95Ms)
        latencyP99Ms = tolerantDouble(container, .latencyP99Ms)
        ttftP50Ms = tolerantDouble(container, .ttftP50Ms)
    }

    private enum CodingKeys: String, CodingKey {
        case activeSlots
        case parallelSlots
        case queueDepth
        case queueCapacity
        case submittedRequests
        case completedRequests
        case cancelledRequests
        case timedOutRequests
        case failedRequests
        case rejectedRequests
        case latencyP50Ms
        case latencyP95Ms
        case latencyP99Ms
        case ttftP50Ms
    }
}

extension MLXRuntime.Cache: Decodable {
    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        physicalBytes = tolerantInt64(container, .physicalBytes)
        logicalBytes = tolerantInt64(container, .logicalBytes)
        allocatedBytes = tolerantInt64(container, .allocatedBytes)
        budgetBytes = tolerantInt64(container, .budgetBytes)
        prefixEntries = tolerantInt(container, .prefixEntries)
        prefixHits = tolerantInt(container, .prefixHits)
        prefixMisses = tolerantInt(container, .prefixMisses)
        prefixHitRate = tolerantDouble(container, .prefixHitRate)
        prefixTokensReused = tolerantInt(container, .prefixTokensReused)
        activeHandles = tolerantInt(container, .activeHandles)
        backend = tolerantString(container, .backend)
        blockSizeTokens = tolerantInt(container, .blockSizeTokens)
    }

    private enum CodingKeys: String, CodingKey {
        case physicalBytes
        case logicalBytes
        case allocatedBytes
        case budgetBytes
        case prefixEntries
        case prefixHits
        case prefixMisses
        case prefixHitRate
        case prefixTokensReused
        case activeHandles
        case backend
        case blockSizeTokens
    }
}

extension MLXRuntime.ActiveRequest: Decodable {
    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        requestID = tolerantString(container, .requestID)
        modelID = tolerantString(container, .modelID)
        phase = tolerantString(container, .phase)
        decodeTokensPerSecond = tolerantDouble(container, .decodeTokensPerSecond)
        prefillTokensPerSecond = tolerantDouble(container, .prefillTokensPerSecond)
        prefillMs = tolerantDouble(container, .prefillMs)
        timeToFirstTokenMs = tolerantDouble(container, .timeToFirstTokenMs)
        queueMs = tolerantDouble(container, .queueMs)
        generatedTokens = tolerantInt(container, .generatedTokens)
        maxTokens = tolerantInt(container, .maxTokens)
        promptTokens = tolerantInt(container, .promptTokens)
        reusedPromptTokens = tolerantInt(container, .reusedPromptTokens)
        actualPrefillTokens = tolerantInt(container, .actualPrefillTokens)
        contextUsed = tolerantInt(container, .contextUsed)
    }

    private enum CodingKeys: String, CodingKey {
        case requestID = "requestId"
        case modelID = "modelId"
        case phase
        case decodeTokensPerSecond
        case prefillTokensPerSecond
        case prefillMs
        case timeToFirstTokenMs
        case queueMs
        case generatedTokens
        case maxTokens
        case promptTokens
        case reusedPromptTokens
        case actualPrefillTokens
        case contextUsed
    }
}

extension MLXRuntime.CompletedRequest: Decodable {
    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        requestID = tolerantString(container, .requestID)
        runtimeInstanceID = tolerantString(container, .runtimeInstanceID)
        modelID = tolerantString(container, .modelID)
        finishedAt = tolerantTimestamp(container, .finishedAt)
        status = tolerantString(container, .status)
        finishReason = tolerantString(container, .finishReason)
        promptTokens = tolerantInt(container, .promptTokens)
        reusedTokens = tolerantInt(container, .reusedTokens)
        generatedTokens = tolerantInt(container, .generatedTokens)
        decodeRate = tolerantDouble(container, .decodeRate)
        durationMs = tolerantDouble(container, .durationMs)
        timeToFirstTokenMs = tolerantDouble(container, .timeToFirstTokenMs)
        queueMs = tolerantDouble(container, .queueMs)
        prefillMs = tolerantDouble(container, .prefillMs)
        decodeMs = tolerantDouble(container, .decodeMs)
        prefillTokensPerSecond = tolerantDouble(container, .prefillTokensPerSecond)
        tokensPerSecond = tolerantDouble(container, .tokensPerSecond)
        contextUsed = tolerantInt(container, .contextUsed)
        actualPrefillTokens = tolerantInt(container, .actualPrefillTokens)
        memoryUsedBytes = tolerantInt64(container, .memoryUsedBytes)
        memoryPeakBytes = tolerantInt64(container, .memoryPeakBytes)
        cacheBytes = tolerantInt64(container, .cacheBytes)
        cacheBackend = tolerantString(container, .cacheBackend)
    }

    private enum CodingKeys: String, CodingKey {
        case requestID = "requestId"
        case runtimeInstanceID = "runtimeInstanceId"
        case modelID = "modelId"
        case finishedAt
        case status
        case finishReason
        case promptTokens
        case reusedTokens
        case generatedTokens
        case decodeRate
        case durationMs
        case timeToFirstTokenMs
        case queueMs
        case prefillMs
        case decodeMs
        case prefillTokensPerSecond
        case tokensPerSecond
        case contextUsed
        case actualPrefillTokens
        case memoryUsedBytes
        case memoryPeakBytes
        case cacheBytes
        case cacheBackend
    }
}

extension MLXRuntime.Server: Decodable {
    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        contextLength = tolerantInt(container, .contextLength)
        inferenceMode = tolerantString(container, .inferenceMode)
        cacheBackend = tolerantString(container, .cacheBackend)
        parallel = tolerantInt(container, .parallel)
        queueSize = tolerantInt(container, .queueSize)
        cacheTypeK = tolerantString(container, .cacheTypeK)
        cacheTypeV = tolerantString(container, .cacheTypeV)
    }

    private enum CodingKeys: String, CodingKey {
        case contextLength
        case inferenceMode
        case cacheBackend
        case parallel
        case queueSize
        case cacheTypeK
        case cacheTypeV
    }
}

extension MLXRuntime.Inference: Decodable {
    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        latestCompletedRequest = try? container.decodeIfPresent(
            MLXRuntime.CompletedMetrics.self, forKey: .latestCompletedRequest)
        memoryPressureState = (try? container.decodeIfPresent(
            MemoryPressure.self, forKey: .memoryPressure))?.state
    }

    private struct MemoryPressure: Decodable {
        let state: String?

        init(from decoder: Decoder) throws {
            let container = try decoder.container(keyedBy: CodingKeys.self)
            state = tolerantString(container, .state)
        }

        private enum CodingKeys: String, CodingKey {
            case state
        }
    }

    private enum CodingKeys: String, CodingKey {
        case latestCompletedRequest
        case memoryPressure
    }
}

struct MLXOne: Sendable {
    enum State: Sendable {
        case connecting
        case offline
        case timedOut
        case unauthorized
        case incompatible
        case connected(MLXRuntime)
    }

    let port: UInt16
    let key: String?
    let session: URLSession

    init(port: UInt16, key: String?, protocolClasses: [AnyClass]? = nil,
         requestTimeout: TimeInterval = 2, resourceTimeout: TimeInterval = 3) {
        self.port = port
        self.key = key
        let configuration = URLSessionConfiguration.ephemeral
        configuration.timeoutIntervalForRequest = requestTimeout
        configuration.timeoutIntervalForResource = resourceTimeout
        configuration.httpShouldSetCookies = false
        configuration.connectionProxyDictionary = [:]
        configuration.urlCache = nil
        if let protocolClasses { configuration.protocolClasses = protocolClasses }
        session = URLSession(configuration: configuration, delegate: NoRedirects(),
                             delegateQueue: nil)
    }

    func close() {
        session.invalidateAndCancel()
    }

    func sample() async -> State {
        let url = URL(string: "http://127.0.0.1:\(port)/v1/runtime?compact=true")!
        var request = URLRequest(url: url)
        if let key, !key.isEmpty {
            request.setValue("Bearer " + key, forHTTPHeaderField: "Authorization")
        }
        do {
            let (bytes, response) = try await session.bytes(for: request)
            guard let http = response as? HTTPURLResponse else { return .incompatible }
            if http.statusCode == 401 || http.statusCode == 403 { return .unauthorized }
            guard http.statusCode == 200 else { return .incompatible }
            let maximumPayloadBytes = 512 * 1024
            guard response.expectedContentLength <= maximumPayloadBytes else { return .incompatible }
            var payload = Data()
            for try await byte in bytes {
                guard payload.count < maximumPayloadBytes else { return .incompatible }
                payload.append(byte)
            }
            guard let runtime = MLXRuntime.decode(payload) else { return .incompatible }
            return .connected(runtime)
        } catch let error as URLError where error.code == .timedOut {
            return .timedOut
        } catch {
            return .offline
        }
    }
}

private final class NoRedirects: NSObject, URLSessionTaskDelegate, Sendable {
    func urlSession(_ session: URLSession, task: URLSessionTask,
                    willPerformHTTPRedirection response: HTTPURLResponse,
                    newRequest request: URLRequest,
                    completionHandler: @escaping @Sendable (URLRequest?) -> Void) {
        completionHandler(nil)
    }
}

private func sanitized(_ value: String, limit: Int = 180) -> String? {
    var scalars = String.UnicodeScalarView()
    for scalar in value.unicodeScalars where !CharacterSet.controlCharacters.contains(scalar) {
        scalars.append(scalar)
    }
    let cleaned = String(scalars).trimmingCharacters(in: .whitespacesAndNewlines)
    guard !cleaned.isEmpty else { return nil }
    return String(cleaned.prefix(limit))
}

private func tolerantString<K: CodingKey>(_ container: KeyedDecodingContainer<K>, _ key: K) -> String? {
    guard let value = try? container.decodeIfPresent(String.self, forKey: key) else { return nil }
    return sanitized(value)
}

private func tolerantInt<K: CodingKey>(_ container: KeyedDecodingContainer<K>, _ key: K) -> Int? {
    guard let value = try? container.decodeIfPresent(Int.self, forKey: key), value >= 0 else {
        return nil
    }
    return value
}

private func tolerantInt64<K: CodingKey>(_ container: KeyedDecodingContainer<K>, _ key: K) -> Int64? {
    guard let value = try? container.decodeIfPresent(Int64.self, forKey: key), value >= 0 else {
        return nil
    }
    return value
}

private func tolerantDouble<K: CodingKey>(_ container: KeyedDecodingContainer<K>, _ key: K) -> Double? {
    guard let value = try? container.decodeIfPresent(Double.self, forKey: key),
          value.isFinite, value >= 0 else {
        return nil
    }
    return value
}

private func tolerantTimestamp<K: CodingKey>(_ container: KeyedDecodingContainer<K>, _ key: K) -> Double? {
    guard let value = try? container.decodeIfPresent(Double.self, forKey: key),
          value.isFinite, value >= 0, value <= 253_402_214_400 else {
        return nil
    }
    return value
}
