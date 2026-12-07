import SwiftUI
import WidgetKit

/// Today's colors at one warmth. Calm is the board's afternoon azure, exactly. As leave-by gets close the hue
/// travels the way a sky does at dusk (violet, rose, red) toward the style's orange, in steps computed in OKLCH so
/// white ink keeps 4.5:1 on the field the whole way (which is why the last stop is #D54200 and not the brighter
/// #FF5A1F: white on that is 3.1:1). Bands stay tone on tone at every step.
struct VividTodayPalette {
    let top: HexColor
    let topLow: HexColor
    let event: HexColor
    let base: HexColor
    let tint: HexColor
    /// Opacity only (the system's tinted mode flattens every color).
    let flat: Bool

    /// Warmth 0, 0.05 ... 1: field, event band, base band, second ink.
    static let ramp: [[UInt32]] = [
        [0x1670EE, 0x0A44BE, 0x062E8C, 0xCFE0FF],
        [0x5167F1, 0x3D3DC0, 0x2B2A8F, 0xD6DEFF],
        [0x6B61EF, 0x5137BE, 0x3A278D, 0xDBDCFE],
        [0x7E5BEC, 0x6033BA, 0x46248A, 0xE0DAFC],
        [0x8D56E6, 0x6C2EB4, 0x4F2185, 0xE5D9FA],
        [0x9A51DE, 0x762AAD, 0x561E80, 0xE9D7F7],
        [0xA64CD5, 0x7E25A4, 0x5D1B79, 0xEDD6F4],
        [0xB047CB, 0x87219C, 0x631973, 0xF0D5F1],
        [0xB943C0, 0x8D1C92, 0x68166C, 0xF3D4EE],
        [0xC13EB4, 0x931788, 0x6C1365, 0xF6D4EA],
        [0xC83AA7, 0x99117E, 0x70115D, 0xF8D3E6],
        [0xCE369B, 0x9D0B74, 0x730F56, 0xFAD3E3],
        [0xD3328D, 0xA10269, 0x750B4E, 0xFCD3DF],
        [0xD72F7F, 0xA4015E, 0x770A46, 0xFDD3DB],
        [0xDB2C71, 0xA60153, 0x79093E, 0xFED3D7],
        [0xDD2A62, 0xA70248, 0x7A0836, 0xFED3D3],
        [0xDF2A53, 0xA8023C, 0x7B092E, 0xFFD3D0],
        [0xE12B43, 0xAA002F, 0x7C0B26, 0xFFD4CC],
        [0xE12D2F, 0xAB001F, 0x7C0C1C, 0xFED5C9],
        [0xE03010, 0xAB0005, 0x7B0F11, 0xFDD5C6],
        [0xD54200, 0xA12000, 0x791001, 0xFCD6C3],
    ]

    init(warmth: Double, flat: Bool = false) {
        self.flat = flat
        let w = min(1, max(0, warmth))
        let pos = w * Double(Self.ramp.count - 1)
        let i = min(Self.ramp.count - 2, Int(pos))
        let t = pos - Double(i)
        func at(_ k: Int) -> HexColor { HexColor(hex: Self.ramp[i][k]).mix(HexColor(hex: Self.ramp[i + 1][k]), t) }
        top = at(0)
        event = at(1)
        base = at(2)
        tint = at(3)
        // The board's field runs #1670EE to #146AEA: a touch deeper at the foot.
        topLow = w == 0 ? HexColor(hex: 0x146AEA) : top.mix(event, 0.1)
    }

    var ink: Color { .white }
    var secondInk: Color { flat ? .white.opacity(0.8) : tint.color }
    var field: LinearGradient {
        LinearGradient(colors: flat ? [.clear, .clear] : [top.color, topLow.color], startPoint: .top, endPoint: .bottom)
    }
    /// An hour column: 0 is the field, 1 the event band's tone.
    func step(_ t: Double) -> Color { flat ? .white.opacity(0.1 * t) : topLow.mix(event, t).color }
    var eventBand: Color { flat ? .white.opacity(0.1) : event.color }
    var baseBand: Color { flat ? .white.opacity(0.2) : base.color }
    var chip: Color { flat ? .white.opacity(0.2) : base.color }
    static let ok = Color(hex: 0x3DDC84)
    static let ask = Color(hex: 0xFFD60A)
}

