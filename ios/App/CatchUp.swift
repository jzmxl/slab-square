import AVFoundation
import MediaPlayer
import SwiftUI

enum Speaker {
    /// The most natural British voice installed on the phone.
    static let voice: AVSpeechSynthesisVoice? = {
        let british = AVSpeechSynthesisVoice.speechVoices().filter { $0.language == "en-GB" }
        return british.max { $0.quality.rawValue < $1.quality.rawValue } ?? AVSpeechSynthesisVoice(language: "en-GB")
    }()
}

/// Reads the main stories aloud, one after another, with Lock Screen controls.
@MainActor
final class BriefingPlayer: NSObject, ObservableObject, AVSpeechSynthesizerDelegate {
    @Published private(set) var index = 0
    @Published private(set) var playing = false
    @Published private(set) var ended = false
    let stories: [Story]
    private let voice = AVSpeechSynthesizer()
    private var current: ObjectIdentifier?
    private var line: AVSpeechUtterance?
    private var targets: [(MPRemoteCommand, Any)] = []

    init(_ stories: [Story]) {
        self.stories = stories
        super.init()
        voice.delegate = self
    }

    func start() {
        guard !stories.isEmpty, !Demo.isOn else { return }
        try? AVAudioSession.sharedInstance().setCategory(.playback, mode: .spokenAudio)
        try? AVAudioSession.sharedInstance().setActive(true)
        let centre = MPRemoteCommandCenter.shared()
        func add(_ command: MPRemoteCommand, _ run: @escaping @MainActor () -> Void) {
            targets.append((command, command.addTarget { _ in Task { @MainActor in run() }; return .success }))
        }
        add(centre.playCommand) { [weak self] in self?.resume() }
        add(centre.pauseCommand) { [weak self] in self?.pause() }
        add(centre.togglePlayPauseCommand) { [weak self] in self?.toggle() }
        add(centre.nextTrackCommand) { [weak self] in self?.move(1) }
        add(centre.previousTrackCommand) { [weak self] in self?.move(-1) }
        speak()
    }

    private func speak() {
        voice.stopSpeaking(at: .immediate)
        let words = AVSpeechUtterance(string: Briefing.words(stories[index], index: index, count: stories.count))
        words.voice = Speaker.voice
        words.postUtteranceDelay = 0.5
        line = words
        current = ObjectIdentifier(words)
        ended = false
        playing = true
        voice.speak(words)
        MPNowPlayingInfoCenter.default().nowPlayingInfo = [MPMediaItemPropertyTitle: stories[index].title,
                                                           MPMediaItemPropertyArtist: "Notts News catch-up",
                                                           MPNowPlayingInfoPropertyPlaybackRate: 1.0]
    }

    func toggle() { playing ? pause() : resume() }

    func pause() {
        guard playing else { return }
        voice.pauseSpeaking(at: .word)
        playing = false
        MPNowPlayingInfoCenter.default().nowPlayingInfo?[MPNowPlayingInfoPropertyPlaybackRate] = 0.0
    }

    func resume() {
        guard !playing else { return }
        if ended { index = 0; speak(); return }
        if voice.isPaused {
            voice.continueSpeaking()
            playing = true
            MPNowPlayingInfoCenter.default().nowPlayingInfo?[MPNowPlayingInfoPropertyPlaybackRate] = 1.0
        } else { speak() }
    }

    func move(_ step: Int) {
        let next = index + step
        guard stories.indices.contains(next) else { return }
        index = next
        if !Demo.isOn { speak() }
    }

    func stop() {
        current = nil
        voice.stopSpeaking(at: .immediate)
        playing = false
        for (command, target) in targets { command.removeTarget(target) }
        targets = []
        MPNowPlayingInfoCenter.default().nowPlayingInfo = nil
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
    }

    private func finished(_ id: ObjectIdentifier) {
        guard id == current else { return }
        if index + 1 < stories.count { index += 1; speak() } else { playing = false; ended = true }
    }

    nonisolated func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didFinish utterance: AVSpeechUtterance) {
        let id = ObjectIdentifier(utterance)
        Task { @MainActor in self.finished(id) }
    }
}

