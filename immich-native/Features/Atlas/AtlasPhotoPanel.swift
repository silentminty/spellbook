import SwiftUI

struct AtlasPhotoPanel: View {
    let lightID: UUID
    let title: String
    let sheet: Atlas.Sheet?
    let updating: Bool
    let omittingCountry: Bool
    let wide: Bool
    let canExpand: Bool
    let selection: SelectionModel
    let expand: () -> Void
    let close: () -> Void

    @Environment(Router.self) private var router
    @Environment(\.accessibilityVoiceOverEnabled) private var voiceOver
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @AccessibilityFocusState(for: .voiceOver) private var titleFocused: Bool
    @GestureState private var pull: CGFloat = 0

    var body: some View {
        VStack(spacing: 0) {
            if !wide { handle }
            header
                .padding(.top, wide ? 16 : 0)
                .padding(.bottom, 12)
            if let sheet {
                PhotoSectionGrid(sections: sheet.years, sectionID: \.year, jumpRows: [], jumpSubtitle: "", jumpHint: "",
                                 initialSection: nil, selection: selection, openTimeline: { _ in }, showsBottomBar: false) {
                    EmptyView()
                } sectionContent: { year, layout in
                    VStack(alignment: .leading, spacing: ZoomLevel.months.spacing) {
                        PhotoSectionHeader(title: String(year.year), subtitle: year.subtitle,
                                           accessibilityTitle: "\(year.year), \(year.subtitle)",
                                           assets: year.assets, selection: selection)
                        PhotoSectionMosaic(photos: year.mosaic, layout: layout, selection: selection) {
                            router.openViewer($0, in: sheet.assets)
                        }
                    }
                }
                .id(lightID)
                .allowsHitTesting(!updating)
                .accessibilityHidden(updating)
            } else {
                ProgressView()
                    .accessibilityLabel("Loading photos here")
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .background {
            if wide {
                Rectangle().fill(Tokens.solidGlass).ignoresSafeArea(edges: .vertical)
            } else {
                UnevenRoundedRectangle(topLeadingRadius: 28, topTrailingRadius: 28)
                    .fill(Tokens.solidGlass)
                    .ignoresSafeArea(edges: .bottom)
            }
        }
        .offset(y: reduceMotion ? 0 : pull)
        .accessibilityAction(.escape, close)
        .task(id: lightID) {
            guard voiceOver else { return }
            await Task.yield()
            if !Task.isCancelled { titleFocused = true }
        }
    }

    private var header: some View {
        HStack(alignment: .top, spacing: 8) {
            VStack(alignment: .leading, spacing: 4) {
                Text(sheet?.title ?? title)
                    .titleStyle(42, casing: nil)
                    .lineLimit(2)
                    .minimumScaleFactor(0.65)
                    .accessibilityAddTraits(.isHeader)
                    .accessibilityFocused($titleFocused)
                    .accessibilityAction(.escape, close)
                if let sheet {
                    Text(sheet.subtitle(omittingCountry: omittingCountry))
                        .font(.subheadline)
                        .foregroundStyle(Tokens.textSecondary)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            GlassIconButton(systemName: "xmark", label: "Close photos", action: close)
                .keyboardShortcut(.escape, modifiers: [])
        }
        .padding(.horizontal, 18)
        .simultaneousGesture(drag, isEnabled: !wide)
    }

    private var handle: some View {
        Button {
            if canExpand { expand() }
        } label: {
            Capsule()
                .fill(.white.opacity(0.45))
                .frame(width: 36, height: 4)
                .frame(minWidth: 68, minHeight: Tokens.tapTarget)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Expand photos")
        .accessibilityHidden(!canExpand)
        .simultaneousGesture(drag)
    }

    private var drag: some Gesture {
        DragGesture(minimumDistance: 8)
            .updating($pull) { value, depth, _ in
                depth = max(0, value.translation.height)
            }
            .onEnded { value in
                let projected = value.predictedEndTranslation.height
                if value.translation.height > 42 || projected > 96 {
                    close()
                } else if canExpand && (value.translation.height < -28 || projected < -72) {
                    expand()
                }
            }
    }
}
