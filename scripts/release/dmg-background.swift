// Draws the window that opens with Margin's .dmg: a page with a margin rule, "Applications"
// run over with a highlighter, a pen arrow from Margin to the Applications folder, and a sticky
// note in the margin with what to do next. Writes background.png and background@2x.png.
//
//   swift scripts/release/dmg-background.swift Branding/dmg
//   swift scripts/release/dmg-background.swift Branding/dmg --preview preview.png
//
// --preview also draws the two icons and their names where Finder puts them, to check the
// layout without opening the .dmg. The layout numbers below must match dmg-settings.py.
//
// The page is 660 by 420 points, the inside of the window. The image runs 60 points longer,
// in plain paper, because Finder counts the title bar in the window's height and title bars
// differ between macOS versions: whatever is left over below the page is still paper.

import AppKit

let page = CGSize(width: 660, height: 420)
let canvas = CGSize(width: page.width, height: page.height + 60)
let appCenter = CGPoint(x: 180, y: 214)
let applicationsCenter = CGPoint(x: 480, y: 214)
let iconSize: CGFloat = 128
let textSize: CGFloat = 13

func color(_ hex: UInt32, _ alpha: CGFloat = 1) -> NSColor {
    NSColor(srgbRed: CGFloat((hex >> 16) & 0xFF) / 255, green: CGFloat((hex >> 8) & 0xFF) / 255,
            blue: CGFloat(hex & 0xFF) / 255, alpha: alpha)
}

let paper = color(0xFAF7F0)
let ink = color(0x141414)
let highlighter = color(0xFFD43B)
let marginRule = color(0xFF6B4A)
let ruledLine = color(0xE9E2D4)

/// New York, the serif the app's panel uses.
func newYork(_ size: CGFloat, _ weight: NSFont.Weight = .regular) -> NSFont {
    let system = NSFont.systemFont(ofSize: size, weight: weight)
    guard let serif = system.fontDescriptor.withDesign(.serif) else { return system }
    return NSFont(descriptor: serif, size: size) ?? system
}

// MARK: - Pen strokes

func cubic(_ p: [CGPoint], _ t: CGFloat) -> CGPoint {
    let u = 1 - t
    let a = u * u * u, b = 3 * u * u * t, c = 3 * u * t * t, d = t * t * t
    return CGPoint(x: a * p[0].x + b * p[1].x + c * p[2].x + d * p[3].x,
                   y: a * p[0].y + b * p[1].y + c * p[2].y + d * p[3].y)
}

func smoothstep(_ edge0: CGFloat, _ edge1: CGFloat, _ x: CGFloat) -> CGFloat {
    let t = min(max((x - edge0) / (edge1 - edge0), 0), 1)
    return t * t * (3 - 2 * t)
}

/// Draws a pen line along a cubic curve in the current fill color: thin where the pen lands,
/// fuller in the middle, with a slight waver so it looks drawn by hand rather than by a ruler.
func penStroke(_ points: [CGPoint], start: CGFloat, middle: CGFloat, end: CGFloat,
               waver: CGFloat = 0.5, phase: CGFloat = 0) {
    let steps = 160
    var left: [CGPoint] = [], right: [CGPoint] = []
    var spine: [CGPoint] = []
    for i in 0...steps {
        let t = CGFloat(i) / CGFloat(steps)
        let p = cubic(points, t)
        let ahead = cubic(points, min(t + 0.002, 1)), behind = cubic(points, max(t - 0.002, 0))
        var dx = ahead.x - behind.x, dy = ahead.y - behind.y
        let length = max(hypot(dx, dy), 0.0001)
        dx /= length; dy /= length
        let rise = smoothstep(0, 0.3, t), fall = smoothstep(0.6, 1, t)
        let width = start + (middle - start) * rise + (end - middle) * fall
        let drift = waver * (0.6 * sin(t * 7.1 + phase) + 0.4 * sin(t * 15.3 + phase * 1.7))
        let centre = CGPoint(x: p.x - dy * drift, y: p.y + dx * drift)
        spine.append(centre)
        left.append(CGPoint(x: centre.x - dy * width / 2, y: centre.y + dx * width / 2))
        right.append(CGPoint(x: centre.x + dy * width / 2, y: centre.y - dx * width / 2))
    }
    let body = NSBezierPath()
    body.move(to: left[0])
    for p in left.dropFirst() { body.line(to: p) }
    for p in right.reversed() { body.line(to: p) }
    body.close()
    body.fill()
    // Round ends, the way a felt tip leaves them. Filled on their own, so they add to the
    // line instead of cutting holes where their winding runs against it.
    let first = spine[0], last = spine[spine.count - 1]
    NSBezierPath(ovalIn: CGRect(x: first.x - start / 2, y: first.y - start / 2, width: start, height: start)).fill()
    NSBezierPath(ovalIn: CGRect(x: last.x - end / 2, y: last.y - end / 2, width: end, height: end)).fill()
}

