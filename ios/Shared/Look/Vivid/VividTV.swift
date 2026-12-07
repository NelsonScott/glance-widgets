import AppIntents
import SwiftUI
import WidgetKit

/// TV, medium, in the Vivid look: black glass lit by the screen when it is on.
struct VividTVView: View {
    let model: TVModel
    let size: CGSize

    @Environment(\.widgetRenderingMode) private var renderingMode
    @Environment(\.redactionReasons) private var redaction
    @Environment(\.vividFlat) private var forceFlat

    private var flat: Bool { forceFlat || renderingMode == .accented || renderingMode == .vibrant }
    private var locked: Bool { redaction.contains(.privacy) }
    private let margin: CGFloat = 20

    static let violet = Color(hex: 0xA259FF)
    static let violetHi = Color(hex: 0xD3B0FF)
    static let violetDeep = Color(hex: 0x3B1296)
    static let label = Color(hex: 0xC9A7FF)
    static let onViolet = Color(hex: 0x12062E)

    private var on: Bool { model.tv != nil && model.power == .on }

    var body: some View {
        let sc = VScale(size: size, ref: WidgetRef.medium)
        let spare = sc.h - WidgetRef.medium.height
        let controlsTop = 98 + spare * 0.7
        let lit = on && !flat

        return VCanvas(width: size.width, height: size.height) {
            if !flat {
                Rectangle().fill(LinearGradient(colors: [Color(hex: 0x0D0B14), Color(hex: 0x07060B)], startPoint: .top, endPoint: .bottom))
                    .frame(width: size.width, height: size.height).at(x: 0, y: 0)
                if lit {
                    // The screen's light on the glass.
                    Rectangle()
                        .fill(RadialGradient(stops: [.init(color: Color(hex: 0xA259FF, opacity: 0.62), location: 0),
                                                     .init(color: Color(hex: 0x7832E6, opacity: 0.24), location: 0.42),
                                                     .init(color: Color(hex: 0x3C1496, opacity: 0), location: 1)],
                                             center: UnitPoint(x: 70 / sc.w, y: 44 / sc.h), startRadius: 0, endRadius: sc(210)))
                        .frame(width: size.width, height: size.height).at(x: 0, y: 0)
                }
                // A sheen across the glass (the board's 118 degree band).
                Rectangle()
                    .fill(LinearGradient(stops: [.init(color: .white.opacity(0), location: 0.58),
                                                 .init(color: .white.opacity(0.055), location: 0.582),
                                                 .init(color: .white.opacity(0.02), location: 0.8),
                                                 .init(color: .white.opacity(0), location: 0.802)],
                                         startPoint: UnitPoint(x: 0.013, y: -0.053), endPoint: UnitPoint(x: 0.987, y: 1.053)))
                    .frame(width: size.width, height: size.height).at(x: 0, y: 0)
                if lit {
                    UnevenRoundedRectangle(topLeadingRadius: sc(5), topTrailingRadius: sc(5))
                        .fill(LinearGradient(colors: [Color(hex: 0xBE8CFF, opacity: 0.28), Color(hex: 0xA259FF, opacity: 0)],
                                             startPoint: .top, endPoint: .bottom))
                        .frame(width: sc(92), height: sc(13)).at(x: sc(24), y: sc(81))
                }
            }

            TVPicture(lit: lit, flat: flat).frame(width: sc(100), height: sc(64)).at(x: sc(margin), y: sc(16))

            info(sc)
                .frame(width: sc(sc.w - 2 * margin - 114), alignment: .leading)
                .at(x: sc(margin + 114), y: sc(16))

            controls(sc, top: controlsTop)
        }
        .foregroundStyle(.white)
    }

    // MARK: What is on

