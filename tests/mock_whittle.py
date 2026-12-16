#!/usr/bin/env python3
"""Minimal OpenAI-compatible stub of tg_server for cal-handler tests.

GET  /v1/config           -> {}            (handler's "is the server up?" check)
POST /v1/chat/completions -> choices[0].message.content read from $MOCK_REPLY
                            (or $MOCK_REPLY_FALLBACK for a medium-effort retry)

Request bodies are appended to $MOCK_REQUESTS so tests can inspect the prompt.
"""
import http.server
import json
import os
import sys


class Handler(http.server.BaseHTTPRequestHandler):
    def _reply(self, status, body):
        self.send_response(status)
        self.send_header("Content-Type", "application/json")
        self.send_header("Content-Length", str(len(body)))
        self.end_headers()
        self.wfile.write(body)

    def do_GET(self):
        self._reply(200 if self.path == "/v1/config" else 404, b"{}")

    def do_POST(self):
        length = int(self.headers.get("Content-Length") or 0)
        request = self.rfile.read(length)
        with open(os.environ["MOCK_REQUESTS"], "ab") as f:
            f.write(request + b"\n")
        with open(os.environ["MOCK_REPLY"]) as f:
            content = f.read()
        # The handler retries with reasoning_effort=medium when the high-effort
        # call returns nothing; let tests script a different reply for that.
        fallback_path = os.environ.get("MOCK_REPLY_FALLBACK")
        try:
            effort = json.loads(request).get("reasoning_effort")
        except ValueError:
            effort = None
        if effort == "medium" and fallback_path:
            with open(fallback_path) as f:
                fallback = f.read()
            if fallback:
                content = fallback
        body = json.dumps({"choices": [{"message": {"content": content}}]}).encode()
        self._reply(200, body)

    def log_message(self, *_args):
        pass


if __name__ == "__main__":
    port = int(sys.argv[1])
    http.server.HTTPServer(("127.0.0.1", port), Handler).serve_forever()