// MARK: - The page

func drawPage(preview: Bool) {
    paper.setFill()
    CGRect(origin: .zero, size: canvas).fill()

    // Faint ruled lines, like a notebook page.
    ruledLine.setStroke()
    var y: CGFloat = 126
    while y < canvas.height {
        let line = NSBezierPath()
        line.move(to: CGPoint(x: 0, y: y))
        line.line(to: CGPoint(x: canvas.width, y: y))
        line.lineWidth = 1
        line.stroke()
        y += 34
    }

    // The margin rule.
    let rule = NSBezierPath()
    rule.move(to: CGPoint(x: 62, y: 0))
    rule.line(to: CGPoint(x: 62, y: canvas.height))
    rule.lineWidth = 1.5
    marginRule.withAlphaComponent(0.75).setStroke()
    rule.stroke()

    drawHeadline()
    drawArrow()
    drawStickyNote()
    if preview { drawIcons() }
}

func drawHeadline() {
    let font = newYork(25, .medium)
    let attributes: [NSAttributedString.Key: Any] = [.font: font, .foregroundColor: ink]
    let lead = "Drag Margin into ", word = "Applications"
    let whole = NSAttributedString(string: lead + word, attributes: attributes)
    let size = whole.size()
    let origin = CGPoint(x: ((appCenter.x + applicationsCenter.x) - size.width) / 2, y: 52)

    // A highlighter pass over "Applications", a little uneven at the ends.
    let leadWidth = NSAttributedString(string: lead, attributes: attributes).size().width
    let wordWidth = NSAttributedString(string: word, attributes: attributes).size().width
    let x0 = origin.x + leadWidth - 3.5, x1 = origin.x + leadWidth + wordWidth + 7
    let top = origin.y + size.height * 0.30, bottom = origin.y + size.height * 0.98
    let swipe = NSBezierPath()
    swipe.move(to: CGPoint(x: x0 + 2, y: top + 2.5))
    swipe.curve(to: CGPoint(x: x1, y: top - 0.5), controlPoint1: CGPoint(x: x0 + 60, y: top - 1.5),
                controlPoint2: CGPoint(x: x1 - 50, y: top + 1))
    swipe.curve(to: CGPoint(x: x1 - 3, y: bottom - 1), controlPoint1: CGPoint(x: x1 + 3, y: top + 8),
                controlPoint2: CGPoint(x: x1 + 1, y: bottom - 6))
    swipe.curve(to: CGPoint(x: x0, y: bottom + 1.5), controlPoint1: CGPoint(x: x1 - 50, y: bottom + 1),
                controlPoint2: CGPoint(x: x0 + 50, y: bottom + 2.5))
    swipe.curve(to: CGPoint(x: x0 + 2, y: top + 2.5), controlPoint1: CGPoint(x: x0 - 3, y: bottom - 6),
                controlPoint2: CGPoint(x: x0 - 1, y: top + 9))
    swipe.close()
    NSGraphicsContext.current?.compositingOperation = .multiply
    highlighter.withAlphaComponent(0.92).setFill()
    swipe.fill()
    NSGraphicsContext.current?.compositingOperation = .sourceOver

    whole.draw(at: origin)
}

func drawArrow() {
    marginRule.setFill()
    let start = CGPoint(x: appCenter.x + 76, y: appCenter.y + 6)
    let tip = CGPoint(x: applicationsCenter.x - 80, y: applicationsCenter.y + 2)
    let shaft = [start, CGPoint(x: start.x + 38, y: start.y - 50),
                 CGPoint(x: tip.x - 52, y: tip.y - 56), tip]
    penStroke(shaft, start: 2.6, middle: 5.4, end: 4.4, waver: 0.7, phase: 0.4)

    // The head: two short strokes back from the tip, either side of the way the shaft arrives.
    let before = cubic(shaft, 0.97)
    let heading = atan2(tip.y - before.y, tip.x - before.x)
    for (side, phase) in [(CGFloat(1), CGFloat(1.1)), (CGFloat(-1), CGFloat(2.3))] {
        let angle = heading + .pi - side * 0.52
        let length: CGFloat = side > 0 ? 20 : 17
        let end = CGPoint(x: tip.x + cos(angle) * length, y: tip.y + sin(angle) * length)
        let bend = CGPoint(x: (tip.x + end.x) / 2 - sin(angle) * side * 1.5, y: (tip.y + end.y) / 2 + cos(angle) * side * 1.5)
        penStroke([tip, bend, bend, end], start: 4.6, middle: 4, end: 2.6, waver: 0.2, phase: phase)
    }
}

