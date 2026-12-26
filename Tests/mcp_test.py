"""黑盒测试。仅传入使用隔离假后端的 stdio 服务命令，不要连接个人便签。"""

import json
import os
from pathlib import Path
import plistlib
import select
import subprocess
import sys
import tempfile
import time


def check(condition, message):
    if not condition:
        raise AssertionError(message)


def exercise(server):
    pending = bytearray()
    sequence = 0

    def send(message):
        line = json.dumps(message, ensure_ascii=False) if isinstance(message, dict) else message
        server.stdin.write((line + "\n").encode("utf-8"))
        server.stdin.flush()

    def receive():
        deadline = time.monotonic() + 5
        while b"\n" not in pending:
            if os.name != "nt":  # Windows 的 select 不支持管道，外层测试进程设超时。
                ready, _, _ = select.select([server.stdout], [], [], max(0, deadline - time.monotonic()))
                check(ready, "等待 MCP 应答超时")
            data = os.read(server.stdout.fileno(), 65536)
            check(data, "服务在应答前退出")
            pending.extend(data)
        line, _, rest = pending.partition(b"\n")
        pending[:] = rest
        message = json.loads(line)
        check(isinstance(message, dict) and message.get("jsonrpc") == "2.0", "需要 JSON-RPC 2.0 应答")
        check(("error" in message) != ("result" in message), "应答必须且只能包含 error 或 result")
        return message

    def request(method, params):
        nonlocal sequence
        sequence += 1
        send({"jsonrpc": "2.0", "id": sequence, "method": method, "params": params})
        reply = receive()
        check(reply.get("id") == sequence, f"{method} 请求编号错位，检查通知是否被错误应答")
        return reply

    def call(name, arguments):
        return request("tools/call", {"name": name, "arguments": arguments})

    hello = request("initialize", {
        "protocolVersion": "2025-06-18",
        "clientInfo": {"name": "floating-note-test", "version": "1.0"},
        "capabilities": {},
    })["result"]
    with (Path(__file__).resolve().parent.parent / "Resources/Info.plist").open("rb") as info:
        version = plistlib.load(info)["CFBundleShortVersionString"]
    check(hello["serverInfo"]["version"] == version, "助手服务与应用版本不一致，请同时更新")
    check(hello["protocolVersion"] == "2025-06-18", "协议版本不匹配")
    check("tools" in hello["capabilities"], "服务未声明工具能力")
    send({"jsonrpc": "2.0", "method": "notifications/initialized"})

    tools = request("tools/list", {})["result"]["tools"]
    check(sorted(t["name"] for t in tools) == ["add_note", "add_todo"], "仅应提供追加笔记和待办")
    for tool in tools:
        schema = tool["inputSchema"]
        check(schema["type"] == "object" and schema["required"] == ["text"], "工具必须要求 text")
        check(schema["properties"]["text"]["type"] == "string", "text 必须声明为字符串")

    note = "项目计划\n先整理材料 📌"
    todo = "核对本周数据"
    for name, text in [("add_note", note), ("add_todo", todo)]:
        result = call(name, {"text": text})["result"]
        check(not result.get("isError", False), f"{name} 拒绝了合法输入")
        first = result["content"][0]
        check(first["type"] == "text" and first["text"].strip(), f"{name} 未返回文本回执")
        if name == "add_todo":
            check("先整理材料" not in json.dumps(result, ensure_ascii=False), "回执泄露了此前的笔记")

    invalid = [
        ("add_note", {"text": " \t\n"}),
        ("add_todo", {"text": "  "}),
        ("add_todo", {"text": "第一项\n第二项"}),
        ("add_todo", {"text": "第一项\r第二项"}),
        ("add_note", {}),
        ("add_todo", {}),
        ("add_note", {"text": 123}),
        ("unknown_tool", {"text": "不能写入"}),
    ]
    for name, arguments in invalid:
        reply = call(name, arguments)
        rejected = reply.get("result", {}).get("isError") is True
        if "error" in reply:
            rejected = reply["error"]["code"] in (-32602, -32601)
        check(rejected, f"无效请求未被正确拒绝：{name} {arguments!r}")

    check(request("test/unknown", {})["error"]["code"] == -32601, "未知方法应返回 -32601")
    send('{"jsonrpc":"2.0","method":"tools/call",')
    malformed = receive()
    check(malformed["id"] is None and malformed["error"]["code"] == -32700, "损坏的 JSON 应返回解析错误")
    send({"jsonrpc": "2.0", "method": "tools/call",
          "params": {"name": "add_todo", "arguments": {"text": "无编号时不应写入"}}})
    after = request("tools/list", {})["result"]["tools"]
    check(sorted(t["name"] for t in after) == ["add_note", "add_todo"], "错误后工具列表应保持可用")
    return [note, "- [ ] " + todo]


def main():
    if not sys.argv[1:]:
        raise SystemExit("请提供连接隔离假后端的 MCP 服务命令及其参数")
    with tempfile.NamedTemporaryFile(prefix="floating-note-test-") as log:
        env = dict(os.environ, NOTE_TEST_LOG=os.path.abspath(log.name))
        with subprocess.Popen(sys.argv[1:], env=env, stdin=subprocess.PIPE, stdout=subprocess.PIPE) as server:
            try:
                expected = exercise(server)
                server.stdin.close()
                check(server.wait(timeout=5) == 0, "服务没有正常退出")
            finally:
                if server.poll() is None:
                    server.kill()
        with open(log.name, encoding="utf-8") as written:
            actual = [json.loads(line) for line in written]
        check(actual == expected, "写入记录必须恰好包含笔记和待办各一条，内容及先后顺序均需一致")
    print("MCP 握手、工具列表、合法写入和无效输入检查通过")


if __name__ == "__main__":
    main()
