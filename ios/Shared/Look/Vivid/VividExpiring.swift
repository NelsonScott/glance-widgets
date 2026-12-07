import SwiftUI
import WidgetKit

/// Use it or lose it, small, in the Vivid look: the soonest deadline as a big light number, what it is, and the next
/// 30 days as ticks with a yellow one on the day it ends. Deep teal when calm; Today's burnt orange when it is due.
struct VividExpiringView: View {
    let model: ExpiringModel
    let size: CGSize

    @Environment(\.widgetRenderingMode) private var renderingMode
    @Environment(\.redactionReasons) private var redaction
    @Environment(\.vividFlat) private var forceFlat

    private var flat: Bool { forceFlat || renderingMode == .accented || renderingMode == .vibrant }
    private var locked: Bool { redaction.contains(.privacy) }

    private let margin: CGFloat = 14
    static let title = "USE IT OR LOSE IT"

    var body: some View {
        let sc = VScale(size: size, ref: WidgetRef.small)
        let shown = model.shown
        let due = shown?.due ?? false
        let contentW = sc.w - 2 * margin
        let ticksH: CGFloat = 13, ticksBottom: CGFloat = 11
        let ticksTop = sc.h - ticksBottom - ticksH

        return VCanvas(width: size.width, height: size.height) {
            if !flat {
                Rectangle().fill(LinearGradient(colors: Self.field(due: due).map(\.color),
                                                startPoint: UnitPoint(x: 0.42, y: 0), endPoint: UnitPoint(x: 0.58, y: 1)))
                    .frame(width: size.width, height: size.height).at(x: 0, y: 0)
            }
            label(sc, width: contentW).at(x: sc(margin), y: sc(12))

            if let shown {
                if model.more > 0 {
                    Text("+\(model.more)").v(sc, 12, .bold)
                        .padding(.horizontal, sc(6)).frame(height: sc(18))
                        .background(Capsule().fill(.white.opacity(flat ? 0.2 : 0.18)))
                        .fixedSize()
                        .frame(width: sc(contentW), alignment: .trailing)
                        .at(x: sc(margin), y: sc(36))
                }
                numeral(shown, sc, width: contentW)
                    .frame(width: sc(contentW), alignment: .leading)
                    .at(x: sc(margin), baseline: sc(70))
                words(shown, sc, width: contentW)
                    .frame(width: sc(contentW), height: sc(ticksTop - 4 - 76), alignment: .topLeading)
                    .at(x: sc(margin), y: sc(76))
                TickStrip(days: ExpiringModel.tickDays, deadline: model.deadlineTick, flat: flat)
                    .frame(width: sc(contentW), height: sc(ticksH))
                    .at(x: sc(margin), y: sc(ticksTop))
            } else {
                let w: (title: String, sub: String?) = model.expiring != nil
                    ? ("Nothing to use up", "All credits handled") : model.missing
                VStack(alignment: .leading, spacing: sc(4)) {
                    Text(w.title).v(sc, 17, .bold).lineLimit(2).fixedSize(horizontal: false, vertical: true)
                    if let s = w.sub {
                        Text(s).v(sc, 12, .semibold).lineLimit(3).fixedSize(horizontal: false, vertical: true)
                    }
                    Spacer(minLength: 0)
                }
                .frame(width: sc(contentW), height: sc(sc.h - 40 - 12), alignment: .topLeading)
                .at(x: sc(margin), y: sc(40))
            }
        }
        .foregroundStyle(.white)
    }

    /// The field, top to bottom.
    static func field(due: Bool) -> [HexColor] {
        due ? [VividPalette.Expiring.dueTop, VividPalette.Expiring.dueBottom]
            : [VividPalette.Expiring.calmTop, VividPalette.Expiring.calmBottom]
    }

