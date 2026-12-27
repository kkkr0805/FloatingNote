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

func selectText(_ target: String, last: Bool = false) {
    let range = (e.string as NSString).range(of: target, options: last ? .backwards : [])
    check(range.location != NSNotFound, "找不到选区")
    e.setSelectedRange(range)
}
func painted(_ layer: PaintLayer) -> [String] {
    e.paint.spans.filter { $0.layer == layer }.map { (e.string as NSString).substring(with: $0.range) }
}

let original = "项目 🗓️\n- [ ] 核对订单总数\n- [ ] 核对订单总数"
set(original)
selectText("订单", last: true)
let kept = e.selectedRange()
e.applyPaint(.ink, .red)
check(e.selectedRange() == kept && saved.last == original && e.currentColors[.ink] == .red, "改色保留选区并保存")
key("z")
check(e.paint.spans.isEmpty, "颜色可以独立撤销")
key("z", [.command,.shift])
check(painted(.ink) == ["订单"], "颜色重做")
e.applyPaint(.marker, .gold)
e.applyPaint(.row, .blue)
check(painted(.row) == ["- [ ] 核对订单总数"] && painted(.marker) == ["订单"], "局部底色和整行共存")
expected(original)
e.applyPaint(.marker, nil)
check(e.currentColors == [.ink: .red, .row: .blue], "清底色不影响字色和整行")
note.action(.bold)
check(painted(.ink) == ["订单"] && e.currentColors[.row] == .blue, "加粗后位置不变")
check(e.textStorage?.attribute(.foregroundColor, at: kept.location, effectiveRange: nil) as? NSColor == .clear, "隐藏星号")
note.action(.bold)
expected(original)
click(e.rows[2])
check(painted(.row) == ["- [x] 核对订单总数"], "待办勾选保留整行高亮")
e.setSelectedRange(NSRange(location: e.string.utf16.count, length: 0))
e.insertNewline(nil)
insert("写总结")
check(e.currentColors.isEmpty && painted(.row).count == 1, "新待办不串色")
e.selectAll(nil)
note.action(.h2)
check(painted(.ink) == ["订单"] && painted(.row) == ["## 核对订单总数"], "多行标题转换")
selectText("订单", last: true)
check(e.currentColors[.ink] == .red, "重复行没有串色")
RunLoop.current.run(until: Date(timeIntervalSinceNow: 0.03))
e.deleteBackward(nil)
check(painted(.ink).isEmpty, "删掉着色文字")
key("z")
check(painted(.ink) == ["订单"], "撤销删除一起恢复颜色")
key("z", [.command,.shift])
check(painted(.ink).isEmpty, "重做删除一起移除颜色")
set("甲乙丙\n第二行\n第三行")
e.setSelectedRange(NSRange(location: 1, length: 0))
e.applyPaint(.ink, .teal)
check(painted(.ink) == ["甲乙丙"], "只放光标为所在行改字色")
selectText("乙")
e.applyPaint(.ink, nil)
check(painted(.ink) == ["甲", "丙"], "部分清除")
selectText("乙丙\n第二行\n")
e.applyPaint(.row, .pink)
check(painted(.row) == ["甲乙丙", "第二行"], "跨行高亮不包含下一行")
e.setSelectedRange(NSRange(location: 0, length: 0))
insert("前一行\n")
check(painted(.row) == ["甲乙丙", "第二行"], "上方插入后跟随")
set("")
e.applyPaint(.marker, .orange)
insert("内容")
check(painted(.marker) == ["内容"], "空白便签先选色再输入")
set("第一行\n" + String(repeating: "自动换行的长待办", count: 8))
e.applyPaint(.row, .gold)
check(e.highlightRect(e.rows[1].range).height > 2 * e.highlightRect(e.rows[0].range).height,
      "整行高亮覆盖所有自动折行")


check(e.highlightRect(e.rows[0].range).maxY < e.highlightRect(e.rows[1].range).minY,
      "相邻高亮行之间保留间隙")
set("# 前言\n# 内容")
selectText("容")
e.applyPaint(.ink, .purple)
RunLoop.current.run(until: Date(timeIntervalSinceNow: 0.03))
e.selectAll(nil)
note.action(.bullet)
expected("- 前言\n- 内容")
key("z")
expected("# 前言\n# 内容")
check(painted(.ink) == ["容"], "撤销等长的标题和列表转换保留颜色")
set("跟进\n跟进\n跟进")
selectText("跟进", last: true)
e.applyPaint(.row, .orange)
e.setSelectedRange(NSRange(location: 0, length: 0))
insert("跟进\n")
check(e.paint.spans.first?.range.location == 9, "插入相同内容，颜色仍然属于最后一行")
set("资料")
e.applyPaint(.marker, .gold)
e.setMarkedText("pin", selectedRange: NSRange(location: 3, length: 0),
                replacementRange: NSRange(location: NSNotFound, length: 0))
