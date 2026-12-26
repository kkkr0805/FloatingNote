import AppKit

// MARK: - 完成记录

final class HistoryPage: NSView, NSTableViewDataSource, NSTableViewDelegate {
    private var days: [HistoryDay] = []
    private var rows: [PagesRow] = []
    private var dayRows: [Int] = []
    private var listWidth: CGFloat = 0
    private let header: PagesHeader
    private var calendar: PagesButton!
    private let scroll = NSScrollView()
    private let table = PagesTable()
    private let column = NSTableColumn(identifier: .init("record"))
    private let emptyIcon = NSImageView()
    private let emptyLabel = NSTextField(labelWithString: "还没有完成记录")

    init(frame: NSRect, days: [HistoryDay], back: @escaping () -> Void) {
        header = PagesHeader(title: "完成记录", back: back)
        super.init(frame: frame)
        autoresizingMask = [.width, .height]
        calendar = PagesButton("选择日期", symbol: "calendar") { [weak self] in self?.showDates() }
        header.trailing = calendar

        column.minWidth = 40
        column.maxWidth = 10_000
        column.resizingMask = []
        table.addTableColumn(column)
        table.columnAutoresizingStyle = .noColumnAutoresizing
        table.headerView = nil
        table.style = .plain
        table.intercellSpacing = .zero
        table.backgroundColor = .clear
        table.selectionHighlightStyle = .none
        table.focusRingType = .none
        table.setAccessibilityLabel("完成记录")
        table.dataSource = self
        table.delegate = self

        scroll.documentView = table
        scroll.drawsBackground = false
        scroll.hasVerticalScroller = true
        scroll.scrollerStyle = .overlay
        scroll.horizontalScrollElasticity = .none
        scroll.automaticallyAdjustsContentInsets = false

        emptyIcon.image = NSImage(systemSymbolName: "checkmark.circle", accessibilityDescription: nil)?
            .withSymbolConfiguration(.init(pointSize: 30, weight: .light))
        emptyIcon.contentTintColor = PagesStyle.accent
        emptyIcon.setAccessibilityElement(false)
        emptyLabel.font = .systemFont(ofSize: 13)
        emptyLabel.textColor = PagesStyle.secondary
        emptyLabel.alignment = .center

        [scroll, emptyIcon, emptyLabel, header].forEach(addSubview)
        reload(days)
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) 不支持") }

    func reload(_ days: [HistoryDay]) {
        self.days = days.filter { !$0.items.isEmpty }
        rows = []
        dayRows = []
        for day in self.days {
            dayRows.append(rows.count)
            rows.append(PagesRow(day: day))
            rows += day.items.map(PagesRow.init(item:))
        }
        let empty = rows.isEmpty
        scroll.isHidden = empty
        calendar.isHidden = empty
        emptyIcon.isHidden = !empty
        emptyLabel.isHidden = !empty
        table.reloadData()
        needsLayout = true
    }

    override var isFlipped: Bool { true }
    override func draw(_ dirtyRect: NSRect) {
        PagesStyle.background.setFill()
        bounds.fill()
    }
    override func mouseDown(with event: NSEvent) {}
    override func resetCursorRects() { addCursorRect(bounds, cursor: .arrow) }
    override func setFrameSize(_ newSize: NSSize) {
        super.setFrameSize(newSize)
        needsLayout = true
    }

    override func layout() {
        super.layout()
        let top = PagesStyle.headerHeight
        header.frame = NSRect(x: 0, y: 0, width: bounds.width, height: top)
        // Keep the scrollbar inside the draggable rim and above the corner grip.
        scroll.frame = NSRect(
            x: 0, y: top, width: max(0, bounds.width - ResizeEdge.rim),
            height: max(0, bounds.height - top - ResizeEdge.grip))
        let middle = top + (bounds.height - top) * 0.44
        emptyIcon.frame = NSRect(x: bounds.midX - 22, y: middle - 38, width: 44, height: 40)
        emptyLabel.frame = NSRect(x: 18, y: middle + 10, width: max(0, bounds.width - 36), height: 20)

        let width = scroll.contentSize.width
        guard width > 0, width != listWidth else { return }
        listWidth = width
        column.width = width
        NSAnimationContext.runAnimationGroup { context in
            context.duration = 0
            table.noteHeightOfRows(withIndexesChanged: IndexSet(integersIn: 0..<rows.count))
        }
    }

