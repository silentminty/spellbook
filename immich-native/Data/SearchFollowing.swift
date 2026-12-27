import Foundation

/// The bubbles that follow one search's selection (see `SearchFollowUps`), and where they are on the page.
@Observable final class SearchFollowing {
    /// What goes with the selection; nil when nothing selected can be counted, and the first bubbles stay.
    private(set) var bubbles: [SearchBubble]?
    /// The selection they go with.
    private(set) var selection: SearchFollowUps.Selection?
    /// The bubbles above the sheet; nil while there is no sheet.
    var board: SearchBubbleBoard?
    /// The photos of the person asked for last, kept as long as the search is open.
    @ObservationIgnored private var person: (id: String, photos: [PersonAsset])?

    /// Works out what goes with `selection`. `photos` asks for a person's photos; it is called only for a selected
    /// person, after `pause`, so that a name passed by while typing asks nothing. Cancel the task when the selection
    /// changes: a late answer is then dropped.
    func follow(
        _ selection: SearchFollowUps.Selection?, start: SearchBubbles.Input, first: [SearchBubble],
        pause: Duration = .milliseconds(450), photos: (String) async throws -> [PersonAsset]
    ) async {
        guard let selection else { return answer(nil, for: nil) }
        if let id = selection.people.first, !selection.people.contains(person?.id ?? "") {
            do {
                try await Task.sleep(for: pause)
                person = (id, try await photos(id))
            } catch {
                // Without the list nothing is known about them: the first bubbles stay.
                if !Task.isCancelled { answer(nil, for: selection) }
                return
            }
        }
        guard !Task.isCancelled else { return }
        let listed = selection.people.isEmpty ? nil : person
        let made = await Self.make(
            .init(
                start: start, bubbles: first, selection: selection, personID: listed?.id, personPhotos: listed?.photos)
        )
        guard !Task.isCancelled else { return }
        answer(made, for: selection)
    }

    private func answer(_ made: [SearchBubble]?, for asked: SearchFollowUps.Selection?) {
        bubbles = made
        selection = asked
    }

    @concurrent nonisolated private static func make(_ input: SearchFollowUps.Input) async -> [SearchBubble] {
        SearchFollowUps.make(input)
    }
}
