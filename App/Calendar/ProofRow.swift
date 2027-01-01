import Photos
import SwiftUI
import ThresholdKit

/// One proof of a day: where, how it is known, and the time on the clocks of the place.
struct ProofRow: View {
    var sighting: Sighting
    @Environment(\.dynamicTypeSize) private var typeSize

    private var zone: TimeZone { TimeZone(identifier: sighting.timeZoneID) ?? .gmt }
    private var time: String {
        var style = Date.FormatStyle.dateTime.hour().minute()
        style.timeZone = zone
        return sighting.instant.formatted(style)
    }
    private var isElsewhere: Bool { zone.secondsFromGMT(for: sighting.instant) != TimeZone.current.secondsFromGMT(for: sighting.instant) }

    var body: some View {
        let layout = typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading, spacing: 6)) : AnyLayout(HStackLayout(spacing: 12))
        layout {
            HStack(spacing: 12) {
                PhotoThumbnail(assetID: sighting.source == .photo ? sighting.assetID : nil, symbol: symbol)
                VStack(alignment: .leading, spacing: 2) {
                    Text(verbatim: "\(sighting.country.flag) \(sighting.place ?? sighting.country.localizedName)").foregroundStyle(Palette.ink)
                    source.font(.subheadline).foregroundStyle(Palette.secondary)
                }
            }
            if !typeSize.isAccessibilitySize { Spacer(minLength: 0) }
            VStack(alignment: typeSize.isAccessibilitySize ? .leading : .trailing, spacing: 2) {
                Text(time).monospacedDigit().foregroundStyle(Palette.ink)
                if isElsewhere { Text("Local time").font(.caption).foregroundStyle(Palette.secondary) }
            }
        }
        .accessibilityElement(children: .combine)
    }

    private var symbol: String {
        switch sighting.source {
        case .live: "location.fill"
        case .visit: "mappin.and.ellipse"
        case .photo: "photo"
        }
    }
    private var source: Text {
        switch sighting.source {
        case .live: Text("Location")
        case .visit: Text("A place where you stopped")
        case .photo: Text("Photo")
        }
    }
}

/// A small picture from the photo library. It never downloads: a photo kept only in iCloud shows the symbol.
private struct PhotoThumbnail: View {
    var assetID: String?
    var symbol: String
    @Environment(AppModel.self) private var model
    @State private var image: UIImage?
    private static let side: CGFloat = 44

    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 10).fill(Palette.empty)
            if let image {
                Image(uiImage: image).resizable().scaledToFill().frame(width: Self.side, height: Self.side).clipShape(.rect(cornerRadius: 10)).transition(.opacity)
            } else {
                Image(systemName: symbol).font(.system(size: 17)).foregroundStyle(Palette.secondary)
            }
        }
        .frame(width: Self.side, height: Self.side)
        .accessibilityHidden(true)
        .task(id: assetID) { load() }
    }

    private func load() {
        image = nil
        // Without the permission, a fetch would show the system's question.
        guard let assetID, model.photoPermission == .granted || model.photoPermission == .limited,
              let asset = PHAsset.fetchAssets(withLocalIdentifiers: [assetID], options: nil).firstObject else { return }
        let options = PHImageRequestOptions()
        options.isNetworkAccessAllowed = false
        options.deliveryMode = .opportunistic
        options.resizeMode = .fast
        PHImageManager.default().requestImage(for: asset, targetSize: CGSize(width: Self.side * 3, height: Self.side * 3), contentMode: .aspectFill, options: options) { @Sendable result, _ in
            guard let result else { return }
            Task { @MainActor in
                // A row that is used again may wait for another photo by now.
                if self.assetID == assetID { withAnimation(.easeOut(duration: 0.15)) { image = result } }
            }
        }
    }
}