    func numberOfRows(in tableView: NSTableView) -> Int { rows.count }
    func tableView(_ tableView: NSTableView, shouldSelectRow row: Int) -> Bool { false }
    func tableView(_ tableView: NSTableView, heightOfRow row: Int) -> CGFloat {
        rows[row].height(width: listWidth > 0 ? listWidth : bounds.width)
    }
    func tableView(_ tableView: NSTableView, viewFor tableColumn: NSTableColumn?, row: Int) -> NSView? {
        let id = NSUserInterfaceItemIdentifier("PagesRowView")
        let view = tableView.makeView(withIdentifier: id, owner: nil) as? PagesRowView ?? PagesRowView()
        view.identifier = id
        view.row = rows[row]
        return view
    }

    /// 最近 14 个日期直接列出，更早的按月份收进子菜单，记录再多也好找。
    private func showDates() {
        let menu = NSMenu()
        var month = ""
        var target = menu
        for (index, day) in days.enumerated() {
            let key = String(day.key.prefix(7))
            if index >= 14, key != month {
                if month.isEmpty { menu.addItem(.separator()) }
                month = key
                let parts = key.split(separator: "-").compactMap { Int($0) }
                let parent = NSMenuItem(
                    title: parts.count == 2 ? "\(parts[0])年\(parts[1])月" : key,
                    action: nil, keyEquivalent: "")
                target = NSMenu()
                parent.submenu = target
                menu.addItem(parent)
            }
            let item = NSMenuItem(title: day.title, action: #selector(pickDate(_:)), keyEquivalent: "")
            item.target = self
            item.tag = index
            item.badge = NSMenuItemBadge(string: "\(day.items.count) 项")
            target.addItem(item)
        }
        menu.popUp(positioning: nil, at: NSPoint(x: 0, y: calendar.bounds.maxY + 4), in: calendar)
    }

    @objc private func pickDate(_ sender: NSMenuItem) {
        guard dayRows.indices.contains(sender.tag) else { return }
        layoutSubtreeIfNeeded()
        let clip = scroll.contentView
        var rect = clip.bounds
        rect.origin.y = table.rect(ofRow: dayRows[sender.tag]).minY
        clip.scroll(to: clip.constrainBoundsRect(rect).origin)
        scroll.reflectScrolledClipView(clip)
    }
}

// MARK: - 显示与隐藏

final class ShortcutPage: NSView {
    /// 录制中为 true：此时面板不要抢先处理 Esc 和组合键。
    private(set) var isRecording = false
    private let current: String
    private let record: (UInt16, NSEvent.ModifierFlags) -> String?
    private let back: () -> Void
    private let header: PagesHeader
    private let caps = PagesKeyCaps()
    private let message = NSTextField(wrappingLabelWithString: "")
    private var button: PagesButton!
    private var errorText: String?

    init(
        frame: NSRect, current: String, record: @escaping (UInt16, NSEvent.ModifierFlags) -> String?,
        back: @escaping () -> Void
    ) {
        self.current = current
        self.record = record
        self.back = back
        header = PagesHeader(title: "显示与隐藏", back: back)
        super.init(frame: frame)
        autoresizingMask = [.width, .height]
        button = PagesButton("修改快捷键", look: .filled) { [weak self] in
            guard let self else { return }
            self.isRecording ? self.stopRecording() : self.startRecording()
        }
        message.font = .systemFont(ofSize: 13)
        message.alignment = .center
        message.isSelectable = false
        message.maximumNumberOfLines = 3
        message.cell?.truncatesLastVisibleLine = true
        [caps, message, button, header].forEach(addSubview)
        refresh()
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) 不支持") }

    override var isFlipped: Bool { true }
    override var acceptsFirstResponder: Bool { isRecording }
    override func draw(_ dirtyRect: NSRect) {
        PagesStyle.background.setFill()
        bounds.fill()
    }
    override func mouseDown(with event: NSEvent) {}
    override func resetCursorRects() { addCursorRect(bounds, cursor: .arrow) }
    override func setFrameSize(_ newSize: NSSize) {
        super.setFrameSize(newSize)
        needsLayout = true
    }

