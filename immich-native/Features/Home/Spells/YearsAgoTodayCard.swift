import SwiftUI

/// Years ago today: today's date, how many years and photos, and a small fan with one card per year.
struct YearsAgoTodayCard: View {
    let size: SpellTileSize
    let groups: [Spells.YearGroup]     // newest year first
    let today: Date
    @Environment(Router.self) private var router

    private var photoCount: Int { groups.reduce(0) { $0 + $1.assets.count } }
    private var summary: String {
        "\(groups.count) \(groups.count == 1 ? "year" : "years") · \(photoCount) \(photoCount == 1 ? "photo" : "photos")"
    }

    /// Front card in the middle, the next years peeking out right then left.
    private static let slots: [(x: CGFloat, tilt: Double)] = [(0, 0), (36, 10), (-36, -10)]

    var body: some View {
        Button {
            Haptics.tap()
            router.openViewer(groups.flatMap(\.assets), at: 0)
        } label: {
            SpellCardShell(size: size) {
                switch size {
                case .large:
                    // A big fan on the right, the title bottom-leading over a dark fade.
                    ZStack(alignment: .bottomLeading) {
                        HStack(spacing: 0) { Spacer(minLength: 0); scaledFan(1.2) }
                            .padding(.trailing, 10)
                            .frame(maxWidth: .infinity, maxHeight: .infinity)
                        LinearGradient(stops: [.init(color: .black.opacity(0.6), location: 0), .init(color: .black.opacity(0.35), location: 0.45),
                                               .init(color: .clear, location: 0.75)], startPoint: .leading, endPoint: .trailing)
                            .allowsHitTesting(false)
                        titleBlock(titleFont: .title3).padding(.leading, 18).padding(.bottom, 16)
                    }
                case .wide:
                    HStack(alignment: .center, spacing: 0) {
                        titleBlock(titleFont: .headline)
                        Spacer(minLength: 0)
                        scaledFan(0.6)
                    }
                    .padding(.leading, 18).padding(.trailing, 12)
                case .small:
                    ZStack(alignment: .bottomTrailing) {
                        titleBlock(titleFont: .subheadline)
                            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                        scaledFan(0.45)
                    }
                    .padding(.leading, 16).padding(.top, 14).padding(.trailing, 8).padding(.bottom, 8)
                }
            }
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(size.labelPrefix)Years ago today: \(summary)")
        .accessibilityAddTraits(.isButton)
    }

    private func titleBlock(titleFont: Font) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(LocalClock.string(today, .dayMonth)).font(.footnote.weight(.semibold)).foregroundStyle(Tokens.textSecondary)
            Text("Years ago today").font(titleFont.weight(.heavy)).tracking(-0.4).foregroundStyle(.white)
                .lineLimit(1).minimumScaleFactor(0.8)
            Text(summary).font(.footnote).foregroundStyle(Tokens.textSecondary).lineLimit(1).minimumScaleFactor(0.8).tabular()
        }
    }

    /// The fan drawn at its full 164 × 130 and scaled to fit the tile.
    private func scaledFan(_ scale: CGFloat) -> some View {
        fan.frame(width: 164, height: 130)
            .scaleEffect(scale)
            .frame(width: 164 * scale, height: 130 * scale)
    }

    private var fan: some View {
        ZStack {
            ForEach(Array(groups.prefix(3).enumerated()), id: \.element.year) { i, g in
                if let a = g.assets.first {
                    let slot = Self.slots[i]
                    AssetImage(id: a.id, thumbhash: a.thumbhash, size: .thumbnail)
                        .frame(width: 92, height: 120)
                        .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
                        .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).strokeBorder(Color.white.opacity(0.25), lineWidth: 1))
                        .overlay(alignment: .bottomLeading) {
                            Text(String(g.year)).font(.caption.weight(.bold)).foregroundStyle(.white).tabular()
                                .padding(.horizontal, 8).frame(height: 22)
                                .background(Color.black.opacity(0.45), in: Capsule())
                                .padding(8)
                        }
                        .shadow(color: .black.opacity(0.45), radius: 12, y: 8)
                        .bob(amplitude: 3, period: 4.5, phase: Double(i) * 0.3)
                        .rotationEffect(.degrees(slot.tilt))
                        .offset(x: slot.x)
                        .zIndex(Double(3 - i))
                }
            }
        }
    }
}
