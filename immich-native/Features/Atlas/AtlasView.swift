import SwiftUI

struct AtlasView: View {
    @Environment(Session.self) private var session
    @Environment(Router.self) private var router
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.accessibilityVoiceOverEnabled) private var voiceOver
    @ScaledMetric(relativeTo: .largeTitle) private var titleSize = 48.0
    @State private var heading: Atlas.Heading?
    @State private var titleHeight: CGFloat = 78
    @State private var zoomed = false
    @State private var reset = 0

    var body: some View {
        GeometryReader { geometry in
            let insets = geometry.safeAreaInsets
            ZStack(alignment: .topLeading) {
                Scene(library: session.atlas.pageLibrary, revision: session.atlas.pageRevision, pipeline: session.pipeline,
                      insets: UIEdgeInsets(top: insets.top, left: insets.leading, bottom: insets.bottom, right: insets.trailing),
                      titleHeight: titleHeight, reduceMotion: reduceMotion, voiceOver: voiceOver, reset: reset,
                      onHeading: { heading = $0 }, onZoomed: { value in
                          withAnimation(.easeInOut(duration: 0.2)) { zoomed = value }
                      })
                    .ignoresSafeArea()
                caption
            }
            .overlay(alignment: .topTrailing) {
                if zoomed {
                    AtlasWholeEarthOrb {
                        Haptics.tick()
                        reset &+= 1
                    }
                    .padding(.trailing, 16)
                    .padding(.top, 12)
                    .transition(.opacity)
                }
            }
            .overlay(alignment: .bottom) { bottomBar }
        }
        .background(Color(uiColor: AtlasBackdrop.sky).ignoresSafeArea())
        .toolbar(.hidden, for: .navigationBar)
        .navigationTransition(reduceMotion ? AnyNavigationTransition(.crossFade) : AnyNavigationTransition(.automatic))
    }

    private var subtitle: String {
        if let heading { return heading.subtitle }
        if let library = session.atlas.pageLibrary { return library.coverage.worldLine }
        if case .loading(let progress) = session.library.state {
            return "Reading your library · \(progress.formatted(.percent.precision(.fractionLength(0))))"
        }
        return "Reading your library"
    }

    private var caption: some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(heading?.title ?? "atlas")
                .font(.system(size: titleSize, weight: .thin))
                .tracking(-1.5)
                .lineLimit(2)
                .minimumScaleFactor(0.55)
                .accessibilityAddTraits(.isHeader)
            Text(subtitle)
                .font(.subheadline)
                .foregroundStyle(Color(hex: 0xB9C4E3))
                .contentTransition(.opacity)
        }
        .foregroundStyle(.white)
        .shadow(color: .black, radius: 8)
        .padding(.top, 8)
        .padding(.leading, 22)
        .padding(.trailing, 86)
        .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { titleHeight = $0 }
        .allowsHitTesting(false)
    }

    private var bottomBar: some View {
        HStack {
            BackOrb()
            Spacer()
            TimelineOrb(label: "All photos") {
                guard let day = heading?.newestDay else { return }
                Haptics.tick()
                router.openAllPhotos(on: day)
            }
            .disabled(heading?.newestDay == nil)
            .opacity(heading?.newestDay == nil ? 0.45 : 1)
        }
        .padding(.horizontal, 16)
        .padding(.bottom, 8)
    }

    private struct Scene: UIViewRepresentable {
        let library: Atlas.Library?
        let revision: Int
        let pipeline: ImagePipeline
        let insets: UIEdgeInsets
        let titleHeight: CGFloat
        let reduceMotion: Bool
        let voiceOver: Bool
        let reset: Int
        let onHeading: (Atlas.Heading?) -> Void
        let onZoomed: (Bool) -> Void

        func makeUIView(context: Context) -> AtlasScene { AtlasScene(pipeline: pipeline) }

        func updateUIView(_ view: AtlasScene, context: Context) {
            view.onHeading = onHeading
            view.onZoomed = onZoomed
            view.update(library: library, revision: revision, isPad: UIDevice.current.userInterfaceIdiom == .pad,
                        insets: insets, titleHeight: titleHeight, reduceMotion: reduceMotion, voiceOver: voiceOver, reset: reset)
        }

        static func dismantleUIView(_ view: AtlasScene, coordinator: ()) { view.stop() }
    }
}

private struct AtlasWholeEarthOrb: View {
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: "globe.americas.fill")
                .font(.system(size: 19, weight: .semibold))
                .foregroundStyle(.white)
                .frame(width: DialStyle.height, height: DialStyle.height)
                .barGlass(Circle())
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .hoverEffect(.highlight)
        .accessibilityLabel("Whole earth")
    }
}