    override func layout() {
        super.layout()
        let top = PagesStyle.headerHeight
        let width = max(0, bounds.width - 36)
        header.frame = NSRect(x: 0, y: 0, width: bounds.width, height: top)
        let fit = message.sizeThatFits(NSSize(width: width, height: .greatestFiniteMagnitude)).height
        let text = min(ceil(fit), 54)
        // 位置按一行文字算，出现较长的错误时键帽不跳动；窗口很矮时再整体上移。
        let ideal = top + (bounds.height - top - 130) * 0.42
        let y = max(top + 8, min(ideal, bounds.height - (110 + text) - 10))
        caps.frame = NSRect(x: 18, y: y, width: width, height: 48)
        message.frame = NSRect(x: 18, y: y + 62, width: width, height: text)
        button.frame = NSRect(x: bounds.midX - 66, y: y + 62 + max(text, 18) + 16, width: 132, height: 32)
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        let center = NotificationCenter.default
        center.removeObserver(self, name: NSWindow.didResignKeyNotification, object: nil)
        if let window {
            center.addObserver(
                self, selector: #selector(stopRecording),
                name: NSWindow.didResignKeyNotification, object: window)
        }
    }

    override func resignFirstResponder() -> Bool {
        if isRecording {
            isRecording = false
            errorText = nil
            refresh()
        }
        return super.resignFirstResponder()
    }

    override func keyDown(with event: NSEvent) {
        if isRecording { capture(event) } else { super.keyDown(with: event) }
    }

    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        guard isRecording, event.type == .keyDown, window?.firstResponder === self else {
            return super.performKeyEquivalent(with: event)
        }
        capture(event)
        return true
    }

    override func flagsChanged(with event: NSEvent) {
        guard isRecording else { return super.flagsChanged(with: event) }
        let symbols: [(NSEvent.ModifierFlags, String)] = [
            (.function, "fn"), (.control, "⌃"), (.option, "⌥"), (.shift, "⇧"), (.command, "⌘"),
        ]
        caps.keys = symbols.filter { event.modifierFlags.contains($0.0) }.map(\.1)
    }

    private func capture(_ event: NSEvent) {
        guard !event.isARepeat else { return }
        if event.keyCode == 53, event.modifierFlags.isDisjoint(with: [.control, .option, .shift, .command]) {
            stopRecording()
        } else if let error = record(event.keyCode, event.modifierFlags) {
            errorText = error
            refresh()
            NSAccessibility.post(
                element: window ?? self, notification: .announcementRequested,
                userInfo: [
                    .announcement: error, .priority: NSAccessibilityPriorityLevel.high.rawValue,
                ])
        } else {
            stopRecording()
            back()
        }
    }

    private func startRecording() {
        guard let window else { return }
        window.makeKey()
        errorText = nil
        isRecording = true
        if !window.makeFirstResponder(self) { isRecording = false }
        refresh()
    }

    @objc private func stopRecording() {
        guard isRecording else { return }
        isRecording = false
        errorText = nil
        refresh()
        if window?.firstResponder === self { window?.makeFirstResponder(nil) }
    }

    private func refresh() {
        caps.keys = isRecording ? [] : PagesKeyCaps.split(current)
        caps.placeholder = isRecording ? "按下新的快捷键" : "未设置"
        caps.setAccessibilityValue(
            isRecording ? "正在录制，按下新的快捷键" : "当前快捷键 \(current.isEmpty ? "未设置" : current)")
        message.stringValue = errorText ?? (isRecording ? "按 Esc 取消" : "按一次隐藏整个便签，再按一次打开")
        message.textColor = errorText == nil ? PagesStyle.secondary : PagesStyle.error
        message.toolTip = errorText
        button.title = isRecording ? "取消" : "修改快捷键"
        button.setAccessibilityLabel(isRecording ? "取消录制" : "修改快捷键")
        button.look = isRecording ? .quiet : .filled
        needsLayout = true
    }
}

// MARK: - 仅本文件使用的样式与控件

private enum PagesStyle {
    static let headerHeight: CGFloat = 46
    static let background = NoteSurface.paper
    static let text = color(0x1D1D26, 0xECECF3)
    static let secondary = color(0x686878, 0xA0A0B0)
    static let accent = color(0x5350D6, 0x9F9DFF)
    static let onAccent = color(0xFFFFFF, 0x1A1A21)
    static let error = color(0xC2363B, 0xFF8F8F)
    static let keyFace = color(0xFFFFFF, 0x2B2B36)
    static let keyEdge = color(0xD3D3E0, 0x4A4A5A)
    static let line = color(0xEAEAF2, 0x2A2A34)

