import Foundation

// A tap on the Daisy widget opens Glance at that photo (lefty://daisy/<id>), and Glance shows the original from the
// phone's own Photos library. Apple has no way to open the Photos app at a given photo, so the viewer is ours.
// This file has no PhotoKit in it: the library is behind `PhotoLibraryLookup`, so the tests can fake it.

extension LeftyLinkTarget {
    /// `lefty://daisy/<id>`: the viewer, at that photo.
    static func daisy(_ id: String) -> URL? {
        guard Daisy.validID(id) else { return nil }
        return URL(string: "lefty://daisy/\(id)")
    }

    /// The photo id of a `lefty://daisy/<id>` link, or nil for any other link.
    static func daisyID(of url: URL) -> String? {
        guard url.scheme == "lefty", url.host == "daisy" else { return nil }
        let parts = url.path.split(separator: "/").map(String.init)
        guard parts.count == 1, Daisy.validID(parts[0]) else { return nil }
        return parts[0]
    }
}

extension DaisyModel {
    /// What a tap opens: the viewer at the photo being drawn, else (no photo) the app.
    var tapURL: URL { photo.flatMap { LeftyLinkTarget.daisy($0.id) } ?? LeftyLinkTarget.app }
}

/// One photo in the phone's library, as much of it as the matcher needs.
struct LibraryPhoto: Equatable, Sendable {
    var localID: String
    var created: Date?
    /// The original resource's file name.
    var filename: String?
    var width: Int
    var height: Int
}

/// The phone's Photos library, read only. PhotoKit on the phone; a fake in the tests.
protocol PhotoLibraryLookup {
    /// The local identifier a `PHCloudIdentifier` string stands for on this phone, if the photo is here.
    func localID(forCloudID cloudID: String) -> String?
    /// Still photos created in `from ..< to`.
    func photos(createdFrom from: Date, to: Date) -> [LibraryPhoto]
}

enum OriginalMatch: Equatable, Sendable {
    enum How: String, Sendable { case cloudID, time }
    case found(localID: String, how: How)
    /// Not on this phone, or the hub did not say enough to find it.
    case notFound
}

/// Finds the original of a Daisy photo in the phone's library.
///
/// 1. The cloud id, when the hub has one and it resolves here.
/// 2. Else the time taken: photos created within a second either side (the hub's time is cut to the second). A
///    known file name or pixel size narrows several down; a photo that contradicts both is not her photo. If
///    several are still equal, the one closest in time, then the first by id, so the answer never wobbles.
enum OriginalMatcher {
    static let slack: TimeInterval = 1

    static func match(_ asset: Daisy.Asset?, in library: PhotoLibraryLookup) -> OriginalMatch {
        guard let asset else { return .notFound }
        if let cid = asset.cloudID, let local = library.localID(forCloudID: cid) {
            return .found(localID: local, how: .cloudID)
        }
        guard let t = asset.takenAt else { return .notFound }
        let near = library.photos(createdFrom: t.addingTimeInterval(-slack), to: t.addingTimeInterval(1 + slack))
        let scored: [(photo: LibraryPhoto, score: Int)] = near.compactMap { p in
            let name = nameMatches(asset.filename, p.filename)
            let size = sizeMatches(asset, p)
            if name == false && size == false { return nil }
            return (p, (name == true ? 2 : 0) + (size == true ? 1 : 0))
        }
        guard let best = scored.map(\.score).max() else { return .notFound }
        let pick = scored.filter { $0.score == best }.map(\.photo).min { a, b in
            let da = abs((a.created ?? .distantPast).timeIntervalSince(t))
            let db = abs((b.created ?? .distantPast).timeIntervalSince(t))
            return da != db ? da < db : a.localID < b.localID
        }
        return pick.map { .found(localID: $0.localID, how: .time) } ?? .notFound
    }

    /// nil when either side does not know.
    static func nameMatches(_ want: String?, _ have: String?) -> Bool? {
        guard let want, let have else { return nil }
        return want.caseInsensitiveCompare(have) == .orderedSame
    }

    /// Either way round (a photo turned on its side keeps its pixels). nil when the hub does not know.
    static func sizeMatches(_ asset: Daisy.Asset, _ p: LibraryPhoto) -> Bool? {
        guard let w = asset.width, let h = asset.height, p.width > 0, p.height > 0 else { return nil }
        return (w == p.width && h == p.height) || (w == p.height && h == p.width)
    }
}

/// What the viewer says under the photo when it cannot show the original. One short plain line each.
enum OriginalNote: Equatable, Sendable {
    case noAccess
    case limited
    case notOnPhone
    case loadFailed
    case noCopy

    var text: String {
        switch self {
        case .noAccess: return "Small copy. Glance cannot see your photos."
        case .limited: return "Small copy. Glance can see only some of your photos."
        case .notOnPhone: return "Small copy. The original is not on this phone."
        case .loadFailed: return "Small copy. The original did not load from iCloud."
        case .noCopy: return "This photo is no longer on the hub."
        }
    }
}

enum DaisyViewerLogic {
    /// The photo a link names, from what the hub last said (the widget drew from the same list).
    static func photo(_ id: String, in daisy: Daisy?) -> Daisy.Photo? {
        daisy?.items.first { $0.id == id }
    }

    /// "Taken Oct 22, 2026 at 4:41 PM", or the day alone when only that is known, or nil.
    static func takenLine(exact: Date?, day: String?, timeZone tz: TimeZone) -> String? {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.timeZone = tz
        if let exact {
            f.dateFormat = "MMM d, yyyy 'at' h:mm a"
            return "Taken " + f.string(from: exact)
        }
        guard let d = ExpiringLogic.day(day, timeZone: tz) else { return nil }
        f.dateFormat = "MMM d, yyyy"
        return "Taken " + f.string(from: d)
    }
}
