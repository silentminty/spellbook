import SwiftUI
import UIKit

/// Downloads originals into a share folder and presents the system share sheet.
enum ShareHelper {
    static func prepare(_ ids: [String], client: ImmichClient) async throws -> [URL] {
        let dir = FileManager.default.temporaryDirectory.appending(
            path: "share-\(UUID().uuidString)", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        var out: [URL] = []
        for id in ids.prefix(100) {
            try Task.checkCancellation()
            if let phoneID = Asset.phoneIdentifier(in: id) {
                out.append(try await PhoneMedia.export(phoneID, to: dir))
                continue
            }
            let (tmp, name) = try await client.download("/assets/\(id)/original")
            let dest = dir.appending(path: name ?? "\(id).jpg")
            try? FileManager.default.removeItem(at: dest)
            try FileManager.default.moveItem(at: tmp, to: dest)
            out.append(dest)
        }
        return out
    }
}

struct ShareSheet: UIViewControllerRepresentable {
    let items: [Any]
    func makeUIViewController(context: Context) -> UIActivityViewController {
        UIActivityViewController(activityItems: items, applicationActivities: nil)
    }
    func updateUIViewController(_ vc: UIActivityViewController, context: Context) {}
}

/// Shared "prepare then share" state for any screen.
@Observable final class ShareFlow {
    var preparing = false
    var items: [URL]?
    var error: String?

    func share(_ ids: [String], client: ImmichClient) {
        guard !preparing else { return }
        preparing = true
        Task {
            defer { preparing = false }
            do { items = try await ShareHelper.prepare(ids, client: client) } catch {
                self.error = AssetActions.describe(error)
            }
        }
    }
}

struct ShareFlowModifier: ViewModifier {
    @Bindable var flow: ShareFlow
    func body(content: Content) -> some View {
        content
            .sheet(isPresented: Binding(get: { flow.items != nil }, set: { if !$0 { flow.items = nil } })) {
                ShareSheet(items: flow.items ?? []).presentationDetents([.medium, .large])
            }
            .overlay {
                if flow.preparing {
                    HStack(spacing: 10) {
                        ProgressView().tint(.white); Text("Preparing originals…").font(.label).foregroundStyle(.white)
                    }
                    .padding(.horizontal, 16).frame(minHeight: 44)
                    .glassCapsule(fill: 0.16)
                    .transition(.opacity)
                }
            }
    }
}

extension View {
    func shareFlow(_ flow: ShareFlow) -> some View { modifier(ShareFlowModifier(flow: flow)) }
}
