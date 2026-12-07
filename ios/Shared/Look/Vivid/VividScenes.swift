import AppIntents
import SwiftUI
import WidgetKit

private struct VividInteractiveKey: EnvironmentKey { static let defaultValue = true }
extension EnvironmentValues {
    /// False in the gallery: buttons are drawn, not wired, so looking at a state never switches a light.
    var vividInteractive: Bool {
        get { self[VividInteractiveKey.self] }
        set { self[VividInteractiveKey.self] = newValue }
    }
}

/// A widget button: wired to its intent in a widget, a plain picture in the gallery.
struct VButton<I: AppIntent, Label: View>: View {
    let intent: I
    let label: String
    var enabled = true
    @ViewBuilder var content: Label
    @Environment(\.vividInteractive) private var interactive

    var body: some View {
        if interactive && enabled {
            Button(intent: intent) { content }
                .buttonStyle(.plain)
                .accessibilityLabel(label)
        } else {
            content.accessibilityLabel(label)
        }
    }
}

/// The light a Home widget is lit by.
struct VividHomeLight {
    enum Source { case scene(index: Int), allOn, none }
    var source: Source
    /// Stops of the glow, from its center out, and what is under it.
    var glow: [Gradient.Stop]
    var ground: [Color]
    var ink: Color
    var capsule: Color
    /// The half of the capsule that is the light source, when it is.
    var capsuleLit: Color
    var divider: Color
    /// Orbs need an outline on a dark ground.
    var dark: Bool

    static let espresso = HexColor(hex: 0x2A1002)
    static let amber = HexColor(hex: 0xFF8C32)

    init(model: ScenesModel, flat: Bool) {
        let scenes = model.scenes
        let lit = scenes?.lightsOn == true
        capsuleLit = .clear
        if flat {
            source = .none
            glow = []
            ground = [.clear, .clear]
            ink = .white
            capsule = .white.opacity(0.16)
            divider = .white.opacity(0.4)
            dark = true
            return
        }
        let active = scenes?.lightsOn == false ? nil : model.activeScene
        let index = active.flatMap { a in scenes?.items.firstIndex { $0.id == a.id } }.flatMap { $0 < 4 ? $0 : nil }
        if let active, let index, (active.kind ?? "solid") != "dim" {
            // The scene's own light floods the widget, glowing from its swatch.
            let c = active.color ?? Self.amber
            source = .scene(index: index)
            if c == Self.amber {
                // The board, exactly.
                glow = [.init(color: Color(hex: 0xFFC27A), location: 0), .init(color: Color(hex: 0xFFA552), location: 0.24),
                        .init(color: Color(hex: 0xFF8C32), location: 0.52), .init(color: Color(hex: 0xEE7417), location: 1)]
            } else {
                glow = [.init(color: c.mix(.white, 0.45).color, location: 0), .init(color: c.mix(.white, 0.2).color, location: 0.24),
                        .init(color: c.color, location: 0.52), .init(color: c.mix(.black, 0.1).color, location: 1)]
            }
            ground = [c.color, c.color]
            let edge = c.mix(.black, 0.1)
            let darkInk = c == Self.amber ? Self.espresso : c.mix(.black, 0.86)
            let useDark = darkInk.contrast(edge) >= HexColor.white.contrast(c.mix(.white, 0.2))
            ink = useDark ? darkInk.color : .white
            capsule = useDark ? Color(hex: 0xFFF0DC, opacity: 0.36) : .white.opacity(0.16)
            divider = useDark ? darkInk.color.opacity(0.3) : .white.opacity(0.3)
            dark = false
        } else if let active, let index {
            // A dim scene: a dark room with one soft light.
            let c = active.color ?? HexColor(hex: 0xFFF1E0)
            source = .scene(index: index)
            glow = [.init(color: c.color.opacity(0.42), location: 0), .init(color: c.color.opacity(0.14), location: 0.4),
                    .init(color: c.color.opacity(0), location: 1)]
            ground = [Color(hex: 0x241711), Color(hex: 0x120B07)]
            ink = Color(hex: 0xFFF4E8)
            capsule = .white.opacity(0.13)
            divider = .white.opacity(0.22)
            dark = true
        } else if lit {
            // Lights on, no scene: which color is not known, so the room is lit plain lamp gold, from All on.
            // Paler and yellower than any scene's amber, so it is not taken for Evening Relax.
            source = .allOn
            glow = [.init(color: Color(hex: 0xFFF4D6), location: 0), .init(color: Color(hex: 0xFFE3A3), location: 0.26),
                    .init(color: Color(hex: 0xF9CC72), location: 0.6), .init(color: Color(hex: 0xF0B552), location: 1)]
            ground = [Color(hex: 0xF9CC72), Color(hex: 0xF9CC72)]
            ink = Self.espresso.color
            capsule = Color(hex: 0xFFF6E0, opacity: 0.4)
            capsuleLit = .white.opacity(0.75)
            divider = Color(Self.espresso, opacity: 0.25)
            dark = false
        } else {
            // Off, or not known: night.
            source = .none
            glow = []
            ground = [Color(hex: 0x1B1512), Color(hex: 0x0E0A08)]
            ink = Color(hex: 0xFFF4E8)
            capsule = .white.opacity(0.13)
            divider = .white.opacity(0.22)
            dark = true
        }
    }
}

