import SwiftUI
import WidgetKit

/// Reading, small, in the Vivid look: the widget is the book. Cloth cover, spine, a gold ribbon.
///
/// Two covers. The usual one (the hub's Kindle source reports no progress): title and author on the cover, the page
/// block along the foot, nothing that claims a place in the book. With a percent (a later source): the board's
/// cover, the big light number over page ticks with a gold one at your place.
struct VividReadingView: View {
    let model: ReadingModel
    let size: CGSize

    @Environment(\.widgetRenderingMode) private var renderingMode
    @Environment(\.redactionReasons) private var redaction
    @Environment(\.vividFlat) private var forceFlat
    @Environment(\.displayScale) private var displayScale

    private var flat: Bool { forceFlat || renderingMode == .accented || renderingMode == .vibrant }
    private var locked: Bool { redaction.contains(.privacy) }

    static let cloth = Color(hex: 0x0D8059)
    static let clothDeep = Color(hex: 0x075440)
    static let spine = Color(hex: 0x064B39)
    static let gold = Color(hex: 0xFFC83D)
    static let paper = Color(hex: 0xF4ECD8)
    static let paperLine = Color(hex: 0xCDBF9E)

    var body: some View {
        let sc = VScale(size: size, ref: WidgetRef.small)
        let book = model.reading
        let left: CGFloat = 26, contentW = sc.w - left - 14
        let pagesH: CGFloat = 9

        return VCanvas(width: size.width, height: size.height) {
            if !flat {
                // Cloth: one hue, lit from the top left (the board's 170 degree fall).
                Rectangle().fill(LinearGradient(colors: [Self.cloth, Self.clothDeep],
                                                startPoint: UnitPoint(x: 0.42, y: 0), endPoint: UnitPoint(x: 0.58, y: 1)))
                    .frame(width: size.width, height: size.height).at(x: 0, y: 0)
                Rectangle().fill(Self.spine).frame(width: sc(12), height: size.height).at(x: 0, y: 0)
                Rectangle().fill(.white.opacity(0.22)).frame(width: max(1 / displayScale, sc(1)), height: size.height).at(x: sc(12), y: 0)
            } else {
                Rectangle().fill(.white.opacity(0.14)).frame(width: sc(12), height: size.height).at(x: 0, y: 0)
            }

            if book != nil {
                // The ribbon: this is the book you are in.
                Ribbon().fill(flat ? Color.white : Self.gold).frame(width: sc(16), height: sc(34))
                    .at(x: sc(sc.w - 42), y: 0)
                    .widgetAccentable()
            }

            Text("READING").v(sc, 12, .bold, em: 0.06).fixedSize().at(x: sc(left), y: sc(12))

            if let book {
                if let pct = book.percent {
                    withPercent(book, pct, sc, width: contentW)
                        .frame(width: sc(contentW), height: sc(sc.h - 36 - 14), alignment: .topLeading)
                        .at(x: sc(left), y: sc(36))
                } else {
                    cover(book, sc, width: contentW)
                        .frame(width: sc(contentW), height: sc(sc.h - 36 - pagesH - 9), alignment: .topLeading)
                        .at(x: sc(left), y: sc(36))
                    pages(sc, height: pagesH)
                }
            } else {
                empty(sc, width: contentW)
                    .frame(width: sc(contentW), height: sc(sc.h - 36 - pagesH - 9), alignment: .topLeading)
                    .at(x: sc(left), y: sc(36))
                pages(sc, height: pagesH)
            }
        }
        .foregroundStyle(.white)
    }

    private var ageLine: String? {
        model.status.showAge ? model.status.asOf.map { Wording.asOf($0, now: model.now, timeZone: model.timeZone) } : nil
    }

    /// A line of bold type at the largest of `sizes` (board px, most lines) that takes it whole.
    private func fitted(_ text: String, _ sc: VScale, width: CGFloat, sizes: [(CGFloat, Int)]) -> some View {
        let pick = VMeasure.fit(text, width: sc(width) - 1, weight: .bold, sizes: sizes.map { (pt: sc.type($0.0), lines: $0.1) })
        return Text(text).font(.system(size: pick.pt, weight: .bold))
            .lineSpacing(sc(1))
            .lineLimit(pick.lines)
            .fixedSize(horizontal: false, vertical: true)
    }

    /// Title and author on the cover; where it is read at the foot.
    private func cover(_ book: Reading, _ sc: VScale, width: CGFloat) -> some View {
        let parts = Wording.bookTitle(book.title)
        return VStack(alignment: .leading, spacing: 0) {
            if locked {
                Text("Unlock to see").v(sc, 17, .bold).lineLimit(2)
            } else {
                // What there is room for, in this order: title, author, subtitle.
                ViewThatFits(in: .vertical) {
                    coverText(parts.title, parts.subtitle, book.author, sc, width: width)
                    coverText(parts.title, nil, book.author, sc, width: width)
                    coverText(parts.title, nil, nil, sc, width: width)
                }
                .layoutPriority(1)
            }
            Spacer(minLength: 0)
            if let foot = ageLine ?? Wording.source(book.source) {
                Text(foot).v(sc, 12, .semibold).lineLimit(1).padding(.top, sc(4))
            }
        }
    }

