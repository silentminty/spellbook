import SwiftUI

/// What is searched for, as round chips above the field once the photos have the page: a photo, a name and a ×. A tap
/// takes it out of the search. "Keep" stands at the end.
struct SearchSelectionChips: View {
    let model: SearchModel
    let selections: [SearchSelection]
    var showsKeep = true
    let remove: (SearchSelection) -> Void

    @Environment(\.horizontalSizeClass) private var widthClass

    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(selections) { selection in
                    SearchSelectionChip(model: model, selection: selection) { remove(selection) }
                        .transition(.scale(scale: 0.6, anchor: .bottom).combined(with: .opacity))
                }
                if showsKeep {
                    SearchKeepButton(model: model)
                        // Dark behind the glass, so that it reads over any photo.
                        .background(Capsule().fill(Color(hex: 0x14161E, opacity: 0.85)))
                }
            }
            .padding(.vertical, 2)
        }
        .defaultScrollAnchor(widthClass == .regular ? .center : .leading, for: .alignment)
    }
}

private struct SearchSelectionChip: View {
    let model: SearchModel
    let selection: SearchSelection
    let remove: () -> Void

    @Environment(Session.self) private var session
    @Environment(\.displayScale) private var displayScale
    /// The circle grows with the text, a little.
    @ScaledMetric(relativeTo: .footnote) private var scale: CGFloat = 1

    var body: some View {
        let side = 40 * min(scale, 1.3)
        Button(action: remove) {
            HStack(spacing: 9) {
                picture(side)
                    .frame(width: side, height: side)
                    .clipShape(Circle())
                Text(selection.name).font(.label).foregroundStyle(selection.kind.color ?? .white).lineLimit(1)
                Image(systemName: "xmark").font(.system(size: 10, weight: .heavy)).foregroundStyle(.white.opacity(0.8))
            }
            .padding(.leading, 4).padding(.trailing, 16)
            .frame(minHeight: side + 10)
            .background(Capsule().fill(Color(hex: 0x14161E, opacity: 0.85)))
            .overlay(Capsule().strokeBorder(selection.kind.color ?? session.ambient.accent, lineWidth: 2))
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Remove \(selection.name)")
    }

    @ViewBuilder private func picture(_ side: CGFloat) -> some View {
        if case .person(let id) = selection.kind {
            PersonAvatar(personId: id, size: side)
        } else if let photo {
            AssetImage(
                id: photo.id, thumbhash: photo.thumbhash, size: .thumbnail, maxPixel: Int(side * displayScale))
        } else {
            Circle().fill(Color.white.opacity(0.14))
                .overlay { Image(systemName: icon).font(.system(size: 15, weight: .semibold)) }
                .foregroundStyle(.white)
        }
    }

    /// The photo in the bubble of the same words, if there is one.
    private var photo: SearchBubble.Photo? {
        let words = selection.phrase.lowercased().split(separator: " ").filter { $0 != "every" }
        let bubbles =
            (model.following.board?.slots.compactMap(\.bubble) ?? []) + (session.search.bubbles ?? [])
        return bubbles.first { words.contains(Substring($0.words)) || $0.words == selection.phrase }?.photo
    }

    private var icon: String {
        switch selection.kind {
        case .person: "person.fill"
        case .place: "mappin"
        case .time: "calendar"
        case .type: selection.name == "Videos" ? "video.fill" : "photo"
        case .look: "sparkles"
        case .text: "text.magnifyingglass"
        }
    }
}

extension AttributedString {
    /// The words of a search, the recognized ones in their colors. They are heavier too, so that the color isn't the
    /// only sign.
    init(_ words: [SearchSelection.Word], plain: Font, recognized: Font) {
        self.init()
        for (index, word) in words.enumerated() {
            var part = AttributedString(word.text)
            part.foregroundColor = word.kind?.color ?? .white.opacity(0.72)
            part.font = word.kind?.color == nil ? plain : recognized
            if index > 0 { self += AttributedString(" ") }
            self += part
        }
    }
}

extension SearchSelection.Kind {
    /// The color of what was recognized; nil for words that are searched for as they are.
    var color: Color? {
        switch self {
        case .person: Tokens.searchPerson
        case .place: Tokens.searchPlace
        case .time: Tokens.searchTime
        case .look: Tokens.searchSubject
        case .type: Tokens.searchType
        case .text: nil
        }
    }
}
