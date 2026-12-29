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

    func toggle(_ story: Story, text: [String]) {
        if speaking { stop(); return }
        try? AVAudioSession.sharedInstance().setCategory(.playback, mode: .spokenAudio, options: .duckOthers)
        try? AVAudioSession.sharedInstance().setActive(true)
        let words = AVSpeechUtterance(string: ([story.title] + text).joined(separator: ".\n"))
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
    /// The article itself, unless this source is set to summaries.
    private var full: [Block]? {
        guard !store.choices.summaryOnly.contains(story.source), let text = story.body else { return nil }
        return story.blocks ?? text.map { Block(kind: .paragraph, text: $0) }
    }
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
                    if let full {
                        if !story.summary.isEmpty, full.first?.text.hasPrefix(String(story.summary.prefix(40))) != true {
                            Text(story.summary).font(.system(size: bodySize + 1, weight: .semibold))
                        }
                        ForEach(Array(full.enumerated()), id: \.offset) { _, block in BlockView(block: block, size: bodySize, colour: topic.fill) }
                        Text("From \(story.source)").font(.footnote).foregroundColor(Theme.soft).padding(.top, 8)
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
        var parts = [story.author.map { $0 == story.source ? story.source : "By \($0), \(story.source)" } ?? story.source]
        parts.append("Published \(Dates.stamp(story.date))")
        if let updated = story.updated, updated.timeIntervalSince(story.date) > 60 { parts.append("Updated \(Dates.stamp(updated))") }
        if full != nil { parts.append("\(minutes) min read") }
        return parts.joined(separator: "\n")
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
            action(voice.speaking ? "stop.fill" : "speaker.wave.2.fill", voice.speaking ? "Stop listening" : "Listen") { voice.toggle(story, text: full?.filter { $0.kind != .image }.map(\.text) ?? [story.summary]) }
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
        withAnimation(.easeOut(duration: 0.25)) { trail.append(next) }
    }

    private func goBack() {
        voice.stop()
        if trail.count > 1 { withAnimation(.easeOut(duration: 0.25)) { _ = trail.removeLast() } } else { dismiss() }
    }
}

struct BlockView: View {
    let block: Block
    let size: CGFloat
    let colour: Color
    var body: some View {
        switch block.kind {
        case .paragraph: Text(block.text).font(.system(size: size))
        case .heading: Text(block.text).font(.system(size: size + 5, weight: .bold, design: .rounded)).padding(.top, 8).accessibilityAddTraits(.isHeader)
        case .item:
            HStack(alignment: .firstTextBaseline, spacing: 10) {
                Slab(cut: 3).fill(colour).frame(width: 9, height: 9).accessibilityHidden(true)
                Text(block.text).font(.system(size: size))
            }
        case .quote:
            Text(block.text).font(.system(size: size + 2, weight: .medium)).padding(18)
                .frame(maxWidth: .infinity, alignment: .leading).background(Theme.card, in: Slab())
        case .image: if let link = block.image { InlinePhoto(link: link, caption: block.text) }
        }
    }
}

/// A photo inside an article. Leaves no gap if it can't be loaded.
struct InlinePhoto: View {
    let link: String
    let caption: String
    @State private var image: UIImage?
    @State private var failed = false
    var body: some View {
        if !failed {
            VStack(alignment: .leading, spacing: 8) {
                if let image {
                    Image(uiImage: image).resizable().scaledToFit().clipShape(Slab()).accessibilityLabel(caption.isEmpty ? "Photo" : caption)
                } else { Skeleton().frame(height: 210).clipShape(Slab()) }
                if !caption.isEmpty { Text(caption).font(.footnote).foregroundColor(Theme.soft).accessibilityHidden(true) }
            }
            .task {
                image = await Pictures.load(link)
                if !Task.isCancelled { failed = image == nil }
            }
        }
    }
}

struct Skeleton: View {
    @Environment(\.accessibilityReduceMotion) private var still
    @State private var bright = false
    var body: some View {
        Theme.card.overlay(Theme.soft.opacity(bright ? 0.22 : 0.06))
            .onAppear {
                guard !still else { return }
                withAnimation(.easeInOut(duration: 0.8).repeatForever(autoreverses: true)) { bright = true }
            }
            .accessibilityHidden(true)
    }
}
