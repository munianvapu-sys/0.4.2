import SwiftUI

private let screenBackground = Color(red: 0.035, green: 0.055, blue: 0.053)
private let cornerColor = Color(red: 0.085, green: 0.17, blue: 0.15)
private let panel = Color(red: 0.09, green: 0.13, blue: 0.13)

@main
struct WristAIWatchApp: App {
    @StateObject private var store = ChatStore()

    var body: some Scene {
        WindowGroup {
            WatchRootView()
                .environmentObject(store)
        }
    }
}

private enum WatchRoute: Hashable {
    case provider(ModelProvider)
    case chat(UUID)
    case settings(ModelProvider)
    case about
}

private struct ConversationSelection: Identifiable {
    let id: UUID
}

private struct WatchRootView: View {
    @EnvironmentObject private var store: ChatStore
    @State private var path: [WatchRoute] = []

    var body: some View {
        NavigationStack(path: $path) {
            ScrollView {
                VStack(alignment: .leading, spacing: 7) {
                    Text("Lunar Client")
                        .font(.title3.bold())
                        .accessibilityAddTraits(.isHeader)
                    ForEach(ModelProvider.allCases) { provider in
                        NavigationLink(value: WatchRoute.provider(provider)) {
                            providerRow(provider)
                        }
                        .buttonStyle(WatchRowStyle())
                    }
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 5)
            }
            .modifier(WatchScreen())
            .toolbar {
                ToolbarItem(placement: .primaryAction) {
                    NavigationLink(value: WatchRoute.about) {
                        Image(systemName: "info.circle")
                            .accessibilityLabel("关于 Lunar Client")
                    }
                }
            }
            .navigationDestination(for: WatchRoute.self) { route in
                switch route {
                case .provider(let provider):
                    ProviderConversations(provider: provider) { id in path.append(.chat(id)) }
                case .chat(let id):
                    ChatContent(conversationID: id)
                case .settings(let provider):
                    ConnectionSettingsView(provider: provider)
                case .about:
                    AboutView()
                }
            }
        }
        .alert("存储提示", isPresented: Binding(
            get: { store.storageError != nil },
            set: { if !$0 { store.dismissError() } }
        )) {
            Button("知道了") { store.dismissError() }
        } message: {
            Text(store.storageError ?? "")
        }
    }

    private func providerRow(_ provider: ModelProvider) -> some View {
        let count = store.conversations(in: provider).count
        return HStack(spacing: 8) {
            Image(systemName: provider.symbol)
                .font(.callout.weight(.semibold))
                .foregroundStyle(provider.tint)
                .frame(width: 28, height: 28)
                .background(provider.tint.opacity(0.14), in: Circle())
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(provider.title).font(.callout.weight(.semibold))
                Text(store.isBusy(provider) ? "正在生成…" : "\(count) 段对话")
                    .font(.caption2).foregroundStyle(.secondary)
            }
            Spacer(minLength: 3)
            Image(systemName: "chevron.right")
                .font(.caption2.weight(.semibold))
                .foregroundStyle(.tertiary)
                .accessibilityHidden(true)
        }
        .frame(minHeight: 44)
        .padding(.horizontal, 9)
        .background(panel, in: RoundedRectangle(cornerRadius: 17))
        .accessibilityElement(children: .combine)
    }
}

private extension ModelProvider {
    var tint: Color {
        switch self {
        case .deepseek: .cyan
        case .doubao: .orange
        case .chatgpt: .mint
        }
    }

    var symbol: String {
        switch self {
        case .deepseek: "water.waves"
        case .doubao: "sun.max"
        case .chatgpt: "sparkle"
        }
    }
}

private struct WatchRowStyle: ButtonStyle {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .contentShape(Rectangle())
            .opacity(configuration.isPressed ? 0.75 : 1)
            .scaleEffect(configuration.isPressed && !reduceMotion ? 0.975 : 1)
            .animation(reduceMotion ? nil : .smooth(duration: 0.18), value: configuration.isPressed)
    }
}

