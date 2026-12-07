import SwiftUI

@main
struct WristAIPhoneApp: App {
    var body: some Scene {
        WindowGroup {
            NavigationStack {
                ScrollView {
                    VStack(alignment: .leading, spacing: 24) {
                        Image(systemName: "applewatch")
                            .font(.system(size: 64))
                            .foregroundStyle(.mint)
                        VStack(alignment: .leading, spacing: 8) {
                            Text("Lunar Client").font(.largeTitle.bold())
                            Text("先让 AI 的入口出现在手腕上。")
                                .foregroundStyle(.secondary)
                        }
                        GroupBox("AI 手表应用") {
                            VStack(alignment: .leading, spacing: 12) {
                                Label("手表端输入与 AI 对话", systemImage: "bubble.left.and.bubble.right")
                                Label("DeepSeek、豆包和 ChatGPT 分组", systemImage: "square.stack")
                                Label("每组独立设置 API 和密钥", systemImage: "key.horizontal")
                            }
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(.vertical, 6)
                        }
                        VStack(alignment: .leading, spacing: 12) {
                            Text("开始使用").font(.headline)
                            Text("打开手表上的「Lunar Client」，选择模型分组，再新建对话。点击「看看排版」可预览公式和 Markdown。")
                            Text("如果手表上找不到应用，请在 WatchBridge 中确认手表应用安装步骤是否成功；也可查看 iPhone 的 Watch App 中是否有待安装项目。")
                                .foregroundStyle(.secondary)
                        }
                        Text("此 iPhone 应用用于承载 watchOS 应用，不同步聊天记录。默认是离线演示；切换真实接口后，聊天历史与 API 密钥分别保存在 Apple Watch 本机。")
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                    }
                    .padding(24)
                }
                .navigationTitle("Lunar Client")
                .navigationBarTitleDisplayMode(.inline)
            }
            .tint(.mint)
        }
    }
}
