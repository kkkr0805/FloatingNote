"""在全新的 Windows CI 用户下启动解压后的交付程序，检查实际写入内容。"""
import json
import os
from pathlib import Path
import subprocess
import sys
import time
from mcp_test import check, exercise

app = str(Path(sys.argv[1]).resolve())
file = Path(os.environ["LOCALAPPDATA"]) / "FloatingNote" / "note.json"
check(os.environ.get("GITHUB_ACTIONS") == "true" and not file.exists(), "只允许在空白的构建环境验证打包程序")
with subprocess.Popen([app, "mcp"], stdin=subprocess.PIPE, stdout=subprocess.PIPE) as server:
    try:
        expected = exercise(server)
        server.stdin.close()
        check(server.wait(timeout=6) == 0, "服务没有正常退出")
    finally:
        if server.poll() is None:
            server.kill()
subprocess.run([app, "todo", "整理演示"], check=True, timeout=10)
subprocess.run([app], check=True, timeout=10)
data = json.loads(file.read_text(encoding="utf-8-sig"))
rows = data["Rows"]
check([r["Text"] for r in rows] == [*expected[0].splitlines(), expected[1][6:], "整理演示"], "核对聊天写入与命令行追加结果")
check([r["Kind"] for r in rows] == ["body", "body", "todo", "todo"], "助手写入类型错误")
check(not data["Past"], "空白便签不应含历史记录")
print("解压启动、重复打开、助手协议、中文读写验证通过")
