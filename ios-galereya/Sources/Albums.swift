import Photos
import SwiftUI

/// Name prompt shared by "new" and "rename".
enum NamePrompt {
    case newFolder(Node?), newAlbum(Node?), rename(Node)
    var title: String {
        switch self {
        case .newFolder: return "Yangi papka"
        case .newAlbum: return "Yangi albom"
        case .rename: return "Nomini o'zgartirish"
        }
    }
}

struct NamePromptModifier: ViewModifier {
    @EnvironmentObject var library: Library
    @Binding var prompt: NamePrompt?
    @State private var text = ""

    func body(content: Content) -> some View {
        content.alert(prompt?.title ?? "", isPresented: Binding(get: { prompt != nil }, set: { if !$0 { prompt = nil } }),
                      presenting: prompt) { p in
            TextField("Nomi", text: $text)
            Button("Saqlash") {
                let name = text
                text = ""
                Task {
                    switch p {
                    case .newFolder(let parent): await library.create(name, folder: true, in: parent)
                    case .newAlbum(let parent): await library.create(name, folder: false, in: parent)
                    case .rename(let node): await library.rename(node, to: name)
                    }
                }
            }
            Button("Bekor", role: .cancel) { text = "" }
        } message: { p in
            switch p {
            case .newFolder: Text("Papka ichida albomlar turadi. Masalan: Mebel")
            case .newAlbum: Text("Albom ichida rasm va videolar turadi. Masalan: Divanlar")
            case .rename(let node): Text(node.title)
            }
        }
    }
}

struct AlbumsScreen: View {
    var body: some View {
        NavigationStack {
            FolderScreen(folderID: nil)
                .navigationDestination(for: Node.self) { node in
                    if node.isFolder { FolderScreen(folderID: node.id) } else { AlbumScreen(albumID: node.id) }
                }
        }
    }
}

struct FolderScreen: View {
    @EnvironmentObject var library: Library
    let folderID: String?
    @State private var prompt: NamePrompt?
    @State private var removing: Node?

    private var folder: Node? { folderID.flatMap(library.node) }
    private var nodes: [Node] { folderID == nil ? library.snapshot.nodes : folder?.children ?? [] }

    var body: some View {
        ScrollView {
            if nodes.isEmpty { empty }
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 150), spacing: 14)], spacing: 18) {
                ForEach(nodes) { node in
                    NavigationLink(value: node) { NodeCard(node: node) }
                        .buttonStyle(.plain)
                        .contextMenu {
                            Button { prompt = .rename(node) } label: { Label("Nomini o'zgartirish", systemImage: "pencil") }
                            Button(role: .destructive) { removing = node } label: {
                                Label(node.isFolder ? "Papkani o'chirish" : "Albomni o'chirish", systemImage: "trash")
                            }
                        }
                }
            }.padding(14)
        }
        .navigationTitle(folder?.title ?? "Albomlar")
        .toolbar {
            Menu {
                Button { prompt = .newAlbum(folder) } label: { Label("Yangi albom", systemImage: "rectangle.stack.badge.plus") }
                Button { prompt = .newFolder(folder) } label: { Label("Yangi papka", systemImage: "folder.badge.plus") }
            } label: { Image(systemName: "plus") }
            .accessibilityLabel("Qo'shish")
        }
        .modifier(NamePromptModifier(prompt: $prompt))
        .confirmationDialog(removing.map { "«\($0.title)» o'chirilsinmi?" } ?? "",
                            isPresented: Binding(get: { removing != nil }, set: { if !$0 { removing = nil } }),
                            titleVisibility: .visible, presenting: removing) { node in
            Button("O'chirish", role: .destructive) { Task { await library.remove(node) } }
        } message: { _ in Text("Rasm va videolar o'chmaydi, ular asosiy oynaga qaytadi.") }
    }

    private var empty: some View {
        VStack(spacing: 14) {
            Text("Hali albom yo'q").font(.title3.bold())
            if folderID == nil {
                Text("Oila, Mebel va Joylar papkalarini ichidagi albomlari bilan bir bosishda yarating yoki + orqali o'zingiz qo'shing.")
                    .multilineTextAlignment(.center).foregroundColor(.secondary)
                Button("Tayyor papkalarni yaratish") { Task { await library.createStarter() } }
                    .buttonStyle(.borderedProminent)
            } else {
                Button("Yangi albom") { prompt = .newAlbum(folder) }.buttonStyle(.borderedProminent)
            }
        }.padding(.top, 100).padding(.horizontal, 32)
    }
}

