import Foundation

enum LLMError: LocalizedError {
    case missingConfig
    case invalidURL
    case http(Int, String)
    case emptyResponse
    case noModels

    var errorDescription: String? {
        switch self {
        case .missingConfig:
            return "尚未配置 API Key。请点击右上角齿轮进入设置，填入可用服务的 API Key。"
        case .invalidURL:
            return "API 地址格式不正确，请检查设置中的 Base URL。"
        case .http(let code, let body):
            let brief = body.count > 300 ? String(body.prefix(300)) + "…" : body
            let hint: String
            switch code {
            case 401, 403: hint = "（API Key 无效或无权限）"
            case 429: hint = "（服务商限流/资源紧张，例如智谱 1305「访问量过大」，或免费额度已用完；可稍后重试或改用其它服务商）"
            case 404: hint = "（接口地址或模型 ID 可能不正确）"
            default: hint = ""
            }
            return "请求失败（HTTP \(code)）\(hint)：\(brief)"
        case .emptyResponse:
            return "模型没有返回内容。"
        case .noModels:
            return "服务商的 /models 接口没有返回任何模型。"
        }
    }
}

struct LLMConfig {
    var baseURL: String
    var model: String
    var apiKey: String

    var isValid: Bool {
        !baseURL.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            && !model.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            && !apiKey.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }
}

struct LLMMessage: Codable {
    let role: String
    let content: String
}

/// 精简后的查询结果：只保留当前语境下最核心的信息，降低阅读负担。
struct Explanation: Codable, Equatable {
    var phonetic: String?
    /// 词性 + 核心中文释义，如 "adj. 独立的，自主的"
    var brief: String
    /// 最能体现用法的英文例句（优先取自上下文）
    var sentence: String
    var sentenceTranslation: String
    /// 当前语境下的简明含义
    var contextMeaning: String
    /// 1~2 句解释，说明它在这里具体指什么
    var contextExplanation: String

    var isEmpty: Bool {
        brief.isEmpty && sentence.isEmpty && sentenceTranslation.isEmpty
            && contextMeaning.isEmpty && contextExplanation.isEmpty
    }

    static func fallback(from raw: String) -> Explanation {
        Explanation(
            phonetic: nil,
            brief: "",
            sentence: "",
            sentenceTranslation: "",
            contextMeaning: "",
            contextExplanation: raw.trimmingCharacters(in: .whitespacesAndNewlines)
        )
    }

    func encoded() -> String {
        if let data = try? JSONEncoder().encode(self), let s = String(data: data, encoding: .utf8) {
            return s
        }
        return contextExplanation
    }

    static func decode(from saved: String) -> Explanation? {
        let trimmed = saved.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.hasPrefix("{"), let data = trimmed.data(using: .utf8) else { return nil }
        return try? JSONDecoder().decode(Explanation.self, from: data)
    }
}

/// 服务商 /models 接口返回的模型条目（OpenAI 兼容格式）。
struct RemoteModel: Decodable, Identifiable, Equatable {
    let id: String
    let name: String?
    let contextLength: Int?
    let supportedEndpoints: [String]?

    enum CodingKeys: String, CodingKey {
        case id, name
        case contextLength = "context_length"
        case supportedEndpoints = "supported_endpoints"
    }

    var isFree: Bool { id.contains(":free") }

    /// 没有声明 supported_endpoints 时默认认为支持（通用 OpenAI 兼容服务）。
    var isChatCompletions: Bool {
        guard let eps = supportedEndpoints, !eps.isEmpty else { return true }
        return eps.contains("/chat/completions")
    }

    var contextLabel: String? {
        guard let c = contextLength, c > 0 else { return nil }
        if c >= 1_000_000 {
            let m = Double(c) / 1_000_000.0
            if abs(m - m.rounded()) < 0.06 { return "\(Int(m.rounded()))M" }
            return String(format: "%.1fM", m)
        }
        if c >= 1000 { return "\(c / 1000)K" }
        return "\(c)"
    }
}

private struct ModelsResponse: Decodable {
    let data: [RemoteModel]?
}

private struct ExplanationDTO: Decodable {
    let phonetic: String?
    let brief: String?
    let sentence: String?
    let sentenceTranslation: String?
    let contextMeaning: String?
    let contextExplanation: String?
}

private struct APIErrorBody: Decodable {
    let message: String?
}

private struct ChatResponse: Decodable {
    struct Choice: Decodable {
        struct Message: Decodable {
            let content: String?
        }
        let message: Message?
    }
    struct ErrorBody: Decodable {
        let message: String?
    }
    let choices: [Choice]?
    let error: ErrorBody?
}

enum LLMService {