/// Today, large, in the Vivid look. Laid out in the board's px (338 x 354) and scaled to the widget.
struct VividTodayView: View {
    let model: TodayModel
    let size: CGSize

    @Environment(\.widgetRenderingMode) private var renderingMode
    @Environment(\.redactionReasons) private var redaction
    @Environment(\.vividFlat) private var forceFlat
    @Environment(\.displayScale) private var displayScale

    private var locked: Bool { redaction.contains(.privacy) }
    private var flat: Bool { forceFlat || renderingMode == .accented || renderingMode == .vibrant }

    // Board px.
    private let margin: CGFloat = 20
    private let stripH: CGFloat = 48
    private let midH: CGFloat = 104
    private let baseH: CGFloat = 46

    var body: some View {
        let sc = VScale(size: size, ref: WidgetRef.large)
        let story = TodayStory(model: model, locked: locked)
        let p = VividTodayPalette(warmth: story.warmth, flat: flat)
        let topH = sc.h - stripH - midH - baseH
        // Band edges on whole device pixels, so there is no seam between tones.
        let yStrip = snap(sc(topH)), yMid = snap(sc(topH + stripH)), yBase = snap(sc(sc.h - baseH))
        let lineX0 = margin + 6, lineX1 = sc.w - margin - 2
        let lx: (Double) -> CGFloat = { f in sc(lineX0 + CGFloat(f) * (lineX1 - lineX0)) }

        return VCanvas(width: size.width, height: size.height) {
            // Bands, edge to edge.
            Rectangle().fill(p.field).frame(width: size.width, height: yMid).at(x: 0, y: 0)
            let ticks = story.dayLine.ticks
            ForEach(Array(ticks.enumerated()), id: \.offset) { i, tick in
                let x = snap(lx(tick.x))
                Rectangle().fill(p.step(Double(i + 1) / Double(ticks.count)))
                    .frame(width: max(0, size.width - x), height: yMid - yStrip)
                    .at(x: x, y: yStrip)
            }
            Rectangle().fill(p.eventBand).frame(width: size.width, height: yBase - yMid).at(x: 0, y: yMid)
            Rectangle().fill(p.baseBand).frame(width: size.width, height: size.height - yBase).at(x: 0, y: yBase)

            // Date and weather.
            header(story, sc, p)
                .frame(width: sc(sc.w - 2 * margin), height: sc(18))
                .at(x: sc(margin), y: sc(16))

            // The big fact.
            hero(story, sc, p, topH: topH)

            // The day line, to scale.
            dayLine(story.dayLine, sc, p, lx: lx)
                .frame(width: size.width, height: yMid - yStrip, alignment: .topLeading)
                .at(x: 0, y: yStrip)

            // The event.
            mid(story, sc, p)
                .frame(width: sc(sc.w - 2 * margin), height: yBase - yMid, alignment: .topLeading)
                .at(x: sc(margin), y: yMid)
            if let url = story.mapsURL {
                Link(destination: url) { Color.clear.contentShape(Rectangle()) }
                    .frame(width: size.width, height: yBase - yMid)
                    .at(x: 0, y: yMid)
                    .accessibilityLabel("Directions")
            }

            // What needs you.
            needs(story.needs, sc, p)
                .frame(width: sc(sc.w - 2 * margin), height: size.height - yBase)
                .at(x: sc(margin), y: yBase)
            if let url = story.needsURL {
                Link(destination: url) { Color.clear.contentShape(Rectangle()) }
                    .frame(width: size.width, height: size.height - yBase)
                    .at(x: 0, y: yBase)
                    .accessibilityLabel("What needs you")
            }
        }
        .foregroundStyle(p.ink)
    }

    private func snap(_ v: CGFloat) -> CGFloat { (v * displayScale).rounded() / displayScale }

    // MARK: Header

