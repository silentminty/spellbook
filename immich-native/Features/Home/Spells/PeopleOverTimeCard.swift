import SwiftUI

/// People over time: a portrait strip of your most photographed people, one recent photo each, faces on one
/// line; the spotlight moves along every few seconds, widening one and showing their name. Tapping a face opens the
/// People page on that person.
struct PeopleOverTimeCard: View {
    let size: SpellTileSize
    @Environment(Session.self) private var session
    @Environment(Router.self) private var router
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.motionRests) private var rests
    @State private var portraits: [String: PersonAsset] = [:]
    @State private var focus = 0
    @State private var onScreen = false

    private static let limit = 5

    // MARK: Portrait strip

    private var stripPeople: [PersonInfo] { Array(session.people.named.prefix(size == .small ? 3 : Self.limit)) }

    var body: some View {
        let people = stripPeople
        return SpellCardShell(size: size, glass: false) {
            HStack(spacing: 0) {
                if size == .wide {
                    VStack(alignment: .leading, spacing: 2) {
                        Label("People", systemImage: SpellLore.emblem(.peopleOverTime))
                            .labelStyle(SpellKickerLabelStyle())
                            .font(.footnote.weight(.semibold)).foregroundStyle(Tokens.textSecondary)
                        Text("People over time").font(.headline.weight(.heavy)).tracking(-0.4).foregroundStyle(.white)
                            .lineLimit(2).minimumScaleFactor(0.8)
                    }
                    .padding(.horizontal, 14)
                    .frame(width: 124, alignment: .leading)
                    .frame(maxHeight: .infinity)
                    .background(Tokens.solidGlass)
                    .accessibilityHidden(true)
                }
                GeometryReader { geo in
                    let widths = Self.sliceWidths(count: people.count, total: geo.size.width, focus: focus)
                    let focusWidth = widths.max() ?? geo.size.width
                    HStack(spacing: 0) {
                        ForEach(Array(people.enumerated()), id: \.element.id) { index, person in
                            slice(
                                person, focused: index == focus, width: widths[safe: index] ?? 0,
                                height: geo.size.height, faceWidth: focusWidth * 0.6)
                        }
                    }
                }
            }
            .overlay(alignment: .topLeading) {
                if size != .wide {
                    Label(
                        size == .large ? "People over time" : "People", systemImage: SpellLore.emblem(.peopleOverTime)
                    )
                    .labelStyle(SpellKickerLabelStyle())
                    .font(.caption.weight(.bold)).foregroundStyle(.white)
                    .padding(.horizontal, 10).frame(height: 24)
                    .glassCapsule(fill: 0.14, stroke: 0.25)
                    .padding(.leading, 14).padding(.top, 14)
                    .allowsHitTesting(false)
                    .accessibilityHidden(true)
                }
            }
            .clipShape(RoundedRectangle(cornerRadius: size.radius, style: .continuous))
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("People over time")
        .onAppear { onScreen = true }
        .onDisappear { onScreen = false }
        .task(id: people.map(\.id)) {
            for person in people where portraits[person.id] == nil {
                if let photo = await session.people.portrait(for: person.id) {
                    portraits[person.id] = photo
                }
            }
        }
        .task(id: SpotlightKey(go: onScreen && !rests && !reduceMotion && scenePhase == .active, count: people.count)) {
            guard onScreen, !rests, !reduceMotion, scenePhase == .active, people.count > 1 else { return }
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(3.2))
                guard !Task.isCancelled else { return }
                withAnimation(.spring(duration: 0.9, bounce: 0.15)) { focus = (focus + 1) % people.count }
            }
        }
    }

    private struct SpotlightKey: Equatable { let go: Bool; let count: Int }

    /// The focused slice gets 2.6 shares of the width, the others one each.
    nonisolated static func sliceWidths(count: Int, total: CGFloat, focus: Int) -> [CGFloat] {
        guard count > 0 else { return [] }
        guard count > 1 else { return [total] }
        let share = total / (CGFloat(count - 1) + 2.6)
        return (0..<count).map { $0 == focus % count ? share * 2.6 : share }
    }

    private func slice(_ person: PersonInfo, focused: Bool, width: CGFloat, height: CGFloat, faceWidth: CGFloat)
        -> some View
    {
        Button {
            Haptics.tap()
            router.push(.people(person.id))
        } label: {
            ZStack(alignment: .bottom) {
                Group {
                    if let photo = portraits[person.id] {
                        PeoplePortraitImage(photo: photo, personID: person.id, faceWidth: faceWidth, faceLine: 0.42)
                            .transition(.opacity)
                    } else {
                        PeoplePortraitLoading(personID: person.id)
                    }
                }
                .frame(width: width, height: height)
                LinearGradient(colors: [.clear, .black.opacity(0.75)], startPoint: .center, endPoint: .bottom)
                    .allowsHitTesting(false)
                Text(SpellSubtitle.firstName(person.name))
                    .font((size == .wide ? Font.caption : .footnote).weight(.heavy))
                    .foregroundStyle(.white)
                    .lineLimit(1).fixedSize()
                    .padding(.bottom, 9)
                    .opacity(focused ? 1 : 0)
            }
            .frame(width: width, height: height)
            .clipped()
            .overlay(alignment: .trailing) { Rectangle().fill(.black.opacity(0.85)).frame(width: 1) }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(person.displayName)
        .accessibilityHint("Opens People over time on \(person.displayName)")
    }
}
