# 语境词典（ContextDict）

一个 macOS 菜单栏小工具：在网页、代码编辑器、文档里遇到不认识的英文单词、短语或句子，**选中后按 `⌥D`**，立刻在鼠标附近弹出一个小面板，给出：

- **系统词典 · 离线**：macOS 自带英汉词典（含音标与中文释义），完全免费、无需联网、无 API Key 也能用
- **AI 语境解析**：结合选中文字前后的上下文，解释这个词**在当前句子里**到底是什么意思，并给出上下文翻译、常见搭配（代码标识符、技术术语也能解释）
- **上下文摘录**：自动抓取选中处周围的句子，确认 AI 看到的语境是否正确
- **其他**：最近查询历史、一键复制结果、「系统翻译」调用 macOS 内置翻译面板

## 免费翻译 API 调研结论

「结合上下文解释单词含义」不是传统机器翻译 API 能做的事——传统 NMT 只能给你整句译文，不会告诉你为什么这个词在这里是这个意思。所以核心能力选 **免费的大模型 OpenAI 兼容接口**，传统翻译 API 只作备选。

| 方案 | 免费情况（2026-12 调研） | 是否适合本工具 | 说明 |
| --- | --- | --- | --- |
| **CommandCode（GOAT 套餐）** | 已购套餐额度内可用；另有 5 款免费模型 | ✅ 推荐给已购套餐用户 | `https://api.commandcode.ai/provider/v1`（OpenAI 兼容），Key 为 `user_` 开头；免费模型实测（查词整次请求）：`reflection/beam-contributor:free` ≈4~6s（默认）、`stealth/crux-alpha:free` ≈7~8s、`subquadratic/subq-savant-1.4:free` ≈9~13s（限时免费至 12/17）、`stealth/glyph-cluster:free` ≈13s、`recursive/flint-v1.1:free` ≈60s 且偶发空回复（不推荐） |
| **智谱 GLM-4.7-Flash**（免费备选） | **长期免费**，200K 上下文 | ✅ 最佳 | `https://open.bigmodel.cn/api/paas/v4`，模型 `glm-4.7-flash`。中文理解好、速度快。注册需手机号 + 实名认证，在 BigModel 控制台创建 API Key。本工具已对 glm-4 系列自动关闭思考模式以加快查词 |
| **OpenRouter 免费模型** | 带 `:free` 后缀的模型免费（有速率/每日限制） | ✅ | `https://openrouter.ai/api/v1`。注册后按模型页实际可用选择，如 `google/gemma-4-31b-it:free`；部分免费模型强制思考、响应慢 |
| **Google Gemini** | AI Studio 免费额度（有限速） | ✅ | OpenAI 兼容地址 `https://generativelanguage.googleapis.com/v1beta/openai`，模型 ID 随版本变动（如 `gemini-3-flash-preview`），以 AI Studio 当前可用为准 |
| **Groq** | 免费层，无需信用卡，速度快 | ✅ | `https://api.groq.com/openai/v1`，免费模型列表会调整 |
| **DeepSeek** | 非免费，但极便宜 | ✅ | `https://api.deepseek.com/v1`，按量计费 |
| **本机 Ollama** | 完全免费、离线 | ✅ | 选「自定义」，Base URL 填 `http://127.0.0.1:11434/v1`，Key 填任意非空字符串 |
| DeepL API Free | 50 万字符/月 | ⚠️ 仅整句翻译 | 注册通常需要信用卡验证；不能解释语境义 |
| Google Cloud Translation | 每月 50 万字符免费 | ⚠️ 仅整句翻译 | 需 GCP 账号与结算绑定 |
| Azure AI Translator F0 | 200 万字符/月 | ⚠️ 仅整句翻译 | 需 Azure 订阅 |
| MyMemory | 5000 字符/天 | ⚠️ 仅整句翻译 | 匿名免费，质量一般 |
| LibreTranslate | 开源，可自建 | ⚠️ 仅整句翻译 | 公共实例有限流，自建要算力 |
| Apple 系统词典（DictionaryServices） | 完全免费、离线 | ✅ 已内置 | 本工具用它做单词的基础释义 |
| Apple Translation 框架 | 免费、离线语言包 | ✅ 已内置 | 面板底部「系统翻译」按钮，首次使用按提示下载英中语言包 |
| Apple FoundationModels（端侧大模型） | 免费、离线 | ❌ 未集成 | macOS 26+ 且需支持 Apple Intelligence 的设备；本机检测为 `deviceNotEligible` |

> 免费额度、模型名称和限速经常调整，以各服务商官网为准。本工具的 Base URL、模型 ID 都可以在设置里手动修改。

## 构建与安装

只需要 macOS 自带的命令行工具（Swift 编译器），不需要完整 Xcode：

```bash
cd context-dict
./build.sh          # 生成 build/ContextDict.app
./install.sh        # 拷贝到 /Applications 并启动（可选）
```

也可以直接运行 `open build/ContextDict.app`。系统要求：macOS 26 及以上。

## 切换模型

