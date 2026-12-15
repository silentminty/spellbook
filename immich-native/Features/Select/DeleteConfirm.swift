import SwiftUI

/// Glass delete confirmation: Move to Trash (default) or Delete permanently
/// (with a second confirmation).
struct DeleteConfirmSheet: View {
    let count: Int
    let onTrash: () -> Void
    let onPermanent: () -> Void
    @Environment(\.dismiss) private var dismiss
    @Environment(Ambient.self) private var ambient
    @State private var confirmPermanent = false

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text(count == 1 ? "Delete this item?" : "Delete \(count) items?")
                .font(.title2.weight(.heavy)).tracking(-0.6).foregroundStyle(.white)
            Button {
                dismiss()
                onTrash()
            } label: {
                HStack {
                    Image(systemName: "trash")
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Move to Trash").font(.headline)
                        Text("You can restore within 30 days").font(.footnote).opacity(0.75)
                    }
                    Spacer()
                }
                .foregroundStyle(.black)
                .padding(.horizontal, 18)
                .frame(maxWidth: .infinity, minHeight: 60)
                .background(Capsule().fill(ambient.accent))
            }
            .buttonStyle(.plain)
            .keyboardShortcut(.defaultAction)

            Button {
                confirmPermanent = true
            } label: {
                HStack {
                    Image(systemName: "xmark.bin")
                    Text("Delete permanently").font(.headline)
                    Spacer()
                }
                .foregroundStyle(Color(hex: 0xFF6961))
                .padding(.horizontal, 18)
                .frame(maxWidth: .infinity, minHeight: 52)
                .glassCapsule(fill: 0.10)
            }
            .buttonStyle(.plain)

            Button("Cancel", role: .cancel) { dismiss() }
                .font(.headline)
                .foregroundStyle(.white)
                .frame(maxWidth: .infinity, minHeight: 44)
                .keyboardShortcut(.cancelAction)
        }
        .padding(22)
        .presentationDetents([.height(320)])
        .presentationBackground(.ultraThinMaterial)
        .presentationCornerRadius(32)
        .alert("Delete permanently?", isPresented: $confirmPermanent) {
            Button("Delete permanently", role: .destructive) {
                dismiss()
                onPermanent()
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text(count == 1 ? "This item will be removed from the server and can't be restored." : "These \(count) items will be removed from the server and can't be restored.")
        }
    }
}

/// Bottom glass bar in select mode: share, size estimate, Delete.
struct SelectionBar: View {
    let selection: SelectionModel
    @Environment(Session.self) private var session
    @State private var share = ShareFlow()
    @State private var showDelete = false
    @State private var findingLocalCopies = false
    @State private var sizeText: String?
    @State private var sizes: [String: Int] = [:]

    var body: some View {
        HStack(spacing: 12) {
            Button {
                share.share(Array(selection.idsArray), client: session.client)
            } label: {
                Image(systemName: "square.and.arrow.up").font(.title3.weight(.semibold)).frame(width: 48, height: 48)
            }
            .disabled(selection.count == 0)
            .accessibilityLabel("Share")

            VStack(alignment: .leading, spacing: 1) {
                Text(selection.count == 0 ? "Select items" : "\(selection.count) selected").font(.headline).foregroundStyle(.white).tabular()
                if let sizeText { Text(sizeText).font(.caption).foregroundStyle(Tokens.textSecondary).tabular() }
            }
            Spacer()
            Button {
                deleteTapped()
            } label: {
                Label("Delete", systemImage: "trash").font(.headline)
                    .padding(.horizontal, 18).frame(minHeight: 48)
                    .foregroundStyle(.white)
                    .background(Capsule().fill(Color(hex: 0xD63A2F)))
            }
            .buttonStyle(.plain)
            .disabled(selection.count == 0 || findingLocalCopies)
            .opacity(selection.count == 0 || findingLocalCopies ? 0.5 : 1)
            .keyboardShortcut(.delete, modifiers: [])
        }
        .foregroundStyle(.white)
        .padding(.horizontal, 10)
        .padding(.vertical, 8)
        .liquidGlass(in: Capsule(), interactive: false)
        .padding(.horizontal, 14)
        .shareFlow(share)
        .sheet(isPresented: $showDelete) {
            DeleteConfirmSheet(count: selection.count) {
                let ids = selection.idsArray
                selection.done()
                Task { await session.actions.moveToTrash(ids) }
            } onPermanent: {
                let ids = selection.idsArray
                selection.done()
                Task { await session.actions.deletePermanently(ids) }
            }
        }
        .task(id: selection.count) { await estimateSize() }
    }

    /// Items also in this iPhone's Apple Photos: iOS's delete prompt is the only
    /// confirmation, then everything selected goes to the Immich Trash.
    /// Otherwise our Trash / Delete permanently sheet appears.
    private func deleteTapped() {
        let ids = selection.idsArray
        findingLocalCopies = true
        Task {
            let result = await session.actions.deleteLocalCopies(ids)
            findingLocalCopies = false
            switch result {
            case .noLocalCopies: showDelete = true
            case .declined: break
            case .deleted(let n):
                selection.done()
                await session.actions.moveToTrash(ids, onPhone: n)
            }
        }
    }

    /// Sums `exifInfo.fileSizeInByte` for the selection (debounced, capped).
    private func estimateSize() async {
        try? await Task.sleep(for: .milliseconds(400))
        guard !Task.isCancelled else { return }
        let ids = selection.idsArray
        guard !ids.isEmpty else { sizeText = nil; return }
        let missing = ids.filter { sizes[$0] == nil }.prefix(200)
        let client = session.client
        await withTaskGroup(of: (String, Int)?.self) { g in
            var it = missing.makeIterator()
            for _ in 0..<6 { if let id = it.next() { g.addTask { await Self.size(id, client) } } }
            for await r in g {
                if let r { sizes[r.0] = r.1 }
                if let id = it.next() { g.addTask { await Self.size(id, client) } }
            }
        }
        guard !Task.isCancelled else { return }
        let known = ids.compactMap { sizes[$0] }
        guard !known.isEmpty else { sizeText = nil; return }
        let avg = Double(known.reduce(0, +)) / Double(known.count)
        let total = Int64(avg * Double(ids.count))
        sizeText = (known.count < ids.count ? "≈ " : "") + ByteCountFormatter.string(fromByteCount: total, countStyle: .file)
    }

    nonisolated private static func size(_ id: String, _ client: ImmichClient) async -> (String, Int)? {
        guard let a = try? await client.asset(id), let s = a.exifInfo?.fileSizeInByte else { return nil }
        return (id, s)
    }
}

extension SelectionModel {
    var idsArray: [String] { Array(ids) }
}
