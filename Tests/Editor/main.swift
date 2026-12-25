import AppKit

let app = NSApplication.shared
app.setActivationPolicy(.accessory)
var count = 0
func check(_ condition: Bool, _ cause: String, _ line: Int = #line) {
    count += 1
    if !condition {
        print("FAIL \(line) \(cause)")
        fflush(stdout)
        exit(1)
    }
}
let start = NSRect(x: 170, y: 200, width: 384, height: 466)
let note = NoteController(rect: start)
let e = note.editor
func set(_ value: String) {
    e.load(value)
    e.setSelectedRange(NSRange(location: value.utf16.count, length: 0))
}
func expected(_ value: String, _ line: Int = #line) {
    check(e.string == value, "期望 [\(value)] 实际 [\(e.string)]", line)
}
func insert(_ value: String) { e.insertText(value, replacementRange: e.selectedRange()) }
func key(_ key: String, _ flags: NSEvent.ModifierFlags = .command) {
    RunLoop.current.run(until: Date(timeIntervalSinceNow: 0.03))
    let k = NSEvent.keyEvent(
        with: .keyDown, location: .zero, modifierFlags: flags, timestamp: 0,
        windowNumber: note.panel.windowNumber, context: nil, characters: key,
        charactersIgnoringModifiers: key, isARepeat: false, keyCode: 0)!
    check(note.panel.performKeyEquivalent(with: k), "未识别按键 " + key)
}
func click(_ row: Line) {
    let rect = e.box(for: row)
    let point = e.convert(NSPoint(x: rect.midX, y: rect.midY), to: nil)
    let ev = NSEvent.mouseEvent(
        with: .leftMouseDown, location: point, modifierFlags: [], timestamp: 0,
        windowNumber: note.panel.windowNumber, context: nil, eventNumber: 1, clickCount: 1, pressure: 1)!
    e.mouseDown(with: ev)
}
set("")
note.panel.makeFirstResponder(e)
insert("项目 👩🏽‍💻")
for (i, action) in [NoteAction.h1, .h2, .h3].enumerated() {
    note.action(action)
    expected(String(repeating: "#", count: i + 1) + " 项目 👩🏽‍💻")
    check(e.selectedRange().location == e.string.utf16.count, "光标偏移")
}
e.insertNewline(nil)
insert("新项目")
expected("### 项目 👩🏽‍💻\n新项目")
note.action(.todo)
expected("### 项目 👩🏽‍💻\n- [ ] 新项目")
check(e.totals == (0, 1), "进度")
click(e.rows[1])
expected("### 项目 👩🏽‍💻\n- [x] 新项目")
check(e.totals == (1, 1), "已勾选")
e.insertNewline(nil)
insert("对齐")
expected("### 项目 👩🏽‍💻\n- [x] 新项目\n- [ ] 对齐")
e.insertNewline(nil)
e.insertNewline(nil)
expected("### 项目 👩🏽‍💻\n- [x] 新项目\n- [ ] 对齐\n")
set("这是一行")
e.selectAll(nil)
note.action(.bold)
expected("**这是一行**")
note.action(.bold)
expected("这是一行")
set("合作🤝\n跟进\n结束")
e.selectAll(nil)
note.action(.todo)
expected("- [ ] 合作🤝\n- [ ] 跟进\n- [ ] 结束")
note.action(.todo)
expected("合作🤝\n跟进\n结束")
set("## ")
e.deleteBackward(nil)
expected("")
set(" - [x] 非任务\n- [X] 甲\n* [ ] 乙\n- 第三项")
check(e.totals == (1, 2), "大小写识别")
set("加粗")
e.setSelectedRange(NSRange(location: 0, length: 0))
note.action(.bold)
insert("你好")
expected("**你好**加粗")
set("")
note.action(.todo)
insert("去开会")
expected("- [ ] 去开会")
key("\r")
expected("- [x] 去开会")
key("z")
expected("- [ ] 去开会")
key("z", [.command, .shift])
expected("- [x] 去开会")
set("示例")
key("2")
expected("## 示例")
key("0")
expected("示例")
key("t", [.shift, .command])
expected("- [ ] 示例")
set("")
insert("## ")
var saved: [String] = []
e.onWrite = { saved.append($0) }
e.setMarkedText(
    "pin", selectedRange: NSRange(location: 3, length: 0),
    replacementRange: NSRange(location: NSNotFound, length: 0))
check(e.hasMarkedText(), "中文组字")
check(saved.isEmpty, "组字过程写入磁盘")
e.insertText("拼", replacementRange: NSRange(location: NSNotFound, length: 0))
expected("## 拼")
check(saved.last == "## 拼", "中文输入未保存")
let before = note.panel.frame
note.setFolded(true)
check(note.panel.frame.size == NSSize(width: 236, height: 46), "未收起")
note.setFolded(false)
check(note.panel.frame == before, "折叠位置恢复")
set(String(repeating: "- [x] 测试内容\n", count: 120))
check(e.totals == (120, 120), "长文本")
check(
    note.panel.collectionBehavior.contains([.canJoinAllSpaces, .canJoinAllApplications, .fullScreenAuxiliary])
        && !note.panel.hidesOnDeactivate && note.panel.level == .floating, "浮动属性")
set("**甲** 和 **乙**")
e.selectAll(nil)
note.action(.bold)
expected("甲 和 乙")
set("**甲** 和 **乙**")
e.setSelectedRange(NSRange(location: 10, length: 0))
note.action(.bold)
expected("**甲** 和 乙")
set("**标题**")
e.setSelectedRange(NSRange(location: 3, length: 0))
note.action(.bold)
expected("标题")
check(e.selectedRange().location == 1, "加粗切换光标")
set("- [ ] 做周报")
e.moveToBeginningOfLine(nil)
check(e.selectedRange().location == 6, "移到行首不进入勾选符号，实际位置为 \(e.selectedRange())")
e.moveLeft(nil)
check(e.selectedRange().location == 6, "左移不会拆掉待办")
set("### 项目")
e.moveToBeginningOfLine(nil)
insert("新")
expected("### 新项目")
set("**标题**")
e.moveLeft(nil)
check(e.selectedRange().location == 4, "加粗的结尾不会拆分")
set("- [ ] 清单\n- [x] 内容")
e.moveToBeginningOfLine(nil)
e.moveLeft(nil)
check(e.selectedRange().location == 8, "跨行移动")
let folder = URL(fileURLWithPath: FileManager.default.currentDirectoryPath).appendingPathComponent(
    ".build/test-\(UUID().uuidString)")
let store = NoteStore(directory: folder)
check(try! store.read() == "", "初次空白")
check(try! !store.write("一"), "首次写入")
try! "外部内容".write(to: store.url, atomically: true, encoding: .utf8)
check(try! store.write("二"), "发现外部变化")
check(try! String(contentsOf: store.url, encoding: .utf8) == "二", "本次内容")
let backups = try! FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil).filter
{ $0.lastPathComponent.contains("外部修改") }
check(backups.count == 1, "外部版本数量")
check(try! String(contentsOf: backups[0], encoding: .utf8) == "外部内容", "外部版本保留")
print("通过 \(count) 项")
