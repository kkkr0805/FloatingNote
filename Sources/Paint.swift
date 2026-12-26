import AppKit

enum PaintLayer: String, CaseIterable, Codable { case ink, marker, row }

enum NoteTone: String, CaseIterable, Codable {
    case red, orange, gold, green, teal, blue, purple, pink
    var title: String {
        switch self {
        case .red: return "红色"
        case .orange: return "橙色"
        case .gold: return "黄色"
        case .green: return "绿色"
        case .teal: return "青色"
        case .blue: return "蓝色"
        case .purple: return "紫色"
        case .pink: return "粉色"
        }
    }

    private var ramp: (UInt32, UInt32, UInt32, UInt32, UInt32, UInt32) {
        switch self {
        case .red:    return (0xB52232, 0xFF989F, 0xFFCFCE, 0x693339, 0xFFE9E8, 0x47282F)
        case .orange: return (0xA74204, 0xFFAF79, 0xFFDCB7, 0x623F25, 0xFFF0DE, 0x462F21)
        case .gold:   return (0x856000, 0xFFDB65, 0xFFE88A, 0x5F501E, 0xFFF5C6, 0x40381F)
        case .green:  return (0x117445, 0x81DCA7, 0xBCF0CE, 0x21533B, 0xDFF7E7, 0x203D30)
        case .teal:   return (0x006D76, 0x6EDAE0, 0xB0ECEB, 0x175259, 0xDCF6F4, 0x183D40)
        case .blue:   return (0x1859B9, 0x94C4FF, 0xC6E1FF, 0x294D76, 0xE4F0FF, 0x22364F)
        case .purple: return (0x7038BE, 0xC9ACFF, 0xE3D3FF, 0x503875, 0xF0E9FF, 0x392D50)
        case .pink:   return (0xA92270, 0xFFA6D7, 0xFFD2E6, 0x6C3051, 0xFFEBF4, 0x49273B)
        }
    }

    var ink: NSColor { color(ramp.0, ramp.1) }
    var marker: NSColor { color(ramp.2, ramp.3) }
    var row: NSColor { color(ramp.4, ramp.5) }
    private func color(_ light: UInt32, _ dark: UInt32) -> NSColor {
        NSColor(name: nil) { appearance in
            let n = appearance.bestMatch(from: [.darkAqua,.aqua]) == .darkAqua ? dark : light
            return NSColor(srgbRed: CGFloat(n >> 16) / 255, green: CGFloat(n >> 8 & 255) / 255,
                           blue: CGFloat(n & 255) / 255, alpha: 1)
        }
    }
}

// All positions are UTF-16 offsets, like NSTextView selections. Ranges never include line breaks.
struct PaintSpan: Hashable, Codable {
    var range: NSRange
    let layer: PaintLayer
    let tone: NoteTone

    func clipped(to area: NSRange) -> PaintSpan? {
        let overlap = NSIntersectionRange(range, area)
        guard overlap.length > 0 else { return nil }
        var part = self
        part.range = NSRange(location: overlap.location - area.location, length: overlap.length)
        return part
    }
}

struct PaintSet: Hashable, Codable {
    var spans: [PaintSpan] = []

    func isValid(length: Int) -> Bool {
        spans.allSatisfy {
            let r = $0.range
            return r.location >= 0 && r.location <= length && r.length >= 0 && r.length <= length - r.location
        }
    }

    func current(in text: NSString, selection: NSRange) -> [PaintLayer: NoteTone] {
        guard !spans.isEmpty, NSMaxRange(selection) <= text.length else { return [:] }
        let line = Line(text, at: selection.location)
        let offset = max(line.body.location, selection.location)
        let point = offset == NSMaxRange(line.range) && line.body.length > 0 ? offset - 1 : offset
        var result = [PaintLayer: NoteTone]()
        for s in spans {
            if s.layer == .row ? s.range.location == line.range.location :
                (NSLocationInRange(point, s.range) || (s.range.length == 0 && point == s.range.location)) {
                result[s.layer] = s.tone
            }
        }
        return result
    }

    mutating func set(_ layer: PaintLayer, _ tone: NoteTone?, text: NSString, selection: NSRange) {
        guard NSMaxRange(selection) <= text.length else { return }
        for line in Line.all(in: text, selection: selection) {
            let target: NSRange
            if layer == .row { target = line.range }
            else if selection.length == 0 { target = line.body }
            else {
                target = NSIntersectionRange(line.body, selection)
                if target.length == 0 { continue }
            }
            var next = [PaintSpan]()
            for s in spans {
                let a = s.range.location, b = NSMaxRange(s.range)
                let start = target.location, end = NSMaxRange(target)
                guard s.layer == layer, s.range == target || (a < end && start < b) else {
                    next.append(s)
                    continue
                }
                if a < start {
                    next.append(PaintSpan(range: NSRange(location: a, length: start-a), layer: layer, tone: s.tone))
                }
                if end < b {
                    next.append(PaintSpan(range: NSRange(location: end, length: b-end), layer: layer, tone: s.tone))
                }
            }
            if let tone { next.append(PaintSpan(range: target, layer: layer, tone: tone)) }
            spans = next
        }
        coalesce()
    }

