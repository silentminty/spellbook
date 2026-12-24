import Foundation
import Observation

/// The shared document stores the saved strings, including spell IDs this version can't display.
@MainActor @Observable final class SyncPreferences {
    static let playLabelPrefix = "play.label."

    private let defaults: UserDefaults
    private let domain: String
    /// Counts what arrived for Home: the spells' arrangement and sizes, or the places on the Table.
    private(set) var spellRevision = 0

    init(defaults: UserDefaults = .standard, domain: String = Bundle.main.bundleIdentifier ?? "") {
        self.defaults = defaults
        self.domain = domain
    }

    func read() -> SharedSyncValues {
        let saved = defaults.persistentDomain(forName: domain) ?? [:]
        var names: [String: String] = [:]
        for (key, value) in saved where key.hasPrefix(Self.playLabelPrefix) {
            names[String(key.dropFirst(Self.playLabelPrefix.count))] = value as? String
        }
        return SharedSyncValues(spellOrder: saved[SpellPreferences.orderKey] as? [String],
                                hiddenSpells: saved[SpellPreferences.hiddenKey] as? [String],
                                layout: saved[SpellPreferences.layoutKey] as? String,
                                tablePlaces: (saved[TableMovesStore.key] as? String).flatMap(TableMovesStore.places)?.moves,
                                spellSizes: (saved[SpellPreferences.sizesKey] as? String).flatMap(SpellPreferences.savedSizes),
                                playNames: names)
    }

    func apply(_ values: SharedSyncValues) {
        let saved = read()
        if saved.spellOrder != values.spellOrder ||
            saved.hiddenSpells != values.hiddenSpells || saved.layout != values.layout ||
            saved.tablePlaces != values.tablePlaces || saved.spellSizes != values.spellSizes {
            if saved.spellOrder != values.spellOrder { defaults.set(values.spellOrder, forKey: SpellPreferences.orderKey) }
            if saved.hiddenSpells != values.hiddenSpells { defaults.set(values.hiddenSpells, forKey: SpellPreferences.hiddenKey) }
            if saved.layout != values.layout { defaults.set(values.layout, forKey: SpellPreferences.layoutKey) }
            if saved.tablePlaces != values.tablePlaces {
                if let places = values.tablePlaces {
                    TableMovesStore(store: defaults).save(TableMoves(places))
                } else {
                    defaults.removeObject(forKey: TableMovesStore.key)
                }
            }
            if saved.spellSizes != values.spellSizes {
                if let sizes = values.spellSizes {
                    SpellPreferences(store: defaults).saveSizes(sizes)
                } else {
                    defaults.removeObject(forKey: SpellPreferences.sizesKey)
                }
            }
            spellRevision += 1
        }
        for id in Set(saved.playNames.keys).union(values.playNames.keys) where saved.playNames[id] != values.playNames[id] {
            defaults.set(values.playNames[id], forKey: Self.playLabelPrefix + id)
        }
    }
}
