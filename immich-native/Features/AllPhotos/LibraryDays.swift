import UIKit

// The Days level of the collection-view grid: each month keeps its month header, and once its photos load they are
// grouped by day, each day under a small header (date, up to two places, count) and starting on a new row. A month
// that hasn't loaded yet shows plain rows. Sections stay months, so index paths are the same as with a plain grid;
// only the frames differ.
//
// Nothing here is O(library) per frame: a month's frames come from its few day blocks, month origins are a
// prefix-sum array built once per snapshot change, and `layoutAttributesForElements(in:)` binary-searches it.

// MARK: - Model

/// One month on Days: its photo count and, once loaded, the photo count of each day in bucket order (newest first).
struct DaysMonthShape: Equatable {
    var items: Int
    /// Photos per day; empty until the month's photos load.
    var days: [Int]
}

/// The months of the current snapshot, shared by the controller and the layout so they always agree.
final class DaysModel {
    private(set) var months: [DaysMonthShape] = []
    private(set) var revision = 0

    func set(_ months: [DaysMonthShape]) {
        guard months != self.months else { return }
        self.months = months
        revision &+= 1
    }
}

nonisolated enum LibraryDays {
    /// Photo counts of the runs of one local day in `assets` (already in timeline order).
    static func dayCounts(_ assets: [Asset]) -> [Int] {
        var out: [Int] = []
        var last: Int?
        for a in assets {
            let key = LocalClock.dayKey(a.localDate)
            if key == last { out[out.count - 1] += 1 } else { out.append(1); last = key }
        }
        return out
    }

    /// The first item of each day.
    static func starts(_ days: [Int]) -> [Int] {
        var out: [Int] = []
        out.reserveCapacity(days.count)
        var acc = 0
        for n in days { out.append(acc); acc += n }
        return out
    }
}

// MARK: - Geometry

/// Pure frame arithmetic for one month on Days, relative to the month's top edge. Tested without a collection view.
struct DaysGeometry: Equatable {
    let columns: Int
    let tile: CGFloat
    let gap: CGFloat
    let monthHeader: CGFloat

    static let dayHeader: CGFloat = 44
    static let bottomInset: CGFloat = 10

    var pitch: CGFloat { tile + gap }

    func rows(_ n: Int) -> Int { (n + columns - 1) / columns }
    /// Height of `n` photos in rows, without a trailing gap.
    func rowsHeight(_ n: Int) -> CGFloat { n > 0 ? CGFloat(rows(n)) * pitch - gap : 0 }

    /// A month's day blocks: where each day starts (item and y below the month header) and the month's full height.
    struct Plan: Equatable {
        var starts: [Int]
        var tops: [CGFloat]
        var height: CGFloat
    }

    func plan(_ m: DaysMonthShape) -> Plan {
        guard !m.days.isEmpty else {
            return Plan(starts: [], tops: [], height: monthHeader + rowsHeight(m.items) + Self.bottomInset)
        }
        var tops: [CGFloat] = []
        tops.reserveCapacity(m.days.count)
        var y: CGFloat = 0
        for (i, n) in m.days.enumerated() {
            tops.append(y)
            y += Self.dayHeader + rowsHeight(n)
            if i < m.days.count - 1 { y += gap }
        }
        return Plan(starts: LibraryDays.starts(m.days), tops: tops, height: monthHeader + y + Self.bottomInset)
    }

    /// The day holding `item` (the last day starting at or before it).
    func day(of item: Int, in plan: Plan) -> Int {
        var lo = 0, hi = plan.starts.count - 1
        while lo < hi {
            let mid = (lo + hi + 1) / 2
            if plan.starts[mid] <= item { lo = mid } else { hi = mid - 1 }
        }
        return lo
    }

    /// An item's frame relative to the month's top edge.
    func itemFrame(_ item: Int, in plan: Plan) -> CGRect {
        let top: CGFloat
        let local: Int
        if plan.starts.isEmpty {
            top = monthHeader
            local = item
        } else {
            let d = day(of: item, in: plan)
            top = monthHeader + plan.tops[d] + Self.dayHeader
            local = item - plan.starts[d]
        }
        return CGRect(x: CGFloat(local % columns) * pitch, y: top + CGFloat(local / columns) * pitch, width: tile, height: tile)
    }

    /// A day header's frame relative to the month's top edge.
    func dayHeaderFrame(_ day: Int, in plan: Plan, width: CGFloat) -> CGRect {
        CGRect(x: 0, y: monthHeader + plan.tops[day], width: width, height: Self.dayHeader)
    }

