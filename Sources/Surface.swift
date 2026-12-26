import AppKit

enum NoteAction: String { case fold, menu, theme, copy, history, h1, h2, h3, todo, bullet, bold, colors, body }

// MARK: - 配色（跟随便签外观）

private func tone(_ light: UInt32, _ dark: UInt32, _ lightAlpha: CGFloat = 1, _ darkAlpha: CGFloat = 1)
    -> NSColor
{
    NSColor(name: nil) { appearance in
        let isDark = appearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua
        let hex = isDark ? dark : light
        return NSColor(
            srgbRed: CGFloat((hex >> 16) & 0xFF) / 255, green: CGFloat((hex >> 8) & 0xFF) / 255,
            blue: CGFloat(hex & 0xFF) / 255, alpha: isDark ? darkAlpha : lightAlpha)
    }
}

private struct Palette {
    let edge, line, text, muted, accent, onAccent, wash, hover, press: NSColor

    static let ink = Palette(
        edge: tone(0x1D1D3A, 0xFFFFFF, 0.16, 0.15), line: tone(0x1D1D3A, 0xFFFFFF, 0.08, 0.08),
        text: tone(0x1D1D26, 0xF7F9FC), muted: tone(0x686878, 0xC6CFD9),
        accent: tone(0x5350D6, 0xBDBBFF), onAccent: tone(0xFFFFFF, 0x17171F),
        wash: tone(0x35357A, 0xFFFFFF, 0.05, 0.06),
        hover: tone(0x35357A, 0xFFFFFF, 0.08, 0.10), press: tone(0x35357A, 0xFFFFFF, 0.15, 0.18))
}

private func strokeCheck(in r: NSRect, color: NSColor, width: CGFloat) {
    let path = NSBezierPath()
    path.move(to: NSPoint(x: r.minX + r.width * 0.27, y: r.minY + r.height * 0.53))
    path.line(to: NSPoint(x: r.minX + r.width * 0.44, y: r.minY + r.height * 0.69))
    path.line(to: NSPoint(x: r.minX + r.width * 0.74, y: r.minY + r.height * 0.34))
    path.lineWidth = width
    path.lineCapStyle = .round
    path.lineJoinStyle = .round
    color.setStroke()
    path.stroke()
}

// MARK: - 按钮

private final class SurfaceButton: NSButton {
    let kind: NoteAction
    private let palette: Palette
    private var hovering = false { didSet { if hovering != oldValue { needsDisplay = true } } }
    var isOn = false {
        didSet {
            guard isOn != oldValue else { return }
            setAccessibilitySelected(isOn)
            needsDisplay = true
        }
    }
    var ink: NoteTone? { didSet { needsDisplay = true } }
    var symbol: String? { didSet { needsDisplay = true } }

    init(_ kind: NoteAction, symbol: String?, tip: String, palette: Palette) {
        self.kind = kind
        self.symbol = symbol
        self.palette = palette
        super.init(frame: .zero)
        title = ""
        isBordered = false
        setButtonType(.momentaryChange)
        focusRingType = .none
        refusesFirstResponder = true  // 点工具不抢走正文的光标和选区
        describe(tip)
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) 未使用") }

    func describe(_ tip: String) {
        toolTip = tip
        setAccessibilityLabel(tip)
    }

