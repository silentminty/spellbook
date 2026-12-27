import Testing
import Foundation
@testable import SpellBook

struct KeyPermissionTests {
    @Test func listMatchesWhatTheAppUses() {
        let ids = KeyPermission.all.map(\.id)
        #expect(Set(ids).count == ids.count)
        #expect(ids.count == 11)
        #expect(KeyPermission.all.filter(\.required).map(\.id) == ["asset.read", "asset.view", "user.read"])
        #expect(!ids.contains("map.read"))
    }

    /// The order of `Permission` in Immich 3.4.2, which its page for API keys follows.
    @Test func theyStandAsInImmich() {
        #expect(KeyPermission.grouped.map(\.group) == ["asset", "face", "map", "person", "stack", "user"])
        #expect(
            KeyPermission.grouped.map { $0.permissions.map(\.id) } == [
                ["asset.read", "asset.update", "asset.delete", "asset.view", "asset.download"],
                ["face.read"], ["map.search"], ["person.read", "person.statistics"], ["stack.read"], ["user.read"],
            ])
    }

    @Test func whatIsMissingIsNamedNextToTheButton() {
        #expect(ConnectModel.missingNote([:]) == nil)
        #expect(ConnectModel.missingNote(["asset.read": .granted, "stack.read": .unknown]) == nil)
        let optional = ConnectModel.missingNote(["stack.read": .missing, "asset.read": .granted])
        #expect(optional?.contains("stack.read") == true && optional?.contains("You can connect") == true)
        let required = ConnectModel.missingNote(["stack.read": .missing, "asset.view": .missing])
        #expect(required?.contains("asset.view") == true && required?.contains("stack.read") == false)
    }

    @Test func probesNeverTouchRealAssets() {
        for p in KeyPermission.all where p.method != "GET" {
            #expect(p.body?.contains(KeyPermission.nilID) == true)
        }
        for p in KeyPermission.all where p.path.contains("{") { Issue.record("unfilled path \(p.path)") }
    }
}
