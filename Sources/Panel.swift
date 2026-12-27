import AppKit

final class NotePanel: NSPanel {
    static let expandedMinimum = NSSize(width: 280, height: 206)
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }
    override func performClose(_ sender: Any?) { hideNote?() }
    var hideNote: (() -> Void)?
    override func cancelOperation(_ sender: Any?) { foldByEscape?() }
    let border: ResizeBorder
    var beforeInput: (() -> Void)?
    var handleEscape: (() -> Void)?
    override func sendEvent(_ event: NSEvent) {
        if event.type == .leftMouseDown || event.type == .keyDown { beforeInput?() }
        if event.type == .keyDown && event.keyCode == 53, let handleEscape,
            (firstResponder as? ShortcutPage)?.isRecording != true
        {
            handleEscape()
            return
        }
        // Route the inside rim before AppKit starts its own corner tracking.
        if border.handleDrag(event) { return }
        super.sendEvent(event)
    }
    var foldByEscape: (() -> Void)?
    init(rect: NSRect, border: ResizeBorder = ResizeBorder()) {
        self.border = border
        super.init(
            contentRect: rect, styleMask: [.borderless, .nonactivatingPanel, .resizable], backing: .buffered,
            defer: false)
        title = "浮动便签"
        isFloatingPanel = true
        isOpaque = false
        backgroundColor = .clear
        hasShadow = true
        isReleasedWhenClosed = false
        isRestorable = false
        level = .floating
        collectionBehavior = [
            .canJoinAllSpaces, .canJoinAllApplications, .fullScreenAuxiliary, .stationary, .ignoresCycle,
        ]
        hidesOnDeactivate = false
        becomesKeyOnlyIfNeeded = true
        minSize = Self.expandedMinimum
        animationBehavior = .none
        isMovableByWindowBackground = false
    }
}

final class NoteController: NSObject, NSWindowDelegate {
    private(set) var panel: NotePanel
    var border: ResizeBorder { panel.border }

    // AppKit 可能仍认为窗口已显示。只向窗口服务器查询便签自己的窗口。
    var onScreen: (NotePanel) -> Bool = { window in
        guard window.windowNumber > 0 else { return false }
        let id = CGWindowID(window.windowNumber)
        guard let windows = CGWindowListCopyWindowInfo(.optionIncludingWindow, id) as? [[String: Any]]
        else { return window.isOnActiveSpace }
        return windows.first?[kCGWindowIsOnscreen as String] as? Bool == true
    }
    private let edits = UndoManager()
    func windowWillReturnUndoManager(_ window: NSWindow) -> UndoManager? { edits }
    private var visibilityCheck: DispatchWorkItem?
    var presented: Bool {
        panel.isVisible && !panel.isMiniaturized && !NSApp.isHidden &&
            (visibilityCheck != nil || onScreen(panel))
    }
    private let preferences: UserDefaults?
    private static let themeKey = "noteDarkAppearance"
    let editor = Editor()
    let scroll = NSScrollView(frame: NSRect(x: 0, y: 0, width: 348, height: 366))
    var surface: NoteSurface!
    private(set) var colorPopover: NSPopover?
    var folded = false
    var expandedSize: NSSize
    var changing = false
    var onFrame: (NSRect) -> Void = { _ in }
    var overlay: NSView?
    var onHistory: () -> Void = {}
    var onMenu: () -> Void = {}
    var onQuit: () -> Void = {}
    var clearTip: DispatchWorkItem?
    var saveError: String?
    init(rect: NSRect, preferences: UserDefaults? = nil) {
        self.preferences = preferences
        panel = NotePanel(rect: rect)
        if let dark = preferences?.object(forKey: Self.themeKey) as? Bool {
            panel.appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
        }
        expandedSize = rect.size
        super.init()
        scroll.hasVerticalScroller = true
        scroll.autohidesScrollers = true
        scroll.scrollerStyle = .overlay
        scroll.hasHorizontalScroller = false
        scroll.documentView = editor
        editor.frame = NSRect(origin: .zero, size: scroll.contentSize)
        surface = NoteSurface(frame: NSRect(origin: .zero, size: rect.size), editor: scroll) { [weak self] in
            self?.action($0)
        }
        editor.surface = surface
        let glass = NSVisualEffectView(frame: surface.bounds)
        glass.blendingMode = .behindWindow
        glass.material = .underWindowBackground
        glass.state = .active
        glass.wantsLayer = true
        glass.layer?.cornerRadius = NoteSurface.radius
        glass.layer?.cornerCurve = .continuous
        glass.layer?.masksToBounds = true
        let mask = NSImage(size: NSSize(width: 48, height: 48), flipped: false) { rect in
            NSColor.white.setFill()
            NSBezierPath(roundedRect: rect, xRadius: NoteSurface.radius, yRadius: NoteSurface.radius).fill()
            return true
        }
        mask.capInsets = NSEdgeInsets(top: 20, left: 20, bottom: 20, right: 20)
        mask.resizingMode = .stretch
        glass.maskImage = mask
        panel.contentView = glass
        surface.autoresizingMask = [.width, .height]
        glass.addSubview(surface)
        border.frame = surface.bounds
        border.autoresizingMask = [.width, .height]
        border.setAccessibilityElement(false)
        surface.addSubview(border)
        panel.delegate = self
        panel.initialFirstResponder = editor
        editor.onFold = { [weak self] in
            if self?.colorPopover?.isShown == true { self?.closeColors() }
            else { self?.action(.fold) }
        }
        editor.onHide = { [weak self] in self?.hide() }
        editor.onQuit = { [weak self] in self?.onQuit() }
        panel.foldByEscape = editor.onFold
        panel.hideNote = editor.onHide
        surface.layoutSubtreeIfNeeded()
    }
    func action(_ action: NoteAction) {
        switch action {
        case .fold: setFolded(!folded)
        case .history: onHistory()
        case .menu: onMenu()
        case .copy: copyNote()
        case .colors: showColors()
        case .theme: setTheme(dark: !surface.isDark)
        default: editor.format(action)
        }
    }
    func setTheme(dark: Bool?) {
        closeColors()
        preferences?.set(dark, forKey: Self.themeKey)
        panel.appearance = dark.flatMap { NSAppearance(named: $0 ? .darkAqua : .aqua) }
        surface.refreshTheme()
    }

