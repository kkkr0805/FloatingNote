import Foundation

var total = 0
func check(_ ok: Bool, _ label: String) {
    total += 1
    if !ok { fatalError(label) }
}
func date(_ day: String) -> Date {
    let f = DateFormatter()
    f.locale = Locale(identifier: "en_US_POSIX")
    f.dateFormat = "yyyy-MM-dd HH:mm"
    return f.date(from: day)!
}
let end = date("2026-12-31 23:59")
let start = date("2027-01-01 00:00")
let later = date("2027-01-08 09:30")
let folder = URL(fileURLWithPath: FileManager.default.currentDirectoryPath).appendingPathComponent(
    ".build/scratch-\(UUID())")
let store = NoteStore(directory: folder)
_ = try store.read()
try FileManager.default.setAttributes([.modificationDate: end], ofItemAtPath: store.url.path)
let archive = try Archive(store: store, now: end)
let sample =
    "# 计划\n## 客户\n- [x] 报告 🖊️\n- [ ] 未完成\n- [x] 报告 🖊️\n### 沟通\n* [X] 发送总结\n## 生活\n- [x] 订车票\n普通正文\n- 列表"
let left = "# 计划\n## 客户\n- [ ] 未完成\n### 沟通\n## 生活\n普通正文\n- 列表"
_ = try store.write(sample)
try archive.update(sample)
let today = archive.history(now: end)
check(today.count == 1, "当天可看")
check(today.first?.items.count == 4, "重复文字的任务分别记录")
check(today.first?.items[2].context == "计划 / 客户 / 沟通", "三级标题")
check(today.first?.items.last?.context == "计划 / 生活", "上级标题切换后清除旧子级")
let undone = sample.replacingOccurrences(of: "[x]", with: "[ ]").replacingOccurrences(of: "[X]", with: "[ ]")
_ = try store.write(undone)
try archive.update(undone)
check(archive.history(now: end).isEmpty, "取消勾选后移除记录")
_ = try store.write(sample)
try archive.update(sample)
let fresh = try Archive(store: store, now: end)
check(fresh.history(now: end)[0].items == today[0].items, "当天重开")
check(try fresh.rollover(store, now: end) == nil, "当天不移动")
let moved = try fresh.rollover(store, now: start)!
check(store.previous == left, "只移动已完成项")
check(try String(contentsOf: store.url, encoding: .utf8) == left, "落盘内容一致")
check(
    moved.mappedSelection((sample as NSString).range(of: "未完成")) == (left as NSString).range(of: "未完成"),
    "移动后光标不偏")
check(fresh.history(now: start).first?.key == "2026-12-31", "跨年归到完成日")
check(try fresh.rollover(store, now: start) == nil, "重复通知不会再次归档")
let next = left.replacingOccurrences(of: "[ ]", with: "[x]")
_ = try store.write(next)
try fresh.update(next)
let afterSleep = try Archive(store: store, now: later)
try afterSleep.rollover(store, now: later)
try afterSleep.update(store.previous!)
let history = afterSleep.history(now: later)
check(history.map(\.key) == ["2027-01-01", "2026-12-31"], "休眠多日重开仍按完成日")
check(history.map { $0.items.count } == [1, 4], "历史数量一致")
check(!store.previous!.contains("未完成") && store.previous!.contains("普通正文"), "完成后移走并保留正文")
for example in ["- [x] 事项", "- [X] 甲\r\n- [x] 乙\r\n", "* [x] 事项\n"] {
    check(DailyList(example).remaining(in: example).isEmpty, "全完成")
}
let mixed = "标题\r\n- [x] 完成\r\n\r\n- [ ] 保留"
check(DailyList(mixed).remaining(in: mixed) == "标题\r\n\r\n- [ ] 保留", "保留换行格式")
let old = NoteStore(directory: folder.appendingPathComponent("existing"))
_ = try old.read()
_ = try old.write(sample)
try FileManager.default.setAttributes([.modificationDate: end], ofItemAtPath: old.url.path)
let prior = try Archive(store: old, now: later)
try prior.rollover(old, now: later)
check(prior.history(now: later)[0].key == "2026-12-31" && old.previous == left, "旧版首次升级")
let interrupted = NoteStore(directory: folder.appendingPathComponent("interrupted"))
_ = try interrupted.read()
_ = try interrupted.write(sample)
try FileManager.default.setAttributes([.modificationDate: end], ofItemAtPath: interrupted.url.path)
let pending = try Archive(store: interrupted, now: end)
try pending.update(sample)
let movedURL = interrupted.url.appendingPathExtension("moved")
try FileManager.default.moveItem(at: interrupted.url, to: movedURL)
do {
    try pending.rollover(interrupted, now: start)
    fatalError("预期写入出错")
} catch {}
try FileManager.default.moveItem(at: movedURL, to: interrupted.url)
let recovered = try Archive(store: interrupted, now: start)
try recovered.rollover(interrupted, now: start)
check(recovered.history(now: start).first?.items.count == 4 && interrupted.previous == left, "中途退出后不丢不重")
let pendingEdits = NoteStore(directory: folder.appendingPathComponent("edit"))
_ = try pendingEdits.read()
_ = try pendingEdits.write("- [x] 昨天\n- [ ] 今天")
try FileManager.default.setAttributes([.modificationDate: end], ofItemAtPath: pendingEdits.url.path)
let editing = try Archive(store: pendingEdits, now: end)
try editing.update(pendingEdits.previous!)
try editing.rollover(pendingEdits, now: start, edited: "- [x] 昨天\n- [x] 今天")
check(pendingEdits.previous == "- [x] 今天", "跨日提交只移除昨日已完成的任务")
check(editing.history(now: start).map { $0.items[0].title } == ["今天", "昨天"], "跨日写入归属正确")
check(!editing.needsRollover(end), "时钟回拨不提前归档")
let late = NoteStore(directory: folder.appendingPathComponent("late"))
_ = try late.read()
_ = try late.write("- [x] 昨天")
try FileManager.default.setAttributes([.modificationDate: end], ofItemAtPath: late.url.path)
let failing = try Archive(store: late, now: end)
let hold = late.url.appendingPathExtension("hold")
try FileManager.default.moveItem(at: late.url, to: hold)
do {
    try failing.rollover(late, now: start)
    fatalError("应当发生存储错误")
} catch {}
try FileManager.default.moveItem(at: hold, to: late.url)
_ = try late.write("- [x] 昨天\n- [x] 新任务")
let fixed = try Archive(store: late, now: start)
try fixed.rollover(late, now: start)
check(late.previous == "- [x] 新任务" && fixed.history(now: start).count == 2, "中断后新增的任务能保留")
check(KeyCombo.standard.name == "fn + 空格", "默认组合")
check(KeyCombo(code: 49, flags: []).validation != nil, "拒绝普通空格")
check(KeyCombo(code: 17, flags: [.command, .shift]).validation != nil, "保留待办快捷键")

