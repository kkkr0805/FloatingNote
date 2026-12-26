import AppKit

final class Editor: NSTextView, NSTextViewDelegate, NSTextStorageDelegate {
    weak var surface: NoteSurface?
    var onWrite: (String) -> Void = { _ in }
    var onFold: () -> Void = {}
    var onHide: () -> Void = {}
    var onQuit: () -> Void = {}
    var rows = [Line]()
    var totals = (done: 0, total: 0)
    var rendered = false
    var styling = false
    private var styledText = ""
    private var executingEdit = false
    private(set) var paint = PaintSet()
    private var editHint: NSRange?
    private var formatting: [PaintChange]?
    private var pendingPaint: PaintSet?
    private var text: NSString { string as NSString }
    private var fg: NSColor { surface?.textColor ?? .labelColor }
    private var tint: NSColor { surface?.accent ?? .controlAccentColor }
    private var dim: NSColor { surface?.muted ?? .secondaryLabelColor }
    private let normal = NSFont.systemFont(ofSize: 15)
    private var typing: [NSAttributedString.Key: Any] {
        [.font: normal, .foregroundColor: fg, .paragraphStyle: paragraph(.body)]
    }
    override var needsPanelToBecomeKey: Bool { true }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    init() {
        let storage = NSTextStorage()
        let manager = NSLayoutManager()
        let container = NSTextContainer(
            containerSize: NSSize(width: 340, height: CGFloat.greatestFiniteMagnitude))
        storage.addLayoutManager(manager)
        manager.addTextContainer(container)
        super.init(frame: NSRect(x: 0, y: 0, width: 340, height: 300), textContainer: container)
        container.widthTracksTextView = true
        container.lineFragmentPadding = 0
        isRichText = false
        importsGraphics = false
        allowsUndo = true
        drawsBackground = false
        usesFontPanel = false
        isAutomaticQuoteSubstitutionEnabled = false
        isAutomaticDashSubstitutionEnabled = false
        isAutomaticTextReplacementEnabled = false
        isAutomaticSpellingCorrectionEnabled = false
        isAutomaticLinkDetectionEnabled = false
        isContinuousSpellCheckingEnabled = false
        isVerticallyResizable = true
        isHorizontallyResizable = false
        minSize = .zero
        maxSize = NSSize(width: CGFloat.greatestFiniteMagnitude, height: CGFloat.greatestFiniteMagnitude)
        autoresizingMask = [.width]
        textContainerInset = NSSize(width: 2, height: 3)
        font = normal
        delegate = self
        storage.delegate = self
        for name in [Notification.Name.NSUndoManagerDidUndoChange, Notification.Name.NSUndoManagerDidRedoChange] {
            NotificationCenter.default.addObserver(self, selector: #selector(restorePaint), name: name, object: nil)
        }
        setAccessibilityLabel("便签正文")
    }
    required init?(coder: NSCoder) { fatalError() }

    func load(_ value: String, paint: PaintSet = PaintSet()) {
        styling = true
        string = value
        styledText = value
        self.paint = paint
        editHint = nil
        pendingPaint = nil
        styling = false
        setSelectedRange(NSRange(location: text.length, length: 0))
        undoManager?.removeAllActions()
        restyle()
    }
    func textStorage(_ textStorage: NSTextStorage, didProcessEditing mask: NSTextStorageEditActions,
                     range editedRange: NSRange, changeInLength delta: Int) {
        if !styling && mask.contains(.editedCharacters) { editHint = editedRange }
    }

    var currentColors: [PaintLayer: NoteTone] {
        paint.current(in: text, selection: selectedRange())
    }

    func applyPaint(_ layer: PaintLayer, _ tone: NoteTone?) {
        guard isEditable, !hasMarkedText() else { return }
        breakUndoCoalescing()
        let original = paint
        paint.set(layer, tone, text: text, selection: selectedRange())
        guard paint != original else { return }
        rememberPaint(original, inverse: paint)
        undoManager?.setActionName("更改颜色")
        restyle()
        onWrite(string)
    }

    // A native text edit may be undone before or after its color change. Restore
    // the offsets once the entire AppKit undo group has finished.
    private func rememberPaint(_ before: PaintSet, inverse: PaintSet) {
        undoManager?.registerUndo(withTarget: self) { editor in
            editor.pendingPaint = before
            editor.rememberPaint(inverse, inverse: before)
        }
    }
    @objc private func restorePaint(_ event: Notification) {
        guard let restored = pendingPaint, (event.object as? UndoManager) === undoManager else { return }
        pendingPaint = nil
        guard restored.isValid(length: text.length) else { return }
        paint = restored
        restyle()
        onWrite(string)
    }
    func textDidChange(_ notification: Notification) {
        guard !styling, !hasMarkedText() else { return }
        restyle()
        onWrite(string)
    }
    override func unmarkText() {
        super.unmarkText()
        if !hasMarkedText() && rendered && !styling {
            restyle()
            onWrite(string)
        }
    }
    func textView(
        _ view: NSTextView, willChangeSelectionFromCharacterRange old: NSRange, toCharacterRange next: NSRange
    ) -> NSRange {
        guard rendered, !executingEdit, !styling, !hasMarkedText(), styledText == string,
            next.location <= text.length, NSMaxRange(next) <= text.length
        else { return next }
        if next.length == 0 {
            let row = Line(text, at: next.location)
            return NSRange(location: row.caret(next.location, from: old.location, in: text), length: 0)
        }
        var a = next.location
        var b = NSMaxRange(next)
        let first = Line(text, at: a)
        let last = Line(text, at: b)
        if a > first.head.location && a < first.body.location { a = first.body.location }
        if b > last.head.location && b < last.body.location { b = last.body.location }
        for span in first.boldSpans(text) {
            if a == span.range.location + 1 { a -= 1 }
            if a == NSMaxRange(span.range) - 1 { a += 1 }
        }
        for span in last.boldSpans(text) {
            if b == span.range.location + 1 { b -= 1 }
            if b == NSMaxRange(span.range) - 1 { b += 1 }
        }
        return NSRange(location: a, length: max(0, b - a))
    }
    func textViewDidChangeSelection(_ notification: Notification) {
        if rendered && !styling && !hasMarkedText() { refreshControls() }
    }
    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        if rendered { restyle() }
    }
    func refreshControls() {
        guard let surface, selectedRange().location <= text.length else { return }
        let line = Line(text, at: selectedRange().location)
        surface.updateInk(currentColors[.ink])
        var active: Set<NoteAction> = [line.type]
        if !line.spansTouching(selectedRange(), in: text).isEmpty { active.insert(.bold) }
        surface.update(
            done: totals.done, total: totals.total, folded: surface.frame.height < 90, active: active)
    }
    private func paragraph(_ type: NoteAction) -> NSParagraphStyle {
        let s = NSMutableParagraphStyle()
        s.lineSpacing = 3
        s.paragraphSpacing = 7
        s.minimumLineHeight = 21
        switch type {
        case .h1:
            s.paragraphSpacing = 10
            s.minimumLineHeight = 32
        case .h2:
            s.paragraphSpacingBefore = 7
            s.paragraphSpacing = 8
            s.minimumLineHeight = 27
        case .h3:
            s.paragraphSpacingBefore = 5
            s.paragraphSpacing = 7
            s.minimumLineHeight = 23
        case .todo: s.headIndent = 24
        case .bullet: s.headIndent = 18
        default: break
        }
        return s
    }
    func restyle() {
        guard let storage = textStorage, !styling, !hasMarkedText() else { return }
        styling = true
        defer { styling = false }
        insertionPointColor = tint
        selectedTextAttributes = [.backgroundColor: tint.withAlphaComponent(0.21)]
        if !paint.spans.isEmpty && !styledText.utf8.elementsEqual(string.utf8) {
            let original = paint
            let old = styledText as NSString
            let changes = formatting ?? [PaintChange.between(old, text, hint: editHint)]
            paint.change(changes, in: text)
            if let history = undoManager, !history.isUndoing, !history.isRedoing {
                // Keep native typing groups intact when replaying the edit is lossless.
                // Deleting plain text beside a color can look like an unchanged span,
                // yet reinsertion would inherit the color. Test the inverse as well.
                var reversible = false
                if formatting == nil, let change = changes.first {
                    let inserted = NSRange(location: change.old.location, length: change.count)
                    var restored = paint
                    restored.change([PaintChange(inserted, old.substring(with: change.old))], in: old)
                    reversible = restored == original
                }
                if !reversible { rememberPaint(original, inverse: paint) }
            }
        }
        editHint = nil
        styledText = string
        rows = Line.all(in: text)
        totals = (rows.filter { $0.done }.count, rows.filter { $0.type == .todo }.count)
        storage.beginEditing()
        let plain = typing
        storage.setAttributes(plain, range: NSRange(location: 0, length: storage.length))
        for line in rows where line.range.length > 0 {
            let size: CGFloat
            switch line.type {
            case .h1: size = 25
            case .h2: size = 20
            case .h3: size = 17
            default: size = 15
            }
            let font =
                size == 15 ? normal : NSFont.systemFont(ofSize: size, weight: size == 25 ? .bold : .semibold)
            let style = paragraph(line.type)
            var attrs: [NSAttributedString.Key: Any] = [
                .font: font, .paragraphStyle: style, .foregroundColor: line.done ? dim : fg,
            ]
            if line.done {
                attrs[.strikethroughStyle] = NSUnderlineStyle.single.rawValue
                attrs[.strikethroughColor] = dim
            }
            let end = NSMaxRange(line.range)
            let full = NSRange(
                location: line.range.location, length: line.range.length + (end < storage.length ? 1 : 0))
            storage.setAttributes(attrs, range: full)
        }
        paint.render(storage)
        for line in rows where line.range.length > 0 {
            let font = storage.attribute(.font, at: line.range.location, effectiveRange: nil) as? NSFont ?? normal
            let size = font.pointSize
            if line.head.length > 0 {
                let width: CGFloat = line.type == .todo ? 24 : line.type == .bullet ? 18 : 0.5
                hide(line.head, on: storage, width: width, font: font)
            }
            for m in line.boldSpans(text) {
                storage.addAttribute(
                    .font, value: NSFont.systemFont(ofSize: size, weight: .bold), range: m.range(at: 1))
                hide(NSRange(location: m.range.location, length: 2), on: storage, width: 0.25, font: font)
                hide(
                    NSRange(location: NSMaxRange(m.range) - 2, length: 2), on: storage, width: 0.25,
                    font: font)
            }
        }
        storage.endEditing()
        typingAttributes = plain
        rendered = true
        needsDisplay = true
        refreshControls()
    }
    private func hide(_ range: NSRange, on store: NSTextStorage, width: CGFloat, font: NSFont) {
        let monospace = NSFont.monospacedSystemFont(ofSize: font.pointSize, weight: .regular)
        let advance = ("M" as NSString).size(withAttributes: [.font: monospace]).width
        let kern = (width / CGFloat(range.length)) - advance
        store.removeAttribute(.backgroundColor, range: range)
        store.addAttributes(
            [.font: monospace, .foregroundColor: NSColor.clear, .kern: kern, .strikethroughStyle: 0],
            range: range)
    }
    func box(for row: Line) -> NSRect {
        guard let lm = layoutManager, row.head.location < text.length else { return .zero }
        let g = lm.glyphIndexForCharacter(at: row.head.location)
        let line = lm.lineFragmentRect(forGlyphAt: g, effectiveRange: nil)
        let origin = textContainerOrigin
        let centerY = line.minY + origin.y + lm.location(forGlyphAt: g).y - 5.5
        return NSRect(x: origin.x + 1, y: round(centerY - 7.5), width: 15, height: 15)
    }
    func highlightRect(_ range: NSRange) -> NSRect {
        guard let lm = layoutManager, NSMaxRange(range) <= text.length else { return .zero }
        let rect: NSRect
        if range.location == text.length {
            if let container = textContainer { lm.ensureLayout(for: container) }
            rect = lm.extraLineFragmentRect
        } else {
            let first = lm.glyphIndexForCharacter(at: range.location)
            let last = lm.glyphIndexForCharacter(at: max(range.location, NSMaxRange(range) - 1))
            rect = lm.lineFragmentRect(forGlyphAt: first, effectiveRange: nil)
                .union(lm.lineFragmentRect(forGlyphAt: last, effectiveRange: nil))
        }
        let spacing: CGFloat
        if NSMaxRange(range) < text.length,
            let style = textStorage?.attribute(.paragraphStyle, at: range.location,
                                               effectiveRange: nil) as? NSParagraphStyle {
            spacing = style.paragraphSpacing
        } else {
            spacing = 0
        }
        return NSRect(x: 0, y: rect.minY + textContainerOrigin.y - 1,
                      width: bounds.width, height: max(21, rect.height - spacing) + 2)
    }
    override func draw(_ dirtyRect: NSRect) {
        var visible = paint
        if hasMarkedText() && !visible.spans.isEmpty {
            visible.change([PaintChange.between(styledText as NSString, text, hint: editHint)], in: text)
        }
        for span in visible.spans where span.layer == .row {
            let rect = highlightRect(span.range)
            guard dirtyRect.intersects(rect) else { continue }
            span.tone.row.setFill()
            NSBezierPath(roundedRect: rect, xRadius: 5, yRadius: 5).fill()
        }
        super.draw(dirtyRect)
        if string.isEmpty && !hasMarkedText() {
            ("记点什么…" as NSString).draw(
                at: NSPoint(x: 3, y: 4), withAttributes: [.font: normal, .foregroundColor: dim])
        }
        let visibleRows = hasMarkedText() ? Line.all(in: text) : rows
        for row in visibleRows where row.type == .todo || row.type == .bullet {
            let r = box(for: row)
            guard dirtyRect.intersects(r) else { continue }
            if row.type == .bullet {
                tint.setFill()
                NSBezierPath(ovalIn: r.insetBy(dx: 5, dy: 5).offsetBy(dx: -2, dy: 0)).fill()
            } else if row.done {
                tint.setFill()
                NSBezierPath(roundedRect: r, xRadius: 4.5, yRadius: 4.5).fill()
                let path = NSBezierPath()
                path.move(to: NSPoint(x: r.minX + 3.6, y: r.midY))
                path.line(to: NSPoint(x: r.minX + 6.5, y: r.maxY - 4.9))
                path.line(to: NSPoint(x: r.maxX - 3.3, y: r.minY + 4.6))
                path.lineWidth = 1.7
                path.lineJoinStyle = .round
                path.lineCapStyle = .round
                (effectiveAppearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua
                    ? NSColor.black : .white).setStroke()
                path.stroke()
            } else {
                let path = NSBezierPath(roundedRect: r.insetBy(dx: 0.65, dy: 0.65), xRadius: 4, yRadius: 4)
                path.lineWidth = 1.3
                dim.withAlphaComponent(0.72).setStroke()
                path.stroke()
            }
        }
    }
    override func mouseDown(with event: NSEvent) {
        if !hasMarkedText() {
            let point = convert(event.locationInWindow, from: nil)
            for row in rows where row.type == .todo {
                if box(for: row).insetBy(dx: -4, dy: -4).contains(point) {
                    apply(Edit.toggle(row, keeping: selectedRange()), scroll: false)
                    return
                }
            }
        }
        super.mouseDown(with: event)
    }
    func apply(_ edit: Edit?, scroll: Bool = true) {
        guard isEditable, let e = edit, !hasMarkedText(), NSMaxRange(e.range) <= text.length else { return }
        executingEdit = true
        defer { executingEdit = false }
        breakUndoCoalescing()
        guard shouldChangeText(in: e.range, replacementString: e.value) else { return }
        formatting = e.changes
        defer { formatting = nil }
        textStorage?.replaceCharacters(in: e.range, with: e.value)
        setSelectedRange(e.selection)
        didChangeText()
        breakUndoCoalescing()
        if scroll { scrollRangeToVisible(e.selection) }
    }
    func format(_ action: NoteAction) {
        guard !hasMarkedText() else { return }
        window?.makeKey()
        window?.makeFirstResponder(self)
        apply(Edit.style(action, in: text, at: selectedRange()))
    }
    override func insertNewline(_ sender: Any?) {
        if !hasMarkedText(), let edit = Edit.enter(in: text, at: selectedRange()) {
            apply(edit)
        } else {
            super.insertNewline(sender)
        }
    }
    override func deleteBackward(_ sender: Any?) {
        let sel = selectedRange()
        if !hasMarkedText() && sel.length == 0 && sel.location <= text.length {
            let line = Line(text, at: sel.location)
            for match in line.boldSpans(text)
            where sel.location == match.range.location + 2 || sel.location == NSMaxRange(match.range) {
                let inside = NSRange(location: sel.location - 2, length: 0)
                apply(Edit.style(.bold, in: text, at: inside))
                return
            }
            if line.head.length > 0 && line.body.location == sel.location {
                apply(Edit(line.head, ""))
                return
            }
        }
        super.deleteBackward(sender)
    }
    override func cancelOperation(_ sender: Any?) { onFold() }
    override func paste(_ sender: Any?) {
        if let s = NSPasteboard.general.string(forType: .string) {
            insertText(
                s.replacingOccurrences(of: "\r\n", with: "\n").replacingOccurrences(of: "\r", with: "\n"),
                replacementRange: selectedRange())
        } else {
            super.pasteAsPlainText(sender)
        }
    }
    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        if isHiddenOrHasHiddenAncestor { return false }
        if hasMarkedText() { return super.performKeyEquivalent(with: event) }
        let mods = event.modifierFlags.intersection([.command, .control, .option, .shift])
        let key = event.charactersIgnoringModifiers?.lowercased() ?? ""
        if mods == [.command, .shift] {
            switch key {
            case "t": format(.todo)
            case "l": format(.bullet)
            case "z": undoManager?.redo()
            default: return super.performKeyEquivalent(with: event)
            }
            return true
        }
        if mods == .command {
            switch key {
            case "0": format(.body)
            case "1": format(.h1)
            case "2": format(.h2)
            case "3": format(.h3)
            case "b": format(.bold)
            case "a": selectAll(nil)
            case "v": paste(nil)
            case "x": cut(nil)
            case "c": copy(nil)
            case "z": undoManager?.undo()
            case "w": onHide()
            case "q": onQuit()
            case "\r":
                let line = Line(text, at: selectedRange().location)
                if line.type == .todo {
                    apply(Edit.toggle(line, keeping: selectedRange()))
                } else {
                    format(.todo)
                }
            default: return super.performKeyEquivalent(with: event)
            }
            return true
        }
        return super.performKeyEquivalent(with: event)
    }
}