/// Home scenes, medium, in the Vivid look: the light that is on floods the widget.
struct VividScenesView: View {
    let model: ScenesModel
    let size: CGSize

    @Environment(\.widgetRenderingMode) private var renderingMode
    @Environment(\.vividFlat) private var forceFlat

    private var flat: Bool { forceFlat || renderingMode == .accented || renderingMode == .vibrant }
    private let margin: CGFloat = 20

    var body: some View {
        let sc = VScale(size: size, ref: WidgetRef.medium)
        let light = VividHomeLight(model: model, flat: flat)
        let items = Array((model.scenes?.items ?? []).prefix(4))
        // His medium is a little taller than the board's in board px: the spare goes above the swatches.
        let spare = sc.h - WidgetRef.medium.height
        let rowTop = 62 + spare * 0.6
        let centers = Self.centers(count: items.count, width: sc.w)
        let glowCenter: CGPoint? = {
            switch light.source {
            case .scene(let i): return i < centers.count ? CGPoint(x: centers[i], y: rowTop + 26) : nil
            case .allOn: return CGPoint(x: sc.w - margin - 106, y: 34)
            case .none: return nil
            }
        }()

        return VCanvas(width: size.width, height: size.height) {
            Rectangle().fill(LinearGradient(colors: light.ground, startPoint: .top, endPoint: .bottom))
                .frame(width: size.width, height: size.height).at(x: 0, y: 0)
            if let g = glowCenter, !light.glow.isEmpty {
                Rectangle()
                    .fill(RadialGradient(stops: light.glow,
                                         center: UnitPoint(x: g.x / sc.w, y: g.y / sc.h),
                                         startRadius: 0, endRadius: sc(260)))
                    .frame(width: size.width, height: size.height).at(x: 0, y: 0)
            }

            if model.scenes != nil {
                header(sc, light)
                    .frame(width: sc(sc.w - 2 * margin - 152), height: sc(44), alignment: .leading)
                    .at(x: sc(margin), y: sc(12))
                allLights(sc, light)
                    .at(x: sc(sc.w - margin - 141), y: 0)
                ForEach(Array(items.enumerated()), id: \.element.id) { i, scene in
                    let room = 2 * (min(centers[i], sc.w - centers[i]) - 5)
                    sceneButton(scene, selected: scene.id == model.scenes?.active && model.scenes?.lightsOn != false,
                                width: min(86, room), sc, light)
                        .at(x: sc(centers[i] - 43), y: sc(rowTop - 4))
                }
            } else {
                missing(sc, light)
                    .frame(width: sc(sc.w - 2 * margin), height: size.height, alignment: .leading)
                    .at(x: sc(margin), y: 0)
            }
        }
        .foregroundStyle(light.ink)
    }

