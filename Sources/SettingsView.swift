import SwiftUI
import AppKit

enum ConnectionTestStatus: Equatable {
    case idle
    case testing
    case success(String)
    case failure(String)
}

final class SettingsViewState: ObservableObject {
    @Published var testStatus: ConnectionTestStatus = .idle
    @Published var permissionTick = 0
    @Published var models: [RemoteModel] = []
    @Published var isLoadingModels = false
    @Published var modelFetchError: String?
    @Published var showModelPicker = false
    @Published var modelSearch = ""
    @Published var onlyChatCompletions = true
}

struct SettingsView: View {
    @ObservedObject var store = SettingsStore.shared
    @StateObject private var state = SettingsViewState()

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                header
                providerSection
                keySection
                usageSection
            }
            .padding(22)
        }
        .frame(width: 580, height: 640)
        .onChange(of: store.baseURL) { _, _ in state.testStatus = .idle }
        .onChange(of: store.model) { _, _ in state.testStatus = .idle }
        .onChange(of: store.preset) { _, _ in state.testStatus = .idle }
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text("语境词典 · 设置").font(.system(size: 20, weight: .bold))
            Text("在网页、代码或文档中选中英文，按 ⌥D 即可查看词典释义与 AI 上下文解析。")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
    }

    // MARK: - Provider

    private var providerSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("AI 服务商").font(.headline)
            HStack(alignment: .firstTextBaseline, spacing: 10) {
                Text("预设").font(.caption).foregroundStyle(.secondary).frame(width: 78, alignment: .trailing)
                Picker("预设", selection: Binding(
                    get: { store.preset },
                    set: { newValue in store.applyPreset(newValue) }
                )) {
                    ForEach(ProviderPreset.allCases) { p in
                        Text(p.displayName).tag(p)
                    }
                }
                .labelsHidden()
                .pickerStyle(.menu)
            }
            Text(store.preset.note)
                .font(.caption)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.leading, 88)

            labeledField("Base URL", text: $store.baseURL, placeholder: "https://...")
            modelField
            if let err = state.modelFetchError {
                Text(err)
                    .font(.caption)
                    .foregroundStyle(.orange)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.leading, 88)
            }
        }
    }

    private var modelField: some View {
        HStack(alignment: .firstTextBaseline, spacing: 10) {
            Text("模型 ID").font(.caption).foregroundStyle(.secondary).frame(width: 78, alignment: .trailing)
            TextField("模型 ID", text: $store.model)
                .textFieldStyle(.roundedBorder)
                .font(.system(size: 12, design: .monospaced))
            Button(action: fetchModels) {
                if state.isLoadingModels {
                    HStack(spacing: 4) {
                        ProgressView().controlSize(.mini)
                        Text("获取中…")
                    }
                } else {
                    Label("获取模型", systemImage: "arrow.down.circle")
                }
            }
            .controlSize(.small)
            .disabled(state.isLoadingModels)
            .help("调用服务商的 /models 接口获取可用模型列表")
            .popover(isPresented: $state.showModelPicker, arrowEdge: .bottom) {
                modelPickerPopover
            }
        }
    }

    private var filteredModels: [RemoteModel] {
        let q = state.modelSearch.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        return state.models.filter { m in
            if state.onlyChatCompletions && !m.isChatCompletions { return false }
            if q.isEmpty { return true }
            return m.id.lowercased().contains(q) || (m.name ?? "").lowercased().contains(q)
        }
    }

    private var modelPickerPopover: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                Image(systemName: "magnifyingglass")
                    .font(.system(size: 12))
                    .foregroundStyle(.secondary)
                TextField("搜索模型 ID 或名称", text: $state.modelSearch)
                    .textFieldStyle(.plain)
                    .font(.system(size: 12))
                if !state.modelSearch.isEmpty {
                    Button {
                        state.modelSearch = ""
                    } label: {
                        Image(systemName: "xmark.circle.fill").font(.system(size: 12))
                    }
                    .buttonStyle(.plain)
                    .foregroundStyle(.secondary)
                }
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 6)
            .background(Color.primary.opacity(0.06), in: RoundedRectangle(cornerRadius: 6, style: .continuous))

            HStack {
                Toggle("仅显示支持 /chat/completions 的模型", isOn: $state.onlyChatCompletions)
                    .toggleStyle(.checkbox)
                    .controlSize(.small)
                Spacer()
                Text("\(filteredModels.count) / \(state.models.count)")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }

            Divider()

            if filteredModels.isEmpty {
                Text("没有匹配的模型")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, alignment: .center)
                    .padding(.vertical, 28)
            } else {
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 2) {
                        ForEach(filteredModels) { m in
                            modelRow(m)
                        }
                    }
                }
                .frame(maxHeight: 320)
            }

            Text("列表来自服务商 /models 接口；免费模型会定期更换，可随时重新点击「获取模型」。")
                .font(.caption2)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(12)
        .frame(width: 470)
    }

    private func modelRow(_ m: RemoteModel) -> some View {
        let isSelected = m.id == store.model
        return Button {
            store.model = m.id
            state.showModelPicker = false
            state.testStatus = .idle
        } label: {
            HStack(spacing: 6) {
                VStack(alignment: .leading, spacing: 1) {
                    HStack(spacing: 5) {
                        Text(m.id)
                            .font(.system(size: 12, design: .monospaced))
                            .lineLimit(1)
                        if m.isFree {
                            Text("免费")
                                .font(.system(size: 9, weight: .bold))
                                .padding(.horizontal, 4)
                                .padding(.vertical, 1)
                                .background(Color.green.opacity(0.2), in: Capsule())
                                .foregroundStyle(.green)
                        }
                    }
                    if let name = m.name, !name.isEmpty, name != m.id {
                        Text(name)
                            .font(.system(size: 10.5))
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }
                }
                Spacer(minLength: 4)
                if let ctx = m.contextLabel {
                    Text(ctx)
                        .font(.system(size: 10, design: .monospaced))
                        .foregroundStyle(.secondary)
                }
                if isSelected {
                    Image(systemName: "checkmark")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(Color.accentColor)
                }
            }
            .padding(.vertical, 5)
            .padding(.horizontal, 6)
            .frame(maxWidth: .infinity, alignment: .leading)
            .contentShape(Rectangle())
            .background(
                isSelected ? Color.accentColor.opacity(0.12) : Color.clear,
                in: RoundedRectangle(cornerRadius: 5, style: .continuous)
            )
        }
        .buttonStyle(.plain)
    }

    private func fetchModels() {
        state.isLoadingModels = true
        state.modelFetchError = nil
        let baseURL = store.baseURL
        let apiKey = store.apiKey(for: store.preset)
        Task {
            do {
                let models = try await LLMService.fetchModels(baseURL: baseURL, apiKey: apiKey)
                await MainActor.run {
                    state.isLoadingModels = false
                    state.models = models.sorted { a, b in
                        if a.isFree != b.isFree { return a.isFree }
                        return a.id.localizedCaseInsensitiveCompare(b.id) == .orderedAscending
                    }
                    state.modelSearch = ""
                    state.onlyChatCompletions = models.contains { $0.supportedEndpoints != nil }
                    state.showModelPicker = true
                }
            } catch {
                await MainActor.run {
                    state.isLoadingModels = false
                    state.modelFetchError = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
                }
            }
        }
    }

    private func labeledField(_ label: String, text: Binding<String>, placeholder: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 10) {
            Text(label).font(.caption).foregroundStyle(.secondary).frame(width: 78, alignment: .trailing)
            TextField(placeholder, text: text)
                .textFieldStyle(.roundedBorder)
                .font(.system(size: 12, design: .monospaced))
        }
    }

    // MARK: - Key

    private var keySection: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("API Key").font(.headline)
            HStack(alignment: .firstTextBaseline, spacing: 10) {
                Text("Key").font(.caption).foregroundStyle(.secondary).frame(width: 78, alignment: .trailing)
                SecureField("粘贴你的 API Key", text: Binding(
                    get: { store.apiKey(for: store.preset) },
                    set: { store.setAPIKey($0, for: store.preset) }
                ))
                .textFieldStyle(.roundedBorder)
                .font(.system(size: 12, design: .monospaced))
            }
            HStack {
                if let urlString = store.preset.keyURL, let url = URL(string: urlString) {
                    Link(store.preset.keyLinkTitle, destination: url).font(.caption)
                }
                Spacer()
                Button(action: runTest) {
                    if state.testStatus == .testing {
                        HStack(spacing: 6) {
                            ProgressView().controlSize(.small)
                            Text("测试中…")
                        }
                    } else {
                        Text("测试连接")
                    }
                }
                .disabled(state.testStatus == .testing)
            }
            .padding(.leading, 88)
            HStack {
                switch state.testStatus {
                case .idle, .testing:
                    EmptyView()
                case .success(let msg):
                    Text("✓ 连接成功：\(msg)")
                        .font(.caption)
                        .foregroundStyle(.green)
                        .textSelection(.enabled)
                case .failure(let msg):
                    Text("✗ \(msg)")
                        .font(.caption)
                        .foregroundStyle(.orange)
                        .textSelection(.enabled)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .padding(.leading, 88)
            .frame(maxWidth: .infinity, alignment: .leading)

            Text("API Key 只保存在本机（~/Library/Application Support/ContextDict/secrets.json，权限 600）。各服务商的免费额度、模型可用性会变动，请以官方页面为准。")
                .font(.caption2)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.leading, 88)
        }
    }

    private func runTest() {
        state.testStatus = .testing
        let config = LLMConfig(
            baseURL: store.baseURL,
            model: store.model,
            apiKey: store.apiKey(for: store.preset)
        )
        Task {
            do {
                let reply = try await LLMService.testConnection(config: config)
                await MainActor.run { state.testStatus = .success(reply.isEmpty ? "OK" : reply) }
            } catch {
                await MainActor.run {
                    let msg = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
                    state.testStatus = .failure(msg)
                }
            }
        }
    }

    // MARK: - Usage / permissions

    private var usageSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("使用方式与权限").font(.headline)
            VStack(alignment: .leading, spacing: 7) {
                row("⌥D", "在任意 App 中选中英文单词、短语或句子后，按 Option + D 查询。首次使用会弹出系统授权窗口，按提示在辅助功能中打开「ContextDict」的开关")
                row("上下文", "应用会读取选中文字前后的一段内容，交给 AI 判断它在当前语境中的含义")
                row("兜底", "未配置 API Key 时仍可使用系统离线词典；也可点「系统翻译」调用 macOS 内置翻译")
                row("菜单栏", "点击菜单栏图标可查询剪贴板、查看最近查询或打开设置")
            }

            Divider().padding(.vertical, 2)

            HStack(spacing: 10) {
                Text("上下文范围").font(.caption).foregroundStyle(.secondary).frame(width: 78, alignment: .trailing)
                Slider(
                    value: Binding(
                        get: { Double(store.contextRadius) },
                        set: { store.contextRadius = Int($0.rounded()) }
                    ),
                    in: 200...1200,
                    step: 100
                )
                Text("\(store.contextRadius) 字符")
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(.secondary)
                    .frame(width: 64, alignment: .trailing)
            }

            HStack(spacing: 10) {
                Spacer().frame(width: 88)
                Text(permissionDescription)
                    .font(.caption)
                    .foregroundStyle(AXIsProcessTrusted() ? .green : .orange)
                Spacer()
                Button("在访达中显示") {
                    NSWorkspace.shared.activateFileViewerSelecting([Bundle.main.bundleURL])
                }
                Button("打开辅助功能设置") { openAccessibilitySettings() }
                Button("重新授权") {
                    requestAccessibilityPermission()
                    state.permissionTick += 1
                }
            }
            .controlSize(.small)
        }
        .id(state.permissionTick)
    }

    private var permissionDescription: String {
        AXIsProcessTrusted()
            ? "辅助功能权限：已授权 ✓"
            : "辅助功能权限：未授权。请到 系统设置 → 隐私与安全性 → 辅助功能，找到「ContextDict」（语境词典）并打开开关。若列表里已有且开关已打开但仍提示未授权（重新安装后常见），请点列表下方「−」移除该条目，再点「+」选择 /Applications/ContextDict.app 重新添加并打开开关。"
    }

    private func row(_ key: String, _ desc: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 10) {
            Text(key)
                .font(.system(size: 12, weight: .semibold, design: .monospaced))
                .frame(width: 78, alignment: .trailing)
            Text(desc)
                .font(.caption)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
    }
}

@MainActor
final class SettingsWindowController: NSObject, NSWindowDelegate {
    static let shared = SettingsWindowController()
    private var window: NSWindow?

    func show() {
        if window == nil {
            let w = NSWindow(
                contentRect: NSRect(x: 0, y: 0, width: 580, height: 640),
                styleMask: [.titled, .closable, .miniaturizable],
                backing: .buffered,
                defer: false
            )
            w.title = "语境词典 · 设置"
            w.isReleasedWhenClosed = false
            w.delegate = self
            w.center()
            w.contentView = NSHostingView(rootView: SettingsView())
            window = w
        }
        NSApp.activate(ignoringOtherApps: true)
        window?.makeKeyAndOrderFront(nil)
        window?.orderFrontRegardless()
    }

    func windowWillClose(_ notification: Notification) {
        // 保持窗口实例以便下次直接复用
    }
}
