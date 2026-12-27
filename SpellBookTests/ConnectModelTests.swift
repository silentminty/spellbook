import Foundation
import Testing
@testable import SpellBook

@MainActor
struct ConnectModelTests {
    private let address = "https://photos.example.com"
    private let version = ServerVersionDTO(major: 3, minor: 4, patch: 2)

    @Test func firstLaunchAndSignOutStartOnCover() {
        for prefill in [nil, address] {
            let model = ConnectModel(prefill: prefill, message: nil)
            #expect(model.page == .cover)
            #expect(model.buttonTitle == "Open with my server")
            model.next()
            #expect(model.page == .server)
            #expect(model.urlText == (prefill ?? ""))
            #expect(model.buttonTitle == "Turn the page")
        }
    }

    @Test func rejectedKeyReturnsToKeyUnlessServerFails() throws {
        let message = "Key rejected"
        let model = ConnectModel(prefill: address, message: message)
        #expect(model.page == .key)
        #expect(model.error == message)
        let url = try #require(URL(string: address))
        model.serverAnswered(.ok(url, version))
        #expect(model.page == .key)
        model.serverAnswered(.failed("Offline"))
        #expect(model.page == .server)
        #expect(ConnectModel(prefill: nil, message: message).page == .server)
    }

    @Test func goingBackLeavesTheErrorBehind() {
        let model = ConnectModel(prefill: address, message: "Key rejected")
        model.back()
        #expect(model.page == .server)
        #expect(model.error == nil)
    }

    @Test func onlyAnAnswerForTheCurrentAddressAllowsNext() throws {
        let model = ConnectModel(prefill: address, message: nil)
        let url = try #require(URL(string: address))
        model.next()
        for result in [
            ConnectModel.Check.idle, .checking, .failed("Offline"),
            .tls(url: url, host: "photos.example.com", fingerprint: nil, subject: nil),
        ] {
            model.serverAnswered(result)
            #expect(!model.canAdvance)
            model.next()
            #expect(model.page == .server)
        }
        model.serverAnswered(.ok(url, version))
        #expect(model.canAdvance)
        model.next()
        #expect(model.page == .key)
        #expect(!model.canAdvance)
        model.keyText = "test"
        #expect(model.canAdvance)
        model.back()
        model.back()
        #expect(model.page == .cover)
        model.next()
        #expect(model.urlText == address)
        model.next()
        #expect(model.keyText == "test")
        model.back()
        model.urlText = ""
        #expect(!model.canAdvance)
        model.next()
        #expect(model.page == .server)
    }

    @Test func editingEitherFieldClearsMarksAndRetryChoice() {
        let model = ConnectModel(prefill: address, message: "Rejected")
        model.keyText = "first"
        model.permissions = ["asset.read": .missing, "asset.delete": .missing]
        #expect(model.buttonTitle == "Check again")
        model.keyText = "second"
        #expect(model.permissions.isEmpty)
        #expect(model.buttonTitle == "Connect")
        model.permissions = ["asset.delete": .missing]
        #expect(model.buttonTitle == "Connect anyway")
        model.back()
        model.urlText = ""
        #expect(model.permissions.isEmpty)
        #expect(model.missingNote == nil)
    }

    @Test func openingConsumesSignInOnlyOnce() {
        for message in [nil, "Rejected"] {
            let model = ConnectModel(prefill: address, message: message)
            var saves = 0
            model.open { saves += 1 }
            model.open { saves += 10 }
            model.back()
            #expect(model.page == .opened)
            #expect(saves == 0)
            model.finishOpening()
            model.finishOpening()
            #expect(saves == 1)
        }
    }

    @Test func failedSaveRestoresPageAndAllowsRetry() {
        let model = ConnectModel(prefill: nil, message: nil)
        model.open { throw CocoaError(.fileWriteUnknown) }
        model.finishOpening()
        #expect(model.page == .cover)
        #expect(model.error != nil)
        model.open {}
        #expect(model.page == .opened)
        #expect(model.error == nil)
        model.finishOpening()
    }
}