    /// Swatch centers in board px: the first sits 26 in from the margin, the last 22, as on the board.
    static func centers(count: Int, width: CGFloat) -> [CGFloat] {
        let first: CGFloat = 46, last = width - 42
        guard count > 1 else { return count == 1 ? [first] : [] }
        // Fewer than four keep the board's pitch, so two swatches do not fly apart.
        let pitch = (last - first) / 3
        return (0..<count).map { first + CGFloat($0) * pitch }
    }

    /// A name on two lines when it has two words or more, split where the lines come out most even, as the board
    /// sets "Evening / Relax". A single word is never broken.
    static func lines(_ name: String) -> [String] {
        let words = name.split(separator: " ").map(String.init)
        guard words.count > 1 else { return [name] }
        var best = 1, bestLength = Int.max
        for i in 1..<words.count {
            let longer = max(words[..<i].joined(separator: " ").count, words[i...].joined(separator: " ").count)
            if longer < bestLength { bestLength = longer; best = i }
        }
        return [words[..<best].joined(separator: " "), words[best...].joined(separator: " ")]
    }

    private var titles: (label: String, title: String) {
        guard let s = model.scenes else { return ("Home", "") }
        var label = "Home"
        if let n = model.notice { label = Wording.pressFailed(n) }
        else if model.status.showAge, let a = model.status.asOf { label = Wording.sentence(Wording.asOf(a, now: model.now, timeZone: model.timeZone)) }
        else if model.activeScene != nil, s.lightsOn != false { label = "Home · on now" }
        if s.lightsOn == false { return (label, "Lights off") }
        if let a = model.activeScene { return (label, a.name ?? "Scene") }
        return (label, s.lightsOn == true ? "Lights on" : "Lights")
    }

    private func header(_ sc: VScale, _ light: VividHomeLight) -> some View {
        let t = titles
        return VStack(alignment: .leading, spacing: 0) {
            Text(t.label.uppercased()).v(sc, 12, .bold, em: 0.06).lineLimit(1).frame(height: sc(16))
            Text(t.title).v(sc, 17, .bold).lineLimit(1).frame(height: sc(22)).widgetAccentable()
        }
    }

    /// No lights to show: why, said once, with the switch that is not there drawn faint.
    private func missing(_ sc: VScale, _ light: VividHomeLight) -> some View {
        var title = "No lights right now", sub: String? = nil
        if case .note(let t, let s) = TodayStory.missing(model.status, what: "lights") { title = t; sub = s }
        return HStack(spacing: sc(12)) {
            VStack(alignment: .leading, spacing: 0) {
                Text("HOME").v(sc, 12, .bold, em: 0.06).frame(height: sc(16))
                Text(title).v(sc, 17, .bold).lineLimit(1).minimumScaleFactor(0.85).frame(height: sc(22))
                if let sub { Text(sub).v(sc, 12, .semibold).lineLimit(2).opacity(0.8).padding(.top, sc(2)) }
            }
            Spacer(minLength: 0)
            ZStack {
                Circle().strokeBorder(light.ink.opacity(0.2), lineWidth: sc(2))
                VGlyph(kind: .sun, size: sc(24), color: light.ink.opacity(0.4))
            }
            .frame(width: sc(52), height: sc(52))
            .accessibilityHidden(true)
        }
    }

