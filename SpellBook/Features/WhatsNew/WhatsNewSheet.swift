import SwiftUI

struct WhatsNewSheet: View {
    let history: WhatsNew.History
    @Environment(Session.self) private var session
    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var photos: [UpdatePhoto] = []
    @State private var front: UIImage?
    @State private var spread = false

    var body: some View {
        ScrollView {
            VStack(spacing: 0) {
                UpdateFan(
                    photos: Array(photos.prefix(3)), features: history.latest.features,
                    spread: spread || reduceMotion, onFront: { front = $0 }
                )
                .padding(.top, 22)
                Text("new in \(history.latest.version)")
                    .titleStyle(46, lines: 4)
                    .accessibilityAddTraits(.isHeader)
                    .padding(.vertical, 16)
                VStack(alignment: .leading, spacing: 16) {
                    ForEach(history.latest.features, id: \.spell) { feature in
                        featureRow(feature)
                    }
                    if !history.earlier.isEmpty {
                        Divider().overlay(Tokens.glassStroke).padding(.top, 6)
                        Text("Earlier updates").sectionTitleStyle()
                        ForEach(Array(history.earlier.enumerated()), id: \.element.version) { index, entry in
                            earlierRow(entry, start: 3 * (index + 1))
                        }
                    }
                }
                .padding(.horizontal, 24)
            }
            .frame(maxWidth: 460)
            .frame(maxWidth: .infinity)
            .padding(.bottom, 24)
        }
        .scrollIndicators(.hidden)
        .safeAreaInset(edge: .bottom, spacing: 0) {
            Button {
                dismiss()
            } label: {
                Text("Continue").font(.headline).foregroundStyle(.black)
                    .padding(.horizontal, 16)
                    .frame(maxWidth: .infinity, minHeight: 52)
                    .background(.white, in: Capsule())
            }
            .buttonStyle(.plain)
            .padding(.horizontal, 24)
            .frame(maxWidth: 460)
            .padding(.vertical, 12)
            .frame(maxWidth: .infinity)
            .background {
                LinearGradient(colors: [.clear, Tokens.ground, Tokens.ground], startPoint: .top, endPoint: .bottom)
                    .padding(.top, -32)
                    .ignoresSafeArea(edges: .bottom)
                    .allowsHitTesting(false)
            }
        }
        .background {
            Tokens.ground.overlay(alignment: .top) {
                if let front {
                    Image(uiImage: front).resizable().scaledToFill()
                        .containerRelativeFrame(.horizontal)
                        .frame(height: 400)
                        .clipped()
                        .blur(radius: 56, opaque: true)
                        .opacity(0.65)
                        .mask(LinearGradient(colors: [.white, .clear], startPoint: .top, endPoint: .bottom))
                }
            }
            .ignoresSafeArea()
        }
        .task {
            guard photos.isEmpty else { return }
            let picked = await UpdatePhoto.pick(
                count: 3 * (1 + history.earlier.count), library: session.library.assets,
                timeline: session.timeline.loadedAssets, removed: session.actions.removedIDs,
                favorites: session.actions.favoriteOverrides)
            guard !Task.isCancelled else { return }
            photos = picked
            if !reduceMotion { withAnimation(Motion.spring) { spread = true } }
        }
    }

    private func featureRow(_ feature: WhatsNew.Feature) -> some View {
        HStack(alignment: .top, spacing: 14) {
            Image(systemName: SpellLore.emblem(feature.spell))
                .font(.title2)
                .foregroundStyle(color(for: feature.spell))
                .frame(width: 32, height: 32)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 4) {
                Text(feature.title).font(.body.bold())
                Text(feature.line).font(.subheadline).foregroundStyle(Tokens.textSecondary)
            }
            .fixedSize(horizontal: false, vertical: true)
        }
        .accessibilityElement(children: .combine)
    }

    private func color(for spell: SpellID) -> Color {
        switch spell {
        case .silver: Tokens.searchPlace
        case .impossibleDay: Tokens.searchSubject
        default: Tokens.searchTime
        }
    }

    private func earlierRow(_ entry: WhatsNew.Entry, start: Int) -> some View {
        HStack(spacing: 18) {
            UpdateFan(photos: Array(photos.dropFirst(start).prefix(3)))
                .frame(width: 90)
            VStack(alignment: .leading, spacing: 4) {
                Text(entry.version).titleStyle(30, lines: 4)
                ForEach(entry.summary, id: \.self) { line in
                    Text(line).font(.subheadline).foregroundStyle(Tokens.textSecondary)
                }
            }
            .fixedSize(horizontal: false, vertical: true)
        }
        .accessibilityElement(children: .combine)
    }
}

