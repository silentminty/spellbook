import Testing
import Foundation
@testable import SpellBook

struct KeyPermissionTests {
    @Test func groupsCoverEveryPermissionOnceInImmichOrder() {
        let required = KeyPermission.requiredOnes.map(\.id)
        let optional = KeyPermission.optionalOnes.map(\.id)
        #expect(required == ["asset.read", "asset.view", "user.read"])
        #expect(
            optional == [
                "asset.update", "asset.delete", "asset.download", "face.read",
                "map.search", "person.read", "person.statistics", "stack.read",
            ])
        #expect(KeyPermission.all.count == 11)
        #expect(Set(required + optional) == Set(KeyPermission.all.map(\.id)))
    }

    @Test func eachOptionalPermissionExplainsWhatIsLost() {
        for permission in KeyPermission.optionalOnes {
            #expect(permission.missingEffect?.isEmpty == false)
            #expect(
                ConnectModel.missingNote([permission.id: .missing])
                    == "No \(permission.id): \(permission.missingEffect ?? "").")
        }
        #expect(
            ConnectModel.missingNote(["asset.delete": .missing])
                == "No asset.delete: you can't delete or restore photos.")
    }

    @Test @MainActor func everythingGranted() {
        let model = ConnectModel(prefill: "https://photos.example.com", message: "Key rejected")
        model.permissions = Dictionary(
            uniqueKeysWithValues: KeyPermission.all.map { ($0.id, KeyPermission.Status.granted) })
        #expect(model.missingNote == nil)
        #expect(model.buttonTitle == "Connect")
    }

    @Test @MainActor func requiredTakesPriority() {
        let model = ConnectModel(prefill: "https://photos.example.com", message: "Key rejected")
        model.permissions = ["stack.read": .missing, "asset.view": .missing]
        #expect(model.missingNote == "asset.view is required. Add it to the key in Immich, then check again.")
        #expect(model.buttonTitle == "Check again")
        model.permissions["asset.read"] = .missing
        #expect(
            model.missingNote
                == "asset.read and asset.view are required. Add them to the key in Immich, then check again.")
        #expect(model.buttonTitle == "Check again")
    }

    @Test @MainActor func optionalOnly() {
        let model = ConnectModel(prefill: "https://photos.example.com", message: "Key rejected")
        model.permissions = ["asset.read": .granted, "asset.delete": .missing]
        #expect(model.missingNote == "No asset.delete: you can't delete or restore photos.")
        #expect(model.buttonTitle == "Connect anyway")
        model.permissions["stack.read"] = .missing
        #expect(model.missingNote == "No asset.delete and stack.read. The features that need them won't work.")
        #expect(model.buttonTitle == "Connect anyway")
    }

    @Test func probesNeverTouchRealAssets() {
        for p in KeyPermission.all where p.method != "GET" {
            #expect(p.body?.contains(KeyPermission.nilID) == true)
        }
        for p in KeyPermission.all where p.path.contains("{") { Issue.record("unfilled path \(p.path)") }
    }
}