    private func coverText(_ title: String, _ subtitle: String?, _ author: String?, _ sc: VScale, width: CGFloat) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            fitted(title, sc, width: width, sizes: [(17, 3), (15, 3), (13, 4)])
                .privacySensitive()
                .widgetAccentable()
            if let subtitle {
                Text(subtitle).v(sc, 12, .semibold).lineLimit(2).fixedSize(horizontal: false, vertical: true)
                    .padding(.top, sc(2)).privacySensitive()
            }
            if let author {
                Text(author).v(sc, 12, .medium).lineLimit(1).padding(.top, sc(5)).privacySensitive()
            }
        }
    }

    /// The board's cover: title, source, the percent large and light, page ticks with the gold one at your place.
    private func withPercent(_ book: Reading, _ pct: Int, _ sc: VScale, width: CGFloat) -> some View {
        let name = locked ? "Unlock to see" : Wording.bookTitle(book.title).title
        // What there is room for, in this order. An old value keeps its age: the number gives up size for it before
        // the title gives up its second line. Where it is read ("on Kindle") is the first thing to go.
        return ViewThatFits(in: .vertical) {
            percentColumn(name, pct, sc, width: width, lines: 2, foot: ageLine ?? Wording.source(book.source), big: true)
            if let age = ageLine {
                percentColumn(name, pct, sc, width: width, lines: 2, foot: age, big: false)
                percentColumn(name, pct, sc, width: width, lines: 1, foot: age, big: true)
            } else {
                percentColumn(name, pct, sc, width: width, lines: 2, foot: nil, big: true)
            }
            percentColumn(name, pct, sc, width: width, lines: 1, foot: nil, big: true)
        }
    }

    private func percentColumn(_ name: String, _ pct: Int, _ sc: VScale, width: CGFloat, lines: Int, foot: String?,
                               big: Bool) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            titled(name, sc, width: width, lines: lines, foot: foot)
            Spacer(minLength: 0)
            Text("\(pct)%").v(sc, big ? 44 : 32, .light, em: -0.02)
                .lineLimit(1)
                .frame(height: sc(big ? 36 : 26))
                .padding(.leading, -sc(big ? 2 : 1))
                .widgetAccentable()
            PageTicks(percent: pct, flat: flat)
                .frame(width: sc(118), height: sc(16))
                .padding(.top, sc(6))
        }
    }

    private func titled(_ name: String, _ sc: VScale, width: CGFloat, lines: Int, foot: String?) -> some View {
        VStack(alignment: .leading, spacing: sc(2)) {
            fitted(name, sc, width: width, sizes: [(17, lines), (15, lines)]).privacySensitive(!locked)
            if let foot { Text(foot).v(sc, 12, .semibold).lineLimit(1) }
        }
    }

    /// No book to show: said plainly on a blank cover.
    private func empty(_ sc: VScale, width: CGFloat) -> some View {
        let words: (String, String?) = {
            let st = model.status
            if st.notSetUp { return ("Not connected yet", "Open Glance to add the hub") }
            switch st.downReason {
            case "not_configured"?: return ("No book yet", "Reading is not set up on the hub")
            case "logged_out"?: return ("Signed out", "The hub needs to sign in to Kindle again")
            case "starting"?: return ("The hub is starting", "Back in a moment")
            case .some: return ("No book right now", "The hub could not read it")
            case nil: return st.neverReached ? ("Hub out of reach", "Is Tailscale on?") : ("Waiting for the hub", nil)
            }
        }()
        return VStack(alignment: .leading, spacing: sc(4)) {
            fitted(words.0, sc, width: width, sizes: [(17, 2), (15, 2), (15, 3)])
            if let s = words.1 {
                Text(s).v(sc, 12, .semibold).lineLimit(3).fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 0)
        }
    }

    /// The page block under the cover's foot: the book as an object, not a progress bar.
    @ViewBuilder
    private func pages(_ sc: VScale, height: CGFloat) -> some View {
        let x = sc(13), w = size.width - x, h = sc(height)
        if flat {
            Rectangle().fill(.white.opacity(0.3)).frame(width: w, height: h).at(x: x, y: size.height - h)
        } else {
            Rectangle().fill(Self.paper).frame(width: w, height: h).at(x: x, y: size.height - h)
            ForEach(1..<3, id: \.self) { i in
                Rectangle().fill(Self.paperLine).frame(width: w, height: max(1 / displayScale, sc(0.75)))
                    .at(x: x, y: size.height - h + h * CGFloat(i) / 3)
            }
            Rectangle().fill(Color.black.opacity(0.18)).frame(width: w, height: sc(1.5)).at(x: x, y: size.height - h - sc(1.5))
        }
    }
}

/// The ribbon's swallowtail (the board's path, 16 x 34).
struct Ribbon: Shape {
    func path(in rect: CGRect) -> Path {
        var p = Path()
        let w = rect.width, h = rect.height
        p.move(to: CGPoint(x: 0, y: 0))
        p.addLine(to: CGPoint(x: w, y: 0))
        p.addLine(to: CGPoint(x: w, y: h))
        p.addLine(to: CGPoint(x: w / 2, y: h * 27 / 34))
        p.addLine(to: CGPoint(x: 0, y: h))
        p.closeSubpath()
        return p
    }
}

/// 24 page ticks: read ones white, the next one gold and taller, the rest faint.
struct PageTicks: View {
    let percent: Int
    let flat: Bool

    var body: some View {
        GeometryReader { g in
            let k = g.size.width / 118
            let count = 24
            let read = min(count - 1, max(0, Int((Double(percent) / 100 * Double(count)).rounded())))
            ZStack(alignment: .topLeading) {
                ForEach(0..<count, id: \.self) { i in
                    let here = i == read
                    Capsule()
                        .fill(here ? (flat ? Color.white : VividReadingView.gold) : Color.white.opacity(i < read ? 1 : 0.3))
                        .frame(width: 3 * k, height: (here ? 16 : 12) * k)
                        .offset(x: CGFloat(i) * 5 * k, y: (here ? 0 : 4) * k)
                }
            }
        }
        .accessibilityHidden(true)
    }
}