    @ViewBuilder
    private func header(_ story: TodayStory, _ sc: VScale, _ p: VividTodayPalette) -> some View {
        HStack(spacing: sc(8)) {
            Text(story.date.uppercased()).v(sc, 12, .bold, em: 0.06)
                .lineLimit(1)
                .layoutPriority(2)
            Spacer(minLength: 0)
            if let age = story.ageNote {
                Text(age).v(sc, 12, .bold).lineLimit(1)
            } else if let brief = story.weatherBrief {
                HStack(spacing: sc(5)) {
                    if let g = story.sky.flatMap(VGlyph.sky) { VGlyph(kind: g, size: sc(17)) }
                    Text(brief).v(sc, 12, .bold).lineLimit(1)
                }
            }
        }
    }

    // MARK: Hero

    @ViewBuilder
    private func hero(_ story: TodayStory, _ sc: VScale, _ p: VividTodayPalette, topH: CGFloat) -> some View {
        let width = sc(sc.w - 2 * margin)
        // The numerals sit on a line 9 px above the day strip, as on the board (baseline 147 of 156).
        let baseline = sc(topH - 9.1)
        switch story.hero {
        case .time(let label, let time, let ampm, let chip, let from, let to):
            labelRow(sc, left: label, width: width) {
                if let chip {
                    chipView(sc, p) {
                        DialArc(from: from, to: to, timeZone: model.timeZone)
                            .frame(width: sc(14), height: sc(14))
                        Text(chip).v(sc, 12, .bold).lineLimit(1)
                    }
                }
            }
            .privacySensitive(!locked)
            HStack(alignment: .firstTextBaseline, spacing: sc(6)) {
                Text(time).v(sc, 104, .light, em: -0.02)
                    .lineLimit(1)
                    .minimumScaleFactor(0.6)
                    .widgetAccentable()
                Text(ampm).v(sc, 17, .bold).fixedSize()
            }
            .frame(width: width + sc(4), alignment: .leading)
            .at(x: sc(margin - 4), baseline: baseline)
            .privacySensitive(!locked)
        case .weather(let place, let temp, let words, let chip):
            labelRow(sc, left: place ?? "Weather", width: width) {
                if let chip {
                    chipView(sc, p, leading: 10) { Text(chip).v(sc, 12, .bold).lineLimit(1) }
                }
            }
            HStack(alignment: .firstTextBaseline, spacing: sc(8)) {
                Text(temp).v(sc, 104, .light, em: -0.02)
                    .lineLimit(1)
                    .minimumScaleFactor(0.6)
                    .widgetAccentable()
                HStack(alignment: .firstTextBaseline, spacing: sc(5)) {
                    if let g = story.sky.flatMap(VGlyph.sky) {
                        VGlyph(kind: g, size: sc(22)).alignmentGuide(.firstTextBaseline) { d in d.height * 0.8 }
                    }
                    if let words { Text(words).v(sc, 17, .bold).lineLimit(1) }
                }
            }
            .frame(width: width + sc(4), alignment: .leading)
            .at(x: sc(margin - 4), baseline: baseline)
        case .date(let label, let text):
            labelRow(sc, left: label, width: width) { EmptyView() }
            Text(text).v(sc, 104, .light, em: -0.02)
                .lineLimit(1)
                .minimumScaleFactor(0.6)
                .widgetAccentable()
                .frame(width: width + sc(4), alignment: .leading)
                .at(x: sc(margin - 4), baseline: baseline)
        }
    }

    private func labelRow<Right: View>(_ sc: VScale, left: String, width: CGFloat, @ViewBuilder right: () -> Right) -> some View {
        HStack(spacing: sc(8)) {
            Text(left).v(sc, 17, .semibold).lineLimit(1)
            Spacer(minLength: 0)
            right().layoutPriority(1)
        }
        .frame(width: width, height: sc(22))
        .at(x: sc(margin), y: sc(40))
    }

    private func chipView<C: View>(_ sc: VScale, _ p: VividTodayPalette, leading: CGFloat = 5, @ViewBuilder _ content: () -> C) -> some View {
        HStack(spacing: sc(5)) { content() }
            .padding(.leading, sc(leading))
            .padding(.trailing, sc(10))
            .frame(height: sc(22))
            .background(Capsule().fill(p.chip))
    }

