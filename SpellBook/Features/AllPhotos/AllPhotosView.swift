import SwiftUI

/// 5.8 All photos — Years / Months / Days with pinch zoom, scrubber and Select.
struct AllPhotosView: View {
    @Environment(Session.self) private var session
    @Environment(Router.self) private var router
    @AppStorage(ZoomLevel.storageKey) private var levelRaw = ZoomLevel.months.rawValue
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var selection = SelectionModel()
    @State private var jump: JumpOpen?
    @Environment(\.stackSection) private var stackSection
    @Environment(\.inSearchStack) private var inSearchStack
    @Environment(\.horizontalSizeClass) private var hSize
    @Environment(\.scenePhase) private var scenePhase
    /// An All photos page opened on top of another page.
    /// The bottom bar hides on pushed pages, so this draws its own orbs.
    var pushed = false

    /// Whether this is the All photos on screen. A visited section stays alive under the others, so only the
    /// one on screen should act on the router's All photos requests.
    private var isActive: Bool {
        guard router.showSearch == inSearchStack else { return false }
        if inSearchStack { return router.searchPath.last == .allPhotos }
        return Self.isOnScreen(
            stackSection: stackSection, current: router.section,
            path: stackSection.flatMap { router.paths[$0] } ?? [], pushed: pushed)
    }

    /// An All photos in `stackSection`'s stack is on screen when that section is current and it is the top page:
    /// the stack's root when not pushed, the last route when pushed. Outside a known stack it always counts.
    static func isOnScreen(stackSection: AppSection?, current: AppSection, path: [Route], pushed: Bool) -> Bool {
        guard let stackSection else { return true }
        guard current == stackSection else { return false }
        return pushed ? path.last == .allPhotos : path.isEmpty
    }

    /// What the jump list was opened with.
    private struct JumpOpen {
        let list: JumpList
        let current: Int?
    }

    private var store: TimelineStore { session.timeline }

    private var grid: some View {
        // No header bar: the grid and its scrubber take the full height, and the select-mode controls (share, delete,
        // done) float over the photos at the top right. There is no Select pill at rest: a long press on a photo (or
        // VoiceOver's "Select" action) starts select mode.
        LibraryGrid(
            levelRaw: $levelRaw, selection: selection, bottomInset: 130, isActive: isActive,
            onOpenJumpList: openJumpList
        )
        .overlay(alignment: .topTrailing) {
            if selection.isSelecting {
                SelectionActions(selection: selection)
                    .padding(.top, 4).padding(.trailing, 20)
                    .transition(.opacity.combined(with: .scale(scale: 0.9, anchor: .topTrailing)))
            }
        }
    }

    var body: some View {
        ZStack(alignment: .bottom) {
            grid
                .overlay(alignment: .bottom) { if pushed { pushedBar } }
                .accessibilityHidden(jump != nil)
            if let jump {
                JumpListView(
                    list: jump.list, colors: session.palettes.colors, today: LocalClock.monthKey(SpellDeckView.today()),
                    current: jump.current, bottomInset: 130,
                    onJump: land,
                    onYears: {
                        levelRaw = ZoomLevel.years.rawValue; closeJumpList()
                    }, onClose: closeJumpList
                )
                .transition(reduceMotion ? .opacity : .scale(scale: 0.96).combined(with: .opacity))
                .zIndex(1)
            }
        }
        .animation(Motion.spring, value: selection.isSelecting)
        .onChange(of: store.revision, initial: true) { session.palettes.refresh(store.buckets) }
        .onChange(of: isActive) {
            if !isActive { jump = nil }
        }
        .onDisappear { jump = nil }
        // Photos taken or uploaded while the page is open. Home does the same for itself.
        .task(id: isActive && scenePhase == .active) {
            guard isActive, scenePhase == .active else { return }
            while true {
                do { try await Task.sleep(for: .seconds(60)) } catch { return }
                await session.refreshPhotos()
            }
        }
        .toolbar(.hidden, for: .navigationBar)
        .background(AmbientBackground())
        .focusedSceneValue(\.selectionModel, selection)
        .assetInspector()
        .onKeyPress(.escape) {
            if jump != nil { closeJumpList(); return .handled }
            if selection.isSelecting { selection.done(); return .handled }
            return .ignored
        }
    }

    /// Back leading (the page underneath's icon); Jump (and Search on iPhone) trailing, like the All photos bar.
    private var pushedBar: some View {
        HStack(spacing: 10) {
            BackOrb()
            Spacer(minLength: 0)
            JumpOrb { router.allPhotosJumpRequest &+= 1 }
            if hSize != .regular && !inSearchStack { SearchOrb { router.openSearch() } }
        }
        .padding(.horizontal, 12).padding(.bottom, 6)
    }

    /// Opens the jump list over the grid. `topBucketID` is the month at the top of the grid.
    private func openJumpList(_ topBucketID: String?) {
        guard jump == nil else { return }
        let counts = Dictionary(
            store.shownBuckets.map { (LocalClock.monthKey($0.date), $0.shownCount) }, uniquingKeysWith: +)
        let list = JumpList(counts: counts)
        guard !list.isEmpty else { return }
        let current = topBucketID.flatMap { store.bucket($0) }.map { LocalClock.monthKey($0.date) }
        withAnimation(reduceMotion ? Motion.fade : Motion.spring) { jump = JumpOpen(list: list, current: current) }
    }

    private func closeJumpList() {
        withAnimation(reduceMotion ? Motion.fade : Motion.snappy) { jump = nil }
    }

    /// Closes the list and has the grid scroll to the month, in Months.
    private func land(_ key: Int) {
        Haptics.tap()
        router.allPhotosMonth = LocalClock.date(year: key / 100, month: key % 100)
        closeJumpList()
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
            TimelineGrid(
                store: session.trash, levelRaw: $levelRaw, selection: selection, allowsViewer: false, bottomInset: 130
            ) {
                VStack(alignment: .leading, spacing: 6) {
                    Text("Trash").titleStyle(56)
                    Text("Items are deleted permanently after 30 days.").font(.subheadline).foregroundStyle(
                        Tokens.textSecondary)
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
        // Trash is always pushed. Keep the system Back button, including during selection.
        .toolbar(.visible, for: .navigationBar)
        .toolbarBackground(.hidden, for: .navigationBar)
        .task { await session.trash.loadList() }
        .alert("Empty Trash?", isPresented: $confirmEmpty) {
            Button("Empty Trash", role: .destructive) { Task { await session.actions.emptyTrash() } }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("All \(session.trash.totalCount) items will be deleted permanently. This can't be undone.")
        }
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
        } message: {
            Text("\(selection.count) items will be removed from the server.")
        }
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
