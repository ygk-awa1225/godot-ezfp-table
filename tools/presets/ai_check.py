#!/usr/bin/env python3
"""预设：启动本地 OpenAI 兼容 mock 服务，运行 Godot AI 链路探针 tools/presets/godot/probe_ai.gd。

用法: tools/pf ai   （由 tools/pf 传入 Godot 命令）
"""
import json
import os
import sys
import threading
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer

sys.path.insert(0, os.path.dirname(__file__))
from run_probe import run_process  # noqa: E402


class MockHandler(BaseHTTPRequestHandler):
    def log_message(self, fmt, *args):
        pass

    def _send(self, code: int, obj: dict) -> None:
        data = json.dumps(obj, ensure_ascii=False).encode("utf-8")
        self.send_response(code)
        self.send_header("Content-Type", "application/json")
        self.send_header("Content-Length", str(len(data)))
        self.end_headers()
        self.wfile.write(data)

    def do_GET(self):
        if "/models" in self.path:
            self._send(200, {"object": "list", "data": [{"id": "mock-model", "object": "model"}]})
        else:
            self._send(404, {"error": {"message": "not found"}})

    def do_POST(self):
        length = int(self.headers.get("Content-Length", "0"))
        raw = self.rfile.read(length)
        try:
            body = json.loads(raw.decode("utf-8"))
        except Exception:
            self._send(400, {"error": {"message": "invalid json"}})
            return
        auth = self.headers.get("Authorization", "")
        if "unauthorized" in auth:
            self._send(401, {"error": {"message": "Invalid API key (mock)"}})
            return
        msgs = body.get("messages", [])
        if msgs and str(msgs[-1].get("role", "")) == "tool":
            content = "已完成工具调用，AI 链路正常。"
            tool_calls = None
        elif body.get("tools"):
            content = None
            tool_calls = [{
                "id": "call_probe_1", "type": "function",
                "function": {"name": "list_dir", "arguments": '{"path":"res://","depth":1}'},
            }]
        else:
            content = "AI 链路正常。"
            tool_calls = None
        msg = {"role": "assistant", "content": content}
        if tool_calls:
            msg["tool_calls"] = tool_calls
        self._send(200, {
            "id": "chatcmpl-mock", "object": "chat.completion", "model": "mock-model",
            "choices": [{"index": 0, "message": msg, "finish_reason": "tool_calls" if tool_calls else "stop"}],
            "usage": {"prompt_tokens": 120, "completion_tokens": 30, "total_tokens": 150},
        })


def main() -> int:
    cmd = sys.argv[1:]
    if not cmd:
        sys.exit("缺少 Godot 命令")
    server = ThreadingHTTPServer(("127.0.0.1", 0), MockHandler)
    port = server.server_address[1]
    threading.Thread(target=server.serve_forever, daemon=True).start()
    print("[pf] AI mock 服务已启动：http://127.0.0.1:%d/v1" % port)
    env = os.environ.copy()
    env["PF_AI_MOCK_URL"] = "http://127.0.0.1:%d/v1" % port
    os.environ["PF_AI_MOCK_URL"] = env["PF_AI_MOCK_URL"]
    captured = []
    try:
        rc = run_process(cmd, "[ai] ALL DONE", "probe ai", 120.0, captured)
    finally:
        server.shutdown()
        server.server_close()
    fails = [l.strip() for l in captured if "[ai] FAIL" in l]
    if fails:
        print("[pf] AI 检查发现 %d 项异常" % len(fails), file=sys.stderr)
        return 1
    return rc


if __name__ == "__main__":
    raise SystemExit(main())
