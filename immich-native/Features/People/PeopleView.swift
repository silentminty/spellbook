import SwiftUI

/// The People section and the page pushed by the People over time spell.
struct PeopleView: View {
    var initialPerson: String? = nil
    var pushed = false

    @Environment(Session.self) private var session
    @Environment(Router.self) private var router
    @Environment(\.stackSection) private var stackSection
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var selection: String?
    @State private var recentIDs: [String] = []
    @State private var showingAll = false
    /// "Only with": the other person whose shared photos the page is limited to.
    @State private var together = PersonTimeline.Together()
    /// The ruler shows the current year's months instead of the years.
    @State private var rulerMonths = false
    @State private var content: Content?
    @State private var failedRequest: LoadRequest?
    @State private var retry = 0
    @State private var pickIndex = 0
    /// A month (yyyymm) the ruler moved to that has no picks (only videos): its newest item shows instead.
    @State private var heldMonth: Int?
    @State private var playing = false
    @State private var fadeDuration = 0.3
    @State private var share = ShareFlow()

    private struct LoadRequest: Equatable, Sendable {
        let personID: String
        let removedIDs: Set<String>
        let retry: Int
    }

    private nonisolated struct Content: Sendable {
        let request: LoadRequest
        /// Every photo of the person; the row of people they are most often with comes from this.
        let all: PersonTimeline
        let together: PersonTimeline.Together
        /// What the page shows: `all`, limited by `together`.
        let timeline: PersonTimeline
        let viewerAssets: [Asset]

        init(request: LoadRequest, all: PersonTimeline, together: PersonTimeline.Together) {
            self.request = request
            self.all = all
            self.together = together
            timeline = all.together(together)
            viewerAssets = timeline.assets.map(\.asset)
        }
    }

