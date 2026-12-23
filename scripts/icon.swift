import AppKit

let dir = URL(fileURLWithPath: CommandLine.arguments[1])
func color(_ rgb: Int) -> NSColor {
  NSColor(
    srgbRed: CGFloat(rgb >> 16) / 255, green: CGFloat(rgb >> 8 & 255) / 255,
    blue: CGFloat(rgb & 255) / 255, alpha: 1)
}
for size in [16, 32, 128, 256, 512] {
  for scale in [1, 2] {
    let n = size * scale
    let rep = NSBitmapImageRep(
      bitmapDataPlanes: nil, pixelsWide: n, pixelsHigh: n, bitsPerSample: 8, samplesPerPixel: 4,
      hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    NSGraphicsContext.saveGraphicsState()
    let context = NSGraphicsContext(bitmapImageRep: rep)!
    NSGraphicsContext.current = context
    let factor = CGFloat(n) / 1024
    context.cgContext.scaleBy(x: factor, y: factor)
    func round(_ x: CGFloat, _ y: CGFloat, _ w: CGFloat, _ h: CGFloat, _ r: CGFloat) -> NSBezierPath
    {
      NSBezierPath(roundedRect: NSMakeRect(x, y, w, h), xRadius: r, yRadius: r)
    }
    NSGradient(starting: color(0x006854), ending: color(0x15B889))!.draw(
      in: round(90, 90, 844, 844, 186), angle: 65)
    color(0x96F3CF).setFill()
    round(300, 305, 488, 464, 62).fill()
    NSColor.white.setFill()
    round(223, 234, 520, 474, 55).fill()
    for row in 0...2 {
      for col in 0...2 {
        (col == 0 ? color(0x0B906B) : color(0xA1E6CE)).setFill()
        round(272 + CGFloat(col) * 147, 288 + CGFloat(row) * 113, 124, 90, 13).fill()
      }
    }
    color(0x08634D).setFill()
    round(272, 632, 418, 29, 12).fill()
    NSGraphicsContext.restoreGraphicsState()
    let file = "icon_\(size)x\(size)" + (scale == 2 ? "@2x" : "") + ".png"
    try rep.representation(using: .png, properties: [:])!.write(
      to: dir.appendingPathComponent(file))
  }
}
