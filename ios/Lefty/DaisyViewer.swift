import Photos
import SwiftUI
import UIKit
import UniformTypeIdentifiers

/// The phone's Photos library through PhotoKit, read only. The matching itself is `OriginalMatcher` (Shared/Logic).
struct PhotoKitLibrary: PhotoLibraryLookup {
    func localID(forCloudID cloudID: String) -> String? {
        let cid = PHCloudIdentifier(stringValue: cloudID)
        guard case .success(let local)? = PHPhotoLibrary.shared().localIdentifierMappings(for: [cid])[cid],
              PHAsset.fetchAssets(withLocalIdentifiers: [local], options: nil).count > 0
        else { return nil }
        return local
    }

    func photos(createdFrom from: Date, to: Date) -> [LibraryPhoto] {
        let opts = PHFetchOptions()
        opts.predicate = NSPredicate(format: "creationDate >= %@ AND creationDate < %@", from as NSDate, to as NSDate)
        var out: [LibraryPhoto] = []
        PHAsset.fetchAssets(with: .image, options: opts).enumerateObjects { a, _, _ in
            let res = PHAssetResource.assetResources(for: a)
            let name = (res.first { $0.type == .photo } ?? res.first)?.originalFilename
            out.append(LibraryPhoto(localID: a.localIdentifier, created: a.creationDate, filename: name,
                                    width: a.pixelWidth, height: a.pixelHeight))
        }
        return out
    }
}

/// The photo as it is shared: a JPEG, as Photos sends it. A bare `Image` goes out as a PNG, tens of MB for an
/// original, which Messages fails to send.
struct DaisyShare: Transferable {
    let image: UIImage
    static var transferRepresentation: some TransferRepresentation {
        DataRepresentation(exportedContentType: .jpeg) { item in
            guard let d = item.image.jpegData(compressionQuality: 0.9) else { throw CocoaError(.fileWriteUnknown) }
            return d
        }
        .suggestedFileName("Photo.jpg")
    }
}

/// What a `lefty://daisy/<id>` link asks for.
struct DaisyViewerRequest: Identifiable, Hashable {
    let id: String
}

@MainActor
final class DaisyViewerModel: ObservableObject {
    @Published var small: UIImage?
    @Published var original: UIImage?
    @Published var loading = false
    @Published var note: OriginalNote?
    let takenLine: String?

    private let photo: Daisy.Photo?
    private let id: String
    private var started = false

    init(id: String, snapshot: Snapshot, shelf: PhotoShelf = .appGroup) {
        self.id = id
        photo = DaisyViewerLogic.photo(id, in: snapshot.state.daisy)
        let a = photo?.asset
        takenLine = DaisyViewerLogic.takenLine(exact: a?.takenAt, day: photo?.taken,
                                               timeZone: a?.takenAtZone ?? snapshot.timeZone)
        // The cached copy the widget drew, at once (read now: a refresh may tidy the cache away later).
        small = shelf.url(id).flatMap { UIImage(contentsOfFile: $0.path) }
    }

    var shown: UIImage? { original ?? small }

    func start() async {
        guard !started else { return }
        started = true
        var status = PHPhotoLibrary.authorizationStatus(for: .readWrite)
        if status == .notDetermined {
            status = await PHPhotoLibrary.requestAuthorization(for: .readWrite)   // asked the first time only
        }
        guard status == .authorized || status == .limited else {
            note = small == nil ? .noCopy : .noAccess
            return
        }
        loading = true
        let asset = photo?.asset
        let match = await Task.detached { OriginalMatcher.match(asset, in: PhotoKitLibrary()) }.value
        guard case .found(let local, _) = match,
              let ph = PHAsset.fetchAssets(withLocalIdentifiers: [local], options: nil).firstObject else {
            loading = false
            note = small == nil ? .noCopy : (status == .limited ? .limited : .notOnPhone)
            return
        }
        let image = await Self.load(ph)
        loading = false
        if let image { original = image } else { note = small == nil ? .noCopy : .loadFailed }
    }

    /// The full-size image, from iCloud if it is not on the phone.
    private static func load(_ asset: PHAsset) async -> UIImage? {
        let o = PHImageRequestOptions()
        o.isNetworkAccessAllowed = true
        o.deliveryMode = .highQualityFormat
        o.version = .current
        return await withCheckedContinuation { cont in
            var done = false
            PHImageManager.default().requestImage(for: asset, targetSize: PHImageManagerMaximumSize,
                                                  contentMode: .default, options: o) { img, info in
                if (info?[PHImageResultIsDegradedKey] as? Bool) == true || done { return }
                done = true
                cont.resume(returning: img)
            }
        }
    }
}

/// The viewer: the cached copy at once, then the original from the library. Pinch or double tap to zoom.
struct DaisyViewer: View {
    @StateObject private var model: DaisyViewerModel
    @Environment(\.dismiss) private var dismiss

