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
    @State private var showingHalo = false
    @State private var content: Content?
    @State private var failedRequest: LoadRequest?
    @State private var retry = 0
    @State private var pickIndex = 0
    @State private var videoYear: Int?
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
        let timeline: PersonTimeline
        let viewerAssets: [Asset]
    }

    var body: some View {
        let named = session.people.named
        let focus = pushed ? (selection ?? initialPerson) : (router.peopleFocus ?? selection)
        let person = named.first { $0.id == focus } ?? named.first
        let request = person.map { LoadRequest(personID: $0.id, removedIDs: session.actions.removedIDs, retry: retry) }
        let timeline = content?.request == request ? content?.timeline : nil
        GeometryReader { geo in
            let isPad = UIDevice.current.userInterfaceIdiom == .pad
            let dialSpace = !isPad && !pushed ? DialStyle.height + 6 : 0
            let height = geo.size.height + geo.safeAreaInsets.top
            let available = height - dialSpace
            let expanded = isPad ? height * 0.70 : min(620, max(260, available - 188))
            let photoHeight = showingHalo ? min(400, expanded) : expanded

            ScrollView {
                VStack(spacing: 10) {
                    portrait(person: person, request: request, timeline: timeline)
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
                    if let person, let timeline, !timeline.assets.isEmpty {
                        companionControls(person: person, timeline: timeline, named: named)
                    }
                }
                .padding(.bottom, 10)
            }
            .scrollIndicators(.hidden)
            .ignoresSafeArea(.container, edges: .top)
            .safeAreaInset(edge: .bottom, spacing: 0) {
                bottomBar(person: person, timeline: timeline)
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
        .task(id: playing) {
            guard playing, let timeline else { return }
            await play(timeline)
        }
        .task(id: currentPick(in: timeline)?.id) {
            guard let timeline, videoYear == nil else { return }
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
        guard !pushed, isActivePage, let id = router.peopleFocus else { return }
        router.peopleFocus = nil
        select(id)
    }

    private func select(_ id: String) {
        playing = false
        showingAll = false
        setHalo(false)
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
        let built = await Task.detached(priority: .userInitiated) {
            let visible = assets.filter { !request.removedIDs.contains($0.id) }
            let timeline = PersonTimeline(assets: visible)
            return Content(request: request, timeline: timeline, viewerAssets: timeline.assets.map(\.asset))
        }.value
        try Task.checkCancellation()

        // Keep the pick on screen; if refined picks dropped it, stay at that point in time.
        let previous = content?.request.personID == request.personID ? currentPick(in: content?.timeline)?.photo : nil
        let picks = built.timeline.picks
        pickIndex = previous.flatMap { old in
            picks.firstIndex { $0.id == old.id } ?? picks.firstIndex { $0.photo.asset.localDate >= old.asset.localDate }
        } ?? max(0, picks.count - 1)
        if content?.request.personID != request.personID { videoYear = nil }
        playing = false   // Play steps through one set of picks; a refined set ends it.
        failedRequest = nil
        session.remember(built.viewerAssets)
        content = built
    }

    private func currentPick(in timeline: PersonTimeline?) -> PersonTimeline.Pick? {
        videoYear == nil ? timeline?.picks[safe: pickIndex] : nil
    }

    private func currentPhoto(in timeline: PersonTimeline?) -> PersonAsset? {
        guard let timeline else { return nil }
        if let videoYear {
            return timeline.years.first { $0.id == videoYear }?.months.last?.assets.last
        }
        return currentPick(in: timeline)?.photo ?? timeline.assets.last
    }

    private func move(to index: Int, duringPlay: Bool = false) {
        fadeDuration = duringPlay ? 0.7 : 0.3
        videoYear = nil
        pickIndex = index
    }

    private func step(_ direction: Int, in timeline: PersonTimeline) {
        playing = false
        let next: Int?
        if let videoYear {
            next = direction > 0
                ? timeline.picks.firstIndex { LocalClock.year($0.photo.asset.localDate) > videoYear }
                : timeline.picks.lastIndex { LocalClock.year($0.photo.asset.localDate) < videoYear }
        } else {
            next = pickIndex + direction
        }
        guard let next, timeline.picks.indices.contains(next) else { return }
        move(to: next)
    }

    private func play(_ timeline: PersonTimeline) async {
        guard let last = timeline.picks.indices.last else { playing = false; return }
        if let videoYear {
            let next = timeline.picks.firstIndex { LocalClock.year($0.photo.asset.localDate) > videoYear }
            move(to: next ?? 0, duringPlay: true)
        } else if pickIndex == last {
            move(to: 0, duringPlay: true)
        }
        while pickIndex < last {
            do { try await Task.sleep(for: .milliseconds(1500)) } catch { return }
            guard playing, !Task.isCancelled else { return }
            move(to: pickIndex + 1, duringPlay: true)
        }
        playing = false
    }

    @ViewBuilder
    private func portrait(person: PersonInfo?, request: LoadRequest?, timeline: PersonTimeline?) -> some View {
        if let person {
            if let photo = currentPhoto(in: timeline), let timeline {
                let favorite = currentPick(in: timeline)?.reason == .favorite
                PeoplePortrait(person: person, photo: photo, favorite: favorite,
                               adjustable: timeline.picks.count > 1,
                               fade: reduceMotion ? nil : .easeInOut(duration: fadeDuration),
                               stop: { playing = false },
                               open: { open(photo) },
                               step: { step($0, in: timeline) },
                               showHalo: { setHalo($0) })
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

    private func yearRuler(person: PersonInfo, timeline: PersonTimeline) -> some View {
        let year = currentPhoto(in: timeline).map { LocalClock.year($0.asset.localDate) }
        return HStack(spacing: 8) {
            orb(playing ? "pause.fill" : "play.fill",
                label: playing ? "Pause" : "Play \(person.displayName) over the years") {
                playing.toggle()
            }
            ScrollViewReader { scroll in
                ScrollView(.horizontal) {
                    HStack(spacing: 2) {
                        ForEach(timeline.years) { tick in
                            yearTick(tick, current: tick.id == year) {
                                playing = false
                                Haptics.tick()
                                if let first = timeline.picks.firstIndex(where: { LocalClock.year($0.photo.asset.localDate) == tick.id }) {
                                    move(to: first)
                                } else {
                                    fadeDuration = 0.3
                                    videoYear = tick.id
                                }
                            }
                            .id(tick.id)
                        }
                    }
                }
                .scrollIndicators(.hidden)
                .defaultScrollAnchor(.trailing)
                .gesture(PeopleTouchDown { playing = false })
                .onScrollPhaseChange { _, phase in
                    if phase == .tracking || phase == .interacting { playing = false }
                }
                .onChange(of: year, initial: true) { old, new in
                    guard let new else { return }
                    withAnimation(reduceMotion || old == new ? nil : .easeInOut(duration: 0.25)) {
                        scroll.scrollTo(new, anchor: .center)
                    }
                }
            }
        }
        .padding(.horizontal, 12)
    }

    private func yearTick(_ year: PersonTimeline.Year, current: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            VStack(spacing: 3) {
                Text(String(format: "’%02d", year.id % 100)).font(.caption.weight(current ? .bold : .medium))
                Capsule()
                    .fill(current ? Color.white : Tokens.textSecondary)
                    .frame(width: current ? 2 : 1, height: current ? 17 : 9)
                    .frame(height: 17, alignment: .bottom)
                Text(year.count.formatted()).font(.caption2).monospacedDigit()
            }
            .foregroundStyle(current ? Color.white : Tokens.textSecondary)
            .frame(minWidth: Tokens.tapTarget, minHeight: Tokens.tapTarget)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("\(String(year.id)), \(SpellSubtitle.photoCount(year.count))")
        .accessibilityAddTraits(current ? .isSelected : [])
    }

    private func companionControls(person: PersonInfo, timeline: PersonTimeline, named: [PersonInfo]) -> some View {
        VStack(spacing: 6) {
            Button {
                setHalo(!showingHalo)
            } label: {
                Label(showingHalo ? "Most often with" : "Who \(person.displayName) is with",
                      systemImage: showingHalo ? "chevron.down" : "person.2")
            }
            .buttonStyle(GlassPillStyle())
            if showingHalo {
                PeopleHalo(owner: person, partners: timeline.partners, people: named, select: select)
                    .simultaneousGesture(DragGesture(minimumDistance: 18).onEnded { drag in
                        if drag.translation.height > abs(drag.translation.width) { setHalo(false) }
                    })
                    .transition(reduceMotion ? .identity : .opacity)
            }
        }
    }

    private func setHalo(_ show: Bool) {
        playing = false
        withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.3)) { showingHalo = show }
    }

    private func bottomBar(person: PersonInfo?, timeline: PersonTimeline?) -> some View {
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
                Button {
                    playing = false
                    Haptics.tick()
                    let month = LocalClock.monthKey(photo.asset.localDate) % 100
                    router.push(.personYear(personId: person.id, year: year.id, month: month))
                } label: {
                    HStack(spacing: 5) {
                        Text("\(person.displayName) in \(String(year.id)) · \(year.count.formatted())")
                            .lineLimit(1).minimumScaleFactor(0.75)
                        Image(systemName: "chevron.right").font(.caption2.weight(.bold))
                    }
                }
                .buttonStyle(GlassPillStyle())
                .accessibilityHint("Opens the photos from this year")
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

private struct PeopleHalo: View {
    let owner: PersonInfo
    let partners: [PersonTimeline.Partner]
    let people: [PersonInfo]
    let select: (String) -> Void

    var body: some View {
        let available = partners.compactMap { partner in
            people.first { $0.id == partner.id }.map { (person: $0, count: partner.count) }
        }
        if let largest = available.first?.count {
            HStack(alignment: .top, spacing: 3) {
                ForEach(Array(available.enumerated()), id: \.element.person.id) { index, entry in
                    let size = 36 + 12 * sqrt(CGFloat(entry.count) / CGFloat(largest))
                    let span = CGFloat(max(1, available.count - 1))
                    let arc = abs(2 * CGFloat(index) - span) / span
                    Button {
                        Haptics.tick()
                        select(entry.person.id)
                    } label: {
                        VStack(spacing: 3) {
                            PersonAvatar(personId: entry.person.id, size: size)
                                .overlay { Circle().strokeBorder(.white.opacity(0.45), lineWidth: 1) }
                            Text(entry.person.displayName).font(.caption.weight(.semibold)).lineLimit(1)
                            Text("\(entry.count.formatted()) together")
                                .font(.caption2).foregroundStyle(Tokens.textSecondary)
                                .lineLimit(2)
                        }
                        .multilineTextAlignment(.center)
                        .frame(minWidth: Tokens.tapTarget, maxWidth: .infinity, minHeight: Tokens.tapTarget)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .padding(.top, available.count > 1 ? 22 * arc * arc : 0)
                    .accessibilityLabel("\(entry.person.displayName), \(SpellSubtitle.photoCount(entry.count)) with \(owner.displayName)")
                }
            }
            .frame(maxWidth: 540)
            .padding(.horizontal, 8)
        } else {
            Text("No shared photos with named people")
                .font(.footnote).foregroundStyle(Tokens.textSecondary)
                .padding(.vertical, 8)
        }
    }
}