struct NodeCard: View {
    let node: Node

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            cover.clipShape(RoundedRectangle(cornerRadius: 14))
            HStack(spacing: 5) {
                if node.isFolder { Image(systemName: "folder.fill").font(.caption).foregroundColor(.blue) }
                Text(node.title).font(.subheadline.weight(.semibold)).lineLimit(2)
            }.padding(.top, 2)
            Text(node.isFolder ? "\(node.albums.count) albom · \(node.count) ta" : "\(node.count) ta")
                .font(.caption).foregroundColor(.secondary)
        }
        .accessibilityElement(children: .combine)
    }

    @ViewBuilder private var cover: some View {
        if node.isFolder && node.covers.count > 1 {
            Color(white: 0.13).aspectRatio(1, contentMode: .fit).overlay {
                VStack(spacing: 2) {
                    ForEach(0..<2, id: \.self) { row in
                        HStack(spacing: 2) {
                            ForEach(0..<2, id: \.self) { col in
                                let i = row * 2 + col
                                if i < node.covers.count { Thumb(asset: node.covers[i]) }
                                else { Color(white: 0.13).aspectRatio(1, contentMode: .fit) }
                            }
                        }
                    }
                }
            }
        } else if let a = node.covers.first {
            Thumb(asset: a, side: 200)
        } else {
            Color(white: 0.13).aspectRatio(1, contentMode: .fit).overlay {
                Image(systemName: node.isFolder ? "folder" : "photo").font(.largeTitle).foregroundColor(.secondary)
            }
        }
    }
}

struct AlbumScreen: View {
    @EnvironmentObject var library: Library
    let albumID: String
    @State private var assets: [PHAsset] = []

    var body: some View {
        let node = library.node(albumID)
        MediaGrid(assets: assets, title: node?.title ?? "Albom", album: node,
                  emptyText: "Albom bo'sh. «Rasmlar» oynasida rasmni bosib turing va shu albomga ko'chiring.")
            .task(id: library.version) {
                guard let c = library.node(albumID)?.collection as? PHAssetCollection else { assets = []; return }
                assets = await Task.detached { Library.assets(in: c) }.value
            }
    }
}

struct MovePicker: View {
    @EnvironmentObject var library: Library
    @Environment(\.dismiss) private var dismiss
    let count: Int
    let current: Node?
    let onPick: (Node?) -> Void
    @State private var prompt: NamePrompt?

    private struct Row: Identifiable { let node: Node; let depth: Int; var id: String { node.id } }

    private func rows(_ nodes: [Node], _ depth: Int = 0) -> [Row] {
        nodes.flatMap { [Row(node: $0, depth: depth)] + rows($0.children, depth + 1) }
    }

    var body: some View {
        NavigationStack {
            List {
                if current != nil {
                    Button { onPick(nil); dismiss() } label: {
                        Label("Asosiy oynaga qaytarish", systemImage: "arrow.uturn.backward")
                    }
                }
                if library.snapshot.nodes.isEmpty {
                    Button("Tayyor papkalarni yaratish") { Task { await library.createStarter() } }
                }
                ForEach(rows(library.snapshot.nodes)) { row in
                    rowView(row.node).padding(.leading, CGFloat(row.depth) * 22)
                }
                Button { prompt = .newAlbum(nil) } label: { Label("Yangi albom", systemImage: "plus") }
            }
            .navigationTitle("\(count) ta: qayerga?")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Bekor") { dismiss() } } }
            .modifier(NamePromptModifier(prompt: $prompt))
        }
    }

    @ViewBuilder private func rowView(_ node: Node) -> some View {
        if node.isFolder {
            HStack {
                Label(node.title, systemImage: "folder.fill").font(.headline)
                Spacer()
                Button { prompt = .newAlbum(node) } label: { Image(systemName: "plus.circle") }
                    .buttonStyle(.borderless)
                    .accessibilityLabel("\(node.title) ichida yangi albom")
            }
        } else {
            Button { onPick(node); dismiss() } label: {
                HStack {
                    Label(node.title, systemImage: "rectangle.stack")
                    Spacer()
                    Text("\(node.count)").foregroundColor(.secondary)
                }
            }
            .disabled(node.id == current?.id)
        }
    }
}
