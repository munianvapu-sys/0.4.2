import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

enum ModelProvider: String, Codable, CaseIterable, Identifiable, Hashable {
    case deepseek, doubao, chatgpt

    var id: String { rawValue }

    var title: String {
        switch self {
        case .deepseek: "DeepSeek"
        case .doubao: "豆包"
        case .chatgpt: "ChatGPT"
        }
    }

    var defaults: APISettings {
        switch self {
        case .deepseek: APISettings()
        case .doubao: APISettings(baseURL: "https://ark.cn-beijing.volces.com/api/v3", model: "")
        case .chatgpt: APISettings(baseURL: "https://api.openai.com/v1", model: "gpt-4.1-mini")
        }
    }
}

struct ChatMessage: Identifiable, Codable, Equatable {
    enum Role: String, Codable {
        case user
        case assistant
    }

    let id: UUID
    let role: Role
    var text: String

    init(role: Role, text: String) {
        id = UUID()
        self.role = role
        self.text = text
    }
}

struct Conversation: Identifiable, Codable, Equatable {
    let id: UUID
    var messages: [ChatMessage]
    var updatedAt: Date
    var customTitle: String? = nil
    // Archives created before groups existed have no provider ID.
    private let providerID: ModelProvider?
    var provider: ModelProvider { providerID ?? .deepseek }

    init(provider: ModelProvider = .deepseek) {
        id = UUID()
        providerID = provider
        messages = []
        updatedAt = Date()
    }

    var title: String {
        if let customTitle, !customTitle.isEmpty { return customTitle }
        guard let question = messages.first(where: { $0.role == .user }) else {
            return "新对话"
        }
        return String(question.text.prefix(18))
    }

    mutating func sendDemoMessage(_ text: String) {
        let question = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !question.isEmpty else { return }
        let turn = messages.filter { $0.role == .user }.count + 1
        messages.append(ChatMessage(role: .user, text: question))
        messages.append(ChatMessage(
            role: .assistant,
            text: "收到：\(question)\n\n这是本对话的第 \(turn) 个问题。当前为离线演示，还未连接 AI 接口。你可以继续提问，或返回列表新建一个独立对话。"
        ))
        updatedAt = Date()
    }
}

struct APISettings: Codable, Equatable {
    var baseURL = "https://api.deepseek.com"
    var model = "deepseek-chat"
    var demoMode = true

    func sharesOrigin(with other: Self) -> Bool {
        guard let first = try? endpoint(), let second = try? other.endpoint() else { return false }
        return first.host?.lowercased() == second.host?.lowercased()
            && (first.port ?? 443) == (second.port ?? 443)
    }

    func endpoint() throws -> URL {
        let trimmed = baseURL.trimmingCharacters(in: .whitespacesAndNewlines)
        guard var components = URLComponents(string: trimmed),
              components.scheme?.lowercased() == "https",
              let host = components.host, !host.isEmpty,
              components.user == nil, components.password == nil,
              components.query == nil, components.fragment == nil else {
            throw ChatError.invalidURL
        }
        var path = components.path
        while path.hasSuffix("/") { path.removeLast() }
        if !path.hasSuffix("/chat/completions") { path += "/chat/completions" }
        components.path = path
        guard let url = components.url else { throw ChatError.invalidURL }
        return url
    }
}

enum ChatError: LocalizedError {
    case invalidURL, missingKey, changedOrigin, missingModel, emptyResponse, http(Int)

    var errorDescription: String? {
        switch self {
        case .invalidURL: return "请填写 HTTPS 接口地址，不要包含账号、查询参数或锚点。"
        case .missingKey: return "请先在连接设置中填写 API Key。"
        case .changedOrigin: return "接口域名或端口已变更。请填写适用于新地址的密钥，或删除旧密钥。"
        case .missingModel: return "请填写模型名称。"
        case .emptyResponse: return "接口没有返回可显示的文字，请检查模型和接口格式。"
        case .http(let code):
            switch code {
            case 401, 403: return "密钥无效或没有访问权限（\(code)）。"
            case 402: return "接口余额不足（402）。"
            case 404: return "接口或模型不存在（404），请检查地址和模型。"
            case 429: return "请求过于频繁或额度不足（429），请稍后重试。"
            default: return "接口返回错误（\(code)），请稍后重试。"
            }
        }
    }
}

struct APIClient {
    private struct Payload: Encodable {
        let model: String
        let messages: [Message]
        let stream = false
    }
    private struct Message: Codable {
        let role: String
        let content: String
    }
    private struct Response: Decodable {
        struct Choice: Decodable {
            struct Reply: Decodable { let content: String? }
            let message: Reply
        }
        let choices: [Choice]
    }

    func request(settings: APISettings, key: String, messages: [ChatMessage]) throws -> URLRequest {
        let key = key.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !key.isEmpty else { throw ChatError.missingKey }
        guard !settings.model.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            throw ChatError.missingModel
        }
        var request = URLRequest(url: try settings.endpoint(), timeoutInterval: 90)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue("Bearer \(key)", forHTTPHeaderField: "Authorization")
        request.httpBody = try JSONEncoder().encode(Payload(
            model: settings.model.trimmingCharacters(in: .whitespacesAndNewlines),
            messages: messages.map { Message(role: $0.role.rawValue, content: $0.text) }
        ))
        return request
    }

    func reply(settings: APISettings, key: String, messages: [ChatMessage]) async throws -> String {
        let request = try request(settings: settings, key: key, messages: messages)
        // Ephemeral session: no disk cache, cookies, or stored credentials.
        let configuration = URLSessionConfiguration.ephemeral
        configuration.httpShouldSetCookies = false
        let session = URLSession(configuration: configuration, delegate: NoRedirect(), delegateQueue: nil)
        defer { session.finishTasksAndInvalidate() }
        let (data, response) = try await session.data(for: request)
        guard let response = response as? HTTPURLResponse else { throw ChatError.emptyResponse }
        guard (200...299).contains(response.statusCode) else { throw ChatError.http(response.statusCode) }
        let decoded = try JSONDecoder().decode(Response.self, from: data)
        guard let text = decoded.choices.first?.message.content,
              !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            throw ChatError.emptyResponse
        }
        return text
    }

    private final class NoRedirect: NSObject, URLSessionTaskDelegate {
        func urlSession(_ session: URLSession, task: URLSessionTask,
                        willPerformHTTPRedirection response: HTTPURLResponse,
                        newRequest request: URLRequest,
                        completionHandler: @escaping (URLRequest?) -> Void) {
            completionHandler(nil)
        }
    }
}

struct ChatRepository {
    let fileURL: URL

    func load() throws -> [Conversation] {
        guard FileManager.default.fileExists(atPath: fileURL.path) else { return [] }
        return try JSONDecoder().decode([Conversation].self, from: Data(contentsOf: fileURL))
    }

    func save(_ conversations: [Conversation]) throws {
        try FileManager.default.createDirectory(
            at: fileURL.deletingLastPathComponent(),
            withIntermediateDirectories: true
        )
        let data = try JSONEncoder().encode(conversations)
        try data.write(to: fileURL, options: .atomic)
    }
}
