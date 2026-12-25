import Foundation

final class Receiver {
    private let insert: (String) -> String
    private var port: CFMessagePort?
    init?(_ insert: @escaping (String) -> String) {
        self.insert = insert
        var context = CFMessagePortContext(
            version: 0, info: Unmanaged.passUnretained(self).toOpaque(),
            retain: nil, release: nil, copyDescription: nil)
        port = CFMessagePortCreateLocal(
            nil, Append.channel,
            { _, _, data, ptr in
                guard let ptr, let data, CFDataGetLength(data) <= 400_000,
                    let message = try? JSONDecoder().decode(Append.self, from: data as Data),
                    let value = message.markdown
                else { return nil }
                let receiver = Unmanaged<Receiver>.fromOpaque(ptr).takeUnretainedValue()
                let result = receiver.insert(value)
                return Unmanaged.passRetained(Data(result.utf8) as CFData)
            }, &context, nil)
        guard let port else { return nil }
        CFMessagePortSetDispatchQueue(port, DispatchQueue.main)
    }
    deinit {
        if let port { CFMessagePortInvalidate(port) }
    }
}
