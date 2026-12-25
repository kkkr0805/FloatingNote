import AppKit
import Carbon.HIToolbox

struct KeyCombo: Codable, Equatable {
    let code: UInt16
    let modifiers: UInt32

    static let standard = KeyCombo(code: UInt16(kVK_Space), flags: .function)
    static let alternative = KeyCombo(code: UInt16(kVK_ANSI_N), flags: [.command, .option, .control])
    static let symbols: [UInt16: String] = [
        0: "A", 1: "S", 2: "D", 3: "F", 4: "H", 5: "G", 6: "Z", 7: "X", 8: "C", 9: "V", 11: "B",
        12: "Q", 13: "W", 14: "E", 15: "R", 16: "Y", 17: "T", 18: "1", 19: "2", 20: "3", 21: "4",
        22: "6", 23: "5", 24: "=", 25: "9", 26: "7", 27: "-", 28: "8", 29: "0", 30: "]", 31: "O",
        32: "U", 33: "[", 34: "I", 35: "P", 37: "L", 38: "J", 39: "'", 40: "K", 41: ";", 42: "\\",
        43: ",", 44: "/", 45: "N", 46: "M", 47: ".", 49: "空格", 50: "`",
    ]
    static let masks: [(NSEvent.ModifierFlags, Int, String)] = [
        (.function, kEventKeyModifierFnMask, "fn"), (.control, controlKey, "⌃"),
        (.option, optionKey, "⌥"), (.shift, shiftKey, "⇧"), (.command, cmdKey, "⌘"),
    ]
    init(code: UInt16, flags: NSEvent.ModifierFlags) {
        self.code = code
        modifiers = Self.masks.reduce(0) { flags.contains($1.0) ? $0 | UInt32($1.1) : $0 }
    }
    var name: String {
        let mods = Self.masks.compactMap { (modifiers & UInt32($0.1)) != 0 ? $0.2 : nil }
        return (mods + [Self.symbols[code] ?? ""]).joined(separator: " + ")
    }
    var validation: String? {
        if Self.symbols[code] == nil { return "请用字母、数字、空格或标点键" }
        if modifiers & UInt32(controlKey | cmdKey | kEventKeyModifierFnMask | optionKey) == 0 {
            return "请同时按住 fn、Control、Option 或 Command"
        }
        if (modifiers == UInt32(cmdKey) && [0, 6, 7, 8, 9, 11, 12, 13, 18, 19, 20, 29].contains(code))
            || (modifiers == UInt32(cmdKey | shiftKey) && [6, 17, 37].contains(code))
        {
            return "这个组合用于编辑或退出，请换一组"
        }
        return nil
    }
}

final class Shortcut {
    private var hotkey: EventHotKeyRef?
    private var handler: EventHandlerRef?
    private let action: () -> Void
    private let signature: UInt32 = 0x504E_4F54
    private var serial: UInt32 = 0
    private let preferences: UserDefaults
    private(set) var current: KeyCombo?
    var registered: Bool { hotkey != nil }
    var name: String { current?.name ?? "未设置" }
    var initialWarning: String?
    private let preferenceKey = "visibilityShortcut"

    init(preferences: UserDefaults, action: @escaping () -> Void) {
        self.preferences = preferences
        self.action = action
        var spec = EventTypeSpec(
            eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        let status = InstallEventHandler(
            GetApplicationEventTarget(),
            { _, event, address in
                guard let address, let event else { return OSStatus(eventNotHandledErr) }
                let owner = Unmanaged<Shortcut>.fromOpaque(address).takeUnretainedValue()
                var id = EventHotKeyID()
                guard
                    GetEventParameter(
                        event, EventParamName(kEventParamDirectObject), EventParamType(typeEventHotKeyID),
                        nil, MemoryLayout<EventHotKeyID>.size, nil, &id) == noErr,
                    id.signature == owner.signature && id.id == owner.serial
                else { return OSStatus(eventNotHandledErr) }
                owner.action()
                return noErr
            }, 1, &spec, Unmanaged.passUnretained(self).toOpaque(), &handler)
        guard status == noErr else {
            initialWarning = "快捷键暂不可用"
            return
        }
        let saved = preferences.data(forKey: preferenceKey).flatMap {
            try? JSONDecoder().decode(KeyCombo.self, from: $0)
        }
        if assign(saved ?? .standard, save: false) != nil {
            if assign(.alternative, save: false) == nil {
                initialWarning = "快捷键暂用 ⌃⌥⌘N"
            } else {
                initialWarning = "请在更多中设置快捷键"
            }
        }
    }
    func assign(_ combo: KeyCombo, save: Bool = true) -> String? {
        if let reason = combo.validation { return reason }
        if combo == current { return nil }
        guard handler != nil else { return "快捷键服务暂不可用" }
        var next: EventHotKeyRef?
        let id = EventHotKeyID(signature: signature, id: serial &+ 1)
        let status = RegisterEventHotKey(
            UInt32(combo.code), combo.modifiers, id, GetApplicationEventTarget(),
            UInt32(kEventHotKeyExclusive), &next)
        guard status == noErr, let next else {
            return "组合已被占用或系统不支持，请换一组"
        }
        if let hotkey { UnregisterEventHotKey(hotkey) }
        hotkey = next
        serial = id.id
        current = combo
        if save { preferences.set(try? JSONEncoder().encode(combo), forKey: preferenceKey) }
        return nil
    }
    deinit {
        if let hotkey { UnregisterEventHotKey(hotkey) }
        if let handler { RemoveEventHandler(handler) }
    }
}
