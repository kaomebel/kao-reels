import SwiftUI

@main
struct GalereyaApp: App {
    @StateObject private var library = Library()

    var body: some Scene {
        WindowGroup {
            RootView()
                .environmentObject(library)
                .preferredColorScheme(.dark)
                .task { await library.start() }
        }
    }
}

struct RootView: View {
    @EnvironmentObject var library: Library
    @State private var tab = UserDefaults.standard.integer(forKey: "tab")

    var body: some View {
        Group {
            switch library.status {
            case .authorized:
                if library.loaded { tabs } else { ProgressView() }
            case .notDetermined:
                ProgressView()
            default:
                needAccess
            }
        }
        .alert("Xatolik", isPresented: Binding(get: { library.error != nil }, set: { if !$0 { library.error = nil } })) {
            Button("OK") {}
        } message: { Text(library.error ?? "") }
    }

    private var tabs: some View {
        TabView(selection: $tab) {
            MainScreen().tabItem { Label("Rasmlar", systemImage: "photo.on.rectangle") }.tag(0)
            AlbumsScreen().tabItem { Label("Albomlar", systemImage: "rectangle.stack") }.tag(1)
        }
    }

    private var needAccess: some View {
        VStack(spacing: 16) {
            Image(systemName: "photo.badge.exclamationmark").font(.system(size: 48)).foregroundColor(.secondary)
            Text("Barcha rasmlarga ruxsat kerak").font(.title3.bold())
            Text("Sozlamalarda «Rasmlar» bo'limini oching va «To'liq ruxsat»ni tanlang. Rasmlar telefoningizdan tashqariga chiqmaydi.")
                .multilineTextAlignment(.center).foregroundColor(.secondary)
            Button("Sozlamalarni ochish") {
                UIApplication.shared.open(URL(string: UIApplication.openSettingsURLString)!)
            }.buttonStyle(.borderedProminent)
        }.padding(32)
    }
}

enum MediaFilter: String, CaseIterable {
    case all = "Hammasi", photo = "Foto", video = "Video", screenshot = "Skrinshot"
}

struct MainScreen: View {
    @EnvironmentObject var library: Library
    @State private var filter = MediaFilter.all

    private var assets: [PHAssetRef] {
        let all = library.snapshot.unsorted
        switch filter {
        case .all: return all
        case .photo: return all.filter { $0.mediaType == .image && !$0.mediaSubtypes.contains(.photoScreenshot) }
        case .video: return all.filter { $0.mediaType == .video }
        case .screenshot: return all.filter { $0.mediaSubtypes.contains(.photoScreenshot) }
        }
    }

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                Picker("Tur", selection: $filter) {
                    ForEach(MediaFilter.allCases, id: \.self) { Text($0.rawValue).tag($0) }
                }
                .pickerStyle(.segmented).padding(.horizontal).padding(.bottom, 8)
                MediaGrid(assets: assets, title: "Rasmlar", album: nil,
                          emptyText: "Bu yerda ajratilmagan rasm yoki video yo'q")
            }
        }
    }
}
