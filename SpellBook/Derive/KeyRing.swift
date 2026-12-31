import CoreGraphics

/// The ring of keys on Settings' key page: where each key hangs, and what the box under them says.
nonisolated enum KeyRing {
    struct Key: Identifiable {
        let permission: KeyPermission
        /// Degrees clockwise from hanging straight down.
        let angle: Double
        var id: String { permission.id }
    }

    /// The drawing's size, and the middle of the ring in it.
    static let size = CGSize(width: 272, height: 268)
    static let center = CGPoint(x: 136, y: 104)
    /// Between two neighboring keys, in degrees.
    static let step = 24.5
    /// A key is tapped at its teeth: keys are far enough apart there for targets that don't overlap.
    static let targetRadius: CGFloat = 106

    /// The required keys hang at the bottom, the optional ones to both sides of them, one each in turn.
    static let keys: [Key] = (KeyPermission.requiredOnes + KeyPermission.optionalOnes).enumerated().map {
        index, permission in
        let slot = index % 2 == 1 ? (index + 1) / 2 : -index / 2
        return Key(permission: permission, angle: Double(slot) * step)
    }

    /// The middle of a key's tap target.
    static func target(of key: Key) -> CGPoint {
        let angle = key.angle * .pi / 180
        return CGPoint(x: center.x - targetRadius * sin(angle), y: center.y + targetRadius * cos(angle))
    }

    /// The key picked by a tap, or else the first missing one.
    static func shown(picked: String?, statuses: [String: KeyPermission.Status]) -> Key? {
        keys.first { $0.id == picked } ?? keys.first { statuses[$0.id] == .missing }
    }

    /// The box's two lines: a key's name and what it does, or how many of them are granted.
    static func words(for key: Key?, statuses: [String: KeyPermission.Status]) -> (name: String, use: String) {
        guard let permission = key?.permission else {
            let granted = keys.count { statuses[$0.id] == .granted }
            return (
                statuses.isEmpty ? "checking…" : "\(granted) of \(keys.count)",
                "Three it can't open without, eight that each add a feature."
            )
        }
        if statuses[permission.id] == .missing {
            let effect = permission.missingEffect ?? "SpellBook can't open without it"
            return (permission.id, "Missing: \(effect).")
        }
        return (permission.id, permission.use + (permission.required ? ". Required." : "."))
    }
}