    // MARK: Day line

    @ViewBuilder
    private func dayLine(_ line: TodayLogic.DayLine, _ sc: VScale, _ p: VividTodayPalette, lx: @escaping (Double) -> CGFloat) -> some View {
        let y = sc(13)
        let fontPt = sc.type(12)
        let nowLabelEnd = sc(margin) + fontPt * 2.4 + sc(8)
        let rightEdge = sc(sc.w - margin)
        VCanvas(width: sc(sc.w), height: sc(stripH)) {
            // The 2 px track from now to the end.
            Capsule().fill(.white.opacity(0.5))
                .frame(width: lx(1) - lx(0), height: sc(2))
                .at(x: lx(0), y: y - sc(1))
            // Now: a dot in a halo.
            Circle().fill(.white.opacity(0.3)).frame(width: sc(15), height: sc(15)).at(x: lx(0) - sc(7.5), y: y - sc(7.5))
            Circle().fill(.white).frame(width: sc(8.4), height: sc(8.4)).at(x: lx(0) - sc(4.2), y: y - sc(4.2))
            // The trip: a 7 px bar from leaving to arriving. Leaving late, the part past the start is fainter.
            if let t = line.travel {
                let x0 = lx(t.lowerBound), x1 = max(lx(t.upperBound), lx(t.lowerBound) + sc(7))
                if line.late, let m = line.mark, m > t.lowerBound, m < t.upperBound {
                    Capsule().fill(.white.opacity(0.5)).frame(width: x1 - x0, height: sc(7)).at(x: x0, y: y - sc(3.5))
                    Capsule().fill(.white).frame(width: max(sc(7), lx(m) - x0), height: sc(7)).at(x: x0, y: y - sc(3.5))
                } else {
                    Capsule().fill(.white).frame(width: x1 - x0, height: sc(7)).at(x: x0, y: y - sc(3.5))
                }
            }
            // The event: a tick.
            if let m = line.mark {
                RoundedRectangle(cornerRadius: sc(1.5)).fill(.white)
                    .frame(width: sc(3), height: sc(14))
                    .at(x: lx(m) - sc(1.5), y: y - sc(7))
            }
            Text("Now").v(sc, 12, .bold).fixedSize().at(x: sc(margin), y: sc(26))
            ForEach(Array(line.ticks.enumerated()), id: \.offset) { _, tick in
                let x = lx(tick.x) + sc(6)
                let w = fontPt * 0.62 * CGFloat(tick.label.count)
                if x >= nowLabelEnd, x + w <= rightEdge {
                    Text(tick.label).v(sc, 12, .semibold).fixedSize().at(x: x, y: sc(26))
                }
            }
        }
        .accessibilityHidden(true)
    }

    // MARK: Event band

    @ViewBuilder
    private func mid(_ story: TodayStory, _ sc: VScale, _ p: VividTodayPalette) -> some View {
        let width = sc(sc.w - 2 * margin)
        switch story.mid {
        case .event(let title, let time, let sub, let route, let note, let week):
            VStack(alignment: .leading, spacing: 0) {
                HStack(alignment: .firstTextBaseline, spacing: sc(10)) {
                    Text(title).v(sc, 17, .bold).lineLimit(1)
                    Spacer(minLength: 0)
                    Text(time).v(sc, 17, .semibold).fixedSize().layoutPriority(1)
                }
                .frame(height: sc(22))
                Text(sub ?? " ").v(sc, 12, .semibold).foregroundStyle(p.secondInk).lineLimit(1)
                    .frame(height: sc(16))
                if let route {
                    routeStrip(route, sc, p).padding(.top, sc(9))
                } else if let note {
                    noteStrip(note, sc).padding(.top, sc(9))
                } else if let week {
                    weekStrip(week, sc, p).padding(.top, sc(9))
                }
            }
            .padding(.top, sc(12))
            .frame(width: width, alignment: .leading)
            .privacySensitive(!locked)
        case .clear(let title, let sub, let week):
            VStack(alignment: .leading, spacing: 0) {
                Text(title).v(sc, 17, .bold).lineLimit(1).frame(height: sc(22))
                Text(sub ?? " ").v(sc, 12, .semibold).foregroundStyle(p.secondInk).lineLimit(1)
                    .frame(height: sc(16))
                    .privacySensitive(!locked)
                weekStrip(week, sc, p).padding(.top, sc(9)).privacySensitive(!locked)
            }
            .padding(.top, sc(12))
            .frame(width: width, alignment: .leading)
        case .note(let title, let sub):
            HStack(spacing: sc(10)) {
                if locked { VGlyph(kind: .lock, size: sc(22)) }
                VStack(alignment: .leading, spacing: sc(2)) {
                    Text(title).v(sc, 17, .bold).lineLimit(1)
                    if let sub { Text(sub).v(sc, 12, .semibold).foregroundStyle(p.secondInk).lineLimit(2) }
                }
                Spacer(minLength: 0)
            }
            .frame(width: width, height: sc(midH), alignment: .leading)
        }
    }