struct CatchUpView: View {
    @EnvironmentObject private var store: Store
    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var still
    @StateObject private var player: BriefingPlayer
    @State private var article: Story?
    @State private var page: Page?

    init(stories: [Story]) { _player = StateObject(wrappedValue: BriefingPlayer(stories)) }

    private var story: Story { player.stories[player.index] }

    var body: some View {
        let topic = Topic.of(story)
        ZStack(alignment: .bottom) {
            Picture(story: story)
                .id(story.id)
                .scaleEffect(still ? 1 : 1.02)
                .transition(.opacity)
                .ignoresSafeArea()
            VStack(spacing: 0) {
                VStack(alignment: .leading, spacing: 12) {
                    Text("\(topic.name), \(Age.long(story.date))").font(.subheadline.weight(.semibold)).opacity(0.9)
                    Text(story.title).font(Theme.headline(.title)).minimumScaleFactor(0.7).lineLimit(6)
                    if !story.summary.isEmpty { Text(story.summary).font(.body).lineLimit(5).opacity(0.95) }
                    Button {
                        player.pause()
                        store.markRead(story.id)
                        if let url = store.direct(story) { page = Page(url: url) } else { article = story }
                    } label: {
                        Label("Open the story", systemImage: "arrow.up.forward").font(.headline).frame(minHeight: 44)
                    }
                    .buttonStyle(Press())
                }
                .foregroundColor(topic.ink)
                .multilineTextAlignment(.leading)
                .padding(24)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(topic.fill, in: Slab(cut: 34))
                .padding(.horizontal, 12)

                HStack(spacing: 36) {
                    control("backward.end.fill", "Previous story") { player.move(-1) }
                    control(player.playing ? "pause.fill" : "play.fill", player.playing ? "Pause" : "Play", large: true) { player.toggle() }
                    control("forward.end.fill", "Next story") { player.move(1) }
                }
                .padding(.vertical, 18)
                .frame(maxWidth: .infinity)
                .background(Theme.page.ignoresSafeArea())
                .padding(.top, 14)
            }
        }
        .overlay(alignment: .top) {
            HStack(spacing: 14) {
                HStack(spacing: 5) {
                    ForEach(player.stories.indices, id: \.self) { item in
                        Rectangle().fill(item <= player.index ? Color.white : Color.white.opacity(0.35)).frame(height: 4)
                    }
                }
                .accessibilityElement().accessibilityLabel("Story \(player.index + 1) of \(player.stories.count)")
                Button { dismiss() } label: {
                    Image(systemName: "xmark").font(.headline).foregroundColor(Theme.ink).frame(width: 46, height: 46).background(Theme.card, in: Slab(cut: 11))
                }
                .accessibilityLabel("Close")
            }
            .padding(.leading, 16).padding(.trailing, 12).padding(.vertical, 8)
            .background(Color.black.opacity(0.45).ignoresSafeArea())
        }
        .animation(still ? nil : .easeInOut(duration: 0.35), value: player.index)
        .background(Theme.page.ignoresSafeArea())
        .contentShape(Rectangle())
        .gesture(DragGesture(minimumDistance: 40).onEnded { drag in
            if abs(drag.translation.width) > abs(drag.translation.height) { player.move(drag.translation.width < 0 ? 1 : -1) }
        })
        .sheet(item: $page) { Reader(url: $0.url).ignoresSafeArea() }
        .fullScreenCover(item: $article) { ArticleView(story: $0).environmentObject(store).tint(Theme.accent) }
        .onAppear { if !player.playing && !player.ended && article == nil { player.start() } }
        .onDisappear { if article == nil { player.stop() } }
    }

    private func control(_ icon: String, _ label: String, large: Bool = false, _ run: @escaping () -> Void) -> some View {
        Button { UIImpactFeedbackGenerator(style: .light).impactOccurred(); run() } label: {
            Image(systemName: icon).font(large ? .title : .title3).foregroundColor(large ? .white : Theme.ink)
                .frame(width: large ? 78 : 56, height: large ? 60 : 56)
                .background(large ? Theme.hex(0x2438C9) : Theme.card, in: Slab(cut: 13))
        }
        .buttonStyle(Press()).accessibilityLabel(label)
    }
}
