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

    /// Fill any unused recent slots from the named people ranked by count.
    nonisolated static func row(named: [PersonInfo], recentIDs: [String]) -> [PersonInfo] {
        let recent = recentIDs.prefix(5).compactMap { id in named.first { $0.id == id } }
        let used = Set(recent.map(\.id))
        return recent + Array(named.lazy.filter { !used.contains($0.id) }.prefix(5 - recent.count))
    }

    func recordOpen(_ personID: String) {
        guard !personID.isEmpty else { return }
        let updated = [personID] + ids.filter { $0 != personID }
        defaults.set(Array(updated.prefix(5)), forKey: key)
    }
}
