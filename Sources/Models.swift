import Foundation

// MARK: - AI 服务商预设（均为 OpenAI 兼容的 Chat Completions 接口）

enum ProviderPreset: String, CaseIterable, Identifiable, Codable {
    case commandcode
    case zhipu
    case openrouter
    case gemini
    case groq
    case deepseek
    case custom

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .commandcode: return "CommandCode（GOAT 套餐）"
        case .zhipu: return "智谱 GLM-4.7-Flash（长期免费）"
        case .openrouter: return "OpenRouter（免费模型）"
        case .gemini: return "Google Gemini（免费额度）"
        case .groq: return "Groq（免费额度）"
        case .deepseek: return "DeepSeek（付费 · 很便宜）"
        case .custom: return "自定义（OpenAI 兼容接口）"
        }
    }

    var defaultBaseURL: String {
        switch self {
        case .commandcode: return "https://api.commandcode.ai/provider/v1"
        case .zhipu: return "https://open.bigmodel.cn/api/paas/v4"
        case .openrouter: return "https://openrouter.ai/api/v1"
        case .gemini: return "https://generativelanguage.googleapis.com/v1beta/openai"
        case .groq: return "https://api.groq.com/openai/v1"
        case .deepseek: return "https://api.deepseek.com/v1"
        case .custom: return ""
        }
    }

    var defaultModel: String {
        switch self {
        case .commandcode: return "reflection/beam-contributor:free"
        case .zhipu: return "glm-4.7-flash"
        case .openrouter: return "google/gemma-4-31b-it:free"
        case .gemini: return "gemini-3-flash-preview"
        case .groq: return "llama-3.3-70b-versatile"
        case .deepseek: return "deepseek-chat"
        case .custom: return ""
        }
    }

    var keyLinkTitle: String {
        switch self {
        case .zhipu: return "获取免费 API Key →"
        case .commandcode: return "打开 CommandCode 网站 →"
        default: return "获取 API Key →"
        }
    }

    var keyURL: String? {
        switch self {
        case .commandcode: return "https://commandcode.ai/"
        case .zhipu: return "https://open.bigmodel.cn/usercenter/apikeys"
        case .openrouter: return "https://openrouter.ai/settings/keys"
        case .gemini: return "https://aistudio.google.com/apikey"
        case .groq: return "https://console.groq.com/keys"
        case .deepseek: return "https://platform.deepseek.com/api_keys"
        case .custom: return nil
        }
    }

    var note: String {
        switch self {
        case .commandcode:
            return "使用你已购买的 CommandCode 套餐额度。Base URL 为 https://api.commandcode.ai/provider/v1，Key 填 CommandCode 的 user_ 开头密钥。GOAT 套餐的免费模型（实测查词延迟）：reflection/beam-contributor:free（Beam 1.0 Contributor，最快约 4~6 秒，默认推荐）、stealth/crux-alpha:free（Crux Alpha，约 6~8 秒）、subquadratic/subq-savant-1.4:free（SubQ Savant 1.4，约 9~13 秒，限时免费至 12/17）、stealth/glyph-cluster:free（Glyph Cluster，约 13 秒）、recursive/flint-v1.1:free（Flint 1.1，约 60 秒且偶发空回复，不推荐）。全部支持 /chat/completions 的模型见 https://api.commandcode.ai/provider/v1/models 。"
        case .zhipu:
            return "推荐。GLM-4.7-Flash 长期免费，中文理解好，200K 上下文，注册并在 BigModel 控制台创建 API Key 即可使用（需实名认证）。"
        case .openrouter:
            return "一个 Key 可调多家模型。模型 ID 需带 :free 后缀才是免费模型（可在 openrouter.ai/models 筛选 Free）；部分免费模型强制开启思考，响应会慢一些，可换成不思考的模型。"
        case .gemini:
            return "Google AI Studio 提供免费额度，OpenAI 兼容地址为 .../v1beta/openai。模型 ID 以 AI Studio 当前可用为准，可手动修改。"
        case .groq:
            return "Groq 提供免费层（无需信用卡），推理速度快，但免费模型列表和限额会调整，可在控制台查看当前模型 ID。"
        case .deepseek:
            return "DeepSeek 按量付费（非常便宜，适合高频使用），不是免费额度；新用户可能有赠送额度。"
        case .custom:
            return "任意兼容 OpenAI /chat/completions 的接口（如本机 Ollama：http://127.0.0.1:11434/v1，模型如 qwen2.5:7b，Key 可填任意非空字符串）。"
        }
    }
}
