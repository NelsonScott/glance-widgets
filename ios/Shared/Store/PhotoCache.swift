import Foundation
import ImageIO

/// Where Daisy's photos are read from: the App Group cache on the phone, the bundled fixtures in the gallery.
/// Files are `<id>.jpg`, the id being the JPEG's content hash, so a file never changes under its name.
struct PhotoShelf: Equatable, Sendable {
    var dir: URL
    /// QA only: ids drawn as if their file were not there (the gallery's "photo not fetched yet" case).
    var hidden: Set<String> = []

    /// The cache the widgets draw from, filled by `HubSync`.
    static var appGroup: PhotoShelf { PhotoShelf(dir: AppGroup.container.appendingPathComponent("daisy", isDirectory: true)) }

    /// The repo's placeholder photos, `fixtures/daisy/`, bundled with the app for the gallery and previews.
    static func fixtures(_ bundle: Bundle = .main) -> PhotoShelf {
        PhotoShelf(dir: (bundle.resourceURL ?? bundle.bundleURL).appendingPathComponent("Fixtures/daisy", isDirectory: true))
    }

    func url(_ id: String) -> URL? {
        Daisy.validID(id) ? dir.appendingPathComponent(id + ".jpg") : nil
    }

    func has(_ id: String) -> Bool {
        guard !hidden.contains(id), let u = url(id) else { return false }
        return FileManager.default.fileExists(atPath: u.path)
    }

    /// The photo decoded for drawing, downsampled so its longer side is at most `maxPixel` (a widget has a memory
    /// budget; the hub sends at most 600 x 600 anyway).
    static func image(at url: URL, maxPixel: Int = 600) -> CGImage? {
        guard let src = CGImageSourceCreateWithURL(url as CFURL, [kCGImageSourceShouldCache: false] as CFDictionary) else { return nil }
        let opts: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceShouldCacheImmediately: true,
            kCGImageSourceThumbnailMaxPixelSize: maxPixel,
        ]
        return CGImageSourceCreateThumbnailAtIndex(src, 0, opts as CFDictionary)
    }
}

/// Keeps the App Group's photo folder in step with the hub's list. Run by `HubSync` after a good answer.
enum PhotoCache {
    /// At most this many photos are fetched per refresh (a widget refresh has a few seconds in all).
    static let perRefresh = 8

    /// What to fetch and what to delete. `wanted` is the hub's list in order (repeats allowed); `present` the ids
    /// on disk. Ids that are not valid file names are never fetched.
    static func plan(wanted: [String], present: [String]) -> (fetch: [String], remove: [String]) {
        var seen = Set<String>(), fetch: [String] = []
        let have = Set(present)
        for id in wanted where Daisy.validID(id) && seen.insert(id).inserted && !have.contains(id) {
            fetch.append(id)
        }
        let keep = Set(wanted)
        return (Array(fetch.prefix(perRefresh)), present.filter { !keep.contains($0) }.sorted())
    }

    /// The ids of the photos on disk.
    static func present(in dir: URL) -> [String] {
        let names = (try? FileManager.default.contentsOfDirectory(atPath: dir.path)) ?? []
        return names.filter { $0.hasSuffix(".jpg") }.map { String($0.dropLast(4)) }
    }

    /// Fetch what is missing (in parallel, 5 s each; a failure is quiet and tried again next refresh), write each
    /// file atomically, then delete the files the list no longer names.
    static func sync(ids: [String], dir: URL, client: HubClient) async {
        let fm = FileManager.default
        try? fm.createDirectory(at: dir, withIntermediateDirectories: true)
        let p = plan(wanted: ids, present: present(in: dir))
        await withTaskGroup(of: Void.self) { group in
            for id in p.fetch {
                group.addTask {
                    guard let data = await client.photo(id) else { return }
                    try? data.write(to: dir.appendingPathComponent(id + ".jpg"),
                                    options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
                }
            }
        }
        for id in p.remove { try? fm.removeItem(at: dir.appendingPathComponent(id + ".jpg")) }
    }
}
