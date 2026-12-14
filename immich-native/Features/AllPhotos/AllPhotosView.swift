import SwiftUI

/// 5.8 All photos — Years / Months / Days with pinch zoom, scrubber and Select.
struct AllPhotosView: View {
    @Environment(Session.self) private var session
    @Environment(Router.self) private var router
    @AppStorage(ZoomLevel.storageKey) private var levelRaw = ZoomLevel.months.rawValue
    @State private var selection = SelectionModel()
    var embedded = false

    private var store: TimelineStore { session.timeline }

    var body: some View {
        ZStack(alignment: .bottom) {
            TimelineGrid(store: store, levelRaw: $levelRaw, selection: selection, reportsScroll: true, honorsMonthRequests: true, bottomInset: embedded ? 40 : 130) {
                header
            }
            if selection.isSelecting {
                SelectionBar(selection: selection)
                    .padding(.bottom, 12)
                    .transition(.move(edge: .bottom).combined(with: .opacity))
            }
        }
        .animation(Motion.spring, value: selection.isSelecting)
        .toolbar(.hidden, for: .navigationBar)
        .background { if !embedded { AmbientBackground() } }
        .focusedSceneValue(\.selectionModel, selection)
        .onKeyPress(.escape) {
            if selection.isSelecting { selection.done(); return .handled }
            return .ignored
        }
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .firstTextBaseline) {
                VStack(alignment: .leading, spacing: 4) {
                    Text("All photos").titleStyle(38)
                    Text(subtitle).font(.subheadline.weight(.medium)).foregroundStyle(Tokens.textSecondary).tabular()
                }
                Spacer()
                Button(selection.isSelecting ? "Done" : "Select") {
                    if selection.isSelecting { selection.done() } else { selection.isSelecting = true }
                    Haptics.tick()
                }
                .font(.subheadline.weight(.bold))
                .foregroundStyle(.white)
                .padding(.horizontal, 16).frame(minHeight: 40)
                .glassCapsule(fill: selection.isSelecting ? 0.24 : 0.12)
                .frame(minHeight: 44)
            }
            ZoomLevelPicker(levelRaw: $levelRaw)
        }
        .padding(.top, 12)
        .padding(.bottom, 4)
        .padding(.trailing, 40)
    }

    private var subtitle: String {
        guard let newest = store.newest, let oldest = store.oldest else {
            return store.isLoadingList ? "Loading…" : " "
        }
        let range = LocalClock.year(oldest) == LocalClock.year(newest)
            ? "\(LocalClock.string(oldest, .monthYear)) – \(LocalClock.string(newest, .monthYear))"
            : "\(LocalClock.year(oldest)) – \(LocalClock.year(newest))"
        return "\(range) · \(store.totalCount.formatted()) items"
    }
}

/// Trash: restore selected, restore all, empty Trash.
struct TrashView: View {
    @Environment(Session.self) private var session
    @State private var selection = SelectionModel()
    @State private var levelRaw = ZoomLevel.months.rawValue
    @State private var confirmEmpty = false
    @State private var confirmRestoreAll = false
    @State private var confirmDelete = false

    var body: some View {
        ZStack(alignment: .bottom) {
            TimelineGrid(store: session.trash, levelRaw: $levelRaw, selection: selection, allowsViewer: false, bottomInset: 130) {
                VStack(alignment: .leading, spacing: 6) {
                    Text("Trash").titleStyle(38)
                    Text("Items are deleted permanently after 30 days.").font(.subheadline).foregroundStyle(Tokens.textSecondary)
                    HStack(spacing: 10) {
                        Button("Restore all") { confirmRestoreAll = true }
                            .buttonStyle(GlassPillStyle())
                        Button("Empty Trash") { confirmEmpty = true }
                            .buttonStyle(GlassPillStyle(destructive: true))
                    }
                    .disabled(session.trash.totalCount == 0)
                    .padding(.top, 6)
                }
                .padding(.top, 12)
            }
            if selection.isSelecting {
                HStack(spacing: 12) {
                    Text("\(selection.count) selected").font(.headline).foregroundStyle(.white).tabular()
                    Spacer()
                    Button("Cancel") { selection.done() }.buttonStyle(GlassPillStyle())
                    Button("Delete") { confirmDelete = true }
                        .buttonStyle(GlassPillStyle(destructive: true))
                        .disabled(selection.count == 0)
                    Button("Restore") {
                        let ids = selection.idsArray
                        selection.done()
                        Task { await session.actions.restoreFromTrash(ids) }
                    }
                    .buttonStyle(GlassPillStyle(prominent: true))
                    .disabled(selection.count == 0)
                }
                .padding(.horizontal, 14).padding(.vertical, 8)
                .liquidGlass(in: Capsule(), interactive: false)
                .padding(.horizontal, 14).padding(.bottom, 12)
                .transition(.move(edge: .bottom).combined(with: .opacity))
            }
        }
        .animation(Motion.spring, value: selection.isSelecting)
        .background(AmbientBackground(intensity: 0.6))
        .toolbarBackground(.hidden, for: .navigationBar)
        .task { await session.trash.loadList() }
        .alert("Empty Trash?", isPresented: $confirmEmpty) {
            Button("Empty Trash", role: .destructive) { Task { await session.actions.emptyTrash() } }
            Button("Cancel", role: .cancel) {}
        } message: { Text("All \(session.trash.totalCount) items will be deleted permanently. This can't be undone.") }
        .alert("Restore all items?", isPresented: $confirmRestoreAll) {
            Button("Restore all") { Task { await session.actions.restoreAll() } }
            Button("Cancel", role: .cancel) {}
        }
        .alert("Delete permanently?", isPresented: $confirmDelete) {
            Button("Delete permanently", role: .destructive) {
                let ids = selection.idsArray
                selection.done()
                Task { await session.actions.deletePermanently(ids) }
            }
            Button("Cancel", role: .cancel) {}
        } message: { Text("\(selection.count) items will be removed from the server.") }
    }
}

struct GlassPillStyle: ButtonStyle {
    var destructive = false
    var prominent = false
    @Environment(Ambient.self) private var ambient
    @Environment(\.isEnabled) private var enabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.subheadline.weight(.bold))
            .foregroundStyle(prominent ? .black : (destructive ? Color(hex: 0xFF8A80) : .white))
            .padding(.horizontal, 16)
            .frame(minHeight: 44)
            .background { if prominent { Capsule().fill(ambient.accent) } }
            .glassCapsule(fill: prominent ? 0 : 0.12)
            .scaleEffect(configuration.isPressed ? 0.96 : 1)
            .opacity(enabled ? 1 : 0.45)
            .animation(Motion.snappy, value: configuration.isPressed)
    }
}

// ⌘A "select all in a section" target for the iPad keyboard shortcut.
struct SelectionModelKey: FocusedValueKey { typealias Value = SelectionModel }
extension FocusedValues {
    var selectionModel: SelectionModel? {
        get { self[SelectionModelKey.self] }
        set { self[SelectionModelKey.self] = newValue }
    }
}
