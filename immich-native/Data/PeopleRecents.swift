import Foundation

/// Device-local history of the last five people opened on a server.
struct PeopleRecents {
    private let defaults: UserDefaults
    private let key: String

    init(server: URL, defaults: UserDefaults = .standard) {
        self.defaults = defaults
        key = "people.recents.\(server.absoluteString)"
    }

    var ids: [String] { defaults.stringArray(forKey: key) ?? [] }

    func recordOpen(_ personID: String) {
        guard !personID.isEmpty else { return }
        let updated = [personID] + ids.filter { $0 != personID }
        defaults.set(Array(updated.prefix(5)), forKey: key)
    }
}