    override var mouseDownCanMoveWindow: Bool { false }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override func mouseEntered(with event: NSEvent) { hovering = true }
    override func mouseExited(with event: NSEvent) { hovering = false }
    override func viewDidHide() {
        super.viewDidHide()
        hovering = false
    }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        trackingAreas.filter { $0.owner === self }.forEach(removeTrackingArea)
        addTrackingArea(
            NSTrackingArea(
                rect: .zero, options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect],
                owner: self, userInfo: nil))
        // 折叠展开后按钮会移位，按指针真实位置重算悬停。
        if let window {
            hovering =
                !isHiddenOrHasHiddenAncestor
                && bounds.contains(convert(window.mouseLocationOutsideOfEventStream, from: nil))
        }
    }

    override func draw(_ dirtyRect: NSRect) {
        let shape = NSBezierPath(roundedRect: bounds, xRadius: 7, yRadius: 7)
        if isOn {
            palette.accent.setFill()
            shape.fill()
        }
        if isHighlighted || (hovering && !isOn) {
            (isHighlighted ? palette.press : palette.hover).setFill()
            shape.fill()
        }
        let base =
            isOn
            ? palette.onAccent
            : (hovering || isHighlighted ? palette.text : palette.muted)
        let color = base.usingColorSpace(.sRGB) ?? base

        if let symbol {
            let config = NSImage.SymbolConfiguration(pointSize: 12.5, weight: .medium)
                .applying(NSImage.SymbolConfiguration(paletteColors: [color]))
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
            return
        }
        let label = NSMutableAttributedString()
        func add(_ string: String, _ size: CGFloat, _ weight: NSFont.Weight) {
            label.append(
                NSAttributedString(
                    string: string,
                    attributes: [
                        .font: NSFont.systemFont(ofSize: size, weight: weight), .foregroundColor: color,
                    ]))
        }
        if kind == .colors {
            add("A", 14, .semibold)
            label.draw(at: NSPoint(x: bounds.midX - label.size().width / 2, y: bounds.midY - 10))
            (ink?.ink ?? palette.accent).setFill()
            NSBezierPath(roundedRect: NSRect(x: bounds.midX - 7, y: bounds.midY + 7,
                         width: 14, height: 2.5), xRadius: 1.25, yRadius: 1.25).fill()
            return
        }
        if kind == .body {
            add("正文", 11.5, .medium)
        } else {
            add("H", 13, .semibold)
            add(String(kind.rawValue.suffix(1)), 9.5, .bold)
        }
        let size = label.size()
        label.draw(at: NSPoint(x: bounds.midX - size.width / 2, y: bounds.midY - size.height / 2))
    }
}

// MARK: - 便签外观

final class NoteSurface: NSView {
    static let radius: CGFloat = 16
    static var paper: NSColor {
        let solid = NSWorkspace.shared.accessibilityDisplayShouldReduceTransparency
        return tone(0xFFFFFF, 0x36434D, solid ? 1 : 0.78, solid ? 1 : 0.76)
    }
    var showingPage = false {
        didSet {
            needsLayout = true
            needsDisplay = true
        }
    }
    private let palette: Palette
    private let editor: NSScrollView
    private let act: (NoteAction) -> Void
    private let headerHeight: CGFloat = 46
    private let footerHeight: CGFloat = 44
    private var done = 0, total = 0, folded = false
    private var status: String?
    private var headerButtons: [SurfaceButton] = []
    private var toolButtons: [SurfaceButton] = []
    private var foldButton: SurfaceButton!
    private var moreButton: SurfaceButton!
    private var themeButton: SurfaceButton!
    var isDark: Bool { effectiveAppearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua }

    private var colorButton: SurfaceButton!
    var colorAnchor: NSView { colorButton }
    func updateInk(_ tone: NoteTone?) { colorButton.ink = tone }
    var menuAnchor: NSView { moreButton }
    var accent: NSColor { palette.accent }
    var textColor: NSColor { palette.text }
    var muted: NSColor { palette.muted }

    init(frame: NSRect, editor: NSScrollView, act: @escaping (NoteAction) -> Void) {
        self.palette = .ink
        self.editor = editor
        self.act = act
        super.init(frame: frame)

        wantsLayer = true
        clipsToBounds = true
        layer?.cornerRadius = Self.radius
        layer?.cornerCurve = .continuous
        layer?.masksToBounds = true
        layer?.borderWidth = 0.75

        editor.drawsBackground = false
        editor.contentView.drawsBackground = false
        editor.borderType = .noBorder
        addSubview(editor)

        func make(_ kind: NoteAction, _ symbol: String?, _ tip: String) -> SurfaceButton {
            let button = SurfaceButton(kind, symbol: symbol, tip: tip, palette: palette)
            button.target = self
            button.action = #selector(tapped(_:))
            addSubview(button)
            return button
        }
        let copyButton = make(.copy, "doc.on.doc", "复制 Markdown 全文")
        moreButton = make(.menu, "ellipsis", "更多")
        foldButton = make(.fold, "chevron.up", "收起")
        themeButton = make(.theme, "moon", "切换到深色")
        headerButtons = [
            themeButton,
            make(.history, "clock.arrow.circlepath", "完成记录"), copyButton, moreButton, foldButton,
        ]
        colorButton = make(.colors, nil, "文字颜色、文字底色和整行高亮")
        toolButtons = [
            make(.h1, nil, "一级标题  ⌘1（再点恢复正文）"), make(.h2, nil, "二级标题  ⌘2（再点恢复正文）"),
            make(.h3, nil, "三级标题  ⌘3（再点恢复正文）"),
            make(.todo, "checkmark.square", "待办  ⇧⌘T"),
            make(.bullet, "list.bullet", "列表  ⇧⌘L"), make(.bold, "bold", "加粗  ⌘B"), colorButton,
        ]

        setAccessibilityElement(true)
        setAccessibilityRole(.group)
        setAccessibilityLabel("便签")
        refreshBorder()
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) 未使用") }