    var body: some View {
        let named = session.people.named
        let focus = pushed ? (selection ?? initialPerson) : (router.peopleFocus ?? selection)
        let person = named.first { $0.id == focus } ?? named.first
        let request = person.map { LoadRequest(personID: $0.id, removedIDs: session.actions.removedIDs, retry: retry) }
        let current = content?.request == request ? content : nil
        let timeline = current?.timeline
        let otherNames = together.ids.map { id in named.first { $0.id == id }?.displayName ?? "Unnamed" }
        let who = person.map { PeopleNames.with($0.displayName, otherNames, only: together.only) }
        GeometryReader { geo in
            let isPad = UIDevice.current.userInterfaceIdiom == .pad
            let dialSpace = !isPad && !pushed ? DialStyle.height + 6 : 0
            let height = geo.size.height + geo.safeAreaInsets.top
            let available = height - dialSpace
            // The photo and the ruler fill the first screen (above the bottom bar); the people they're with
            // are below, reached by scrolling.
            let rulerHeight = DialStyle.height + 10
            let bottomBarHeight = DialStyle.height + 12
            let photoHeight = max(260, available - geo.safeAreaInsets.bottom - bottomBarHeight - rulerHeight)

            ScrollView {
                VStack(spacing: 10) {
                    portrait(person: person, title: who, request: request, timeline: timeline)
                        .frame(height: photoHeight)
                        .overlay(alignment: .top) {
                            if !named.isEmpty {
                                recents(named, current: person?.id)
                                    .padding(.top, geo.safeAreaInsets.top + 6)
                            }
                        }
                    if let person, let timeline, !timeline.picks.isEmpty {
                        yearRuler(person: person, timeline: timeline)
                    }
                    if let person, let current, !current.all.partners.isEmpty {
                        companions(person: person, all: current.all, named: named, otherNames: otherNames)
                    }
                }
                .padding(.bottom, 10)
            }
            .scrollIndicators(.hidden)
            .ignoresSafeArea(.container, edges: .top)
            .safeAreaInset(edge: .bottom, spacing: 0) {
                bottomBar(person: person, who: who, timeline: timeline)
                    .padding(.bottom, dialSpace)
            }
        }
        .background { AmbientBackground() }
        .toolbar(.hidden, for: .navigationBar)
        .navigationTransition(reduceMotion ? AnyNavigationTransition(.crossFade) : AnyNavigationTransition(.automatic))
        .sheet(isPresented: $showingAll) {
            PeopleDirectory(people: named, selectedID: person?.id, select: select)
        }
        .shareFlow(share)
        .alert("Couldn't share", isPresented: Binding(get: { share.error != nil }, set: { if !$0 { share.error = nil } })) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(share.error ?? "")
        }
        .task {
            acceptFocus()
            await session.people.ensureLoaded()
        }
        .task(id: request) {
            guard let request else { return }
            await load(request)
        }
        .task(id: together) { await applyTogether() }
        .task(id: playing) {
            guard playing, let timeline else { return }
            await play(timeline)
        }
        .task(id: currentPick(in: timeline)?.id) {
            guard let timeline, heldMonth == nil else { return }
            let neighbors = [timeline.picks[safe: pickIndex + 1]?.id, timeline.picks[safe: pickIndex - 1]?.id]
            session.pipeline.prefetch(neighbors.compactMap { $0 }, .preview)
        }
        .onChange(of: router.peopleFocus) { acceptFocus() }
        .onChange(of: isActivePage ? person?.id : nil, initial: true) { _, id in
            playing = false
            guard let id else { return }
            session.people.recents.recordOpen(id)
            recentIDs = session.people.recents.ids
        }
        .onDisappear { playing = false }
    }

    private var isActivePage: Bool {
        let section = stackSection ?? router.section
        guard router.section == section else { return false }
        let route = router.paths[section]?.last
        return pushed ? route == .people(initialPerson) : route == nil
    }

    private func acceptFocus() {
        guard isActivePage, let id = router.peopleFocus else { return }
        router.peopleFocus = nil
        select(id)
    }

    private func select(_ id: String) {
        playing = false
        showingAll = false
        if selection != id || !together.isEmpty {
            together = .init()
            rulerMonths = false
        }
        if content?.request.personID == id, let timeline = content?.timeline {
            move(to: max(0, timeline.picks.count - 1))
        }
        selection = id
    }

    private func load(_ request: LoadRequest) async {
        playing = false
        do {
            // Show the page from what's known first: on servers that don't embed face boxes, filling
            // them in takes one request per photo, which can take a while for someone in thousands.
            let known = try await session.people.knownTimelineAssets(for: request.personID)
            try Task.checkCancellation()
            try await apply(known, for: request)
            let complete = try await session.people.timelineAssets(for: request.personID)
            try Task.checkCancellation()
            if zip(known, complete).contains(where: { $0.faceBox != $1.faceBox }) || known.count != complete.count {
                try await apply(complete, for: request)
            }
        } catch {
            if !Task.isCancelled && content?.request != request { failedRequest = request }
        }
    }

    private func apply(_ assets: [PersonAsset], for request: LoadRequest) async throws {
        let filter = together
        let built = await Task.detached(priority: .userInitiated) {
            let visible = assets.filter { !request.removedIDs.contains($0.id) }
            return Content(request: request, all: PersonTimeline(assets: visible), together: filter)
        }.value
        try Task.checkCancellation()
        install(built)
        if together != filter { await applyTogether() }
    }

    private func toggleTogether(_ id: String) {
        playing = false
        if let index = together.ids.firstIndex(of: id) {
            together.ids.remove(at: index)
        } else {
            together.ids.append(id)
        }
        if together.isEmpty { together.only = false }
    }

    /// Rebuilds the shown timeline after "only with" changes.
    private func applyTogether() async {
        guard let content, content.together != together else { return }
        let filter = together
        let built = await Task.detached(priority: .userInitiated) {
            Content(request: content.request, all: content.all, together: filter)
        }.value
        guard !Task.isCancelled, together == filter, self.content?.request == built.request else { return }
        install(built)
    }

    private func install(_ built: Content) {
        // Keep the pick on screen; if it's not in the new picks, stay at that point in time.
        let samePerson = content?.request.personID == built.request.personID
        let previous = samePerson ? currentPhoto(in: content?.timeline) : nil
        let picks = built.timeline.picks
        pickIndex = previous.flatMap { old in
            picks.firstIndex { $0.id == old.id } ?? picks.firstIndex { $0.photo.asset.localDate >= old.asset.localDate }
        } ?? max(0, picks.count - 1)
        if !samePerson || content?.together != built.together { heldMonth = nil }
        playing = false   // Play steps through one set of picks; a new set ends it.
        failedRequest = nil
        session.remember(built.viewerAssets)
        content = built
    }

    private func currentPick(in timeline: PersonTimeline?) -> PersonTimeline.Pick? {
        heldMonth == nil ? timeline?.picks[safe: pickIndex] : nil
    }

    private func currentPhoto(in timeline: PersonTimeline?) -> PersonAsset? {
        guard let timeline else { return nil }
        if let heldMonth {
            return timeline.years.first { $0.id == heldMonth / 100 }?.months.first { $0.id == heldMonth }?.assets.last
        }
        return currentPick(in: timeline)?.photo ?? timeline.assets.last
    }

    private func move(to index: Int, duringPlay: Bool = false) {
        fadeDuration = duringPlay ? 0.7 : 0.3
        heldMonth = nil
        pickIndex = index
    }

    private func step(_ direction: Int, in timeline: PersonTimeline) {
        playing = false
        let next: Int?
        if let heldMonth {
            next = direction > 0
                ? timeline.picks.firstIndex { Self.monthKey($0) > heldMonth }
                : timeline.picks.lastIndex { Self.monthKey($0) < heldMonth }
        } else {
            next = pickIndex + direction
        }
        guard let next, timeline.picks.indices.contains(next) else { return }
        move(to: next)
    }

    /// The picks Play steps through: all of them, or only the shown year's while the ruler shows months.
    private func playRange(in timeline: PersonTimeline) -> ClosedRange<Int>? {
        guard let last = timeline.picks.indices.last else { return nil }
        guard rulerMonths, let year = currentPhoto(in: timeline).map({ LocalClock.year($0.asset.localDate) }) else {
            return 0...last
        }
        guard let first = timeline.picks.firstIndex(where: { Self.monthKey($0) / 100 == year }),
              let end = timeline.picks.lastIndex(where: { Self.monthKey($0) / 100 == year }) else { return nil }
        return first...end
    }

    private func play(_ timeline: PersonTimeline) async {
        guard let range = playRange(in: timeline) else { playing = false; return }
        if let heldMonth {
            let next = timeline.picks.indices.first { range.contains($0) && Self.monthKey(timeline.picks[$0]) > heldMonth }
            move(to: next ?? range.lowerBound, duringPlay: true)
        } else if pickIndex >= range.upperBound || pickIndex < range.lowerBound {
            move(to: range.lowerBound, duringPlay: true)
        }
        let last = range.upperBound
        while pickIndex < last {
            do { try await Task.sleep(for: .milliseconds(1500)) } catch { return }
            guard playing, !Task.isCancelled else { return }
            move(to: pickIndex + 1, duringPlay: true)
        }
        playing = false
    }

    @ViewBuilder
    private func portrait(person: PersonInfo?, title: String?, request: LoadRequest?,
                          timeline: PersonTimeline?) -> some View {
        if let person {
            if let photo = currentPhoto(in: timeline), let timeline {
                let favorite = currentPick(in: timeline)?.reason == .favorite
                PeoplePortrait(person: person, title: title ?? person.displayName, photo: photo, favorite: favorite,
                               adjustable: timeline.picks.count > 1,
                               fade: reduceMotion ? nil : .easeInOut(duration: fadeDuration),
                               stop: { playing = false },
                               open: { open(photo) },
                               step: { step($0, in: timeline) })
            } else if timeline != nil {
                portraitMessage("No photos of \(person.displayName)")
            } else if failedRequest == request {
                portraitMessage("Couldn't load photos of \(person.displayName)") { retry += 1 }
            } else {
                PeoplePortraitLoading(person: person).id(person.id)
            }
        } else if session.people.isLoading || (!session.people.loaded && session.people.error == nil) {
            ProgressView().frame(maxWidth: .infinity, maxHeight: .infinity)
                .accessibilityLabel("Loading people")
        } else if session.people.error != nil {
            portraitMessage("Couldn't load people") { Task { await session.people.load() } }
        } else {
            portraitMessage("No named people")
        }
    }

    private func portraitMessage(_ message: String, retry: (() -> Void)? = nil) -> some View {
        VStack(spacing: 12) {
            Text(message).font(.headline).foregroundStyle(Tokens.textSecondary)
            if let retry { Button("Try again", action: retry).buttonStyle(GlassPillStyle()) }
        }
        .multilineTextAlignment(.center)
        .padding(24)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func recents(_ named: [PersonInfo], current: String?) -> some View {
        let recent = PeopleRecents.row(named: named, recentIDs: recentIDs)
        return HStack(spacing: 4) {
            ForEach(recent) { person in
                let selected = person.id == current
                Button {
                    Haptics.tick()
                    select(person.id)
                } label: {
                    PersonAvatar(personId: person.id, size: Tokens.tapTarget)
                        .overlay { Circle().strokeBorder(.white.opacity(selected ? 1 : 0.3), lineWidth: selected ? 2 : 1) }
                }
                .buttonStyle(.plain)
                .accessibilityLabel(person.displayName)
                .accessibilityAddTraits(selected ? .isSelected : [])
            }
            Button {
                playing = false
                showingAll = true
            } label: {
                Text("All \(named.count.formatted())")
                    .font(.subheadline.weight(.semibold))
                    .padding(.horizontal, 9)
                    .minimumScaleFactor(0.65)
                    .lineLimit(1)
                    .frame(minWidth: Tokens.tapTarget, minHeight: Tokens.tapTarget)
                    .barGlass(Capsule())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("All \(named.count.formatted()) named people")
        }
        .padding(.horizontal, 6)
        .foregroundStyle(.white)
        .frame(maxWidth: .infinity)
        .gesture(PeopleTouchDown { playing = false })
    }

    private static func monthKey(_ pick: PersonTimeline.Pick) -> Int {
        LocalClock.monthKey(pick.photo.asset.localDate)
    }

    /// One tick per year; tapping the current year opens it into its months (a chip at the start goes back).
    private func yearRuler(person: PersonInfo, timeline: PersonTimeline) -> some View {
        let photoMonth = currentPhoto(in: timeline).map { LocalClock.monthKey($0.asset.localDate) }
        let year = photoMonth.map { $0 / 100 }
        let showMonths = rulerMonths && year != nil
        let target = showMonths ? photoMonth : year
        return HStack(spacing: 8) {
            orb(playing ? "pause.fill" : "play.fill",
                label: playing ? "Pause" : showMonths && year != nil
                    ? "Play \(person.displayName) in \(String(year ?? 0))" : "Play \(person.displayName) over the years") {
                playing.toggle()
            }
            ScrollViewReader { scroll in
                ScrollView(.horizontal) {
                    HStack(spacing: 2) {
                        if showMonths, let year {
                            yearsChip(year)
                            ForEach(timeline.monthSlots(in: year), id: \.key) { slot in
                                monthTick(key: slot.key, month: slot.month, current: slot.key == photoMonth) {
                                    show(month: slot.key, in: timeline)
                                }
                                .id(slot.key)
                            }
                        } else {
                            ForEach(timeline.years) { tick in
                                yearTick(tick, current: tick.id == year) {
                                    playing = false
                                    Haptics.tick()
                                    if tick.id == year {
                                        setRulerMonths(true)
                                    } else if let first = timeline.picks.firstIndex(where: { Self.monthKey($0) / 100 == tick.id }) {
                                        move(to: first)
                                    } else if let last = tick.months.last {
                                        fadeDuration = 0.3
                                        heldMonth = last.id
                                    }
                                }
                                .id(tick.id)
                            }
                        }
                    }
                    .transition(.opacity)
                    .id(showMonths)
                }
                .scrollIndicators(.hidden)
                .defaultScrollAnchor(.trailing)
                .gesture(PeopleTouchDown { playing = false })
                .onScrollPhaseChange { _, phase in
                    if phase == .tracking || phase == .interacting { playing = false }
                }
                .onChange(of: target, initial: true) { old, new in
                    guard let new else { return }
                    let animate = !reduceMotion && old != new && (old ?? 0 > 9999) == (new > 9999)
                    withAnimation(animate ? .easeInOut(duration: 0.25) : nil) {
                        scroll.scrollTo(new, anchor: .center)
                    }
                }
            }
        }
        .padding(.horizontal, 12)
    }

    private func setRulerMonths(_ on: Bool) {
        withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.25)) { rulerMonths = on }
    }

    private func show(month key: Int, in timeline: PersonTimeline) {
        playing = false
        Haptics.tick()
        if let first = timeline.picks.firstIndex(where: { Self.monthKey($0) == key }) {
            move(to: first)
        } else {
            fadeDuration = 0.3
            heldMonth = key
        }
    }

    private func yearsChip(_ year: Int) -> some View {
        Button {
            Haptics.tick()
            setRulerMonths(false)
        } label: {
            HStack(spacing: 3) {
                Image(systemName: "chevron.left").font(.caption2.weight(.bold))
                Text(String(format: "’%02d", year % 100)).font(.caption.weight(.bold))
            }
            .foregroundStyle(.white)
            .padding(.horizontal, 10)
            .frame(minWidth: Tokens.tapTarget, minHeight: 34)
            .barGlass(Capsule())
            .frame(minHeight: Tokens.tapTarget)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .padding(.trailing, 4)
        .accessibilityLabel("All years")
        .accessibilityHint("Shows the years again")
    }

    private func yearTick(_ year: PersonTimeline.Year, current: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            rulerTick(top: String(format: "’%02d", year.id % 100), count: year.count.formatted(), current: current)
        }
        .buttonStyle(.plain)
        .accessibilityLabel("\(String(year.id)), \(SpellSubtitle.photoCount(year.count))")
        .accessibilityHint(current ? "Shows its months" : "")
        .accessibilityAddTraits(current ? .isSelected : [])
    }

    private func monthTick(key: Int, month: PersonTimeline.Month?, current: Bool,
                           action: @escaping () -> Void) -> some View {
        let date = LocalClock.date(year: key / 100, month: key % 100)
        return Button(action: action) {
            rulerTick(top: LocalClock.string(date, .monthShort), count: month.map { $0.assets.count.formatted() } ?? " ",
                      current: current)
                .opacity(month == nil ? 0.35 : 1)
        }
        .buttonStyle(.plain)
        .disabled(month == nil)
        .accessibilityLabel("\(LocalClock.string(date, .monthLongYear)), \(SpellSubtitle.photoCount(month?.assets.count ?? 0))")
        .accessibilityAddTraits(current ? .isSelected : [])
    }

    private func rulerTick(top: String, count: String, current: Bool) -> some View {
        VStack(spacing: 3) {
            Text(top).font(.caption.weight(current ? .bold : .medium))
            Capsule()
                .fill(current ? Color.white : Tokens.textSecondary)
                .frame(width: current ? 2 : 1, height: current ? 17 : 9)
                .frame(height: 17, alignment: .bottom)
            Text(count).font(.caption2).monospacedDigit()
        }
        .foregroundStyle(current ? Color.white : Tokens.textSecondary)
        .frame(minWidth: Tokens.tapTarget, minHeight: Tokens.tapTarget)
        .contentShape(Rectangle())
    }

    /// "Most often with · 37" (or "With Leo & Nana"), the With · Only switch once someone is picked, and the faces.
    private func companions(person: PersonInfo, all: PersonTimeline, named: [PersonInfo], otherNames: [String]) -> some View {
        VStack(spacing: 8) {
            HStack(alignment: .center, spacing: 10) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(together.isEmpty ? "Photographed with · \(all.partners.count.formatted())"
                                          : (together.only ? "Only " : "With ") + PeopleNames.joined(otherNames))
                        .capsLabel()
                        .lineLimit(1)
                        .accessibilityAddTraits(.isHeader)
                    Text(together.isEmpty ? "Tap faces to see photos together"
                                          : together.only ? "Just them, no one else named" : "Others can be in them too")
                        .font(.caption).foregroundStyle(Tokens.textSecondary)
                        .lineLimit(1)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                if !together.isEmpty {
                    withOnlySwitch
                        .transition(.opacity)
                }
            }
            .padding(.horizontal, 16)
            PeopleHalo(owner: person, partners: all.partners, people: named, picked: together.ids,
                       toggle: toggleTogether, open: select)
        }
        .padding(.top, 18)
        .animation(reduceMotion ? nil : .easeInOut(duration: 0.2), value: together)
    }

    private var withOnlySwitch: some View {
        HStack(spacing: 2) {
            ForEach([false, true], id: \.self) { only in
                let on = together.only == only
                Button {
                    Haptics.tick()
                    playing = false
                    together.only = only
                } label: {
                    Text(only ? "Only" : "With")
                        .font(.footnote.weight(.bold))
                        .foregroundStyle(on ? Color.black : Color.white)
                        .frame(minWidth: 58, minHeight: 34)
                        .background { Capsule().fill(on ? Color.white : Color.clear) }
                        .contentShape(Capsule())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(only ? "Only them" : "With them")
                .accessibilityHint(only ? "Photos of just these people" : "Photos that include them, others too")
                .accessibilityAddTraits(on ? .isSelected : [])
            }
        }
        .padding(3)
        .frame(minHeight: Tokens.tapTarget)
        .barGlass(Capsule())
    }

    private func bottomBar(person: PersonInfo?, who: String?, timeline: PersonTimeline?) -> some View {
        let photo = currentPhoto(in: timeline)
        return HStack(spacing: 8) {
            if pushed {
                BackOrb()
            } else {
                HomeOrb { router.go(.home) }
            }
            Spacer(minLength: 0)
            if let person, let photo,
               let year = timeline?.years.first(where: { $0.id == LocalClock.year(photo.asset.localDate) }) {
                let monthKey = LocalClock.monthKey(photo.asset.localDate)
                // With the ruler on months, the pill names the month too ("in Jul 2024 · 23").
                let month = rulerMonths ? year.months.first { $0.id == monthKey } : nil
                let when = month.map { _ in LocalClock.string(photo.asset.localDate, .monthYear) } ?? String(year.id)
                let count = month?.assets.count ?? year.count
                Button {
                    playing = false
                    Haptics.tick()
                    router.push(.personYear(personId: person.id, year: year.id, month: monthKey % 100, with: together))
                } label: {
                    HStack(spacing: 5) {
                        Text("\(who ?? person.displayName) in \(when) · \(count.formatted())")
                            .lineLimit(1).minimumScaleFactor(0.7)
                        Image(systemName: "chevron.right").font(.caption2.weight(.bold))
                    }
                }
                .buttonStyle(GlassPillStyle())
                .accessibilityHint(month == nil ? "Opens the photos from this year" : "Opens the photos from this year at this month")
            }
            Spacer(minLength: 0)
            orb("square.and.arrow.up", label: photo?.asset.isImage == false ? "Share video" : "Share photo") {
                playing = false
                if let photo { share.share([photo.id], client: session.client) }
            }
            .disabled(photo == nil || share.preparing)
            .opacity(photo == nil ? 0.45 : 1)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 6)
    }

    private func orb(_ symbol: String, label: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 17, weight: .semibold))
                .foregroundStyle(.white)
                .frame(width: DialStyle.height, height: DialStyle.height)
                .barGlass(Circle())
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
    }

    private func open(_ photo: PersonAsset) {
        playing = false
        guard let content else { return }
        let source = photo.faceBox.map { ViewerSource.face(personId: content.request.personID, rect: $0) } ?? .grid
        router.openViewer(photo.asset, in: content.viewerAssets, source: source)
    }
}

