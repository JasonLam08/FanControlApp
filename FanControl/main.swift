import Cocoa

// FanControl - macOS Menu Bar Fan Controller
// Requires: macOS 12+, IOKit SMC access
// Note: Writing fan speeds requires root privileges (sudo)

let app = NSApplication.shared
let delegate = AppDelegate()
app.delegate = delegate

// Hide dock icon - this is a menu bar app
app.setActivationPolicy(.accessory)

app.run()