    func update(done: Int, total: Int, folded: Bool, active: Set<NoteAction>) {
        self.done = done
        self.total = total
        self.folded = folded
        foldButton.symbol = folded ? "chevron.down" : "chevron.up"
        foldButton.describe(folded ? "展开" : "收起")
        toolButtons.forEach { $0.isOn = active.contains($0.kind) }
        setAccessibilityLabel(total > 0 ? "便签，待办已完成 \(done) 项，共 \(total) 项" : "便签")
        needsLayout = true
        needsDisplay = true
    }

    func showStatus(_ message: String?) {
        status = message?.isEmpty == false ? message : nil
        needsDisplay = true
    }

    @objc private func tapped(_ sender: NSButton) {
        guard let button = sender as? SurfaceButton else { return }
        act(button.kind)
    }

    // MARK: 布局

    private var isOpen: Bool { !folded && bounds.height > headerHeight + footerHeight + 20 }
    override var isFlipped: Bool { true }

    override func setFrameSize(_ newSize: NSSize) {
        super.setFrameSize(newSize)
        needsLayout = true
        needsDisplay = true
        DispatchQueue.main.async { [weak self] in self?.window?.invalidateShadow() }
    }

    override func layout() {
        super.layout()
        let w = bounds.width
        let h = bounds.height
        for (index, button) in headerButtons.reversed().enumerated() {
            button.isHidden = showingPage || (!isOpen && (button.kind == .history || button.kind == .theme))
            button.frame = NSRect(x: w - 38 - CGFloat(index) * 30, y: 9, width: 28, height: 28)
        }
        editor.isHidden = showingPage || !isOpen
        toolButtons.forEach { $0.isHidden = showingPage || !isOpen }
        // 折叠时不动正文尺寸，展开后滚动位置和排版保持原样。
        guard isOpen else { return }
        editor.frame = NSRect(
            x: 18, y: headerHeight + 6, width: w - 36, height: h - headerHeight - footerHeight - 10)
        let y = h - 39
        for (index, button) in toolButtons.enumerated() {
            button.frame = NSRect(
                x: 15 + CGFloat(index) * 30 + (index > 2 ? 9 : 0), y: y, width: 28, height: 28)
        }
    }

