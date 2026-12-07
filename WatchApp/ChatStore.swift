import Combine
import Foundation
import Security

@MainActor
final class ChatStore: ObservableObject {
    @Published private(set) var conversations: [Conversation] = []
    @Published private(set) var storageError: String?
    @Published private(set) var canWrite = true
    @Published private var connections: [ModelProvider: APISettings] = [:]
    @Published private var keys: [ModelProvider: String] = [:]
    @Published private var activeChats: [ModelProvider: UUID] = [:]
    @Published private var requestErrors: [UUID: String] = [:]
    @Published private var testingProviders: Set<ModelProvider> = []
    @Published private var connectionResults: [ModelProvider: String] = [:]

    private let repository: ChatRepository
    private var tasks: [UUID: Task<Void, Never>] = [:]

    private func keyQuery(for provider: ModelProvider) -> [String: Any] {
        [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: "WristAI.API",
            kSecAttrAccount as String: provider == .deepseek ? "api-key" : "api-key.\(provider.rawValue)"
        ]
    }

    init() {
        let directory = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        repository = ChatRepository(fileURL: directory.appendingPathComponent("conversations.json"))
        do { conversations = try repository.load() }
        catch {
            canWrite = false
            storageError = "历史读取失败，已保护原文件并暂停修改。"
        }
        for provider in ModelProvider.allCases {
            if let data = UserDefaults.standard.data(forKey: settingsKey(for: provider)),
               let value = try? JSONDecoder().decode(APISettings.self, from: data) {
                connections[provider] = value
            }
            readKey(for: provider)
        }
    }

    private func settingsKey(for provider: ModelProvider) -> String {
        provider == .deepseek ? "connection" : "connection.\(provider.rawValue)"
    }

    private func readKey(for provider: ModelProvider) {
        var query = keyQuery(for: provider)
        query[kSecReturnData as String] = true
        query[kSecMatchLimit as String] = kSecMatchLimitOne
        var result: CFTypeRef?
        let status = SecItemCopyMatching(query as CFDictionary, &result)
        if status == errSecSuccess, let data = result as? Data {
            keys[provider] = String(data: data, encoding: .utf8)
        } else if status != errSecItemNotFound && status != errSecSuccess {
            storageError = "无法读取安全存储中的密钥，请解锁手表后重开应用。"
        }
    }

    func conversation(_ id: UUID) -> Conversation? { conversations.first { $0.id == id } }
    func conversations(in provider: ModelProvider) -> [Conversation] { conversations.filter { $0.provider == provider } }
    func settings(for provider: ModelProvider) -> APISettings { connections[provider] ?? provider.defaults }
    func hasKey(for provider: ModelProvider) -> Bool { !(keys[provider] ?? "").isEmpty }
    func isBusy(_ provider: ModelProvider) -> Bool { activeChats[provider] != nil }
    func isGenerating(_ id: UUID) -> Bool { activeChats.values.contains(id) }
    func requestError(for id: UUID) -> String? { requestErrors[id] }
    func isTesting(_ provider: ModelProvider) -> Bool { testingProviders.contains(provider) }
    func connectionResult(for provider: ModelProvider) -> String? { connectionResults[provider] }

    @discardableResult
    func create(in provider: ModelProvider) -> UUID? {
        guard canWrite else { return nil }
        let conversation = Conversation(provider: provider)
        return persist([conversation] + conversations) ? conversation.id : nil
    }

    @discardableResult
    func send(_ text: String, to id: UUID) -> Bool {
        let text = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard canWrite, !text.isEmpty, var conversation = conversation(id),
              !isBusy(conversation.provider) else { return false }
        if conversation.messages.last?.role == .user {
            requestErrors[id] = "上一条问题还没有回复，请先重试。"
            return false
        }
        let settings = settings(for: conversation.provider)
        if !settings.demoMode {
            do {
                _ = try APIClient().request(settings: settings, key: keys[conversation.provider] ?? "", messages: [])
            } catch {
                requestErrors[id] = error.localizedDescription
                return false
            }
        }
        conversation.messages.append(ChatMessage(role: .user, text: text))
        conversation.updatedAt = Date()
        guard replace(conversation) else { return false }
        generate(id)
        return true
    }

    func retry(_ id: UUID) {
        guard canWrite, let conversation = conversation(id), !isBusy(conversation.provider),
              conversation.messages.last?.role == .user else { return }
        generate(id)
    }

    func stop(_ id: UUID) {
        guard let provider = conversation(id)?.provider, activeChats[provider] == id else { return }
        tasks.removeValue(forKey: id)?.cancel()
        activeChats[provider] = nil
        requestErrors[id] = "已停止，问题已保存。可点击重试。"
    }

    func rename(_ id: UUID, title: String) -> Bool {
        guard canWrite, var conversation = conversation(id) else { return false }
        conversation.customTitle = String(title.trimmingCharacters(in: .whitespacesAndNewlines).prefix(40))
        conversation.updatedAt = Date()
        return replace(conversation)
    }

    func delete(_ id: UUID) -> Bool {
        guard canWrite, !isGenerating(id),
              persist(conversations.filter { $0.id != id }) else { return false }
        requestErrors[id] = nil
        return true
    }