private enum UpdatePhoto: Sendable {
    case library(Asset)
    case sample(UIImage)

    @concurrent static func pick(
        count: Int, library: [Asset], timeline: [Asset], removed: Set<String>, favorites: [String: Bool]
    ) async -> [UpdatePhoto] {
        let chosen = WhatsNew.photos(
            count: count, library: library, timeline: timeline, removed: removed, favorites: favorites)
        var result = chosen.assets.map(UpdatePhoto.library)
        guard chosen.missing > 0 else { return result }
        let used = Set(chosen.assets.map(\.id)).union(removed)
        let samples = SampleLibrary().items.filter {
            $0.video == nil && Double($0.width) < 2.3 * Double($0.height) && !used.contains($0.id)
        }
        for item in samples.shuffled() {
            if result.count == count || Task.isCancelled { break }
            guard let url = SampleLibrary.photoFile(item.id), let data = try? Data(contentsOf: url),
                let image = await ImagePipeline.decode(data, maxPixel: result.count < 3 ? 720 : 180)
            else { continue }
            result.append(.sample(image))
        }
        return result
    }
}

private struct UpdateFan: View {
    let photos: [UpdatePhoto]
    var features: [WhatsNew.Feature] = []
    var spread = true
    var onFront: ((UIImage) -> Void)?

    private var small: Bool { features.isEmpty }

    var body: some View {
        GeometryReader { geometry in
            let scale = geometry.size.width / 390
            ZStack {
                ForEach([0, 2, 1], id: \.self) { index in
                    let side = CGFloat(index - 1)
                    let offset = spread ? side : 0
                    let width = (index == 1 ? 194 : 172) * scale
                    let height = (index == 1 ? 266 : 236) * scale
                    let shape = RoundedRectangle(cornerRadius: 22 * scale)
                    Tokens.solidGlass
                        .overlay { photo(index) }
                        .frame(width: width, height: height)
                        .clipShape(shape)
                        .overlay { shape.strokeBorder(.white.opacity(0.8), lineWidth: small ? 0.6 : 1.5) }
                        .overlay(alignment: .bottom) {
                            if let feature = badge(at: index) {
                                Image(systemName: SpellLore.emblem(feature.spell))
                                    .font(.system(size: 19 * scale, weight: .semibold))
                                    .foregroundStyle(.white)
                                    .frame(width: 40 * scale, height: 40 * scale)
                                    .background(.black.opacity(0.76), in: Circle())
                                    .offset(x: side * 40 * scale, y: -12 * scale)
                            }
                        }
                        .shadow(color: .black.opacity(0.32), radius: 10 * scale, y: 5 * scale)
                        .rotationEffect(.degrees(12 * Double(offset)))
                        .offset(x: 86 * scale * offset, y: abs(offset) * 16 * scale)
                }
            }
            .frame(width: geometry.size.width, height: geometry.size.height)
        }
        .aspectRatio(small ? 90.0 / 88 : 390.0 / 304, contentMode: .fit)
        .accessibilityHidden(true)
    }

    private func badge(at index: Int) -> WhatsNew.Feature? {
        // With two features, put the badges on the outer cards.
        if features.count == 2 { return index == 1 ? nil : features[index / 2] }
        return features.indices.contains(index) ? features[index] : nil
    }

    @ViewBuilder private func photo(_ index: Int) -> some View {
        if photos.indices.contains(index) {
            switch photos[index] {
            case .library(let asset):
                AssetImage(
                    id: asset.id, thumbhash: asset.thumbhash, size: small ? .thumbnail : .preview,
                    maxPixel: small ? 180 : nil, progressive: !small, onLoad: index == 1 ? onFront : nil)
            case .sample(let image):
                Image(uiImage: image).resizable().scaledToFill()
                    .onAppear { if index == 1 { onFront?(image) } }
            }
        }
    }
}
