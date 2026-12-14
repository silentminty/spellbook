import SwiftUI

/// Years ago today: today's date, how many years and photos, and a small fan with one card per year.
struct YearsAgoTodayCard: View {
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
            SpellCardShell(height: 170) {
                HStack(alignment: .top, spacing: 0) {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(LocalClock.string(today, .dayMonth)).font(.footnote.weight(.semibold)).foregroundStyle(Tokens.textSecondary)
                        Text("Years ago today").font(.title3.weight(.heavy)).tracking(-0.4).foregroundStyle(.white)
                        Text(summary).font(.footnote).foregroundStyle(Tokens.textSecondary).tabular()
                    }
                    .frame(width: 140, alignment: .leading)
                    Spacer(minLength: 0)
                    fan.frame(width: 164, height: 130)
                }
                .padding(.leading, 18).padding(.top, 18).padding(.trailing, 14)
            }
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Years ago today: \(summary)")
        .accessibilityAddTraits(.isButton)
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
