import SwiftUI
import UIKit
import WidgetKit

// The Vivid look's kit (design/round3/vivid/style.md): colors, the scale from the board's reference sizes, type,
// absolute placement, and the solid glyphs drawn from the board's own SVG paths.

extension Color {
    init(hex: UInt32, opacity: Double = 1) {
        self.init(.sRGB, red: Double((hex >> 16) & 0xFF) / 255, green: Double((hex >> 8) & 0xFF) / 255,
                  blue: Double(hex & 0xFF) / 255, opacity: opacity)
    }

    init(_ h: HexColor, opacity: Double = 1) {
        self.init(.sRGB, red: h.r, green: h.g, blue: h.b, opacity: opacity)
    }
}

extension HexColor {
    func mix(_ o: HexColor, _ t: Double) -> HexColor {
        HexColor(r: r + (o.r - r) * t, g: g + (o.g - g) * t, b: b + (o.b - b) * t)
    }

    var color: Color { Color(self) }
}

/// One scale factor from the board's reference size to the widget's real size. Views are written in the board's
/// px (`sc(20)`), on a canvas `w` x `h` px that is at least the reference size.
struct VScale {
    /// Points per board px.
    let s: CGFloat
    /// The widget in board px.
    let w: CGFloat
    let h: CGFloat

    init(size: CGSize, ref: CGSize) {
        s = max(0.1, min(size.width / ref.width, size.height / ref.height))
        w = size.width / s
        h = size.height / s
    }

    func callAsFunction(_ px: CGFloat) -> CGFloat { px * s }

    /// The point size for a board px size. Small text does not go under 11 pt (my widgets are 0.85 of the board).
    func type(_ px: CGFloat) -> CGFloat { max(px * s, min(px, 11)) }

    func font(_ px: CGFloat, _ weight: Font.Weight) -> Font { .system(size: type(px), weight: weight) }
}

extension Text {
    /// Board type: size in board px, weight, tracking in em.
    func v(_ sc: VScale, _ px: CGFloat, _ weight: Font.Weight, em: CGFloat = 0) -> Text {
        font(sc.font(px, weight)).tracking(em * sc.type(px))
    }
}

extension View {
    /// Inside a `VCanvas`: leading edge `x` from the left, first text baseline `y` from the top (points).
    func at(x: CGFloat, baseline y: CGFloat) -> some View {
        alignmentGuide(.leading) { _ in -x }.alignmentGuide(.top) { d in d[.firstTextBaseline] - y }
    }

    /// Inside a `VCanvas`: top left corner at (x, y) points.
    func at(x: CGFloat, y: CGFloat) -> some View {
        alignmentGuide(.leading) { _ in -x }.alignmentGuide(.top) { _ in -y }
    }
}

/// An absolutely placed layer, like the board's positioned boxes. Children use `.at(...)`.
struct VCanvas<Content: View>: View {
    let width: CGFloat
    let height: CGFloat
    @ViewBuilder var content: Content

    var body: some View {
        ZStack(alignment: .topLeading) {
            Color.clear.frame(width: width, height: height)
            content
        }
        .frame(width: width, height: height, alignment: .topLeading)
    }
}

private struct VividFlatKey: EnvironmentKey { static let defaultValue = false }
extension EnvironmentValues {
    /// The gallery's stand-in for the accented (tinted) rendering mode: draw with opacity only.
    var vividFlat: Bool {
        get { self[VividFlatKey.self] }
        set { self[VividFlatKey.self] = newValue }
    }
}

// MARK: - SVG paths

