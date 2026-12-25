import SwiftUI

/// A trip's photos full screen, one at a time, while checking the trip. Look only: the Viewer opens
/// under a sheet, and its actions lead to other pages.
struct TripPhotoPreview: View {
    let assets: [Asset]
    @State private var current: String?
    @Environment(\.dismiss) private var dismiss

    init(assets: [Asset], first: Asset) {
        self.assets = assets
        _current = State(initialValue: first.id)
    }

    var body: some View {
        let index = assets.firstIndex { $0.id == current }
        ScrollView(.horizontal) {
            LazyHStack(spacing: 0) {
                ForEach(assets) { asset in
                    AssetImage(
                        id: asset.id, thumbhash: asset.thumbhash, size: .preview, contentMode: .fit, progressive: true
                    )
                    .overlay(alignment: .bottom) {
                        if asset.isVideo {
                            Label("Video", systemImage: "video.fill").font(.footnote.weight(.semibold))
                                .foregroundStyle(.white).photoTextShadow().padding(.bottom, 24)
                        }
                    }
                    .containerRelativeFrame([.horizontal, .vertical])
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel(asset.accessibilityLabel)
                    .accessibilityAddTraits(.isImage)
                }
            }
            .scrollTargetLayout()
        }
        .scrollTargetBehavior(.paging)
        .scrollPosition(id: $current)
        .scrollIndicators(.hidden)
        .safeAreaInset(edge: .top, spacing: 0) {
            HStack(alignment: .top) {
                VStack(alignment: .leading, spacing: 2) {
                    if let index {
                        Text(
                            [LocalClock.string(assets[index].localDate, .weekdayDayMonth), assets[index].city]
                                .compactMap(\.self).joined(separator: " · ")
                        )
                        .font(.headline.weight(.heavy)).foregroundStyle(.white)
                        Text("\(index + 1) of \(assets.count)")
                            .font(.footnote.weight(.semibold)).foregroundStyle(Tokens.textSecondary).tabular()
                    }
                }
                Spacer(minLength: 8)
                GlassIconButton(systemName: "xmark", label: "Close") { dismiss() }
            }
            .padding(.horizontal, 20).padding(.vertical, 8)
        }
        .background(.black)
        .simultaneousGesture(
            DragGesture(minimumDistance: 30).onEnded { drag in
                if drag.translation.height > 110, drag.translation.height > abs(drag.translation.width) * 1.5 {
                    dismiss()
                }
            })
    }
}
