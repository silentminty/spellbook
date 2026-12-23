import AVFoundation
import SwiftUI
import UIKit

struct EchoesSoundsView: View {
    @Environment(Session.self) private var session
    @Environment(AppModel.self) private var app
    @Environment(\.dismiss) private var dismiss
    @Environment(\.scenePhase) private var scenePhase
    @State private var confirmReset = false
    @State private var playing: EchoesRules.Clip?
    @State private var player: AVAudioPlayer?
    @State private var playbackFailed = false

    private var store: EchoesStore { session.echoes }

    var body: some View {
        let clips = store.clips
        NavigationStack {
            List {
                Section {
                    if store.isRunning {
                        Button("Stop") { store.stop() }
                    } else {
                        Button("Listen for sounds") { store.start() }
                            .disabled(session.library.state != .ready || !app.network.echoesAccess.canDownload)
                    }
                    if let progress = store.progress {
                        ProgressView(value: Double(progress.completed), total: Double(progress.total)) {
                            Text("\(progress.completed) of \(progress.total) · \(progress.found) found")
                        }
                    }
                    if let message { Text(message).foregroundStyle(.secondary) }
                    Text("\(store.listenedCount) listened to · \(clips.count) sounds found · \(store.windCount) thrown away for wind · \(store.withoutSoundCount) without sound")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                    if store.unmatchedCount > 0 {
                        Text("\(store.unmatchedCount) unreadable or without a matching sound")
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                    }
                }

                Section("Sounds") {
                    ForEach(clips.filter { !$0.isVoice }, content: row)
                }
                Section("Voices") {
                    ForEach(clips.filter(\.isVoice), content: row)
                }
                Section {
                    Button("Copy summary") { UIPasteboard.general.string = EchoesRules.summary(of: clips) }
                        .disabled(clips.isEmpty)
                    Button("Start over", role: .destructive) { confirmReset = true }
                        .disabled(store.isRunning)
                }
            }
            .navigationTitle("Echoes sounds")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
            }
            .alert("Start over?", isPresented: $confirmReset) {
                Button("Start over", role: .destructive) {
                    stopPlayback()
                    store.startOver()
                }
                Button("Cancel", role: .cancel) {}
            } message: {
                Text("This deletes the found clips and the listening history.")
            }
            .alert("Couldn’t play this clip", isPresented: $playbackFailed) {
                Button("OK", role: .cancel) {}
            }
            .onChange(of: scenePhase) { _, phase in
                if phase != .active { stopPlayback() }
            }
            .onChange(of: clips.map(\.id)) { _, ids in
                if let playing, !ids.contains(playing.id) { stopPlayback() }
            }
            // Auto-lock would end the round.
            .onChange(of: store.isRunning, initial: true) { _, running in
                UIApplication.shared.isIdleTimerDisabled = running
            }
            .onDisappear {
                UIApplication.shared.isIdleTimerDisabled = false
                store.stop()
                stopPlayback()
            }
            .task(id: playing?.id) {
                guard let player else { return }
                while player.isPlaying {
                    do { try await Task.sleep(for: .milliseconds(150)) }
                    catch { return }
                }
                if !Task.isCancelled { stopPlayback() }
            }
        }
    }

    private var message: String? {
        if session.library.state != .ready { return "Loading the library…" }
        if app.network.echoesAccess == .waitingForWiFi { return "Waiting for Wi-Fi" }
        if app.network.echoesAccess == .lowDataMode { return "Paused in Low Data Mode" }
        switch store.status {
        case .idle: return nil
        case .noRecordings: return "No more eligible recordings."
        case .classifierUnavailable: return "Sound recognition is unavailable on this device."
        case .storageError: return "Couldn’t save the sounds or listening history."
        }
    }

    private func row(_ clip: EchoesRules.Clip) -> some View {
        let isPlaying = playing?.id == clip.id
        return Button {
            playOrStop(clip)
        } label: {
            HStack(spacing: 12) {
                AssetImage(id: clip.recording.assetID, thumbhash: clip.recording.thumbhash, maxPixel: 128)
                    .frame(width: 48, height: 48)
                    .clipShape(.rect(cornerRadius: 6))
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 3) {
                    Text(clip.moment.sound.name)
                    Text("\(LocalClock.string(clip.recording.localDate, .dayMonthYear)) · \(clip.moment.confidence.formatted(.percent.precision(.fractionLength(0)))) confidence")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Spacer()
                if clip.isBad { Text("Bad").font(.caption).foregroundStyle(.secondary) }
                Image(systemName: isPlaying ? "stop.fill" : "play.fill").accessibilityHidden(true)
            }
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityHint(isPlaying ? "Stops the clip" : "Plays the clip")
        .swipeActions(allowsFullSwipe: false) {
            Button(clip.isBad ? "Undo Bad" : "Bad") { store.markBad(clip) }
                .tint(.orange)
        }
    }

    private func playOrStop(_ clip: EchoesRules.Clip) {
        let wasPlaying = playing?.id == clip.id
        stopPlayback()
        guard !wasPlaying else { return }
        do {
            let player = try AVAudioPlayer(contentsOf: store.clipURL(clip))
            let audio = AVAudioSession.sharedInstance()
            try audio.setCategory(.playback, options: .mixWithOthers)
            try audio.setActive(true)
            if player.play() {
                self.player = player
                playing = clip
            } else {
                try? audio.setActive(false, options: .notifyOthersOnDeactivation)
                playbackFailed = true
            }
        } catch {
            playbackFailed = true
        }
    }

    private func stopPlayback() {
        guard let player else { return }
        player.stop()
        self.player = nil
        playing = nil
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
    }
}
