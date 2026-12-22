import SwiftUI

/// People over time. Bento: a portrait strip of your most photographed people, one recent photo each, faces on one
/// line; the spotlight moves along every few seconds, widening one and showing their name. Tapping a face opens the
/// People page on that person. The Book keeps the bobbing faces.
struct PeopleOverTimeCard: View {
    let size: SpellTileSize
    @Environment(Session.self) private var session
    @Environment(Router.self) private var router
    @Environment(\.castSpell) private var cast
    @Environment(\.spellBookArt) private var bookArt
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.scenePhase) private var scenePhase
    @State private var portraits: [String: PersonAsset] = [:]
    @State private var focus = 0
    @State private var onScreen = false

    private static let limit = 5

    /// Title over a row of up to five people; `names` puts first names under the faces.
    private func row(_ people: [PersonInfo], avatar: CGFloat, names: Bool) -> some View {
        VStack(alignment: .leading, spacing: names ? 12 : 8) {
            VStack(alignment: .leading, spacing: 2) {
                // The spell's icon, like Years ago today's and Palette's cards: before the count on the large
                // tile, before the title on the wide one (it has no room for another line).
                if size == .large {
                    Label {
                        Text("\(session.people.named.count.formatted()) people")
                    } icon: {
                        Image(systemName: SpellLore.emblem(.peopleOverTime))
                    }
                    .labelStyle(SpellKickerLabelStyle())
                    .font(.footnote.weight(.semibold)).foregroundStyle(Tokens.textSecondary)
                    .lineLimit(1)
                }
                Label {
                    Text("People over time").font((size == .large ? Font.title3 : .headline).weight(.heavy)).tracking(-0.4)
                        .foregroundStyle(.white)
                } icon: {
                    if size != .large {
                        Image(systemName: SpellLore.emblem(.peopleOverTime)).font(.footnote.weight(.semibold))
                            .foregroundStyle(Tokens.textSecondary)
                    }
                }
                .labelStyle(SpellKickerLabelStyle())
                .lineLimit(1).minimumScaleFactor(0.8)
            }
            .padding(.top, size.chipClearance)
            HStack(alignment: .top, spacing: 0) {
                ForEach(Array(people.enumerated()), id: \.element.id) { i, p in
                    VStack(spacing: 6) {
                        face(p, size: avatar, index: i)
                        if names { Text(p.name).font(.caption.weight(.semibold)).foregroundStyle(.white.opacity(0.85)).lineLimit(1) }
                    }
                    .frame(maxWidth: .infinity)
                }
                // Keep the avatars the same size when fewer than five people are named.
                ForEach(0..<max(0, Self.limit - people.count), id: \.self) { _ in Color.clear.frame(maxWidth: .infinity, maxHeight: 1) }
            }
        }
        .padding(.horizontal, 16).padding(.top, 14)
    }

    /// Small tile: three overlapping faces top-leading, the title and first names at the bottom.
    private func stack(_ people: [PersonInfo]) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: -14) {
                ForEach(Array(people.prefix(3).enumerated()), id: \.element.id) { i, p in
                    face(p, size: 48, index: i).zIndex(Double(3 - i))
                }
            }
            Spacer(minLength: 6)
            Label {
                Text("People").font(.subheadline.weight(.heavy)).foregroundStyle(.white)
            } icon: {
                Image(systemName: SpellLore.emblem(.peopleOverTime)).foregroundStyle(Tokens.textSecondary)
            }
            .labelStyle(SpellKickerLabelStyle())
            Text(people.prefix(3).map { $0.name.split(separator: " ").first.map(String.init) ?? $0.name }.joined(separator: ", "))
                .font(.footnote).foregroundStyle(Tokens.textSecondary).lineLimit(1)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .padding(14)
    }

    private func face(_ p: PersonInfo, size: CGFloat, index i: Int) -> some View {
        PersonAvatar(personId: p.id, size: size)
            .overlay(Circle().strokeBorder(Color.white.opacity(0.35), lineWidth: 1.5))
            .bob(amplitude: 4, period: 3.2 + Double(i) * 0.4, phase: Double(i) * 0.3)
    }

    var body: some View {
        if bookArt { faces } else { strip }
    }

    // MARK: Portrait strip (Bento)

    private var stripPeople: [PersonInfo] { Array(session.people.named.prefix(size == .small ? 3 : Self.limit)) }

    private var strip: some View {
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
                            slice(person, focused: index == focus, width: widths[safe: index] ?? 0,
                                  height: geo.size.height, faceWidth: focusWidth * 0.6)
                        }
                    }
                }
            }
            .overlay(alignment: size == .large ? .topTrailing : .topLeading) {
                if size != .wide {
                    Label(size == .large ? "People over time" : "People", systemImage: SpellLore.emblem(.peopleOverTime))
                        .labelStyle(SpellKickerLabelStyle())
                        .font(.caption.weight(.bold)).foregroundStyle(.white)
                        .padding(.horizontal, 10).frame(height: 24)
                        .glassCapsule(fill: 0.14, stroke: 0.25)
                        .padding(size == .large ? .trailing : .leading, 14).padding(.top, 14)
                        .allowsHitTesting(false)
                        .accessibilityHidden(true)
                }
            }
            .clipShape(RoundedRectangle(cornerRadius: size.radius, style: .continuous))
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("\(size.labelPrefix)People over time")
        .onAppear { onScreen = true }
        .onDisappear { onScreen = false }
        .task(id: people.map(\.id)) {
            for person in people where portraits[person.id] == nil {
                if let photo = await session.people.portrait(for: person.id) {
                    portraits[person.id] = photo
                }
            }
        }
        .task(id: SpotlightKey(go: onScreen && !reduceMotion && scenePhase == .active, count: people.count)) {
            guard onScreen, !reduceMotion, scenePhase == .active, people.count > 1 else { return }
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

    private func slice(_ person: PersonInfo, focused: Bool, width: CGFloat, height: CGFloat, faceWidth: CGFloat) -> some View {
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
                Text(person.name.split(separator: " ").first.map(String.init) ?? person.name)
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

    // MARK: Bobbing faces (Book)

    private var faces: some View {
        let people = Array(session.people.named.prefix(Self.limit))
        return Button {
            cast(.peopleOverTime)
        } label: {
            SpellCardShell(size: size) {
                switch size {
                case .large: row(people, avatar: 60, names: true)
                case .wide: row(people, avatar: 42, names: false)
                case .small: stack(people)
                }
            }
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(size.labelPrefix)People over time: \(people.map(\.name).joined(separator: ", "))")
        .accessibilityAddTraits(.isButton)
    }
}