    init(request: DaisyViewerRequest, snapshot: Snapshot) {
        _model = StateObject(wrappedValue: DaisyViewerModel(id: request.id, snapshot: snapshot))
    }

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()
            if let img = model.shown {
                ZoomableImage(image: img)
                    .ignoresSafeArea()
            }
        }
        .safeAreaInset(edge: .top) {
            HStack {
                Button("Done") { dismiss() }
                    .font(.body.weight(.semibold))
                    .accessibilityIdentifier("viewer.done")
                Spacer()
                if let img = model.shown {
                    ShareLink(item: DaisyShare(image: img), preview: SharePreview("Photo", image: Image(uiImage: img))) {
                        Image(systemName: "square.and.arrow.up")
                            .font(.body.weight(.semibold))
                    }
                    .accessibilityLabel("Share")
                    .accessibilityIdentifier("viewer.share")
                }
            }
            .padding(.horizontal, 18)
            .padding(.vertical, 10)
            .background(.black.opacity(0.35))
        }
        .safeAreaInset(edge: .bottom) {
            VStack(alignment: .leading, spacing: 4) {
                if let t = model.takenLine {
                    Text(t).font(.subheadline.weight(.semibold))
                }
                if model.loading {
                    HStack(spacing: 6) {
                        ProgressView().controlSize(.mini).tint(.white)
                        Text("Loading the original").font(.footnote)
                    }
                    .foregroundStyle(.white.opacity(0.75))
                    .accessibilityIdentifier("viewer.loading")
                } else if let n = model.note {
                    Text(n.text).font(.footnote)
                        .foregroundStyle(.white.opacity(0.75))
                        .accessibilityIdentifier("viewer.note")
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 18)
            .padding(.vertical, 12)
            .background(.black.opacity(0.35))
        }
        .foregroundStyle(.white)
        .tint(.white)
        .preferredColorScheme(.dark)
        .statusBarHidden(false)
        .task { await model.start() }
    }
}

/// A photo that fits the screen, with pinch and double tap to zoom and drag to pan (UIScrollView does it best).
struct ZoomableImage: UIViewRepresentable {
    let image: UIImage

    func makeUIView(context: Context) -> ZoomView { ZoomView() }

    func updateUIView(_ view: ZoomView, context: Context) { view.show(image) }

    final class ZoomView: UIScrollView, UIScrollViewDelegate {
        private let imageView = UIImageView()

        override init(frame: CGRect) {
            super.init(frame: frame)
            delegate = self
            showsVerticalScrollIndicator = false
            showsHorizontalScrollIndicator = false
            contentInsetAdjustmentBehavior = .never
            decelerationRate = .fast
            imageView.contentMode = .scaleAspectFit
            addSubview(imageView)
            let tap = UITapGestureRecognizer(target: self, action: #selector(doubleTap(_:)))
            tap.numberOfTapsRequired = 2
            addGestureRecognizer(tap)
            isAccessibilityElement = true
            accessibilityIdentifier = "viewer.photo"
            accessibilityLabel = "Photo"
            accessibilityTraits = .image
            noteZoom()
        }

        /// The zoom as a percent, for VoiceOver and the UI test.
        private func noteZoom() { accessibilityValue = "\(Int((zoomScale * 100).rounded())) percent" }

        required init?(coder: NSCoder) { fatalError("not used") }

        func show(_ image: UIImage) {
            guard imageView.image !== image else { return }
            imageView.image = image
            zoomScale = 1
            noteZoom()
            setNeedsLayout()
        }

        override func layoutSubviews() {
            super.layoutSubviews()
            guard let img = imageView.image, bounds.width > 0, img.size.width > 0, img.size.height > 0 else { return }
            if zoomScale == 1 {
                // Fit at 1x; zoom up to the photo's own pixels, and at least 4x.
                let fit = min(bounds.width / img.size.width, bounds.height / img.size.height)
                let size = CGSize(width: img.size.width * fit, height: img.size.height * fit)
                imageView.frame = CGRect(origin: .zero, size: size)
                contentSize = size
                maximumZoomScale = max(4, 1 / fit / max(window?.screen.scale ?? 3, 1) * img.scale)
            }
            centre()
        }

        private func centre() {
            let dx = max(0, (bounds.width - contentSize.width) / 2)
            let dy = max(0, (bounds.height - contentSize.height) / 2)
            contentInset = UIEdgeInsets(top: dy, left: dx, bottom: dy, right: dx)
        }

        func viewForZooming(in scrollView: UIScrollView) -> UIView? { imageView }

        func scrollViewDidZoom(_ scrollView: UIScrollView) { centre(); noteZoom() }

        @objc private func doubleTap(_ g: UITapGestureRecognizer) {
            if zoomScale > 1 {
                setZoomScale(1, animated: true)
            } else {
                let p = g.location(in: imageView)
                let s = min(maximumZoomScale, 3)
                let w = bounds.width / s, h = bounds.height / s
                zoom(to: CGRect(x: p.x - w / 2, y: p.y - h / 2, width: w, height: h), animated: true)
            }
        }
    }
}
