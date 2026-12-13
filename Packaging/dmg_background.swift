import AppKit

// Draws the installer window background (660 × 420 pt) at the given scale.
let scale = CGFloat(Double(CommandLine.arguments[2]) ?? 1)
let size = NSSize(width: 660, height: 420)
let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(size.width * scale), pixelsHigh: Int(size.height * scale),
                           bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                           colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
rep.size = size
NSGraphicsContext.saveGraphicsState()
NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)

// Light, so Finder's file names stay readable. A hint of the icon's lime.
NSGradient(starting: NSColor(srgbRed: 0.99, green: 1.00, blue: 0.95, alpha: 1),
           ending: NSColor(srgbRed: 0.93, green: 0.97, blue: 0.76, alpha: 1))!
    .draw(in: NSRect(origin: .zero, size: size), angle: -90)

// Arrow between the two icons (their centres are 170 pt from the top). Everything
// sits high enough to stay visible when Finder shows its tab and path bars.
let y = size.height - 170
let ink = NSColor(srgbRed: 0.08, green: 0.09, blue: 0.06, alpha: 0.8)
ink.setStroke()
let arrow = NSBezierPath()
arrow.lineWidth = 9
arrow.lineCapStyle = .round
arrow.lineJoinStyle = .round
arrow.move(to: NSPoint(x: 292, y: y))
arrow.line(to: NSPoint(x: 368, y: y))
arrow.move(to: NSPoint(x: 344, y: y + 22))
arrow.line(to: NSPoint(x: 368, y: y))
arrow.line(to: NSPoint(x: 344, y: y - 22))
arrow.stroke()

func caption(_ text: String, top: CGFloat, size fontSize: CGFloat, weight: NSFont.Weight, alpha: CGFloat) {
    let style = NSMutableParagraphStyle()
    style.alignment = .center
    NSAttributedString(string: text, attributes: [
        .font: NSFont.systemFont(ofSize: fontSize, weight: weight),
        .foregroundColor: ink.withAlphaComponent(alpha), .paragraphStyle: style,
    ]).draw(in: NSRect(x: 0, y: size.height - top - 26, width: size.width, height: 26))
}
caption("Zum Installieren in „Programme“ ziehen", top: 274, size: 15, weight: .semibold, alpha: 0.9)
caption("Drag into Applications to install", top: 298, size: 12, weight: .regular, alpha: 0.55)

NSGraphicsContext.restoreGraphicsState()
try! rep.representation(using: .png, properties: [:])!.write(to: URL(filePath: CommandLine.arguments[1]))
