import CoreGraphics
import Foundation

/// Where people's faces are in their photos, as `/faces` answered. Search results have no positions, so each photo is
/// asked for once, when a page comes near it. The answers are kept in a file per person, apart from the long photo list.
final class FacePositions {
    typealias Ask = @Sendable (String) async throws -> [FaceDTO]

    /// No box: the server was asked and has no face of this person in the photo.
    nonisolated struct Answer: Codable, Equatable, Sendable {
        var box: CGRect?
    }

    private let folder: URL
    private let saveEvery: Int
    private let isAllowed: () async -> Bool
    private let ask: Ask
    /// Person id, then photo id.
    private var answers: [String: [String: Answer]] = [:]
    private var unsaved: [String: Int] = [:]
    /// The last write, so that writes stay in order.
    private var writing: Task<Void, Never>?

    init(folder: URL, saveEvery: Int = 200, isAllowed: @escaping () async -> Bool, ask: @escaping Ask) {
        self.folder = folder
        self.saveEvery = saveEvery
        self.isAllowed = isAllowed
        self.ask = ask
    }

    /// What is in memory; `load` reads what was saved.
    func known(for personID: String) -> [String: Answer] { answers[personID] ?? [:] }

    func load(_ personID: String) async {
        guard answers[personID] == nil else { return }
        let saved = await Self.read(file(personID))
        if answers[personID] == nil { answers[personID] = saved }
    }

    /// Asks about these photos in their order, a few at a time, and skips those that were answered before.
    /// Canceling it stops the asking; what has arrived stays and is saved.
    func lookUp(_ photos: [String], of personID: String) async {
        await load(personID)
        let known = known(for: personID)
        let missing = photos.filter { known[$0] == nil }
        guard !missing.isEmpty, await isAllowed() else { return }
        await withTaskGroup(of: (String, Answer?).self) { group in
            var waiting = missing.makeIterator()
            func askNext() {
                guard !Task.isCancelled, let photo = waiting.next() else { return }
                group.addTask { [ask] in
                    guard let faces = try? await ask(photo) else { return (photo, nil) }
                    let own = faces.filter { $0.person?.id == personID }
                    return (photo, Answer(box: PersonAsset.largestFaceBox(in: own)))
                }
            }
            for _ in 0..<4 { askNext() }
            for await (photo, answer) in group {
                if let answer { record(answer, photo: photo, personID: personID) }
                askNext()
            }
        }
        save(personID)
    }

    private func record(_ answer: Answer, photo: String, personID: String) {
        answers[personID, default: [:]][photo] = answer
        unsaved[personID, default: 0] += 1
        if unsaved[personID, default: 0] >= saveEvery { save(personID) }
    }

    private func save(_ personID: String) {
        guard unsaved[personID, default: 0] > 0, let current = answers[personID] else { return }
        unsaved[personID] = 0
        writing = Task { [previous = writing, file = file(personID)] in
            await previous?.value
            await Self.write(current, to: file)
        }
    }

    /// Everything handed over for saving is in its file.
    func finishSaving() async { await writing?.value }

    private func file(_ personID: String) -> URL { folder.appending(path: "faces-\(personID).json") }

    @concurrent nonisolated private static func read(_ file: URL) async -> [String: Answer] {
        (try? Data(contentsOf: file)).flatMap { try? JSONDecoder().decode([String: Answer].self, from: $0) } ?? [:]
    }

    @concurrent nonisolated private static func write(_ answers: [String: Answer], to file: URL) async {
        guard let data = try? JSONEncoder().encode(answers) else { return }
        try? data.write(to: file, options: .atomic)
    }
}
