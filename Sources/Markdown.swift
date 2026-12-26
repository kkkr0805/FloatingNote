import Foundation

struct Line {
    let range: NSRange
    let marker: String
    let type: NoteAction
    let done: Bool
    var head: NSRange { NSRange(location: range.location, length: marker.utf16.count) }
    var body: NSRange { NSRange(location: NSMaxRange(head), length: range.length - head.length) }
    var nextMarker: String? {
        switch type {
        case .todo: return "- [ ] "
        case .bullet: return marker
        default: return nil
        }
    }
    init(_ text: NSString, at start: Int) {
        var a = 0
        var b = 0
        text.getLineStart(&a, end: nil, contentsEnd: &b, for: NSRange(location: start, length: 0))
        range = NSRange(location: a, length: b - a)
        let prefix = text.substring(with: NSRange(location: a, length: min(b - a, 7)))
        let found = Line.marks.first {
            prefix.hasPrefix($0.0) || ($0.1 == .todo && prefix == String($0.0.dropLast()))
        }
        type = found?.1 ?? .body
        marker = found.map { String($0.0.prefix(b - a)) } ?? ""
        done = type == .todo && marker.lowercased().contains("[x]")
    }
    private static let bold = try! NSRegularExpression(pattern: #"\*\*([^\n\r*]*)\*\*"#)
    func boldSpans(_ text: NSString) -> [NSTextCheckingResult] {
        Self.bold.matches(in: text as String, range: body)
    }
    func spansTouching(_ sel: NSRange, in text: NSString) -> [NSTextCheckingResult] {
        boldSpans(text).filter {
            if sel.length == 0 { return NSLocationInRange(sel.location, $0.range) }
            return NSIntersectionRange(sel, $0.range).length > 0
        }
    }
    func caret(_ pos: Int, from old: Int, in text: NSString) -> Int {
        if pos < body.location {
            if old == body.location && pos == old - 1 && head.location > 0 {
                return NSMaxRange(Line(text, at: head.location - 1).range)
            }
            return body.location
        }
        for span in boldSpans(text) {
            if pos == span.range.location + 1 || pos == NSMaxRange(span.range) - 1 {
                return old < pos ? pos + 1 : pos - 1
            }
        }
        return pos
    }
    static let marks: [(String, NoteAction)] = [
        ("# ", .h1), ("## ", .h2), ("### ", .h3),
        ("- [ ] ", .todo), ("- [x] ", .todo), ("- [X] ", .todo),
        ("* [ ] ", .todo), ("* [x] ", .todo), ("* [X] ", .todo),
        ("- ", .bullet), ("* ", .bullet), ("+ ", .bullet),
    ]
    static func all(in text: NSString, selection: NSRange? = nil) -> [Line] {
        let start = selection?.location ?? 0
        let last = selection.map { max(start, NSMaxRange($0) - 1) } ?? text.length
        var lines = [Line]()
        var offset = start
        repeat {
            let line = Line(text, at: offset)
            lines.append(line)
            guard NSMaxRange(line.range) < text.length else { break }
            let next = NSMaxRange(text.lineRange(for: NSRange(location: offset, length: 0)))
            guard next > offset else { break }
            offset = next
        } while offset <= last
        return lines
    }
}

struct Edit {
    let range: NSRange
    let value: String
    let selection: NSRange
    let changes: [PaintChange]?
    init(_ range: NSRange, _ value: String, _ selection: NSRange? = nil, changes: [PaintChange]? = nil) {
        self.changes = changes
        self.range = range
        self.value = value
        self.selection = selection ?? NSRange(location: range.location + value.utf16.count, length: 0)
    }
    static func style(_ action: NoteAction, in text: NSString, at sel: NSRange) -> Edit? {
        let lines = Line.all(in: text, selection: sel)
        guard let first = lines.first, let last = lines.last else { return nil }
        if action == .bold {
            guard lines.count == 1 else { return nil }
            let content = NSIntersectionRange(first.body, sel)
            let target =
                sel.length == 0
                ? NSRange(location: max(sel.location, first.body.location), length: 0) : content
            if sel.length > 0 && content.length == 0 { return nil }
            let spans = first.spansTouching(target, in: text)
            if !spans.isEmpty {
                let region = spans.reduce(target) { NSUnionRange($0, $1.range) }
                let raw = NSMutableString(string: text.substring(with: region))
                var markers = [Int]()
                for span in spans.reversed() {
                    for index in [NSMaxRange(span.range) - 2, span.range.location] {
                        raw.deleteCharacters(in: NSRange(location: index - region.location, length: 2))
                        markers.append(index)
                    }
                }
                func translated(_ offset: Int) -> Int {
                    offset - markers.reduce(0) { $0 + max(0, min(2, offset - $1)) }
                }
                let lo = translated(target.location)
                let hi = translated(NSMaxRange(target))
                return Edit(region, raw as String, NSRange(location: lo, length: hi - lo),
                    changes: markers.map { PaintChange(NSRange(location: $0, length: 2), "", formatting: true) })
            }
            let s = text.substring(with: target)
            return Edit(
                target, "**" + s + "**", NSRange(location: target.location + 2, length: target.length),
                changes: [NSMaxRange(target), target.location].map {
                    PaintChange(NSRange(location: $0, length: 0), "**", formatting: true)
                })
        }
        let convert = action != .body && !lines.allSatisfy { $0.type == action }
        let target = convert ? (Line.marks.first { $0.1 == action }?.0 ?? "") : ""
        let region = NSUnionRange(first.range, last.range)
        let out = NSMutableString(string: text.substring(with: region))
        var changes = [PaintChange]()
        for line in lines.reversed() {
            let head = NSRange(location: line.range.location - region.location, length: line.head.length)
            if convert && line.type == action { continue }
            out.replaceCharacters(in: head, with: target)
            changes.append(PaintChange(line.head, target, formatting: true))
        }
        let after: NSRange
        if sel.length == 0 {
            after = NSRange(
                location: max(first.body.location, sel.location) + out.length - region.length, length: 0)
        } else {
            after = NSRange(location: region.location, length: out.length)
        }
        return Edit(region, out as String, after, changes: changes)
    }
    static func enter(in text: NSString, at sel: NSRange) -> Edit? {
        guard sel.length == 0 else { return nil }
        let line = Line(text, at: sel.location)
        guard let next = line.nextMarker, sel.location >= line.body.location else { return nil }
        if text.substring(with: line.body).trimmingCharacters(in: .whitespaces).isEmpty {
            return Edit(line.range, "")
        }
        return Edit(sel, "\n" + next)
    }
    static func toggle(_ line: Line, keeping sel: NSRange) -> Edit? {
        guard line.type == .todo else { return nil }
        return Edit(NSRange(location: line.head.location + 3, length: 1), line.done ? " " : "x", sel)
    }
}
