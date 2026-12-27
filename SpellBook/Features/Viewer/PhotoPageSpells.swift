import Foundation
import Observation

/// The spells on a photo page: what the star and the arc show, and whether they are out.
@Observable final class PhotoPageSpells {
    /// Off for now: the photo page has no star, and nothing looks for a photo's spells.
    static let isOffered = false

    /// What fits a photo as far as the device knows by now.
    struct Found: Equatable {
        let photoID: String
        let spells: [PhotoSpell]
        /// The photo's details are here, and with them the names of its people.
        let knowsPeople: Bool
    }

    private(set) var shown: [PhotoSpell] = []
    /// The photo that `shown` belongs to. During a swipe the arc keeps the last photo's spells for a moment.
    private(set) var photoID: String?
    private(set) var isOut = false
    /// What was out before a late spell joined and moved the others. For a moment a tap still means the spell that was there.
    private(set) var beforeLateOne: [PhotoSpell]?

    /// The star brought them out on this page. A page that opens again after a spell has them out already.
    /// Kept here because a view's `@State` that is only read once they are out would still have its old value then.
    @ObservationIgnored private(set) var comeOut = false
    @ObservationIgnored private var waiting: Task<Void, Never>?
    @ObservationIgnored private var settling: Task<Void, Never>?
    /// How long the next photo's spells wait for names, so that they come out together.
    private let patience: Duration
    private let settlingTime: Duration

    init(patience: Duration = .milliseconds(250), settlingTime: Duration = .milliseconds(500)) {
        self.patience = patience
        self.settlingTime = settlingTime
    }

    func take(_ found: Found) {
        waiting?.cancel()
        waiting = nil
        let isAnotherPhoto = found.photoID != photoID
        guard isOut, isAnotherPhoto, !found.knowsPeople else { return show(found) }
        waiting = Task { [weak self, patience] in
            do { try await Task.sleep(for: patience) } catch { return }
            self?.show(found)
        }
    }

    func bringOut() {
        guard !shown.isEmpty else { return }
        comeOut = true
        isOut = true
    }

    /// The page closes for a spell and will open again with these out.
    func stayOut() { comeOut = false }

    func putAway() {
        isOut = false
        beforeLateOne = nil
    }

    private func show(_ found: Found) {
        let before = shown
        let movesOthers = isOut && found.photoID == photoID && found.spells.map(\.id) != before.map(\.id)
        settling?.cancel()
        photoID = found.photoID
        if shown != found.spells { shown = found.spells }
        if found.spells.isEmpty { return putAway() }
        if beforeLateOne != nil || movesOthers { beforeLateOne = movesOthers ? before : nil }
        guard movesOthers else { return }
        settling = Task { [weak self, settlingTime] in
            do { try await Task.sleep(for: settlingTime) } catch { return }
            self?.beforeLateOne = nil
        }
    }
}
