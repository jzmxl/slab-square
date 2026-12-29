import AVFoundation
import SwiftUI

@MainActor
final class Voice: NSObject, ObservableObject, AVSpeechSynthesizerDelegate {
    @Published private(set) var speaking = false
    private let voice = AVSpeechSynthesizer()

    override init() {
        super.init()
        voice.delegate = self
    }

    func toggle(_ story: Story) {
        if speaking { stop(); return }
        try? AVAudioSession.sharedInstance().setCategory(.playback, mode: .spokenAudio, options: .duckOthers)
        try? AVAudioSession.sharedInstance().setActive(true)
        let words = AVSpeechUtterance(string: ([story.title] + (story.body ?? [story.summary])).joined(separator: ".\n"))
        words.voice = Speaker.voice
        voice.speak(words)
        speaking = true
    }

    func stop() {
        voice.stopSpeaking(at: .immediate)
        finished()
    }

    private func finished() {
        guard speaking else { return }
        speaking = false
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
    }

    nonisolated func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didFinish utterance: AVSpeechUtterance) {
        Task { @MainActor in self.finished() }
    }
}

struct ArticleView: View {
    @EnvironmentObject private var store: Store
    @Environment(\.dismiss) private var dismiss
    @StateObject private var voice = Voice()
    @AppStorage("textSize") private var textSize = 1
    @State private var trail: [Story]
    @State private var page: Page?

    init(story: Story) { _trail = State(initialValue: [story]) }

    private var story: Story { trail[trail.count - 1] }
    private var topic: Topic { Topic.of(story) }
    private var bodySize: CGFloat { [16, 18, 21, 25][max(0, min(3, textSize))] }
    private var minutes: Int { max(1, (story.body ?? []).joined(separator: " ").split(separator: " ").count / 220) }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                GeometryReader { box in
                    let pull = max(0, box.frame(in: .named("article")).minY)
                    Picture(story: story)
                        .frame(width: box.size.width, height: box.size.height + pull)
                        .clipShape(Slab(cut: 40))
                        .offset(y: -pull)
                }
                .frame(height: 380)

                VStack(alignment: .leading, spacing: 16) {
                    Text(topic.name).font(.subheadline.weight(.semibold)).foregroundColor(topic.ink)
                        .padding(.horizontal, 16).padding(.vertical, 8)
                        .background(topic.fill, in: Slab(cut: 9))
                    Text(story.title).font(Theme.headline(.largeTitle)).foregroundColor(Theme.ink)
                        .fixedSize(horizontal: false, vertical: true).accessibilityAddTraits(.isHeader)
                    Text(details).font(.subheadline).foregroundColor(Theme.soft)
                    actions
                    if let paragraphs = story.body {
                        ForEach(Array(paragraphs.enumerated()), id: \.offset) { index, text in
                            Text(text).font(.system(size: bodySize, weight: index == 0 ? .medium : .regular))
                        }
                        Button { read(story.link) } label: { Label("See the original at \(story.source)", systemImage: "arrow.up.right").foregroundColor(Theme.accent).frame(minHeight: 44) }
                    } else {
                        if !story.summary.isEmpty { Text(story.summary).font(.system(size: bodySize + 1, weight: .medium)) }
                        Button { read(story.link) } label: {
                            HStack {
                                Text("Keep reading")
                                Spacer()
                                Text(story.source).font(.subheadline).lineLimit(1)
                                Image(systemName: "arrow.right")
                            }
                            .font(.headline).foregroundColor(topic.ink)
                            .padding(20).background(topic.fill, in: Slab())
                        }
                        .buttonStyle(Press())
                    }
                    if !story.others.isEmpty { alsoCovered }
                    if !follows.isEmpty {
                        ScrollView(.horizontal, showsIndicators: false) { HStack(spacing: 8) { ForEach(follows, id: \.self) { FollowChip(area: $0) } } }
                    }
                }
                .foregroundColor(Theme.ink)
                .lineSpacing(5)
                .padding(20)

