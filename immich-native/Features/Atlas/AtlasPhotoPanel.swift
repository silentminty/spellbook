import SwiftUI

struct AtlasPhotoPanel: View {
    let route: AtlasPhotoRoute
    let photos: Atlas.AreaPhotos?
    let updating: Bool
    let selection: SelectionModel
    let close: () -> Void

    var body: some View {
        VStack(spacing: 0) {
            HStack(alignment: .top, spacing: 8) {
                AtlasPhotosTitle(title: photos?.title ?? route.title, subtitle: photos?.subtitle, close: close)
                    .id(route.id)
                GlassIconButton(systemName: "xmark", label: "Close photos", action: close)
                    .keyboardShortcut(.escape, modifiers: [])
            }
            .padding(.horizontal, 18)
            .padding(.top, 16)
            .padding(.bottom, 12)
            AtlasPhotosGrid(photos: photos, selection: selection, showsBottomBar: false) {
                EmptyView()
            }
            .id(route.id)
            .allowsHitTesting(!updating)
            .accessibilityHidden(updating)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .background { Rectangle().fill(Tokens.solidGlass).ignoresSafeArea(edges: .vertical) }
        .accessibilityAction(.escape, close)
    }
}