    /// 选中内容是否更像句子/段落（而不是单词或短语）。
    static func looksLikeSentence(_ text: String) -> Bool {
        let t = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if t.isEmpty { return false }
        if t.contains("\n") { return true }
        let words = t.split(whereSeparator: { $0 == " " || $0 == "\t" || $0 == "\u{3000}" }).count
        if words > 6 { return true }
        if t.count > 60 { return true }
        if let last = t.last, ".!?".contains(last), words > 2 { return true }
        return false
    }

    // MARK: - 提示词

    static func buildExplanationMessages(term: String, context: String?) -> [LLMMessage] {
        let system = """
        你是帮助中文读者理解英文的助手。回答必须极简直观：只解释当前语境下最核心的一个意思，不要列举多个义项，不要写词源、记忆法、大量搭配或客套话。
        """
        let ctx = context?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let trimmedTerm = term.trimmingCharacters(in: .whitespacesAndNewlines)

        if looksLikeSentence(trimmedTerm) {
            var user = """
            用户选中了一段英文：
            \"\"\"
            \(trimmedTerm)
            \"\"\"
            """
            if !ctx.isEmpty, ctx != trimmedTerm {
                user += "\n\n它所在的更大范围上下文：\n\"\"\"\n\(ctx)\n\"\"\""
            }
            user += """


            请只输出一个 JSON 对象（不要 Markdown 代码块、不要任何额外文字），字段如下：
            {
              "phonetic": "",
              "brief": "整段内容的核心意思，一句话，不超过 16 个字",
              "sentence": "用户选中的英文原文（尽量原样照抄）",
              "sentenceTranslation": "整段内容的自然中文翻译",
              "contextMeaning": "重点词汇：中文含义（不超过 20 个字，如：select：从列表中选中）",
              "contextExplanation": "用 1~2 句话、不超过 60 字说明这段话在做什么或最容易卡住的地方"
            }
            """
            return [LLMMessage(role: "system", content: system), LLMMessage(role: "user", content: user)]
        }

        let contextPart: String
        if !ctx.isEmpty {
            contextPart = "上下文：\n\"\"\"\n\(ctx)\n\"\"\""
        } else {
            contextPart = "上下文：（未提供，请按最常见用法给一个最典型的意思）"
        }

        let user = """
        查询词：「\(trimmedTerm)」
        \(contextPart)

        请只输出一个 JSON 对象（不要 Markdown 代码块、不要任何额外文字），字段如下：
        {
          "phonetic": "该词的音标（没有把握可留空字符串）",
          "brief": "词性 + 该词在当前语境下最核心的中文释义，不超过 14 个字，例如：adj. 独立的，自主的",
          "sentence": "包含该词、最能体现当前用法的英文句子；优先直接取上下文中的那一句并尽量原样保留",
          "sentenceTranslation": "sentence 的自然中文翻译",
          "contextMeaning": "该词在当前语境中的简明中文含义，不超过 16 个字",
          "contextExplanation": "用 1~2 句话、不超过 60 字说明它在这里具体指什么，不要列举其他义项"
        }
        """
        return [LLMMessage(role: "system", content: system), LLMMessage(role: "user", content: user)]
    }

    // MARK: - 请求

    private static func endpoint(for config: LLMConfig) -> URL? {
        let base = config.baseURL
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        return URL(string: base + "/chat/completions")
    }

    private static func makeRequest(endpoint: URL, config: LLMConfig, body: [String: Any]) throws -> URLRequest {
        var request = URLRequest(url: endpoint)
        request.httpMethod = "POST"
        request.timeoutInterval = 60
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue("Bearer \(config.apiKey.trimmingCharacters(in: .whitespacesAndNewlines))", forHTTPHeaderField: "Authorization")
        if endpoint.absoluteString.contains("openrouter.ai") {
            request.setValue("https://github.com/yangtao/context-dict", forHTTPHeaderField: "HTTP-Referer")
            request.setValue("ContextDict", forHTTPHeaderField: "X-Title")
        }
        request.httpBody = try JSONSerialization.data(withJSONObject: body)
        return request
    }

    private static func applyExtraBody(_ body: inout [String: Any], url: URL, model: String) {
        // 智谱 GLM-4.7 系列默认开启思考模式；查词需要快而直接，显式关闭。
        // （GLM-5.x 强制思考，传 disabled 会报错，因此只对 glm-4 系列设置。）
        let name = model.lowercased()
        if url.absoluteString.contains("bigmodel.cn"), name.hasPrefix("glm-4") {
            body["thinking"] = ["type": "disabled"]
        }
    }

