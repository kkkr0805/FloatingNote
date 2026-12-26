import CryptoKit
import Foundation

private struct SavedPaint: Codable {
    let digest: Data
    let paint: PaintSet

    init(_ paint: PaintSet, for text: String) {
        digest = Data(SHA256.hash(data: Data(text.utf8)))
        self.paint = paint
    }
}

final class NoteStore {
    let url: URL
    private(set) var previous: String?
    private(set) var paint = PaintSet()
    private(set) var unsavedPaint = false
    private var colorURL: URL { url.deletingLastPathComponent().appendingPathComponent("颜色.json") }
    init(directory: URL) { url = directory.appendingPathComponent("便签.md") }
    func read() throws -> String {
        try FileManager.default.createDirectory(
            at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        let text: String
        do { text = try String(contentsOf: url, encoding: .utf8) } catch let error as CocoaError
            where error.code == .fileReadNoSuchFile
        {
            text = ""
            try Data().write(to: url, options: .withoutOverwriting)
        }
        // An external Markdown edit invalidates the original character offsets.
        paint = PaintSet()
        if let data = try? Data(contentsOf: colorURL),
            let versions = try? JSONDecoder().decode([SavedPaint].self, from: data),
            let saved = versions.first(where: { $0.digest == Data(SHA256.hash(data: Data(text.utf8))) }),
            saved.paint.isValid(length: text.utf16.count)
        {
            paint = saved.paint
        }
        previous = text
        return text
    }
    func write(_ text: String, paint next: PaintSet = PaintSet()) throws -> Bool {
        guard let previous else { throw CocoaError(.fileReadUnknown) }
        let changed = !previous.utf8.elementsEqual(text.utf8)
        guard changed || paint != next || unsavedPaint else { return false }
        var colorError: Error?
        if !next.spans.isEmpty || !paint.spans.isEmpty || unsavedPaint {
            // Stage offsets for both texts before replacing the Markdown file.
            // A restart between writes always finds the matching set of offsets.
            var versions = [SavedPaint(next, for: text)]
            if changed && !paint.spans.isEmpty { versions.append(SavedPaint(paint, for: previous)) }
            do {
                try JSONEncoder().encode(versions).write(to: colorURL, options: .atomic)
            } catch { colorError = error }
        }
        let keep = changed ? try writeMarkdown(text, previous: previous) : false
        self.previous = text
        paint = next
        unsavedPaint = colorError != nil
        if let colorError { throw colorError }
        return keep
    }
    private func writeMarkdown(_ text: String, previous: String) throws -> Bool {
        let disk = try Data(contentsOf: url)
        let keep = disk != Data(previous.utf8) && disk != Data(text.utf8)
        if keep {
            let time = ISO8601DateFormatter().string(from: Date()).replacingOccurrences(of: ":", with: "-")
            let copy = url.deletingLastPathComponent().appendingPathComponent("便签（外部修改 \(time)）.md")
            try disk.write(to: copy, options: .withoutOverwriting)
        }
        try text.write(to: url, atomically: true, encoding: .utf8)
        return keep
    }
}
