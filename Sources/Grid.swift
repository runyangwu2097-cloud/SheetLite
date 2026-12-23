import AppKit

let green = NSColor(srgbRed: 0.05, green: 0.54, blue: 0.39, alpha: 1)
var lineColor: NSColor { NSColor.labelColor.withAlphaComponent(0.16) }
func rgb(_ raw: String?) -> NSColor? {
  guard let raw, raw.count >= 6, let n = Int(raw.suffix(6), radix: 16) else { return nil }
  return NSColor(
    srgbRed: CGFloat(n >> 16) / 255, green: CGFloat((n >> 8) & 255) / 255,
    blue: CGFloat(n & 255) / 255, alpha: 1)
}
func paint(
  _ s: String, _ rect: CGRect, _ color: NSColor = .labelColor, _ align: NSTextAlignment = .left,
  _ bold: Bool = false, _ size: CGFloat = 13
) {
  let p = NSMutableParagraphStyle()
  p.alignment = align
  p.lineBreakMode = .byTruncatingTail
  let f = NSFont.systemFont(ofSize: size, weight: bold ? .semibold : .regular)
  let h = ceil(f.ascender - f.descender + f.leading)
  let dest = CGRect(
    x: rect.minX + 7, y: floor(rect.midY - h / 2), width: rect.width - 14, height: h + 2)
  let text = String(s.prefix(512)).replacingOccurrences(of: "\r", with: " ").replacingOccurrences(
    of: "\n", with: " ")
  (text as NSString).draw(
    in: dest, withAttributes: [.font: f, .foregroundColor: color, .paragraphStyle: p])
}
class Flipped: NSView { override var isFlipped: Bool { true } }
final class Grid: Flipped {
  unowned let editor: Editor
  var point = Cell(0, 0), end = Cell(0, 0)
  let left: CGFloat = 54, top: CGFloat = 27
  var cw: CGFloat = 132, rh: CGFloat = 30
  var sheet: Sheet { editor.sheet }
  var range: (ClosedRange<Int>, ClosedRange<Int>) {
    (
      min(point.row, end.row)...max(point.row, end.row),
      min(point.col, end.col)...max(point.col, end.col)
    )
  }
  init(_ owner: Editor) {
    editor = owner
    super.init(frame: .zero)
  }
  required init?(coder: NSCoder) { fatalError() }
  override var acceptsFirstResponder: Bool { true }
  func resize() {
    let w = max(40, sheet.width + 8, end.col + 6)
    let h = max(500, sheet.height + 50, end.row + 25)
    setFrameSize(NSSize(width: left + CGFloat(w) * cw, height: top + CGFloat(h) * rh))
    needsDisplay = true
  }
  func rect(_ c: Cell) -> CGRect {
    NSMakeRect(left + CGFloat(c.col) * cw, top + CGFloat(c.row) * rh, cw, rh)
  }
  func at(_ p: CGPoint) -> Cell {
    Cell(max(0, min(199999, Int((p.y - top) / rh))), max(0, min(2047, Int((p.x - left) / cw))))
  }
  override func draw(_ dirtyRect: NSRect) {
    let v = visibleRect
    NSColor.textBackgroundColor.setFill()
    dirtyRect.fill()
    let a = at(v.origin)
    let b = at(CGPoint(x: v.maxX, y: v.maxY))
    let (rs, cs) = range
    let area = rect(point).union(rect(end))
    for r in a.row...b.row {
      for col in a.col...b.col {
        let c = Cell(r, col)
        let f = rect(c)
        if !dirtyRect.intersects(f) { continue }
        let style = sheet.styles[c]
        if let fill = rgb(style?.fill) {
          fill.setFill()
          f.fill()
        }
        let original = sheet[c]
        if !original.isEmpty {
          let text = editor.formulaEnabled ? sheet.display(c) : original
          let num = Double(text)
          let value = style?.decimals == true && num != nil ? String(format: "%.2f", num!) : text
          let ink =
            rgb(style?.ink) ?? (rgb(style?.fill) == nil ? NSColor.labelColor : NSColor.black)
          let alignRight =
            num != nil && !sheet.texts.contains(c) && (editor.formulaEnabled || numeric(text))
          paint(value, f, ink, alignRight ? .right : .left, style?.bold ?? false, editor.fontSize)
        }
      }
    }
    let hair = 1 / (window?.backingScaleFactor ?? 1)
    lineColor.setFill()
    for r in a.row...b.row {
      NSMakeRect(v.minX, rect(Cell(r, 0)).maxY - hair, v.width, hair).fill()
    }
    for col in a.col...b.col {
      NSMakeRect(rect(Cell(0, col)).maxX - hair, v.minY, hair, v.height).fill()
    }
    green.withAlphaComponent(0.09).setFill()
    area.fill()
    NSColor.textBackgroundColor.setStroke()
    let halo = NSBezierPath(rect: area.insetBy(dx: 2, dy: 2))
    halo.lineWidth = 1
    halo.stroke()
    green.setStroke()
    let border = NSBezierPath(rect: area.insetBy(dx: 1, dy: 1))
    border.lineWidth = 2
    border.stroke()
    green.setFill()
    NSMakeRect(area.maxX - 3, area.maxY - 3, 6, 6).fill()
    NSColor.windowBackgroundColor.setFill()
    NSMakeRect(v.minX, v.minY, v.width, top).fill()
    NSMakeRect(v.minX, v.minY, left, v.height).fill()
    func header(_ s: String, _ f: CGRect, _ active: Bool) {
      if active {
        green.withAlphaComponent(0.14).setFill()
        f.fill()
      }
      lineColor.setFill()
      NSMakeRect(f.maxX - hair, f.minY, hair, f.height).fill()
      NSMakeRect(f.minX, f.maxY - hair, f.width, hair).fill()
      paint(s, f, active ? green : .secondaryLabelColor, .center, true, 12)
    }
    for r in a.row...b.row {
      header(String(r + 1), NSMakeRect(v.minX, rect(Cell(r, 0)).minY, left, rh), rs.contains(r))
    }
    for col in a.col...b.col {
      header(
        Cell.letter(col), NSMakeRect(rect(Cell(0, col)).minX, v.minY, cw, top), cs.contains(col))
    }
    let corner = NSMakeRect(v.minX, v.minY, left, top)
    NSColor.windowBackgroundColor.setFill()
    corner.fill()
    header("", corner, false)
    let triangle = NSBezierPath()
    triangle.move(to: NSPoint(x: corner.maxX - 16, y: corner.maxY - 7))
    triangle.line(to: NSPoint(x: corner.maxX - 6, y: corner.maxY - 7))
    triangle.line(to: NSPoint(x: corner.maxX - 6, y: corner.maxY - 17))
    triangle.close()
    NSColor.tertiaryLabelColor.setFill()
    triangle.fill()
  }
  func select(_ c: Cell, extend: Bool = false, reveal: Bool = true) {
    let next = Cell(min(199999, max(c.row, 0)), min(2047, max(c.col, 0)))
    if !extend { point = next }
    end = next
    let f = rect(end)
    if f.maxX > bounds.maxX || f.maxY > bounds.maxY { resize() }
    if reveal { scrollToVisible(NSMakeRect(f.minX - left, f.minY - top, cw + left, rh + top)) }
    needsDisplay = true
    editor.update()
  }
  override func mouseDown(with e: NSEvent) {
    editor.finish()
    window?.makeFirstResponder(self)
    let p = convert(e.locationInWindow, from: nil)
    let c = at(p)
    if p.x < visibleRect.minX + left || p.y < visibleRect.minY + top {
      let allCols = p.x < visibleRect.minX + left
      let allRows = p.y < visibleRect.minY + top
      point = Cell(allRows ? 0 : c.row, allCols ? 0 : c.col)
      select(
        Cell(allRows ? max(0, sheet.height - 1) : c.row, allCols ? max(0, sheet.width - 1) : c.col),
        extend: true, reveal: false)
      return
    }
    select(c, extend: e.modifierFlags.contains(.shift))
    if e.clickCount == 2 { editor.edit(nil) }
  }
  override func mouseDragged(with e: NSEvent) {
    let c = at(convert(e.locationInWindow, from: nil))
    if c != end { select(c, extend: true) }
  }
  override func keyDown(with e: NSEvent) {
    let shift = e.modifierFlags.contains(.shift)
    let c = shift ? end : point
    switch e.keyCode {
    case 123: select(Cell(c.row, c.col - 1), extend: shift)
    case 124: select(Cell(c.row, c.col + 1), extend: shift)
    case 125: select(Cell(c.row + 1, c.col), extend: shift)
    case 126: select(Cell(c.row - 1, c.col), extend: shift)
    case 48: select(Cell(point.row, point.col + (shift ? -1 : 1)))
    case 36, 76, 120: editor.edit(nil)
    case 51, 117: editor.erase()
    case 53: select(point)
    default:
      if e.modifierFlags.intersection([.command, .control, .function]).isEmpty,
        let text = e.characters, !text.isEmpty
      {
        editor.edit(e)
      } else {
        super.keyDown(with: e)
      }
    }
  }
  @objc func copy(_ sender: Any?) { editor.copyRange() }
  @objc func paste(_ sender: Any?) { editor.pasteRange() }
  @objc func cut(_ sender: Any?) { if editor.copyRange() { editor.erase() } }
  @objc override func selectAll(_ sender: Any?) {
    point = Cell(0, 0)
    select(Cell(max(sheet.height - 1, 0), max(sheet.width - 1, 0)), extend: true, reveal: false)
  }
}
