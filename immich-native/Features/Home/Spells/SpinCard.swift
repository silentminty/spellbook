import SwiftUI

/// The Bento projector and the Book's still illustration share the current landing.
struct SpinCard: View {
    let size: SpellTileSize
    let today: Date

    @Environment(Session.self) private var session
    @Environment(\.spellBookArt) private var bookArt

    var body: some View {
        if bookArt {
            SpinBookArt(size: size, day: session.spin.current?.day, days: session.spin.days)
        } else {
            SpinTile(size: size, landing: session.spin.current, today: today)
        }
    }
}

private struct SpinTile: View {
    let size: SpellTileSize
    /// Nil until the store has picked its first day. The tile keeps its place with the lamp out, so Home doesn't reshuffle.
    let landing: SpinStore.Landing?
    let today: Date

    @Environment(Session.self) private var session
    @Environment(Router.self) private var router
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var slides: [SpinTray.DayColor] = []
    @State private var isCasting = false

    var body: some View {
        let line = landing.map { SpellSubtitle.spinAge($0.day.date, today: today) }
        let photo = landing?.image ?? landing?.photo.thumbhash.flatMap(Thumbhash.image(base64:))
        Button(action: cast) {
            SpellCardShell(size: size, glass: false) {
                GeometryReader { geometry in
                    let tray = SpinProjector.tileTray(size, size: geometry.size)
                    SpinTilePhoto(photo: photo, fullImage: landing?.image, size: geometry.size)
                        .id(landing?.photo.id)
                        .transition(.opacity)
                        // A tap melts the photo into its color, which the page opens on.
                        .blur(radius: isCasting ? SpinMotion.meltBlur / 2 : 0)
                        .overlay { (landing?.color ?? .clear).opacity(isCasting ? 1 : 0) }
                        .overlay { SpellPhotoShade() }
                        .overlay(alignment: .topLeading) {
                            SpinTray(slides: slides, lift: isCasting ? 0 : 1,
                                     year: landing.map { $0.day.dayKey / 10000 }, photo: photo,
                                     slideColor: landing?.color ?? .black)
                                .frame(width: tray.width, height: tray.height)
                                .position(x: tray.midX, y: tray.midY)
                        }
                }
                .animation(.easeOut(duration: SpinMotion.lampOn), value: landing?.photo.id)
                .overlay(alignment: .bottomLeading) {
                    titleBlock(line)
                        .padding(.horizontal, size == .small ? 14 : 18)
                        .padding(.bottom, size == .large ? 16 : 12)
                }
            }
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(size.labelPrefix)Spin" + (line.map { ": \($0)" } ?? ""))
        .accessibilityAddTraits(.isButton)
        .allowsHitTesting(!isCasting)
        .onChange(of: session.spin.daysRevision, initial: true) {
            slides = SpinTray.colors(from: session.spin.days)
        }
        .onDisappear { isCasting = false }
    }

    private func titleBlock(_ line: String?) -> some View {
        let font: Font = switch size {
        case .large: .title3
        case .wide: .headline
        case .small: .subheadline
        }
        return VStack(alignment: .leading, spacing: 4) {
            Label { Text(line ?? " ").tabular() } icon: { Image(systemName: SpellLore.emblem(.spin)) }
                .labelStyle(SpellKickerLabelStyle())
                .font(.footnote.weight(.semibold)).foregroundStyle(Tokens.textSecondary)
                .lineLimit(1).minimumScaleFactor(0.8)
            Text(SpellID.spin.title).font(font.weight(.heavy)).tracking(-0.4).foregroundStyle(.white)
                .lineLimit(1).minimumScaleFactor(0.8)
        }
        .shadow(color: .black.opacity(0.5), radius: 6, y: 1)
    }

    private func cast() {
        guard !isCasting else { return }
        if reduceMotion {
            SpellCaster.openSpin(startSpinning: true, router: router)
            return
        }
        withAnimation(.easeIn(duration: SpinMotion.lampOff)) {
            isCasting = true
        } completion: {
            guard isCasting else { return }
            SpellCaster.openSpin(startSpinning: true, router: router)
        }
    }
}

private struct SpinTilePhoto: View {
    let photo: UIImage?
    let fullImage: UIImage?
    let size: CGSize

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var face: CGRect?

