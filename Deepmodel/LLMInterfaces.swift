import Foundation

enum ChatRole: String, Codable {
    case user
    case assistant
    case system
}

struct ChatMessage: Identifiable, Hashable, Codable {
    let id: UUID
    let role: ChatRole
    var text: String
    var isStreaming: Bool

    init(id: UUID = UUID(), role: ChatRole, text: String, isStreaming: Bool = false) {
        self.id = id
        self.role = role
        self.text = text
        self.isStreaming = isStreaming
    }
}

struct ModelDescriptor: Identifiable, Hashable, Codable {
    let id: UUID
    let name: String
    let sizeGB: Double
    let quantization: String
    let contextLength: Int
    let estimatedTokensPerSecond: Int?
    let license: String

    init(id: UUID = UUID(), name: String, sizeGB: Double, quantization: String, contextLength: Int, estimatedTokensPerSecond: Int?, license: String) {
        self.id = id
        self.name = name
        self.sizeGB = sizeGB
        self.quantization = quantization
        self.contextLength = contextLength
        self.estimatedTokensPerSecond = estimatedTokensPerSecond
        self.license = license
    }
}

enum ModelDownloadState: Equatable {
    case notDownloaded
    case downloading(progress: Double)
    case downloaded
    case active
    case failed(message: String)
}

protocol ModelRepository {
    func fetchManifest() async throws -> [ModelDescriptor]
    func state(for model: ModelDescriptor) async -> ModelDownloadState
    func download(model: ModelDescriptor) async throws
    func delete(model: ModelDescriptor) async throws
}

protocol LLMRuntime: AnyObject {
    func load(model: ModelDescriptor) async throws
    func unload() async
    func stream(query: String, history: [ChatMessage], parameters: InferenceConfiguration) async throws -> AsyncThrowingStream<String, Error>
}

struct InferenceConfiguration {
    var temperature: Double
    var topP: Double
    var maxTokens: Int
    var stopSequences: [String]

    static let `default` = InferenceConfiguration(temperature: 0.7, topP: 0.9, maxTokens: 256, stopSequences: [])
}

extension ModelDescriptor {
    static let sample: [ModelDescriptor] = [
        .init(name: "Llama 3.1 8B Instruct", sizeGB: 3.2, quantization: "4-bit AWQ", contextLength: 4096, estimatedTokensPerSecond: 18, license: "Llama 3 license"),
        .init(name: "Phi-3.5 Mini", sizeGB: 1.4, quantization: "4-bit", contextLength: 4096, estimatedTokensPerSecond: 28, license: "MIT"),
        .init(name: "Qwen2.5 7B", sizeGB: 3.0, quantization: "5-bit GPTQ", contextLength: 4096, estimatedTokensPerSecond: 15, license: "Apache 2.0")
    ]
}
