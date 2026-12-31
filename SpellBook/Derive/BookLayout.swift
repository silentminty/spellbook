import CoreGraphics

/// Where the golden book and its photos stand, on sign-in and in Settings.
nonisolated enum BookLayout {
    enum Layout: Equatable {
        case phone, portrait, landscape
    }

    /// Sign-in's pages, and Settings' list and pages.
    enum Screen: CaseIterable {
        case cover, server, key, opened, list, page
    }

    enum Photos: Hashable {
        case out, inBook, opened
    }

    struct Placement: Equatable {
        /// The middle of the book in the window.
        var middle: CGPoint
        /// Of the book as drawn 390 × 390.
        var scale: CGFloat
        /// Of the glow behind it, which stays wide when the book gets small on sign-in.
        var glow: CGFloat
        var photos: Photos
        /// How much lower the photos of an opened book stay, so that they fit in a low window.
        var openedDrop: CGFloat = 0
    }

    struct Photo {
        let id: String
        let size: CGSize
        let angle: Double
        let period: Double
        /// In the 390 × 844 cover.
        let position: CGPoint
        /// How an opened book moves it, together with the book's own 110 down.
        let travel: CGSize
    }

    static let photos = [
        Photo(
            id: "sunset-at-smoky-mountain", size: CGSize(width: 92, height: 116), angle: -9, period: 4.3,
            position: CGPoint(x: 98, y: 234), travel: CGSize(width: 8, height: 54)),
        Photo(
            id: "chicago-from-highrise", size: CGSize(width: 100, height: 126), angle: 3, period: 5.1,
            position: CGPoint(x: 200, y: 167), travel: CGSize(width: 0, height: 40)),
        Photo(
            id: "rose", size: CGSize(width: 80, height: 100), angle: 9, period: 3.8,
            position: CGPoint(x: 294, y: 182), travel: CGSize(width: 4, height: 60)),
    ]

    static func layout(window: CGSize, regularWidth: Bool) -> Layout {
        if window.width >= 1000 && window.width > window.height { return .landscape }
        return regularWidth ? .portrait : .phone
    }

    /// The window a layout's numbers were drawn for.
    private static func design(_ layout: Layout) -> CGSize {
        switch layout {
        case .phone: CGSize(width: 390, height: 844)
        case .portrait: CGSize(width: 820, height: 1180)
        case .landscape: CGSize(width: 1180, height: 820)
        }
    }

    /// How much distances grow or shrink with the window.
    static func unit(_ layout: Layout, in window: CGSize) -> CGFloat {
        let design = design(layout)
        return min(window.width / design.width, window.height / design.height)
    }

    /// A point of a layout's design in the window: centered across, and in landscape also down.
    static func point(_ x: CGFloat, _ y: CGFloat, _ layout: Layout, in window: CGSize) -> CGPoint {
        let design = design(layout)
        let unit = unit(layout, in: window)
        let top = layout == .landscape ? (window.height - design.height * unit) / 2 : 0
        return CGPoint(x: (window.width - design.width * unit) / 2 + x * unit, y: top + y * unit)
    }

    static func placement(_ screen: Screen, _ layout: Layout, in window: CGSize) -> Placement {
        // Upright, sign-in is the iPhone's page on every device.
        let signIn = screen != .list && screen != .page
        let layout = signIn && layout == .portrait ? .phone : layout
        let unit = unit(layout, in: window)
        func book(_ x: CGFloat, _ y: CGFloat, _ scale: CGFloat, _ photos: Photos) -> Placement {
            Placement(
                middle: point(x, y, layout, in: window), scale: scale * unit, glow: unit, photos: photos)
        }
        switch (screen, layout) {
        case (.cover, .landscape): return book(310, 400, 1.2, .out)
        case (.server, .landscape), (.key, .landscape): return book(310, 400, 1.2, .inBook)
        case (.opened, .landscape):
            var placement = book(590, 400, 1.15, .opened)
            placement.glow = placement.scale
            placement.openedDrop = 40
            return placement
        case (.cover, _): return book(195, 365, 1, .out)
        case (.server, _), (.key, _): return book(195, 215, 0.56, .inBook)
        case (.opened, _): return book(195, 475, 1, .opened)
        case (.list, .phone): return book(195, 190, 0.5, .out)
        case (.page, .phone): return book(195, 150, 0.42, .inBook)
        case (.list, .portrait): return book(410, 330, 1, .out)
        case (.page, .portrait): return book(410, 215, 0.66, .inBook)
        case (.list, .landscape): return book(310, 400, 1.2, .out)
        case (.page, .landscape): return book(310, 400, 1.2, .inBook)
        }
    }

    /// A photo's middle, measured from the book's, and its size as a factor.
    static func photo(_ photo: Photo, in placement: Placement) -> (offset: CGSize, scale: CGFloat) {
        var x = photo.position.x - 195
        var y = photo.position.y - 365
        var scale: CGFloat = 1
        switch placement.photos {
        case .out: break
        case .inBook: return (.zero, 0.1 * placement.scale)
        case .opened:
            x += photo.travel.width
            y += photo.travel.height - 110 + placement.openedDrop
            scale = 1.55
        }
        return (CGSize(width: x * placement.scale, height: y * placement.scale), scale * placement.scale)
    }
}
