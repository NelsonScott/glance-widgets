import SwiftUI
import WidgetKit

/// Daisy, small, in the Vivid look: the photo, full bleed, and a honey band along the foot with her name and the
/// day it was taken. No accent and no glyphs: the photo is the color.
struct VividDaisyView: View {
    let model: DaisyModel
    let size: CGSize

    @Environment(\.widgetRenderingMode) private var renderingMode
    @Environment(\.vividFlat) private var forceFlat
    @Environment(\.displayScale) private var displayScale

    private var flat: Bool { forceFlat || renderingMode == .accented || renderingMode == .vibrant }
    private let margin: CGFloat = 14
    private let bandH: CGFloat = 28

    var body: some View {
        let sc = VScale(size: size, ref: WidgetRef.small)
        let image = model.photoURL.flatMap {
            PhotoShelf.image(at: $0, maxPixel: min(600, Int((max(size.width, size.height) * displayScale).rounded(.up))))
        }
        let band = sc(bandH)

        return VCanvas(width: size.width, height: size.height) {
            if let image {
                // In the tinted and clear modes the band is only a tint: it sits under the photo, on the system's
                // own dark ground, so its white type never lands on a bright photo.
                photo(image)
                    .frame(width: size.width, height: flat ? size.height - band : size.height)
                    .clipped()
                    .at(x: 0, y: 0)
                    .accessibilityLabel("Photo")
            } else {
                if !flat {
                    Rectangle().fill(VividPalette.Daisy.emptyTop.color)
                        .frame(width: size.width, height: size.height).at(x: 0, y: 0)
                }
                let w = model.missing
                VStack(alignment: .leading, spacing: sc(4)) {
                    Text(w.title).v(sc, 17, .bold).lineLimit(2).fixedSize(horizontal: false, vertical: true)
                    if let s = w.sub {
                        Text(s).v(sc, 12, .semibold).lineLimit(3).fixedSize(horizontal: false, vertical: true)
                    }
                    Spacer(minLength: 0)
                }
                .frame(width: sc(sc.w - 2 * margin), height: size.height - band - sc(14 + 8), alignment: .topLeading)
                .at(x: sc(margin), y: sc(14))
            }

            // The band: edge to edge, hard, along the foot.
            Rectangle().fill(flat ? Color.white.opacity(0.12) : VividPalette.Daisy.band.color)
                .frame(width: size.width, height: band)
                .at(x: 0, y: size.height - band)
            HStack(alignment: .firstTextBaseline, spacing: sc(6)) {
                Text("PHOTO").v(sc, 12, .bold, em: 0.06).lineLimit(1).fixedSize()
                Spacer(minLength: 0)
                if image != nil, let taken = model.takenLabel {
                    Text(taken).v(sc, 12, .semibold).lineLimit(1).fixedSize()
                }
            }
            .frame(width: sc(sc.w - 2 * margin), height: band)
            .at(x: sc(margin), y: size.height - band)
        }
        .foregroundStyle(.white)
    }

    /// The photo, scaled to fill. In the tinted and clear modes the system would flatten it to one color: it is
    /// kept, desaturated, instead.
    @ViewBuilder
    private func photo(_ image: CGImage) -> some View {
        let base = Image(decorative: image, scale: 1)
            .resizable()
            .widgetAccentedRenderingMode(.desaturated)
            .scaledToFill()
        if forceFlat {
            // The gallery's stand-in for the system's tinted mode.
            base.saturation(0).opacity(0.85)
        } else {
            base
        }
    }
}