func drawStickyNote() {
    guard let context = NSGraphicsContext.current?.cgContext else { return }
    let size = CGSize(width: 124, height: 104)
    let center = CGPoint(x: 72, y: 330)
    context.saveGState()
    context.translateBy(x: center.x, y: center.y)
    context.rotate(by: -5 * .pi / 180)
    let rect = CGRect(x: -size.width / 2, y: -size.height / 2, width: size.width, height: size.height)

    let shadow = NSShadow()
    shadow.shadowColor = NSColor.black.withAlphaComponent(0.22)
    shadow.shadowOffset = CGSize(width: 1, height: -4)   // Down, in this flipped page.
    shadow.shadowBlurRadius = 9
    NSGraphicsContext.saveGraphicsState()
    shadow.set()
    let note = NSBezierPath(roundedRect: rect, xRadius: 6, yRadius: 6)
    color(0xFFD43B).setFill()
    note.fill()
    NSGraphicsContext.restoreGraphicsState()
    NSGradient(starting: color(0xFFE066), ending: color(0xFFC21A))?.draw(in: note, angle: 60)

    // The asterisk from the app icon's note.
    let star = CGPoint(x: rect.minX + 19, y: rect.minY + 20)
    ink.setStroke()
    for angle in [CGFloat.pi / 2, .pi / 6, -.pi / 6] {
        let arm = NSBezierPath()
        arm.move(to: CGPoint(x: star.x - cos(angle) * 7, y: star.y - sin(angle) * 7))
        arm.line(to: CGPoint(x: star.x + cos(angle) * 7, y: star.y + sin(angle) * 7))
        arm.lineWidth = 3
        arm.lineCapStyle = .round
        arm.stroke()
    }

    let style = NSMutableParagraphStyle()
    style.lineSpacing = 1
    let text = NSAttributedString(string: "Then highlight\nanything and\npress ⌥Space.", attributes: [
        .font: newYork(13), .foregroundColor: ink, .paragraphStyle: style,
    ])
    text.draw(in: CGRect(x: rect.minX + 12, y: rect.minY + 34, width: size.width - 16, height: size.height - 36))
    context.restoreGState()
}

/// What Finder adds on top: the two icons and their names, for the preview only.
func drawIcons() {
    let appIcon = NSImage(contentsOfFile: "Branding/AppIcon.appiconset/icon_256.png") ?? NSImage()
    let folder = NSWorkspace.shared.icon(forFile: "/Applications")
    for (image, center, name) in [(appIcon, appCenter, "Margin"), (folder, applicationsCenter, "Applications")] {
        image.draw(in: CGRect(x: center.x - iconSize / 2, y: center.y - iconSize / 2, width: iconSize, height: iconSize),
                   from: .zero, operation: .sourceOver, fraction: 1, respectFlipped: true, hints: nil)
        let label = NSAttributedString(string: name, attributes: [
            .font: NSFont.systemFont(ofSize: textSize), .foregroundColor: NSColor.black,
        ])
        let size = label.size()
        label.draw(at: CGPoint(x: center.x - size.width / 2, y: center.y + iconSize / 2 + 4))
    }
}

// MARK: - Output

func render(scale: CGFloat, preview: Bool = false) -> Data {
    let width = Int(canvas.width * scale), height = Int(canvas.height * scale)
    let context = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
                            space: CGColorSpace(name: CGColorSpace.sRGB)!,
                            bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!
    context.scaleBy(x: scale, y: scale)
    // Flip, so y runs down the page the way Finder measures icon positions.
    context.translateBy(x: 0, y: canvas.height)
    context.scaleBy(x: 1, y: -1)
    NSGraphicsContext.current = NSGraphicsContext(cgContext: context, flipped: true)
    drawPage(preview: preview)
    NSGraphicsContext.current = nil
    let rep = NSBitmapImageRep(cgImage: context.makeImage()!)
    rep.size = canvas   // So the @2x file says 144 dpi.
    return rep.representation(using: .png, properties: [:])!
}

let arguments = CommandLine.arguments.dropFirst()
guard let folder = arguments.first else {
    FileHandle.standardError.write(Data("Usage: dmg-background.swift <folder> [--preview file.png]\n".utf8))
    exit(1)
}
let directory = URL(fileURLWithPath: folder, isDirectory: true)
try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
try render(scale: 1).write(to: directory.appendingPathComponent("background.png"))
try render(scale: 2).write(to: directory.appendingPathComponent("background@2x.png"))
if let flag = arguments.firstIndex(of: "--preview"), arguments.index(after: flag) < arguments.endIndex {
    try render(scale: 2, preview: true).write(to: URL(fileURLWithPath: arguments[arguments.index(after: flag)]))
}
print("Wrote background.png and background@2x.png to \(directory.path)")
