import AppKit

let side = 1024
guard let rep = NSBitmapImageRep(
  bitmapDataPlanes: nil, pixelsWide: side, pixelsHigh: side,
  bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
  colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0
) else { exit(1) }

NSGraphicsContext.saveGraphicsState()
NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
let size = NSSize(width: side, height: side)

NSColor(srgbRed: 0.0706, green: 0.0706, blue: 0.0706, alpha: 1).setFill()
NSBezierPath(rect: NSRect(origin: .zero, size: size)).fill()

let glow = NSGradient(colors: [
  NSColor(srgbRed: 0.98, green: 0.698, blue: 0.514, alpha: 0.20),
  NSColor(srgbRed: 0.98, green: 0.698, blue: 0.514, alpha: 0),
])!
glow.draw(in: NSBezierPath(ovalIn: NSRect(x: 172, y: 172, width: 680, height: 680)), relativeCenterPosition: .zero)

let mark = ">_" as NSString
let font = NSFont.monospacedSystemFont(ofSize: 310, weight: .heavy)
let attributes: [NSAttributedString.Key: Any] = [
  .font: font,
  .foregroundColor: NSColor(srgbRed: 0.98, green: 0.698, blue: 0.514, alpha: 1),
  .kern: -16,
]
let bounds = mark.size(withAttributes: attributes)
mark.draw(at: NSPoint(x: (size.width - bounds.width) / 2, y: (size.height - bounds.height) / 2 + 24), withAttributes: attributes)

NSGraphicsContext.restoreGraphicsState()

guard let png = rep.representation(using: .png, properties: [:]) else { exit(1) }
try png.write(to: URL(fileURLWithPath: CommandLine.arguments[1]))
print("wrote \(CommandLine.arguments[1]) at \(rep.pixelsWide)x\(rep.pixelsHigh)")