设置页「模型 ID」右侧有「获取模型」按钮：点击会调用当前服务商的 `GET {Base URL}/models` 接口，弹出可搜索的模型列表（CommandCode 会显示 115+ 个模型，免费模型带「免费」标记并排在最前、显示上下文长度；可勾选「仅显示支持 /chat/completions 的模型」），点选即可切换。免费模型会定期更换，随时重新点击「获取模型」即可拿到最新列表。

## 首次使用

1. **授予辅助功能权限**：菜单栏出现书本图标后，第一次按 `⌥D` 会弹出系统授权窗口，点击「打开系统设置」，在 **系统设置 → 隐私与安全性 → 辅助功能** 中打开「ContextDict」（语境词典）的开关，然后回来重新按 `⌥D`。
   - 若列表里已有「ContextDict」且开关已打开、但仍提示未授权（重新编译/替换 App 后会遇到，因为 ad-hoc 签名变化导致系统记录的旧授权失效）：点列表下方「−」移除该条目，再点「+」选择 `/Applications/ContextDict.app` 重新添加并打开开关；或在终端执行 `tccutil reset Accessibility com.yangtao.contextdict` 后重新按 `⌥D`。
   - 建议先用 `./install.sh` 安装到 `/Applications` 再授权，避免移动 App 位置后重新授权。
2. **配置免费 API Key**：点击菜单栏图标 →「设置…」，默认预设为「智谱 GLM-4.7-Flash（长期免费）」，点击「获取免费 API Key →」注册并创建 Key，粘贴后点「测试连接」。
   - API Key 保存在本机 `~/Library/Application Support/ContextDict/secrets.json`（文件权限 600，仅当前用户可读）。
   - 不配置 Key 也能用：系统离线词典 + 面板底部「系统翻译」。
3. **查询**：在浏览器 / VS Code / 文档 / PDF 阅读器中选中英文（单词、短语或整句）→ 按 `⌥D`。
   - 没有选中文本时，会自动查询剪贴板里的文本。
   - `Esc` 或点击面板外部关闭；再次按 `⌥D` 查询新内容。

## 工作原理

1. 全局快捷键由 Carbon `RegisterEventHotKey` 监听（`⌥D`）。
2. 读取选中文本：优先通过 Accessibility API 读取焦点控件的 `AXSelectedText` 与所在文本的 `AXValue` + 选中范围，截取前后约 500 个字符并收窄到句子；对 Chrome / Electron 应用会先请求开启 `AXEnhancedUserInterface` 重试；仍失败时模拟 `⌘C` 读取选中文本（并恢复原剪贴板），再从窗口无障碍树里查找包含选中词的文本节点及其相邻节点作为上下文。
3. 系统词典调用 `DCSCopyTextDefinition` 即时展示离线英汉释义。
4. 组装提示词，通过 OpenAI 兼容的 `/chat/completions` 流式接口请求大模型，把结果按 Markdown 渲染到面板中。
5. 查询记录（最近 200 条）保存在 `~/Library/Application Support/ContextDict/history.json`。

## 项目结构

```
context-dict/
├── build.sh              # 编译 + 打包 .app
├── install.sh            # 安装到 /Applications 并启动
├── Resources/Info.plist  # LSUIElement 菜单栏应用配置
├── Resources/AppIcon.icns        # 应用图标（由 Resources/icon/AppIcon.svg 生成）
├── Resources/icon/build_icon.sh  # 重新生成图标的脚本（Chrome 渲染 SVG + iconutil）
├── Sources/
│   ├── ContextDictApp.swift    # SwiftUI 入口 + 菜单栏菜单
│   ├── AppDelegate.swift       # 启动、快捷键处理、查询流程
│   ├── HotKey.swift            # 全局快捷键
│   ├── SelectionCapture.swift  # 选中文本 + 上下文抓取（AX / 剪贴板兜底）
│   ├── DictionaryService.swift # 系统离线词典
│   ├── LLMService.swift        # OpenAI 兼容流式接口、提示词
│   ├── LookupViewModel.swift   # 查询状态管理
│   ├── PanelController.swift   # 悬浮结果面板
│   ├── PopupView.swift         # 结果面板 UI
│   ├── SettingsView.swift      # 设置窗口
│   ├── SettingsStore.swift     # 设置 + API Key 本地存储
│   ├── HistoryStore.swift      # 历史记录
│   └── Models.swift            # 服务商预设
└── Tests/llm_test.swift  # 流式接口本地 mock 测试脚本
```

## 已知限制与可扩展方向

- 上下文抓取依赖目标应用暴露 Accessibility 信息；个别自绘 UI 或某些网页可能只能拿到剪贴板里的选中词（拿不到上下文），此时 AI 会按常见义项解释并注明未提供上下文。
- 快捷键目前固定为 `⌥D`，可自行改 `AppDelegate.swift` 里的 `kVK_ANSI_D` 重新构建。
- 可在设置里切换服务商/模型，或接入本机 Ollama 实现完全离线。
- 调试参数：`--demo` 展示一次示例弹窗；`--settings-demo` 直接打开设置窗口；环境变量 `CONTEXTDICT_API_KEY` 可临时覆盖 Key（用于测试）。
