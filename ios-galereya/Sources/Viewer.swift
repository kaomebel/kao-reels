import AVKit
import Photos
import SwiftUI

struct ShareItem: Identifiable { let id = UUID(); let url: URL }

struct ViewerScreen: View {
    @EnvironmentObject var library: Library
    @Environment(\.dismiss) private var dismiss
    @State var assets: [PHAsset]
    @State var currentID: String
    let album: Node?

    @State private var favorites: [String: Bool] = [:]
    @State private var picking = false
    @State private var preparing = false
    @State private var share: ShareItem?

    private var current: PHAsset? { assets.first { $0.localIdentifier == currentID } }

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Button { dismiss() } label: { Image(systemName: "chevron.left").font(.title3.bold()).padding(8) }
                    .accessibilityLabel("Orqaga")
                Spacer()
                if let d = current?.creationDate {
                    Text(Format.day(d) + ", " + d.formatted(.dateTime.hour(.twoDigits(amPM: .omitted)).minute()))
                        .font(.subheadline)
                }
                Spacer()
                Color.clear.frame(width: 36, height: 1)
            }.padding(.horizontal, 8)
            Pager(assets: assets, currentID: $currentID)
            if let asset = current { bar(asset) }
        }
        .background(Color.black.ignoresSafeArea())
        .sheet(isPresented: $picking) {
            MovePicker(count: 1, current: album) { target in
                guard let asset = current else { return }
                Task { if await library.move([asset], to: target) { drop(asset) } }
            }
        }
        .sheet(item: $share, onDismiss: Exporter.clean) { ShareSheet(url: $0.url) }
    }

    private func bar(_ asset: PHAsset) -> some View {
        let fav = favorites[asset.localIdentifier] ?? asset.isFavorite
        return HStack {
            button("Ulashish", "square.and.arrow.up") {
                preparing = true
                Task {
                    do { share = ShareItem(url: try await Exporter.export(asset)) }
                    catch { library.error = error.localizedDescription }
                    preparing = false
                }
            }.disabled(preparing)
            button("Sevimli", fav ? "heart.fill" : "heart") {
                favorites[asset.localIdentifier] = !fav
                Task { await library.setFavorite(asset, !fav) }
            }
            button("Ko'chirish", "folder") { picking = true }
            button("O'chirish", "trash") { Task { if await library.delete([asset]) { drop(asset) } } }
        }.padding(.vertical, 8)
    }

    private func button(_ title: String, _ icon: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            VStack(spacing: 3) { Image(systemName: icon).font(.title3).frame(height: 26); Text(title).font(.caption2) }
                .frame(maxWidth: .infinity)
        }
    }

    /// The asset left this list: show its neighbour, or close if it was the last one.
    private func drop(_ asset: PHAsset) {
        guard let i = assets.firstIndex(where: { $0.localIdentifier == asset.localIdentifier }) else { return }
        assets.remove(at: i)
        if assets.isEmpty { dismiss() } else { currentID = assets[min(i, assets.count - 1)].localIdentifier }
    }
}

enum Exporter {
    static let dir = FileManager.default.temporaryDirectory.appendingPathComponent("share", isDirectory: true)

    static func export(_ asset: PHAsset) async throws -> URL {
        let resources = PHAssetResource.assetResources(for: asset)
        let wanted: [PHAssetResourceType] = asset.mediaType == .video ? [.fullSizeVideo, .video] : [.fullSizePhoto, .photo]
        guard let r = wanted.lazy.compactMap({ t in resources.first { $0.type == t } }).first ?? resources.first else {
            throw CocoaError(.fileNoSuchFile)
        }
        clean()
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let url = dir.appendingPathComponent((r.originalFilename as NSString).lastPathComponent)
        let o = PHAssetResourceRequestOptions()
        o.isNetworkAccessAllowed = true
        try await PHAssetResourceManager.default().writeData(for: r, toFile: url, options: o)
        return url
    }

    static func clean() { try? FileManager.default.removeItem(at: dir) }
}

struct ShareSheet: UIViewControllerRepresentable {
    let url: URL
    func makeUIViewController(context: Context) -> UIActivityViewController {
        UIActivityViewController(activityItems: [url], applicationActivities: nil)
    }
    func updateUIViewController(_ vc: UIActivityViewController, context: Context) {}
}

/// Creates only the visible page and its neighbours, so huge libraries stay fast.
struct Pager: UIViewControllerRepresentable {
    let assets: [PHAsset]
    @Binding var currentID: String

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    func makeUIViewController(context: Context) -> UIPageViewController {
        let vc = UIPageViewController(transitionStyle: .scroll, navigationOrientation: .horizontal,
                                      options: [.interPageSpacing: 16])
        vc.dataSource = context.coordinator
        vc.delegate = context.coordinator
        return vc
    }

    func updateUIViewController(_ vc: UIPageViewController, context: Context) {
        let changed = context.coordinator.parent.assets.count != assets.count
        context.coordinator.parent = self
        let shown = (vc.viewControllers?.first as? PageController)?.asset.localIdentifier
        guard shown != currentID || changed,
              let a = assets.first(where: { $0.localIdentifier == currentID }) else { return }
        vc.setViewControllers([PageController(asset: a)], direction: .forward, animated: false)
    }

