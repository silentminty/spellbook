import Foundation

/// The JSON files in one folder. They are encoded and written in the background, in the order they were handed over.
/// A read waits for what was handed over for its file, and a clear can't be overtaken by an earlier write.
final class SavedFiles {
    let folder: URL
    /// The last thing to do in this folder; everything new waits for it.
    private var last: Task<Void, Never>?
    /// The last write of each file since the last clear.
    private var writes: [String: Task<Void, Never>] = [:]
    private var cleared: Task<Void, Never>?

    private static var open: [String: SavedFiles] = [:]

    /// One for each folder, so that signing out and in again can't mix up the order.
    static func at(_ folder: URL) -> SavedFiles {
        if let files = open[folder.path] { return files }
        let files = SavedFiles(folder: folder)
        open[folder.path] = files
        return files
    }

    private init(folder: URL) {
        self.folder = folder
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    }

    func write<Value: Encodable & Sendable>(_ value: Value, to name: String) {
        let file = folder.appending(path: name)
        writes[name] = afterTheLast {
            guard let data = try? JSONEncoder().encode(value) else { return }
            try? data.write(to: file, options: .atomic)
        }
    }

    func clear() {
        let folder = folder
        writes = [:]
        cleared = afterTheLast {
            try? FileManager.default.removeItem(at: folder)
            try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        }
    }

    func read<Value: Decodable & Sendable>(_ type: Value.Type, from name: String) async -> Value? {
        await written([name])
        return await Self.decodeInBackground(type, from: folder.appending(path: name))
    }

    /// Waits until these files are as they were last handed over.
    func written(_ names: [String]) async {
        for task in Set(names.compactMap { writes[$0] ?? cleared }) { await task.value }
    }

    /// Everything handed over so far is on disk.
    func finish() async { await last?.value }

    private func afterTheLast(_ work: @escaping @Sendable () -> Void) -> Task<Void, Never> {
        let task = Task { @concurrent [last] in
            await last?.value
            work()
        }
        last = task
        return task
    }

    nonisolated static func decode<Value: Decodable>(_ type: Value.Type, from file: URL) -> Value? {
        (try? Data(contentsOf: file)).flatMap { try? JSONDecoder().decode(type, from: $0) }
    }

    @concurrent nonisolated private static func decodeInBackground<Value: Decodable & Sendable>(
        _ type: Value.Type, from file: URL
    ) async -> Value? {
        decode(type, from: file)
    }
}
