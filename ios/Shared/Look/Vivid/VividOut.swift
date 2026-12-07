import SwiftUI
import WidgetKit

/// Out this week, medium, in the Vivid look: marquee raspberry, a header with the week as seven day letters, and the
/// next three picks as hard bands, each a step darker. Yellow marks a pick that is today. Each row opens its page.
struct VividOutView: View {
    let model: OutModel
    let size: CGSize

    @Environment(\.widgetRenderingMode) private var renderingMode
    @Environment(\.vividFlat) private var forceFlat

    private var flat: Bool { forceFlat || renderingMode == .accented || renderingMode == .vibrant }
    private let margin: CGFloat = 20
    private let rowH: CGFloat = 42

    /// The bands under the header, top to bottom (the last one is the plain field under fewer than three rows).
    private func band(_ i: Int) -> Color {
        if flat { return .white.opacity([0.06, 0.12, 0.18, 0.24][min(i, 3)]) }
        let steps = VividPalette.Out.rows + [VividPalette.Out.deepest]
        return steps[min(i, steps.count - 1)].color
    }

    var body: some View {
        let sc = VScale(size: size, ref: WidgetRef.medium)
        // His medium is a little taller than the board's in board px: the spare goes to the header.
        let headH = sc.h - CGFloat(OutModel.maxRows) * rowH
        let rows = model.rows
        let hasList = model.out != nil

        return VCanvas(width: size.width, height: size.height) {
            if !flat {
                Rectangle().fill(VividPalette.Out.field.color)
                    .frame(width: size.width, height: size.height).at(x: 0, y: 0)
            }
            header(sc, headH: headH, strip: hasList)
                .at(x: 0, y: 0)

            if hasList, !rows.isEmpty {
                let leftW = leftColumn(rows, sc)
                ForEach(Array(rows.enumerated()), id: \.offset) { i, row in
                    let top = headH + CGFloat(i) * rowH
                    Rectangle().fill(band(i)).frame(width: size.width, height: sc(rowH)).at(x: 0, y: sc(top))
                    rowView(row, sc, leftW: leftW)
                        .at(x: 0, y: sc(top))
                }
                if rows.count < OutModel.maxRows {
                    let top = headH + CGFloat(rows.count) * rowH
                    Rectangle().fill(band(rows.count)).frame(width: size.width, height: size.height - sc(top))
                        .at(x: 0, y: sc(top))
                    Text("That is all for now").v(sc, 12, .semibold).lineLimit(1)
                        .at(x: sc(margin), baseline: size.height - sc(13))
                }
            } else {
                let w: (title: String, sub: String?) = hasList
                    ? ("Nothing picked yet", "New picks Monday and Thursday") : model.missing
                VStack(alignment: .leading, spacing: sc(3)) {
                    Text(w.title).v(sc, 17, .bold).lineLimit(1)
                    if let s = w.sub { Text(s).v(sc, 12, .semibold).lineLimit(2) }
                }
                .frame(width: sc(sc.w - 2 * margin), alignment: .leading)
                .at(x: sc(margin), y: sc(headH + 14))
            }
        }
        .foregroundStyle(.white)
    }

    /// "OUT THIS WEEK" (or "AS OF 2:10 PM") at the left, the week's seven days at the right.
    private func header(_ sc: VScale, headH: CGFloat, strip: Bool) -> some View {
        let mid = headH / 2
        let pitch: CGFloat = 15
        return ZStack(alignment: .topLeading) {
            Color.clear.frame(width: sc(sc.w), height: sc(headH))
            Text(model.ageLabel ?? "OUT THIS WEEK").v(sc, 12, .bold, em: 0.06).lineLimit(1).fixedSize()
                .at(x: sc(margin), baseline: sc(mid + 4.5))
            if strip {
                let days = model.week
                ForEach(Array(days.enumerated()), id: \.offset) { i, d in
                    let cx = sc.w - margin - pitch * CGFloat(days.count - 1 - i) - pitch / 2
                    Text(d.letter).v(sc, 12, .semibold).fixedSize()
                        .frame(width: sc(pitch))
                        .at(x: sc(cx - pitch / 2), baseline: sc(mid + 1.5))
                    Circle().fill(Color.white.opacity(d.hasPick ? 1 : 0.32))
                        .frame(width: sc(4.5), height: sc(4.5))
                        .widgetAccentable(d.hasPick)
                        .at(x: sc(cx - 2.25), y: sc(mid + 5))
                }
                .accessibilityHidden(true)
            }
        }
    }

    /// The left column's width: the widest day word (with its pill) or time among the rows drawn, so the titles
    /// line up and get every px there is.
    private func leftColumn(_ rows: [OutModel.Row], _ sc: VScale) -> CGFloat {
        let pt = sc.type(12)
        var widest: CGFloat = 0
        for r in rows {
            let day = VMeasure.width(r.day, pt: pt, weight: .bold) + CGFloat(r.day.count) * 0.06 * pt + (r.isToday ? sc(10) : 0)
            widest = max(widest, day, VMeasure.width(r.time, pt: pt, weight: .semibold))
        }
        return max(50, widest / sc.s)
    }

    private func rowView(_ row: OutModel.Row, _ sc: VScale, leftW: CGFloat) -> some View {
        let x2 = margin + leftW + 10
        let rightW = sc.w - x2 - margin
        let venue: String? = {
            guard let v = row.venue else { return row.price.map { "From " + $0.dropFirst(5) } }
            guard let p = row.price else { return v }
            let whole = v + " · " + p
            return VMeasure.width(whole, pt: sc.type(12), weight: .semibold) <= sc(rightW) ? whole : v
        }()
        return ZStack(alignment: .topLeading) {
            Color.clear.frame(width: sc(sc.w), height: sc(rowH))
            dayWord(row, sc)
                .at(x: sc(margin), baseline: sc(17))
            Text(row.time).v(sc, 12, .semibold).lineLimit(1).fixedSize()
                .at(x: sc(margin), baseline: sc(33))
            Text(row.title).v(sc, 15, .bold).lineLimit(1).truncationMode(.tail)
                .frame(width: sc(rightW), alignment: .leading)
                .at(x: sc(x2), baseline: sc(18))
            if let venue {
                Text(venue).v(sc, 12, .semibold).lineLimit(1).truncationMode(.tail)
                    .frame(width: sc(rightW), alignment: .leading)
                    .at(x: sc(x2), baseline: sc(33))
            }
            if let url = row.url {
                Link(destination: url) { Color.clear.contentShape(Rectangle()) }
                    .frame(width: sc(sc.w), height: sc(rowH))
                    .at(x: 0, y: 0)
                    .accessibilityLabel(row.title)
            }
        }
        .frame(width: sc(sc.w), height: sc(rowH), alignment: .topLeading)
        .accessibilityElement(children: .combine)
    }

    /// The day in caps; a pick that is today has it in the yellow pill (the one accent: now).
    @ViewBuilder
    private func dayWord(_ row: OutModel.Row, _ sc: VScale) -> some View {
        let text = Text(row.day).v(sc, 12, .bold, em: 0.06).lineLimit(1).fixedSize()
        if row.isToday {
            text
                .foregroundStyle(flat ? Color.white : VividPalette.Out.nowInk.color)
                .padding(.horizontal, sc(5))
                .padding(.vertical, sc(1.5))
                .background(
                    Capsule().fill(flat ? Color.white.opacity(0.3) : VividPalette.Out.now.color).widgetAccentable()
                )
        } else {
            text
        }
    }
}
