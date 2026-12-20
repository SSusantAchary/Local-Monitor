import Foundation

enum MLXOneRequestError: Error, Sendable, Equatable {
    case offline
    case timedOut
    case unauthorized
    case incompatible
    case server(statusCode: Int, message: String)

    var message: String {
        switch self {
        case .offline: "Runtime unavailable"
        case .timedOut: "Runtime timed out"
        case .unauthorized: "Runtime authentication required"
        case .incompatible: "Runtime returned incompatible tokenizer data"
        case .server(_, let message): message
        }
    }
}

struct MLXTokenizerInfo: Decodable, Identifiable, Sendable, Equatable {
    let id: String
    let architecture: String
    let contextLength: Int?
    let revision: String?
    let tokenizerIdentity: String?
    let toolsSupported: Bool
    let chatTemplateAvailable: Bool

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decode(String.self, forKey: .id)
        architecture = (try? container.decodeIfPresent(String.self, forKey: .architecture)) ?? "unknown"
        contextLength = try? container.decodeIfPresent(Int.self, forKey: .contextLength)
        revision = try? container.decodeIfPresent(String.self, forKey: .revision)
        tokenizerIdentity = try? container.decodeIfPresent(String.self, forKey: .tokenizerIdentity)
        toolsSupported = (try? container.decodeIfPresent(Bool.self, forKey: .toolsSupported)) ?? false
        chatTemplateAvailable = (try? container.decodeIfPresent(Bool.self, forKey: .chatTemplateAvailable)) ?? false
    }

    private enum CodingKeys: String, CodingKey {
        case id
        case architecture
        case contextLength
        case revision
        case tokenizerIdentity
        case toolsSupported
        case chatTemplateAvailable
    }
}

struct MLXTokenBreakdown: Decodable, Identifiable, Sendable, Equatable {
    let label: String
    let role: String?
    let cumulativeTokens: Int

    var id: String {
        "\(label)-\(role ?? "")-\(cumulativeTokens)"
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        label = (try? container.decodeIfPresent(String.self, forKey: .label)) ?? "Input"
        role = try? container.decodeIfPresent(String.self, forKey: .role)
        cumulativeTokens = (try? container.decodeIfPresent(Int.self, forKey: .cumulativeTokens)) ?? 0
    }

    private enum CodingKeys: String, CodingKey {
        case label
        case role
        case cumulativeTokens
    }
}

struct MLXTokenCountResult: Decodable, Sendable, Equatable {
    let model: String
    let architecture: String?
    let tokenizerRevision: String?
    let tokenizerIdentity: String?
    let contextLength: Int?
    let mode: String?
    let tokenCount: Int
    let specialTokensPolicy: String?
    let addGenerationPrompt: Bool?
    let toolsSupported: Bool?
    let chatTemplateAvailable: Bool?
    let breakdown: [MLXTokenBreakdown]
    let breakdownTruncated: Bool?
    let tokenIDs: [Int]?

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        model = try container.decode(String.self, forKey: .model)
        architecture = try? container.decodeIfPresent(String.self, forKey: .architecture)
        tokenizerRevision = try? container.decodeIfPresent(String.self, forKey: .tokenizerRevision)
        tokenizerIdentity = try? container.decodeIfPresent(String.self, forKey: .tokenizerIdentity)
        contextLength = try? container.decodeIfPresent(Int.self, forKey: .contextLength)
        mode = try? container.decodeIfPresent(String.self, forKey: .mode)
        tokenCount = try container.decode(Int.self, forKey: .tokenCount)
        specialTokensPolicy = try? container.decodeIfPresent(String.self, forKey: .specialTokensPolicy)
        addGenerationPrompt = try? container.decodeIfPresent(Bool.self, forKey: .addGenerationPrompt)
        toolsSupported = try? container.decodeIfPresent(Bool.self, forKey: .toolsSupported)
        chatTemplateAvailable = try? container.decodeIfPresent(Bool.self, forKey: .chatTemplateAvailable)
        breakdown = (try? container.decodeIfPresent([MLXTokenBreakdown].self, forKey: .breakdown)) ?? []
        breakdownTruncated = try? container.decodeIfPresent(Bool.self, forKey: .breakdownTruncated)
        tokenIDs = try? container.decodeIfPresent([Int].self, forKey: .tokenIDs)
    }

    private enum CodingKeys: String, CodingKey {
        case model
        case architecture
        case tokenizerRevision
        case tokenizerIdentity
        case contextLength
        case mode
        case tokenCount
        case specialTokensPolicy
        case addGenerationPrompt
        case toolsSupported
        case chatTemplateAvailable
        case breakdown
        case breakdownTruncated
        case tokenIDs = "tokenIds"
    }
}

struct MLXChatMessage: Codable, Sendable, Identifiable, Equatable {
    var id = UUID()
    var role: String
    var content: String

    private enum CodingKeys: String, CodingKey {
        case role
        case content
    }
}

enum JSONValue: Codable, Sendable, Equatable {
    case string(String)
    case number(Double)
    case bool(Bool)
    case object([String: JSONValue])
    case array([JSONValue])
    case null

