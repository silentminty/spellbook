import SwiftUI

/// Everything tied to one signed-in server: the client, image pipeline and stores.
@Observable final class Session {
    let serverURL: URL
    let client: ImmichClient
    let pipeline: ImagePipeline
    let ambient: Ambient

    let timeline: TimelineStore
    let trash: TimelineStore
    let actions: AssetActions
    let people: PeopleStore
    let library: LibraryIndex
    let search: SearchStore

    var user: UserDTO?
    var version: ServerVersionDTO?
    var features = ServerFeaturesDTO.all
    var lastError: String?

    var serverName: String { serverURL.host() ?? serverURL.absoluteString }

    init(stored: StoredSession, ambient: Ambient) {
        serverURL = stored.serverURL
        client = ImmichClient(server: stored.serverURL, apiKey: stored.apiKey)
        pipeline = ImagePipeline(client: client)
        self.ambient = ambient
        timeline = TimelineStore(client: client)
        trash = TimelineStore(client: client, trashed: true)
        actions = AssetActions(client: client, timeline: timeline, trash: trash)
        people = PeopleStore(client: client)
        library = LibraryIndex(timeline: timeline, client: client)
        search = SearchStore(client: client)
    }

    func refreshServerInfo() async {
        async let me = try? client.me()
        async let v = try? client.version()
        async let f = try? client.features()
        let (u, ver, feat) = await (me, v, f)
        if let u { user = u }
        if let ver { version = ver }
        if let feat { features = feat }
        Task(priority: .background) { await pipeline.trimDisk() }
    }

    /// Foreground refresh: bucket list (counts) and people.
    func refreshOnForeground() async {
        await timeline.refreshOnForeground()
        await people.refreshIfStale()
    }

    func tearDown() {
        library.cancel()
    }
}
