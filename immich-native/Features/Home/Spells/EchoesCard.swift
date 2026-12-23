import SwiftUI

struct EchoesCard: View {
    let size: SpellTileSize
    let today: Date
    let covered: Bool

    @Environment(Session.self) private var session
    @Environment(Router.self) private var router
    @Environment(\.spellBookArt) private var bookArt
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var visible = false
    @State private var motion: Tuning?

    private struct Tuning {
        let from: EchoesTuning.Station
        let to: EchoesTuning.Station
        let start = ContinuousClock.now

        static let duration = 1.25

        func fraction() -> Double {
            min(1, start.duration(to: .now).seconds / Self.duration)
        }

        func station(at fraction: Double) -> EchoesTuning.Station {
            fraction < 0.5 ? from : to
        }
    }

    private var onScreen: Bool {
        visible && !covered && scenePhase == .active && router.section == .home
            && (router.paths[.home] ?? []).isEmpty && router.viewer == nil && !router.showSearch
    }

    private var dialSize: (height: CGFloat, scale: CGFloat) {
        switch size {
        case .large: (54, 1)
        case .wide: (32, 0.62)
        case .small: (40, 0.76)
        }
    }

    var body: some View {
        let station = session.echoes.tileStation(day: today)
        if bookArt {
            book(station)
        } else {
            let canTune = onScreen && station != nil && session.echoes.tileNeedsTuning
            let motionAvailable = motion.map { run in
                station?.clip.fileID == run.to.clip.fileID
                    && session.echoes.radioClips.contains { $0.fileID == run.from.clip.fileID }
            } ?? true
            SpellCardShell(size: size, glass: false) {
                if let motion, motionAvailable {
                    TimelineView(.animation) { _ in
                        let fraction = motion.fraction()
                        let dial = motion.from.position + (motion.to.position - motion.from.position) * EchoesTuning.eased(fraction)
                        let strength = max(0, abs(2 * fraction - 1) * 2.8 - 1.8)
                        tile(motion.station(at: fraction), position: dial, strength: strength, tuning: true)
                    }
                } else {
                    tile(station, position: station?.position ?? EchoesTuning.position(of: today), strength: 1, tuning: false)
                }
            }
            .onScrollVisibilityChange(threshold: 0.4) { visible = $0 }
            .onChange(of: canTune, initial: true) {
                if canTune { tune() }
            }
            .onChange(of: onScreen) { if !onScreen { motion = nil } }
            .onChange(of: reduceMotion) { if reduceMotion { motion = nil } }
            .onChange(of: motionAvailable) { if !motionAvailable { motion = nil } }
            .onDisappear {
                motion = nil
                visible = false
            }
            .task(id: motion?.start) {
                guard let motion else { return }
                do { try await Task.sleep(until: motion.start + .seconds(Tuning.duration), clock: .continuous) }
                catch { return }
                self.motion = nil
            }
        }
    }

    private func tile(_ station: EchoesTuning.Station?, position: Double, strength: Double, tuning: Bool) -> some View {
        let name = station?.clip.moment.sound.name
        let year = station?.clip.recording.year
        let title = SpellID.play.title
        let label = name.flatMap { name in year.map { "\(name), \($0)" } }
        return Button {
            SpellCaster.openEchoes(stationID: station?.id, router: router)
        } label: {
            VStack(spacing: 0) {
                ZStack {
                    if let station {
                        AssetImage(id: station.clip.recording.assetID, size: .preview, maxPixel: 800, progressive: true)
                            .id(station.id)
                            .transition(.opacity)
                    }
                }
                .saturation(strength)
                .blur(radius: 10 * (1 - strength))
                .opacity(0.25 + 0.75 * strength)
                .overlay {
                    if tuning { EchoesStatic().opacity(0.8 * (1 - strength)) }
                }
                .overlay { SpellPhotoShade() }
                .overlay(alignment: .bottomLeading) {
                    titleBlock(name: name, year: year)
                        .padding(.horizontal, size == .small ? 14 : 18)
                        .padding(.bottom, size == .large ? 12 : 9)
                }
                .frame(maxHeight: .infinity)
                .clipped()
                EchoesDial(position: position, strength: strength, height: dialSize.height, scale: dialSize.scale)
            }
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(size.labelPrefix + title + (label.map { ": \($0)" } ?? ""))
        .accessibilityAddTraits(.isButton)
    }

    private func titleBlock(name: String?, year: Int?) -> some View {
        let font: Font = switch size {
        case .large: .title3
        case .wide: .headline
        case .small: .subheadline
        }
        return VStack(alignment: .leading, spacing: 4) {
            if let name, let year {
                let sound = name.prefix(1).uppercased() + name.dropFirst()
                Label { Text("\(sound) · \(String(year))").tabular() } icon: {
                    Image(systemName: SpellLore.emblem(.play))
                }
                .labelStyle(SpellKickerLabelStyle())
                .font(.footnote.weight(.semibold)).foregroundStyle(Tokens.textSecondary)
            }
            Text(SpellID.play.title).font(font.weight(.heavy)).tracking(-0.4).foregroundStyle(.white)
        }
        .lineLimit(1)
        .minimumScaleFactor(0.8)
        .shadow(color: .black.opacity(0.5), radius: 6, y: 1)
    }

    private func book(_ station: EchoesTuning.Station?) -> some View {
        SpellCardShell(size: size) {
            VStack(alignment: .leading, spacing: 12) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(SpellID.play.title).font(.title3.weight(.heavy)).foregroundStyle(.white)
                    Text(SpellSubtitle.echoes).font(.caption).foregroundStyle(Tokens.textSecondary)
                        .lineLimit(1).minimumScaleFactor(0.8)
                }
                .padding(.top, size.chipClearance)
                Spacer(minLength: 0)
                EchoesDial(position: station?.position ?? EchoesTuning.position(of: today), strength: station == nil ? 0 : 1,
                          height: 52)
                    .clipShape(.rect(cornerRadius: 9))
            }
            .padding(.horizontal, 18).padding(.vertical, 16)
        }
    }

    private func tune() {
        if reduceMotion {
            withAnimation(.easeInOut(duration: 0.25)) {
                _ = session.echoes.tuneTile(day: today)
            }
        } else if let tuning = session.echoes.tuneTile(day: today) {
            // The new photo appears halfway through, so start loading it now.
            session.pipeline.prefetch([tuning.to.clip.recording.assetID], .preview)
            motion = Tuning(from: tuning.from, to: tuning.to)
        }
    }
}
