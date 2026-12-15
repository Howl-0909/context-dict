import Foundation
import Combine

final class LookupViewModel: ObservableObject {
    @Published var term: String = ""
    @Published var context: String?
    @Published var sourceApp: String?
    @Published var dictionary: DictionaryEntry?
    @Published var dictionarySearched: Bool = false
    @Published var explanation: Explanation?
    @Published var llmError: String?
    @Published var isLoading: Bool = false
    @Published var showFullContext: Bool = false
    @Published var showDictionaryExpanded: Bool = false
    @Published var messageTitle: String?
    @Published var messageBody: String?
    @Published var appleTranslationText: String?
    @Published var showAppleTranslation: Bool = false

    private var requestTask: Task<Void, Never>?
    private var generation = 0

    var hasAPIConfig: Bool {
        let s = SettingsStore.shared
        return LLMConfig(baseURL: s.baseURL, model: s.model, apiKey: s.currentAPIKey).isValid
    }

    var isSentenceMode: Bool {
        LLMService.looksLikeSentence(term)
    }

    var displayPhonetic: String? {
        if let p = explanation?.phonetic, !p.isEmpty { return p }
        return dictionary?.phonetic
    }

    func cancel() {
        requestTask?.cancel()
        requestTask = nil
    }

    func resetFields() {
        term = ""
        context = nil
        sourceApp = nil
        dictionary = nil
        dictionarySearched = false
        explanation = nil
        llmError = nil
        isLoading = false
        showFullContext = false
        showDictionaryExpanded = false
        messageTitle = nil
        messageBody = nil
        appleTranslationText = nil
        showAppleTranslation = false
    }

    func showMessage(title: String, body: String) {
        requestTask?.cancel()
        generation += 1
        resetFields()
        messageTitle = title
        messageBody = body
    }

    func lookup(term rawTerm: String, context: String?, sourceApp: String?) {
        requestTask?.cancel()
        generation += 1
        let gen = generation

        let trimmed = rawTerm.trimmingCharacters(in: .whitespacesAndNewlines)
        resetFields()
        term = trimmed
        let trimmedContext = context?.trimmingCharacters(in: .whitespacesAndNewlines)
        let contextValue = (trimmedContext?.isEmpty ?? true) ? nil : trimmedContext
        self.context = contextValue
        self.sourceApp = sourceApp

        dictionarySearched = true
        if !LLMService.looksLikeSentence(trimmed) {
            dictionary = DictionaryService.lookup(trimmed)
        }

        let config = LLMConfig(
            baseURL: SettingsStore.shared.baseURL,
            model: SettingsStore.shared.model,
            apiKey: SettingsStore.shared.currentAPIKey
        )
        guard config.isValid else {
            llmError = LLMError.missingConfig.errorDescription
            isLoading = false
            return
        }

        isLoading = true
        requestTask = Task { [weak self] in
            do {
                let result = try await LLMService.explain(term: trimmed, context: contextValue, config: config)
                await MainActor.run {
                    guard let self, self.generation == gen else { return }
                    self.isLoading = false
                    guard !result.isEmpty else {
                        self.llmError = LLMError.emptyResponse.errorDescription
                        return
                    }
                    self.explanation = result
                    HistoryStore.shared.add(
                        term: trimmed,
                        context: contextValue,
                        sourceApp: sourceApp,
                        answer: result.encoded()
                    )
                }
            } catch {
                if error is CancellationError { return }
                let nsError = error as NSError
                if nsError.domain == NSURLErrorDomain && nsError.code == NSURLErrorCancelled { return }
                await MainActor.run {
                    guard let self, self.generation == gen else { return }
                    self.isLoading = false
                    self.llmError = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
                }
            }
        }
    }

    /// 从历史记录打开：直接展示已缓存的答案，不重新请求。
    func showCached(term: String, context: String?, sourceApp: String?, answer: String) {
        requestTask?.cancel()
        generation += 1
        resetFields()
        self.term = term
        self.context = context
        self.sourceApp = sourceApp
        dictionarySearched = true
        if !LLMService.looksLikeSentence(term) {
            dictionary = DictionaryService.lookup(term)
        }
        if let decoded = Explanation.decode(from: answer) {
            explanation = decoded
        } else if !answer.isEmpty {
            explanation = Explanation.fallback(from: answer)
        }
    }

    func regenerate() {
        guard !term.isEmpty, messageTitle == nil else { return }
        lookup(term: term, context: context, sourceApp: sourceApp)
    }

    var plainTextForCopy: String {
        var parts: [String] = []
        parts.append(term)
        if let exp = explanation {
            var lines: [String] = []
            if !exp.brief.isEmpty { lines.append(exp.brief) }
            if !exp.sentence.isEmpty { lines.append(exp.sentence) }
            if !exp.sentenceTranslation.isEmpty { lines.append(exp.sentenceTranslation) }
            if !exp.contextMeaning.isEmpty { lines.append("语境含义：" + exp.contextMeaning) }
            if !exp.contextExplanation.isEmpty { lines.append(exp.contextExplanation) }
            if !lines.isEmpty { parts.append(lines.joined(separator: "\n")) }
        }
        if let llmError, explanation == nil {
            parts.append("【提示】\n" + llmError)
        }
        if let dictionary {
            parts.append("【系统词典】\n" + dictionary.body)
        }
        if let context, !context.isEmpty, context != term {
            parts.append("【上下文】\n" + context)
        }
        return parts.joined(separator: "\n\n")
    }
}