    init(from decoder: Decoder) throws {
        let container = try decoder.singleValueContainer()
        if container.decodeNil() {
            self = .null
        } else if let value = try? container.decode(Bool.self) {
            self = .bool(value)
        } else if let value = try? container.decode(Double.self) {
            self = .number(value)
        } else if let value = try? container.decode(String.self) {
            self = .string(value)
        } else if let value = try? container.decode([String: JSONValue].self) {
            self = .object(value)
        } else if let value = try? container.decode([JSONValue].self) {
            self = .array(value)
        } else {
            throw DecodingError.dataCorruptedError(
                in: container, debugDescription: "Unsupported JSON value")
        }
    }

    func encode(to encoder: Encoder) throws {
        var container = encoder.singleValueContainer()
        switch self {
        case .string(let value): try container.encode(value)
        case .number(let value): try container.encode(value)
        case .bool(let value): try container.encode(value)
        case .object(let value): try container.encode(value)
        case .array(let value): try container.encode(value)
        case .null: try container.encodeNil()
        }
    }
}

struct MLXFunctionDefinition: Codable, Sendable, Equatable {
    let name: String
    let description: String?
    let parameters: JSONValue?
    let strict: Bool?
}

struct MLXToolDefinition: Codable, Sendable, Equatable {
    let type: String
    let function: MLXFunctionDefinition
}

struct MLXTokenCountRequest: Encodable, Sendable {
    let model: String?
    let mode: String
    let text: String?
    let messages: [MLXChatMessage]?
    let tools: [MLXToolDefinition]?
    let toolChoice: String?
    let parallelToolCalls: Bool?
    let addGenerationPrompt: Bool
    let specialTokens: String
    let reasoningEffort: String?
    let includeTokenIDs: Bool

    private enum CodingKeys: String, CodingKey {
        case model
        case mode
        case text
        case messages
        case tools
        case toolChoice = "tool_choice"
        case parallelToolCalls = "parallel_tool_calls"
        case addGenerationPrompt = "add_generation_prompt"
        case specialTokens = "special_tokens"
        case reasoningEffort = "reasoning_effort"
        case includeTokenIDs = "include_token_ids"
    }
}

private struct MLXTokenizerListResponse: Decodable {
    let data: [MLXTokenizerInfo]
}

private struct MLXErrorEnvelope: Decodable {
    struct Body: Decodable {
        let message: String?
        let type: String?
        let code: Int?
    }

    let error: Body
}

extension MLXOne {
    func tokenizers() async -> Result<[MLXTokenizerInfo], MLXOneRequestError> {
        let url = URL(string: "http://127.0.0.1:\(port)/v1/tokenizers")!
        var request = URLRequest(url: url)
        addAuthorization(to: &request)
        do {
            let (data, response) = try await session.data(for: request)
            guard let http = response as? HTTPURLResponse else { return .failure(.incompatible) }
            if http.statusCode == 401 || http.statusCode == 403 { return .failure(.unauthorized) }
            guard http.statusCode == 200, data.count <= 512 * 1024 else {
                return .failure(.incompatible)
            }
            let decoder = JSONDecoder()
            decoder.keyDecodingStrategy = .convertFromSnakeCase
            do {
                let envelope = try decoder.decode(MLXTokenizerListResponse.self, from: data)
                return .success(envelope.data)
            } catch {
                return .failure(.incompatible)
            }
        } catch let error as URLError where error.code == .timedOut {
            return .failure(.timedOut)
        } catch {
            return .failure(.offline)
        }
    }

    func countTokens(_ body: MLXTokenCountRequest) async -> Result<MLXTokenCountResult, MLXOneRequestError> {
        let url = URL(string: "http://127.0.0.1:\(port)/v1/tokenize")!
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        addAuthorization(to: &request)
        let encoder = JSONEncoder()
        encoder.keyEncodingStrategy = .convertToSnakeCase
        do {
            request.httpBody = try encoder.encode(body)
        } catch {
            return .failure(.incompatible)
        }
        do {
            let (data, response) = try await session.data(for: request)
            guard let http = response as? HTTPURLResponse else { return .failure(.incompatible) }
            if http.statusCode == 401 || http.statusCode == 403 { return .failure(.unauthorized) }
            if http.statusCode == 200 {
                guard data.count <= 512 * 1024 else { return .failure(.incompatible) }
                let decoder = JSONDecoder()
                decoder.keyDecodingStrategy = .convertFromSnakeCase
                do {
                    return .success(try decoder.decode(MLXTokenCountResult.self, from: data))
                } catch {
                    return .failure(.incompatible)
                }
            }
            let message = decodeErrorMessage(data)
                ?? "Token counting failed with HTTP \(http.statusCode)."
            return .failure(.server(statusCode: http.statusCode, message: message))
        } catch let error as URLError where error.code == .timedOut {
            return .failure(.timedOut)
        } catch {
            return .failure(.offline)
        }
    }

    private func addAuthorization(to request: inout URLRequest) {
        if let key, !key.isEmpty {
            request.setValue("Bearer " + key, forHTTPHeaderField: "Authorization")
        }
    }

    private func decodeErrorMessage(_ data: Data) -> String? {
        guard data.count <= 64 * 1024 else { return nil }
        let decoder = JSONDecoder()
        decoder.keyDecodingStrategy = .convertFromSnakeCase
        guard let envelope = try? decoder.decode(MLXErrorEnvelope.self, from: data),
              let message = envelope.error.message, !message.isEmpty else {
            return nil
        }
        return String(message.prefix(240))
    }
}
