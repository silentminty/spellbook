import Photos
import SwiftUI

/// Saves originals from the server to Apple Photos, a Live Photo with its motion.
@Observable final class PhotoSaver {
    /// The photos on their way, by ID.
    private(set) var saving: Set<String> = []

    func save(_ photo: Asset, session: Session) {
        guard saving.insert(photo.id).inserted else { return }
        let actions = session.actions, client = session.client
        // It goes on when the page closes; the message then shows on the page underneath.
        Task {
            defer { saving.remove(photo.id) }
            do {
                let result = try await PhotoLibrarySaving.save(
                    id: photo.id, motionID: photo.livePhotoVideoId, isVideo: photo.isVideo, client: client)
                Haptics.tick()
                actions.show(
                    Toast(
                        message: result == .withoutMotion ? "Saved to Photos, without its motion" : "Saved to Photos",
                        showsOverViewer: true), seconds: 2.5)
            } catch ImmichError.canceled {
            } catch {
                actions.show(Toast(message: Self.message(error), isError: true, showsOverViewer: true))
            }
        }
    }

    private static func message(_ error: Error) -> String {
        switch error {
        case PhotoLibrarySaving.Failure.noAccess: "Allow SpellBook to add photos in the Settings app."
        case is ImmichError: AssetActions.describe(error)
        default: "Apple Photos couldn't save this one."
        }
    }
}

nonisolated enum PhotoLibrarySaving {
    enum Failure: Error { case noAccess }
    enum Result { case complete, withoutMotion }

    static func save(id: String, motionID: String?, isVideo: Bool, client: ImmichClient) async throws -> Result {
        guard await mayAdd() else { throw Failure.noAccess }
        let folder = FileManager.default.temporaryDirectory.appending(
            path: "save-\(UUID().uuidString)", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }

        let original = try await download(id, as: "original", to: folder, client: client)
        guard let motionID, !isVideo else {
            try await add([(isVideo ? .video : .photo, original)])
            return .complete
        }
        let motion = try await download(motionID, as: "motion", to: folder, client: client)
        do {
            try await add([(.photo, original), (.pairedVideo, motion)])
            return .complete
        } catch {
            // Apple Photos only takes a pair made by an iPhone, not another phone's moving photo.
            try await add([(.photo, original)])
            return .withoutMotion
        }
    }

    private static func mayAdd() async -> Bool {
        if LocalPhotos.hasAccess { return true }
        let status = await PHPhotoLibrary.requestAuthorization(for: .addOnly)
        return status == .authorized || status == .limited
    }

    private struct File: Sendable {
        let url: URL
        let name: String?
    }

    /// The photo and its motion can have the same name, so each gets a folder of its own.
    private static func download(_ id: String, as part: String, to folder: URL, client: ImmichClient) async throws
        -> File
    {
        let (downloaded, name) = try await client.download("/assets/\(id)/original")
        defer { try? FileManager.default.removeItem(at: downloaded) }
        let own = folder.appending(path: part, directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: own, withIntermediateDirectories: true)
        let file = own.appending(path: name.map { ($0 as NSString).lastPathComponent } ?? part)
        try FileManager.default.moveItem(at: downloaded, to: file)
        return File(url: file, name: name)
    }

    private static func add(_ files: [(PHAssetResourceType, File)]) async throws {
        try await PHPhotoLibrary.shared().performChanges {
            let request = PHAssetCreationRequest.forAsset()
            for (type, file) in files {
                let options = PHAssetResourceCreationOptions()
                options.originalFilename = file.name
                request.addResource(with: type, fileURL: file.url, options: options)
            }
        }
    }
}