    private mutating func coalesce() {
        let sorted = spans.sorted {
            if $0.layer != $1.layer { return $0.layer.rawValue < $1.layer.rawValue }
            return $0.range.location < $1.range.location
        }
        spans.removeAll(keepingCapacity: true)
        for s in sorted {
            if let last = spans.last, last.layer == s.layer, last.tone == s.tone,
               NSMaxRange(last.range) == s.range.location, s.layer != .row {
                spans[spans.count-1].range.length += s.range.length
            } else { spans.append(s) }
        }
    }

    // AppKit reports native edits directly. Formatting commands supply one change per inserted
    // or removed marker, so two identical adjacent paragraphs cannot swap their colors.
    mutating func change(_ changes: [PaintChange], in newText: NSString) {
        guard !spans.isEmpty else { return }
        for c in changes {
            spans = spans.compactMap { span -> PaintSpan? in
                guard let range = c.transform(span.range) else { return nil }
                return PaintSpan(range: range, layer: span.layer, tone: span.tone)
            }
        }
        var drawnRows = Set<Int>()
        var next = [PaintSpan]()
        for s in spans where NSMaxRange(s.range) <= newText.length {
            for line in Line.all(in: newText, selection: s.range) {
                if s.layer == .row {
                    if drawnRows.insert(line.range.location).inserted {
                        next.append(PaintSpan(range: line.range, layer: .row, tone: s.tone))
                    }
                } else {
                    let range = NSIntersectionRange(s.range,line.body)
                    if range.length > 0 {
                        next.append(PaintSpan(range: range, layer: s.layer, tone: s.tone))
                    } else if line.body.length == 0 && NSMaxRange(s.range) == line.body.location {
                        next.append(PaintSpan(range: line.body, layer: s.layer, tone: s.tone))
                    }
                }
            }
        }
        spans = next
        coalesce()
    }

    func removing(_ removed: [NSRange], remaining: String) -> PaintSet {
        var result = self
        result.change(removed.reversed().map { PaintChange($0,"") }, in: remaining as NSString)
        return result
    }

    func render(_ text: NSMutableAttributedString) {
        guard isValid(length: text.length) else { return }
        for span in spans where span.layer != .row && span.range.length > 0 {
            if span.layer == .ink {
                text.addAttribute(.foregroundColor, value: span.tone.ink, range: span.range)
            } else {
                text.addAttribute(.backgroundColor, value: span.tone.marker, range: span.range)
            }
        }
    }
}

struct PaintChange {
    let old: NSRange
    let count: Int
    let extend: Bool
    let formatting: Bool
    init(_ old: NSRange, _ inserted: String, formatting: Bool = false) {
        self.old = old
        self.formatting = formatting
        count = inserted.utf16.count
        extend = !formatting && inserted.rangeOfCharacter(from: .newlines) == nil
    }

    func transform(_ r: NSRange) -> NSRange? {
        let a = r.location, b = NSMaxRange(r)
        let i = old.location, j = NSMaxRange(old)
        let delta = count - old.length
        if formatting && old == r { return NSRange(location: i, length: count) }
        if old.length == 0 && extend && i > a && i <= b {
            return NSRange(location:a, length:r.length+count)
        }
        if old.length == 0 && extend && a == i && r.length == 0 {
            return NSRange(location:a, length:count)
        }
        if a >= j { return NSRange(location:a+delta, length:r.length) }
        if b <= i { return r }
        let inherits = extend && a <= i && j <= b
        let lo = a < i ? a : (inherits ? i : i+count)
        let hi = b > j ? b+delta : (inherits ? i+count : i)
        return hi > lo ? NSRange(location:lo,length:hi-lo) : nil
    }

    static func between(_ old: NSString, _ new: NSString, hint: NSRange?) -> PaintChange {
        let delta = new.length - old.length
        if let hint, NSMaxRange(hint) <= new.length, hint.length >= delta {
            let replaced = NSRange(location: hint.location,length:hint.length-delta)
            if old.replacingCharacters(in: replaced, with: new.substring(with: hint)) == (new as String) {
                return PaintChange(replaced,new.substring(with: hint))
            }
        }
        var start = 0, end = old.length, after = new.length
        while start < min(end,after) && old.character(at:start) == new.character(at:start) { start += 1 }
        while end > start && after > start && old.character(at:end-1) == new.character(at:after-1) {
            end -= 1
            after -= 1
        }
        return PaintChange(NSRange(location:start,length:end-start),
                           new.substring(with:NSRange(location:start,length:after-start)))
    }
}
