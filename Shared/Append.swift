import Foundation

struct Append: Codable {
    let text: String
    let todo: Bool
    static var channel: CFString { "io.github.kkkr0805.FloatingNote.\(getuid())" as CFString }
    var markdown: String? {
        let plain = text.replacingOccurrences(of: "\r\n", with: "\n")
            .replacingOccurrences(of: "\r", with: "\n").trimmingCharacters(in: .whitespacesAndNewlines)
        guard !plain.isEmpty, plain.utf8.count <= 64_000, !plain.contains("\0") else { return nil }
        if todo && plain.rangeOfCharacter(from: .newlines) != nil { return nil }
        return todo ? "- [ ] " + plain : plain
    }
}
