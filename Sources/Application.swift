import AppKit

final class AppDelegate: NSObject, NSApplicationDelegate {
    let preferences: UserDefaults
    let store: NoteStore
    private(set) var archive: Archive?
    var item: NSStatusItem!
    var shortcut: Shortcut!
    var note: NoteController!
    private var receiver: Receiver?
    var loaded = false
    private var updating = false
    var now: () -> Date = Date.init

    init(directory: URL, preferences: UserDefaults = .standard) {
        self.preferences = preferences
        store = NoteStore(directory: directory)
        super.init()
    }
    static var currentScreen: NSScreen? {
        NSScreen.screens.first(where: { $0.frame.contains(NSEvent.mouseLocation) }) ?? NSScreen.main
    }
    func applicationDidFinishLaunching(_ notification: Notification) {
        let f = Self.currentScreen?.visibleFrame ?? NSRect(x: 0, y: 0, width: 1024, height: 768)
        var frame = NSRect(x: f.maxX - 412, y: f.maxY - 500, width: 384, height: 466)
        if let last = preferences.string(forKey: "noteFrame") {
            let saved = NSRectFromString(last)
            let minimum = NotePanel.expandedMinimum
            if saved.width >= minimum.width && saved.height >= minimum.height { frame = saved }
        }
        let bounds =
            NSScreen.screens.first { $0.frame.contains(NSPoint(x: frame.midX, y: frame.midY)) }?.visibleFrame
            ?? f
        note = NoteController(rect: NoteController.fit(frame, in: bounds), preferences: preferences)
        note.onFrame = { [weak self] in self?.preferences.set(NSStringFromRect($0), forKey: "noteFrame") }
        note.onMenu = { [weak self] in
            guard let self else { return }
            let anchor = self.note.surface.menuAnchor
            self.menu().popUp(positioning: nil, at: NSPoint(x: 0, y: -3), in: anchor)
        }
        note.onHistory = { [weak self] in self?.showHistory() }
        note.onQuit = { NSApp.terminate(nil) }
        note.editor.onWrite = { [weak self] in self?.save($0) }
        note.panel.beforeInput = { [weak self] in self?.checkDay() }
        shortcut = Shortcut(preferences: preferences) { [weak self] in
            guard let self else { return }
            if (self.note.overlay as? ShortcutPage)?.isRecording == true {
                self.note.dismissPage()
                return
            }
            self.toggle()
        }
        item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        let button = item.button
        button?.image = NSImage(systemSymbolName: "note.text", accessibilityDescription: "浮动便签")
        updateTooltip()
        button?.target = self
        button?.action = #selector(statusPressed)
        button?.sendAction(on: [.leftMouseUp, .rightMouseUp])

        do {
            let text = try store.read()
            note.editor.load(text, paint: store.paint)
            loaded = true
        } catch {
            note.editor.isEditable = false
            note.editor.load("无法读取便签文件。请在更多菜单中找到文件，检查后重新打开便签。")
            warning("读取失败，已暂停编辑")
        }
        if loaded {
            do {
                let date = now()
                let diary = try Archive(store: store, now: date)
                archive = diary
                try advance(diary, at: date)
                try diary.update(note.editor.string, paint: note.editor.paint)
            } catch { warning("完成记录不可用，原文已保留") }
        }
        for name in [
            Notification.Name.NSCalendarDayChanged, .NSSystemTimeZoneDidChange, .NSSystemClockDidChange,
        ] {
            NotificationCenter.default.addObserver(
                self, selector: #selector(dateChanged), name: name, object: nil)
        }
        NSWorkspace.shared.notificationCenter.addObserver(
            self, selector: #selector(dateChanged),
            name: NSWorkspace.didWakeNotification, object: nil)
        if loaded {
            receiver = Receiver { [weak self] in self?.append($0) ?? "便签已关闭" }
        }
        note.show()
        note.editor.scrollRangeToVisible(note.editor.selectedRange())
        if let warning = shortcut.initialWarning { note.tip(warning) }
    }
    func append(_ value: String) -> String {
        guard loaded, !updating, !note.editor.hasMarkedText() else { return "便签正在输入或保存，请稍后再试。" }
        checkDay()
        let editor = note.editor
        let old = editor.string
        guard old == store.previous, editor.paint == store.paint, !store.unsavedPaint else { return "便签存在未保存的编辑，请先检查便签。" }
        let addition = (old.isEmpty || old.hasSuffix("\n") ? "" : "\n") + value
        let end = NSRange(location: old.utf16.count, length: 0)
        let keep = editor.selectedRange()
        let focus = note.panel.isKeyWindow && note.panel.firstResponder === editor
        editor.apply(Edit(end, addition, focus ? keep : nil), scroll: !focus)
        guard editor.string == old + addition && store.previous == editor.string && store.paint == editor.paint else {
            return "未确认保存，请检查便签。"
        }
        return "ok"
    }
    private func warning(_ text: String?) {
        note.saveError = text
        note.surface.showStatus(text)
    }
    private func advance(_ diary: Archive, at date: Date) throws {
        guard diary.needsRollover(date) else { return }
        let selection = note.editor.selectedRange()
        if let list = try diary.rollover(store, now: date, edited: note.editor.string, editedPaint: note.editor.paint),
            let new = store.previous,
            new != note.editor.string
        {
            let mapped = list.mappedSelection(selection)
            note.closeColors()
            note.editor.load(new, paint: store.paint)
            if NSMaxRange(mapped) <= new.utf16.count { note.editor.setSelectedRange(mapped) }
            note.editor.scrollRangeToVisible(note.editor.selectedRange())
        }
        (note.overlay as? HistoryPage)?.reload(diary.history(now: date))
        warning(nil)
    }
    @objc private func dateChanged(_ notification: Notification) {
        if Thread.isMainThread {
            checkDay()
        } else {
            DispatchQueue.main.async { [weak self] in self?.checkDay() }
        }
    }
    func checkDay() {
        guard let archive, !updating, !note.editor.hasMarkedText(),
            store.previous == note.editor.string
        else { return }
        updating = true
        defer { updating = false }
        do { try advance(archive, at: now()) } catch { warning("归档未完成，原文已保留") }
    }
    func save(_ text: String) {
        guard loaded, !updating, text == note.editor.string, !note.editor.hasMarkedText() else { return }
        updating = true
        defer { updating = false }
        do {
            if let archive { try advance(archive, at: now()) }
            let keptExternal = try store.write(note.editor.string, paint: note.editor.paint)
            if keptExternal { note.tip("外部修改已另存到同一文件夹") }
        } catch {
            warning(store.unsavedPaint ? "正文已保存，颜色保存失败" : "保存失败，请先复制全文")
            return
        }
        guard let archive else { return }
        do {
            try archive.update(note.editor.string, paint: note.editor.paint)
            (note.overlay as? HistoryPage)?.reload(archive.history(now: now()))
            if note.saveError != nil {
                warning(nil)
                note.tip("已保存")
            }
        } catch { warning("归档未完成，原文已保留") }
    }
    @objc func showHistory() {
        checkDay()
        guard let archive else {
            note.show()
            note.tip("暂时无法读取完成记录")
            return
        }
        note.display(
            HistoryPage(frame: note.surface.bounds, days: archive.history(now: now())) { [weak self] in
                self?.note.dismissPage()
            })
    }
    @objc func showShortcut() {
        note.display(
            ShortcutPage(
                frame: note.surface.bounds, current: shortcut.name,
                record: { [weak self] code, flags in
                    guard let self else { return "暂时无法设置" }
                    if let error = self.shortcut.assign(KeyCombo(code: code, flags: flags)) { return error }
                    self.updateTooltip()
                    self.note.tip("已设置 " + self.shortcut.name)
                    return nil
                }, back: { [weak self] in self?.note.dismissPage() }))
    }
    func updateTooltip() {
        item.button?.toolTip = shortcut.registered ? "显示或隐藏便签  " + shortcut.name : "显示或隐藏便签"
    }
    @objc func statusPressed() {
        if NSApp.currentEvent?.type == .rightMouseUp, let b = item.button {
            menu().popUp(positioning: nil, at: NSPoint(x: 0, y: b.isFlipped ? b.bounds.maxY : 0), in: b)
        } else {
            toggle()
        }
    }
    func menu() -> NSMenu {
        let menu = NSMenu()
        menu.autoenablesItems = false
        func add(_ title: String, _ action: Selector) {
            menu.addItem(withTitle: title, action: action, keyEquivalent: "").target = self
        }
        add("完成记录", #selector(showHistory))
        add("快捷键设置…    " + shortcut.name, #selector(showShortcut))
        let follow = menu.addItem(withTitle: "跟随系统外观", action: #selector(followSystem), keyEquivalent: "")
        follow.target = self
        follow.state = note.panel.appearance == nil ? .on : .off
        add("在访达中显示便签文件", #selector(reveal))
        menu.addItem(.separator())
        add(note.panel.isVisible ? "隐藏便签" : "显示便签", #selector(toggle))
        menu.addItem(withTitle: "退出便签", action: #selector(quit), keyEquivalent: "q").target = self
        return menu
    }
    @objc func followSystem() {
        note.setTheme(dark: note.panel.appearance == nil ? note.surface.isDark : nil)
    }
    @objc func quit() { NSApp.terminate(nil) }
    @objc func reveal() { NSWorkspace.shared.activateFileViewerSelecting([store.url]) }
    @objc func toggle() {
        checkDay()
        if note.panel.isVisible {
            note.hide()
            return
        }
        if let screen = Self.currentScreen, note.panel.screen != screen {
            let f = screen.visibleFrame
            let size = note.expandedSize
            let rect = NSRect(
                x: f.maxX - size.width - 28, y: f.maxY - size.height - 34, width: size.width,
                height: size.height)
            note.setFolded(false)
            note.panel.setFrame(NoteController.fit(rect, in: f), display: true)
        }
        note.show()
    }
    func applicationDidChangeScreenParameters(_ notification: Notification) {
        guard let note, let visible = (note.panel.screen ?? Self.currentScreen)?.visibleFrame else { return }
        let next = NoteController.fit(note.panel.frame, in: visible)
        if next != note.panel.frame { note.panel.setFrame(next, display: true) }
    }
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows: Bool) -> Bool {
        checkDay()
        note?.dismissPage()
        note?.show()
        return true
    }
    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        guard let note, loaded else { return .terminateNow }
        note.panel.makeFirstResponder(nil)
        save(note.editor.string)
        if store.previous != note.editor.string || store.paint != note.editor.paint || store.unsavedPaint {
            note.show()
            return .terminateCancel
        }
        note.remember()
        return .terminateNow
    }
}
