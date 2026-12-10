import AVFoundation

/// Finds a 2–4 s clip from a video or Live Photo that has an audio track:
/// checks for audio (cached flag), then picks the loudest window by RMS over a
/// downsampled read.
nonisolated enum AudioClipFinder {
    static let sampleRate: Double = 22_050
    static let clipSeconds: Double = 3
    static var format: AVAudioFormat { AVAudioFormat(commonFormat: .pcmFormatFloat32, sampleRate: sampleRate, channels: 1, interleaved: false)! }

    private static let flagsKey = "play.audioFlags"

    static func cachedHasAudio(_ id: String) -> Bool? {
        (UserDefaults.standard.dictionary(forKey: flagsKey) as? [String: Bool])?[id]
    }

    static func setHasAudio(_ id: String, _ v: Bool) {
        var d = UserDefaults.standard.dictionary(forKey: flagsKey) as? [String: Bool] ?? [:]
        d[id] = v
        UserDefaults.standard.set(d, forKey: flagsKey)
    }

    static func clipDir() -> URL {
        let d = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0].appending(path: "clips", directoryHint: .isDirectory)
        try? FileManager.default.createDirectory(at: d, withIntermediateDirectories: true)
        return d
    }

    /// Downloads (cached) the motion/video file for `videoId`.
    static func localFile(videoId: String, client: ImmichClient) async throws -> URL {
        let dest = clipDir().appending(path: "\(videoId).mp4")
        if FileManager.default.fileExists(atPath: dest.path) { return dest }
        let (tmp, _) = try await client.download("/assets/\(videoId)/video/playback")
        try? FileManager.default.removeItem(at: dest)
        try FileManager.default.moveItem(at: tmp, to: dest)
        return dest
    }

    /// Returns the loudest `clipSeconds` window as a mono float buffer, or nil if there's no audio.
    @concurrent static func loudestClip(file: URL) async -> AVAudioPCMBuffer? {
        let asset = AVURLAsset(url: file)
        guard let track = try? await asset.loadTracks(withMediaType: .audio).first,
              let reader = try? AVAssetReader(asset: asset) else { return nil }
        let settings: [String: Any] = [
            AVFormatIDKey: kAudioFormatLinearPCM,
            AVSampleRateKey: sampleRate,
            AVNumberOfChannelsKey: 1,
            AVLinearPCMBitDepthKey: 32,
            AVLinearPCMIsFloatKey: true,
            AVLinearPCMIsNonInterleaved: false,
            AVLinearPCMIsBigEndianKey: false,
        ]
        let output = AVAssetReaderTrackOutput(track: track, outputSettings: settings)
        guard reader.canAdd(output) else { return nil }
        reader.add(output)
        guard reader.startReading() else { return nil }
        var samples: [Float] = []
        let maxSamples = Int(sampleRate * 120)
        while samples.count < maxSamples, let sb = output.copyNextSampleBuffer(), let block = CMSampleBufferGetDataBuffer(sb) {
            let len = CMBlockBufferGetDataLength(block)
            var chunk = [Float](repeating: 0, count: len / 4)
            chunk.withUnsafeMutableBytes { raw in
                _ = CMBlockBufferCopyDataBytes(block, atOffset: 0, dataLength: len, destination: raw.baseAddress!)
            }
            samples.append(contentsOf: chunk)
        }
        reader.cancelReading()
        guard samples.count > Int(sampleRate * 0.5) else { return nil }
        let window = min(samples.count, Int(sampleRate * clipSeconds))
        let start = loudestWindowStart(samples, window: window, hop: Int(sampleRate * 0.25))
        guard let buf = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(window)) else { return nil }
        buf.frameLength = AVAudioFrameCount(window)
        let fade = min(window / 4, Int(sampleRate * 0.02))
        let dst = buf.floatChannelData![0]
        for i in 0..<window {
            var g: Float = 1
            if i < fade { g = Float(i) / Float(fade) }
            if i > window - fade { g = Float(window - i) / Float(fade) }
            dst[i] = samples[start + i] * g
        }
        // Silent clips don't count as having audio.
        let rms = sqrt((0..<window).reduce(Float(0)) { $0 + dst[$1] * dst[$1] } / Float(window))
        return rms > 0.002 ? buf : nil
    }

    /// Start index of the window with the highest RMS (prefix sums of squares).
    static func loudestWindowStart(_ s: [Float], window: Int, hop: Int) -> Int {
        guard s.count > window else { return 0 }
        var prefix = [Double](repeating: 0, count: s.count + 1)
        for i in 0..<s.count { prefix[i + 1] = prefix[i] + Double(s[i] * s[i]) }
        var best = 0
        var bestE = -1.0
        var i = 0
        while i + window <= s.count {
            let e = prefix[i + window] - prefix[i]
            if e > bestE { bestE = e; best = i }
            i += max(1, hop)
        }
        return best
    }
}