e.insertText("拼", replacementRange: NSRange(location: NSNotFound, length: 0))
check(painted(.marker) == ["资料拼"], "输入法确认后底色跟随")
let choices = ColorPicker(hasSelection: true, current: [:]) { layer, color in e.applyPaint(layer, color) }
let swatches = choices.subviews.compactMap { $0 as? NSButton }
check(swatches.count == 27, "每排八种颜色和一个清除按钮")
swatches.first(where: { $0.toolTip == "整行高亮 · 蓝色" })?.performClick(nil)
check(e.currentColors[.row] == .blue, "面板可以应用整行高亮")
swatches.first(where: { $0.toolTip == "清除整行高亮" })?.performClick(nil)
check(e.currentColors == [.marker: .gold], "清除一层不影响另一层")

func finishEvent() { RunLoop.current.run(until: Date(timeIntervalSinceNow: 0.04)) }
set("重点内容")
selectText("重点")
e.applyPaint(.ink, .red)
e.applyPaint(.marker, .gold)
finishEvent()
selectText("内容")
e.deleteBackward(nil)
key("z")
expected("重点内容")
check(painted(.ink) == ["重点"] && painted(.marker) == ["重点"], "撤销删除无色后缀不能串色")
key("z", [.command, .shift])
expected("重点")
set("第一行\n有颜色")
e.applyPaint(.row, .blue)
finishEvent()
e.setSelectedRange(NSRange(location: 0, length: 0))
for c in ["a", "b", "c"] {
    insert(c)
    finishEvent()
}
key("z")
expected("第一行\n有颜色")
check(painted(.row) == ["有颜色"], "连续输入合并撤回，颜色跟随下方行")
key("z", [.command, .shift])
expected("abc第一行\n有颜色")
check(painted(.row) == ["有颜色"], "连续输入重做，颜色跟随下方行")
set("- [ ] ")
e.applyPaint(.row, .green)
for action in [NoteAction.h1, .bullet, .body, .todo] {
    note.action(action)
    check(e.currentColors[.row] == .green, "空白行切换格式保留高亮")
}


let prefs = UserDefaults(suiteName: "FloatingNote.Tests.\(UUID())")!
let sample = NoteController(rect: start, preferences: prefs)
let panel = sample.panel
let view = sample.editor
view.load("- [ ] 便签正文")
view.setSelectedRange(NSRange(location: 6, length: 2))
view.applyPaint(.row, .blue)
view.applyPaint(.ink, .purple)
let originalPaint = view.paint
check(panel.appearance == nil, "默认跟随系统")
sample.setTheme(dark: false)
let themeButton = sample.surface.subviews.compactMap { $0 as? NSButton }
    .first { $0.toolTip == "切换到深色" }
check(themeButton != nil, "浅色便签有切换到深色的按钮")
themeButton?.performClick(nil)
check(sample.surface.isDark && themeButton?.toolTip == "切换到浅色", "月亮切换到深色，按钮更新")
check(NoteController(rect: start, preferences: prefs).surface.isDark, "重开保留深色")
themeButton?.performClick(nil)
let reopened = NoteController(rect: start, preferences: prefs)
check(!reopened.surface.isDark && reopened.panel.appearance != nil, "重开保留手动浅色")
sample.setTheme(dark: nil)
check(NoteController(rect: start, preferences: prefs).panel.appearance == nil, "可恢复跟随系统外观")
check(view.paint == originalPaint && view.selectedRange() == NSRange(location: 6, length: 2),
      "切换外观不改正文颜色和选区")

func dragWindow(_ point: NSPoint, x: CGFloat, y: CGFloat) {
    let origin = panel.convertPoint(toScreen: point)
    func mouse(_ type: NSEvent.EventType, _ amount: CGFloat) {
        let global = NSPoint(x: origin.x + x * amount, y: origin.y + y * amount)
        let event = NSEvent.mouseEvent(
            with: type, location: panel.convertPoint(fromScreen: global), modifierFlags: [],
            timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: panel.windowNumber,
            context: nil, eventNumber: 1, clickCount: 1, pressure: 1)!
        panel.sendEvent(event)
    }
    mouse(.leftMouseDown, 0)
    mouse(.leftMouseDragged, 0.5)
    mouse(.leftMouseDragged, 1)
    mouse(.leftMouseUp, 1)
}