/// Just enough of the SVG path language for the board's glyphs: M L H V A Z, absolute and relative.
enum SVG {
    static func path(_ d: String) -> Path {
        var p = Path()
        var nums: [CGFloat] = []
        var cmd: Character = "M"
        var cur = CGPoint.zero, start = CGPoint.zero
        var i = d.startIndex

        func flush() {
            var n = nums[...]
            func take() -> CGFloat { n.isEmpty ? 0 : n.removeFirst() }
            var first = true
            repeat {
                switch cmd {
                case "M", "m":
                    let x = take(), y = take()
                    let pt = cmd == "M" ? CGPoint(x: x, y: y) : CGPoint(x: cur.x + x, y: cur.y + y)
                    if first { p.move(to: pt); start = pt } else { p.addLine(to: pt) }
                    cur = pt
                case "L", "l":
                    let x = take(), y = take()
                    cur = cmd == "L" ? CGPoint(x: x, y: y) : CGPoint(x: cur.x + x, y: cur.y + y)
                    p.addLine(to: cur)
                case "H", "h":
                    let x = take()
                    cur = CGPoint(x: cmd == "H" ? x : cur.x + x, y: cur.y)
                    p.addLine(to: cur)
                case "V", "v":
                    let y = take()
                    cur = CGPoint(x: cur.x, y: cmd == "V" ? y : cur.y + y)
                    p.addLine(to: cur)
                case "A", "a":
                    let rx = take(), ry = take(), rot = take(), large = take() != 0, sweep = take() != 0
                    let x = take(), y = take()
                    let end = cmd == "A" ? CGPoint(x: x, y: y) : CGPoint(x: cur.x + x, y: cur.y + y)
                    arc(&p, from: cur, to: end, rx: rx, ry: ry, rotation: rot, large: large, sweep: sweep)
                    cur = end
                case "Z", "z":
                    p.closeSubpath()
                    cur = start
                default:
                    n.removeAll()
                }
                first = false
            } while !n.isEmpty
            nums.removeAll()
        }

        var pending = false
        while i < d.endIndex {
            let ch = d[i]
            if ch.isLetter {
                if pending { flush() }
                cmd = ch
                pending = true
                if ch == "Z" || ch == "z" { flush(); pending = false }
                i = d.index(after: i)
            } else if ch == "-" || ch == "." || ch.isNumber {
                var j = i
                var text = ""
                var seenDot = false
                if d[j] == "-" { text.append("-"); j = d.index(after: j) }
                while j < d.endIndex {
                    let c = d[j]
                    if c.isNumber { text.append(c) }
                    else if c == ".", !seenDot { seenDot = true; text.append(c) }
                    else { break }
                    j = d.index(after: j)
                }
                nums.append(CGFloat(Double(text) ?? 0))
                i = j
            } else {
                i = d.index(after: i)
            }
        }
        if pending { flush() }
        return p
    }

    /// An SVG elliptical arc as cubic curves (the endpoint form turned into a center form, SVG 1.1 F.6.5).
    private static func arc(_ p: inout Path, from p0: CGPoint, to p1: CGPoint, rx: CGFloat, ry: CGFloat,
                            rotation: CGFloat, large: Bool, sweep: Bool) {
        var rx = abs(rx), ry = abs(ry)
        guard rx > 0, ry > 0, p0 != p1 else { p.addLine(to: p1); return }
        let phi = rotation * .pi / 180
        let cosP = cos(phi), sinP = sin(phi)
        let dx = (p0.x - p1.x) / 2, dy = (p0.y - p1.y) / 2
        let x1 = cosP * dx + sinP * dy, y1 = -sinP * dx + cosP * dy
        let lambda = (x1 * x1) / (rx * rx) + (y1 * y1) / (ry * ry)
        if lambda > 1 { rx *= sqrt(lambda); ry *= sqrt(lambda) }
        let num = rx * rx * ry * ry - rx * rx * y1 * y1 - ry * ry * x1 * x1
        let den = rx * rx * y1 * y1 + ry * ry * x1 * x1
        var k = den == 0 ? 0 : sqrt(max(0, num / den))
        if large == sweep { k = -k }
        let cx1 = k * rx * y1 / ry, cy1 = -k * ry * x1 / rx
        let cx = cosP * cx1 - sinP * cy1 + (p0.x + p1.x) / 2
        let cy = sinP * cx1 + cosP * cy1 + (p0.y + p1.y) / 2
        func angle(_ ux: CGFloat, _ uy: CGFloat, _ vx: CGFloat, _ vy: CGFloat) -> CGFloat {
            atan2(ux * vy - uy * vx, ux * vx + uy * vy)
        }
        let a0 = angle(1, 0, (x1 - cx1) / rx, (y1 - cy1) / ry)
        var da = angle((x1 - cx1) / rx, (y1 - cy1) / ry, (-x1 - cx1) / rx, (-y1 - cy1) / ry)
        if !sweep, da > 0 { da -= 2 * .pi }
        if sweep, da < 0 { da += 2 * .pi }
        let pieces = max(1, Int(ceil(abs(da) / (.pi / 2))))
        let step = da / CGFloat(pieces)
        let t = 4 / 3 * tan(step / 4)
        func point(_ a: CGFloat) -> CGPoint {
            CGPoint(x: cx + rx * cos(a) * cosP - ry * sin(a) * sinP, y: cy + rx * cos(a) * sinP + ry * sin(a) * cosP)
        }
        func tangent(_ a: CGFloat) -> CGPoint {
            CGPoint(x: -rx * sin(a) * cosP - ry * cos(a) * sinP, y: -rx * sin(a) * sinP + ry * cos(a) * cosP)
        }
        var a = a0
        for _ in 0..<pieces {
            let b = a + step
            let s = point(a), e = point(b), ts = tangent(a), te = tangent(b)
            p.addCurve(to: e, control1: CGPoint(x: s.x + t * ts.x, y: s.y + t * ts.y),
                       control2: CGPoint(x: e.x - t * te.x, y: e.y - t * te.y))
            a = b
        }
    }
}

