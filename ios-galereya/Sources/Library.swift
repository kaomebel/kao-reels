import Photos
import SwiftUI

/// A folder (holds albums and other folders) or an album (holds photos and videos).
struct Node: Identifiable, Hashable {
    let id: String
    let title: String
    let isFolder: Bool
    var children: [Node] = []
    var count = 0
    var covers: [PHAsset] = []
    let collection: PHCollection

    static func == (a: Node, b: Node) -> Bool { a.id == b.id }
    func hash(into h: inout Hasher) { h.combine(id) }

    var albums: [Node] { isFolder ? children.flatMap(\.albums) : [self] }
    var selfAndDescendants: [Node] { [self] + children.flatMap(\.selfAndDescendants) }
}

struct Snapshot {
    var roots: [PHCollectionList] = []
    var nodes: [Node] = []
    /// Everything that has not been moved to an album yet, newest first.
    var unsorted: [PHAsset] = []
    /// asset id -> ids of our albums that contain it
    var membership: [String: Set<String>] = [:]
}

/// The structure lives in the iPhone's own photo library, under one folder,
/// so removing this app loses neither the photos nor the sorting.
@MainActor
final class Library: NSObject, ObservableObject, PHPhotoLibraryChangeObserver {
    nonisolated static let rootTitle = "Galereya"

    nonisolated static let starter: [(String, [String])] = [
        ("Oila", ["Qarindoshlar", "Do'stlar", "Mening rasmlarim", "Mening videolarim"]),
        ("Mebel", ["Kompyuter stollari", "Ofis stollari", "Yotoqxona mebellari", "Divanlar", "Ofis kreslolari"]),
        ("Joylar", ["Chet el", "O'zbekiston", "Shahrim"]),
    ]

    @Published private(set) var status = PHPhotoLibrary.authorizationStatus(for: .readWrite)
    @Published private(set) var snapshot = Snapshot()
    @Published private(set) var version = 0
    @Published private(set) var loaded = false
    @Published var error: String?

    private var observing = false
    private var loading = false
    private var dirty = false

    func start() async {
        status = await PHPhotoLibrary.requestAuthorization(for: .readWrite)
        guard status == .authorized else { return }
        if !observing {
            observing = true
            PHPhotoLibrary.shared().register(self)
        }
        await reload()
    }

    nonisolated func photoLibraryDidChange(_ change: PHChange) {
        Task { @MainActor in await self.reload() }
    }

    func reload() async {
        if loading { dirty = true; return }
        loading = true
        repeat {
            dirty = false
            snapshot = await Task.detached(priority: .userInitiated) { Self.load() }.value
            version += 1
            loaded = true
        } while dirty
        loading = false
    }

    // MARK: Reading

    nonisolated static func load() -> Snapshot {
        var s = Snapshot()
        PHCollectionList.fetchTopLevelUserCollections(with: nil).enumerateObjects { c, _, _ in
            if let list = c as? PHCollectionList, list.localizedTitle == rootTitle { s.roots.append(list) }
        }
        for root in s.roots { s.nodes += children(of: root, membership: &s.membership) }

        let options = PHFetchOptions()
        options.sortDescriptors = [NSSortDescriptor(key: "creationDate", ascending: false)]
        PHAsset.fetchAssets(with: options).enumerateObjects { a, _, _ in
            if s.membership[a.localIdentifier] == nil { s.unsorted.append(a) }
        }
        return s
    }

    nonisolated private static func children(of list: PHCollectionList,
                                             membership: inout [String: Set<String>]) -> [Node] {
        var collections: [PHCollection] = []
        PHCollection.fetchCollections(in: list, options: nil).enumerateObjects { c, _, _ in collections.append(c) }
        return collections.compactMap { c in
            let title = c.localizedTitle ?? "Nomsiz"
            if let sub = c as? PHCollectionList {
                let kids = children(of: sub, membership: &membership)
                return Node(id: c.localIdentifier, title: title, isFolder: true, children: kids,
                            count: kids.reduce(0) { $0 + $1.count },
                            covers: Array(kids.flatMap(\.covers).prefix(4)), collection: c)
            }
            guard let album = c as? PHAssetCollection else { return nil }
            let assets = Self.assets(in: album)
            for a in assets { membership[a.localIdentifier, default: []].insert(c.localIdentifier) }
            return Node(id: c.localIdentifier, title: title, isFolder: false, count: assets.count,
                        covers: Array(assets.prefix(1)), collection: c)
        }
    }

    nonisolated static func assets(in album: PHAssetCollection) -> [PHAsset] {
        let options = PHFetchOptions()
        options.sortDescriptors = [NSSortDescriptor(key: "creationDate", ascending: false)]
        var result: [PHAsset] = []
        PHAsset.fetchAssets(in: album, options: options).enumerateObjects { a, _, _ in result.append(a) }
        return result
    }

