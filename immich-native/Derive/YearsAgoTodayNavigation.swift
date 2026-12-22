import CoreGraphics

nonisolated enum YearsAgoTodayNavigation {
    enum Step: Int { case older = 1, newer = -1 }

    static func fanYears(_ years: [Int], front: Int?) -> [Int] {
        let start = frontIndex(years, front: front)
        return (0..<min(3, years.count)).map { years[(start + $0) % years.count] }
    }

    static func nextYear(_ years: [Int], front: Int?, step: Step) -> Int? {
        guard years.count > 1 else { return nil }
        let index = frontIndex(years, front: front)
        return years[(index + step.rawValue + years.count) % years.count]
    }

    static func swipeStep(_ translation: CGSize) -> Step? {
        guard abs(translation.width) > max(42, abs(translation.height)) else { return nil }
        return translation.width < 0 ? .older : .newer
    }

    /// The newest year is already below the date title at the top of the page.
    static func initialScrollYear(_ years: [Int], requested: Int?) -> Int? {
        guard let requested, years.dropFirst().contains(requested) else { return nil }
        return requested
    }

    private static func frontIndex(_ years: [Int], front: Int?) -> Int {
        front.flatMap { years.firstIndex(of: $0) } ?? 0
    }
}
