import Foundation

/// What `SimilarPhotos` asks for. Tests answer in the server's place.
struct SimilarSource {
    var search: @Sendable (SmartSearchBody) async throws -> SearchAssetsPageDTO
    var details: @Sendable (_ assetID: String) async throws -> AssetDTO
}

/// What one "More like this" page shows: the photos that have been in its middle, and what the server said about them.
///
/// The page's route holds it, so it lasts as long as the page is on a stack, also while the stack is away behind a
/// photo page. The server is asked once for each middle photo and chip, and its answers are kept.
@Observable final class SimilarPhotos {
    struct Step: Equatable {
        var photo: Asset
        var chip: SimilarChip = .anywhere
    }

    enum Failure: Equatable {
        /// The server's machine learning hasn't handled the photo.
        case unseen
        case other(String)
    }

    private struct Question: Hashable {
        let photoID: String
        let chip: SimilarChip
    }

    /// The middle photos, the one on screen last.
    private(set) var steps: [Step]
    /// The results as a grid, in place of the photos around the middle one.
    var showsAll = false
    private var answers: [Question: [Asset]] = [:]
    private var failures: [Question: Failure] = [:]
    /// The people of a middle photo, and its city for one that didn't come with it.
    private var details: [String: AssetDTO] = [:]

    @ObservationIgnored private let source: SimilarSource
    @ObservationIgnored private var asked: Set<Question> = []
    @ObservationIgnored private var askedAbout: Set<String> = []

    init(photo: Asset, source: SimilarSource) {
        steps = [Step(photo: photo)]
        self.source = source
    }

    convenience init(photo: Asset, session: Session) {
        let client = session.client
        self.init(
            photo: photo,
            source: SimilarSource(
                search: { try await client.smartSearch($0) }, details: { try await client.asset($0) }))
    }

    var current: Step { steps[steps.count - 1] }
    private var question: Question { Question(photoID: current.photo.id, chip: current.chip) }

    /// Back has somewhere to go on this page before it leaves it.
    var canStepBack: Bool { showsAll || steps.count > 1 }

    /// Nil until the server has answered for the middle photo and the chosen chip.
    func results(without removed: Set<String>) -> [Asset]? {
        answers[question].map { SimilarRules.results($0, of: current.photo.id, without: removed) }
    }

    var failure: Failure? { failures[question] }

    var chips: [SimilarChip] {
        let detail = details[current.photo.id]
        return SimilarRules.chips(
            chosen: current.chip, city: current.photo.city ?? detail?.exifInfo?.city, people: detail?.people ?? [])
    }

    /// Asks what isn't known yet about the middle photo. The search doesn't wait for the photo's details.
    func load() {
        search()
        describe()
    }

    func retry() {
        asked.remove(question)
        failures[question] = nil
        load()
    }

    /// Moves a result to the middle.
    func move(to photo: Asset) {
        steps.append(Step(photo: photo, chip: SimilarRules.carried(current.chip, to: photo)))
        load()
    }

    func choose(_ chip: SimilarChip) {
        steps[steps.count - 1].chip = chip
        load()
    }

    /// Leaves the grid, or else brings back the middle photo before this one. False when there is nowhere to go.
    @discardableResult func stepBack() -> Bool {
        if showsAll {
            showsAll = false
        } else if steps.count > 1 {
            steps.removeLast()
            load()
        } else {
            return false
        }
        return true
    }

    /// Deleted photos don't come back to the middle. The last one stays, for the page to say what happened.
    func forget(_ removed: Set<String>) {
        let left = steps.filter { !removed.contains($0.photo.id) }
        guard left != steps else { return }
        steps = left.isEmpty ? [steps[0]] : left
        load()
    }

    private func search() {
        let question = question
        guard asked.insert(question).inserted else { return }
        let body = SmartSearchBody(queryAssetId: question.photoID, size: 100, filter: question.chip.filter)
        Task {
            do {
                // An answer that comes late is kept under its own question, so it never shows for another.
                answers[question] = try await source.search(body).items.map(Asset.init(dto:))
            } catch ImmichError.canceled {
                asked.remove(question)
            } catch {
                failures[question] = Self.failure(error)
            }
        }
    }

    private func describe() {
        let id = current.photo.id
        guard askedAbout.insert(id).inserted else { return }
        Task {
            do { details[id] = try await source.details(id) } catch { askedAbout.remove(id) }
        }
    }

    private static func failure(_ error: Error) -> Failure {
        // Immich 3.4.2 answers 400 "Asset <id> has no embedding".
        if case .http(400, let message) = error as? ImmichError, message?.contains("no embedding") == true {
            return .unseen
        }
        return .other(AssetActions.describe(error))
    }
}

extension SimilarPhotos: Hashable {
    nonisolated static func == (a: SimilarPhotos, b: SimilarPhotos) -> Bool { a === b }
    nonisolated func hash(into hasher: inout Hasher) { hasher.combine(ObjectIdentifier(self)) }
}
