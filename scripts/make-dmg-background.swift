// Draws the background of the distribution DMG: an arrow from the app to the Applications folder.
// Usage: swift scripts/make-dmg-background.swift   (writes scripts/assets/dmg-background.png, 600x360 pt at 2x)
import AppKit

let size = CGSize(width: 600, height: 360), scale: CGFloat = 2
let rep = NSBitmapImageRep(
    bitmapDataPlanes: nil, pixelsWide: Int(size.width * scale), pixelsHigh: Int(size.height * scale),
    bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0
)!
rep.size = size
NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)

NSGradient(starting: NSColor(white: 0.98, alpha: 1), ending: NSColor(white: 0.91, alpha: 1))!
    .draw(in: CGRect(origin: .zero, size: size), angle: -90)

// Icons sit at x = 160 and x = 440, 170 pt from the top (see scripts/make-dmg.sh).
let y = size.height - 170, start: CGFloat = 245, end: CGFloat = 355
let arrow = NSBezierPath()
arrow.move(to: CGPoint(x: start, y: y))
arrow.line(to: CGPoint(x: end, y: y))
arrow.move(to: CGPoint(x: end - 16, y: y + 14))
arrow.line(to: CGPoint(x: end, y: y))
arrow.line(to: CGPoint(x: end - 16, y: y - 14))
arrow.lineWidth = 5
arrow.lineCapStyle = .round
arrow.lineJoinStyle = .round
NSColor(white: 0.55, alpha: 1).setStroke()
arrow.stroke()

let text = "Drag Bar27 to Applications" as NSString
let attributes: [NSAttributedString.Key: Any] = [.font: NSFont.systemFont(ofSize: 13, weight: .medium), .foregroundColor: NSColor(white: 0.4, alpha: 1)]
let width = text.size(withAttributes: attributes).width
text.draw(at: CGPoint(x: (size.width - width) / 2, y: 52), withAttributes: attributes)

let url = URL(fileURLWithPath: CommandLine.arguments[0]).deletingLastPathComponent().appendingPathComponent("assets/dmg-background.png")
try rep.representation(using: .png, properties: [:])!.write(to: url)
print("Written: \(url.path)")
