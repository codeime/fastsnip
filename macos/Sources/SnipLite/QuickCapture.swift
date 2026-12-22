import AppKit
import ImageIO
import UniformTypeIdentifiers

/// ⇧F1: the screen under the mouse straight to a file, no capture screen (from sniplite 1.4 for
/// Windows). The file goes to the folder chosen in Settings (the Desktop by default); a notice
/// like a macOS banner says so, and a click on it shows the file in Finder.
enum QuickCapture {
    static func run() {
        Task { @MainActor in
            guard Permission.screenRecording.granted else { PermissionsWindow.show(); return }
            Work.begin()
            defer { Work.end() }
            Notice.hide()                                 // the last one's: not in this picture
            let mouse = NSEvent.mouseLocation
            guard let screen = NSScreen.screens.first(where: { NSMouseInRect(mouse, $0.frame, false) }) ?? NSScreen.main else { return }
            do {
                guard let shot = try await Capture.captureAll(only: screen).first else { return }
                let folder = Prefs.shared.quickFolder
                let img = shot.image
                let scale = shot.scale
                let url = try await Task.detached(priority: .userInitiated) {
                    try saveImage(img, scale: scale, to: folder)
                }.value
                Log.write("quick capture: \(url.path)")
                AppDelegate.snip()                        // the menu bar icon says it every time
                // and the banner, with where it went, if wanted
                Notice.show(.quick, .picture(shot.image), L.t("quickSaved"), place(of: url), on: screen, tip: L.t("showInFinder")) {
                    NSWorkspace.shared.activateFileViewerSelecting([url])
                }
            } catch CaptureError.noPermission {
                AppDelegate.askForPermission()
            } catch {
                NSSound.beep()
                Log.write("quick capture failed: \(error)")
            }
            CaptureSession.releaseMemory()
        }
    }

    /// Fastsnip_<date>_<time>.png in the folder; a number added if that name is taken.
    static func save(_ shot: DisplayShot) throws -> URL {
        try saveImage(shot.image, scale: shot.scale, to: Prefs.shared.quickFolder)
    }

    private static func saveImage(_ img: CGImage, scale: CGFloat, to folder: URL) throws -> URL {
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let base = "Fastsnip_\(FileName.stamp())"
        var url = folder.appendingPathComponent(base + ".png")
        var n = 2
        while FileManager.default.fileExists(atPath: url.path) {
            url = folder.appendingPathComponent("\(base)_\(n).png"); n += 1
        }
        guard let dest = CGImageDestinationCreateWithURL(url as CFURL, UTType.png.identifier as CFString, 1, nil) else {
            throw CaptureError.failed("png")
        }
        let dpi = 72.0 * Double(max(1, scale))
        let props: [CFString: Any] = [kCGImagePropertyDPIWidth: dpi, kCGImagePropertyDPIHeight: dpi]
        CGImageDestinationAddImage(dest, img, props as CFDictionary)
        guard CGImageDestinationFinalize(dest) else {
            throw CaptureError.failed("png")
        }
        return url
    }

    /// The folder in Fastsnip's language (the Desktop), then the file name.
    static func place(of file: URL) -> String {
        let folder = file.deletingLastPathComponent().standardizedFileURL
        let name = folder == FileManager.default.urls(for: .desktopDirectory, in: .userDomainMask).first?.standardizedFileURL
            ? L.t("desktopName") : FileManager.default.displayName(atPath: folder.path)
        return name + " · " + file.lastPathComponent
    }
}