    /// All on | All off: one capsule, each half its own button. The touch area runs from the widget's top edge to
    /// the swatches, so it is 44 pt tall even where the capsule is drawn 37.
    private func allLights(_ sc: VScale, _ light: VividHomeLight) -> some View {
        let lit: Bool = { if case .allOn = light.source { return true } else { return false } }()
        func half(_ text: String, _ kind: VGlyph.Kind, glyph: CGFloat, on: Bool) -> some View {
            VButton(intent: AllLightsIntent(on: on), label: on ? "All lights on" : "All lights off") {
                HStack(spacing: sc(5)) {
                    VGlyph(kind: kind, size: sc(glyph), color: light.ink)
                    Text(text).v(sc, 12, .bold).fixedSize()
                }
                .frame(width: sc(70), height: sc(44))
                .padding(.top, sc(12))
                .padding(.bottom, sc(6))
                .contentShape(Rectangle())
            }
        }
        return ZStack(alignment: .top) {
            Capsule().fill(light.capsule).frame(width: sc(141), height: sc(44)).padding(.top, sc(12))
            if lit, !flat {
                // The half that is the light source is lit.
                UnevenRoundedRectangle(topLeadingRadius: sc(22), bottomLeadingRadius: sc(22))
                    .fill(light.capsuleLit)
                    .frame(width: sc(70), height: sc(44)).padding(.top, sc(12))
                    .frame(width: sc(141), alignment: .leading)
            }
            HStack(spacing: 0) {
                half("All on", .sun, glyph: 17, on: true)
                Rectangle().fill(light.divider).frame(width: sc(1), height: sc(22)).padding(.top, sc(6))
                half("All off", .moon, glyph: 15, on: false)
            }
        }
        .frame(width: sc(141), alignment: .top)
    }

    private func sceneButton(_ scene: Scenes.Scene, selected: Bool, width: CGFloat, _ sc: VScale, _ light: VividHomeLight) -> some View {
        // The name of the scene that is on is heavy, as on the board, where that fits its place; else bold.
        let name = Self.lines(scene.name ?? "Scene")
        let heavyFits = name.allSatisfy { VMeasure.width($0, pt: sc.type(12), weight: .heavy) <= sc(width) }
        let weight: Font.Weight = selected ? (heavyFits ? .heavy : .bold) : .semibold
        return VButton(intent: RunSceneIntent(scene: scene.id), label: (scene.name ?? "Scene") + (selected ? ", on" : ""),
                       enabled: scene.available) {
            VStack(spacing: sc(2)) {
                SceneOrb(scene: scene, selected: selected, onDark: light.dark, flat: flat, ink: light.ink)
                    .frame(width: sc(52), height: sc(52))
                VStack(spacing: 0) {
                    ForEach(Array(name.enumerated()), id: \.offset) { _, line in
                        Text(line).v(sc, 12, weight)
                            .lineLimit(1)
                            .allowsTightening(true)
                            .minimumScaleFactor(0.9)
                            .frame(width: sc(width), height: sc(14))
                    }
                }
                .opacity(scene.available ? 1 : 0.5)
            }
            .padding(.top, sc(4))
            .frame(width: sc(86), alignment: .top)
            .contentShape(Rectangle())
        }
    }
}

/// A swatch of a scene's real light: one color, a dim room with a single lamp, or an effect with its colors.
struct SceneOrb: View {
    let scene: Scenes.Scene
    let selected: Bool
    let onDark: Bool
    let flat: Bool
    let ink: Color

    var body: some View {
        GeometryReader { g in
            let k = min(g.size.width, g.size.height) / 52
            let r: CGFloat = selected ? 19 : 22
            let c = scene.color ?? HexColor(hex: 0xFFF1E0)
            ZStack {
                if !scene.available {
                    // Home Assistant cannot run it now: an empty ring.
                    Circle().strokeBorder(ink.opacity(0.5), lineWidth: 2 * k).frame(width: 44 * k, height: 44 * k)
                } else if flat {
                    plain(k: k, r: r)
                        .frame(width: 2 * r * k, height: 2 * r * k)
                        .clipShape(Circle())
                } else {
                    swatch(c, k: k, r: r)
                        .frame(width: 2 * r * k, height: 2 * r * k)
                        .clipShape(Circle())
                    if onDark && !selected {
                        Circle().strokeBorder(.white.opacity(0.22), lineWidth: 1 * k).frame(width: 2 * r * k, height: 2 * r * k)
                    }
                }
                if selected {
                    Circle().strokeBorder(.white, lineWidth: 3 * k).frame(width: 52 * k, height: 52 * k)
                }
            }
            .frame(width: g.size.width, height: g.size.height)
        }
        .accessibilityHidden(true)
    }