    private var lines: (label: String, right: String?, title: String, sub: String?) {
        let name = (model.tv?.name ?? "TV")
        var right: String?
        if model.tv?.muted == true { right = "Muted" }
        else if let v = model.tv?.volume, on { right = "Vol \(v)" }
        guard let tv = model.tv else {
            if case .note(let t, let s) = TodayStory.missing(model.status, what: "TV") { return (name, nil, t, s) }
            return (name, nil, "No TV right now", nil)
        }
        let age = model.status.showAge ? model.status.asOf.map { Wording.asOf($0, now: model.now, timeZone: model.timeZone) } : nil
        if let n = model.notice {
            return (name, right, tv.app ?? (model.power == .off ? "Off" : "TV"), Wording.pressFailed(n))
        }
        switch model.power {
        case .off:
            return (name, nil, "Off", age)
        case .unknown:
            return (name, right, tv.app ?? "On or off, not known", age)
        case .on:
            // What is playing is your business: a locked phone says only that the TV is on.
            if locked { return (name, nil, "On", "Unlock to see what is on") }
            var bits: [String] = []
            if let t = tv.title { bits.append(t) }
            if tv.playing == false { bits.append("Paused") } else if tv.playing == true, tv.title == nil { bits.append("Playing") }
            if let age { bits.append(age) }
            return (name, right, tv.app ?? "On", bits.isEmpty ? nil : bits.joined(separator: " · "))
        }
    }

    private func info(_ sc: VScale) -> some View {
        let l = lines
        return VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: sc(6)) {
                Text(l.label.uppercased()).v(sc, 12, .bold, em: 0.06).lineLimit(1)
                Spacer(minLength: 0)
                if let r = l.right { Text(r.uppercased()).v(sc, 12, .bold, em: 0.06).fixedSize().layoutPriority(1) }
            }
            .foregroundStyle(flat ? Color.white : Self.label)
            .frame(height: sc(16))
            Text(l.title).v(sc, 17, .bold).lineLimit(1).frame(height: sc(22))
                .privacySensitive(model.tv != nil && on && !locked)
                .widgetAccentable()
            if let s = l.sub {
                Text(s).v(sc, 12, .medium).lineLimit(2)
                    .fixedSize(horizontal: false, vertical: true)
                    .privacySensitive(model.tv?.title != nil && !locked)
            }
        }
    }

    // MARK: Buttons

    /// Volume down | mute | volume up in one capsule, play or pause, power. With the TV off only power is drawn:
    /// the hub refuses the others then. Touch areas run to the widget's bottom edge.
    @ViewBuilder
    private func controls(_ sc: VScale, top: CGFloat) -> some View {
        let fill = Color.white.opacity(0.13)
        let rowW = sc.w - 2 * margin
        let pad = sc(8)
        if model.tv == nil {
            EmptyView()
        } else if model.power == .off {
            VButton(intent: TVButtonIntent("power_on"), label: "Turn the TV on") {
                HStack(spacing: sc(7)) {
                    VGlyph(kind: .power, size: sc(18), color: flat ? .white : Self.onViolet)
                    Text("Turn on").v(sc, 12, .bold).foregroundStyle(flat ? Color.white : Self.onViolet)
                }
                .frame(width: sc(rowW), height: sc(44))
                .background(Capsule().fill(flat ? Color.white.opacity(0.2) : Self.violetHi))
                .padding(.vertical, pad)
                .contentShape(Rectangle())
            }
            .at(x: sc(margin), y: sc(top) - pad)
        } else {
            // 52 px buttons in the capsule: 44 pt wide on my screen.
            let volW: CGFloat = 52 * 3 + 2
            Capsule().fill(fill).frame(width: sc(volW), height: sc(44)).at(x: sc(margin), y: sc(top))
            HStack(spacing: 0) {
                key("vol_down", "Volume down", .minus, sc, width: 52, pad: pad)
                Rectangle().fill(.white.opacity(0.22)).frame(width: sc(1), height: sc(22))
                key("mute", "Mute", .mute, sc, width: 52, pad: pad, lit: model.tv?.muted == true)
                Rectangle().fill(.white.opacity(0.22)).frame(width: sc(1), height: sc(22))
                key("vol_up", "Volume up", .plus, sc, width: 52, pad: pad)
            }
            .at(x: sc(margin), y: sc(top) - pad)

            let gap = (rowW - volW - 58 - 64) / 2
            VButton(intent: TVButtonIntent("play_pause"), label: "Play or pause") {
                VGlyph(kind: .playPause, size: sc(20), color: flat ? .white : Self.onViolet)
                    .frame(width: sc(58), height: sc(44))
                    .background(Capsule().fill(flat ? Color.white.opacity(0.2) : Self.violetHi))
                    .padding(.vertical, pad)
                    .contentShape(Rectangle())
            }
            .at(x: sc(margin + volW + gap), y: sc(top) - pad)

            let turnOn = model.power == .unknown
            VButton(intent: TVButtonIntent(turnOn ? "power_on" : "power_off"), label: turnOn ? "Turn the TV on" : "Turn the TV off") {
                HStack(spacing: sc(6)) {
                    VGlyph(kind: .power, size: sc(18))
                    Text(turnOn ? "On" : "Off").v(sc, 12, .bold).fixedSize()
                }
                .frame(width: sc(64), height: sc(44))
                .background(Capsule().fill(fill))
                .padding(.vertical, pad)
                .contentShape(Rectangle())
            }
            .at(x: sc(sc.w - margin - 64), y: sc(top) - pad)
        }
    }

    private func key(_ action: String, _ label: String, _ glyph: VGlyph.Kind, _ sc: VScale, width: CGFloat, pad: CGFloat, lit: Bool = false) -> some View {
        VButton(intent: TVButtonIntent(action), label: label) {
            VGlyph(kind: glyph, size: sc(20))
                .frame(width: sc(width), height: sc(44))
                .background(lit ? Capsule().fill(.white.opacity(0.22)).padding(sc(4)) : nil)
                .padding(.vertical, pad)
                .contentShape(Rectangle())
        }
    }
}