let resizeCases: [(CGFloat, CGFloat, CGFloat, CGFloat)] = [
    (5, 200, 20, 0), (379, 200, -20, 0), (150, 5, 0, 20), (150, 461, 0, -20),
    (6, 6, 20, 20), (378, 6, -20, 20), (6, 460, 20, -20), (378, 460, -20, -20),
]
var remembered = NSRect.zero
sample.onFrame = { remembered = $0 }
for (x, y, dx, dy) in resizeCases {
    panel.setFrame(start, display: false)
    let point = NSPoint(x: x, y: y)
    check(sample.border.edge(at: point) != nil, "边角必须有缩放区域")
    dragWindow(point, x: dx, y: dy)
    let expectedFrame = NSRect(
        x: start.minX + max(dx, 0), y: start.minY + max(dy, 0),
        width: start.width - abs(dx), height: start.height - abs(dy))
    check(panel.frame == expectedFrame, "从 \(point) 调整大小时保持对边不动")
    check(remembered == expectedFrame, "拖动后保存新的位置和大小")
}
panel.setFrame(start, display: false)
dragWindow(NSPoint(x: 370, y: 14), x: -350, y: 400)
let minimum = panel.frame
check(minimum.size == NotePanel.expandedMinimum, "拖住右下角斜线缩到下限")
sample.surface.layoutSubtreeIfNeeded()
for button in sample.surface.subviews.compactMap({ $0 as? NSButton }) where !button.isHidden {
    let center = NSPoint(x: button.frame.midX, y: button.frame.midY)
    check(sample.border.edge(at: sample.border.convert(center, from: sample.surface)) == nil,
          "缩放区不能遮挡 \(button.toolTip ?? "按钮")")
}
check(sample.border.edge(at: NSPoint(x: 100, y: 100)) == nil, "正文仍然可点")
sample.setFolded(true)
check(sample.border.isHidden && remembered.size == minimum.size, "收起不覆盖展开尺寸")
sample.setFolded(false)
check(panel.frame == minimum && !sample.border.isHidden, "展开恢复尺寸和四边缩放")
let screen = NSRect(x: 0, y: 0, width: 1024, height: 768)
let edge: ResizeEdge = [.top, .right]
let big = edge.resize(start, by: NSPoint(x: 2000, y: 2000), minimum: NotePanel.expandedMinimum, screen: screen)
check(big.origin == start.origin && big.maxX == screen.maxX && big.maxY == screen.maxY,
      "放大不超出工作区")
check(view.string == "- [ ] 便签正文" && view.paint == originalPaint, "拖动不改变正文和高亮")
let historyItems = Array(repeating: CompletedItem(title: "待办", context: "记录"), count: 40)
let historyPage = HistoryPage(frame: sample.surface.bounds,
    days: [HistoryDay(key: "2026-12-25", title: "12月25日", items: historyItems)]) {}
sample.display(historyPage)
historyPage.layoutSubtreeIfNeeded()
let historyScroll = historyPage.subviews.compactMap { $0 as? NSScrollView }.first!
let listFrame = sample.border.convert(historyScroll.bounds, from: historyScroll)
check(listFrame.width > 0 && listFrame.height > 0 && listFrame.maxX <= sample.border.bounds.maxX - ResizeEdge.rim
    && listFrame.minY >= ResizeEdge.grip, "完成记录的滚动条和四角缩放区不能重叠")
sample.dismissPage()
check(!sample.scroll.isHidden && !sample.surface.colorAnchor.isHidden, "返回正文时立即恢复编辑和工具")
sample.hide()

check(sample.panel.alphaValue == 1 && !sample.panel.isOpaque, "文字和控件保持不透明")
let glass = sample.panel.contentView as? NSVisualEffectView
check(glass?.blendingMode == .behindWindow && glass?.state == .active, "使用桌面背景模糊")
if !NSWorkspace.shared.accessibilityDisplayShouldReduceTransparency {
    for appearance in [NSAppearance.Name.aqua, .darkAqua] {
        NSAppearance(named: appearance)!.performAsCurrentDrawingAppearance {
            let paper = NoteSurface.paper.usingColorSpace(.sRGB)!
            check(paper.alphaComponent > 0.65 && paper.alphaComponent < 1, "白底和灰底均为半透明")
            if appearance == .darkAqua { check(paper.redComponent > 0.18, "夜间底色使用灰色") }
        }
    }
}
sample.display(historyPage)
sample.surface.layoutSubtreeIfNeeded()
check(sample.scroll.isHidden && sample.surface.subviews.compactMap { $0 as? NSButton }.allSatisfy { $0.isHidden },
      "半透明历史页不透出原文和按钮")