private struct PeopleDirectory: View {
    let people: [PersonInfo]
    let selectedID: String?
    let select: (String) -> Void

    @Environment(\.dismiss) private var dismiss
    @Environment(Session.self) private var session
    @State private var ranked: [PersonInfo]?
    @State private var query = ""

    var body: some View {
        let search = query.trimmingCharacters(in: .whitespacesAndNewlines)
        let source = ranked ?? people
        let results = search.isEmpty ? source : source.filter { $0.name.localizedStandardContains(search) }
        NavigationStack {
            ScrollView {
                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: 4), spacing: 18) {
                    ForEach(results) { person in
                        Button {
                            Haptics.tick()
                            select(person.id)
                        } label: {
                            VStack(spacing: 4) {
                                PersonAvatar(personId: person.id, size: 56)
                                    .overlay {
                                        if person.id == selectedID { Circle().strokeBorder(.white, lineWidth: 2) }
                                    }
                                Text(person.displayName).font(.caption.weight(.semibold)).lineLimit(1)
                                Text(person.assetCount.formatted()).font(.caption2).foregroundStyle(Tokens.textSecondary)
                            }
                            .frame(maxWidth: .infinity, minHeight: Tokens.tapTarget)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("\(person.displayName), \(SpellSubtitle.photoCount(person.assetCount))")
                        .accessibilityAddTraits(person.id == selectedID ? .isSelected : [])
                    }
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 16)
            }
            .overlay {
                if results.isEmpty { ContentUnavailableView.search(text: search) }
            }
            .background { AmbientBackground() }
            .navigationTitle("All people")
            .navigationBarTitleDisplayMode(.inline)
            .searchable(text: $query, placement: .navigationBarDrawer(displayMode: .always), prompt: "Search people")
            .task(id: people) {
                let updated = await session.people.directoryPeople()
                guard !Task.isCancelled else { return }
                ranked = updated
            }
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }.frame(minWidth: Tokens.tapTarget, minHeight: Tokens.tapTarget)
                }
            }
        }
    }
}