    /// Real line bullets, the ride between them, a ring where it ends; under it the first station (or the time),
    /// the time (or the change), and the last station.
    @ViewBuilder
    private func routeStrip(_ r: TodayLogic.Route, _ sc: VScale, _ p: VividTodayPalette) -> some View {
        VStack(alignment: .leading, spacing: sc(3)) {
            HStack(spacing: 0) {
                switch r.kind {
                case .transit:
                    ForEach(Array(r.stops.enumerated()), id: \.offset) { _, stop in
                        LineBullet(line: stop.line, color: stop.color, sc: sc, ground: p.event, flat: flat)
                        Capsule().fill(.white).frame(height: sc(3)).padding(.horizontal, sc(5))
                    }
                case .walk:
                    Circle().fill(.white).frame(width: sc(10), height: sc(10))
                    DotRow(dot: sc(3), gap: sc(6)).frame(height: sc(3)).padding(.horizontal, sc(6))
                case .other:
                    Circle().fill(.white).frame(width: sc(10), height: sc(10))
                    Capsule().fill(.white).frame(height: sc(3)).padding(.horizontal, sc(5))
                }
                Circle().strokeBorder(.white, lineWidth: sc(3)).frame(width: sc(12), height: sc(12))
            }
            .frame(height: sc(22))
            .accessibilityHidden(true)
            HStack(alignment: .firstTextBaseline, spacing: sc(8)) {
                if let s = r.start {
                    Text(s).v(sc, 12, r.startIsDuration ? .bold : .semibold).lineLimit(1)
                        .layoutPriority(r.startIsDuration ? 2 : 0)
                }
                Spacer(minLength: 0)
                if let m = r.middle {
                    Text(m).v(sc, 12, r.startIsDuration ? .semibold : .bold).lineLimit(1)
                        .layoutPriority(r.startIsDuration ? 0 : 2)
                    Spacer(minLength: 0)
                }
                if let e = r.end {
                    Text(e).v(sc, 12, .semibold).lineLimit(1).layoutPriority(1)
                }
            }
            .frame(height: sc(14))
        }
    }

    /// Why there is no leave time, in the hub's words, by the ring that stands for the place.
    private func noteStrip(_ note: String, _ sc: VScale) -> some View {
        HStack(spacing: sc(8)) {
            ZStack {
                Circle().strokeBorder(.white, lineWidth: sc(3)).frame(width: sc(12), height: sc(12))
                Circle().fill(.white).frame(width: sc(3), height: sc(3))
            }
            .accessibilityHidden(true)
            Text(note).v(sc, 12, .bold).lineLimit(2).fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
        }
        .frame(minHeight: sc(22))
    }

