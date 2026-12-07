# Lunar Client · 手表应用与桌面预览

原生 SwiftUI 项目，包含 iPhone 宿主和单 target 的 watchOS 应用。第一版用于验证「GitHub Actions 或朋友用 Mac 编译 → Windows 使用 WatchBridge 签名安装 → 手表运行」这条路径。

应用默认使用离线演示模式，不发起请求、不需要密钥，也不会产生 API 费用。用户可以手动切换到自备的 OpenAI Chat Completions 兼容接口（例如 DeepSeek），手表会直连配置的服务。WatchBridge 在你的 iPhone / watchOS 组合上的安装兼容性尚需实测。

## 已实现

- 手表：新建独立对话、输入问题、演示/真实 AI 回复、连续追问。
- 会话列表按最近更新排序。点「···」可重命名或删除。
- 历史保存在手表本地 JSON 文件，关闭并重新打开后仍可读取。
- 首页提供 DeepSeek、豆包、ChatGPT 三个模型分组。每个分组下有独立历史，可分别设置 OpenAI Chat Completions 兼容的 API 地址、模型和密钥。密钥存入各组的 Keychain 项。旧版历史与连接设置归到 DeepSeek。
- 在分组的「连接设置」填写密钥，关闭演示模式并保存，即可使用真实接口。豆包默认使用火山方舟地址，模型一栏填写账号中的模型 ID 或接入点 ID。
- 回答支持 Markdown 标题、强调、列表、引用、链接、代码和表格。宽表按行展开，长代码和块公式可横向查看。兼容常见 LaTeX 分式、根式、上下标、希腊字母、科学符号和简单化学式。复杂公式会保留源码。
- 手表页面采用原生导航，背景延伸到屏幕边缘，聊天输入栏固定在底部安全区域。watchOS 26 起支持原生 Liquid Glass 按钮与滚动边缘效果。消息入场遵循系统的「减弱动态效果」设置。
- 可以停止请求并重试。失败时会保留已发送的问题，重试可能产生新的 API 费用。
- 保存失败时不提交界面上的修改；历史文件无法读取时保护原文件，不自动覆盖。
- iPhone：安装宿主与操作说明，不与手表同步记录。

## 在电脑预览（无需部署服务器）

直接打开 `web-preview/index.html`，保留同目录的 `reply-formatting.js`。网页预览支持 Series 11 42 mm 和 46 mm 比例。进入任意模型分组并新建对话，点击「看看排版」查看离线示例。浏览器历史保存在本机浏览器，各组 API Key 保存在当前标签页的会话存储。

网页与手表界面按对应画布比例布局，但它不是 watchOS 模拟器：系统键盘、抬腕/熄屏行为、网络调度、性能和实际安装流程仍需实机验证。网页直接调用自定义 API 受浏览器 CORS 策略限制；若网页报跨域错误，不代表原生手表应用无法请求该 API。

## 使用 GitHub Actions 编译 IPA（Windows 可操作）

无需本地 Mac。仓库内已经包含 `.github/workflows/build-ipa.yml`，在 GitHub 提供的 `macos-15` 环境执行现有打包脚本。它仅编译未签名包，不需要配置 Apple 账号、开发者证书或 GitHub Secrets。安装与续签在本地安装工具中进行。

1. 登录 GitHub，创建一个仓库。如果愿意公开源码，可选择公开仓库：GitHub 官方说明标准托管 runner 对公开仓库免费；私有仓库有套餐额度，超过额度可能产生费用。
2. 解压源码压缩包，将**解压后的文件及目录**上传到仓库根目录；不要只上传源码 ZIP，也不要在外面多套一层项目文件夹。
3. 确认仓库根目录能看到 `WristAI.xcodeproj`、`scripts` 和 `.github/workflows/build-ipa.yml`。`.github` 是目录名的一部分，前面的点不能省略。工作流应提交到仓库默认分支。
4. 点击仓库顶部 **Actions**，如有启用提示则启用。选择左侧 **Build Demo IPA**，点击 **Run workflow**，再确认运行。
5. 等待本次运行完成。成功后打开该次运行详情，在 **Artifacts** 区域下载 **WristAI-Demo-unsigned**。
6. 解压下载的产物包，找到 `WristAI-Demo-unsigned.ipa`，再按下面的 Windows 安装步骤操作。不要将整个产物 ZIP 当成 IPA 交给安装工具。

工作流只在手动点击时运行，产物保留 7 天。构建失败时查看红色步骤，并下载 **WristAI-build-logs**。每次更新本地源码后，需要把更新文件上传至仓库并重新运行；此前生成的 IPA 不包含之后的改动。

如果 Actions 中没有这个工作流，先检查 `.github/workflows/build-ipa.yml` 是否真正上传到了默认分支。网页上传漏掉该目录时，可以在 GitHub 的 **Add file → Create new file** 中填写这个完整路径，再粘贴本地同名文件内容。

GitHub 官方说明：<https://docs.github.com/en/actions/reference/runners/github-hosted-runners>

## 发给 Mac 朋友的操作步骤（另一种方式）

