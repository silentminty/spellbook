import UIKit

/// The way back from a spell to the photo page it was opened from. It holds for as long as the spell's own pages are in
/// front: going anywhere else forgets the photo.
struct PhotoReturn {
    /// The photo page as it was left.
    let photo: ViewerRequest
    let section: AppSection
    /// The section's pages without the ones opened from the photo, and with them.
    let underneath: [Route]
    let path: [Route]
    /// Full-screen search, when the photo page was over it.
    var search: Search?
    /// The middle of the button that was tapped on the photo page, in the window.
    var button: CGPoint = .zero
    /// What the photo page looked like, to show behind the next page while a finger pulls that away.
    var picture: UIView?

    struct Search {
        let path: [Route]
        let page: SearchPage?
    }

    /// Whether the page opened from the photo is on top, where back leads to the photo.
    func isOnTop(of path: [Route]) -> Bool { path == self.path }

    /// Whether `path` still has that page, with nothing over it but All photos or other pages of the same spell.
    func holds(section: AppSection, path: [Route], showsSearch: Bool) -> Bool {
        guard !showsSearch, section == self.section, path.starts(with: self.path) else { return false }
        return path.dropFirst(self.path.count).allSatisfy { $0 == .allPhotos || $0.spell == self.path.last?.spell }
    }
}

extension BackTarget {
    static let photo = BackTarget(icon: "photo", title: "the photo")
}

/// What full-screen search shows, kept so that it can come back as it was after a spell was opened from one of its photos.
final class SearchPage {
    let model: SearchModel
    var offset: CGFloat = 0
    var sheet = SearchSheet()

    init(model: SearchModel) { self.model = model }
}