    /// The days until what is next: a ring for today, a small ring per empty day, a dot for the day of the event.
    @ViewBuilder
    private func weekStrip(_ w: TodayStory.Week, _ sc: VScale, _ p: VividTodayPalette) -> some View {
        VStack(alignment: .leading, spacing: sc(3)) {
            HStack(spacing: 0) {
                ForEach(0..<w.emptyDays, id: \.self) { i in
                    if i == 0 {
                        Circle().strokeBorder(.white, lineWidth: sc(3)).frame(width: sc(12), height: sc(12))
                    } else {
                        Circle().strokeBorder(.white, lineWidth: sc(2)).frame(width: sc(8), height: sc(8))
                    }
                    if i < w.emptyDays - 1 || w.hasEnd {
                        Capsule().fill(.white.opacity(0.5)).frame(height: sc(2)).padding(.horizontal, sc(5))
                    }
                }
                if w.hasEnd { Circle().fill(.white).frame(width: sc(12), height: sc(12)) }
            }
            .frame(height: sc(22))
            .accessibilityHidden(true)
            HStack(alignment: .firstTextBaseline, spacing: sc(8)) {
                Text(w.leftLabel).v(sc, 12, .bold).lineLimit(1)
                Spacer(minLength: 0)
                if let r = w.rightLabel { Text(r).v(sc, 12, .semibold).fixedSize().layoutPriority(1) }
            }
            .frame(height: sc(14))
        }
    }

    // MARK: Bottom band

    @ViewBuilder
    private func needs(_ n: TodayStory.Needs, _ sc: VScale, _ p: VividTodayPalette) -> some View {
        switch n {
        case .clear(let title, let detail, let rings):
            // The title is never cut: the rings get smaller first, then go (the detail line still says how many).
            // A ring per steward or none, never fewer.
            ViewThatFits(in: .horizontal) {
                clearBand(title, detail, rings: rings, ring: 14, sc, p)
                clearBand(title, detail, rings: rings, ring: 12, sc, p)
                clearBand(title, detail, rings: rings, ring: 10, sc, p)
                clearBand(title, detail, rings: 0, ring: 0, sc, p)
            }
        case .asks(let count, let title, let detail):
            HStack(spacing: sc(10)) {
                ZStack {
                    if flat { Circle().strokeBorder(.white, lineWidth: sc(2)) } else { Circle().fill(VividTodayPalette.ask) }
                    Text(count > 99 ? "99+" : "\(count)")
                        .font(.system(size: sc.type(count > 9 ? 11 : 14), weight: .heavy))
                        .foregroundStyle(flat ? Color.white : p.base.color)
                }
                .frame(width: sc(26), height: sc(26))
                .widgetAccentable()
                lines(title, detail, sc, p).privacySensitive(!locked)
                Spacer(minLength: 0)
            }
        case .unknown(let title, let detail):
            HStack(spacing: sc(10)) {
                Circle().strokeBorder(.white.opacity(0.5), lineWidth: sc(2)).frame(width: sc(26), height: sc(26))
                lines(title, detail, sc, p)
                Spacer(minLength: 0)
            }
        }
    }

    /// Nothing needs you: the check, the words, and a ring per thing in progress, `ring` board px across.
    private func clearBand(_ title: String, _ detail: String?, rings: Int, ring: CGFloat, _ sc: VScale, _ p: VividTodayPalette) -> some View {
        HStack(spacing: sc(10)) {
            ZStack {
                if !flat { Circle().fill(VividTodayPalette.ok) }
                VGlyph(kind: .check, size: sc(26), color: flat ? .white : p.base.color)
            }
            .frame(width: sc(26), height: sc(26))
            .widgetAccentable()
            lines(title, detail, sc, p)
            Spacer(minLength: 0)
            if rings > 0 {
                HStack(spacing: sc(4 * ring / 14)) {
                    ForEach(0..<rings, id: \.self) { i in
                        WorkingRing(turn: [0, 95, 200, 290, 40][i % 5]).frame(width: sc(ring), height: sc(ring))
                    }
                }
                .accessibilityHidden(true)
            }
        }
    }

    private func lines(_ title: String, _ detail: String?, _ sc: VScale, _ p: VividTodayPalette) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(title).v(sc, 17, .bold).lineLimit(1).frame(height: sc(20))
            if let detail {
                Text(detail).v(sc, 12, .semibold).foregroundStyle(p.secondInk).lineLimit(1).frame(height: sc(15))
            }
        }
    }
}

