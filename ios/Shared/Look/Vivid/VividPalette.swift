import Foundation

/// The Vivid colors of the newer widgets as numbers, so the unit tests can check every white-on-color pair against
/// the look's 4.5:1 rule (style.md, "Ink on color"). Foundation only: the views turn these into `Color`.
enum VividPalette {
    /// Out this week: marquee raspberry. The header field, then one band per row, each a step darker.
    enum Out {
        static let field = HexColor(hex: 0xC81E64)
        static let rows = [HexColor(hex: 0xB81A5C), HexColor(hex: 0xA51552), HexColor(hex: 0x8F1047)]
        static let deepest = HexColor(hex: 0x6E0A36)
        /// The accent: now-ness. A pick that is today has its day word in a yellow pill with dark ink.
        static let now = HexColor(hex: 0xFFD60A)
        static let nowInk = HexColor(hex: 0x3A0A20)

        /// Every color white type sits on.
        static var underWhite: [HexColor] { [field, deepest] + rows }
    }

    /// Daisy: the photo is the color. Honey brown for the band and the empty state.
    enum Daisy {
        static let band = HexColor(hex: 0x8A4F08)
        /// The spec's `#B36A00` is 4.2:1 against white: darkened to pass.
        static let emptyTop = HexColor(hex: 0xA05E00)
        static let emptyBottom = HexColor(hex: 0x8A4F08)

        static var underWhite: [HexColor] { [band, emptyTop, emptyBottom] }
    }

    /// Use it or lose it: deep teal when calm, Today's burnt orange family when the item is due.
    enum Expiring {
        static let calmTop = HexColor(hex: 0x0A6C7A)
        static let calmBottom = HexColor(hex: 0x07515C)
        static let dueTop = HexColor(hex: 0xD54200)
        static let dueBottom = HexColor(hex: 0xA83300)
        /// The deadline's tick: the day it ends.
        static let end = HexColor(hex: 0xFFD60A)

        static var underWhite: [HexColor] { [calmTop, calmBottom, dueTop, dueBottom] }
    }
}