    final class Coordinator: NSObject, UIPageViewControllerDataSource, UIPageViewControllerDelegate {
        var parent: Pager
        init(_ p: Pager) { parent = p }

        private func page(from vc: UIViewController, offset: Int) -> UIViewController? {
            guard let id = (vc as? PageController)?.asset.localIdentifier,
                  let i = parent.assets.firstIndex(where: { $0.localIdentifier == id }),
                  parent.assets.indices.contains(i + offset) else { return nil }
            return PageController(asset: parent.assets[i + offset])
        }
        func pageViewController(_ p: UIPageViewController, viewControllerBefore vc: UIViewController) -> UIViewController? { page(from: vc, offset: -1) }
        func pageViewController(_ p: UIPageViewController, viewControllerAfter vc: UIViewController) -> UIViewController? { page(from: vc, offset: 1) }
        func pageViewController(_ p: UIPageViewController, didFinishAnimating finished: Bool,
                                previousViewControllers: [UIViewController], transitionCompleted: Bool) {
            if transitionCompleted, let page = p.viewControllers?.first as? PageController {
                parent.currentID = page.asset.localIdentifier
            }
        }
    }
}

final class PageController: UIViewController, UIScrollViewDelegate {
    let asset: PHAsset
    private let scroll = UIScrollView()
    private let imageView = UIImageView()
    private var request: PHImageRequestID?

    init(asset: PHAsset) { self.asset = asset; super.init(nibName: nil, bundle: nil) }
    required init?(coder: NSCoder) { fatalError() }
    deinit { if let request { PHImageManager.default().cancelImageRequest(request) } }

    override func viewDidLoad() {
        super.viewDidLoad()
        scroll.delegate = self
        scroll.maximumZoomScale = asset.mediaType == .video ? 1 : 6
        scroll.showsVerticalScrollIndicator = false
        scroll.showsHorizontalScrollIndicator = false
        scroll.contentInsetAdjustmentBehavior = .never
        imageView.contentMode = .scaleAspectFit
        view.addSubview(scroll)
        scroll.addSubview(imageView)

        if asset.mediaType == .video {
            var config = UIButton.Configuration.plain()
            config.image = UIImage(systemName: "play.circle.fill",
                                   withConfiguration: UIImage.SymbolConfiguration(pointSize: 64))
            config.baseForegroundColor = .white
            let play = UIButton(configuration: config, primaryAction: UIAction { [weak self] _ in self?.play() })
            play.accessibilityLabel = "Videoni ijro etish"
            play.translatesAutoresizingMaskIntoConstraints = false
            view.addSubview(play)
            NSLayoutConstraint.activate([play.centerXAnchor.constraint(equalTo: view.centerXAnchor),
                                         play.centerYAnchor.constraint(equalTo: view.centerYAnchor)])
        } else {
            let tap = UITapGestureRecognizer(target: self, action: #selector(doubleTap))
            tap.numberOfTapsRequired = 2
            scroll.addGestureRecognizer(tap)
        }

        let o = PHImageRequestOptions()
        o.deliveryMode = .opportunistic
        o.isNetworkAccessAllowed = true
        let side = max(UIScreen.main.bounds.width, UIScreen.main.bounds.height) * UIScreen.main.scale
        request = PHImageManager.default().requestImage(for: asset, targetSize: .init(width: side, height: side),
                                                        contentMode: .aspectFit, options: o) { [weak self] img, _ in
            if let img { self?.imageView.image = img }
        }
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        guard scroll.frame != view.bounds else { return }
        scroll.zoomScale = 1
        scroll.frame = view.bounds
        imageView.frame = view.bounds
        scroll.contentSize = view.bounds.size
    }

    func viewForZooming(in s: UIScrollView) -> UIView? { imageView }

    @objc private func doubleTap(_ g: UITapGestureRecognizer) {
        if scroll.zoomScale > 1 { scroll.setZoomScale(1, animated: true); return }
        let p = g.location(in: imageView)
        let size = CGSize(width: scroll.bounds.width / 3, height: scroll.bounds.height / 3)
        scroll.zoom(to: CGRect(x: p.x - size.width / 2, y: p.y - size.height / 2, width: size.width, height: size.height), animated: true)
    }

    private func play() {
        let o = PHVideoRequestOptions()
        o.isNetworkAccessAllowed = true
        PHImageManager.default().requestPlayerItem(forVideo: asset, options: o) { @Sendable [weak self] item, _ in
            DispatchQueue.main.async {
                guard let self else { return }
                guard let item else {
                    let alert = UIAlertController(title: "Video ochilmadi",
                        message: "Video faqat iCloud'da bo'lishi mumkin. Internetga ulanib, qayta urinib ko'ring.", preferredStyle: .alert)
                    alert.addAction(UIAlertAction(title: "OK", style: .default))
                    self.present(alert, animated: true)
                    return
                }
                try? AVAudioSession.sharedInstance().setCategory(.playback)
                let vc = AVPlayerViewController()
                vc.player = AVPlayer(playerItem: item)
                self.present(vc, animated: true) { vc.player?.play() }
            }
        }
    }
}
