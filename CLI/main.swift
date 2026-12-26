import AppKit

struct CommandError: LocalizedError {
    let reason: String
    init(_ reason: String) { self.reason = reason }
    var errorDescription: String? { reason }
}

#if !TESTING
    func connect() throws -> CFMessagePort {
        if let port = CFMessagePortCreateRemote(nil, Append.channel) { return port }
        var capacity: UInt32 = 0
        _ = _NSGetExecutablePath(nil, &capacity)
        var path = [CChar](repeating: 0, count: Int(capacity))
        guard _NSGetExecutablePath(&path, &capacity) == 0 else { throw CommandError("无法定位便签应用。") }
        let command = URL(fileURLWithPath: String(cString: path)).resolvingSymlinksInPath()
        let url = command.deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        guard url.pathExtension == "app",
            Bundle(url: url)?.bundleIdentifier == "io.github.kkkr0805.FloatingNote"
        else {
            throw CommandError("请先打开浮动便签。")
        }
        let options = NSWorkspace.OpenConfiguration()
        options.activates = false
        NSWorkspace.shared.openApplication(at: url, configuration: options, completionHandler: nil)
        // Launch Services can finish before the editor registers the message port.
        let deadline = ProcessInfo.processInfo.systemUptime + 8
        while ProcessInfo.processInfo.systemUptime < deadline {
            if let port = CFMessagePortCreateRemote(nil, Append.channel) { return port }
            RunLoop.current.run(until: Date().addingTimeInterval(0.05))
        }
        throw CommandError("未连接到本机浮动便签，请打开应用后重试。")
    }
#endif

func append(_ request: Append) throws -> String {
    guard let text = request.markdown else {
        throw CommandError("内容不能为空，待办请每次写一行，单次最多 64000 字节。")
    }
    #if TESTING
        guard let path = ProcessInfo.processInfo.environment["NOTE_TEST_LOG"] else {
            throw CommandError("无测试文件")
        }
        let handle = try FileHandle(forWritingTo: URL(fileURLWithPath: path))
        defer { try? handle.close() }
        try handle.seekToEnd()
        try handle.write(contentsOf: JSONEncoder().encode(text) + Data([10]))
    #else
        let port = try connect()
        var result: Unmanaged<CFData>?
        let code = CFMessagePortSendRequest(
            port, 1, try JSONEncoder().encode(request) as CFData, 2, 5,
            CFRunLoopMode.defaultMode.rawValue, &result)
        guard code == kCFMessagePortSuccess, let answer = result?.takeRetainedValue(),
            let response = String(data: answer as Data, encoding: .utf8)
        else {
            throw CommandError("未收到保存确认，请先查看便签，避免重复写入。")
        }
        if response != "ok" { throw CommandError(response) }
    #endif
    return request.todo ? "已添加到浮动便签的待办。" : "已写入浮动便签。"
}

typealias JSON = [String: Any]
func tool(_ name: String, _ description: String) -> JSON {
    [
        "name": name, "description": description,
        "inputSchema": [
            "type": "object", "properties": ["text": ["type": "string", "minLength": 1]],
            "required": ["text"], "additionalProperties": false,
        ] as JSON,
    ]
}
let tools = [
    tool("add_note", "用户明确要求记在 Mac 浮动便签时，追加一段笔记，可含 Markdown。只传要记录的正文。"),
    tool("add_todo", "用户明确要求在 Mac 浮动便签添加待办时，追加一条未完成任务。只传单行文字，无需勾选符号。"),
]
func reply(_ line: String) -> JSON? {
    var id: Any = NSNull()
    func error(_ code: Int, _ message: String) -> JSON {
        ["jsonrpc": "2.0", "id": id, "error": ["code": code, "message": message] as JSON]
    }
    guard let object = try? JSONSerialization.jsonObject(with: Data(line.utf8), options: .fragmentsAllowed)
    else { return error(-32700, "Parse error") }
    guard let request = object as? JSON, request["jsonrpc"] as? String == "2.0",
        let method = request["method"] as? String
    else { return error(-32600, "Invalid request") }
    guard let requestID = request["id"] else { return nil }
    guard
        requestID is String
            || (requestID is NSNumber && CFGetTypeID(requestID as CFTypeRef) != CFBooleanGetTypeID())
    else { return error(-32600, "Invalid id") }
    id = requestID
    let params = request["params"] as? JSON
    let result: JSON
    switch method {
    case "initialize":
        let requested = params?["protocolVersion"] as? String ?? ""
        let supported = ["2024-11-05", "2025-03-26", "2025-06-18", "2025-11-25"]
        result = [
            "protocolVersion": supported.contains(requested) ? requested : "2025-06-18",
            "capabilities": ["tools": ["listChanged": false]],
            "serverInfo": ["name": "floating-note", "version": "1.1.0"],
        ]
    case "ping": result = [:]
    case "tools/list": result = ["tools": tools]
    case "tools/call":
        guard let name = params?["name"] as? String, ["add_note", "add_todo"].contains(name),
            let args = params?["arguments"] as? JSON, let text = args["text"] as? String, args.count == 1
        else { return error(-32602, "需要 add_note 或 add_todo 和一个 text 字符串") }
        do {
            let answer = try append(Append(text: text, todo: name == "add_todo"))
            result = ["content": [["type": "text", "text": answer]], "isError": false]
        } catch {
            result = ["content": [["type": "text", "text": error.localizedDescription]], "isError": true]
        }
    default: return error(-32601, "Method not found")
    }
    return ["jsonrpc": "2.0", "id": id, "result": result]
}
let args = Array(CommandLine.arguments.dropFirst())
if args == ["mcp"] {
    while let line = readLine() {
        autoreleasepool {
            guard let object = reply(line), var data = try? JSONSerialization.data(withJSONObject: object)
            else { return }
            data.append(10)
            FileHandle.standardOutput.write(data)
        }
    }
} else if let command = args.first, ["note", "todo"].contains(command), args.count > 1 {
    do {
        print(try append(Append(text: args.dropFirst().joined(separator: " "), todo: command == "todo")))
    } catch {
        FileHandle.standardError.write(Data((error.localizedDescription + "\n").utf8))
        exit(1)
    }
} else {
    print("floating-note note \"笔记内容\"\nfloating-note todo \"待办事项\"\nfloating-note mcp")
    if !args.isEmpty && args != ["--help"] { exit(2) }
}