    // MARK: 外观变化

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        window?.allowsToolTipsWhenApplicationIsInactive = true
        refreshTheme()
    }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        refreshTheme()
    }

    func refreshTheme() {
        themeButton?.symbol = isDark ? "sun.max" : "moon"
        themeButton?.describe(isDark ? "切换到浅色" : "切换到深色")
        refreshBorder()
        needsDisplay = true
    }

    private func refreshBorder() {
        effectiveAppearance.performAsCurrentDrawingAppearance { layer?.borderColor = palette.edge.cgColor }
    }

    // MARK: 拖动与点开

    override var mouseDownCanMoveWindow: Bool { false }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    override func mouseDown(with event: NSEvent) {
        guard let window else { return }
        guard folded else {
            let y = convert(event.locationInWindow, from: nil).y
            if y < headerHeight || y > bounds.height - footerHeight { window.performDrag(with: event) }
            return
        }
        // 折叠时：点一下空白处就展开，移动超过 3 点才算拖动。
        let start = event.locationInWindow
        while let next = window.nextEvent(matching: [.leftMouseDragged, .leftMouseUp]) {
            if next.type == .leftMouseUp {
                act(.fold)
                return
            }
            if hypot(next.locationInWindow.x - start.x, next.locationInWindow.y - start.y) > 3 {
                window.performDrag(with: event)
                return
            }
        }
    }

    // MARK: 绘制

    override func draw(_ dirtyRect: NSRect) {
        Self.paper.setFill()
        bounds.fill()
        guard !showingPage else { return }
        drawMark(NSRect(x: 18, y: 14.5, width: 17, height: 17))
        drawHeaderText()
        if isOpen { drawFooter() }
    }

    private func drawMark(_ r: NSRect) {
        palette.accent.setFill()
        NSBezierPath(roundedRect: r, xRadius: 5, yRadius: 5).fill()
        strokeCheck(in: r, color: palette.onAccent, width: 1.7)
    }

    private func drawHeaderText() {
        let centerY = headerHeight / 2
        let left: CGFloat = 43
        let right = bounds.width - (isOpen ? 164 : 104)
        // 临时提示借用标题的位置，不碰正文。
        if let status {
            let width = max(1, right - left)
            let text = NSAttributedString(
                string: status,
                attributes: [
                    .font: NSFont.systemFont(ofSize: width < 105 ? 11 : 12, weight: .medium),
                    .foregroundColor: palette.accent,
                ])
            let height = min(headerHeight - 6, ceil(text.boundingRect(
                with: NSSize(width: width, height: 100), options: .usesLineFragmentOrigin).height))
            text.draw(
                with: NSRect(x: left, y: centerY - height / 2, width: width, height: height),
                options: [.usesLineFragmentOrigin, .truncatesLastVisibleLine])
            return
        }
        let title = NSAttributedString(
            string: "便签",
            attributes: [
                .font: NSFont.systemFont(ofSize: 13, weight: .semibold), .foregroundColor: palette.text,
            ])
        let titleSize = title.size()
        title.draw(at: NSPoint(x: left, y: centerY - titleSize.height / 2))
        guard total > 0 else { return }

        let ring = NSRect(x: left + ceil(titleSize.width) + 9, y: centerY - 6.5, width: 13, height: 13)
        let count = NSAttributedString(
            string: "\(done)/\(total)",
            attributes: [
                .font: NSFont.monospacedDigitSystemFont(ofSize: 11, weight: .medium),
                .foregroundColor: palette.muted,
            ])
        let countSize = count.size()
        if ring.maxX + 5 + countSize.width > right && ring.minX + countSize.width <= right {
            count.draw(at: NSPoint(x: ring.minX, y: centerY - countSize.height / 2))
            return
        }
        if done >= total {
            palette.accent.setFill()
            NSBezierPath(ovalIn: ring).fill()
            strokeCheck(in: ring, color: palette.onAccent, width: 1.4)
        } else {
            let track = NSBezierPath(ovalIn: ring.insetBy(dx: 1, dy: 1))
            track.lineWidth = 2
            palette.press.setStroke()
            track.stroke()
            if done > 0 {
                let arc = NSBezierPath()
                arc.appendArc(
                    withCenter: NSPoint(x: ring.midX, y: ring.midY), radius: 5.5, startAngle: -90,
                    endAngle: -90 + 360 * CGFloat(done) / CGFloat(total), clockwise: false)
                arc.lineWidth = 2
                arc.lineCapStyle = .round
                palette.accent.setStroke()
                arc.stroke()
            }
        }
        // 折叠且数字很长时只留圆环，避免压到按钮。
        if ring.maxX + 5 + countSize.width <= right {
            count.draw(at: NSPoint(x: ring.maxX + 5, y: centerY - countSize.height / 2))
        }
    }

    private func drawFooter() {
        let w = bounds.width
        let h = bounds.height
        palette.line.setFill()
        NSRect(x: 0, y: headerHeight, width: w, height: 0.5).fill(using: .sourceOver)
        palette.wash.setFill()
        NSBezierPath(roundedRect: NSRect(x: 12, y: h - 42, width: 223, height: 34), xRadius: 10, yRadius: 10)
            .fill()
        palette.edge.setFill()
        NSRect(x: 108, y: h - 32, width: 1, height: 14).fill(using: .sourceOver)
    }
}
