import Testing
import Foundation
@testable import immich_native

struct KeyPermissionTests {
    @Test func listMatchesWhatTheAppUses() {
        let ids = KeyPermission.all.map(\.id)
        #expect(Set(ids).count == ids.count)
        #expect(ids.count == 11)
        #expect(KeyPermission.all.filter(\.required).map(\.id) == ["user.read", "asset.read", "asset.view"])
        #expect(!ids.contains("map.read"))
    }

    @Test func groupsKeepOrder() {
        let g = KeyPermission.grouped()
        #expect(g.first?.feature == "Required")
        #expect(g.first { $0.feature == "People" }?.ids == ["person.read", "person.statistics", "face.read"])
        let missing = KeyPermission.all.filter { ["face.read", "stack.read", "person.read"].contains($0.id) }
        #expect(KeyPermission.grouped(missing).map(\.feature) == ["People", "Stacks"])
    }

    @Test func probesNeverTouchRealAssets() {
        for p in KeyPermission.all where p.method != "GET" {
            #expect(p.body?.contains(KeyPermission.nilID) == true)
        }
        for p in KeyPermission.all where p.path.contains("{") { Issue.record("unfilled path \(p.path)") }
    }
}