private struct ProviderConversations: View {
    @EnvironmentObject private var store: ChatStore
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let provider: ModelProvider
    let openChat: (UUID) -> Void
    @State private var selection: ConversationSelection?

    var body: some View {
        let chats = store.conversations(in: provider)
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 7) {
                Button {
                    if let id = store.create(in: provider) { openChat(id) }
                } label: {
                    Label("新建对话", systemImage: "plus")
                        .frame(maxWidth: .infinity, minHeight: 34)
                }
                .modifier(WatchActionStyle(prominent: true, tint: provider.tint))
                .disabled(!store.canWrite)
                Text("最近对话").font(.footnote.weight(.semibold))
                    .foregroundStyle(.secondary).accessibilityAddTraits(.isHeader)
                    .padding(.top, 4)
                if chats.isEmpty {
                    Text("这个分组还没有对话").font(.footnote)
                        .foregroundStyle(.secondary).padding(.vertical, 8)
                }
                ForEach(chats) { conversation in conversationRow(conversation) }
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 5)
            .animation(reduceMotion ? nil : .smooth(duration: 0.23), value: chats.map(\.id))
        }
        .modifier(WatchScreen(tint: provider.tint))
        .navigationTitle(provider.title)
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                NavigationLink(value: WatchRoute.settings(provider)) {
                    Image(systemName: "gearshape")
                        .accessibilityLabel("\(provider.title)连接设置")
                }
            }
        }
        .sheet(item: $selection) { ConversationActionsSheet(conversationID: $0.id) }
    }

    private func conversationRow(_ conversation: Conversation) -> some View {
        HStack(spacing: 3) {
            NavigationLink(value: WatchRoute.chat(conversation.id)) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(conversation.title)
                        .font(.callout.weight(.semibold))
                        .lineLimit(2)
                    if store.isGenerating(conversation.id) {
                        Text("正在生成…").font(.caption2).foregroundStyle(provider.tint)
                    } else {
                        Text(conversation.updatedAt, format: .dateTime.month().day())
                            .font(.caption2).foregroundStyle(.secondary)
                    }
                }
                .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                .padding(.leading, 10)
                .contentShape(Rectangle())
            }
            .buttonStyle(WatchRowStyle())

            Button {
                selection = ConversationSelection(id: conversation.id)
            } label: {
                Image(systemName: "ellipsis")
                    .font(.callout.weight(.semibold))
                    .frame(width: 44, height: 44)
                    .contentShape(Rectangle())
            }
            .buttonStyle(WatchRowStyle())
            .foregroundStyle(.secondary)
            .accessibilityLabel("对话选项")
            .disabled(!store.canWrite)
        }
        .background(panel, in: RoundedRectangle(cornerRadius: 17))
    }
}

private struct ConversationActionsSheet: View {
    private enum Page { case options, rename, delete }

    @Environment(\.dismiss) private var dismiss
    @EnvironmentObject private var store: ChatStore
    let conversationID: UUID
    @State private var page = Page.options
    @State private var draftTitle = ""

    var body: some View {
        if page == .rename {
            TextEntrySheet(
                title: "重命名对话", placeholder: "对话名称",
                confirmTitle: "保存", text: $draftTitle, allowEmpty: true,
                confirm: { store.rename(conversationID, title: draftTitle) },
                error: { store.storageError }
            )
        } else {
            ScrollView {
                VStack(spacing: 8) {
                    if page == .delete {
                        Text("删除对话？").font(.headline)
                        Text("这段对话及其中的消息将从手表移除。")
                            .font(.footnote).foregroundStyle(.secondary)
                        Button("删除", role: .destructive) {
                            if store.delete(conversationID) { dismiss() }
                        }
                        .buttonStyle(.bordered)
                        .disabled(store.isGenerating(conversationID))
                        if let error = store.storageError {
                            Text(error).font(.footnote).foregroundStyle(.orange)
                        }
                    } else {
                        Text("对话选项").font(.headline)
                        Button {
                            draftTitle = store.conversation(conversationID)?.customTitle ?? ""
                            page = .rename
                        } label: {
                            Label("重命名", systemImage: "pencil")
                        }
                        .buttonStyle(.bordered)
                        if !store.isGenerating(conversationID) {
                            Button("删除对话", role: .destructive) { page = .delete }
                                .buttonStyle(.bordered)
                        }
                    }
                    Button("取消", role: .cancel) { dismiss() }
                        .buttonStyle(.bordered)
                }
                .frame(maxWidth: .infinity)
                .padding(10)
            }
        }
    }
}

