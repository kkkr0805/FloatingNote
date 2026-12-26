import Foundation

struct CompletedItem: Codable, Hashable {
    let title: String
    let context: String
    var colors: PaintSet? = nil
    var unstyled: CompletedItem { CompletedItem(title: title, context: context) }
}

struct HistoryDay {
    let key: String
    let title: String
    let items: [CompletedItem]
}

struct DailyList {
    var completed: [CompletedItem] = []
    var removed: [NSRange] = []

    init(_ value: String, paint: PaintSet = PaintSet()) {
        let text = value as NSString
        var headings = ["", "", ""]
        for line in Line.all(in: text) {
            let level: Int
            switch line.type {
            case .h1: level = 0
            case .h2: level = 1
            case .h3: level = 2
            case .todo where line.done: level = 3
            default: continue
            }
            let title = text.substring(with: line.body).trimmingCharacters(in: .whitespaces)
            if level < 3 {
                headings[level] = title
                for i in (level + 1)..<3 { headings[i] = "" }
            } else if !title.isEmpty {
                let context = headings.filter { !$0.isEmpty }.joined(separator: " / ")
                let range = text.range(of: title, options: .literal, range: line.body)
                let colors = PaintSet(spans: paint.spans.compactMap { $0.clipped(to: range) })
                completed.append(CompletedItem(title: title, context: context,
                    colors: colors.spans.isEmpty ? nil : colors))
                removed.append(text.lineRange(for: NSRange(location: line.range.location, length: 0)))
            }
        }
    }
    func matching(_ recorded: [CompletedItem]) -> DailyList {
        var counts = recorded.reduce(into: [CompletedItem: Int]()) { $0[$1.unstyled, default: 0] += 1 }
        var found = DailyList("")
        for (item, range) in zip(completed, removed) where counts[item.unstyled, default: 0] > 0 {
            counts[item.unstyled, default: 0] -= 1
            found.completed.append(item)
            found.removed.append(range)
        }
        return found
    }
    func remaining(in value: String) -> String {
        let result = NSMutableString(string: value)
        for range in removed.reversed() { result.deleteCharacters(in: range) }
        return result as String
    }
    func mappedSelection(_ range: NSRange) -> NSRange {
        func shift(_ pos: Int) -> Int {
            pos - removed.reduce(0) { $0 + min($1.length, max(0, pos - $1.location)) }
        }
        let start = shift(range.location)
        return NSRange(location: start, length: shift(NSMaxRange(range)) - start)
    }
}

final class Archive {
    private struct Record: Codable, Equatable {
        var day: String
        var today: [CompletedItem] = []
        var past: [String: [CompletedItem]] = [:]
        var pending: [CompletedItem]? = nil
    }
    let url: URL
    private var record: Record
    static func key(_ date: Date) -> String {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .current
        let c = calendar.dateComponents([.year, .month, .day], from: date)
        return String(format: "%04d-%02d-%02d", c.year!, c.month!, c.day!)
    }
    init(store: NoteStore, now: Date) throws {
        url = store.url.deletingLastPathComponent().appendingPathComponent("完成记录.json")
        if FileManager.default.fileExists(atPath: url.path) {
            record = try JSONDecoder().decode(Record.self, from: Data(contentsOf: url))
        } else {
            let stamp = try store.url.resourceValues(forKeys: [.contentModificationDateKey])
                .contentModificationDate
            let day = Self.key(min(stamp ?? now, now))
            record = Record(day: day)
        }
    }
    private func commit(_ next: Record) throws {
        if next == record && FileManager.default.fileExists(atPath: url.path) { return }
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        try encoder.encode(next).write(to: url, options: .atomic)
        record = next
    }
    func needsRollover(_ now: Date) -> Bool {
        record.pending != nil || record.day < Self.key(now)
    }
    func update(_ text: String, paint: PaintSet = PaintSet()) throws {
        let tasks = DailyList(text, paint: paint).completed
        guard tasks != record.today || !FileManager.default.fileExists(atPath: url.path) else { return }
        var next = record
        next.today = tasks
        try commit(next)
    }

    // Record the transition before trimming the note. An interrupted move resumes
    // without appending the same tasks a second time.
    @discardableResult
    func rollover(_ store: NoteStore, now: Date, edited: String? = nil, editedPaint: PaintSet? = nil) throws -> DailyList? {
        guard let original = store.previous else { throw CocoaError(.fileReadUnknown) }
        guard needsRollover(now) else { return nil }
        let day = Self.key(now)
        let text = edited ?? original
        if record.pending == nil {
            let prior = DailyList(original, paint: store.paint).completed
            var next = record
            if !prior.isEmpty {
                next.past[record.day, default: []].append(contentsOf: prior)
            }
            next.today = []
            next.pending = prior
            try commit(next)
        }
        // A new edit may have arrived during composition or after a failed save.
        // Remove only occurrences already committed to history.
        let tasks = DailyList(text).matching(record.pending ?? [])
        let remaining = tasks.remaining(in: text)
        let colors = (editedPaint ?? store.paint).removing(tasks.removed, remaining: remaining)
        _ = try store.write(remaining, paint: colors)
        var settled = record
        settled.day = max(day, record.day)
        settled.pending = nil
        settled.today = DailyList(remaining, paint: colors).completed
        try commit(settled)
        return tasks
    }
    func history(now: Date) -> [HistoryDay] {
        var items = record.past
        if !record.today.isEmpty { items[record.day, default: []].append(contentsOf: record.today) }
        let today = Self.key(now)
        let parser = DateFormatter()
        parser.locale = Locale(identifier: "en_US_POSIX")
        parser.dateFormat = "yyyy-MM-dd"
        let label = DateFormatter()
        label.locale = Locale(identifier: "zh_CN")
        label.calendar = Calendar(identifier: .gregorian)
        return items.keys.sorted(by: >).map { key in
            label.dateFormat = key == today ? "'今天 · 'M月d日" : "yyyy年M月d日 E"
            let title = parser.date(from: key).map { label.string(from: $0) } ?? key
            return HistoryDay(key: key, title: title, items: items[key] ?? [])
        }
    }
}