sample.dismissPage()
check(!sample.scroll.isHidden && !sample.surface.colorAnchor.isHidden, "返回正文时立即恢复编辑和工具")
sample.hide()
// 系统接受显示请求后，旧窗口仍可能不在屏幕上。模拟这个状态，不能靠重启应用找回内容。
let recovery = NoteController(rect: start, preferences: prefs)
let host = AppDelegate(directory: FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString),
                       preferences: prefs)
host.note = recovery
let draft = recovery.editor
draft.load("继续写这条待办")
draft.setSelectedRange(NSRange(location: 2, length: 2))
draft.applyPaint(.ink, .teal)
let inkBefore = draft.paint
let selectionBefore = draft.selectedRange()
func waitForDisplay() { RunLoop.current.run(until: Date(timeIntervalSinceNow: 0.35)) }
let stale = recovery.panel
let grip = recovery.border
var inputCount = 0
stale.beforeInput = { inputCount += 1 }
recovery.setTheme(dark: true)
let actualVisibility = recovery.onScreen
let originalEdits = draft.undoManager
recovery.show()
waitForDisplay()
check(recovery.panel === stale && recovery.presented, "窗口服务器正常显示时应复用原窗口")
recovery.hide()
var firstFrame = false
recovery.onScreen = { _ in firstFrame }
recovery.show()
firstFrame = true
waitForDisplay()
check(recovery.panel === stale && recovery.presented, "首帧延迟时不要误换正常窗口")
recovery.onScreen = { $0 !== stale }
check(stale.isVisible && !recovery.presented, "窗口已收到显示请求但桌面上仍不可见")
host.toggle()
waitForDisplay()
check(recovery.panel !== stale && recovery.presented && !stale.isVisible, "快捷键和菜单栏应找回失效的窗口")
check(recovery.panel.contentView?.window === recovery.panel && grip.window === recovery.panel,
      "换窗后仍可调整大小")
check(recovery.editor === draft && draft.window === recovery.panel && draft.string == "继续写这条待办" &&
      draft.paint == inkBefore && draft.selectedRange() == selectionBefore, "保留原编辑器、未保存的内容、颜色和选区")
check(draft.undoManager === originalEdits && draft.undoManager?.canUndo == true, "找回窗口后撤销记录仍可用")
draft.undoManager?.undo()
check(draft.paint.spans.isEmpty, "换窗后可以撤销颜色")
draft.undoManager?.redo()
check(draft.paint == inkBefore, "换窗后可以重做颜色")
recovery.panel.beforeInput?()
check(inputCount == 1 && recovery.surface.isDark, "恢复后保留跨日处理和主题")
let healthy = recovery.panel
host.toggle()
check(!healthy.isVisible, "正常显示时快捷键能隐藏")
host.toggle()
waitForDisplay()
check(healthy.isVisible && recovery.panel === healthy, "正常唤回不替换窗口")
recovery.setFolded(true)
_ = host.applicationShouldHandleReopen(app, hasVisibleWindows: true)
check(!recovery.folded && recovery.panel === healthy && healthy.firstResponder === draft, "桌面重新打开直接展开并可编辑")
recovery.hide()
recovery.onScreen = { $0 !== healthy }
_ = host.applicationShouldHandleReopen(app, hasVisibleWindows: false)
waitForDisplay()
check(recovery.presented && recovery.panel !== healthy && recovery.panel.firstResponder === draft,
      "桌面重新打开隐藏的异常窗口也能直接编辑")
let composing = recovery.panel
draft.setSelectedRange(NSRange(location: draft.string.utf16.count, length: 0))
draft.setMarkedText("pin", selectedRange: NSRange(location: 3, length: 0),
                    replacementRange: NSRange(location: NSNotFound, length: 0))
check(draft.hasMarkedText(), "恢复前正在组字")
recovery.onScreen = { $0 !== composing }
recovery.show()
waitForDisplay()
check(recovery.panel !== composing && recovery.presented && draft.string.hasSuffix("pin"), "组字中也能恢复并保留已输入文字")
let lastPanel = recovery.panel
recovery.onScreen = { _ in false }
recovery.show()
host.toggle()
waitForDisplay()
check(!recovery.panel.isVisible && recovery.panel === lastPanel, "快速隐藏不能被待执行的恢复检查重新打开")
recovery.show()
recovery.panel.performClose(nil)
waitForDisplay()
check(!recovery.panel.isVisible && recovery.panel === lastPanel, "关闭后不能被待执行的恢复检查重新打开")
recovery.onScreen = actualVisibility
print("通过 \(count) 项")