private struct WatchScreen: ViewModifier {
    var tint: Color? = nil

    func body(content: Content) -> some View {
        content
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background {
                ZStack {
                    screenBackground
                    RadialGradient(colors: [tint?.opacity(0.18) ?? cornerColor, .clear],
                                   center: .topLeading, startRadius: 0, endRadius: 160)
                }
                .ignoresSafeArea()
            }
    }
}

private struct WatchActionStyle: ViewModifier {
    var prominent = false
    var tint: Color = .mint

    @ViewBuilder
    func body(content: Content) -> some View {
        #if compiler(>=6.2)
        if #available(watchOS 26.0, *) {
            if prominent {
                content.buttonStyle(.glassProminent).tint(tint)
            } else {
                content.buttonStyle(.glass)
            }
        } else {
            legacyStyle(content)
        }
        #else
        legacyStyle(content)
        #endif
    }

    @ViewBuilder
    private func legacyStyle(_ content: Content) -> some View {
        if prominent {
            content.buttonStyle(.borderedProminent).tint(tint)
        } else {
            content.buttonStyle(.bordered)
        }
    }
}

private struct ChatContent: View {
    @EnvironmentObject private var store: ChatStore
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let conversationID: UUID
    @State private var draft = ""
    @State private var composer = false

    private var conversation: Conversation? { store.conversation(conversationID) }
    private var provider: ModelProvider { conversation?.provider ?? .deepseek }
    private var settings: APISettings { store.settings(for: provider) }
    private var messages: [ChatMessage] { conversation?.messages ?? [] }
    private var generating: Bool { store.isGenerating(conversationID) }
    private var motion: Animation? { reduceMotion ? nil : .smooth(duration: 0.24) }
    private var messageTransition: AnyTransition {
        reduceMotion ? .identity : .offset(y: 6).combined(with: .opacity)
    }

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 11) {
                    if messages.isEmpty { emptyState }
                    ForEach(messages) { message in
                        MessageBubble(message: message, tint: provider.tint, providerName: provider.title)
                            .transition(messageTransition)
                    }
                    requestState
                        .transition(reduceMotion ? .identity : .opacity)
                    Color.clear.frame(height: 1).id("end-of-conversation")
                }
                .padding(.horizontal, 10)
                .padding(.top, 5)
                .animation(motion, value: messages.count)
                .animation(motion, value: generating)
            }
            .modifier(WatchScrollEdge())
            .onChange(of: messages.last?.id) { _, _ in
                if messages.last?.role == .assistant {
                    scrollToLatestReply(proxy, animated: true)
                } else {
                    scrollToEnd(proxy, animated: true)
                }
            }
            .onChange(of: generating) { _, isGenerating in
                if isGenerating || messages.last?.role == .user { scrollToEnd(proxy, animated: true) }
            }
            .task(id: conversationID) { scrollToLatestReply(proxy, animated: false) }
            .safeAreaInset(edge: .bottom, spacing: 6) {
                composerBar
                    .padding(.horizontal, 10)
                    .padding(.bottom, 3)
            }
        }
        .modifier(WatchScreen(tint: provider.tint))
        .navigationTitle(conversation?.title ?? "对话")
        .sheet(isPresented: $composer) {
            TextEntrySheet(
                title: "输入问题", placeholder: "说点什么…", confirmTitle: "发送", text: $draft,
                confirm: {
                    guard store.send(draft, to: conversationID) else { return false }
                    draft = ""
                    return true
                },
                error: { store.requestError(for: conversationID) ?? store.storageError }
            )
        }
    }

    private var emptyState: some View {
        VStack(spacing: 8) {
            Image(systemName: "sparkle")
                .font(.title3)
                .foregroundStyle(provider.tint)
                .accessibilityHidden(true)
            Text("想聊点什么？").font(.headline)
            if settings.demoMode {
                Button("看看排版") { _ = store.send("看看排版", to: conversationID) }
                    .modifier(WatchActionStyle())
                    .disabled(!store.canWrite || store.isBusy(provider))
            }
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 12)
    }

    @ViewBuilder
    private var requestState: some View {
        if generating {
            HStack(spacing: 7) {
                if !reduceMotion { ProgressView().controlSize(.small).accessibilityHidden(true) }
                Text("正在生成…").font(.footnote).foregroundStyle(.secondary)
                Spacer(minLength: 0)
                Button("停止") { store.stop(conversationID) }
                    .buttonStyle(.bordered)
            }
        } else if messages.last?.role == .user {
            VStack(alignment: .leading, spacing: 5) {
                Text(store.requestError(for: conversationID) ?? "上次回复未完成，问题已保存。")
                    .foregroundStyle(.orange)
                Button(settings.demoMode ? "重试" : "重试（可能收费）") {
                    store.retry(conversationID)
                }
                .buttonStyle(.bordered)
                .disabled(store.isBusy(provider) || !store.canWrite)
            }
            .font(.footnote)
        }
    }

    private var composerBar: some View {
        Button {
            composer = true
        } label: {
            HStack {
                Text("输入问题").font(.callout.weight(.semibold))
                Spacer(minLength: 6)
                Image(systemName: "arrow.up").font(.callout.weight(.semibold))
                    .accessibilityHidden(true)
            }
            .frame(maxWidth: .infinity, minHeight: 34)
        }
        .modifier(WatchActionStyle())
        .accessibilityHint(settings.demoMode ? "正在使用离线演示" : "正在使用真实接口")
        .disabled(!store.canWrite || store.isBusy(provider) || messages.last?.role == .user)
    }

    private func scrollToEnd(_ proxy: ScrollViewProxy, animated: Bool) {
        guard !messages.isEmpty else { return }
        withAnimation(animated ? motion : nil) {
            proxy.scrollTo("end-of-conversation", anchor: .bottom)
        }
    }

    private func scrollToLatestReply(_ proxy: ScrollViewProxy, animated: Bool) {
        guard let latest = messages.last, latest.role == .assistant else {
            scrollToEnd(proxy, animated: animated)
            return
        }
        withAnimation(animated ? motion : nil) { proxy.scrollTo(latest.id, anchor: .top) }
    }
}

