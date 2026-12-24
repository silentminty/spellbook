import SwiftUI

struct DaydreamView: View {
    @Environment(Session.self) private var session
    @Environment(Router.self) private var router
    @Environment(\.scenePhase) private var phase
    @State private var panel = false
    @State private var request: Request?
    @State private var disabledIDs: Set<String> = []
    @State private var openingMinute: Int?
    @State private var message: String?

    private struct Request: Equatable {
        var pick: PersonTimeline.Together?
        var pending: String?
    }

    let savedID: UUID?

    init(savedID: UUID? = nil) { self.savedID = savedID }

    private var saved: SavedDay? {
        guard let savedID else { return nil }
        return session.trips.days.first { $0.id == savedID }
    }

    private var photos: [Asset] {
        guard let savedID else { return store.photos }
        return session.savedDayPhotos[savedID] ?? []
    }

    private var people: [String] { savedID == nil ? store.pick.ids : saved?.people ?? [] }

    private var store: DaydreamStore { session.daydream }
    private var active: Bool {
        phase == .active && router.section == .home && router.paths[.home]?.last == (savedID.map(Route.savedDay) ?? .daydream)
            && router.viewer == nil && !router.showSearch
    }

    var body: some View {
        let ready = savedID == nil && active && store.isReady
        GeometryReader { geometry in
            let layout = DaydreamLayout(geometry)
            ZStack {
                if photos.isEmpty {
                    empty
                } else {
                    DaydreamStage(photos: photos, people: people, opening: opening, layout: layout,
                                  active: active, panel: $panel, openingMinute: $openingMinute) {
                        dock(people: session.people.named)
                    }
                    .id(photos.map(\.id) + people)
                }
                header(layout)
            }
            .foregroundStyle(.white)
            .frame(width: layout.size.width, height: layout.size.height)
            .offset(x: -layout.inset.leading, y: -layout.inset.top)
        }
        .background(Color(hex: 0x10142C).ignoresSafeArea())
        .toolbar(.hidden, for: .navigationBar)
        // The timeline can still change while the library is read, which leaves it one step behind.
        // Ask again after every change; it returns at once when nothing is missing.
        .task(id: [session.timeline.revision, session.library.revision]) { session.library.ensureLoaded() }
        .onChange(of: active) { _, visible in
            if !visible { request = nil }
        }
        .onChange(of: active && savedID != nil && saved == nil, initial: true) { _, missing in
            if missing { router.pop(in: .home) }
        }
        .task(id: active) {
            if active, !session.people.loaded { await session.people.ensureLoaded() }
        }
        .task(id: ready) {
            guard ready else { return }
            await store.ensureToday()
            guard !Task.isCancelled else { return }
            message = store.error
            while !Task.isCancelled {
                let now = Date()
                guard let next = Calendar.current.date(byAdding: .day, value: 1, to: DaydreamRules.dayStart(now)) else { return }
                do { try await Task.sleep(for: .seconds(next.timeIntervalSince(now))) } catch { return }
                await store.ensureToday()
                if !Task.isCancelled { message = store.error }
            }
        }
        .task(id: request) {
            guard savedID == nil, active, let request else { return }
            message = nil
            if let pick = request.pick { await store.select(pick) }
            else { await store.makeAnother() }
            guard !Task.isCancelled else { return }
            message = store.error
            self.request = nil
        }
    }

    private var opening: Int {
        let tileMinute = savedID == nil ? router.daydreamTileMinute : nil
        if let openingMinute = openingMinute ?? tileMinute {
            return photos.indices.min {
                abs(LocalClock.minuteOfDay(photos[$0].localDate) - openingMinute)
                    < abs(LocalClock.minuteOfDay(photos[$1].localDate) - openingMinute)
            } ?? 0
        }
        return DaydreamRules.closestIndex(in: photos, at: Date()) ?? 0
    }

    private var loadFailed: Bool {
        !store.isReady && session.library.state == .ready
            && (session.timeline.error != nil || session.timeline.buckets.contains { $0.failed })
    }