// MARK: - Glyphs (solid, on a 24 grid, round joins)

/// A glyph is filled shapes plus stroked lines, all in one color.
struct VGlyph: View {
    enum Kind { case cloud, sun, moon, partly, rain, snow, storm, fog, check, minus, plus, mute, playPause, power, lock }
    let kind: Kind
    let size: CGFloat
    var color: Color = .white

    var body: some View {
        let k = size / 24
        let parts = Self.parts(kind)
        ZStack {
            if !parts.fill.isEmpty { parts.fill.applying(.init(scaleX: k, y: k)).fill(color) }
            if !parts.stroke.isEmpty {
                parts.stroke.applying(.init(scaleX: k, y: k))
                    .stroke(color, style: StrokeStyle(lineWidth: parts.width * k, lineCap: .round, lineJoin: .round))
            }
        }
        .frame(width: size, height: size)
        .accessibilityHidden(true)
    }

    private static func cloudPath(dx: CGFloat = 0, dy: CGFloat = 0, scale: CGFloat = 1) -> Path {
        var p = Path()
        p.addEllipse(in: CGRect(x: 7.2 - 4.4, y: 14.6 - 4.4, width: 8.8, height: 8.8))
        p.addEllipse(in: CGRect(x: 12.4 - 5.8, y: 10.6 - 5.8, width: 11.6, height: 11.6))
        p.addEllipse(in: CGRect(x: 17.6 - 4.8, y: 14.2 - 4.8, width: 9.6, height: 9.6))
        p.addRect(CGRect(x: 7.2, y: 13, width: 10.4, height: 6))
        return p.applying(CGAffineTransform(translationX: dx, y: dy).scaledBy(x: scale, y: scale))
    }

    private static func rays(center: CGPoint, from r0: CGFloat, to r1: CGFloat, count: Int, skip: Set<Int> = []) -> Path {
        var p = Path()
        for i in 0..<count where !skip.contains(i) {
            let a = CGFloat(i) * 2 * .pi / CGFloat(count) - .pi / 2
            p.move(to: CGPoint(x: center.x + r0 * cos(a), y: center.y + r0 * sin(a)))
            p.addLine(to: CGPoint(x: center.x + r1 * cos(a), y: center.y + r1 * sin(a)))
        }
        return p
    }

    static func parts(_ kind: Kind) -> (fill: Path, stroke: Path, width: CGFloat) {
        switch kind {
        case .cloud:
            return (cloudPath(), Path(), 0)
        case .sun:
            var f = Path()
            f.addEllipse(in: CGRect(x: 12 - 4.8, y: 12 - 4.8, width: 9.6, height: 9.6))
            return (f, rays(center: CGPoint(x: 12, y: 12), from: 7.8, to: 10.4, count: 8), 2.4)
        case .moon:
            return (SVG.path("M20.4 14.6A8.6 8.6 0 0 1 9.4 3.6a8.6 8.6 0 1 0 11 11z"), Path(), 0)
        case .partly:
            var f = cloudPath(dx: 4.2, dy: 5.4, scale: 0.8)
            f.addEllipse(in: CGRect(x: 8.4 - 3.7, y: 8.4 - 3.7, width: 7.4, height: 7.4))
            return (f, rays(center: CGPoint(x: 8.4, y: 8.4), from: 5.9, to: 7.6, count: 8, skip: [2, 3, 4]), 2)
        case .rain:
            var s = Path()
            for x in [8.2, 12.6, 17.0] as [CGFloat] { s.move(to: CGPoint(x: x, y: 19.4)); s.addLine(to: CGPoint(x: x - 1.1, y: 22.4)) }
            return (cloudPath(dx: 0, dy: -3.4), s, 2)
        case .snow:
            var f = cloudPath(dx: 0, dy: -3.4)
            for x in [7.6, 12.2, 16.8] as [CGFloat] { f.addEllipse(in: CGRect(x: x - 1.3, y: 20.9 - 1.3, width: 2.6, height: 2.6)) }
            return (f, Path(), 0)
        case .storm:
            var f = cloudPath(dx: 0, dy: -3.4)
            f.addPath(SVG.path("M13.4 17l-3.4 3.9h2.5l-1 3 4-4.5h-2.6l1.2-2.4z"))
            return (f, Path(), 0)
        case .fog:
            var s = Path()
            s.move(to: CGPoint(x: 5.2, y: 19.4)); s.addLine(to: CGPoint(x: 18.8, y: 19.4))
            s.move(to: CGPoint(x: 8, y: 22.6)); s.addLine(to: CGPoint(x: 16, y: 22.6))
            return (cloudPath(dx: 0, dy: -3.4), s, 2)
        case .check:
            return (Path(), SVG.path("M6.9 12.5l3.4 3.4 6.9-7.3"), 2.6)
        case .minus:
            return (Path(), SVG.path("M5.5 12h13"), 2.6)
        case .plus:
            return (Path(), SVG.path("M5.5 12h13M12 5.5v13"), 2.6)
        case .mute:
            return (SVG.path("M2.8 9.4a1 1 0 0 1 1-1h2.9l4.5-3.7a.9.9 0 0 1 1.5.7v13.2a.9.9 0 0 1-1.5.7l-4.5-3.7H3.8a1 1 0 0 1-1-1V9.4z"),
                    SVG.path("M16.2 9.3l5 5.4M21.2 9.3l-5 5.4"), 2.4)
        case .playPause:
            var f = SVG.path("M3.2 6.3a1 1 0 0 1 1.5-.86l8.3 5.7a1 1 0 0 1 0 1.72l-8.3 5.7a1 1 0 0 1-1.5-.86V6.3z")
            f.addRoundedRect(in: CGRect(x: 14.6, y: 5.2, width: 2.8, height: 13.6), cornerSize: CGSize(width: 1.2, height: 1.2))
            f.addRoundedRect(in: CGRect(x: 19, y: 5.2, width: 2.8, height: 13.6), cornerSize: CGSize(width: 1.2, height: 1.2))
            return (f, Path(), 0)
        case .power:
            return (Path(), SVG.path("M12 3.4v7.8M7.2 6.9a7.4 7.4 0 1 0 9.6 0"), 2.6)
        case .lock:
            var f = Path()
            f.addRoundedRect(in: CGRect(x: 5, y: 10.4, width: 14, height: 10.6), cornerSize: CGSize(width: 2.6, height: 2.6))
            return (f, SVG.path("M8.2 10.4V8a3.8 3.8 0 0 1 7.6 0v2.4"), 2.4)
        }
    }