private struct WatchScrollEdge: ViewModifier {
    @ViewBuilder
    func body(content: Content) -> some View {
        #if compiler(>=6.2)
        if #available(watchOS 26.0, *) {
            content.scrollEdgeEffectStyle(.soft, for: .bottom)
        } else {
            content
        }
        #else
        content
        #endif
    }
}

private struct MessageBubble: View {
    let message: ChatMessage
    let tint: Color
    let providerName: String

    var body: some View {
        let isUser = message.role == .user
        VStack(alignment: .leading, spacing: 6) {
            Text(isUser ? "你" : providerName)
                .font(.caption2)
                .foregroundStyle(isUser ? tint : Color.secondary)
            if isUser {
                Text(message.text).font(.body).fixedSize(horizontal: false, vertical: true)
            } else {
                FormattedReply(source: message.text, tint: tint)
            }
        }
        .padding(isUser ? 9 : 0)
        .background(isUser ? tint.opacity(0.17) : .clear, in: RoundedRectangle(cornerRadius: 15))
        .padding(.leading, isUser ? 14 : 1)
        .frame(maxWidth: .infinity, alignment: isUser ? .trailing : .leading)
    }
}

private struct TextEntrySheet: View {
    @Environment(\.dismiss) private var dismiss
    let title: String
    let placeholder: String
    let confirmTitle: String
    @Binding var text: String
    var allowEmpty = false
    let confirm: () -> Bool
    var error: () -> String? = { nil }

