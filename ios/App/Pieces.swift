import SwiftUI
import SafariServices

enum Theme {
    private static func pair(_ light: UInt32, _ dark: UInt32) -> Color {
        func make(_ hex: UInt32) -> UIColor {
            UIColor(red: CGFloat(hex >> 16 & 255) / 255, green: CGFloat(hex >> 8 & 255) / 255, blue: CGFloat(hex & 255) / 255, alpha: 1)
        }
        return Color(UIColor { $0.userInterfaceStyle == .dark ? make(dark) : make(light) })
    }
    static let green = pair(0x0F5C46, 0x7CCBB0)
    static let band = pair(0x0F5C46, 0x124A3A)
    static let mint = pair(0xE8F2ED, 0x18231F)
    static let gold = pair(0xE9B44C, 0xE9B44C)
    static let page = pair(0xFFFFFF, 0x0D1311)
    static let ink = pair(0x14201B, 0xEDF3F0)
    static let soft = pair(0x55645D, 0x9BABA4)

    static func headline(_ style: Font.TextStyle) -> Font { .system(style, design: .serif).weight(.semibold) }
}

/// The publisher's own page, opened in Reader where the page allows it.
struct Reader: UIViewControllerRepresentable {
    let url: URL
    func makeUIViewController(context: Context) -> SFSafariViewController {
        let options = SFSafariViewController.Configuration()
        options.entersReaderIfAvailable = true
        return SFSafariViewController(url: url, configuration: options)
    }
    func updateUIViewController(_ controller: SFSafariViewController, context: Context) {}
}

struct Photo: View {
    let link: String
    var body: some View {
        Color.clear.overlay {
            AsyncImage(url: SafeLink.web(link)) { phase in
                if let image = phase.image { image.resizable().scaledToFill() } else { Theme.mint }
            }
        }
        .clipped()
        .accessibilityHidden(true)
    }
}

struct Byline: View {
    let story: Story
    var body: some View {
        let more = story.others.isEmpty ? "" : " + \(story.others.count) more"
        Text("\(story.source)\(more), \(story.date.formatted(.relative(presentation: .named)))")
            .font(.caption)
    }
}

struct LeadStory: View {
    @EnvironmentObject private var store: Store
    let story: Story

    var body: some View {
        Button { store.open(story) } label: {
            VStack(alignment: .leading, spacing: 0) {
                if let image = story.image { Photo(link: image).frame(height: 215) }
                VStack(alignment: .leading, spacing: 10) {
                    Text(story.title).font(Theme.headline(.title)).fixedSize(horizontal: false, vertical: true)
                    if !story.summary.isEmpty { Text(story.summary).font(.subheadline).lineLimit(3).opacity(0.85) }
                    Byline(story: story).opacity(0.85)
                }
                .foregroundColor(.white)
                .multilineTextAlignment(.leading)
                .padding(20)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(Theme.band)
            }
        }
        .buttonStyle(.plain)
        .storyMenu(story)
    }
}

struct StoryRow: View {
    @EnvironmentObject private var store: Store
    let story: Story

    var body: some View {
        Button { store.open(story) } label: {
            HStack(alignment: .top, spacing: 14) {
                VStack(alignment: .leading, spacing: 6) {
                    Text(story.title).font(Theme.headline(.headline))
                        .foregroundColor(store.read.contains(story.id) ? Theme.soft : Theme.ink)
                        .fixedSize(horizontal: false, vertical: true)
                    Byline(story: story).foregroundColor(Theme.soft)
                }
                .multilineTextAlignment(.leading)
                Spacer(minLength: 0)
                if let image = story.image {
                    Photo(link: image).frame(width: 92, height: 72).clipShape(RoundedRectangle(cornerRadius: 8))
                }
            }
            .padding(.horizontal, 20).padding(.vertical, 14)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .storyMenu(story)
    }
}

private struct StoryMenu: ViewModifier {
    @EnvironmentObject private var store: Store
    let story: Story

    func body(content: Content) -> some View {
        content
            .contextMenu {
                Button { store.toggleSaved(story) } label: {
                    Label(store.isSaved(story) ? "Remove from Saved" : "Save", systemImage: store.isSaved(story) ? "bookmark.slash" : "bookmark")
                }
                if let url = story.url {
                    ShareLink(item: url) { Label("Share", systemImage: "square.and.arrow.up") }
                    Button { try? SSReadingList.default()?.addItem(with: url, title: story.title, previewText: story.summary) } label: {
                        Label("Add to Reading List", systemImage: "eyeglasses")
                    }
                }
                ForEach(story.others, id: \.link) { other in
                    Button { store.open(link: other.link, markRead: story.id) } label: { Label("Read at \(other.source)", systemImage: "newspaper") }
                }
            }
            .accessibilityAction(named: store.isSaved(story) ? "Remove from Saved" : "Save") { store.toggleSaved(story) }
    }
}

extension View {
    func storyMenu(_ story: Story) -> some View { modifier(StoryMenu(story: story)) }
}

struct Notice: View {
    let icon: String
    let title: String
    let detail: String
    var body: some View {
        VStack(spacing: 10) {
            Image(systemName: icon).font(.largeTitle).foregroundColor(Theme.green)
            Text(title).font(Theme.headline(.title3)).foregroundColor(Theme.ink)
            Text(detail).font(.subheadline).foregroundColor(Theme.soft)
        }
        .multilineTextAlignment(.center)
        .padding(40)
        .frame(maxWidth: .infinity)
    }
}

struct StoryList: View {
    let stories: [Story]
    var body: some View {
        LazyVStack(spacing: 0) {
            ForEach(Array(stories.enumerated()), id: \.element.id) { index, story in
                if index == 0 { LeadStory(story: story) } else {
                    StoryRow(story: story)
                    Divider().padding(.leading, 20)
                }
            }
        }
    }
}
