import Testing
import Foundation
import UIKit
@testable import immich_native

/// A small JPEG for the stub download.
nonisolated private let jpeg: Data = UIGraphicsImageRenderer(size: CGSize(width: 8, height: 8)).jpegData(
    withCompressionQuality: 0.8
) { ctx in
    UIColor.orange.setFill()
    ctx.fill(CGRect(x: 0, y: 0, width: 8, height: 8))
}

/// Records what the stub download saw.
private actor FetchLog {
    var calls = 0
    var cancelled = 0
    func started() { calls += 1 }
    func sawCancel() { cancelled += 1 }
}

/// Waits without noticing task cancellation, like a disk read, a decode or a slow network cancel.
private func uncancellableWait(_ ms: Int) async {
    await withCheckedContinuation { (c: CheckedContinuation<Void, Never>) in
        DispatchQueue.global().asyncAfter(deadline: .now() + .milliseconds(ms)) { c.resume() }
    }
}

private func pipeline(_ log: FetchLog, delay ms: Int = 150) -> ImagePipeline {
    ImagePipeline(cacheName: "tests-\(UUID().uuidString)", thumbnailPath: { "/assets/\($0)/thumbnail" }) { _, _ in
        await log.started()
        await uncancellableWait(ms)
        if Task.isCancelled { await log.sawCancel() }
        return jpeg
    }
}

struct ImagePipelineTests {
    /// A tile that scrolls away cancels the only request for its image; if the same image is asked for again
    /// before that request has wound down, the new request must still get the image.
    @Test func aRequestAfterACancelledOneStillGetsTheImage() async throws {
        let log = FetchLog()
        let p = pipeline(log)
        let first = Task { try await p.image("a", .thumbnail) }
        try await Task.sleep(for: .milliseconds(30))
        first.cancel()
        try await Task.sleep(for: .milliseconds(30))  // let the cancel reach the shared load

        let image = try await p.image("a", .thumbnail)
        #expect(image.size.width > 0)
        await p.clearAll()
    }

    /// Two views share one download; one leaving must not cancel it for the other.
    @Test func aSharedLoadSurvivesOneWaiterLeaving() async throws {
        let log = FetchLog()
        let p = pipeline(log)
        let first = Task { try await p.image("b", .thumbnail) }
        try await Task.sleep(for: .milliseconds(20))
        let second = Task { try await p.image("b", .thumbnail) }
        try await Task.sleep(for: .milliseconds(20))
        first.cancel()

        let image = try await second.value
        #expect(image.size.width > 0)
        #expect(await log.calls == 1)
        #expect(await log.cancelled == 0)
        await p.clearAll()
    }

    /// When every waiter leaves, the download is cancelled.
    @Test func aLoadNobodyWaitsForIsCancelled() async throws {
        let log = FetchLog()
        let p = pipeline(log)
        let first = Task { try await p.image("c", .thumbnail) }
        let second = Task { try await p.image("c", .thumbnail) }
        try await Task.sleep(for: .milliseconds(30))
        first.cancel()
        second.cancel()
        _ = try? await first.value
        _ = try? await second.value

        #expect(await log.calls == 1)
        #expect(await log.cancelled == 1)
        await p.clearAll()
    }
}
