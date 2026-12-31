/// A page of Settings.
nonisolated enum SettingsPage: Hashable, Sendable {
    case home, key, cloud, motion, echoes, smallPrint, developer, signOut

    func title(isSample: Bool) -> String {
        switch self {
        case .home: "home town"
        case .key: "your key"
        case .cloud: "icloud"
        case .motion: "motion"
        case .echoes: "echoes"
        case .smallPrint: "small print"
        case .developer: "developer"
        case .signOut: isSample ? "leave them?" : "sign out?"
        }
    }
}

/// What the list in Settings says: the name, the line about the server and one line per setting.
nonisolated enum SettingsList {
    enum Cloud: Sendable { case inSync, off, full, updateNeeded }

    struct Values {
        var userName: String? = nil
        var host = ""
        var isHTTP = false
        var isSample = false
        /// Empty until the check has answered.
        var permissions: [String: KeyPermission.Status] = [:]
        var hasHome = false
        /// Nil while its name is unknown.
        var homeCity: String? = nil
        var cloud = Cloud.inSync
        var tileMotion = true
        /// Whether Echoes may use cellular data. Nil while Echoes is put away.
        var echoesCellular: Bool? = nil
        var appVersion = ""
        var hasWhatsNew = false
        /// Nil while the app doesn't know it.
        var trashCount: Int? = nil
        var devUnlocked = false
    }

    enum Item: Hashable, Sendable {
        case page(SettingsPage)
        case whatsNew, trash
    }

    struct Line: Equatable, Identifiable, Sendable {
        let item: Item
        let title: String
        var value = ""
        var id: Item { item }
    }

    enum Mark: Sendable { case none, check, cross, openLock }

    struct ServerLine: Equatable, Sendable {
        let text: String
        let mark: Mark
        /// What a tap opens.
        let page: SettingsPage
    }

    static func name(_ values: Values) -> String {
        if values.isSample { return "sample spellbook" }
        guard let first = values.userName?.split(separator: " ").first else { return "your spellbook" }
        return "\(first.lowercased())'s spellbook"
    }

    private static func missing(
        _ permissions: [String: KeyPermission.Status], from list: [KeyPermission] = KeyPermission.all
    ) -> Int {
        list.count { permissions[$0.id] == .missing }
    }

    static func serverLine(_ values: Values) -> ServerLine {
        if values.isSample {
            return ServerLine(text: "Photos that come with SpellBook", mark: .none, page: .smallPrint)
        }
        let host = values.host
        if missing(values.permissions, from: KeyPermission.requiredOnes) > 0 {
            return ServerLine(text: "\(host), can't open everything", mark: .cross, page: .key)
        }
        let optional = missing(values.permissions, from: KeyPermission.optionalOnes)
        if optional > 0 {
            let words = optional == 1 ? "one key is missing" : "\(optional) keys are missing"
            return ServerLine(text: "\(host), \(words)", mark: .cross, page: .key)
        }
        if values.isHTTP { return ServerLine(text: "\(host), not encrypted", mark: .openLock, page: .smallPrint) }
        let checked = KeyPermission.all.allSatisfy { values.permissions[$0.id] == .granted }
        return ServerLine(text: host, mark: checked ? .check : .none, page: .smallPrint)
    }

    static func keyValue(_ permissions: [String: KeyPermission.Status]) -> String {
        if permissions.isEmpty { return "checking…" }
        let count = missing(permissions)
        if count > 0 { return count == 1 ? "one is missing" : "\(count) are missing" }
        let checked = KeyPermission.all.allSatisfy { permissions[$0.id] == .granted }
        return checked ? "opens everything" : "couldn't check"
    }

    /// What to do about missing permissions, under them on the key's page.
    static func missingNote(_ permissions: [String: KeyPermission.Status]) -> String? {
        let count = missing(permissions)
        guard count > 0 else { return nil }
        let add =
            "Add \(count == 1 ? "it" : "them") to your key in Immich web › Account Settings › API Keys, then check again."
        return missing(permissions, from: KeyPermission.requiredOnes) > 0 ? add : "Everything else works. " + add
    }

    static func lines(_ values: Values) -> [Line] {
        var lines: [Line] = []
        func add(_ item: Item, _ title: String, _ value: String = "") {
            lines.append(Line(item: item, title: title, value: value))
        }
        add(.page(.home), "Home town", values.hasHome ? values.homeCity ?? "Chosen" : "Not found yet")
        if !values.isSample {
            add(.page(.key), "Your key", keyValue(values.permissions))
            let cloud =
                switch values.cloud {
                case .inSync: "in sync"
                case .off: "off"
                case .full: "full"
                case .updateNeeded: "update needed"
                }
            add(.page(.cloud), "iCloud", cloud)
        }
        add(.page(.motion), "Motion", values.tileMotion ? "on" : "off")
        if let cellular = values.echoesCellular {
            add(.page(.echoes), "Echoes", cellular ? "cellular too" : "Wi-Fi only")
        }
        if values.hasWhatsNew { add(.whatsNew, "What's new", values.appVersion) }
        let trash = values.trashCount.map { $0 == 1 ? "1 photo" : "\($0) photos" }
        add(.trash, "Trash", trash ?? "")
        add(.page(.smallPrint), "Small print")
        if values.devUnlocked { add(.page(.developer), "Developer") }
        add(.page(.signOut), values.isSample ? "Leave sample photos" : "Sign out")
        return lines
    }
}