    /// With no color to use (the system's tinted mode), the kind still shows: a plain disc, a lamp bar, stripes.
    @ViewBuilder
    private func plain(k: CGFloat, r: CGFloat) -> some View {
        let d = 2 * r * k
        let off = (52 * k - d) / 2
        ZStack(alignment: .topLeading) {
            Color.white.opacity(selected ? 0.95 : 0.3)
            if !selected {
                switch scene.kind ?? "solid" {
                case "dim":
                    Capsule().fill(.white).frame(width: 20 * k, height: 3.6 * k).offset(x: 16 * k - off, y: 35 * k - off)
                case "effect":
                    ZStack(alignment: .topLeading) {
                        Color.clear
                        Rectangle().fill(.white).frame(width: 80 * k, height: 5 * k).offset(x: -14 * k, y: 27.5 * k)
                        Rectangle().fill(.white.opacity(0.6)).frame(width: 80 * k, height: 4 * k).offset(x: -14 * k, y: 36 * k)
                    }
                    .frame(width: 52 * k, height: 52 * k)
                    .rotationEffect(.degrees(-32))
                    .offset(x: -off, y: -off)
                default:
                    EmptyView()
                }
            }
        }
    }

    @ViewBuilder
    private func swatch(_ c: HexColor, k: CGFloat, r: CGFloat) -> some View {
        let d = 2 * r * k
        // Positions are the board's, in its 52 px box, moved into this disc.
        let off = (52 * k - d) / 2
        switch scene.kind ?? "solid" {
        case "dim":
            ZStack(alignment: .topLeading) {
                Color(hex: 0x1B120B)
                Rectangle()
                    .fill(RadialGradient(stops: [.init(color: c.color.opacity(0.9), location: 0),
                                                 .init(color: c.color.opacity(0.3), location: 0.45),
                                                 .init(color: c.color.opacity(0), location: 1)],
                                         center: UnitPoint(x: 0.5, y: (38 * k - off) / d), startRadius: 0, endRadius: 22 * k))
                Capsule().fill(c.color).frame(width: 20 * k, height: 3.6 * k).offset(x: 16 * k - off, y: 35 * k - off)
            }
        case "effect":
            let extra = scene.effectColors.filter { $0 != c }.prefix(3)
            ZStack(alignment: .topLeading) {
                LinearGradient(colors: [c.mix(.white, 0.22).color, c.mix(.black, 0.1).color], startPoint: .top, endPoint: .bottom)
                if extra.isEmpty {
                    // Colors not reported: the plain picture of a multicolor effect.
                    Capsule().fill(c.mix(.black, 0.66).color).frame(width: 23 * k, height: 6.6 * k)
                        .offset(x: 14.5 * k - off, y: 33.5 * k - off)
                    Capsule().fill(LinearGradient(stops: [.init(color: Color(hex: 0xFF5DA2), location: 0),
                                                          .init(color: Color(hex: 0xFFD23D), location: 0.28),
                                                          .init(color: Color(hex: 0x6BF08F), location: 0.52),
                                                          .init(color: Color(hex: 0x6BB4FF), location: 0.76),
                                                          .init(color: Color(hex: 0xC58BFF), location: 1)],
                                                  startPoint: .leading, endPoint: .trailing))
                        .frame(width: 20 * k, height: 3.6 * k)
                        .offset(x: 16 * k - off, y: 35 * k - off)
                } else {
                    // The scene's own colors, as stripes across the light.
                    let ys: [CGFloat] = [27.5, 35, 41.5], hs: [CGFloat] = [5, 4, 3]
                    ZStack(alignment: .topLeading) {
                        Color.clear
                        ForEach(Array(extra.enumerated()), id: \.offset) { i, col in
                            Rectangle().fill(col.color).frame(width: 80 * k, height: hs[i] * k)
                                .offset(x: -14 * k, y: ys[i] * k)
                        }
                    }
                    .frame(width: 52 * k, height: 52 * k)
                    .rotationEffect(.degrees(-32))
                    .offset(x: -off, y: -off)
                }
            }
        default:
            LinearGradient(colors: [c.mix(.white, 0.6).color, c.color], startPoint: .top, endPoint: .bottom)
        }
    }
}