/// A subway bullet in the line's own color with a white ring. The letter is white, or dark on a light line
/// (L gray, N Q R W yellow) so it reads on every bullet. A bus or an unnamed line is a white pill.
struct LineBullet: View {
    let line: String?
    let color: HexColor?
    let sc: VScale
    let ground: HexColor
    let flat: Bool

    var body: some View {
        let text = line ?? ""
        let fill = color ?? .white
        let dark = fill.luminance > 0.34
        let ink: Color = color == nil ? ground.color : (dark ? Color(hex: 0x111111) : .white)
        let wide = text.count > 1
        ZStack {
            if flat {
                Capsule().strokeBorder(.white, lineWidth: sc(1.5))
            } else {
                Capsule().fill(fill.color)
                Capsule().strokeBorder(.white, lineWidth: sc(1.5)).padding(-sc(1.5))
            }
            Text(text)
                .font(.system(size: sc.type(wide ? 11 : 12), weight: .heavy))
                .foregroundStyle(flat ? Color.white : ink)
                .lineLimit(1)
                .fixedSize()
                .padding(.horizontal, wide ? sc(6) : 0)
        }
        .frame(minWidth: sc(22))
        .frame(height: sc(22))
        .fixedSize()
    }
}

/// A row of dots: a walk.
struct DotRow: View {
    let dot: CGFloat
    let gap: CGFloat

    var body: some View {
        GeometryReader { g in
            let n = max(1, Int((g.size.width + gap) / (dot + gap)))
            let pitch = n > 1 ? (g.size.width - dot) / CGFloat(n - 1) : 0
            ForEach(0..<n, id: \.self) { i in
                Circle().fill(.white).frame(width: dot, height: dot).offset(x: CGFloat(i) * pitch)
            }
        }
    }
}

/// The 12 hour dial in the countdown chip: a faint ring, and the arc between two clock times.
struct DialArc: View {
    let from: Date
    let to: Date
    let timeZone: TimeZone

    private func angle(_ d: Date) -> Double {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = timeZone
        let c = cal.dateComponents([.hour, .minute], from: d)
        return (Double((c.hour ?? 0) % 12) + Double(c.minute ?? 0) / 60) * 30
    }

    private var sweep: Double {
        if to.timeIntervalSince(from) >= 12 * 3600 { return 360 }
        let d = (angle(to) - angle(from)).truncatingRemainder(dividingBy: 360)
        return d < 0 ? d + 360 : d
    }

    private func arc(center: CGPoint, radius r: CGFloat) -> Path {
        var p = Path()
        let a0 = angle(from), sw = sweep
        let steps = max(2, Int(sw / 6))
        for i in 0...steps {
            let a = (a0 + sw * Double(i) / Double(steps) - 90) * .pi / 180
            let pt = CGPoint(x: center.x + r * CGFloat(cos(a)), y: center.y + r * CGFloat(sin(a)))
            if i == 0 { p.move(to: pt) } else { p.addLine(to: pt) }
        }
        return p
    }

    var body: some View {
        GeometryReader { g in
            let side = min(g.size.width, g.size.height)
            let r = side * 5 / 14, lw = side * 2 / 14
            let center = CGPoint(x: g.size.width / 2, y: g.size.height / 2)
            ZStack {
                Circle().stroke(.white.opacity(0.32), lineWidth: lw).frame(width: r * 2, height: r * 2)
                arc(center: center, radius: r)
                    .stroke(.white, style: StrokeStyle(lineWidth: lw, lineCap: .round, lineJoin: .round))
            }
            .frame(width: g.size.width, height: g.size.height)
        }
        .accessibilityHidden(true)
    }
}

/// One steward at work: a faint ring with a quarter arc, each turned differently.
struct WorkingRing: View {
    let turn: Double

    var body: some View {
        GeometryReader { g in
            let side = min(g.size.width, g.size.height)
            let lw = side * 2 / 14
            ZStack {
                Circle().stroke(.white.opacity(0.3), lineWidth: lw)
                Circle().trim(from: 0, to: 0.25)
                    .stroke(.white, style: StrokeStyle(lineWidth: lw, lineCap: .round))
                    .rotationEffect(.degrees(turn - 90))
            }
            .padding(side * 2 / 14)
        }
    }
}