    private var canConfirm: Bool { allowEmpty || !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }

    var body: some View {
        ScrollView {
            VStack(spacing: 8) {
                Text(title).font(.headline)
                TextField(placeholder, text: $text).onSubmit(submit)
                if let message = error() {
                    Text(message).font(.footnote).foregroundStyle(.orange)
                }
                Button(confirmTitle, action: submit)
                    .modifier(WatchActionStyle(prominent: true))
                    .disabled(!canConfirm)
                Button("取消", role: .cancel) { dismiss() }
                    .buttonStyle(.bordered)
            }
            .frame(maxWidth: .infinity)
            .padding(10)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func submit() {
        if canConfirm, confirm() { dismiss() }
    }
}

private struct ConnectionSettingsView: View {
    @EnvironmentObject private var store: ChatStore
    let provider: ModelProvider
    @State private var draft = APISettings()
    @State private var key = ""
    @State private var clearKey = false
    @State private var saved = false

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 10) {
                Toggle("演示模式", isOn: $draft.demoMode)
                Text(draft.demoMode ? "离线演示，无 API 费用。" : "对话会发送到指定服务，可能产生费用。")
                    .font(.footnote)
                    .foregroundStyle(draft.demoMode ? Color.secondary : .orange)

                VStack(alignment: .leading, spacing: 5) {
                    Text("API 基础地址（HTTPS）").font(.footnote).foregroundStyle(.secondary)
                    TextField(provider.defaults.baseURL, text: $draft.baseURL)
                    Text("模型名称").font(.footnote).foregroundStyle(.secondary)
                    TextField(provider == .doubao ? "接入点 ID 或模型 ID" : provider.defaults.model, text: $draft.model)
                    Text("API Key").font(.footnote).foregroundStyle(.secondary)
                    SecureField(store.hasKey(for: provider) ? "留空保留已存密钥" : "输入密钥", text: $key)
                        .disabled(clearKey)
                    if store.hasKey(for: provider) {
                        Toggle("删除已存密钥", isOn: $clearKey)
                    }
                }
                .autocorrectionDisabled()
                Text("支持 OpenAI Chat Completions 接口。密钥保存在手表 Keychain。")
                    .font(.footnote)
                    .foregroundStyle(.secondary)

                Button {
                    if store.saveSettings(draft, for: provider, key: key, clearKey: clearKey) {
                        draft = store.settings(for: provider)
                        key = ""
                        clearKey = false
                        saved = true
                    }
                } label: {
                    Text("保存设置").frame(maxWidth: .infinity)
                }
                .modifier(WatchActionStyle(prominent: true, tint: provider.tint))
                .disabled(store.isBusy(provider) || store.isTesting(provider))

                Button("测试接口") { store.testConnection(draft, for: provider, key: key) }
                    .buttonStyle(.bordered)
                    .accessibilityHint("发送一次请求，可能产生费用")
                    .disabled(store.isBusy(provider) || store.isTesting(provider) || clearKey)
                if store.isTesting(provider) {
                    Text("正在连接…").font(.footnote)
                }
                if let result = store.connectionResult(for: provider) {
                    Text(result).font(.footnote).foregroundStyle(.secondary)
                }
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 6)
        }
        .modifier(WatchScreen(tint: provider.tint))
        .navigationTitle(provider.title)
        .onAppear { draft = store.settings(for: provider) }
        .alert("设置已保存", isPresented: $saved) {
            Button("知道了", role: .cancel) { }
        }
    }
}

private struct AboutView: View {
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 8) {
                Text("Lunar Client").font(.headline)
                Text("在手表上提问、连续追问和查看对话。聊天历史保存在本机。")
                    .font(.body)
                Text("默认离线演示。可在连接设置中填写自己的 API Key。")
                    .font(.footnote).foregroundStyle(.secondary)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(10)
        }
        .modifier(WatchScreen())
        .navigationTitle("关于")
    }
}
