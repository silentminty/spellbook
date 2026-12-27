import SwiftUI

/// People over time as a photo-booth strip: the four most photographed named people, one recent photo each.
/// Awake, the strip straightens a little. A tap on a face opens the People page on that person, as on the
/// Bento tile. Drawn on a 78 × 286 sheet.
struct TableStrip: View, Equatable {
    /// Up to four named people, the most photographed first.
    let people: [PersonInfo]
    let size: CGSize
    let wake: TableWake
    let onOpen: (PersonInfo) -> Void

    @Environment(Session.self) private var session
    @Environment(\.stationaryTable) private var stationary
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var portraits: [String: PersonAsset] = [:]

    /// Everything but `onOpen`: the strip is only worked out again when it has something else to show.
    nonisolated static func == (a: TableStrip, b: TableStrip) -> Bool {
        a.wake == b.wake && a.size == b.size && a.people == b.people
    }

    var body: some View {
        let height = people.isEmpty ? 0 : (286 - 12 - CGFloat(people.count - 1) * 5) / CGFloat(people.count)
        VStack(spacing: 5) {
            ForEach(people) { person in
                frame(person).frame(width: 66, height: height).clipped()
            }
        }
        .padding(6)
        .frame(width: 78, height: 286, alignment: .top)
        .background(Color(hex: 0xF7F3EA))
        .background { TableShadow(drop: wake.isOpen ? 14 : 7) }
        .tableSheet(78, 286, in: size)
        .contentShape(Rectangle())
        .onKeyPress(keys: [.return, .space]) { _ in
            guard stationary, let person = people.first else { return .ignored }
            onOpen(person)
            return .handled
        }
        .onTapGesture(coordinateSpace: .local) { point in
            guard !people.isEmpty, size.height > 0 else { return }
            let index = Int(point.y / size.height * CGFloat(people.count))
            onOpen(people[min(people.count - 1, max(0, index))])
        }
        .rotationEffect(.degrees(wake.isOpen ? 4 : 0))
        .animation(reduceMotion ? nil : wake.motion, value: wake.isOpen)
        .task(id: people.map(\.id)) {
            for person in people where portraits[person.id] == nil {
                if let photo = await session.people.portrait(for: person.id) {
                    portraits[person.id] = photo
                }
            }
        }
    }

    @ViewBuilder private func frame(_ person: PersonInfo) -> some View {
        if let photo = portraits[person.id] {
            PeoplePortraitImage(photo: photo, personID: person.id, faceWidth: 40, faceLine: 0.42)
        } else {
            // The person's face while their photo is on the way, or if it can't be had.
            StripFace(personID: person.id)
        }
    }
}

/// A person's thumbnail filling a frame of the strip, without the blur the People page puts over it.
private struct StripFace: View {
    let personID: String
    @Environment(Session.self) private var session
    @State private var loaded: UIImage?

    var body: some View {
        Color(hex: 0x2A3047)
            .overlay {
                if let image = loaded ?? session.pipeline.cachedPerson(personID) {
                    Image(uiImage: image).resizable().scaledToFill()
                }
            }
            .task(id: personID) { loaded = try? await session.pipeline.personThumbnail(personID) }
    }
}
