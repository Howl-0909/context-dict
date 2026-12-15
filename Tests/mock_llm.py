# 本地 OpenAI 兼容 mock 服务：验证 LLMService.explain / testConnection
# 用法：python3 Tests/mock_llm.py &
import json
from http.server import BaseHTTPRequestHandler, HTTPServer

EXPLANATION = {
    "phonetic": "/ˌaɪdəmˈpoʊtənt/",
    "brief": "adj. 幂等的（重复执行结果不变）",
    "sentence": "Calling this endpoint twice is idempotent.",
    "sentenceTranslation": "多次调用这个端点的结果都是相同的。",
    "contextMeaning": "幂等的",
    "contextExplanation": "在这里指该操作可以安全地重复执行，重试不会产生额外的副作用。",
}

class H(BaseHTTPRequestHandler):
    def log_message(self, *a): pass
    def do_POST(self):
        n = int(self.headers.get('Content-Length', 0))
        raw = self.rfile.read(n)
        try:
            req = json.loads(raw)
        except Exception:
            req = {}
        if not self.path.endswith('/chat/completions'):
            self.send_response(404); self.end_headers(); return
        is_explain = 'JSON' in json.dumps(req.get('messages', []), ensure_ascii=False)
        content = json.dumps(EXPLANATION, ensure_ascii=False) if is_explain else "OK"
        body = json.dumps({"choices": [{"message": {"content": content}}]}, ensure_ascii=False).encode()
        self.send_response(200)
        self.send_header('Content-Type', 'application/json')
        self.send_header('Content-Length', str(len(body)))
        self.end_headers()
        self.wfile.write(body)

HTTPServer(('127.0.0.1', 8765), H).serve_forever()
