import Photos
import SwiftUI

typealias PHAssetRef = PHAsset

enum Format {
    static let months = ["yanvar", "fevral", "mart", "aprel", "may", "iyun", "iyul",
                         "avgust", "sentabr", "oktabr", "noyabr", "dekabr"]

    static func day(_ date: Date, now: Date = Date()) -> String {
        let cal = Calendar.current
        if cal.isDate(date, inSameDayAs: now) { return "Bugun" }
        if let y = cal.date(byAdding: .day, value: -1, to: now), cal.isDate(date, inSameDayAs: y) { return "Kecha" }
        let c = cal.dateComponents([.year, .month, .day], from: date)
        let text = "\(c.day!)-\(months[c.month! - 1])"
        return c.year == cal.component(.year, from: now) ? text : "\(text), \(c.year!)"
    }

    static func duration(_ t: TimeInterval) -> String {
        let s = Int(t.rounded())
        return s >= 3600 ? String(format: "%d:%02d:%02d", s / 3600, s / 60 % 60, s % 60)
                         : String(format: "%d:%02d", s / 60, s % 60)
    }
}

struct DaySection: Identifiable {
    let id: Date
    var assets: [PHAsset]

    static func group(_ assets: [PHAsset]) -> [DaySection] {
        var out: [DaySection] = []
        for a in assets {
            let day = Calendar.current.startOfDay(for: a.creationDate ?? .distantPast)
            if out.last?.id == day { out[out.count - 1].assets.append(a) } else { out.append(.init(id: day, assets: [a])) }
        }
        return out
    }
}

struct Thumb: View {
    let asset: PHAsset
    var side: CGFloat = 130
    @State private var image: UIImage?
    @State private var request: PHImageRequestID?
    static let manager = PHCachingImageManager()

    var body: some View {
        Color(white: 0.13)
            .aspectRatio(1, contentMode: .fit)
            .overlay {
                if let image { Image(uiImage: image).resizable().scaledToFill() }
            }
            .clipped()
            .contentShape(Rectangle())
            .onAppear(perform: load)
            .onDisappear {
                if let request { Self.manager.cancelImageRequest(request) }
                request = nil
            }
            .id(asset.localIdentifier)
    }

    private func load() {
        guard image == nil else { return }
        let o = PHImageRequestOptions()
        o.deliveryMode = .opportunistic
        o.resizeMode = .fast
        o.isNetworkAccessAllowed = true
        let px = side * UIScreen.main.scale
        request = Self.manager.requestImage(for: asset, targetSize: .init(width: px, height: px),
                                            contentMode: .aspectFill, options: o) { img, _ in
            if let img { image = img }
        }
    }
}

struct ViewerStart: Identifiable { let id: String; let assets: [PHAsset] }

struct MediaGrid: View {
    @EnvironmentObject var library: Library
    let assets: [PHAsset]
    let title: String
    let album: Node?
    let emptyText: String

    @State private var selecting = false
    @State private var selected: Set<String> = []
    @State private var picking = false
    @State private var viewer: ViewerStart?

    private let columns = [GridItem(.adaptive(minimum: 88), spacing: 2)]
    private var chosen: [PHAsset] { assets.filter { selected.contains($0.localIdentifier) } }

    var body: some View {
        ScrollView {
            if assets.isEmpty {
                Text(emptyText).foregroundColor(.secondary).multilineTextAlignment(.center)
                    .padding(.top, 120).padding(.horizontal, 32)
            }
            LazyVGrid(columns: columns, spacing: 2) {
                ForEach(DaySection.group(assets)) { section in
                    Section {
                        ForEach(section.assets, id: \.localIdentifier) { cell($0) }
                    } header: { header(section) }
                }
            }
        }
        .navigationTitle(selecting ? "\(chosen.count) ta tanlandi" : title)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .navigationBarTrailing) {
                if selecting { Button("Bekor") { stop() } }
                else if !assets.isEmpty { Button("Tanlash") { selecting = true } }
            }
        }
        .safeAreaInset(edge: .bottom) { if selecting { actions } }
        .sheet(isPresented: $picking) {
            MovePicker(count: chosen.count, current: album) { target in
                let items = chosen
                Task { if await library.move(items, to: target) { stop() } }
            }
        }
        .fullScreenCover(item: $viewer) { ViewerScreen(assets: $0.assets, currentID: $0.id, album: album) }
    }

    private func stop() { selecting = false; selected = [] }

    private func header(_ section: DaySection) -> some View {
        let ids = section.assets.map(\.localIdentifier)
        let all = selected.isSuperset(of: ids)
        return HStack {
            Text(section.id == Calendar.current.startOfDay(for: .distantPast) ? "Sanasiz" : Format.day(section.id))
                .font(.headline)
            Spacer()
            if selecting {
                Button(all ? "Olib tashlash" : "Kunni tanlash") {
                    if all { selected.subtract(ids) } else { selected.formUnion(ids) }
                }.font(.subheadline)
            }
        }
        .padding(.horizontal, 12).padding(.top, 18).padding(.bottom, 6)
    }

    private func cell(_ asset: PHAsset) -> some View {
        let id = asset.localIdentifier
        let on = selected.contains(id)
        return Thumb(asset: asset)
            .overlay(alignment: .bottomLeading) {
                if asset.mediaType == .video {
                    Label(Format.duration(asset.duration), systemImage: "play.fill")
                        .font(.caption2.bold()).foregroundColor(.white).shadow(radius: 2).padding(5)
                }
            }
            .overlay(alignment: .topTrailing) {
                if selecting {
                    Image(systemName: on ? "checkmark.circle.fill" : "circle")
                        .symbolRenderingMode(.palette)
                        .foregroundStyle(.white, on ? Color.blue : .white)
                        .font(.title3).shadow(radius: 2).padding(5)
                }
            }
            .overlay { if on { Color.blue.opacity(0.25).allowsHitTesting(false) } }
            .onTapGesture {
                if !selecting { viewer = ViewerStart(id: id, assets: assets) }
                else if on { selected.remove(id) } else { selected.insert(id) }
            }
            .onLongPressGesture(minimumDuration: 0.35) {
                UIImpactFeedbackGenerator(style: .medium).impactOccurred()
                selecting = true
                selected.insert(id)
            }
            .accessibilityElement()
            .accessibilityLabel(asset.mediaType == .video ? "Video" : "Rasm")
            .accessibilityAddTraits(on ? [.isButton, .isSelected] : .isButton)
    }

    private var actions: some View {
        HStack {
            Button { picking = true } label: { Label("Albomga ko'chirish", systemImage: "folder") }
                .buttonStyle(.borderedProminent)
            Spacer()
            Button(role: .destructive) {
                let items = chosen
                Task { if await library.delete(items) { stop() } }
            } label: { Image(systemName: "trash").font(.title3) }
                .accessibilityLabel("Telefondan o'chirish")
        }
        .disabled(chosen.isEmpty)
        .padding().background(.bar)
    }
}