    private var empty: some View {
        VStack {
            Spacer()
            if savedID != nil {
                if saved == nil {
                    Text("This day is no longer saved.")
                } else if loadFailed || session.library.hasFreshCompleteTimeline {
                    Text("No photos available for this day")
                    Button("Try again") { session.library.ensureLoaded() }.frame(minHeight: 44)
                } else {
                    ProgressView("Loading saved day…").tint(.white)
                }
                Spacer()
            } else {
                if store.isMaking || (!store.isReady && !loadFailed) {
                    ProgressView("Making a day…").tint(.white)
                } else {
                    Text(store.error ?? session.timeline.error ?? store.spellAvailability?.reason ?? "No photos for this day")
                        .multilineTextAlignment(.center)
                    Button("Try again") {
                        if store.isReady { request = Request() }
                        else { session.library.ensureLoaded() }
                    }
                    .frame(minHeight: 44)
                }
                Spacer()
                if !store.pick.isEmpty && store.isReady {
                    Button("Everyone") { request = Request(pick: .init()) }
                        .frame(minHeight: 44)
                        .disabled(store.isMaking)
                }
            }
            BackOrb().frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(.top, 76)
        .padding(.bottom, 42)
        .padding(.horizontal, 16)
    }

    private var heading: some View {
        VStack(alignment: .leading, spacing: 1) {
            Text(saved?.name ?? "Daydream").font(.headline.weight(.heavy))
                .lineLimit(2).accessibilityAddTraits(.isHeader)
            if let saved {
                Text("Saved \(saved.savedAt.formatted(.dateTime.weekday(.wide).month(.wide).day()))")
            } else {
                Text(Date(), format: .dateTime.weekday(.wide).month(.wide).day())
            }
        }
        .font(.footnote.weight(.semibold))
        .shadow(radius: 8)
    }

    private var controls: some View {
        let bookmark = savedID == nil ? session.trips.bookmarked(store.photoIDs, pick: store.pick) : saved
        return HStack(spacing: 8) {
            if savedID == nil && !photos.isEmpty {
                GlassIconButton(systemName: "arrow.clockwise", label: "Make another day") {
                    Haptics.tick()
                    panel = false
                    request = Request()
                }
                .disabled(store.isMaking || !store.isReady)
                .overlay { if store.isMaking { ProgressView().tint(.white) } }
            }
            if bookmark != nil || !photos.isEmpty {
                GlassIconButton(systemName: bookmark == nil ? "bookmark" : "bookmark.fill",
                                label: bookmark == nil ? "Save this day" : "Remove from saved days") {
                    toggleBookmark(bookmark)
                }
                .disabled(savedID == nil && (store.isMaking || !store.isReady))
            }
            if savedID == nil && !session.trips.days.isEmpty {
                GlassIconButton(systemName: "books.vertical", label: "Saved days") {
                    panel = false
                    router.push(.savedDays)
                }
            }
        }
    }

    private func toggleBookmark(_ bookmark: SavedDay?) {
        panel = false
        do {
            if let bookmark {
                try session.trips.removeDay(bookmark.id)
                message = "Removed from saved days"
            } else if savedID == nil {
                try session.trips.saveDay(SavedDay(people: store.pick.ids, only: store.pick.only,
                                                   photoIDs: store.photoIDs))
                message = "Saved"
            }
            Haptics.tick()
        } catch {
            message = "Couldn’t change saved days. Try again."
        }
    }

    private func header(_ layout: DaydreamLayout) -> some View {
        VStack(spacing: 6) {
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 8) {
                    heading.fixedSize(horizontal: true, vertical: false)
                    Spacer(minLength: 0)
                    controls
                }
                VStack(alignment: .trailing, spacing: 4) {
                    controls
                    heading.frame(maxWidth: .infinity, alignment: .leading)
                }
            }
            if let message, !photos.isEmpty {
                Text(message).font(.subheadline.weight(.semibold)).padding(10)
                    .background(.black.opacity(0.7), in: RoundedRectangle(cornerRadius: 16))
                    .task(id: message) {
                        AccessibilityNotification.Announcement(message).post()
                        let brief = message == "Saved" || message == "Removed from saved days"
                        try? await Task.sleep(for: .seconds(brief ? 1.5 : 5))
                        if !Task.isCancelled { self.message = nil }
                    }
            }
            Spacer()
        }
        .padding(.top, layout.inset.top + 8)
        .padding(.horizontal, 20)
        .padding(.leading, layout.inset.leading)
        .padding(.trailing, layout.inset.trailing)
    }

    private func dock(people: [PersonInfo]) -> some View {
        VStack(spacing: 8) {
            if let saved {
                Text(saved.caption(people))
                    .font(.subheadline.weight(.semibold)).foregroundStyle(.black)
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, 14).frame(minHeight: 44)
                    .background(.white, in: Capsule())
                    .padding(.horizontal, 76)
            } else if panel {
                AtlasPeoplePanel(people: people, pick: store.pick, pendingPerson: request?.pending,
                                 toggle: toggle, setOnly: setOnly, disabledIDs: disabledIDs)
                    .frame(maxWidth: 480)
                    .padding(.horizontal, 12)
                    .disabled(store.isMaking || !store.isReady)
                    .task(id: store.pick) { await updateAvailability(people) }
            }
            if savedID == nil && (!people.isEmpty || !store.pick.isEmpty) {
                AtlasPeopleButton(people: people, pick: store.pick, expanded: panel, action: {
                    if people.isEmpty {
                        request = Request(pick: .init())
                    } else {
                        panel.toggle()
                    }
                    Haptics.tick()
                }, showsOnly: true)
                .accessibilityHint(people.isEmpty ? "Resets the day to everyone" : panel ? "Closes people filter" : "Opens people filter")
                .padding(.horizontal, 76)
            }
        }
    }

    private func updateAvailability(_ people: [PersonInfo]) async {
        let pick = store.pick
        var disabled = Set(people.filter { (1...2).contains($0.assetCount) }.map(\.id))
        disabledIDs = disabled.subtracting(pick.ids)
        guard let anchor = pick.ids.first,
              let entries = session.people.savedTimeline(for: anchor, maxAge: 86_400),
              let cameraIDs = await session.cameraPhotos?.cachedIDs() else { return }
        let additions = await Self.additions(pick, entries: entries, cameraIDs: cameraIDs)
        guard !Task.isCancelled else { return }
        disabled.formUnion(people.map(\.id).filter { !additions.contains($0) })
        disabledIDs = disabled.subtracting(pick.ids)
    }

    @concurrent nonisolated private static func additions(
        _ pick: PersonTimeline.Together, entries: [PersonAsset], cameraIDs: Set<String>
    ) async -> Set<String> {
        DaydreamTrack.additions(to: pick, entries: entries, cameraIDs: cameraIDs)
    }

    private func toggle(_ id: String) {
        var pick = store.pick
        if pick.ids.contains(id) {
            pick.ids.removeAll { $0 == id }
            if pick.isEmpty { pick.only = false }
        } else {
            pick.ids.append(id)
        }
        request = Request(pick: pick, pending: id)
    }

    private func setOnly(_ only: Bool) {
        var pick = store.pick
        guard pick.only != only else { return }
        pick.only = only
        request = Request(pick: pick)
    }
}