    private static func color(_ light: Int, _ dark: Int) -> NSColor {
        NSColor(name: nil) { appearance in
            let hex = appearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua ? dark : light
            return NSColor(
                srgbRed: CGFloat(hex >> 16 & 255) / 255, green: CGFloat(hex >> 8 & 255) / 255,
                blue: CGFloat(hex & 255) / 255, alpha: 1)
        }
    }
}

/// 一段文字和它的量高：测量与绘制用同一份排版，换行后不会裁字。
private struct PagesText {
    static let options: NSString.DrawingOptions = [.usesLineFragmentOrigin, .usesFontLeading]
    let string: NSAttributedString
    let natural: NSSize

    init(_ text: String, size: CGFloat, weight: NSFont.Weight = .regular, color: NSColor, line: CGFloat, paint: PaintSet? = nil) {
        let style = NSMutableParagraphStyle()
        style.minimumLineHeight = line
        style.maximumLineHeight = line
        let styled = NSMutableAttributedString(
            string: text,
            attributes: [
                .font: NSFont.systemFont(ofSize: size, weight: weight), .foregroundColor: color,
                .paragraphStyle: style,
            ])
        paint?.render(styled)
        string = styled
        let box = string.boundingRect(with: NSSize(width: 1e6, height: 1e6), options: Self.options)
        natural = NSSize(width: ceil(box.width), height: ceil(box.height))
    }

    func height(_ width: CGFloat) -> CGFloat {
        natural.width <= width
            ? natural.height
            : ceil(string.boundingRect(with: NSSize(width: width, height: 1e6), options: Self.options).height)
    }

    func draw(x: CGFloat, y: CGFloat, width: CGFloat) {
        string.draw(with: NSRect(x: x, y: y, width: width, height: height(width) + 2), options: Self.options)
    }
}

private struct PagesRow {
    let title: PagesText
    let detail: PagesText?
    let isDay: Bool
    let spoken: String
    var rowTone: NoteTone?

    init(day: HistoryDay) {
        title = PagesText(day.title, size: 13, weight: .semibold, color: PagesStyle.text, line: 18)
        detail = PagesText("\(day.items.count) 项", size: 11, color: PagesStyle.secondary, line: 18)
        isDay = true
        spoken = "\(day.title)，完成 \(day.items.count) 项"
    }

    init(item: CompletedItem) {
        let context = item.context.trimmingCharacters(in: .whitespacesAndNewlines)
        rowTone = item.colors?.spans.first(where: { $0.layer == .row })?.tone
        title = PagesText(item.title, size: 13, color: PagesStyle.text, line: 18, paint: item.colors)
        detail = context.isEmpty ? nil : PagesText(context, size: 11, color: PagesStyle.secondary, line: 15)
        isDay = false
        spoken = "已完成：\(item.title)" + (context.isEmpty ? "" : "，\(context)")
    }

    func titleWidth(_ width: CGFloat) -> CGFloat {
        max(40, isDay ? width - 48 - (detail?.natural.width ?? 0) : width - 60)
    }

    func height(width: CGFloat) -> CGFloat {
        let text = titleWidth(width)
        if isDay { return 22 + title.height(text) }
        return 12 + title.height(text) + (detail.map { 2 + $0.height(text) } ?? 0)
    }
}

private final class PagesRowView: NSView {
    var row: PagesRow? {
        didSet {
            setAccessibilityElement(true)
            setAccessibilityRole(.staticText)
            setAccessibilityValue(row?.spoken)
            needsDisplay = true
        }
    }
    override var isFlipped: Bool { true }
    override func setFrameSize(_ newSize: NSSize) {
        super.setFrameSize(newSize)
        needsDisplay = true
    }

    override func draw(_ dirtyRect: NSRect) {
        guard let row else { return }
        let width = row.titleWidth(bounds.width)
        if row.isDay {
            row.title.draw(x: 18, y: 16, width: width)
            if let count = row.detail {
                count.draw(x: bounds.width - 18 - count.natural.width, y: 16, width: count.natural.width)
            }
            return
        }
        if let tone = row.rowTone {
            tone.row.setFill()
            NSBezierPath(roundedRect: bounds.insetBy(dx: 12, dy: 1), xRadius: 5, yRadius: 5).fill()
        }
        PagesStyle.accent.setFill()
        NSBezierPath(ovalIn: NSRect(x: 18, y: 8, width: 16, height: 16)).fill()
        let check = NSBezierPath()
        check.move(to: NSPoint(x: 22.6, y: 16.3))
        check.line(to: NSPoint(x: 25.1, y: 18.8))
        check.line(to: NSPoint(x: 29.6, y: 13.6))
        check.lineWidth = 1.6
        check.lineCapStyle = .round
        check.lineJoinStyle = .round
        PagesStyle.onAccent.setStroke()
        check.stroke()
        row.title.draw(x: 42, y: 6, width: width)
        row.detail?.draw(x: 42, y: 8 + row.title.height(width), width: width)
    }
}