    var body: some View {
        Color.clear
            .frame(width: size.width, height: size.height)
            .overlay {
                if let photo {
                    let center = CGPoint(x: 0.5, y: 0.5)
                    let focus = face.map { CGPoint(x: $0.midX, y: $0.midY) } ?? center
                    // Leave room for the title and tray below the face.
                    let anchor = face == nil ? center : CGPoint(x: 0.5, y: 0.35)
                    let crop = SpinProjector.fillRect(image: photo.size, in: CGRect(origin: .zero, size: size),
                                                      focus: focus, anchor: anchor)
                    Image(uiImage: photo)
                        .resizable()
                        .frame(width: crop.width, height: crop.height)
                        .position(x: crop.midX, y: crop.midY)
                }
            }
            .clipped()
            .task(id: fullImage.map(ObjectIdentifier.init)) {
                guard let fullImage else { return }
                let detected = await FaceAligner.largestFace(in: fullImage)
                guard !Task.isCancelled else { return }
                withAnimation(reduceMotion ? nil : .easeOut(duration: SpinMotion.lampOn)) { face = detected }
            }
    }
}

/// The Book keeps its reels as a picture. The Book's page handles casting.
private struct SpinBookArt: View {
    let size: SpellTileSize
    let day: SpinRules.Day?
    let days: [SpinRules.Day]

    var body: some View {
        SpellCardShell(size: size) {
            VStack(alignment: .leading, spacing: 10) {
                VStack(alignment: .leading, spacing: 3) {
                    Text(SpellID.spin.title).font(.headline.weight(.heavy)).foregroundStyle(.white)
                    Text(SpellSubtitle.spin).font(.footnote).foregroundStyle(Tokens.textSecondary)
                        .lineLimit(1).minimumScaleFactor(0.8)
                }
                .padding(.top, size.chipClearance)
                Spacer(minLength: 0)
                if let day {
                    let date = LocalClock.calendar.dateComponents([.month, .day], from: day.date)
                    let year = day.dayKey / 10000
                    let oldest = days.first.map { $0.dayKey / 10000 } ?? year
                    let newest = days.last.map { $0.dayKey / 10000 } ?? year
                    let years = [year == oldest ? newest : year - 1, year, year == newest ? oldest : year + 1]
                    HStack(spacing: 8) {
                        Reel(items: years.map(String.init), index: 1)
                        Reel(items: LocalClock.calendar.shortMonthSymbols, index: (date.month ?? 1) - 1)
                        Reel(items: (1...31).map(String.init), index: (date.day ?? 1) - 1)
                    }
                    .frame(maxWidth: .infinity)
                }
            }
            .padding(.horizontal, 18).padding(.vertical, 14)
        }
    }
}

/// One reel: the current value with its neighbors above and below, dimmed.
private struct Reel: View {
    let items: [String]
    let index: Int

    var body: some View {
        VStack(spacing: 2) {
            Text(item(index - 1)).font(.footnote).foregroundStyle(Color.white.opacity(0.35)).blur(radius: 0.6)
            Text(item(index)).font(.title2.weight(.heavy)).foregroundStyle(.white)
            Text(item(index + 1)).font(.footnote).foregroundStyle(Color.white.opacity(0.35)).blur(radius: 0.6)
        }
        .tabular()
        .lineLimit(1).minimumScaleFactor(0.6)
        .dynamicTypeSize(...DynamicTypeSize.large)
        .frame(width: 88, height: 80)
        .background(Color.black.opacity(0.4), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(Color.black.opacity(0.35), lineWidth: 1))
        .accessibilityHidden(true)
    }

    private func item(_ i: Int) -> String {
        items[(i + items.count) % items.count]
    }
}
