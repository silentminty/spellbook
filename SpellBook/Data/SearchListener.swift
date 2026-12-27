import FoundationModels

/// The on-device language model, as far as Search needs it. Tests answer in its place.
protocol SearchListener {
    /// Whether it can answer now. It changes: Apple Intelligence can be turned off, or its model still be loading.
    var isAvailable: Bool { get }
    /// What `words` say about time, and about what the photo shows.
    func understand(_ words: String) async throws -> SearchAnswer
}

/// Apple's model. Nothing leaves the device, and neither the words nor the answer are logged.
struct AppleSearchListener: SearchListener {
    var isAvailable: Bool { SystemLanguageModel.default.availability == .available }

    func understand(_ words: String) async throws -> SearchAnswer { try await Self.ask(words) }

    @Generable
    nonisolated struct Answer {
        @Guide(description: "The words about when the photo was taken, copied exactly from the text. Empty if none.")
        var time: String
        @Guide(description: "What can be seen in the photo, in 1 to 4 words. No names, places or dates.")
        var shows: String
    }

    nonisolated private static let instructions = """
        Someone describes a photo they are looking for. Answer with two things. time: their words about when, copied \
        exactly, or nothing if they don't say when. shows: what can be seen in the photo, in 1 to 4 words, without \
        names of people, places or dates. Never add anything they didn't say.
        """

    @concurrent nonisolated private static func ask(_ words: String) async throws -> SearchAnswer {
        // A session remembers what it was asked, so each search has its own.
        let session = LanguageModelSession(instructions: instructions)
        let response = try await session.respond(
            to: words, generating: Answer.self,
            options: GenerationOptions(samplingMode: .greedy, maximumResponseTokens: 100))
        return SearchAnswer(time: response.content.time, shows: response.content.shows)
    }
}