    /// Items of `count` photos laid in rows from `top` that may meet the band minY...maxY (relative to the same origin).
    func items(count: Int, rowsTop top: CGFloat, minY: CGFloat, maxY: CGFloat) -> Range<Int> {
        guard count > 0, maxY >= top else { return 0..<0 }
        let first = max(0, Int(((minY - top) / pitch).rounded(.down)))
        let last = Int(((maxY - top) / pitch).rounded(.down))
        let lo = min(count, first * columns)
        let hi = min(count, (last + 1) * columns)
        return lo..<max(lo, hi)
    }
}

// MARK: - Layout

final class DaysLayout: UICollectionViewLayout {
    static let dayKind = "library-day-header"
    static let headerKind = UICollectionView.elementKindSectionHeader

    private let model: DaysModel
    let geometry: DaysGeometry
    private var plans: [DaysGeometry.Plan] = []
    private var origins: [CGFloat] = [0]
    private var builtRevision = -1

    init(model: DaysModel, geometry: DaysGeometry) {
        self.model = model
        self.geometry = geometry
        super.init()
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }

    override func prepare() {
        super.prepare()
        guard builtRevision != model.revision else { return }
        builtRevision = model.revision
        var y: CGFloat = 0
        var out: [CGFloat] = [0]
        var plans: [DaysGeometry.Plan] = []
        out.reserveCapacity(model.months.count + 1)
        plans.reserveCapacity(model.months.count)
        for m in model.months {
            let plan = geometry.plan(m)
            plans.append(plan)
            y += plan.height
            out.append(y)
        }
        self.plans = plans
        origins = out
    }

    override var collectionViewContentSize: CGSize {
        CGSize(width: collectionView?.bounds.width ?? 0, height: origins.last ?? 0)
    }

    override func shouldInvalidateLayout(forBoundsChange newBounds: CGRect) -> Bool {
        newBounds.width != collectionView?.bounds.width
    }

    private var width: CGFloat { collectionView?.bounds.width ?? 0 }
    private func valid(_ s: Int) -> Bool { plans.indices.contains(s) && origins.indices.contains(s + 1) && model.months.indices.contains(s) }

    /// The month whose rows contain `y` (clamped).
    func section(containing y: CGFloat) -> Int {
        let n = plans.count
        guard n > 0 else { return 0 }
        var lo = 0, hi = n - 1
        while lo < hi {
            let mid = (lo + hi + 1) / 2
            if origins[mid] <= y { lo = mid } else { hi = mid - 1 }
        }
        return lo
    }

    private func headerAttributes(_ s: Int) -> UICollectionViewLayoutAttributes? {
        guard valid(s) else { return nil }
        let a = UICollectionViewLayoutAttributes(forSupplementaryViewOfKind: Self.headerKind, with: IndexPath(item: 0, section: s))
        a.frame = CGRect(x: 0, y: origins[s], width: width, height: geometry.monthHeader)
        return a
    }

    private func dayAttributes(_ path: IndexPath) -> UICollectionViewLayoutAttributes? {
        guard valid(path.section), plans[path.section].tops.indices.contains(path.item) else { return nil }
        let a = UICollectionViewLayoutAttributes(forSupplementaryViewOfKind: Self.dayKind, with: path)
        a.frame = geometry.dayHeaderFrame(path.item, in: plans[path.section], width: width).offsetBy(dx: 0, dy: origins[path.section])
        return a
    }

    private func itemAttributes(_ path: IndexPath) -> UICollectionViewLayoutAttributes? {
        guard valid(path.section), path.item >= 0, path.item < model.months[path.section].items else { return nil }
        let a = UICollectionViewLayoutAttributes(forCellWith: path)
        a.frame = geometry.itemFrame(path.item, in: plans[path.section]).offsetBy(dx: 0, dy: origins[path.section])
        return a
    }

    override func layoutAttributesForItem(at indexPath: IndexPath) -> UICollectionViewLayoutAttributes? { itemAttributes(indexPath) }

    override func layoutAttributesForSupplementaryView(ofKind elementKind: String, at indexPath: IndexPath) -> UICollectionViewLayoutAttributes? {
        switch elementKind {
        case Self.headerKind: headerAttributes(indexPath.section)
        case Self.dayKind: dayAttributes(indexPath)
        default: nil
        }
    }