                let more = Newsroom.related(to: story, in: store.stories + store.forest)
                if !more.isEmpty { related(more) }
            }
            .padding(.bottom, 40)
        }
        .coordinateSpace(name: "article")
        .id(story.id)
        .ignoresSafeArea(edges: .top)
        .background(Theme.page.ignoresSafeArea())
        .overlay(alignment: .topLeading) {
            Button { goBack() } label: {
                Image(systemName: trail.count > 1 ? "chevron.left" : "xmark").font(.headline).foregroundColor(Theme.ink)
                    .frame(width: 46, height: 46).background(Theme.card, in: Slab(cut: 11))
            }
            .accessibilityLabel(trail.count > 1 ? "Previous story" : "Close")
            .padding(.leading, 16).padding(.top, 6)
        }
        .sheet(item: $page) { Reader(url: $0.url).ignoresSafeArea() }
        .onDisappear { voice.stop() }
    }

    private var follows: [String] {
        (Newsroom.areas + Newsroom.topics).filter { $0.matches(story.searchText) }.prefix(4).map(\.name)
    }

    private var details: String {
        let time = "\(story.source), \(Age.long(story.date))"
        return story.body == nil ? time : "\(time), \(minutes) min read"
    }

    private var actions: some View {
        HStack(spacing: 8) {
            action(store.isSaved(story) ? "bookmark.fill" : "bookmark", store.isSaved(story) ? "Remove from Saved" : "Save") {
                UIImpactFeedbackGenerator(style: .medium).impactOccurred()
                store.toggleSaved(story)
            }
            if let url = story.url {
                ShareLink(item: url) { icon("square.and.arrow.up") }.accessibilityLabel("Share")
            }
            action(voice.speaking ? "stop.fill" : "speaker.wave.2.fill", voice.speaking ? "Stop listening" : "Listen") { voice.toggle(story) }
            action("textformat.size", "Change text size") { withAnimation(.easeOut(duration: 0.15)) { textSize = (textSize + 1) % 4 } }
            action("safari", "Open the original page") { read(story.link) }
        }
    }

    private func icon(_ name: String) -> some View {
        Image(systemName: name).font(.body.weight(.semibold)).foregroundColor(Theme.accent)
            .frame(maxWidth: .infinity, minHeight: 48).background(Theme.card, in: Slab(cut: 11))
    }

    private func action(_ name: String, _ label: String, _ run: @escaping () -> Void) -> some View {
        Button(action: run) { icon(name) }.buttonStyle(Press()).accessibilityLabel(label)
    }

    private var alsoCovered: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text("Also covered by").font(Theme.headline(.headline)).padding(.bottom, 6)
            ForEach(story.others, id: \.link) { other in
                Button { read(other.link) } label: {
                    HStack { Text(other.source); Spacer(); Image(systemName: "arrow.up.right") }
                        .foregroundColor(Theme.accent).frame(minHeight: 44).contentShape(Rectangle())
                }
            }
        }
        .padding(18).background(Theme.card, in: Slab())
    }

    private func related(_ stories: [Story]) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("More like this").font(Theme.headline(.title2)).foregroundColor(Theme.ink).padding(.horizontal, 20)
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(stories) { item in
                        let colour = Topic.of(item)
                        Button { follow(item) } label: {
                            VStack(alignment: .leading, spacing: 0) {
                                Picture(story: item).frame(height: 104)
                                Text(item.title).font(Theme.headline(.subheadline)).foregroundColor(colour.ink)
                                    .multilineTextAlignment(.leading).lineLimit(4).padding(14)
                                Spacer(minLength: 0)
                            }
                            .frame(width: 194, height: 216).background(colour.fill).clipShape(Slab())
                        }
                        .buttonStyle(Press())
                    }
                }
                .padding(.horizontal, 20)
            }
        }
    }

    private func read(_ link: String) {
        voice.stop()
        if let url = SafeLink.web(link) { page = Page(url: url) }
    }

    private func follow(_ next: Story) {
        voice.stop()
        store.markRead(next.id)
        if let url = store.direct(next) { page = Page(url: url); return }
        withAnimation(.easeOut(duration: 0.25)) { trail.append(next) }
    }

    private func goBack() {
        voice.stop()
        if trail.count > 1 { withAnimation(.easeOut(duration: 0.25)) { _ = trail.removeLast() } } else { dismiss() }
    }
}
