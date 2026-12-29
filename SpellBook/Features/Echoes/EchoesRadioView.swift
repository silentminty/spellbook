import AVFoundation
import Combine
import SwiftUI

struct EchoesRadioView: View {
    var isPreview = false
    var isSectionRoot = false
    /// Opened from Home: the radio is already on. Only once; after a stop it waits for Listen.
    var playsOnOpening = false
    var initialStationID: String?

    @Environment(Session.self) private var session
    @Environment(Router.self) private var router
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.stackSection) private var stackSection
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.accessibilityVoiceOverEnabled) private var voiceOver
    @GestureState private var dialDragging = false
    @State private var radio = EchoesRadio()
    @State private var flightAnchor = PhotoFlightAnchor()
    @State private var share = ShareFlow()
    @State private var opened = false
    @State private var date = Self.today()
    @State private var assets: [String: Asset] = [:]
    @State private var openingRecording: Task<Void, Never>?

    private var reveal: Double { reduceMotion ? 1 : max(0, radio.strength * 2 - 1) }

    /// Set while the Viewer covers a radio that was on. It names the page, in case the Viewer led somewhere else.
    @State private var pageToResume: OpenPage?
    @State private var viewerCloses = 0

    private struct OpenPage: Equatable {
        let section: AppSection
        let path: [Route]
    }

    var body: some View {
        let clips = session.echoes.radioClips
        let canOpen = isPreview || session.echoes.spellAvailability.isAvailable
        let lookup = AssetLookup(
            revision: session.library.revision, ids: Set(radio.dial.stations.map { $0.clip.recording.assetID }))
        GeometryReader { geometry in
            let width = geometry.size.width
            let barY = geometry.size.height - max(8, 42 - geometry.safeAreaInsets.bottom) - 24
            let dialTop = max(74, barY - 206)
            ZStack(alignment: .top) {
                if opened || canOpen {
                    EchoesRadioBackdrop(
                        station: radio.station, reveal: reveal, level: radio.level, showStatic: radio.isTuning,
                        flightAnchor: flightAnchor
                    )
                    .ignoresSafeArea()
                    .allowsHitTesting(false)
                    if let station = radio.station {
                        photoButton(station)
                            .frame(width: width, height: dialTop)
                            .frame(maxHeight: .infinity, alignment: .top)
                        staticYear
                            .position(x: width / 2, y: dialTop * 0.53)
                        caption(station)
                            .frame(maxHeight: .infinity, alignment: .topLeading)
                            .padding(.top, max(6, dialTop - 98))
                        shareButton(station)
                            .frame(maxWidth: .infinity, alignment: .topTrailing)
                            .padding(.top, 8)
                            .padding(.trailing, 14)
                    } else {
                        Text("No sounds yet")
                            .foregroundStyle(.secondary)
                            .position(x: width / 2, y: dialTop * 0.53)
                    }
                    dialView
                        .position(x: width / 2, y: dialTop + 76)
                } else {
                    Text("Still listening for sounds")
                        .font(.headline)
                        .position(x: width / 2, y: geometry.size.height * 0.48)
                }
                bottomBar.frame(width: width).position(x: width / 2, y: barY)
            }
        }
        .background(Color(hex: 0x080605).ignoresSafeArea())
        .toolbar(.hidden, for: .navigationBar)
        .pageTransition(reduceMotion: reduceMotion)
        .shareFlow(share)
        .debugFlight { openAllPhotos() }
        .alert(
            "Couldn’t play Echoes",
            isPresented: Binding(get: { radio.playbackFailed }, set: { if !$0 { radio.clearError() } })
        ) {
            Button("OK", role: .cancel) { radio.clearError() }
        }
        .onChange(of: share.error) { _, error in
            if let error { session.actions.show(Toast(message: error, isError: true)) }
        }
        .onChange(of: Lineup(clips: clips, date: date), initial: true) { _, lineup in
            guard opened || canOpen else { return }
            let id = opened || isPreview ? nil : initialStationID ?? session.echoes.tileStation(day: date)?.id
            radio.update(clips: lineup.clips, day: lineup.date, startingAt: id)
            // With VoiceOver the page stays silent, so the sound doesn't talk over it.
            if playsOnOpening, !opened, scenePhase == .active, !UIAccessibility.isVoiceOverRunning {
                radio.listen(fileURL: session.echoes.clipURL)
            }
            opened = true
        }
        .onChange(of: reduceMotion, initial: true) { _, enabled in radio.setReduceMotion(enabled) }
        // Like a video: auto-lock would end the radio.
        .onChange(of: radio.isListening) { _, listening in UIApplication.shared.isIdleTimerDisabled = listening }
        // The photos on both sides are ready before the dial gets there.
        .onChange(of: radio.isTuning ? nil : radio.station?.id, initial: true) { _, id in
            rememberForTile(id)
            let stations = radio.dial.stations
            guard let index = stations.firstIndex(where: { $0.id == id }) else { return }
            let neighbors = [1, -1].compactMap { radio.dial.next(from: index, direction: $0) }.filter { $0 != index }
            session.pipeline.prefetch(Set(neighbors).map { stations[$0].clip.recording.assetID }, .preview)
        }
        // Back from the Viewer: a radio that was on when the photo was tapped is on again.
        .onChange(of: viewerCloses) {
            let page = OpenPage(section: router.section, path: router.paths[router.section] ?? [])
            if pageToResume == page, router.viewer == nil, scenePhase == .active {
                radio.listen(fileURL: session.echoes.clipURL)
            }
            pageToResume = nil
        }
        .onChange(of: dialDragging) { _, dragging in
            // Also settles an interrupted gesture, after its normal end callback has run.
            if !dragging { Task { radio.cancelDrag() } }
        }
        .onChange(of: scenePhase) { _, phase in
            if phase == .background { radio.stop() }
            if phase == .active {
                date = Self.today()
                // Coming back to the app on this page counts as the tile's opening, so it doesn't tune away on return.
                rememberForTile(radio.station?.id)
            }
        }
        .onChange(of: router.section) { _, section in
            if section != stackSection { radio.stop() }
        }
        .onChange(of: router.showSearch) { _, visible in
            if visible { radio.stop() }
        }
        .onDisappear {
            openingRecording?.cancel()
            openingRecording = nil
            radio.stop()
            rememberForTile(radio.station?.id)
            UIApplication.shared.isIdleTimerDisabled = false
        }
        .onReceive(
            NotificationCenter.default.publisher(for: Self.audioEnded)
                .receive(on: DispatchQueue.main)
        ) { notification in
            if Self.endedByOthers(notification) { radio.stop() }
        }
        .onReceive(
            NotificationCenter.default.publisher(for: AVAudioSession.routeChangeNotification)
                .receive(on: DispatchQueue.main)
        ) { notification in
            if notification.userInfo?[AVAudioSessionRouteChangeReasonKey] as? UInt
                == AVAudioSession.RouteChangeReason.oldDeviceUnavailable.rawValue
            {
                radio.stop()
            }
        }
        .onReceive(
            NotificationCenter.default.publisher(for: AVAudioSession.mediaServicesWereResetNotification)
                .receive(on: DispatchQueue.main)
        ) { _ in
            radio.stop()
        }
        .task(id: lookup) {
            let found = await Self.findAssets(lookup.ids, in: session.library.assets)
            if !Task.isCancelled { assets = found }
        }
        .task {
            while !Task.isCancelled {
                date = Self.today()
                guard let midnight = Calendar.current.dateInterval(of: .day, for: .now)?.end else { return }
                do { try await Task.sleep(for: .seconds(max(1, midnight.timeIntervalSinceNow))) } catch { return }
            }
        }
    }

    /// Kept up to date while the page is open, so the tile already shows this sound during the way back.
    private func rememberForTile(_ id: String?) {
        if opened, !isPreview { session.echoes.rememberTileSound(id) }
    }

    private func photoButton(_ station: EchoesTuning.Station) -> some View {
        Button {
            guard !radio.isTuning else { return }
            openRecording(station)
        } label: {
            Color.clear.contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(openingRecording != nil)
        .accessibilityLabel(spokenLabel(station))
        .accessibilityHint("Plays the recording in the viewer")
    }

    private func openAllPhotos() {
        guard let station = radio.station, !radio.isTuning else { return }
        radio.stop()
        Haptics.tick()
        let recording = station.clip.recording
        if let asset = session.library.asset(recording.assetID) {
            router.flyToAllPhotos(
                asset, from: flightAnchor, leaving: .blur(thumbhash: recording.thumbhash),
                timeline: session.timeline, reduceMotion: reduceMotion)
        } else {
            withAnimation(reduceMotion ? Motion.fade : Motion.snappy) {
                router.openAllPhotos(on: LocalClock.startOfDay(recording.localDate))
            }
        }
    }

    private func openRecording(_ station: EchoesTuning.Station) {
        let id = station.clip.recording.assetID
        let start = radio.recordingTime(of: station)
        let page = OpenPage(section: router.section, path: router.paths[router.section] ?? [])
        pageToResume = radio.isListening || radio.isPreparing ? page : nil
        openingRecording = Task {
            defer { openingRecording = nil }
            await radio.stopAndWait()
            guard !Task.isCancelled else { return }
            if let asset = assets[id] ?? session.lookup(id) {
                showInViewer(asset, soundStart: start)
                return
            }
            let detail = try? await session.client.asset(id)
            guard !Task.isCancelled, radio.station?.id == station.id else { return }
            if let detail {
                showInViewer(Asset(dto: detail), soundStart: start)
            } else {
                session.actions.show(Toast(message: "Couldn’t open the recording", isError: true))
                viewerCloses += 1
            }
        }
    }

    private func showInViewer(_ asset: Asset, soundStart: TimeInterval) {
        guard !asset.isTrashed, !session.actions.removedIDs.contains(asset.id) else { return }
        let library = session.timeline.loadedAssets
        if let index = library.firstIndex(where: { $0.id == asset.id }) {
            router.openViewer(library, at: index, followsTimeline: true, soundStart: soundStart) { viewerCloses += 1 }
        } else {
            router.openViewer([asset] + library, at: 0, followsTimeline: true, soundStart: soundStart) {
                viewerCloses += 1
            }
        }
    }

    private var staticYear: some View {
        Text(verbatim: String(Int(floor(radio.position))))
            .font(.display(104))
            .foregroundStyle(.white.opacity(0.85))
            .opacity(radio.isTuning ? 1 - reveal : 0)
            .allowsHitTesting(false)
            .accessibilityHidden(true)
    }

    private func caption(_ station: EchoesTuning.Station) -> some View {
        let date = station.clip.recording.localDate
        let when = "\(LocalClock.string(date, .weekdayLong)), \(LocalClock.string(date, .dateLong))"
        let detail = [when, city(for: station)].compactMap { $0 }.joined(separator: " · ")
        return VStack(alignment: .leading, spacing: 2) {
            Text(station.clip.moment.sound.name)
                .titleStyle(44)
                .lineLimit(1)
                .minimumScaleFactor(0.6)
            Text(detail)
                .font(.subheadline)
                .foregroundStyle(.white.opacity(0.84))
                .lineLimit(2)
        }
        .foregroundStyle(.white)
        .photoTextShadow()
        .padding(.horizontal, 22)
        .opacity(reveal)
        .id(station.id)
        .transition(.opacity)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    private func shareButton(_ station: EchoesTuning.Station) -> some View {
        Button {
            guard !radio.isTuning else { return }
            radio.stop()
            share.share([station.clip.recording.videoID], client: session.client)
        } label: {
            Image(systemName: "square.and.arrow.up")
                .font(.system(size: 18, weight: .semibold))
                .foregroundStyle(.white)
                .frame(width: 48, height: 48)
                .barGlass(Circle())
        }
        .buttonStyle(.plain)
        .disabled(share.preparing)
        .accessibilityLabel("Share recording")
    }

    private var dialView: some View {
        EchoesDial(
            position: radio.position, strength: radio.strength, stations: radio.dial.stations,
            currentID: radio.station?.id, level: reduceMotion ? 0 : radio.level
        )
        .overlay {
            // The visual band reaches the edges, but the drag doesn't compete with swipe-back.
            Color.clear
                .contentShape(Rectangle())
                .gesture(
                    DragGesture(minimumDistance: 6)
                        .updating($dialDragging) { _, dragging, _ in dragging = true }
                        .onChanged { value in
                            if abs(value.translation.width) > abs(value.translation.height) {
                                radio.drag(value.translation.width)
                            }
                        }
                        .onEnded { value in
                            radio.endDrag(value.translation.width, predicted: value.predictedEndTranslation.width)
                        }
                )
                .padding(.horizontal, 24)
                .allowsHitTesting(radio.dial.stations.count > 1)
                .accessibilityHidden(true)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityHidden(radio.station == nil)
        .accessibilityLabel("Radio dial")
        .accessibilityValue(radio.station.map(spokenLabel) ?? "")
        .accessibilityAdjustableAction { direction in
            guard radio.dial.stations.count > 1, let station = radio.station,
                let index = radio.dial.stations.firstIndex(where: { $0.id == station.id })
            else { return }
            let delta: Int
            switch direction {
            case .increment: delta = 1
            case .decrement: delta = -1
            @unknown default: return
            }
            guard let nextIndex = radio.dial.next(from: index, direction: delta) else { return }
            let next = radio.dial.stations[nextIndex]
            // Tuning or reading a station with VoiceOver leaves the radio paused.
            radio.stop()
            radio.step(direction: delta)
            if voiceOver { AccessibilityNotification.Announcement(spokenLabel(next)).post() }
        }
    }

    /// Posted when the app's sound ends, for example because of a call.
    private static var audioEnded: Notification.Name {
        if #available(iOS 27, *) {
            AVAudioSession.didBecomeInactiveNotification
        } else {
            AVAudioSession.interruptionNotification
        }
    }

    /// Whether something other than the app ended its sound.
    private static func endedByOthers(_ notification: Notification) -> Bool {
        if #available(iOS 27, *) {
            let context =
                notification.userInfo?[AVAudioSession.deactivationContextKey] as? AVAudioSession.DeactivationContext
            return context?.source != .app
        }
        return notification.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt
            == AVAudioSession.InterruptionType.began.rawValue
    }

    private var bottomBar: some View {
        ZStack {
            HStack {
                if isSectionRoot {
                    HomeOrb {
                        radio.stop(); router.go(.home)
                    }
                } else {
                    BackOrb()
                }
                Spacer()
                TimelineOrb {
                    openAllPhotos()
                }
                .accessibilityLabel("All photos")
                .disabled(radio.station == nil)
                .opacity(radio.station == nil ? 0 : 1)
            }
            if radio.station != nil {
                if radio.isListening {
                    HStack(spacing: 0) {
                        Button {
                            radio.stop()
                        } label: {
                            Image(systemName: "pause.fill")
                                .frame(width: 48, height: 48)
                                .contentShape(Rectangle())
                        }
                        .accessibilityLabel("Pause")
                        Rectangle().fill(.black.opacity(0.16)).frame(width: 1, height: 22)
                            .accessibilityHidden(true)
                        Button {
                            radio.step()
                        } label: {
                            Text("Next sound")
                                .lineLimit(1)
                                .minimumScaleFactor(0.65)
                                .padding(.horizontal, 14)
                                .frame(minWidth: 44, minHeight: 48)
                                .contentShape(Rectangle())
                        }
                    }
                    .font(.subheadline.weight(.semibold))
                    .buttonStyle(.plain)
                    .foregroundStyle(.black)
                    .background(.white, in: Capsule())
                    .padding(.horizontal, 72)
                } else {
                    Button {
                        if radio.isPreparing {
                            radio.stop()
                        } else if scenePhase == .active {
                            radio.listen(fileURL: session.echoes.clipURL)
                        }
                    } label: {
                        HStack(spacing: 8) {
                            if radio.isPreparing { ProgressView().tint(.black).controlSize(.small) }
                            Text(radio.isPreparing ? "Cancel" : "Listen").lineLimit(1)
                        }
                        .font(.subheadline.weight(.semibold))
                        .padding(.horizontal, 22)
                        .frame(minWidth: 48, minHeight: 48)
                        .foregroundStyle(.black)
                        .background(.white, in: Capsule())
                    }
                    .buttonStyle(.plain)
                }
            }
        }
        .padding(.horizontal, 12)
    }

    private func city(for station: EchoesTuning.Station) -> String? {
        let city = assets[station.clip.recording.assetID]?.city?.trimmingCharacters(in: .whitespacesAndNewlines)
        return city?.isEmpty == true ? nil : city
    }

    private func spokenLabel(_ station: EchoesTuning.Station) -> String {
        let date = station.clip.recording.localDate
        let name = station.clip.moment.sound.name
        return [
            name.prefix(1).uppercased() + name.dropFirst(), LocalClock.string(date, .weekdayLong),
            LocalClock.string(date, .dateLong), city(for: station),
        ].compactMap { $0 }.joined(separator: ", ")
    }

    private struct AssetLookup: Equatable {
        let revision: Int
        let ids: Set<String>
    }

    private struct Lineup: Equatable {
        let clips: [EchoesRules.Clip]
        let date: Date
    }

    @concurrent nonisolated private static func findAssets(_ ids: Set<String>, in assets: [Asset]) async -> [String:
        Asset]
    {
        guard !ids.isEmpty else { return [:] }
        return assets.reduce(into: [:]) { found, asset in
            if ids.contains(asset.id) { found[asset.id] = asset }
        }
    }

    nonisolated private static func today() -> Date {
        let now = Date.now
        return LocalClock.startOfDay(
            LocalClock.local(fromUTC: now, offsetHours: Double(TimeZone.current.secondsFromGMT(for: now)) / 3600))
    }
}
