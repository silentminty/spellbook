import SwiftUI

/// All pages in a regular window open on the Home stack.
struct PadRootView: View {
    @Environment(Router.self) private var router
    @Environment(Session.self) private var session

    var body: some View {
        NavigationStack(path: router.path(.home)) {
            SectionRoot(section: .home)
                .navigationDestination(for: Route.self) { RouteDestination(route: $0) }
        }
        .environment(\.stackSection, .home)
        .task { session.library.ensureLoaded() }
        // Signing out, or a window made narrow.
        .onDisappear { router.padHole?.forget() }
    }
}

extension View {
    /// iPad: details of the selected photo, beside a grid that sets `selectedAssetForInspector`. It goes on the page
    /// that has the grid. Around the navigation stack, a page pushed over another never appears.
    func assetInspector() -> some View { modifier(AssetInspector()) }
}

private struct AssetInspector: ViewModifier {
    @Environment(Router.self) private var router
    @Environment(\.horizontalSizeClass) private var hSize

    func body(content: Content) -> some View {
        if hSize == .regular {
            content.inspector(
                isPresented: Binding(
                    get: { router.selectedAssetForInspector != nil },
                    set: { if !$0 { router.selectedAssetForInspector = nil } })
            ) {
                if let a = router.selectedAssetForInspector {
                    InspectorDetails(asset: a)
                        .inspectorColumnWidth(min: 280, ideal: 320, max: 380)
                }
            }
            // The selection belongs to this page.
            .onDisappear { router.selectedAssetForInspector = nil }
        } else {
            content
        }
    }
}

/// Loads detail + faces for the inspector.
struct InspectorDetails: View {
    let asset: Asset
    @Environment(Session.self) private var session
    @Environment(Router.self) private var router
    @State private var detail: AssetDTO?
    @State private var faces: [FaceDTO] = []

    var body: some View {
        VStack(spacing: 0) {
            AssetImage(id: asset.id, thumbhash: asset.thumbhash, size: .preview, contentMode: .fit)
                .frame(maxHeight: 240)
                .padding(16)
                .onTapGesture { router.openViewer(asset, in: session.timeline) }
            AssetDetailsView(asset: asset, detail: detail, faces: faces) { router.openPeople($0) }
        }
        .background(Tokens.ground.opacity(0.85))
        .task(id: asset.id) {
            detail = try? await session.client.asset(asset.id)
            faces = (try? await session.client.faces(assetId: asset.id)) ?? []
        }
    }
}
