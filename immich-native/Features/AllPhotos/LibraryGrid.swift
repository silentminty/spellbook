import SwiftUI
import UIKit

// MARK: - Scrubber state

/// What the SwiftUI scrubber overlay needs from the controller, and the one call back into it.
@MainActor @Observable final class LibraryGridState {
    /// The month at the top of the current view.
    var currentBucketID: String?
    /// A finger is dragging or flinging the grid.
    var scrolling = false
    /// A finger is on the scrubber.
    var scrubbing = false
    /// A pinch (or its settle) is running: the scrubber hides.
    var pinching = false
    /// The Years level is showing: the lens names only the year.
    var yearLens = false
    var onScrub: (TimelineBucket, Double) -> Void = { _, _ in }
    /// Called when `scrubbing` changes (set through `setScrubbing`).
    var onScrubbingChange: (Bool) -> Void = { _ in }

    func setScrubbing(_ on: Bool) {
        guard scrubbing != on else { return }
        scrubbing = on
        onScrubbingChange(on)
    }
    /// The tile the viewer opens from: the SwiftUI host registers a zoom-transition source at this frame.
    var zoomSource: LibraryZoomSource?
}

/// Where a photo sat on screen when the viewer opened (in the grid view's coordinates).
struct LibraryZoomSource: Equatable {
    let id: String
    let frame: CGRect
    let radius: CGFloat
}


// MARK: - SwiftUI host

/// The All photos grid (iPhone and iPad): the collection-view controller with the scrubber and the viewer's zoom source over it.
struct LibraryGrid: View {
    @Environment(Session.self) private var session
    @Environment(Router.self) private var router
    @Environment(\.accessibilityVoiceOverEnabled) private var voiceOver
    @Environment(\.horizontalSizeClass) private var hSize
    @Environment(\.zoomNamespace) private var zoomNamespace
    @Binding var levelRaw: Int
    let selection: SelectionModel
    var bottomInset: CGFloat
    /// Only the grid on screen acts on the router's All photos requests.
    var isActive = true
    /// A month word was tapped; the argument is the month at the top of the grid.
    var onOpenJumpList: (String?) -> Void = { _ in }
    @State private var scrubber = LibraryGridState()
    @State private var scrubberVisible = false

    var body: some View {
        let buckets = session.timeline.buckets
        // Same rules as `TimelineGrid`: only while scrolling or scrubbing (fading 1.5 s later), always there for
        // VoiceOver, and hidden during a pinch.
        let shown = (scrubberVisible || voiceOver) && !scrubber.pinching
        LibraryGridHost(levelRaw: $levelRaw, selection: selection, bottomInset: bottomInset, isActive: isActive,
                        scrubber: scrubber, onOpenJumpList: onOpenJumpList)
            .overlay(alignment: .topLeading) {
                // The viewer zooms out of this: an invisible source placed over the tile that was opened.
                if let source = scrubber.zoomSource, let zoomNamespace {
                    Color.clear
                        .frame(width: source.frame.width, height: source.frame.height)
                        .matchedTransitionSource(id: source.id, in: zoomNamespace) { config in
                            config.clipShape(RoundedRectangle(cornerRadius: source.radius, style: .continuous))
                        }
                        .offset(x: source.frame.minX, y: source.frame.minY)
                        .allowsHitTesting(false)
                        .accessibilityHidden(true)
                }
            }
            .overlay(alignment: .trailing) {
                if !buckets.isEmpty {
                    TimelineScrubber(buckets: buckets, currentBucketID: scrubber.currentBucketID,
                                     onScrub: { b, within in scrubber.onScrub(b, within) },
                                     onDragging: { scrubber.setScrubbing($0) },
                                     lensYearOnly: scrubber.yearLens)
                        .opacity(shown ? 1 : 0)
                        .allowsHitTesting(shown)
                        .animation(Motion.fade, value: shown)
                        .padding(.top, 24)
                        .padding(.bottom, bottomInset + 30)
                }
            }
            .task(id: scrubber.scrolling || scrubber.scrubbing) {
                if scrubber.scrolling || scrubber.scrubbing { scrubberVisible = true; return }
                try? await Task.sleep(for: .milliseconds(1500))
                if !Task.isCancelled { scrubberVisible = false }
            }
            .onChange(of: selection.count) { _, n in
                // iPad: one selected photo shows in the inspector.
                guard hSize == .regular else { return }
                if n == 1, let id = selection.idsArray.first {
                    router.selectedAssetForInspector = session.timeline.loadedAssets.first { $0.id == id }
                } else if n == 0 {
                    router.selectedAssetForInspector = nil
                }
            }
    }
}

private struct LibraryGridHost: UIViewControllerRepresentable {
    @Environment(Session.self) private var session
    @Environment(Router.self) private var router
    @Binding var levelRaw: Int
    let selection: SelectionModel
    var bottomInset: CGFloat
    let isActive: Bool
    let scrubber: LibraryGridState
    let onOpenJumpList: (String?) -> Void

    func makeUIViewController(context: Context) -> LibraryGridController {
        let vc = LibraryGridController(session: session, router: router, scrubber: scrubber, selection: selection)
        vc.initialLevel = ZoomLevel(rawValue: levelRaw) ?? .months
        vc.bottomInset = bottomInset
        vc.isActive = isActive
        vc.onLevelChange = { level in context.coordinator.set(level) }
        vc.onOpenJumpList = onOpenJumpList
        return vc
    }

    func updateUIViewController(_ vc: LibraryGridController, context: Context) {
        context.coordinator.binding = $levelRaw
        vc.bottomInset = bottomInset
        vc.isActive = isActive
        vc.onOpenJumpList = onOpenJumpList
        // Reading these makes SwiftUI call this method again when the store or a timeline request changes.
        _ = session.timeline.revision
        _ = session.timeline.buckets.count
        _ = session.timeline.listLoaded
        _ = router.allPhotosMonth
        _ = router.allPhotosDay
        _ = router.allPhotosAsset
        _ = router.allPhotosTopRequest
        _ = router.allPhotosJumpRequest
        _ = selection.isSelecting
        _ = selection.ids
        vc.update(session: session, router: router)
    }

    func makeCoordinator() -> Coordinator { Coordinator(binding: $levelRaw) }

    @MainActor final class Coordinator {
        var binding: Binding<Int>
        init(binding: Binding<Int>) { self.binding = binding }
        func set(_ level: ZoomLevel) { if binding.wrappedValue != level.rawValue { binding.wrappedValue = level.rawValue } }
    }
}
