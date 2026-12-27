import SwiftUI
import UIKit

/// Developer test for the Daydream spell. Reads only; see `DaydreamStats` for what it reports.
struct DaydreamStatsView: View {
    @Environment(Session.self) private var session
    @State private var lines: [String] = []
    @State private var step: String?
    @State private var run = 0
    @State private var copied = false

    var body: some View {
        List {
            Section {
                if let step {
                    HStack(spacing: 10) {
                        ProgressView()
                        Text(step).monospacedDigit()
                    }
                    Button("Stop") { run = 0 }
                } else {
                    Button("Run the test") { run += 1 }
                }
                Text(
                    "Lists your photos on the server and measures how long it takes. It asks for one page at a time and rests in between, so your server isn't overloaded. Nothing is changed, and no photos are downloaded. The result has only counts and times: no names, places or file names."
                )
                .font(.footnote)
                .foregroundStyle(.secondary)
            }
            if !lines.isEmpty {
                Section {
                    Text(lines.joined(separator: "\n"))
                        .font(.footnote.monospaced())
                        .textSelection(.enabled)
                    Button(copied ? "Copied" : "Copy result") {
                        UIPasteboard.general.string = lines.joined(separator: "\n")
                        copied = true
                    }
                    .disabled(step != nil)
                }
            }
        }
        .navigationTitle("Daydream test")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar(.visible, for: .navigationBar)
        .task(id: run) {
            guard run > 0 else { step = nil; return }
            UIApplication.shared.isIdleTimerDisabled = true
            await test()
            UIApplication.shared.isIdleTimerDisabled = false
        }
    }

    private func test() async {
        lines = ["Daydream test · Immich \(session.version?.display ?? "?")"]
        copied = false
        defer { if !Task.isCancelled { step = nil } }
        do {
            // The quick way first, so the server hasn't warmed up for it.
            var withCamera = SearchFilterDTO()
            withCamera.type = .init(eq: "IMAGE")
            withCamera.make = .init()
            var filtered: [AssetDTO]?
            do {
                let quick = try await list(withCamera, exif: false, title: "Only photos with a camera")
                filtered = quick.items
                lines += ["", "ONLY WITH CAMERA, NO DETAILS", quick.timing.line]
            } catch let error where !Task.isCancelled {
                lines += ["", "ONLY WITH CAMERA, NO DETAILS", "Failed: \(short(error))"]
            }

            var all = SearchFilterDTO()
            all.type = .init(eq: "IMAGE")
            let full = try await list(all, exif: true, title: "All photos with details")
            let photos = full.items.map(DaydreamStats.Photo.init(dto:))
            lines += ["", "ALL PHOTOS WITH DETAILS", full.timing.line]
            if let filtered { lines.append(DaydreamStats.comparison(filtered: Set(filtered.map(\.id)), full: photos)) }
            lines += ["", "CAMERA DETAILS"] + DaydreamStats.coverage(photos)
            lines += ["", "HOURS, WITH CAMERA"] + DaydreamStats.hourLines(photos.filter(\.hasCamera).map(\.localDate))

            try await people(withCamera: Set(photos.lazy.filter(\.hasCamera).map(\.id)))
        } catch {
            if !Task.isCancelled { lines += ["", "Stopped: \(short(error))"] }
        }
    }

    /// The two most photographed named people: each alone, then photos with both.
    private func people(withCamera camera: Set<String>) async throws {
        step = "People…"
        await session.people.ensureLoaded()
        try Task.checkCancellation()
        let top = Array(session.people.named.sorted { $0.assetCount > $1.assetCount }.prefix(2))
        lines += ["", "PEOPLE (\(session.people.named.count) named)"]
        for (index, person) in top.enumerated() { try await report([person.id], "Person \(index + 1)", camera) }
        if top.count == 2 { try await report(top.map(\.id), "Both together", camera) }
    }

    private func report(_ ids: [String], _ title: String, _ camera: Set<String>) async throws {
        var filter = SearchFilterDTO()
        filter.type = .init(eq: "IMAGE")
        filter.personIds = .init(all: ids)
        let result = try await list(filter, exif: false, people: true, title: title)
        let usable = result.items.filter { camera.contains($0.id) }
        let named = Set(session.people.named.map(\.id))
        let only = usable.filter { Set(($0.people ?? []).map(\.id)).intersection(named) == Set(ids) }
        lines += [
            "\(title): \(result.timing.line)",
            "  With: \(usable.count) with camera, \(DaydreamStats.hoursCovered(usable.map(\.localDateTime))) of 24 hours",
            "  Only: \(only.count) with camera, \(DaydreamStats.hoursCovered(only.map(\.localDateTime))) of 24 hours",
        ]
    }

    /// One request at a time, with a short rest after each, so the server is never kept busy.
    private func list(
        _ filter: SearchFilterDTO, exif: Bool, people: Bool = false,
        title: String
    ) async throws -> (items: [AssetDTO], timing: DaydreamStats.Timing) {
        var items: [AssetDTO] = []
        var timing = DaydreamStats.Timing()
        var cursor: String?
        let clock = ContinuousClock()
        step = "\(title)…"
        repeat {
            try Task.checkCancellation()
            let start = clock.now
            let page = try await session.client.metadataSearch(
                MetadataSearchBody(
                    filter: filter, size: 1000, cursor: cursor, orderBy: SearchOrderDTO(), withExif: exif,
                    withPeople: people))
            items += page.items
            timing.add(page.items.count, took: (clock.now - start) / .seconds(1))
            cursor = page.nextCursor
            step = "\(title): \(items.count.formatted())"
            try await Task.sleep(for: .milliseconds(400))
        } while cursor != nil
        return (items, timing)
    }

    /// Only the kind of error: its text could hold the server's address.
    private func short(_ error: Error) -> String {
        guard let error = error as? ImmichError else { return String(describing: type(of: error)) }
        if case .http(let status, _) = error { return "HTTP \(status)" }
        return String("\(error)".prefix { $0 != "(" })
    }
}
