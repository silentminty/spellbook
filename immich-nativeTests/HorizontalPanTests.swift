import CoreGraphics
import Testing
@testable import immich_native

@MainActor
struct HorizontalPanTests {
    private struct Report: Equatable {
        let width: CGFloat
        let finished: Bool
    }

    private final class Log {
        var reports: [Report] = []
    }

    private func pan() -> (HorizontalPan.Coordinator, Log) {
        let log = Log()
        return (HorizontalPan.Coordinator { log.reports.append(Report(width: $0.width, finished: $1)) }, log)
    }

    @Test func aDragEndsOnceWithTheFingersTravel() {
        let (pan, log) = pan()
        pan.drag(CGSize(width: 30, height: 0))
        pan.end(CGSize(width: 120, height: 0))
        pan.reset(lifted: CGSize(width: 120, height: 0))
        #expect(log.reports == [Report(width: 30, finished: false), Report(width: 120, finished: true)])
    }

    @Test func aSwipeThatNeverCalledTheActionStillCounts() {
        let (pan, log) = pan()
        pan.reset(lifted: CGSize(width: -130, height: 0))
        #expect(log.reports == [Report(width: -130, finished: true)])
    }

    @Test func aCanceledDragGoesBackToZeroOnce() {
        let (pan, log) = pan()
        pan.drag(CGSize(width: 80, height: 0))
        pan.end(.zero)
        pan.reset(lifted: nil)
        #expect(log.reports.last == Report(width: 0, finished: true))
        #expect(log.reports.count == 2)
    }

    @Test func aDragThatStopsWithoutAnEndGoesBackToZero() {
        let (pan, log) = pan()
        pan.drag(CGSize(width: 80, height: 0))
        pan.reset(lifted: nil)
        #expect(log.reports.last == Report(width: 0, finished: true))
    }

    @Test func aTouchThatWasNoSwipeReportsNothing() {
        let (pan, log) = pan()
        pan.reset(lifted: nil)
        #expect(log.reports.isEmpty)
    }

    @Test func theNextSwipeCountsToo() {
        let (pan, log) = pan()
        pan.end(CGSize(width: 120, height: 0))
        pan.reset(lifted: CGSize(width: 120, height: 0))
        pan.end(CGSize(width: -120, height: 0))
        pan.reset(lifted: CGSize(width: -120, height: 0))
        #expect(log.reports == [Report(width: 120, finished: true), Report(width: -120, finished: true)])
    }
}