    override func layoutAttributesForElements(in rect: CGRect) -> [UICollectionViewLayoutAttributes]? {
        let n = plans.count
        guard n > 0, origins.count == n + 1, model.months.count == n else { return [] }
        var out: [UICollectionViewLayoutAttributes] = []
        var s = section(containing: rect.minY)
        while s < n, origins[s] < rect.maxY {
            let plan = plans[s]
            let origin = origins[s]
            let m = model.months[s]
            if let h = headerAttributes(s), h.frame.intersects(rect) { out.append(h) }
            let minY = rect.minY - origin, maxY = rect.maxY - origin
            if plan.starts.isEmpty {
                for i in geometry.items(count: m.items, rowsTop: geometry.monthHeader, minY: minY, maxY: maxY) {
                    if let a = itemAttributes(IndexPath(item: i, section: s)), a.frame.intersects(rect) { out.append(a) }
                }
            } else {
                for d in plan.tops.indices {
                    let top = geometry.monthHeader + plan.tops[d]
                    let bottom = top + DaysGeometry.dayHeader + geometry.rowsHeight(m.days[d])
                    if bottom < minY { continue }
                    if top > maxY { break }
                    if let h = dayAttributes(IndexPath(item: d, section: s)), h.frame.intersects(rect) { out.append(h) }
                    for i in geometry.items(count: m.days[d], rowsTop: top + DaysGeometry.dayHeader, minY: minY, maxY: maxY) {
                        if let a = itemAttributes(IndexPath(item: plan.starts[d] + i, section: s)), a.frame.intersects(rect) { out.append(a) }
                    }
                }
            }
            s += 1
        }
        return out
    }
}

// MARK: - Day header

/// A day's header: the date, up to two places, and the photo count (a Select all pill in its place while selecting).
final class LibraryDayHeader: UICollectionReusableView {
    static let reuseID = "LibraryDayHeader"
    private let date = UILabel()
    private let places = UILabel()
    private let count = UILabel()
    private let selectAll = LibrarySelectAllButton()
    var onSelectAll: (() -> Void)?

    override init(frame: CGRect) {
        super.init(frame: frame)
        date.font = .systemFont(ofSize: 17, weight: .bold)
        date.textColor = .white
        date.setContentCompressionResistancePriority(.required, for: .horizontal)
        date.setContentHuggingPriority(.required, for: .horizontal)
        places.font = .systemFont(ofSize: 15, weight: .regular)
        places.textColor = UIColor.white.withAlphaComponent(0.6)
        places.lineBreakMode = .byTruncatingTail
        places.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        count.font = .monospacedDigitSystemFont(ofSize: 13, weight: .semibold)
        count.textColor = UIColor.white.withAlphaComponent(0.4)
        count.setContentCompressionResistancePriority(.required, for: .horizontal)
        selectAll.addAction(UIAction { [weak self] _ in self?.onSelectAll?() }, for: .touchUpInside)
        for v in [date, places, count, selectAll] as [UIView] {
            v.translatesAutoresizingMaskIntoConstraints = false
            addSubview(v)
        }
        NSLayoutConstraint.activate([
            date.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 14),
            date.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -8),
            places.leadingAnchor.constraint(equalTo: date.trailingAnchor, constant: 8),
            places.firstBaselineAnchor.constraint(equalTo: date.firstBaselineAnchor),
            places.trailingAnchor.constraint(lessThanOrEqualTo: count.leadingAnchor, constant: -8),
            count.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -14),
            count.firstBaselineAnchor.constraint(equalTo: date.firstBaselineAnchor),
            selectAll.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -14),
            selectAll.centerYAnchor.constraint(equalTo: date.centerYAnchor),
        ])
        // The date line is one heading for VoiceOver; the pill is its own element.
        isAccessibilityElement = false
        date.isAccessibilityElement = true
        date.accessibilityTraits = .header
        places.isAccessibilityElement = false
        count.isAccessibilityElement = false
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }

    override func prepareForReuse() {
        super.prepareForReuse()
        onSelectAll = nil
    }

    func configure(date day: Date, places names: [String], count n: Int) {
        let title = LocalClock.string(day, .weekdayLongDayMonth)
        date.text = title
        places.text = names.joined(separator: " · ")
        count.text = n.formatted()
        let photos = n == 1 ? "1 photo" : "\(n.formatted()) photos"
        date.accessibilityLabel = ([title] + names + [photos]).joined(separator: ", ")
    }

    /// Shows the Select all pill in place of the count, or hides it.
    func setSelectAll(_ state: LibrarySelectAllState) {
        selectAll.set(state)
        count.isHidden = state != .hidden
    }
}