let colorFolder = folder.appendingPathComponent("paint")
let painted = NoteStore(directory: colorFolder)
_ = try painted.read()
let input = "- [x] 一起去开会\n- [ ] 还要做的事\n- [x] 一起去开会"
_ = try painted.write(input)
var palette = PaintSet()
let source = input as NSString
palette.set(.ink, .red, text: source, selection: source.range(of: "开会"))
palette.set(.row, .orange, text: source, selection: source.range(of: "一起", options: .backwards))
palette.set(.marker, .gold, text: source, selection: source.range(of: "要做"))
palette.set(.row, .blue, text: source, selection: source.range(of: "事"))
_ = try painted.write(input, paint: palette)
let reopen = NoteStore(directory: colorFolder)
check(try reopen.read() == input && reopen.paint == palette, "重开保留全部颜色，原文不变")
let log = try Archive(store: reopen, now: end)
try log.update(input, paint: palette)
try log.rollover(reopen, now: start)
let archived = try Archive(store: reopen, now: start).history(now: start)[0].items
check(archived.count == 2 && archived[0].colors?.spans.first?.range == NSRange(location:3,length:2)
      && archived[1].colors?.spans.first?.tone == .orange, "两条同名事项各自带色归档")
let keptText = try reopen.read() as NSString
check(keptText == "- [ ] 还要做的事\n" && reopen.paint.current(in: keptText,
    selection: keptText.range(of: "要做")) == [.row: .blue, .marker: .gold], "保留项颜色跟随到第二天")
_ = try reopen.write(keptText as String, paint: PaintSet())
check(try reopen.read() == keptText as String && reopen.paint.spans.isEmpty, "清除后重开不会复现")
_ = try reopen.write(input, paint: palette)
try "外部编辑".write(to: reopen.url, atomically: true, encoding: .utf8)
check(try reopen.read() == "外部编辑" && reopen.paint.spans.isEmpty, "外部更新不套用旧颜色位置")


// Simulate an unwritable color destination without changing permissions on disk.
let failureFolder = folder.appendingPathComponent("blocked-colors")
let blocked = NoteStore(directory: failureFolder)
_ = try blocked.read()
let badURL = failureFolder.appendingPathComponent("颜色.json")
try FileManager.default.createDirectory(at: badURL, withIntermediateDirectories: true)
for text in [input, input + "\n新增"] {
    do {
        _ = try blocked.write(text, paint: palette)
        fatalError("颜色存储失败应提醒用户")
    } catch {}
    check(try String(contentsOf: blocked.url, encoding: .utf8) == text && blocked.previous == text
          && blocked.unsavedPaint, "颜色不可写时正文正常保存")
}
let files = try FileManager.default.contentsOfDirectory(atPath: failureFolder.path)
check(files.count == 2, "保存失败后的编辑不能被误认作外部修改")
try FileManager.default.moveItem(at: badURL, to: failureFolder.appendingPathComponent("hold"))
_ = try blocked.write(blocked.previous!, paint: palette)
check(!blocked.unsavedPaint, "恢复存储后可以单独补存颜色")
let recoveredColor = NoteStore(directory: failureFolder)
_ = try recoveredColor.read()
check(recoveredColor.paint == palette, "补存后重新打开")
let priorText = recoveredColor.previous!
_ = try recoveredColor.write("新文字", paint: PaintSet())
try priorText.write(to: recoveredColor.url, atomically: true, encoding: .utf8)
_ = try recoveredColor.read()
check(recoveredColor.paint == palette, "两次文件替换之间退出，原正文仍能读到对应颜色")

print("归档与快捷键通过 \(total) 项")
