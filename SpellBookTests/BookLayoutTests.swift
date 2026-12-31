import CoreGraphics
import Testing

@testable import SpellBook

nonisolated struct BookLayoutTests {
    private static let phone = CGSize(width: 390, height: 844)
    private static let portrait = CGSize(width: 820, height: 1180)
    private static let landscapes = [
        CGSize(width: 1000, height: 700), CGSize(width: 1180, height: 820), CGSize(width: 1376, height: 1032),
    ]

    private func isClose(_ a: CGFloat, _ b: CGFloat) -> Bool { abs(a - b) < 0.001 }

    @Test func theLayoutFollowsTheWindow() {
        func layout(_ width: CGFloat, _ height: CGFloat, regular: Bool = true) -> BookLayout.Layout {
            BookLayout.layout(window: CGSize(width: width, height: height), regularWidth: regular)
        }
        #expect(layout(744, 1133) == .portrait)
        #expect(layout(1032, 1376) == .portrait)
        #expect(layout(1133, 744) == .landscape)
        #expect(layout(1376, 1032) == .landscape)
        #expect(layout(1000, 700) == .landscape)
        #expect(layout(999, 700) == .portrait)
        #expect(layout(390, 844, regular: false) == .phone)
        #expect(layout(507, 1032, regular: false) == .phone)
        #expect(layout(956, 440) == .portrait)
    }

    @Test(arguments: [phone, portrait, CGSize(width: 440, height: 956), CGSize(width: 390, height: 520)])
    func uprightSignInIsTheIPhonesPage(window: CGSize) {
        let scale = min(window.height / 844, window.width / 390)
        let expected: [(BookLayout.Screen, CGFloat, CGFloat, BookLayout.Photos)] = [
            (.cover, 365, 1, .out), (.server, 215, 0.56, .inBook), (.key, 215, 0.56, .inBook),
            (.opened, 475, 1, .opened),
        ]
        for layout in [BookLayout.Layout.phone, .portrait] {
            for (screen, y, size, photos) in expected {
                let book = BookLayout.placement(screen, layout, in: window)
                #expect(isClose(book.middle.x, window.width / 2))
                #expect(isClose(book.middle.y, y * scale))
                #expect(isClose(book.scale, size * scale))
                #expect(isClose(book.glow, scale))
                #expect(book.photos == photos)
                #expect(book.openedDrop == 0)
            }
        }
    }

    @Test func photosStandWhereTheyDidOnTheIPhone() {
        let cover = BookLayout.placement(.cover, .phone, in: Self.phone)
        let opened = BookLayout.placement(.opened, .phone, in: Self.phone)
        let first = BookLayout.photos[0]
        let out = BookLayout.photo(first, in: cover)
        #expect(isClose(cover.middle.x + out.offset.width, 98))
        #expect(isClose(cover.middle.y + out.offset.height, 234))
        #expect(isClose(out.scale, 1))
        let flown = BookLayout.photo(first, in: opened)
        #expect(isClose(opened.middle.x + flown.offset.width, 98 + 8))
        #expect(isClose(opened.middle.y + flown.offset.height, 234 + 54))
        #expect(isClose(flown.scale, 1.55))
    }

    @Test func settingsHasItsOwnPlaces() {
        func book(_ screen: BookLayout.Screen, _ layout: BookLayout.Layout, _ window: CGSize) -> [CGFloat] {
            let placement = BookLayout.placement(screen, layout, in: window)
            return [placement.middle.x, placement.middle.y, placement.scale]
        }
        #expect(book(.list, .phone, Self.phone) == [195, 190, 0.5])
        #expect(book(.page, .phone, Self.phone) == [195, 150, 0.42])
        #expect(book(.list, .portrait, Self.portrait) == [410, 330, 1])
        #expect(book(.page, .portrait, Self.portrait) == [410, 215, 0.66])
        #expect(book(.list, .landscape, Self.landscapes[1]) == [310, 400, 1.2])
        #expect(book(.page, .landscape, Self.landscapes[1]) == [310, 400, 1.2])
    }

    @Test func landscapeSignInPutsTheBookAtTheLeftAndOpensItInTheMiddle() {
        let window = Self.landscapes[1]
        for screen in [BookLayout.Screen.cover, .server, .key] {
            let book = BookLayout.placement(screen, .landscape, in: window)
            #expect(book.middle == CGPoint(x: 310, y: 400))
            #expect(isClose(book.scale, 1.2))
        }
        let opened = BookLayout.placement(.opened, .landscape, in: window)
        #expect(opened.middle == CGPoint(x: 590, y: 400))
        #expect(isClose(opened.scale, 1.15))
    }

    @Test(arguments: landscapes)
    func theBookAndItsPhotosStayInTheWindowAndOffTheRightSide(window: CGSize) {
        let frame = CGRect(origin: .zero, size: window)
        let column = BookLayout.point(650, 0, .landscape, in: window).x
        for screen in BookLayout.Screen.allCases {
            let book = BookLayout.placement(screen, .landscape, in: window)
            let side = 390 * book.scale
            var drawn = [
                CGRect(x: book.middle.x - side / 2, y: book.middle.y - side / 2, width: side, height: side)
            ]
            if book.photos != .inBook {
                drawn += BookLayout.photos.map { photo in
                    let shown = BookLayout.photo(photo, in: book)
                    let angle = abs(photo.angle) * .pi / 180
                    let width = (photo.size.width * cos(angle) + photo.size.height * sin(angle)) * shown.scale
                    let height = (photo.size.width * sin(angle) + photo.size.height * cos(angle)) * shown.scale
                    // With room for the bob.
                    return CGRect(
                        x: book.middle.x + shown.offset.width - width / 2,
                        y: book.middle.y + shown.offset.height - height / 2, width: width, height: height
                    ).insetBy(dx: 0, dy: -4 * shown.scale)
                }
            }
            for rect in drawn {
                #expect(frame.contains(rect), "\(screen)")
                if screen != .opened {
                    #expect(rect.maxX <= column, "\(screen)")
                }
            }
        }
    }
}
