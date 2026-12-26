import AppKit

// Work in the window's unflipped coordinates. The dragged side moves, its
// opposite stays anchored even when the pointer passes a size limit.
struct ResizeEdge: OptionSet {
    let rawValue: Int
    static let left = ResizeEdge(rawValue: 1)
    static let right = ResizeEdge(rawValue: 2)
    static let bottom = ResizeEdge(rawValue: 4)
    static let top = ResizeEdge(rawValue: 8)

    static let rim: CGFloat = 8, grip: CGFloat = 23

    static func zones(in bounds: NSRect) -> [(NSRect, ResizeEdge)] {
        let w = bounds.width, h = bounds.height
        let corner: CGFloat = 18
        return [
            (NSRect(x: 0, y: corner, width: rim, height: h - 2 * corner), .left),
            (NSRect(x: w - rim, y: grip, width: rim, height: h - corner - grip), .right),
            (NSRect(x: corner, y: h - rim, width: w - 2 * corner, height: rim), .top),
            (NSRect(x: corner, y: 0, width: w - corner - grip, height: rim), .bottom),
            (NSRect(x: w - grip, y: 0, width: grip, height: grip), [.bottom, .right]),
            (NSRect(x: 0, y: 0, width: rim, height: corner), [.bottom, .left]),
            (NSRect(x: rim, y: 0, width: corner - rim, height: rim), [.bottom, .left]),
            (NSRect(x: 0, y: h - corner, width: rim, height: corner), [.top, .left]),
            (NSRect(x: rim, y: h - rim, width: corner - rim, height: rim), [.top, .left]),
            (NSRect(x: w - rim, y: h - corner, width: rim, height: corner), [.top, .right]),
            (NSRect(x: w - corner, y: h - rim, width: corner - rim, height: rim), [.top, .right]),
        ]
    }

    var cursor: NSCursor {
        if #available(macOS 15, *) {
            let position: NSCursor.FrameResizePosition
            switch self {
            case .left: position = .left
            case .right: position = .right
            case .bottom: position = .bottom
            case .top: position = .top
            case [.top, .left]: position = .topLeft
            case [.top, .right]: position = .topRight
            case [.bottom, .left]: position = .bottomLeft
            default: position = .bottomRight
            }
            return .frameResize(position: position, directions: .all)
        }
        if self == .top || self == .bottom { return .resizeUpDown }
        if self == .left || self == .right { return .resizeLeftRight }
        let symbol = contains(.top) == contains(.right)
            ? "arrow.up.right.and.arrow.down.left" : "arrow.up.left.and.arrow.down.right"
        guard let image = NSImage(systemSymbolName: symbol, accessibilityDescription: nil) else {
            return .crosshair
        }
        return NSCursor(image: image, hotSpot: NSPoint(x: image.size.width / 2, y: image.size.height / 2))
    }

    func resize(_ frame: NSRect, by offset: NSPoint, minimum: NSSize, screen: NSRect) -> NSRect {
        let space = screen.union(frame)
        var x = frame.minX, y = frame.minY, right = frame.maxX, top = frame.maxY
        if contains(.left) { x = max(space.minX, min(x + offset.x, right - minimum.width)) }
        if contains(.right) { right = min(space.maxX, max(right + offset.x, x + minimum.width)) }
        if contains(.bottom) { y = max(space.minY, min(y + offset.y, top - minimum.height)) }
        if contains(.top) { top = min(space.maxY, max(top + offset.y, y + minimum.height)) }
        return NSRect(x: x, y: y, width: right - x, height: top - y)
    }
}

final class ResizeBorder: NSView {
    private var drag: (edge: ResizeEdge, start: NSPoint, frame: NSRect, screen: NSRect)?
    override var mouseDownCanMoveWindow: Bool { false }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    func edge(at point: NSPoint) -> ResizeEdge? {
        guard !isHidden else { return nil }
        return ResizeEdge.zones(in: bounds).first(where: { $0.0.contains(point) })?.1
    }

    override func hitTest(_ point: NSPoint) -> NSView? {
        edge(at: convert(point, from: superview)) == nil ? nil : self
    }
    override func resetCursorRects() {
        super.resetCursorRects()
        guard !isHidden else { return }
        for (rect, side) in ResizeEdge.zones(in: bounds) {
            addCursorRect(rect, cursor: side.cursor)
        }
    }
    override func setFrameSize(_ newSize: NSSize) {
        super.setFrameSize(newSize)
        window?.invalidateCursorRects(for: self)
        needsDisplay = true
    }
    func handleDrag(_ event: NSEvent) -> Bool {
        switch event.type {
        case .leftMouseDown:
            drag = nil
            guard let window, let side = edge(at: convert(event.locationInWindow, from: nil)),
                let screen = window.screen ?? NSScreen.main else { return false }
            drag = (side, window.convertPoint(toScreen: event.locationInWindow),
                    window.frame, screen.visibleFrame)
        case .leftMouseDragged, .leftMouseUp:
            guard let drag, !isHidden, let window else { return false }
            let point = window.convertPoint(toScreen: event.locationInWindow)
            let delta = NSPoint(x: point.x - drag.start.x, y: point.y - drag.start.y)
            let next = drag.edge.resize(drag.frame, by: delta, minimum: window.minSize, screen: drag.screen)
            if window.frame != next { window.setFrame(next, display: true) }
            if event.type == .leftMouseUp { self.drag = nil }
        default: return false
        }
        return true
    }
    override func viewDidHide() {
        super.viewDidHide()
        drag = nil
    }

    override func draw(_ dirtyRect: NSRect) {
        let grip = NSBezierPath()
        for d: CGFloat in [4, 8, 12] {
            grip.move(to: NSPoint(x: bounds.maxX - 7 - d, y: 7))
            grip.line(to: NSPoint(x: bounds.maxX - 7, y: 7 + d))
        }
        grip.lineCapStyle = .round
        grip.lineWidth = 1.35
        (superview as? NoteSurface)?.muted.withAlphaComponent(0.58).setStroke()
        grip.stroke()
    }
}