    /// "USE IT OR LOSE IT", whole: tracked +0.06em where that fits, tighter where it does not. Never cut.
    private func label(_ sc: VScale, width: CGFloat) -> some View {
        let pt = sc.type(12)
        let plain = VMeasure.width(Self.title, pt: pt, weight: .bold)
        let gaps = CGFloat(Self.title.count)
        let room = sc(width) - 1
        let em = [0.06, 0.04, 0.02, 0].first { plain + gaps * $0 * pt <= room } ?? 0
        return Text(Self.title).v(sc, 12, .bold, em: em).lineLimit(1).fixedSize()
            .minimumScaleFactor(0.9)
    }

    /// The days left, big and light, with what they are on its baseline: "7 days left", "Today last day".
    private func numeral(_ s: ExpiringModel.Shown, _ sc: VScale, width: CGFloat) -> some View {
        let big = s.daysLeft == 0 ? "Today" : "\(s.daysLeft)"
        let small = s.daysLeft == 0 ? "last day" : (s.daysLeft == 1 ? "day left" : "days left")
        let smallW = VMeasure.width(small, pt: sc.type(12), weight: .semibold)
        let gap = sc(5)
        // The largest of the sizes at which the number and its words fit the width.
        let sizes: [CGFloat] = s.daysLeft == 0 ? [34, 30] : [48, 40, 34]
        let px = sizes.first { VMeasure.width(big, pt: sc.type($0), weight: .light) + gap + smallW <= sc(width) } ?? sizes.last!
        return HStack(alignment: .firstTextBaseline, spacing: gap) {
            Text(big).v(sc, px, .light, em: -0.02).lineLimit(1).fixedSize()
                .padding(.leading, -sc(px > 40 ? 1.5 : 1))
                .widgetAccentable()
            Text(small).v(sc, 12, .semibold).lineLimit(1).fixedSize()
        }
    }

    /// What it is, then how much (or the age of the list). What there is room for, in this order: the label on up
    /// to two lines with the amount; the label alone; the label on one line with the amount.
    @ViewBuilder
    private func words(_ s: ExpiringModel.Shown, _ sc: VScale, width: CGFloat) -> some View {
        if locked {
            Text("Unlock to see").v(sc, 15, .bold).lineLimit(1)
        } else {
            let name = s.item.label ?? "Untitled"
            let foot = model.ageLine ?? s.item.amount
            ViewThatFits(in: .vertical) {
                column(name, foot, lines: 2, sc)
                if foot != nil { column(name, nil, lines: 2, sc) }
                column(name, foot, lines: 1, sc)
                column(name, nil, lines: 1, sc)
            }
        }
    }

    private func column(_ name: String, _ foot: String?, lines: Int, _ sc: VScale) -> some View {
        VStack(alignment: .leading, spacing: sc(2)) {
            Text(name).v(sc, 15, .bold).lineSpacing(-sc(1)).lineLimit(lines)
                .fixedSize(horizontal: false, vertical: true)
                .privacySensitive()
            if let foot {
                Text(foot).v(sc, 12, .semibold).lineLimit(1).privacySensitive()
            }
        }
    }
}

/// The next 30 days as ticks, today first: solid up to the deadline, the deadline's tick taller in yellow, faint
/// after it. A deadline past the strip: all solid, and no yellow tick.
struct TickStrip: View {
    let days: Int
    let deadline: Int?
    let flat: Bool

    var body: some View {
        GeometryReader { g in
            let pitch = g.size.width / CGFloat(days)
            let w = max(1.5, pitch * 0.5)
            let tall = g.size.height, short = g.size.height * 0.62
            ZStack(alignment: .topLeading) {
                ForEach(0..<days, id: \.self) { i in
                    let end = i == deadline
                    let before = deadline.map { i < $0 } ?? true
                    Capsule()
                        .fill(end ? (flat ? Color.white : VividPalette.Expiring.end.color)
                                  : Color.white.opacity(before ? 1 : 0.3))
                        .frame(width: end ? w * 1.4 : w, height: end ? tall : short)
                        .offset(x: CGFloat(i) * pitch + (pitch - (end ? w * 1.4 : w)) / 2, y: end ? 0 : tall - short)
                }
            }
        }
        .accessibilityHidden(true)
    }
}
