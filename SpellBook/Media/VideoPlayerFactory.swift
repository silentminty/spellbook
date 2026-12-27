import AVFoundation
import UniformTypeIdentifiers

/// Builds AVPlayer items that carry `x-api-key`. For hosts pinned as
/// self-signed, AVFoundation can't use our trust delegate, so requests are
/// proxied through the client's URLSession with a resource loader.
enum VideoPlayerFactory {
    static func item(for url: URL, client: ImmichClient) -> AVPlayerItem {
        if client.samples != nil { return AVPlayerItem(asset: asset(for: url, client: client)) }
        let host = url.host() ?? ""
        if TrustStore.shared.pin(for: host) != nil, var c = URLComponents(url: url, resolvingAgainstBaseURL: false) {
            c.scheme = ProxyResourceLoader.scheme + (url.scheme ?? "https")
            let asset = AVURLAsset(url: c.url!)
            let loader = ProxyResourceLoader(session: client.session, headers: client.authHeaders)
            asset.resourceLoader.setDelegate(loader, queue: loader.queue)
            let item = AVPlayerItem(asset: asset)
            objc_setAssociatedObject(item, &ProxyResourceLoader.key, loader, .OBJC_ASSOCIATION_RETAIN_NONATOMIC)
            return item
        }
        let asset = AVURLAsset(url: url, options: ["AVURLAssetHTTPHeaderFieldsKey": client.authHeaders])
        return AVPlayerItem(asset: asset)
    }

    static func asset(for url: URL, client: ImmichClient) -> AVURLAsset {
        // …/assets/<id>/video/playback
        if client.samples != nil, let id = url.pathComponents.dropLast(2).last, let file = SampleLibrary.clipFile(id) {
            return AVURLAsset(url: file)
        }
        return AVURLAsset(url: url, options: ["AVURLAssetHTTPHeaderFieldsKey": client.authHeaders])
    }
}

/// Proxies AVAssetResourceLoader range requests through a URLSession.
nonisolated final class ProxyResourceLoader: NSObject, AVAssetResourceLoaderDelegate, @unchecked Sendable {
    static let scheme = "proxy-"
    nonisolated(unsafe) static var key: UInt8 = 0
    let queue = DispatchQueue(label: "video.proxy")
    private let session: URLSession
    private let headers: [String: String]
    private var tasks: [ObjectIdentifier: URLSessionDataTask] = [:]

    init(session: URLSession, headers: [String: String]) {
        self.session = session
        self.headers = headers
    }

    func resourceLoader(
        _ resourceLoader: AVAssetResourceLoader,
        shouldWaitForLoadingOfRequestedResource loadingRequest: AVAssetResourceLoadingRequest
    ) -> Bool {
        guard let url = loadingRequest.request.url, var c = URLComponents(url: url, resolvingAgainstBaseURL: false),
            let scheme = c.scheme, scheme.hasPrefix(Self.scheme)
        else { return false }
        c.scheme = String(scheme.dropFirst(Self.scheme.count))
        guard let real = c.url else { return false }
        var req = URLRequest(url: real)
        headers.forEach { req.setValue($1, forHTTPHeaderField: $0) }
        if let d = loadingRequest.dataRequest {
            let start = d.requestedOffset
            if d.requestsAllDataToEndOfResource {
                req.setValue("bytes=\(start)-", forHTTPHeaderField: "Range")
            } else {
                req.setValue("bytes=\(start)-\(start + Int64(d.requestedLength) - 1)", forHTTPHeaderField: "Range")
            }
        }
        let id = ObjectIdentifier(loadingRequest)
        let task = session.dataTask(with: req) { [weak self] data, response, error in
            guard let self else { return }
            self.queue.async {
                self.tasks[id] = nil
                if let error { loadingRequest.finishLoading(with: error); return }
                if let http = response as? HTTPURLResponse, let info = loadingRequest.contentInformationRequest {
                    let mime = http.value(forHTTPHeaderField: "Content-Type") ?? "video/mp4"
                    info.contentType = UTType(mimeType: mime)?.identifier ?? UTType.mpeg4Movie.identifier
                    info.isByteRangeAccessSupported = true
                    if let range = http.value(forHTTPHeaderField: "Content-Range"),
                        let total = range.split(separator: "/").last, let n = Int64(total)
                    {
                        info.contentLength = n
                    } else {
                        info.contentLength = http.expectedContentLength
                    }
                }
                if let data { loadingRequest.dataRequest?.respond(with: data) }
                loadingRequest.finishLoading()
            }
        }
        tasks[id] = task
        task.resume()
        return true
    }

    func resourceLoader(
        _ resourceLoader: AVAssetResourceLoader, didCancel loadingRequest: AVAssetResourceLoadingRequest
    ) {
        tasks.removeValue(forKey: ObjectIdentifier(loadingRequest))?.cancel()
    }
}