    static func sky(_ s: Wording.Sky) -> Kind? {
        switch s {
        case .sun: return .sun
        case .moon: return .moon
        case .partly: return .partly
        case .cloud: return .cloud
        case .rain: return .rain
        case .snow: return .snow
        case .storm: return .storm
        case .fog: return .fog
        case .wind: return nil
        }
    }
}

/// A tap target that is larger than what is drawn: a pill 37 pt tall on my screen still takes a 44 pt touch.
struct VHit<Label: View>: View {
    var minWidth: CGFloat = 44
    var minHeight: CGFloat = 44
    @ViewBuilder var label: Label

    var body: some View {
        label
            .frame(minWidth: minWidth, minHeight: minHeight)
            .contentShape(Rectangle())
    }
}

// MARK: - Measuring type

/// Text measured before it is drawn, so a look can pick the largest size that sets cleanly (no word broken in two,
/// no more lines than there is room for) instead of finding out by truncating.
enum VMeasure {
    static func font(_ pt: CGFloat, _ weight: UIFont.Weight) -> UIFont { .systemFont(ofSize: pt, weight: weight) }

    static func width(_ text: String, pt: CGFloat, weight: UIFont.Weight) -> CGFloat {
        ceil((text as NSString).size(withAttributes: [.font: font(pt, weight)]).width)
    }

    /// The widest piece that cannot be broken: words, and the halves of a hyphenated word.
    static func widestWord(_ text: String, pt: CGFloat, weight: UIFont.Weight) -> CGFloat {
        var widest: CGFloat = 0
        for word in text.split(whereSeparator: { $0 == " " || $0 == "\n" }) {
            let parts = word.split(separator: "-", omittingEmptySubsequences: true)
            for (i, part) in parts.enumerated() {
                widest = max(widest, width(String(part) + (i < parts.count - 1 ? "-" : ""), pt: pt, weight: weight))
            }
        }
        return widest
    }

    static func lines(_ text: String, pt: CGFloat, weight: UIFont.Weight, width: CGFloat) -> Int {
        let f = font(pt, weight)
        let box = (text as NSString).boundingRect(with: CGSize(width: width, height: .greatestFiniteMagnitude),
                                                  options: [.usesLineFragmentOrigin, .usesFontLeading],
                                                  attributes: [.font: f], context: nil)
        return max(1, Int((box.height / f.lineHeight).rounded()))
    }

    /// The first of `sizes` (points, with the most lines allowed at that size) at which the text sets cleanly in
    /// `width`; the last one if none does (it is then cut with an ellipsis).
    static func fit(_ text: String, width: CGFloat, weight: UIFont.Weight, sizes: [(pt: CGFloat, lines: Int)]) -> (pt: CGFloat, lines: Int) {
        for s in sizes where widestWord(text, pt: s.pt, weight: weight) <= width
            && lines(text, pt: s.pt, weight: weight, width: width) <= s.lines {
            return s
        }
        return sizes.last ?? (17, 2)
    }
}
