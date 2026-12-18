import AppKit

// the text recognition helper: no window, no menu bar icon, exits when done
if CommandLine.arguments.count == 3 && CommandLine.arguments[1] == "--ocr-helper" {
    exit(OCR.helperMain(CommandLine.arguments[2]))
}

// the sniplite.app the old versions update to: Fastsnip takes its place
MainActor.assumeIsolated {
    if let fastsnip = Rename.carried {
        Rename.handOver(fastsnip)
        Log.flush()
        exit(0)
    }
}

// Prevent macOS from spawning the AutoFill XPC helper (~12 MB) for capture text boxes and OCR panels.
// Set both in the app domain (read by CFPreferencesCopyAppValue) and registration domain.
for key in ["NSAutoFillHeuristicControllerEnabled", "NSAutoFillHeuristicsEnabled", "NSAutomaticTextCompletionEnabled"] {
    UserDefaults.standard.set(false, forKey: key)
}
UserDefaults.standard.register(defaults: [
    "NSAutoFillHeuristicControllerEnabled": false,
    "NSAutoFillHeuristicsEnabled": false,
    "NSAutomaticTextCompletionEnabled": false,
])
URLCache.shared = URLCache(memoryCapacity: 0, diskCapacity: 0, directory: nil)

// Settings runs in a short-lived subprocess so macOS 27's SwiftUI/CoreSVG toolbar frameworks
// and ~20 MB of malloc fragmentation are 100% returned to the OS as soon as Settings closes.
if let idx = CommandLine.arguments.firstIndex(of: "--settings") {
    let tab = idx + 1 < CommandLine.arguments.count ? Int(CommandLine.arguments[idx + 1]) : nil
    MainActor.assumeIsolated { SettingsHelper.runChild(tab: tab) }
    exit(0)
}

// Fastsnip lives in the menu bar: no Dock icon (LSUIElement in Info.plist, and here for `swift run`).
let app = NSApplication.shared
let delegate = AppDelegate()
app.delegate = delegate
app.setActivationPolicy(.accessory)
app.run()
