// 本地测试：
// 1) python3 Tests/mock_llm.py &
// 2) swiftc -parse-as-library -swift-version 5 Sources/LLMService.swift Tests/llm_test.swift -o /tmp/llm_test && /tmp/llm_test
import Foundation

@main
struct LLMTest {
    static func main() async {
        let config = LLMConfig(baseURL: "http://127.0.0.1:8765/v1", model: "mock-model", apiKey: "test-key")
        do {
            let reply = try await LLMService.testConnection(config: config)
            print("testConnection:", reply)
        } catch {
            print("testConnection error:", error.localizedDescription)
        }
        do {
            let exp = try await LLMService.explain(term: "idempotent", context: "Calling this endpoint twice is idempotent.", config: config)
            print("brief:", exp.brief)
            print("contextMeaning:", exp.contextMeaning)
            print("contextExplanation:", exp.contextExplanation)
            print("ok:", exp.brief.contains("幂等") && !exp.isEmpty)
            print("roundtrip:", Explanation.decode(from: exp.encoded()) == exp)
        } catch {
            print("explain error:", error.localizedDescription)
        }
        // 解析带 Markdown 代码块的返回
        let fenced = "```json\n{\"brief\":\"adj. 独立的\",\"sentence\":\"A standalone program.\",\"sentenceTranslation\":\"独立程序。\",\"contextMeaning\":\"独立的\",\"contextExplanation\":\"指不依赖其他组件。\"}\n```"
        let parsed = LLMService.parseExplanation(from: fenced)
        print("fenced parse ok:", parsed.brief == "adj. 独立的" && parsed.contextMeaning == "独立的")
    }
}
