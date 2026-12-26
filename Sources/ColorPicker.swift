import AppKit

final class ColorPicker: NSView {
    override var isFlipped: Bool { true }
    override func draw(_ dirtyRect: NSRect) {
        NSColor.windowBackgroundColor.setFill()
        bounds.fill()
    }
    init(hasSelection: Bool, current: [PaintLayer: NoteTone],
         choose: @escaping (PaintLayer, NoteTone?) -> Void) {
        super.init(frame: NSRect(x: 0, y: 0, width: 333, height: 143))
        let scope = NSTextField(labelWithString: hasSelection ? "字色和底色只应用到选中的文字" : "未选中文字，将为当前行改色")
        scope.font = .systemFont(ofSize: 12)
        scope.textColor = .secondaryLabelColor
        scope.frame = NSRect(x: 15, y: 10, width: 306, height: 18)
        addSubview(scope)
        for (index, layer) in PaintLayer.allCases.enumerated() {
            let name = layer == .ink ? "文字颜色" : layer == .marker ? "文字底色" : "整行高亮"
            let y = 34 + CGFloat(index * 34)
            let label = NSTextField(labelWithString: name)
            label.font = .systemFont(ofSize: 12, weight: .medium)
            label.frame = NSRect(x: 13, y: y + 5, width: 56, height: 20)
            addSubview(label)
            let tones: [NoteTone?] = NoteTone.allCases + [nil]
            for (column, tone) in tones.enumerated() {
                let button = Swatch(frame: NSRect(x: 73 + CGFloat(column * 28), y: y, width: 27, height: 27))
                button.isBordered = false
                button.setButtonType(.momentaryChange)
                button.title = ""
                button.refusesFirstResponder = true
                button.layerKind = layer
                button.tone = tone
                button.chosen = current[layer] == tone && tone != nil
                let tip = tone.map { name + " · " + $0.title } ?? "清除" + name
                button.toolTip = tip
                button.setAccessibilityLabel(tip)
                button.setAccessibilitySelected(button.chosen)
                button.target = button
                button.action = #selector(Swatch.pick)
                button.choose = { choose(layer, tone) }
                addSubview(button)
            }
        }
    }
    required init?(coder: NSCoder) { fatalError() }
}

private final class Swatch: NSButton {
    var layerKind = PaintLayer.ink
    var tone: NoteTone?
    var chosen = false
    var choose: () -> Void = {}
    @objc func pick() { choose() }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    private var hovering = false { didSet { needsDisplay = true } }
    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        trackingAreas.filter { $0.owner === self }.forEach(removeTrackingArea)
        addTrackingArea(NSTrackingArea(rect: .zero,
            options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect], owner: self, userInfo: nil))
    }
    override func mouseEntered(with event: NSEvent) { hovering = true }
    override func mouseExited(with event: NSEvent) { hovering = false }

    override func draw(_ dirtyRect: NSRect) {
        let face = NSBezierPath(roundedRect: bounds.insetBy(dx: 3.5, dy: 3.5), xRadius: 5, yRadius: 5)
        if let tone {
            (layerKind == .ink ? tone.ink : layerKind == .marker ? tone.marker : tone.row).setFill()
            face.fill()
            tone.ink.withAlphaComponent(0.25).setStroke()
            face.stroke()
        } else {
            NSColor.tertiaryLabelColor.setStroke()
            face.stroke()
            NSColor.secondaryLabelColor.setStroke()
            let slash = NSBezierPath()
            slash.move(to: NSPoint(x: 7, y: 20))
            slash.line(to: NSPoint(x: 20, y: 7))
            slash.lineWidth = 1.5
            slash.stroke()
        }
        if chosen || hovering || isHighlighted {
            (tone?.ink ?? .labelColor).setStroke()
            let ring = NSBezierPath(roundedRect: bounds.insetBy(dx: 1, dy: 1), xRadius: 7, yRadius: 7)
            ring.lineWidth = chosen || isHighlighted ? 1.5 : 0.7
            ring.stroke()
        }
    }
}
