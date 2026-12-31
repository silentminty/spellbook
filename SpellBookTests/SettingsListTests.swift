import Testing

@testable import SpellBook

struct SettingsListTests {
    private static func key(missing: Set<String> = [], unknown: Set<String> = []) -> [String: KeyPermission.Status] {
        Dictionary(
            uniqueKeysWithValues: KeyPermission.all.map {
                ($0.id, missing.contains($0.id) ? .missing : unknown.contains($0.id) ? .unknown : .granted)
            })
    }

    private static func values() -> SettingsList.Values {
        SettingsList.Values(
            userName: "Maya Lind", host: "photos.example.com", permissions: key(), hasHome: true, homeCity: "Chicago",
            appVersion: "1.1", hasWhatsNew: true)
    }

    private func value(_ values: SettingsList.Values, _ item: SettingsList.Item) -> String? {
        SettingsList.lines(values).first { $0.item == item }?.value
    }

    @Test func theLinesComeInOrder() {
        let lines = SettingsList.lines(Self.values())
        #expect(
            lines.map(\.title) == [
                "Home town", "Your key", "iCloud", "Motion", "What's new", "Trash", "Small print", "Sign out",
            ])
        #expect(lines.map(\.value) == ["Chicago", "opens everything", "in sync", "on", "1.1", "", "", ""])
    }

    @Test func theSamplePhotosHaveNoKeyAndNoICloud() {
        var values = Self.values()
        values.isSample = true
        #expect(
            SettingsList.lines(values).map(\.title) == [
                "Home town", "Motion", "What's new", "Trash", "Small print", "Leave sample photos",
            ])
        #expect(SettingsList.name(values) == "sample spellbook")
        #expect(
            SettingsList.serverLine(values)
                == .init(text: "Photos that come with SpellBook", mark: .none, page: .smallPrint))
    }

    @Test func developerStandsBeforeSigningOut() {
        var values = Self.values()
        values.devUnlocked = true
        #expect(SettingsList.lines(values).map(\.title).suffix(3) == ["Small print", "Developer", "Sign out"])
    }

    @Test func theValuesFollowWhatTheyAreMadeFrom() {
        var values = Self.values()
        values.homeCity = nil
        #expect(value(values, .page(.home)) == "Chosen")
        values.hasHome = false
        #expect(value(values, .page(.home)) == "Not found yet")
        for (cloud, word) in [
            (SettingsList.Cloud.off, "off"), (.full, "full"), (.updateNeeded, "update needed"),
        ] {
            values.cloud = cloud
            #expect(value(values, .page(.cloud)) == word)
        }
        values.tileMotion = false
        #expect(value(values, .page(.motion)) == "off")
        #expect(value(values, .page(.echoes)) == nil)
        values.echoesCellular = false
        #expect(value(values, .page(.echoes)) == "Wi-Fi only")
        values.echoesCellular = true
        #expect(value(values, .page(.echoes)) == "cellular too")
        values.hasWhatsNew = false
        #expect(value(values, .whatsNew) == nil)
        values.trashCount = 1
        #expect(value(values, .trash) == "1 photo")
        values.trashCount = 12
        #expect(value(values, .trash) == "12 photos")
    }

    @Test func theKeyValueCountsWhatIsMissing() {
        #expect(SettingsList.keyValue([:]) == "checking…")
        #expect(SettingsList.keyValue(Self.key()) == "opens everything")
        #expect(SettingsList.keyValue(Self.key(unknown: ["face.read"])) == "couldn't check")
        #expect(SettingsList.keyValue(Self.key(missing: ["face.read"])) == "one is missing")
        #expect(SettingsList.keyValue(Self.key(missing: ["face.read", "asset.view", "stack.read"])) == "3 are missing")
    }

    @Test func theNameIsTheFirstWordOfTheUsers() {
        var values = Self.values()
        #expect(SettingsList.name(values) == "maya's spellbook")
        values.userName = ""
        #expect(SettingsList.name(values) == "your spellbook")
        values.userName = nil
        #expect(SettingsList.name(values) == "your spellbook")
    }

    @Test func theServerLineTakesTheFirstThatApplies() {
        var values = Self.values()
        values.isHTTP = true
        values.permissions = Self.key(missing: ["asset.view", "face.read"])
        #expect(
            SettingsList.serverLine(values)
                == .init(text: "photos.example.com, can't open everything", mark: .cross, page: .key))
        values.permissions = Self.key(missing: ["face.read"])
        #expect(
            SettingsList.serverLine(values)
                == .init(text: "photos.example.com, one key is missing", mark: .cross, page: .key))
        values.permissions = Self.key(missing: ["face.read", "stack.read", "map.search"])
        #expect(SettingsList.serverLine(values).text == "photos.example.com, 3 keys are missing")
        values.permissions = Self.key()
        #expect(
            SettingsList.serverLine(values)
                == .init(text: "photos.example.com, not encrypted", mark: .openLock, page: .smallPrint))
        values.isHTTP = false
        #expect(
            SettingsList.serverLine(values) == .init(text: "photos.example.com", mark: .check, page: .smallPrint))
        values.permissions = [:]
        #expect(SettingsList.serverLine(values).mark == .none)
        values.permissions = Self.key(unknown: ["user.read"])
        #expect(SettingsList.serverLine(values).mark == .none)
    }

    @Test func theNoteSaysWhetherTheRestWorks() {
        let add = "to your key in Immich web › Account Settings › API Keys, then check again."
        #expect(SettingsList.missingNote(Self.key()) == nil)
        #expect(SettingsList.missingNote(Self.key(missing: ["face.read"])) == "Everything else works. Add it \(add)")
        #expect(SettingsList.missingNote(Self.key(missing: ["asset.read", "face.read"])) == "Add them \(add)")
    }

    @Test @MainActor func settingsOpensOnItsList() {
        let router = Router()
        router.settingsPage = .key
        router.push(.trash)
        #expect(router.settingsPage == .key)
        router.push(.settings)
        #expect(router.settingsPage == nil)
    }
}