/// Everyone this person is photographed with, under the ruler: a cloud of faces sized by photos together, biggest
/// first. Tap faces to pick several: the page then shows only photos with them (With) or of exactly them (Only);
/// picked faces get a ring and their name. Long-press opens that person's own page.
private struct PeopleHalo: View {
    let owner: PersonInfo
    let partners: [PersonTimeline.Partner]
    let people: [PersonInfo]
    let picked: [String]
    let toggle: (String) -> Void
    let open: (String) -> Void

    var body: some View {
        let byID = Dictionary(people.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        let everyone = partners.compactMap { partner in byID[partner.id].map { (person: $0, count: partner.count) } }
        if let largest = everyone.first?.count {
            CenteredFlowLayout(spacing: 2, rowSpacing: 10) {
                ForEach(everyone, id: \.person.id) { entry in
                    face(entry.person, count: entry.count,
                         size: (32 + 28 * sqrt(CGFloat(entry.count) / CGFloat(largest))).rounded())
                }
            }
            .frame(maxWidth: 560)
            .padding(.horizontal, 10)
            .animation(.easeInOut(duration: 0.2), value: picked)
        }
    }

    private func face(_ person: PersonInfo, count: Int, size: CGFloat) -> some View {
        let on = picked.contains(person.id)
        let dimmed = !picked.isEmpty && !on
        return Button {
            Haptics.tick()
            toggle(person.id)
        } label: {
            PersonAvatar(personId: person.id, size: size)
                .overlay { Circle().strokeBorder(.white.opacity(on ? 1 : 0.4), lineWidth: on ? 2.5 : 1) }
                .shadow(color: .black.opacity(0.4), radius: 6, y: 3)
                .overlay(alignment: .bottomTrailing) {
                    if on {
                        Image(systemName: "checkmark.circle.fill")
                            .font(.system(size: 17, weight: .semibold))
                            .symbolRenderingMode(.palette)
                            .foregroundStyle(.black, .white)
                            .offset(x: 3, y: 2)
                    }
                }
                .overlay(alignment: .bottom) {
                    if on {
                        Text(person.displayName)
                            .font(.caption2.weight(.heavy))
                            .foregroundStyle(.black)
                            .lineLimit(1)
                            .fixedSize()
                            .padding(.horizontal, 6).padding(.vertical, 1)
                            .background { Capsule().fill(.white) }
                            .offset(y: 12)
                    }
                }
                .opacity(dimmed ? 0.55 : 1)
                .frame(width: max(Tokens.tapTarget, size + 8), height: max(Tokens.tapTarget, size + 8))
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .contextMenu {
            Button { open(person.id) } label: {
                Label("Open \(person.displayName)", systemImage: "person.crop.circle")
            }
        }
        .zIndex(on ? 1 : 0)
        .accessibilityLabel("\(person.displayName), \(SpellSubtitle.photoCount(count)) with \(owner.displayName)")
        .accessibilityHint(on ? "Removes \(person.displayName) from the filter" : "Shows photos with \(person.displayName)")
        .accessibilityAddTraits(on ? .isSelected : [])
        .accessibilityAction(named: "Open \(person.displayName)") { open(person.id) }
    }
}

/// Wraps its views into rows like text, each row centered, views centered vertically in their row.
private struct CenteredFlowLayout: Layout {
    var spacing: CGFloat = 8
    var rowSpacing: CGFloat = 8

    private func rows(width: CGFloat, subviews: Subviews) -> [(indices: Range<Int>, width: CGFloat, height: CGFloat)] {
        var result: [(Range<Int>, CGFloat, CGFloat)] = []
        var start = 0, rowWidth: CGFloat = 0, rowHeight: CGFloat = 0
        for (index, view) in subviews.enumerated() {
            let size = view.sizeThatFits(.unspecified)
            let extra = index == start ? size.width : spacing + size.width
            if index > start, rowWidth + extra > width {
                result.append((start..<index, rowWidth, rowHeight))
                start = index
                rowWidth = size.width
                rowHeight = size.height
            } else {
                rowWidth += extra
                rowHeight = max(rowHeight, size.height)
            }
        }
        if start < subviews.count { result.append((start..<subviews.count, rowWidth, rowHeight)) }
        return result
    }

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let width = proposal.width ?? .infinity
        let rows = rows(width: width, subviews: subviews)
        let height = rows.reduce(0) { $0 + $1.height } + rowSpacing * CGFloat(max(0, rows.count - 1))
        let widest = rows.map(\.width).max() ?? 0
        return CGSize(width: width.isFinite ? width : widest, height: height)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var y = bounds.minY
        for row in rows(width: bounds.width, subviews: subviews) {
            var x = bounds.minX + (bounds.width - row.width) / 2
            for index in row.indices {
                let size = subviews[index].sizeThatFits(.unspecified)
                subviews[index].place(at: CGPoint(x: x, y: y + (row.height - size.height) / 2), proposal: ProposedViewSize(size))
                x += size.width + spacing
            }
            y += row.height + rowSpacing
        }
    }
}
