import Foundation

/// API Key 存储：保存在 ~/Library/Application Support/ContextDict/secrets.json，
/// 文件权限 600（仅当前用户可读写）。
/// 不使用钥匙串，是因为本应用为 ad-hoc 签名，每次重新编译签名都会变化，
/// 读取旧钥匙串条目会反复弹出系统授权密码框。
enum SecretsStore {
    private static let fileURL: URL = {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("ContextDict", isDirectory: true)
        try? FileManager.default.createDirectory(at: base, withIntermediateDirectories: true)
        return base.appendingPathComponent("secrets.json")
    }()

    static func loadAll() -> [String: String] {
        guard let data = try? Data(contentsOf: fileURL),
              let dict = try? JSONDecoder().decode([String: String].self, from: data) else { return [:] }
        return dict
    }

    static func saveAll(_ dict: [String: String]) {
        guard let data = try? JSONEncoder().encode(dict) else { return }
        try? data.write(to: fileURL, options: .atomic)
        try? FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: fileURL.path)
    }
}

final class SettingsStore: ObservableObject {
    static let shared = SettingsStore()

    private enum Keys {
        static let preset = "cd.preset"
        static let baseURL = "cd.baseURL"
        static let model = "cd.model"
        static let contextRadius = "cd.contextRadius"
    }

    private let defaults = UserDefaults.standard

    @Published var preset: ProviderPreset { didSet { defaults.set(preset.rawValue, forKey: Keys.preset) } }
    @Published var baseURL: String { didSet { defaults.set(baseURL, forKey: Keys.baseURL) } }
    @Published var model: String { didSet { defaults.set(model, forKey: Keys.model) } }
    @Published var contextRadius: Int { didSet { defaults.set(contextRadius, forKey: Keys.contextRadius) } }
    @Published private(set) var keys: [ProviderPreset: String] = [:]

    private init() {
        let savedPreset = defaults.string(forKey: Keys.preset).flatMap(ProviderPreset.init(rawValue:)) ?? .zhipu
        preset = savedPreset
        let savedBase = defaults.string(forKey: Keys.baseURL) ?? savedPreset.defaultBaseURL
        baseURL = savedBase
        let savedModel = defaults.string(forKey: Keys.model) ?? savedPreset.defaultModel
        model = savedModel
        let savedRadius = defaults.integer(forKey: Keys.contextRadius)
        contextRadius = savedRadius > 0 ? savedRadius : 500
        let savedKeys = SecretsStore.loadAll()
        for p in ProviderPreset.allCases {
            keys[p] = savedKeys[p.rawValue] ?? ""
        }
    }

    func apiKey(for p: ProviderPreset) -> String {
        keys[p] ?? ""
    }

    func setAPIKey(_ value: String, for p: ProviderPreset) {
        let cleaned = value.trimmingCharacters(in: .whitespacesAndNewlines)
        keys[p] = cleaned
        var all = SecretsStore.loadAll()
        if cleaned.isEmpty {
            all.removeValue(forKey: p.rawValue)
        } else {
            all[p.rawValue] = cleaned
        }
        SecretsStore.saveAll(all)
    }

    var currentAPIKey: String {
        // 方便自动化测试或高阶用户：环境变量 CONTEXTDICT_API_KEY 优先
        if let envKey = ProcessInfo.processInfo.environment["CONTEXTDICT_API_KEY"], !envKey.isEmpty {
            return envKey
        }
        return apiKey(for: preset)
    }

    /// 切换预设时，把 Base URL / 模型 恢复为该预设的默认值（用户之后仍可手动修改）。
    func applyPreset(_ newPreset: ProviderPreset) {
        // didSet 会自动写入 UserDefaults
        baseURL = newPreset.defaultBaseURL
        model = newPreset.defaultModel
        preset = newPreset
    }
}
