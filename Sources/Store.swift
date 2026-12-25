import Foundation

final class NoteStore {
    let url: URL
    private(set) var previous: String?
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
        previous = text
        return text
    }
    func write(_ text: String) throws -> Bool {
        guard let previous else { throw CocoaError(.fileReadUnknown) }
        if previous == text { return false }
        let disk = try Data(contentsOf: url)
        let keep = disk != Data(previous.utf8) && disk != Data(text.utf8)
        if keep {
            let time = ISO8601DateFormatter().string(from: Date()).replacingOccurrences(of: ":", with: "-")
            let copy = url.deletingLastPathComponent().appendingPathComponent("便签（外部修改 \(time)）.md")
            try disk.write(to: copy, options: .withoutOverwriting)
        }
        try text.write(to: url, atomically: true, encoding: .utf8)
        self.previous = text
        return keep
    }
}
