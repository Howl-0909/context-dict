import Foundation
import CoreServices
import NaturalLanguage

struct DictionaryEntry {
    let term: String
    let phonetic: String?
    let body: String
}

/// 调用 macOS 内置系统词典（Dictionary Services），完全离线、免费。
/// 本机装了「简体中文 - 英文」词典时会直接给出带音标的中文释义。
enum DictionaryService {

    static func lookup(_ rawTerm: String) -> DictionaryEntry? {
        let term = sanitize(rawTerm)
        guard !term.isEmpty, term.count <= 80, term.split(separator: " ").count <= 5 else { return nil }

        if let def = define(term) {
            return parse(term: term, raw: def)
        }
        let lower = term.lowercased()
        if lower != term, let def = define(lower) {
            return parse(term: lower, raw: def)
        }
        for lemma in lemmas(of: term) where lemma != term {
            if let def = define(lemma) {
                return parse(term: term, raw: def)
            }
        }
        return nil
    }

    private static func sanitize(_ s: String) -> String {
        var t = s.trimmingCharacters(in: .whitespacesAndNewlines)
        t = t.trimmingCharacters(in: CharacterSet(charactersIn: "\"'“”‘’.,;:!?()[]{}<>《》"))
        return t
    }

    private static func define(_ term: String) -> String? {
        let cf = term as CFString
        let len = (term as NSString).length
        guard let unmanaged = DCSCopyTextDefinition(nil, cf, CFRange(location: 0, length: len)) else { return nil }
        let s = unmanaged.takeRetainedValue() as String
        let trimmed = s.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? nil : trimmed
    }

    private static func lemmas(of term: String) -> [String] {
        var result: [String] = []
        let tagger = NLTagger(tagSchemes: [.lemma])
        tagger.string = term
        tagger.enumerateTags(
            in: term.startIndex..<term.endIndex,
            unit: .word,
            scheme: .lemma,
            options: [.omitWhitespace, .omitPunctuation]
        ) { tag, range in
            if let tag, !tag.rawValue.isEmpty {
                let nsRange = NSRange(range, in: term)
                let ns = term as NSString
                if nsRange.location != NSNotFound {
                    let t = ns.replacingCharacters(in: nsRange, with: tag.rawValue)
                    result.append(t)
                }
                return true
            }
            return true
        }
        return result
    }

    private static func parse(term: String, raw: String) -> DictionaryEntry {
        let parts = raw.components(separatedBy: "|")
        if parts.count >= 3 {
            let phonetic = parts[1].trimmingCharacters(in: .whitespacesAndNewlines)
            let body = parts[2...].joined(separator: "|").trimmingCharacters(in: .whitespacesAndNewlines)
            return DictionaryEntry(term: term, phonetic: phonetic.isEmpty ? nil : phonetic, body: format(body))
        }
        return DictionaryEntry(term: term, phonetic: nil, body: format(raw))
    }

    private static func format(_ body: String) -> String {
        var s = body
        s = s.replacingOccurrences(of: "▸", with: "\n  › ")
        let circled = ["①", "②", "③", "④", "⑤", "⑥", "⑦", "⑧", "⑨", "⑩", "⑪", "⑫"]
        for c in circled {
            s = s.replacingOccurrences(of: " \(c)", with: "\n\(c) ")
        }
        return s.trimmingCharacters(in: .whitespacesAndNewlines)
    }
}
