import SwiftUI

/// `--snapshot <file.png> [seconds]`: run the monitors headless for a few seconds, then render the panel to a PNG.
enum Snapshot {
    @MainActor static func run(path: String, seconds: Double) {
        let m = Monitor()
        RunLoop.main.run(until: Date().addingTimeInterval(seconds))
        let view = Panel(m: m, staticRender: true)
            .background(Color(nsColor: .windowBackgroundColor))
            .environment(\.colorScheme, .dark)
        let r = ImageRenderer(content: view)
        r.scale = 2
        guard let img = r.nsImage, let tiff = img.tiffRepresentation,
              let png = NSBitmapImageRep(data: tiff)?.representation(using: .png, properties: [:]) else {
            print("snapshot: render failed"); return
        }
        do { try png.write(to: URL(fileURLWithPath: path)); print("snapshot: wrote \(path)") }
        catch { print("snapshot: \(error.localizedDescription)") }
    }
}