private final class PagesTable: NSTableView {
    override var acceptsFirstResponder: Bool { false }
}

/// 46pt 顶栏：除按钮外任何位置都能拖动窗口。
private final class PagesHeader: NSView {
    private let backButton: PagesButton
    private let label: NSTextField
    var trailing: PagesButton? {
        didSet {
            trailing.map(addSubview)
            needsLayout = true
        }
    }

    init(title: String, back: @escaping () -> Void) {
        backButton = PagesButton("返回", symbol: "chevron.left", handler: back)
        label = NSTextField(labelWithString: title)
        super.init(frame: .zero)
        label.font = .systemFont(ofSize: 14, weight: .semibold)
        label.textColor = PagesStyle.text
        addSubview(backButton)
        addSubview(label)
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) 不支持") }

    override var isFlipped: Bool { true }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override func mouseDown(with event: NSEvent) { window?.performDrag(with: event) }
    override func hitTest(_ point: NSPoint) -> NSView? {
        guard let hit = super.hitTest(point) else { return nil }
        return hit is NSButton ? hit : self
    }
    override func setFrameSize(_ newSize: NSSize) {
        super.setFrameSize(newSize)
        needsLayout = true
    }

    override func layout() {
        super.layout()
        // 点击区 28pt，图标本身的外沿正好离窗口边 18pt。
        backButton.frame = NSRect(x: 8, y: 9, width: 28, height: 28)
        trailing?.frame = NSRect(x: bounds.width - 40, y: 9, width: 28, height: 28)
        let height = ceil(label.intrinsicContentSize.height)
        label.frame = NSRect(x: 38, y: (46 - height) / 2, width: max(0, bounds.width - 84), height: height)
    }

    override func draw(_ dirtyRect: NSRect) {
        PagesStyle.background.setFill()
        bounds.fill()
        PagesStyle.line.setFill()
        NSRect(x: 0, y: bounds.height - 1, width: bounds.width, height: 1).fill()
    }
}

private final class PagesButton: NSButton {
    enum Look { case icon, filled, quiet }
    var look: Look { didSet { needsDisplay = true } }
    private let symbol: String?
    private let handler: () -> Void
    private var hovering = false { didSet { needsDisplay = true } }

    init(_ name: String, symbol: String? = nil, look: Look = .icon, handler: @escaping () -> Void) {
        self.symbol = symbol
        self.look = look
        self.handler = handler
        super.init(frame: .zero)
        title = name
        isBordered = false
        refusesFirstResponder = true
        focusRingType = .none
        if symbol != nil { toolTip = name }
        setAccessibilityLabel(name)
        target = self
        action = #selector(fire)
        addTrackingArea(
            NSTrackingArea(
                rect: .zero, options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect],
                owner: self))
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) 不支持") }

    @objc private func fire() { handler() }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override func mouseEntered(with event: NSEvent) { hovering = true }
    override func mouseExited(with event: NSEvent) { hovering = false }

    override func draw(_ dirtyRect: NSRect) {
        let shape = NSBezierPath(
            roundedRect: bounds, xRadius: look == .icon ? 7 : 9, yRadius: look == .icon ? 7 : 9)
        let level: CGFloat = isHighlighted ? 2 : hovering ? 1 : 0
        switch look {
        case .icon: PagesStyle.text.withAlphaComponent(level * 0.06).setFill()
        case .filled: PagesStyle.accent.withAlphaComponent(1 - level * 0.09).setFill()
        case .quiet: PagesStyle.accent.withAlphaComponent(0.12 + level * 0.05).setFill()
        }
        shape.fill()
        if let symbol {
            let tint =
                (level > 0 ? PagesStyle.text : PagesStyle.secondary).usingColorSpace(.sRGB) ?? .labelColor
            let config = NSImage.SymbolConfiguration(pointSize: 13, weight: .medium)
                .applying(.init(paletteColors: [tint]))
            guard
                let image = NSImage(systemSymbolName: symbol, accessibilityDescription: nil)?
                    .withSymbolConfiguration(config)
            else { return }
            let size = image.size
            image.draw(
                in: NSRect(
                    x: bounds.midX - size.width / 2, y: bounds.midY - size.height / 2,
                    width: size.width, height: size.height),
                from: .zero, operation: .sourceOver, fraction: 1, respectFlipped: true, hints: nil)
        } else {
            let text = NSAttributedString(
                string: title,
                attributes: [
                    .font: NSFont.systemFont(ofSize: 13, weight: .medium),
                    .foregroundColor: look == .filled ? PagesStyle.onAccent : PagesStyle.accent,
                ])
            let size = text.size()
            text.draw(at: NSPoint(x: bounds.midX - size.width / 2, y: bounds.midY - size.height / 2))
        }
    }
}

