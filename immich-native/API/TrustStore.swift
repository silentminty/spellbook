import Foundation
import CryptoKit
import Security
import Synchronization

/// Per-host certificate pins for self-signed servers. A pin is the SHA-256 of
/// the leaf certificate (DER). Fingerprints are not secret, so they live in
/// UserDefaults; the API key never does.
nonisolated final class TrustStore: Sendable {
    static let shared = TrustStore()

    struct Presented: Sendable, Equatable {
        let host: String
        let fingerprint: String
        let subject: String
    }

    private let pins: Mutex<[String: String]>
    private let presented = Mutex<[String: Presented]>([:])
    private static let defaultsKey = "trust.pins"

    init() {
        let saved = UserDefaults.standard.dictionary(forKey: Self.defaultsKey) as? [String: String] ?? [:]
        pins = Mutex(saved)
    }

    func pin(for host: String) -> String? { pins.withLock { $0[host.lowercased()] } }

    var allPins: [String: String] { pins.withLock { $0 } }

    func trust(host: String, fingerprint: String) {
        let snapshot = pins.withLock { p -> [String: String] in
            p[host.lowercased()] = fingerprint
            return p
        }
        UserDefaults.standard.set(snapshot, forKey: Self.defaultsKey)
    }

    func remove(host: String) {
        let snapshot = pins.withLock { p -> [String: String] in
            p[host.lowercased()] = nil
            return p
        }
        UserDefaults.standard.set(snapshot, forKey: Self.defaultsKey)
    }

    func record(_ p: Presented) { presented.withLock { $0[p.host.lowercased()] = p } }
    func lastPresented(host: String) -> Presented? { presented.withLock { $0[host.lowercased()] } }

    static func fingerprint(of cert: SecCertificate) -> String {
        let der = SecCertificateCopyData(cert) as Data
        return SHA256.hash(data: der).map { String(format: "%02X", $0) }.joined(separator: ":")
    }

    /// Evaluates a server trust: system trust first, then a pinned fingerprint.
    func evaluate(_ trust: SecTrust, host: String) -> Bool {
        var error: CFError?
        if SecTrustEvaluateWithError(trust, &error) { return true }
        guard let chain = SecTrustCopyCertificateChain(trust) as? [SecCertificate], let leaf = chain.first else {
            return false
        }
        let fp = Self.fingerprint(of: leaf)
        let subject = (SecCertificateCopySubjectSummary(leaf) as String?) ?? host
        record(Presented(host: host, fingerprint: fp, subject: subject))
        return pin(for: host) == fp
    }
}

/// URLSession delegate applying `TrustStore` pins.
nonisolated final class TrustDelegate: NSObject, URLSessionDelegate, Sendable {
    let store: TrustStore
    init(store: TrustStore) { self.store = store }

    func urlSession(_ session: URLSession, didReceive challenge: URLAuthenticationChallenge) async
        -> (URLSession.AuthChallengeDisposition, URLCredential?)
    {
        guard challenge.protectionSpace.authenticationMethod == NSURLAuthenticationMethodServerTrust,
            let trust = challenge.protectionSpace.serverTrust
        else {
            return (.performDefaultHandling, nil)
        }
        let host = challenge.protectionSpace.host
        if store.evaluate(trust, host: host) {
            return (.useCredential, URLCredential(trust: trust))
        }
        return (.performDefaultHandling, nil)
    }
}
