import AVFoundation
import SoundAnalysis

/// Owns each downloaded recording until analysis and clip extraction finish.
nonisolated enum EchoesListener {
    typealias Download = @Sendable (String) async throws -> URL
    typealias Classify = @Sendable (PCMStream) async throws -> [EchoesRules.Window]
    typealias Listen = @Sendable (String, EchoesRules.Access) async throws -> Outcome

    enum Outcome: Sendable {
        case downloadFailed
        case unreadable
        case withoutSound
        case noMatch
        case wind
        case clip(EchoesRules.Moment, URL)
    }

    enum Failure: Error {
        case unreadable
        case classifierUnavailable
        case clipWriteFailed
    }

    private static let temporaryPrefix = "echoes-"

    static func temporaryName(_ fileExtension: String) -> String {
        temporaryPrefix + UUID().uuidString + "." + fileExtension
    }

    /// Recordings and clips left behind when the app was closed in the middle of listening.
    static func removeLeftovers(in folder: URL = FileManager.default.temporaryDirectory) {
        let files = (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)) ?? []
        for file in files where file.lastPathComponent.hasPrefix(temporaryPrefix) {
            try? FileManager.default.removeItem(at: file)
        }
    }

    @concurrent static func listen(
        videoID: String, download: Download, classify: Classify = classifySound
    ) async throws -> Outcome {
        try Task.checkCancellation()
        let file: URL
        do {
            file = try await download(videoID)
        } catch {
            try Task.checkCancellation()
            return .downloadFailed
        }
        defer { try? FileManager.default.removeItem(at: file) }
        try Task.checkCancellation()

        do {
            let asset = AVURLAsset(url: file)
            let track: AVAssetTrack?
            let range: CMTimeRange
            do {
                track = try await asset.loadTracks(withMediaType: .audio).first
                guard let track else { return .withoutSound }
                range = try await track.load(.timeRange)
            } catch {
                throw Failure.unreadable
            }
            guard let track, range.duration.seconds.isFinite, range.duration.seconds > 0 else { return .unreadable }

            let source = try PCMStream(asset: asset, track: track, origin: range.start)
            let windows = try await classify(source)
            try Task.checkCancellation()
            guard source.hasSound else { return .withoutSound }
            let audible = windows.compactMap { window -> EchoesRules.Window? in
                let start = max(0, window.start)
                let end = min(window.end, range.duration.seconds)
                guard end > start, end - start <= EchoesRules.clipDuration,
                    source.rms(from: start, to: end) >= EchoesRules.silenceRMS
                else { return nil }
                return EchoesRules.Window(start: start, duration: end - start, labels: window.labels)
            }
            switch EchoesRules.match(in: audible) {
            case .wind: return .wind
            case .noMatch: return .noMatch
            case .moment(let moment):
                return try await cut(moment, from: asset, track: track, origin: range.start)
            }
        } catch Failure.unreadable {
            try Task.checkCancellation()
            return .unreadable
        }
    }

    private static func cut(
        _ moment: EchoesRules.Moment, from asset: AVAsset, track: AVAssetTrack, origin: CMTime
    ) async throws -> Outcome {
        let range = CMTimeRange(
            start: origin + CMTime(seconds: moment.start, preferredTimescale: Int32(PCMStream.sampleRate)),
            duration: CMTime(seconds: moment.duration, preferredTimescale: Int32(PCMStream.sampleRate))
        )
        let source = try PCMStream(asset: asset, track: track, origin: origin, range: range)
        let capacity = AVAudioFrameCount(ceil(moment.duration * PCMStream.sampleRate))
        guard let clip = AVAudioPCMBuffer(pcmFormat: source.format, frameCapacity: capacity),
            let samples = clip.floatChannelData?[0]
        else { throw Failure.clipWriteFailed }
        var count = 0
        while let (buffer, _) = try await source.next() {
            let length = min(Int(buffer.frameLength), Int(capacity) - count)
            guard let input = buffer.floatChannelData?[0] else { throw Failure.unreadable }
            samples.advanced(by: count).update(from: input, count: length)
            count += length
            if count == capacity { break }
        }
        guard normalize(UnsafeMutableBufferPointer(start: samples, count: count), sampleRate: PCMStream.sampleRate)
        else { return .withoutSound }
        clip.frameLength = AVAudioFrameCount(count)
        try Task.checkCancellation()

        let url = FileManager.default.temporaryDirectory.appending(path: temporaryName("caf"))
        do {
            var settings = source.format.settings
            settings[AVLinearPCMBitDepthKey] = 16
            settings[AVLinearPCMIsFloatKey] = false
            let file = try AVAudioFile(
                forWriting: url, settings: settings, commonFormat: .pcmFormatFloat32, interleaved: false)
            try file.write(from: clip)
        } catch {
            try? FileManager.default.removeItem(at: url)
            throw Failure.clipWriteFailed
        }
        return .clip(moment, url)
    }

    /// Match RMS across clips, with a peak ceiling and 20 ms fades.
    static func normalize(_ samples: UnsafeMutableBufferPointer<Float>, sampleRate: Double) -> Bool {
        guard samples.count > 1 else { return false }
        var sum: Double = 0
        var peak: Float = 0
        for sample in samples {
            sum += Double(sample) * Double(sample)
            peak = max(peak, abs(sample))
        }
        let rms = Float(sqrt(sum / Double(samples.count)))
        guard rms.isFinite, rms >= EchoesRules.silenceRMS else { return false }
        let gain = min(0.12 / rms, 0.95 / peak)
        let fade = max(1, min(samples.count / 4, Int(sampleRate * 0.02)))
        for i in samples.indices {
            let envelope = Float(min(i, samples.count - 1 - i, fade)) / Float(fade)
            samples[i] *= gain * envelope
        }
        return true
    }

    /// A single-use reader. Only a decoded buffer and small level measurements are held during classification.
    final class PCMStream {
        static let sampleRate: Double = 22_050
        let format = AVAudioFormat(standardFormatWithSampleRate: sampleRate, channels: 1)!
        private let reader: AVAssetReader
        private let provider: AVAssetReaderOutput.Provider<CMReadySampleBuffer<CMSampleBuffer.DynamicContent>>
        private let origin: CMTime
        private var levels: [(start: Double, end: Double, meanSquare: Double)] = []

        var hasSound: Bool {
            levels.contains { $0.meanSquare >= Double(EchoesRules.silenceRMS) * Double(EchoesRules.silenceRMS) }
        }

        init(asset: AVAsset, track: AVAssetTrack, origin: CMTime, range: CMTimeRange? = nil) throws {
            self.origin = origin
            do { reader = try AVAssetReader(asset: asset) } catch { throw Failure.unreadable }
            let output = AVAssetReaderTrackOutput(
                track: track,
                outputSettings: [
                    AVFormatIDKey: kAudioFormatLinearPCM,
                    AVSampleRateKey: Self.sampleRate,
                    AVNumberOfChannelsKey: 1,
                    AVLinearPCMBitDepthKey: 32,
                    AVLinearPCMIsFloatKey: true,
                    AVLinearPCMIsNonInterleaved: false,
                    AVLinearPCMIsBigEndianKey: false,
                ])
            if let range { reader.timeRange = range }
            guard reader.canAdd(output) else { throw Failure.unreadable }
            provider = reader.outputProvider(for: output)
            do { try reader.start() } catch { throw Failure.unreadable }
        }

        deinit { if reader.status == .reading { reader.cancelReading() } }

        func next() async throws -> (AVAudioPCMBuffer, AVAudioFramePosition)? {
            try Task.checkCancellation()
            let next: CMReadySampleBuffer<CMSampleBuffer.DynamicContent>?
            do { next = try await provider.next() } catch {
                try Task.checkCancellation()
                throw Failure.unreadable
            }
            guard let next else { return nil }
            guard let sample = CMReadySampleBuffer<CMReadOnlyDataBlockBuffer>(next) else { throw Failure.unreadable }
            let count = sample.sampleCount
            let offset = (sample.presentationTimeStamp - origin).seconds
            guard count > 0, offset.isFinite,
                let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(count)),
                let samples = buffer.floatChannelData?[0]
            else { throw Failure.unreadable }
            buffer.frameLength = AVAudioFrameCount(count)
            do { try sample.copyPCMData(fromRange: 0..<count, into: buffer.mutableAudioBufferList) } catch {
                throw Failure.unreadable
            }
            let power =
                UnsafeBufferPointer(start: samples, count: count).reduce(0.0) {
                    $0 + Double($1) * Double($1)
                } / Double(count)
            levels.append((offset, offset + Double(count) / Self.sampleRate, power))
            return (buffer, AVAudioFramePosition((offset * Self.sampleRate).rounded()))
        }

        func rms(from start: Double, to end: Double) -> Float {
            let energy = levels.reduce(0.0) { total, level in
                let overlap = max(0, min(end, level.end) - max(start, level.start))
                return total + overlap * level.meanSquare
            }
            return Float(sqrt(energy / (end - start)))
        }
    }

    private static func classifySound(_ source: PCMStream) async throws -> [EchoesRules.Window] {
        let analyzer = SNAudioStreamAnalyzer(format: source.format)
        let stream = AsyncThrowingStream<EchoesRules.Window, any Error>.makeStream()
        let observer: Observer
        do {
            let request = try SNClassifySoundRequest(classifierIdentifier: .version1)
            request.windowDuration = CMTime(seconds: EchoesRules.windowDuration, preferredTimescale: 600)
            request.overlapFactor = EchoesRules.windowOverlap
            observer = Observer(
                labels: EchoesRules.recognizedLabels.intersection(request.knownClassifications),
                results: stream.continuation)
            try analyzer.add(request, withObserver: observer)
        } catch {
            throw Failure.classifierUnavailable
        }
        defer {
            analyzer.removeAllRequests()
            withExtendedLifetime(observer) {}
        }
        while let (buffer, position) = try await source.next() {
            analyzer.analyze(buffer, atAudioFramePosition: position)
        }
        analyzer.completeAnalysis()
        var windows: [EchoesRules.Window] = []
        for try await window in stream.stream { windows.append(window) }
        try Task.checkCancellation()
        return windows
    }

    private final class Observer: NSObject, SNResultsObserving {
        private let labels: Set<String>
        private let results: AsyncThrowingStream<EchoesRules.Window, any Error>.Continuation

        init(labels: Set<String>, results: AsyncThrowingStream<EchoesRules.Window, any Error>.Continuation) {
            self.labels = labels
            self.results = results
        }

        func request(_ request: any SNRequest, didProduce result: any SNResult) {
            guard let result = result as? SNClassificationResult else { return }
            let scores = result.classifications.reduce(into: [String: Double]()) { scores, classification in
                if labels.contains(classification.identifier) {
                    scores[classification.identifier] = classification.confidence
                }
            }
            results.yield(
                EchoesRules.Window(
                    start: result.timeRange.start.seconds,
                    duration: result.timeRange.duration.seconds, labels: scores))
        }

        func request(_ request: any SNRequest, didFailWithError error: any Error) {
            results.finish(throwing: Failure.classifierUnavailable)
        }

        func requestDidComplete(_ request: any SNRequest) { results.finish() }
    }
}
