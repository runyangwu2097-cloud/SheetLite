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
  _ bold: Bool = false, _ size: CGFloat = 13, _ italic: Bool = false, _ wrap: Bool = false,
  _ underline: Bool = false
) {
  let p = NSMutableParagraphStyle()
  p.alignment = align
  p.lineBreakMode = .byTruncatingTail
  var f = NSFont.systemFont(ofSize: size, weight: bold ? .semibold : .regular)
  if italic { f = NSFontManager.shared.convert(f, toHaveTrait: .italicFontMask) }
  if wrap {
    p.lineBreakMode = .byWordWrapping
    let attr: [NSAttributedString.Key: Any] = [
      .font: f, .foregroundColor: color, .paragraphStyle: p, .underlineStyle: underline ? 1 : 0,
    ]
    let text = String(s.prefix(4096)) as NSString
    let target = rect.insetBy(dx: 7, dy: 3)
    let size = text.boundingRect(
      with: target.size, options: [.usesLineFragmentOrigin, .usesFontLeading], attributes: attr)
    text.draw(
      with: target.offsetBy(dx: 0, dy: max(0, floor((target.height - size.height) / 2))),
      options: [.usesLineFragmentOrigin, .usesFontLeading], attributes: attr)
    return
  }
  let h = ceil(f.ascender - f.descender + f.leading)
  let dest = CGRect(
    x: rect.minX + 7, y: floor(rect.midY - h / 2), width: rect.width - 14, height: h + 2)
  let text = String(s.prefix(512)).replacingOccurrences(of: "\r", with: " ").replacingOccurrences(
    of: "\n", with: " ")
  (text as NSString).draw(
    in: dest,
    withAttributes: [
      .font: f, .foregroundColor: color, .paragraphStyle: p, .underlineStyle: underline ? 1 : 0,
    ])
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
  var xs: [CGFloat] = [54], ys: [CGFloat] = [27]
  var tracking: (fill: Bool, origin: Cell, target: Cell?)?
  var headerDrag: Bool?
  var drag: (row: Bool, i: Int, start: CGFloat, size: CGFloat, current: CGFloat)?
  var scale: CGFloat { rh / 30 }
  func resize() {
    let w = min(
      2048, max(40, sheet.width + 8, end.col + 6, (sheet.merges.values.map(\.col).max() ?? 0) + 6))
    let h = min(
      200000,
      max(500, sheet.height + 50, end.row + 25, (sheet.merges.values.map(\.row).max() ?? 0) + 25))
    xs = [left]
    ys = [top]
    for i in 0..<w { xs.append(xs.last! + (sheet.widths[i].map { $0 * scale } ?? cw)) }
    var fitted = [Int: CGFloat]()
    for (c, style) in sheet.styles
    where style.wrap && sheet.heights[c.row] == nil && sheet.anchor(c) == c {
      let last = sheet.merges[c] ?? c
      guard last.row == c.row, last.col + 1 < xs.count else { continue }
      let width = max(1, xs[last.col + 1] - xs[c.col] - 14)
      let font = NSFont.systemFont(
        ofSize: editor.fontSize, weight: style.bold ? .semibold : .regular)
      let size = (String(sheet.display(c).prefix(4096)) as NSString).boundingRect(
        with: NSSize(width: width, height: 540 * scale),
        options: [.usesLineFragmentOrigin, .usesFontLeading], attributes: [.font: font])
      fitted[c.row] = max(fitted[c.row] ?? rh, min(540 * scale, ceil(size.height) + 10))
    }
    let last = sheet.filters.isEmpty ? 0 : sheet.dataEnd
    for i in 0..<h {
      let skip =
        i > 0 && i < last
        && sheet.filters.contains {
          !sheet.display(Cell(i, $0.key)).localizedCaseInsensitiveContains($0.value)
        }
      ys.append(ys.last! + (skip ? 0 : sheet.heights[i].map { $0 * scale } ?? fitted[i] ?? rh))
    }
    setFrameSize(NSSize(width: xs.last!, height: ys.last!))
    needsDisplay = true
    window?.invalidateCursorRects(for: self)
  }
  func rect(_ c: Cell) -> CGRect {
    func edge(_ a: [CGFloat], _ i: Int, _ d: CGFloat) -> CGFloat {
      i < a.count ? a[i] : a.last! + CGFloat(i - a.count + 1) * d
    }
    let x = edge(xs, c.col, cw)
    let y = edge(ys, c.row, rh)
    return NSMakeRect(x, y, edge(xs, c.col + 1, cw) - x, edge(ys, c.row + 1, rh) - y)
  }
  var pinnedWidth: CGFloat { sheet.frozenCol && xs.count > 1 ? xs[1] - left : 0 }
  var pinnedHeight: CGFloat { sheet.frozenRow && ys.count > 1 ? ys[1] - top : 0 }
  func translated(_ p: CGPoint) -> CGPoint {
    let v = visibleRect
    return CGPoint(
      x: p.x < v.minX + left + pinnedWidth && sheet.frozenCol ? p.x - v.minX : p.x,
      y: p.y < v.minY + top + pinnedHeight && sheet.frozenRow ? p.y - v.minY : p.y)
  }
  func at(_ p: CGPoint) -> Cell { locateCell(translated(p)) }
  func block(_ cell: Cell) -> CGRect {
    let c = sheet.anchor(cell)
    return rect(c).union(rect(sheet.merges[c] ?? c))
  }
  func editorRect(_ c: Cell) -> CGRect {
    block(c).offsetBy(
      dx: c.col == 0 && sheet.frozenCol ? visibleRect.minX : 0,
      dy: c.row == 0 && sheet.frozenRow ? visibleRect.minY : 0)
  }
  func locateCell(_ p: CGPoint) -> Cell {
    func locate(_ a: [CGFloat], _ pos: CGFloat) -> Int {
      var lo = 0
      var hi = a.count
      while lo < hi {
        let mid = (lo + hi) / 2
        if a[mid] <= pos { lo = mid + 1 } else { hi = mid }
      }
      return max(0, min(a.count - 2, lo - 1))
    }
    return Cell(locate(ys, p.y), locate(xs, p.x))
  }
  override func resetCursorRects() {
    let v = visibleRect
    let a = locateCell(v.origin)
    let b = locateCell(CGPoint(x: v.maxX, y: v.maxY))
    if pinnedWidth > 0 {
      addCursorRect(
        NSMakeRect(v.minX + left + pinnedWidth - 4, v.minY, 8, top), cursor: .resizeLeftRight)
    }
    if pinnedHeight > 0 {
      addCursorRect(
        NSMakeRect(v.minX, v.minY + top + pinnedHeight - 4, left, 8), cursor: .resizeUpDown)
    }
    for i in a.col...b.col where xs[i + 1] > v.minX + left + pinnedWidth {
      addCursorRect(NSMakeRect(xs[i + 1] - 4, v.minY, 8, top), cursor: .resizeLeftRight)
    }
    for i in a.row...b.row where ys[i + 1] > ys[i] && ys[i + 1] > v.minY + top + pinnedHeight {
      addCursorRect(NSMakeRect(v.minX, ys[i + 1] - 4, left, 8), cursor: .resizeUpDown)
    }
  }
  override func rightMouseDown(with e: NSEvent) {
    editor.finish()
    let p = convert(e.locationInWindow, from: nil)
    let c = at(p)
    if p.y < visibleRect.minY + top {
      if !range.1.contains(c.col) || range.0.lowerBound != 0 {
        select(Cell(0, c.col), reveal: false)
      }
    } else if p.x < visibleRect.minX + left {
      if !range.0.contains(c.row) || range.1.lowerBound != 0 {
        select(Cell(c.row, 0), reveal: false)
      }
    } else if !range.0.contains(c.row) || !range.1.contains(c.col) {
      select(c, reveal: false)
    }
    NSMenu.popUpContextMenu(editor.menuFor("全部"), with: e, for: self)
  }
  override func draw(_ dirtyRect: NSRect) {
    let v = visibleRect
    let x = v.minX + left + pinnedWidth
    let y = v.minY + top + pinnedHeight
    func pane(_ clip: CGRect, _ dx: CGFloat, _ dy: CGFloat) {
      let region = clip.intersection(dirtyRect)
      guard !region.isEmpty else { return }
      NSGraphicsContext.saveGraphicsState()
      NSBezierPath(rect: region).addClip()
      let move = NSAffineTransform()
      move.translateX(by: dx, yBy: dy)
      move.concat()
      drawPane(v.offsetBy(dx: -dx, dy: -dy), region.offsetBy(dx: -dx, dy: -dy))
      NSGraphicsContext.restoreGraphicsState()
    }
    let splitX = sheet.frozenCol ? min(x, v.maxX) : v.minX
    let splitY = sheet.frozenRow ? min(y, v.maxY) : v.minY
    pane(CGRect(x: splitX, y: splitY, width: v.maxX - splitX, height: v.maxY - splitY), 0, 0)
    if sheet.frozenRow {
      pane(CGRect(x: splitX, y: v.minY, width: v.maxX - splitX, height: splitY - v.minY), 0, v.minY)
    }
    if sheet.frozenCol {
      pane(CGRect(x: v.minX, y: splitY, width: splitX - v.minX, height: v.maxY - splitY), v.minX, 0)
    }
    if sheet.frozenCol && sheet.frozenRow {
      pane(
        CGRect(x: v.minX, y: v.minY, width: splitX - v.minX, height: splitY - v.minY), v.minX,
        v.minY)
    }
    green.withAlphaComponent(0.65).setFill()
    if sheet.frozenCol { NSMakeRect(x - 1, v.minY, 1, v.height).fill() }
    if sheet.frozenRow { NSMakeRect(v.minX, y - 1, v.width, 1).fill() }
  }
  func drawPane(_ v: CGRect, _ dirtyRect: CGRect) {
    NSColor.textBackgroundColor.setFill()
    dirtyRect.fill()
    let a = locateCell(v.origin)
    let b = locateCell(CGPoint(x: v.maxX, y: v.maxY))
    let (rs, cs) = range
    let area = block(point).union(block(end))
    var rendered = Set<Cell>()
    let hair = 1 / (window?.backingScaleFactor ?? 1)
    var strokes = [CGRect]()
    for r in a.row...b.row where ys[r + 1] > ys[r] {
      for col in a.col...b.col {
        let c = sheet.anchor(Cell(r, col))
        guard rendered.insert(c).inserted else { continue }
        let f = block(c)
        if !dirtyRect.intersects(f) { continue }
        let style = sheet.styles[c]
        if let fill = rgb(style?.fill) {
          fill.setFill()
          f.fill()
        }
        lineColor.setFill()
        NSMakeRect(f.minX, f.maxY - hair, f.width, hair).fill()
        NSMakeRect(f.maxX - hair, f.minY, hair, f.height).fill()
        for edge in style?.edges ?? [] {
          switch edge {
          case "left": strokes.append(NSMakeRect(f.minX, f.minY, 1, f.height))
          case "right": strokes.append(NSMakeRect(f.maxX - 1, f.minY, 1, f.height))
          case "top": strokes.append(NSMakeRect(f.minX, f.minY, f.width, 1))
          default: strokes.append(NSMakeRect(f.minX, f.maxY - 1, f.width, 1))
          }
        }
        let original = sheet[c]
        if !original.isEmpty {
          let text = editor.formulaEnabled ? sheet.display(c) : original
          let num = Double(text)
          let value =
            style?.percent == true && num != nil
            ? String(format: "%.2f%%", num! * 100)
            : style?.decimals == true && num != nil ? String(format: "%.2f", num!) : text
          let ink =
            rgb(style?.ink) ?? (rgb(style?.fill) == nil ? NSColor.labelColor : NSColor.black)
          let alignRight =
            num != nil && !sheet.texts.contains(c) && (editor.formulaEnabled || numeric(text))
          let alignment: [String: NSTextAlignment] = [
            "center": .center, "right": .right, "left": .left,
          ]
          NSGraphicsContext.saveGraphicsState()
          NSBezierPath(rect: f).addClip()
          paint(
            value, f, ink, alignment[style?.align ?? ""] ?? (alignRight ? .right : .left),
            style?.bold ?? false, editor.fontSize, style?.italic ?? false, style?.wrap ?? false,
            style?.underline ?? false)
          NSGraphicsContext.restoreGraphicsState()
        }
      }
    }
    NSColor.labelColor.withAlphaComponent(0.8).setFill()
    for stroke in strokes { stroke.fill() }
    if let t = tracking, let dest = t.target {
      let preview =
        t.fill
        ? area.union(rect(dest))
        : rect(dest).union(rect(Cell(dest.row + rs.count - 1, dest.col + cs.count - 1)))
      green.withAlphaComponent(0.14).setFill()
      preview.fill()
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
    for r in a.row...b.row where ys[r + 1] > ys[r] {
      header(
        String(r + 1), NSMakeRect(v.minX, rect(Cell(r, 0)).minY, left, ys[r + 1] - ys[r]),
        rs.contains(r))
    }
    for col in a.col...b.col {
      header(
        Cell.letter(col) + (sheet.filters[col] == nil ? "" : " ▾"),
        NSMakeRect(rect(Cell(0, col)).minX, v.minY, xs[col + 1] - xs[col], top), cs.contains(col))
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
    if let d = drag {
      green.setFill()
      if d.row {
        NSMakeRect(
          v.minX, ys[d.i] + d.current + (d.i == 0 && sheet.frozenRow ? v.minY : 0), v.width, 2
        ).fill()
      } else {
        NSMakeRect(
          xs[d.i] + d.current + (d.i == 0 && sheet.frozenCol ? v.minX : 0), v.minY, 2, v.height
        ).fill()
      }
    }
  }
  func select(_ c: Cell, extend: Bool = false, reveal: Bool = true) {
    var next = Cell(min(199999, max(c.row, 0)), min(2047, max(c.col, 0)))
    let step = next.row < end.row ? -1 : 1
    while next.row > 0 && next.row + 1 < ys.count && ys[next.row] == ys[next.row + 1] {
      next.row += step
    }
    next.row = min(199999, next.row)
    if !extend {
      next = sheet.anchor(next)
      point = next
    }
    end = next
    let f = rect(end)
    if f.maxX > bounds.maxX || f.maxY > bounds.maxY { resize() }
    if reveal {
      let v = visibleRect
      let dx = left + pinnedWidth
      let dy = top + pinnedHeight
      let x =
        sheet.frozenCol && next.col == 0 ? v.minX : max(f.maxX - v.width, min(v.minX, f.minX - dx))
      let y =
        sheet.frozenRow && next.row == 0 ? v.minY : max(f.maxY - v.height, min(v.minY, f.minY - dy))
      if x != v.minX || y != v.minY { scroll(NSPoint(x: max(0, x), y: max(0, y))) }
    }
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
      if allCols != allRows && editor.book.warning == nil {
        let n =
          allCols
          ? (abs(p.y - visibleRect.minY - top - pinnedHeight) <= 4 && sheet.frozenRow
            ? p.y - visibleRect.minY : translated(p).y)
          : (abs(p.x - visibleRect.minX - left - pinnedWidth) <= 4 && sheet.frozenCol
            ? p.x - visibleRect.minX : translated(p).x)
        let edges = allCols ? ys : xs
        var i = allCols ? c.row : c.col
        if abs(edges[i] - n) <= 4 { i -= 1 }
        while i >= 0 && edges[i] == edges[i + 1] { i -= 1 }
        if i >= 0 && abs(edges[i + 1] - n) <= 4 {
          if e.clickCount == 2 {
            editor.autoFit(row: allCols, index: i)
            return
          }
          let size = edges[i + 1] - edges[i]
          drag = (allCols, i, allCols ? p.y : p.x, size, size)
          return
        }
      }
      if allCols != allRows { headerDrag = allCols }
      let anchor = e.modifierFlags.contains(.shift) ? point : c
      point = Cell(allRows ? 0 : anchor.row, allCols ? 0 : anchor.col)
      select(
        Cell(allRows ? max(0, sheet.height - 1) : c.row, allCols ? max(0, sheet.width - 1) : c.col),
        extend: true, reveal: false)
      return
    }
    let area = editorRect(point).union(editorRect(end))
    if editor.brush != nil {
      select(c)
      return
    }
    if abs(p.x - area.maxX) <= 6 && abs(p.y - area.maxY) <= 6 {
      if e.clickCount == 2 { editor.fillAdjacent() } else { tracking = (true, c, nil) }
      return
    }
    if area.insetBy(dx: -3, dy: -3).contains(p) && !area.insetBy(dx: 4, dy: 4).contains(p) {
      let (rs, cs) = range
      tracking = (
        false,
        Cell(
          min(max(c.row, rs.lowerBound), rs.upperBound),
          min(max(c.col, cs.lowerBound), cs.upperBound)), nil
      )
      return
    }
    select(c, extend: e.modifierFlags.contains(.shift))
    if e.clickCount == 2 { editor.edit(nil) }
  }
  override func mouseDragged(with e: NSEvent) {
    if let d = drag {
      let p = convert(e.locationInWindow, from: nil)
      drag?.current = min(
        (d.row ? 540 : 1800) * scale,
        max((d.row ? 18 : 36) * scale, d.size + (d.row ? p.y : p.x) - d.start))
      needsDisplay = true
      return
    }
    let c = at(convert(e.locationInWindow, from: nil))
    if let t = tracking {
      let (rs, cs) = range
      let dest =
        t.fill
        ? Cell(max(c.row, rs.upperBound), max(c.col, cs.upperBound))
        : Cell(
          max(0, rs.lowerBound + c.row - t.origin.row), max(0, cs.lowerBound + c.col - t.origin.col)
        )
      tracking?.target = dest
      needsDisplay = true
      return
    }
    if let row = headerDrag {
      select(
        row ? Cell(c.row, max(0, sheet.width - 1)) : Cell(max(0, sheet.height - 1), c.col),
        extend: true, reveal: false)
    } else if c != end {
      select(c, extend: true)
    }
  }
  override func mouseUp(with e: NSEvent) {
    headerDrag = nil
    if let t = tracking {
      tracking = nil
      needsDisplay = true
      if let dest = t.target {
        editor.dragBlock(dest, fill: t.fill, copy: e.modifierFlags.contains(.option))
      }
      return
    }
    if let brush = editor.brush {
      editor.brush = nil
      editor.formatRange(brush)
      return
    }
    guard let d = drag else { return }
    drag = nil
    needsDisplay = true
    if d.current != d.size { editor.dimension(d.row, d.i, d.current / scale) }
  }
  override func keyDown(with e: NSEvent) {
    let shift = e.modifierFlags.contains(.shift)
    let c = shift ? end : point
    let last = sheet.merges[c] ?? c
    if e.modifierFlags.contains(.command), (123...126).contains(e.keyCode) {
      editor.jump(
        e.keyCode == 125 ? 1 : e.keyCode == 126 ? -1 : 0,
        e.keyCode == 124 ? 1 : e.keyCode == 123 ? -1 : 0, extend: shift)
      return
    }
    if e.keyCode == 36 && e.modifierFlags.contains(.option) {
      editor.edit(nil)
      editor.lineBreak()
      return
    }
    switch e.keyCode {
    case 123: select(Cell(c.row, c.col - 1), extend: shift)
    case 124: select(Cell(c.row, last.col + 1), extend: shift)
    case 125: select(Cell(last.row + 1, c.col), extend: shift)
    case 126: select(Cell(c.row - 1, c.col), extend: shift)
    case 48: select(Cell(point.row, shift ? point.col - 1 : last.col + 1))
    case 36, 76, 120: editor.edit(nil)
    case 51, 117: editor.erase()
    case 53:
      editor.brush = nil
      select(point)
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
