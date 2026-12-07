import Foundation

@main
enum ModelChecks {
    static func main() throws {
        var first = Conversation()
        var second = Conversation(provider: .doubao)
        first.sendDemoMessage("  第一题  ")
        first.sendDemoMessage("继续追问")
        second.sendDemoMessage("另一个话题")
        precondition(first.id != second.id, "Conversation IDs must be distinct")
        precondition(first.title == "第一题", "Trim input before storing")
        precondition(first.messages.count == 4 && second.messages.count == 2)
        precondition(first.messages.last!.text.contains("第 2 个问题"))
        precondition(second.messages.last!.text.contains("第 1 个问题"), "Turns must be isolated")
        first.customTitle = "数学复习"
        precondition(first.title == "数学复习", "Custom titles should override the automatic title")
        let snapshot = first
        first.sendDemoMessage(" \n ")
        precondition(first == snapshot, "Whitespace must not create a turn")

        let folder = FileManager.default.temporaryDirectory
            .appendingPathComponent("WristAI-ModelChecks-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: folder) }
        let repository = ChatRepository(fileURL: folder.appendingPathComponent("nested/chats.json"))
        let empty = try repository.load()
        precondition(empty.isEmpty)
        try repository.save([first, second])
        let restored = try repository.load()
        precondition(restored == [first, second], "Messages and identities must survive a restart")
        precondition(restored.map(\.provider) == [.deepseek, .doubao], "Each group survives a restart")
        let encoded = try JSONEncoder().encode(first)
        var legacyJSON = try JSONSerialization.jsonObject(with: encoded) as! [String: Any]
        legacyJSON.removeValue(forKey: "providerID")
        let legacyData = try JSONSerialization.data(withJSONObject: legacyJSON)
        let legacyChat = try JSONDecoder().decode(Conversation.self, from: legacyData)
        precondition(legacyChat.provider == .deepseek && legacyChat.messages == first.messages)
        try repository.save(restored.filter { $0.id != first.id })
        let afterDelete = try repository.load()
        precondition(afterDelete == [second], "Deleting one conversation must preserve the other")
        try Data("broken archive".utf8).write(to: repository.fileURL)
        do {
            _ = try repository.load()
            preconditionFailure("Corrupt archives must report an error")
        } catch is DecodingError {
            // Expected: the caller can protect the original file.
        }
        let original = try String(contentsOf: repository.fileURL, encoding: .utf8)
        precondition(original == "broken archive", "Loading must not overwrite corrupt data")

        let settings = APISettings()
        let defaultEndpoint = try settings.endpoint()
        precondition(defaultEndpoint.absoluteString == "https://api.deepseek.com/chat/completions")
        var prefixed = settings
        prefixed.baseURL = "https://example.test/v1/"
        let prefixedEndpoint = try prefixed.endpoint()
        precondition(prefixedEndpoint.absoluteString == "https://example.test/v1/chat/completions")
        precondition(!settings.sharesOrigin(with: prefixed))
        precondition(ModelProvider.doubao.defaults.model.isEmpty)
        let openAIEndpoint = try ModelProvider.chatgpt.defaults.endpoint()
        precondition(openAIEndpoint.host == "api.openai.com")
        var insecure = settings
        insecure.baseURL = "http://example.test"
        do {
            _ = try insecure.endpoint()
            preconditionFailure("Insecure API URLs must be rejected")
        } catch ChatError.invalidURL { }
        var credentialURL = settings
        credentialURL.baseURL = "https://user:secret@example.test"
        do {
            _ = try credentialURL.endpoint()
            preconditionFailure("URLs containing credentials must be rejected")
        } catch ChatError.invalidURL { }
        let request = try APIClient().request(
            settings: settings,
            key: "test-secret-never-log-this",
            messages: [ChatMessage(role: .user, text: "hello")]
        )
        precondition(request.httpMethod == "POST")
        precondition(request.value(forHTTPHeaderField: "Authorization") == "Bearer test-secret-never-log-this")
        let payload = try JSONSerialization.jsonObject(with: request.httpBody!) as! [String: Any]
        precondition(payload["model"] as? String == "deepseek-chat")
        precondition(payload["stream"] as? Bool == false)
        let requestMessages = payload["messages"] as! [[String: String]]
        precondition(requestMessages.count == 1 && requestMessages[0]["content"] == "hello")

        let markdown = [
            "## 科学速览",
            "| 物理量 | 值 |",
            "| --- | --- |",
            "| 光速 | 3×10⁸ m/s |",
            #"\["#,
            #"\frac{1}{\sqrt{2}}"#,
            #"\]"#,
            "- [x] 检查单位"
        ].joined(separator: "\n")
        let blocks = ReplyFormatting.blocks(markdown)
        precondition(blocks == [
            .heading(2, "科学速览"),
            .table(headers: ["物理量", "值"], rows: [["光速", "3×10⁸ m/s"]]),
            .equation(#"\frac{1}{\sqrt{2}}"#),
            .item(marker: "☑", text: "检查单位")
        ])
        let spans = ReplyFormatting.inlineMathRanges(#"价格 $5 和 $10。代码：`$x$`，公式 \(x^2 + \alpha\)。"#)
        precondition(spans.map { $0.formula } == [#"x^2 + \alpha"#])
        precondition(Formula.parse(spans[0].formula)?.inlineText == "x² + α")
        precondition(Formula.parse(#"\ce{2H2 + O2 -> 2H2O}"#)?.inlineText == "2H₂ + O₂ → 2H₂O")
        precondition(Formula.parse(#"\mathrm{m\,s^{-2}}"#)?.inlineText == "m s⁻²")
        precondition(Formula.parse(#"\begin{matrix}a&b\end{matrix}"#) == nil)
        print("PASS: model groups, legacy chats, persistence, requests, Markdown and math")
    }
}