    func closeColors() {
        colorPopover?.close()
        colorPopover = nil
    }
    private func showColors() {
        guard !editor.hasMarkedText(), editor.isEditable, overlay == nil, !folded else { return }
        if colorPopover?.isShown == true { closeColors(); return }
        panel.makeKey()
        panel.makeFirstResponder(editor)
        let picker = ColorPicker(hasSelection: editor.selectedRange().length > 0,
                                 current: editor.currentColors) { [weak self] layer, tone in
            guard let self else { return }
            self.closeColors()
            self.panel.makeKey()
            self.panel.makeFirstResponder(self.editor)
            self.editor.applyPaint(layer, tone)
        }
        let content = NSViewController()
        content.view = picker
        let popover = NSPopover()
        popover.appearance = panel.appearance
        popover.contentViewController = content
        popover.contentSize = picker.frame.size
        popover.behavior = .transient
        popover.animates = false
        colorPopover = popover
        let anchor = surface.colorAnchor
        popover.show(relativeTo: anchor.bounds, of: anchor, preferredEdge: .maxY)
    }
    func display(_ page: NSView) {
        closeColors()
        if !presented || folded { show() }
        panel.makeFirstResponder(nil)
        surface.showingPage = true
        editor.isHidden = true
        overlay?.removeFromSuperview()
        page.frame = surface.bounds
        page.autoresizingMask = [.width, .height]
        surface.addSubview(page, positioned: .below, relativeTo: border)
        overlay = page
        panel.makeKeyAndOrderFront(nil)
        panel.makeFirstResponder(nil)
        panel.handleEscape = { [weak self] in self?.dismissPage() }
        surface.layoutSubtreeIfNeeded()
    }
    func dismissPage() {
        guard let overlay else { return }
        panel.handleEscape = nil
        overlay.removeFromSuperview()
        self.overlay = nil
        surface.showingPage = false
        surface.layoutSubtreeIfNeeded()
        editor.isHidden = false
        panel.makeFirstResponder(editor)
    }
    func copyNote() {
        guard !editor.string.isEmpty else {
            tip("便签还是空的")
            return
        }
        let board = NSPasteboard.general
        board.clearContents()
        tip(board.setString(editor.string, forType: .string) ? "已复制 Markdown" : "复制失败")
    }
    func tip(_ message: String) {
        clearTip?.cancel()
        surface.showStatus(message)
        let clear = DispatchWorkItem { [weak self] in self?.surface.showStatus(self?.saveError) }
        clearTip = clear
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.6, execute: clear)
    }
    func setFolded(_ new: Bool) {
        guard folded != new else { return }
        closeColors()
        let releaseKey = new && panel.isKeyWindow && panel.isVisible
        changing = true
        if new {
            expandedSize = panel.frame.size
            panel.makeFirstResponder(nil)
            if releaseKey { panel.orderOut(nil) }
        }
        folded = new
        border.isHidden = new
        let size = new ? NSSize(width: 236, height: 46) : expandedSize
        let f = panel.frame
        let next = NSRect(
            x: f.maxX - size.width, y: f.maxY - size.height, width: size.width, height: size.height)
        panel.minSize = new ? size : NotePanel.expandedMinimum
        panel.maxSize = new ? size : NSSize(width: 10000, height: 10000)
        let bounds = (panel.screen ?? NSScreen.main)?.visibleFrame
        panel.setFrame(bounds.map { Self.fit(next, in: $0) } ?? next, display: true)
        editor.refreshControls()
        surface.layoutSubtreeIfNeeded()
        panel.invalidateShadow()
        if releaseKey { panel.orderFrontRegardless() }
        changing = false
        remember()
    }
    static func fit(_ rect: NSRect, in screen: NSRect) -> NSRect {
        let w = min(rect.width, screen.width)
        let h = min(rect.height, screen.height)
        return NSRect(
            x: min(max(rect.minX, screen.minX), screen.maxX - w),
            y: min(max(rect.minY, screen.minY), screen.maxY - h), width: w, height: h)
    }
    func remember() {
        if changing { return }
        let f = panel.frame
        if !folded { expandedSize = f.size }
        onFrame(
            NSRect(
                x: f.maxX - expandedSize.width, y: f.maxY - expandedSize.height,
                width: expandedSize.width, height: expandedSize.height))
    }
    func windowDidMove(_ n: Notification) { remember() }
    func windowDidResize(_ n: Notification) { remember() }
    func show(on screen: NSScreen? = nil, focus: Bool = false) {
        if NSApp.isHidden { NSApp.unhideWithoutActivation() }
        if panel.isMiniaturized { panel.deminiaturize(nil) }
        if folded { setFolded(false) }
        if let screen = screen ?? panel.screen ?? AppDelegate.currentScreen {
            let area = screen.visibleFrame
            var rect = panel.frame
            if panel.screen != screen {
                rect.origin = NSPoint(x: area.maxX - rect.width - 28, y: area.maxY - rect.height - 34)
            }
            let target = Self.fit(rect, in: area)
            if panel.frame != target { panel.setFrame(target, display: true) }
        }
        panel.orderFrontRegardless()
        if focus {
            panel.makeKey()
            panel.makeFirstResponder(editor)
        }
        // 刚发出显示请求时，窗口服务器可能还没完成首帧。等它更新后只检查一次。
        visibilityCheck?.cancel()
        let check = DispatchWorkItem { [weak self] in
            guard let self else { return }
            self.visibilityCheck = nil
            guard !self.panel.isMiniaturized, !NSApp.isHidden, !self.folded,
                  !self.onScreen(self.panel) else { return }
            self.replacePanel()
        }
        visibilityCheck = check
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.2, execute: check)
    }
    private func replacePanel() {
        // 保留原来的编辑器、选区和未保存内容，只更换失效的窗口。
        closeColors()
        if editor.hasMarkedText() { editor.unmarkText() }
        let old = panel
        let content = old.contentView
        let wasKey = old.isKeyWindow
        let responder = old.firstResponder as? NSView
        let next = NotePanel(rect: old.frame, border: old.border)
        next.appearance = old.appearance
        next.beforeInput = old.beforeInput
        next.foldByEscape = old.foldByEscape
        next.hideNote = old.hideNote
        next.handleEscape = old.handleEscape
        old.delegate = nil
        old.contentView = nil
        old.close()
        panel = next
        next.contentView = content
        next.delegate = self
        next.initialFirstResponder = editor
        surface.layoutSubtreeIfNeeded()
        next.orderFrontRegardless()
        if wasKey { next.makeKey() }
        if let responder, responder.window === next { next.makeFirstResponder(responder) }
    }
    func hide() {
        visibilityCheck?.cancel()
        visibilityCheck = nil
        closeColors()
        dismissPage()
        panel.makeFirstResponder(nil)
        panel.orderOut(nil)
    }
}
