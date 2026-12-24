// Renders an SVG to a PNG with WebKit (full SVG support: gradients, blur, clipping, blend modes).
// Usage: swiftc -O scripts/render-svg.swift -o /tmp/render-svg && /tmp/render-svg in.svg out.png 1024
import AppKit
import WebKit

let args = CommandLine.arguments
guard args.count >= 4, let side = Double(args[3]) else {
    FileHandle.standardError.write(Data("usage: render-svg in.svg out.png sizeInPixels\n".utf8))
    exit(1)
}
let svg = try! String(contentsOfFile: args[1], encoding: .utf8)
let out = URL(fileURLWithPath: args[2])

final class Renderer: NSObject, WKNavigationDelegate {
    let web: WKWebView
    let window: NSWindow
    let side: Double

    init(side: Double) {
        self.side = side
        let frame = NSRect(x: 0, y: 0, width: side, height: side)
        web = WKWebView(frame: frame)
        web.setValue(false, forKey: "drawsBackground") // transparent
        window = NSWindow(contentRect: frame, styleMask: [.borderless], backing: .buffered, defer: false)
        window.isOpaque = false
        window.backgroundColor = .clear
        window.contentView = web
        window.setFrameOrigin(NSPoint(x: -20000, y: -20000)) // off screen
        window.orderBack(nil)
        super.init()
        web.navigationDelegate = self
    }

    func load(svg: String) {
        let sized = svg.replacingOccurrences(of: "<svg ", with: "<svg width='\(side)' height='\(side)' ", options: [], range: svg.range(of: "<svg "))
        web.loadHTMLString("<html><body style='margin:0;background:transparent'>\(sized)</body></html>", baseURL: nil)
    }

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        // Give layout and filters a moment to settle.
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) { [self] in
            let config = WKSnapshotConfiguration()
            config.rect = CGRect(x: 0, y: 0, width: self.side, height: self.side)
            config.snapshotWidth = NSNumber(value: self.side)
            webView.takeSnapshot(with: config) { image, error in
                guard let image else {
                    FileHandle.standardError.write(Data("snapshot failed: \(String(describing: error))\n".utf8))
                    exit(2)
                }
                // WebKit snapshots at the screen scale; redraw into exactly side x side pixels.
                let px = Int(self.side)
                let exact = NSBitmapImageRep(
                    bitmapDataPlanes: nil, pixelsWide: px, pixelsHigh: px, bitsPerSample: 8, samplesPerPixel: 4,
                    hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
                NSGraphicsContext.saveGraphicsState()
                NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: exact)
                NSGraphicsContext.current?.imageInterpolation = .high
                image.draw(in: NSRect(x: 0, y: 0, width: px, height: px))
                NSGraphicsContext.restoreGraphicsState()
                try! exact.representation(using: .png, properties: [:])!.write(to: out)
                exit(0)
            }
        }
    }
}

let app = NSApplication.shared
app.setActivationPolicy(.prohibited)
let renderer = Renderer(side: side)
renderer.load(svg: svg)
app.run()