    private static func complete(
        messages: [LLMMessage],
        config: LLMConfig,
        maxTokens: Int,
        temperature: Double
    ) async throws -> String {
        guard config.isValid else { throw LLMError.missingConfig }
        guard let url = endpoint(for: config) else { throw LLMError.invalidURL }
        let model = config.model.trimmingCharacters(in: .whitespacesAndNewlines)
        var body: [String: Any] = [
            "model": model,
            "messages": messages.map { ["role": $0.role, "content": $0.content] },
            "stream": false,
            "temperature": temperature,
            "max_tokens": maxTokens
        ]
        applyExtraBody(&body, url: url, model: model)
        let request = try makeRequest(endpoint: url, config: config, body: body)

        let (data, response) = try await URLSession.shared.data(for: request)
        guard let http = response as? HTTPURLResponse else { throw LLMError.emptyResponse }
        if http.statusCode >= 400 {
            var message = String(data: data, encoding: .utf8) ?? ""
            if let err = try? JSONDecoder().decode(APIErrorBody.self, from: data), let m = err.message, !m.isEmpty {
                message = m
            }
            throw LLMError.http(http.statusCode, message)
        }
        if let decoded = try? JSONDecoder().decode(ChatResponse.self, from: data) {
            if let message = decoded.error?.message, !message.isEmpty {
                throw LLMError.http(http.statusCode, message)
            }
            if let content = decoded.choices?.first?.message?.content,
               !content.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                return content
            }
        }
        throw LLMError.emptyResponse
    }

    /// 询问模型并解析为精简的 Explanation。
    static func explain(term: String, context: String?, config: LLMConfig) async throws -> Explanation {
        let messages = buildExplanationMessages(term: term, context: context)
        let content = try await complete(messages: messages, config: config, maxTokens: 1024, temperature: 0.2)
        return parseExplanation(from: content)
    }

    static func parseExplanation(from raw: String) -> Explanation {
        var text = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if text.hasPrefix("```") {
            if let firstNewline = text.firstIndex(of: "\n") {
                text = String(text[text.index(after: firstNewline)...])
            }
            if text.hasSuffix("```") {
                text = String(text.dropLast(3))
            }
            text = text.trimmingCharacters(in: .whitespacesAndNewlines)
        }
        if let start = text.firstIndex(of: "{"), let end = text.lastIndex(of: "}"), start < end {
            let json = String(text[start...end])
            if let data = json.data(using: .utf8),
               let dto = try? JSONDecoder().decode(ExplanationDTO.self, from: data) {
                return Explanation(
                    phonetic: clean(dto.phonetic),
                    brief: clean(dto.brief) ?? "",
                    sentence: clean(dto.sentence) ?? "",
                    sentenceTranslation: clean(dto.sentenceTranslation) ?? "",
                    contextMeaning: clean(dto.contextMeaning) ?? "",
                    contextExplanation: clean(dto.contextExplanation) ?? ""
                )
            }
        }
        return Explanation.fallback(from: raw)
    }

    private static func clean(_ s: String?) -> String? {
        guard let t = s?.trimmingCharacters(in: .whitespacesAndNewlines), !t.isEmpty else { return nil }
        return t
    }

    /// 调用服务商的 /models 接口获取所有可用模型。
    static func fetchModels(baseURL: String, apiKey: String) async throws -> [RemoteModel] {
        let base = baseURL
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        guard !base.isEmpty, let url = URL(string: base + "/models") else { throw LLMError.invalidURL }
        var request = URLRequest(url: url)
        request.httpMethod = "GET"
        request.timeoutInterval = 20
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        let key = apiKey.trimmingCharacters(in: .whitespacesAndNewlines)
        if !key.isEmpty {
            request.setValue("Bearer \(key)", forHTTPHeaderField: "Authorization")
        }
        if url.absoluteString.contains("openrouter.ai") {
            request.setValue("https://github.com/yangtao/context-dict", forHTTPHeaderField: "HTTP-Referer")
            request.setValue("ContextDict", forHTTPHeaderField: "X-Title")
        }
        let (data, response) = try await URLSession.shared.data(for: request)
        guard let http = response as? HTTPURLResponse else { throw LLMError.emptyResponse }
        if http.statusCode >= 400 {
            var message = String(data: data, encoding: .utf8) ?? ""
            if let err = try? JSONDecoder().decode(APIErrorBody.self, from: data), let m = err.message, !m.isEmpty {
                message = m
            }
            throw LLMError.http(http.statusCode, message)
        }
        guard let decoded = try? JSONDecoder().decode(ModelsResponse.self, from: data),
              let list = decoded.data, !list.isEmpty else {
            throw LLMError.noModels
        }
        return list
    }

    /// 设置页「测试连接」：发一条极短的请求验证配置。
    static func testConnection(config: LLMConfig) async throws -> String {
        let reply = try await complete(
            messages: [LLMMessage(role: "user", content: "只回复两个大写字母：OK")],
            config: config,
            maxTokens: 256,
            temperature: 0
        )
        return reply.trimmingCharacters(in: .whitespacesAndNewlines)
    }
}