将整个项目文件夹或源码压缩包发给朋友。需要完整 Xcode 和 iOS、watchOS 平台组件；工程最低系统为 iOS 17 / watchOS 10，使用 Xcode 16 或更新版本。真机调试时，应使用支持你设备系统版本的 Xcode。

1. 在 Xcode 中打开 `WristAI.xcodeproj`。首次打开 Xcode 时先完成许可和组件安装。
2. 检查 Xcode → Settings → Locations → Command Line Tools 指向完整 Xcode。
3. 先选 `WristAIWatch` scheme 和已安装的 Apple Watch 模拟器，点击运行，确认聊天流程。
4. 在终端进入项目目录（路径有空格时加引号），执行：

   ```bash
   bash scripts/build-demo.sh
   ```

5. 脚本会先运行会话和存储检查，再构建设备版，并验证宿主内已嵌入手表应用。成功后输出 `build/run.XXXXXX/WristAI-Demo-unsigned.ipa` 的绝对路径。
6. 朋友只需把该 IPA 发给你。此构建过程关闭签名，不需要朋友登录你的 Apple 账号或提供密码。

输出结构必须包含：

```text
Payload/
└── WristAIPhone.app/
    └── Watch/
        └── WristAIWatch.app/
```

这是未签名、真机架构的安装材料，不能点击直接安装，也不要用模拟器的 `.app` 替代。需要由安装工具完成签名。

## Windows 端安装验证

1. 从 WatchBridge 官方仓库的 Releases 获取工具，并按其文档安装运行依赖。
2. 连接已与手表配对的 iPhone，按工具要求完成信任、开发者模式和账号配置。
3. 选择从 GitHub 下载或朋友发来的 `WristAI-Demo-unsigned.ipa`，执行工具的签名和安装流程。
4. 确认 iPhone 宿主和 Watch 应用都安装成功，再在手表上打开「Lunar Client」。

从 0.4.1 开始，构建脚本会检查 IPA 中的 iPhone 和 Watch 真机架构、Mach-O 平台、配对标识和版本。若 iPhone 能打开而手表仍显示「无法安装」，请保留 WatchBridge 中本次手表安装的日志和错误码。Actions 的构建日志对应未签名的 IPA，手表接收的签名和安装结果需查安装日志。

WatchBridge 项目与下载入口：<https://github.com/AdminZachary/WatchBridge>

免费签名通常需要定期续签；以工具实际结果为准。不要把 Apple 账号密码放入源码、聊天或发给朋友。该项目没有安装或运行 WatchBridge，也没有验证你设备上的实际安装结果。

## 手表验收步骤

1. 打开应用并进入一个模型分组。新建对话，点击「看看排版」，检查标题、根式、化学式和单位。
2. 点击「输入问题」，用系统键盘发送自己的问题。下一条演示回复应显示「第 2 轮」。
3. 返回首页并进入另一模型分组，确认历史隔离。新建对话并输入自己的问题，应从「第 1 轮」开始。
4. 完全关闭应用后重新打开，检查两段历史仍在。
5. 点击其中一个对话旁的「···」，确认删除，另一个应保留。
6. 测试长消息滚动与中文输入；演示模式可在断网时运行。

当前提供非流式真实 API 请求、Keychain 密钥存储与离线演示。尚未提供自定义应用图标、流式生成、历史同步或后台持续生成；不要将它作为 App Store 发布包。

## 验证状态

开发环境为 Windows，没有 Xcode / Swift 编译器，因此本地尚未完成本次改动的 Apple SDK 编译、watchOS 模拟器运行或真机安装。旧版 Demo 曾由用户在 GitHub Actions 构建成功，本次新增接口与界面逻辑仍需重新编译。浏览器预览不验证实际 API 的跨域支持或手表后台行为。

网页通过了 Edge 中的 36 项检查，覆盖表盘布局、模型分组、密钥隔离、旧版历史、Markdown、公式、消息动画和模拟 HTTP 响应。可在 Windows 上运行 `powershell -NoProfile -File scripts/check-preview.ps1` 复查。截图输出到 `build/preview-check-*/`。

网页用 CSS 预览手表的导航、聊天气泡、固定输入栏和玻璃效果。画布为 42 mm 的 187 × 223 点与 46 mm 的 208 × 248 点，默认放大到 180%。原生渲染、系统键盘和滚动手感需要在手表上确认。

已经提供针对会话隔离、空白输入、持久化、删除和损坏文件的 Swift 检查，打包脚本会在 Mac 上实际执行；不能将「提供了检查」理解成「已通过检查」。

GitHub Actions 工作流继续保留，运行最新源码会实际执行模型与请求格式检查、Apple SDK 构建。

如果 GitHub 打包失败，请提供 Actions 红色步骤中的错误或 `WristAI-build-logs`；如果朋友打包失败，请发回该次 `build/run.XXXXXX/xcodebuild.log` 中的报错；如果是安装失败，请提供 WatchBridge 版本、iPhone 系统版本和去除账号信息后的错误文本。