    func saveSettings(_ value: APISettings, for provider: ModelProvider, key: String, clearKey: Bool = false) -> Bool {
        guard !isBusy(provider), !isTesting(provider) else { return false }
        var normalized = value
        normalized.baseURL = value.baseURL.trimmingCharacters(in: .whitespacesAndNewlines)
        normalized.model = value.model.trimmingCharacters(in: .whitespacesAndNewlines)
        if clearKey { normalized.demoMode = true }
        let suppliedKey = key.trimmingCharacters(in: .whitespacesAndNewlines)
        let query = keyQuery(for: provider)
        do {
            let effectiveKey = try (clearKey ? "" : resolvedKey(suppliedKey, for: provider, using: normalized))
            if !normalized.demoMode {
                _ = try APIClient().request(settings: normalized, key: effectiveKey, messages: [])
            }
            let encoded = try JSONEncoder().encode(normalized)
            let status: OSStatus
            if clearKey {
                let result = SecItemDelete(query as CFDictionary)
                status = result == errSecItemNotFound ? errSecSuccess : result
            } else if !suppliedKey.isEmpty {
                let attributes = [kSecValueData as String: Data(suppliedKey.utf8)]
                let result = SecItemUpdate(query as CFDictionary, attributes as CFDictionary)
                if result == errSecItemNotFound {
                    var item = query
                    item[kSecValueData as String] = Data(suppliedKey.utf8)
                    item[kSecAttrAccessible as String] = kSecAttrAccessibleWhenUnlockedThisDeviceOnly
                    status = SecItemAdd(item as CFDictionary, nil)
                } else { status = result }
            } else { status = errSecSuccess }
            guard status == errSecSuccess else {
                storageError = "密钥保存失败（\(status)），设置未更改。"
                return false
            }
            UserDefaults.standard.set(encoded, forKey: settingsKey(for: provider))
            connections[provider] = normalized
            keys[provider] = effectiveKey.isEmpty ? nil : effectiveKey
            connectionResults[provider] = nil
            return true
        } catch { storageError = error.localizedDescription; return false }
    }

    func dismissError() { storageError = nil }

    private func resolvedKey(_ supplied: String, for provider: ModelProvider, using settings: APISettings) throws -> String {
        let supplied = supplied.trimmingCharacters(in: .whitespacesAndNewlines)
        if !supplied.isEmpty { return supplied }
        let saved = keys[provider] ?? ""
        if !saved.isEmpty, !settings.sharesOrigin(with: self.settings(for: provider)) {
            throw ChatError.changedOrigin
        }
        return saved
    }

    func testConnection(_ settings: APISettings, for provider: ModelProvider, key: String) {
        guard !isTesting(provider), !isBusy(provider) else { return }
        testingProviders.insert(provider)
        connectionResults[provider] = nil
        Task { [weak self] in
            guard let self else { return }
            defer { self.testingProviders.remove(provider) }
            do {
                let effectiveKey = try self.resolvedKey(key, for: provider, using: settings)
                _ = try await APIClient().reply(settings: settings, key: effectiveKey,
                    messages: [ChatMessage(role: .user, text: "请只回复：连接成功")])
                self.connectionResults[provider] = "连接成功"
            } catch {
                self.connectionResults[provider] = error is DecodingError
                    ? "接口格式不兼容，请使用 Chat Completions 接口。" : error.localizedDescription
            }
        }
    }

    private func generate(_ id: UUID) {
        guard let conversation = conversation(id) else { return }
        let provider = conversation.provider
        let configuration = settings(for: provider)
        let key = keys[provider] ?? ""
        requestErrors[id] = nil
        activeChats[provider] = id
        tasks[id] = Task { [weak self] in
            do {
                let reply: String
                if configuration.demoMode {
                    try await Task.sleep(nanoseconds: 650_000_000)
                    let question = conversation.messages.last?.text ?? ""
                    let turn = conversation.messages.filter { $0.role == .user }.count
                    reply = Self.demoReply(question: question, turn: turn)
                } else {
                    reply = try await APIClient().reply(settings: configuration, key: key, messages: conversation.messages)
                }
                try Task.checkCancellation()
                guard let self, var current = self.conversation(id) else { return }
                current.messages.append(ChatMessage(role: .assistant, text: reply))
                current.updatedAt = Date()
                if !self.replace(current) {
                    self.requestErrors[id] = "回复未能保存，重试会重新请求并可能产生费用。"
                }
                self.finish(id, provider: provider)
            } catch {
                guard let self, !Task.isCancelled else { return }
                self.requestErrors[id] = error is DecodingError
                    ? "接口格式不兼容，请使用 Chat Completions 接口。"
                    : error.localizedDescription
                self.finish(id, provider: provider)
            }
        }
    }

    private func finish(_ id: UUID, provider: ModelProvider) {
        tasks[id] = nil
        activeChats[provider] = nil
    }

    private static func demoReply(question: String, turn: Int) -> String {
        if question == "看看排版" {
            return #"""
            ## 科学速览

            **斜边公式**给出 \(c^2 = a^2 + b^2\)。

            \[
            c = \sqrt{a^2 + b^2}
            \]

            - 水的化学式为 \(\ce{H2O}\)。
            - 1 μm = \(10^{-6}\) m。

            > 观察单位是否一致。
            """#
        }
        return """
        **第 \(turn) 轮 · 离线演示**

        \(question.split(separator: "\n", omittingEmptySubsequences: false).map { "> \($0)" }.joined(separator: "\n"))

        你可以继续追问，或在分组设置中接入真实接口。
        """
    }

    private func replace(_ conversation: Conversation) -> Bool {
        persist(([conversation] + conversations.filter { $0.id != conversation.id })
            .sorted { $0.updatedAt > $1.updatedAt })
    }

    private func persist(_ updated: [Conversation]) -> Bool {
        do { try repository.save(updated); conversations = updated; return true }
        catch { storageError = "保存失败，本次修改未生效。请检查剩余空间。"; return false }
    }
}