/// The TV itself: a bezel, the lit screen (Roku violet) or dark glass, two feet.
struct TVPicture: View {
    let lit: Bool
    let flat: Bool

    var body: some View {
        GeometryReader { g in
            let k = g.size.width / 100
            ZStack(alignment: .topLeading) {
                if flat {
                    RoundedRectangle(cornerRadius: 8 * k).strokeBorder(.white, lineWidth: 2 * k)
                        .frame(width: 98 * k, height: 56 * k).offset(x: 1 * k, y: 1 * k)
                } else {
                    RoundedRectangle(cornerRadius: 8 * k).fill(.black)
                        .frame(width: 98 * k, height: 56 * k).offset(x: 1 * k, y: 1 * k)
                    RoundedRectangle(cornerRadius: 6 * k)
                        .fill(lit
                              ? LinearGradient(stops: [.init(color: VividTVView.violetHi, location: 0),
                                                       .init(color: VividTVView.violet, location: 0.45),
                                                       .init(color: VividTVView.violetDeep, location: 1)],
                                               startPoint: .topLeading, endPoint: .bottomTrailing)
                              : LinearGradient(colors: [Color(hex: 0x231D30), Color(hex: 0x0E0B15)], startPoint: .topLeading, endPoint: .bottomTrailing))
                        .frame(width: 94 * k, height: 52 * k).offset(x: 3 * k, y: 3 * k)
                    // The glass catching light.
                    Path { p in
                        p.move(to: CGPoint(x: -6 * k, y: 56 * k))
                        p.addLine(to: CGPoint(x: 38 * k, y: 2 * k))
                        p.addLine(to: CGPoint(x: 60 * k, y: 2 * k))
                        p.addLine(to: CGPoint(x: 16 * k, y: 56 * k))
                        p.closeSubpath()
                    }
                    .fill(.white.opacity(lit ? 0.14 : 0.05))
                    .frame(width: 100 * k, height: 64 * k, alignment: .topLeading)
                    .mask(alignment: .topLeading) {
                        RoundedRectangle(cornerRadius: 7 * k).frame(width: 96 * k, height: 54 * k).offset(x: 2 * k, y: 2 * k)
                    }
                    if !lit {
                        RoundedRectangle(cornerRadius: 8 * k).strokeBorder(.white.opacity(0.16), lineWidth: 1 * k)
                            .frame(width: 98 * k, height: 56 * k).offset(x: 1 * k, y: 1 * k)
                    }
                }
                Capsule().fill(.white.opacity(0.42)).frame(width: 14 * k, height: 3 * k).offset(x: 14 * k, y: 59.5 * k)
                Capsule().fill(.white.opacity(0.42)).frame(width: 14 * k, height: 3 * k).offset(x: 72 * k, y: 59.5 * k)
            }
        }
        .accessibilityHidden(true)
    }
}
