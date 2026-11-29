// Original geometric artwork; no third-party images or reference branding.
import AppKit

let size = CGSize(width: 1024, height: 1024)
let bitmap = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: 1024, pixelsHigh: 1024,
                             bitsPerSample: 8, samplesPerPixel: 3, hasAlpha: false,
                             isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
NSGraphicsContext.saveGraphicsState()
NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: bitmap)
let bounds = CGRect(origin: .zero, size: size)
NSGradient(starting: NSColor(red: 0.02, green: 0.18, blue: 0.25, alpha: 1),
           ending: NSColor(red: 0.02, green: 0.57, blue: 0.59, alpha: 1))!.draw(in: bounds, angle: 50)
let screen = NSBezierPath(roundedRect: CGRect(x: 185, y: 300, width: 654, height: 454), xRadius: 100, yRadius: 100)
NSColor.white.withAlphaComponent(0.95).setStroke()
screen.lineWidth = 38
screen.stroke()
let play = NSBezierPath()
play.move(to: CGPoint(x: 446, y: 410))
play.line(to: CGPoint(x: 446, y: 647))
play.line(to: CGPoint(x: 640, y: 528))
play.close()
NSColor.white.setFill()
play.fill()
let water = NSBezierPath()
water.move(to: CGPoint(x: 290, y: 205))
water.curve(to: CGPoint(x: 512, y: 200), controlPoint1: CGPoint(x: 360, y: 145), controlPoint2: CGPoint(x: 440, y: 255))
water.curve(to: CGPoint(x: 734, y: 205), controlPoint1: CGPoint(x: 590, y: 145), controlPoint2: CGPoint(x: 660, y: 255))
water.lineWidth = 28
water.lineCapStyle = .round
NSColor(red: 0.40, green: 0.95, blue: 0.82, alpha: 1).setStroke()
water.stroke()
NSGraphicsContext.restoreGraphicsState()
let output = URL(fileURLWithPath: CommandLine.arguments[1])
try bitmap.representation(using: .png, properties: [:])!.write(to: output)
