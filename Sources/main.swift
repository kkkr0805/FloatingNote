import AppKit

let app = NSApplication.shared
let directory = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
    .appendingPathComponent("浮动便签", isDirectory: true)
let owner = AppDelegate(directory: directory)
app.setActivationPolicy(.accessory)
app.delegate = owner
app.run()