    func node(_ id: String) -> Node? {
        snapshot.nodes.flatMap(\.selfAndDescendants).first { $0.id == id }
    }

    // MARK: Changing

    /// PhotoKit runs `block` on its own queue, so it must not inherit the main actor.
    @discardableResult
    private func change(_ block: @escaping @Sendable () -> Void) async -> Bool {
        do {
            try await PHPhotoLibrary.shared().performChanges(block)
            await reload()
            return true
        } catch {
            // Tapping "Don't allow" in the system confirmation is not a failure.
            if (error as? PHPhotosError)?.code != .userCancelled {
                self.error = error.localizedDescription
            }
            return false
        }
    }

    /// Moves assets into `album`, or back to the main screen when `album` is nil.
    /// An asset is only ever in one of our albums.
    @discardableResult
    func move(_ assets: [PHAsset], to album: Node?) async -> Bool {
        let membership = snapshot.membership
        let others = snapshot.nodes.flatMap(\.albums).filter { $0.id != album?.id }
        let new = assets.filter { a in album.map { membership[a.localIdentifier]?.contains($0.id) != true } ?? false }
        return await change {
            for other in others {
                let leaving = assets.filter { membership[$0.localIdentifier]?.contains(other.id) == true }
                guard !leaving.isEmpty, let c = other.collection as? PHAssetCollection else { continue }
                PHAssetCollectionChangeRequest(for: c)?.removeAssets(leaving as NSArray)
            }
            if !new.isEmpty, let c = album?.collection as? PHAssetCollection {
                PHAssetCollectionChangeRequest(for: c)?.addAssets(new as NSArray)
            }
        }
    }

    @discardableResult
    func delete(_ assets: [PHAsset]) async -> Bool {
        await change { PHAssetChangeRequest.deleteAssets(assets as NSArray) }
    }

    func setFavorite(_ asset: PHAsset, _ value: Bool) async {
        await change { PHAssetChangeRequest(for: asset).isFavorite = value }
    }

    private func rootFolder() async -> PHCollectionList? {
        if let root = snapshot.roots.first { return root }
        await change { _ = PHCollectionListChangeRequest.creationRequestForCollectionList(withTitle: Self.rootTitle) }
        return snapshot.roots.first
    }

    func create(_ title: String, folder: Bool, in parent: Node?) async {
        let title = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !title.isEmpty else { return }
        var target = parent?.collection as? PHCollectionList
        if target == nil { target = await rootFolder() }
        guard let target else { return }
        await change {
            let made: PHObjectPlaceholder = folder
                ? PHCollectionListChangeRequest.creationRequestForCollectionList(withTitle: title).placeholderForCreatedCollectionList
                : PHAssetCollectionChangeRequest.creationRequestForAssetCollection(withTitle: title).placeholderForCreatedAssetCollection
            PHCollectionListChangeRequest(for: target)?.addChildCollections([made] as NSArray)
        }
    }

    func createStarter() async {
        guard let root = await rootFolder() else { return }
        await change {
            var folders: [PHObjectPlaceholder] = []
            for (name, albums) in Self.starter {
                let folder = PHCollectionListChangeRequest.creationRequestForCollectionList(withTitle: name)
                let made = albums.map {
                    PHAssetCollectionChangeRequest.creationRequestForAssetCollection(withTitle: $0)
                        .placeholderForCreatedAssetCollection
                }
                folder.addChildCollections(made as NSArray)
                folders.append(folder.placeholderForCreatedCollectionList)
            }
            PHCollectionListChangeRequest(for: root)?.addChildCollections(folders as NSArray)
        }
    }

    func rename(_ node: Node, to title: String) async {
        let title = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !title.isEmpty else { return }
        await change {
            if let c = node.collection as? PHAssetCollection {
                PHAssetCollectionChangeRequest(for: c)?.title = title
            } else if let c = node.collection as? PHCollectionList {
                PHCollectionListChangeRequest(for: c)?.title = title
            }
        }
    }

    /// Removes the album or folder only. Its photos go back to the main screen.
    func remove(_ node: Node) async {
        let all = node.selfAndDescendants.map(\.collection)
        let albums = all.compactMap { $0 as? PHAssetCollection }
        let folders = all.compactMap { $0 as? PHCollectionList }
        await change {
            if !albums.isEmpty { PHAssetCollectionChangeRequest.deleteAssetCollections(albums as NSArray) }
            if !folders.isEmpty { PHCollectionListChangeRequest.deleteCollectionLists(folders as NSArray) }
        }
    }
}