/// 键帽：每个键一枚，放不下时整体等比缩小。
private final class PagesKeyCaps: NSView {
    var keys: [String] = [] { didSet { needsDisplay = true } }
    var placeholder = "" { didSet { needsDisplay = true } }

    override init(frame: NSRect) {
        super.init(frame: frame)
        setAccessibilityElement(true)
        setAccessibilityRole(.staticText)
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) 不支持") }

    override var isFlipped: Bool { true }
    override func setFrameSize(_ newSize: NSSize) {
        super.setFrameSize(newSize)
        needsDisplay = true
    }

    /// “⌃⌥Space”“⌥ + Space”“Option+Space”都拆成一键一枚；末尾的加号是按键本身。
    static func split(_ shortcut: String) -> [String] {
        var keys: [String] = []
        var word = ""
        func flush() {
            let key = word.trimmingCharacters(in: .whitespaces)
            if !key.isEmpty { keys.append(key) }
            word = ""
        }
        let characters = Array(shortcut.trimmingCharacters(in: .whitespaces))
        for (index, character) in characters.enumerated() {
            if "⌃⌥⇧⌘".contains(character) {
                flush()
                keys.append(String(character))
            } else if character == "+", index < characters.count - 1 {
                flush()
            } else {
                word.append(character)
            }
        }
        flush()
        return keys
    }

    override func draw(_ dirtyRect: NSRect) {
        guard !keys.isEmpty else {
            let text = attributed(placeholder, size: 14, color: PagesStyle.accent)
            let size = text.size()
            let box = NSRect(x: bounds.midX - 90, y: 2, width: 180, height: 44)
            let path = NSBezierPath(roundedRect: box, xRadius: 10, yRadius: 10)
            PagesStyle.accent.withAlphaComponent(0.08).setFill()
            path.fill()
            path.setLineDash([4, 3], count: 2, phase: 0)
            PagesStyle.accent.withAlphaComponent(0.6).setStroke()
            path.stroke()
            text.draw(at: NSPoint(x: box.midX - size.width / 2, y: box.midY - size.height / 2))
            return
        }
        let texts = keys.map { attributed($0, size: 19, color: PagesStyle.text) }
        let widths = texts.map { max(46, ceil($0.size().width) + 28) }
        let total = widths.reduce(0, +) + CGFloat(keys.count - 1) * 7
        let scale = min(1, (bounds.width - 2) / total)
        NSGraphicsContext.saveGraphicsState()
        defer { NSGraphicsContext.restoreGraphicsState() }
        let transform = NSAffineTransform()
        transform.translateX(by: bounds.midX - total * scale / 2, yBy: bounds.midY - 24 * scale)
        transform.scale(by: scale)
        transform.concat()
        var x: CGFloat = 0
        for (text, width) in zip(texts, widths) {
            // 底下露出 2pt 深色边，形成键帽的厚度。
            PagesStyle.keyEdge.setFill()
            NSBezierPath(roundedRect: NSRect(x: x, y: 1, width: width, height: 46), xRadius: 10, yRadius: 10)
                .fill()
            PagesStyle.keyFace.setFill()
            NSBezierPath(
                roundedRect: NSRect(x: x + 1, y: 2, width: width - 2, height: 42), xRadius: 9, yRadius: 9
            ).fill()
            let size = text.size()
            text.draw(at: NSPoint(x: x + (width - size.width) / 2, y: 23 - size.height / 2))
            x += width + 7
        }
    }

    private func attributed(_ text: String, size: CGFloat, color: NSColor) -> NSAttributedString {
        NSAttributedString(
            string: text,
            attributes: [
                .font: NSFont.systemFont(ofSize: size, weight: .medium), .foregroundColor: color,
            ])
    }
}
