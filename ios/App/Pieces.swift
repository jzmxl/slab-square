import SwiftUI
import SafariServices

enum Theme {
    private static func pair(_ light: UInt32, _ dark: UInt32) -> Color {
        func make(_ hex: UInt32) -> UIColor {
            UIColor(red: CGFloat(hex >> 16 & 255) / 255, green: CGFloat(hex >> 8 & 255) / 255, blue: CGFloat(hex & 255) / 255, alpha: 1)
        }
        return Color(UIColor { $0.userInterfaceStyle == .dark ? make(dark) : make(light) })
    }
    static let accent = pair(0x2438C9, 0x9AA6FF)
    static let page = pair(0xF1F3F8, 0x0D101D)
    static let card = pair(0xFFFFFF, 0x1C2138)
    static let ink = pair(0x171C33, 0xF1F3FA)
    static let soft = pair(0x59607A, 0xA3ABC6)
    static let gold = pair(0xFFC93C, 0xB98A10)

    static func hex(_ value: UInt32) -> Color { pair(value, value) }
    static func headline(_ style: Font.TextStyle) -> Font { .system(style, design: .rounded).weight(.bold) }
}

/// The publisher's own page, opened in Reader where the page allows it.
struct Reader: UIViewControllerRepresentable {
    @Environment(\.dismiss) private var dismiss
    let url: URL

    final class Closer: NSObject, SFSafariViewControllerDelegate {
        var close: () -> Void = {}
        func safariViewControllerDidFinish(_ controller: SFSafariViewController) { close() }
    }
    func makeCoordinator() -> Closer { Closer() }

    func makeUIViewController(context: Context) -> SFSafariViewController {
        let options = SFSafariViewController.Configuration()
        options.entersReaderIfAvailable = true
        let page = SFSafariViewController(url: url, configuration: options)
        page.delegate = context.coordinator
        page.preferredControlTintColor = UIColor(Theme.accent)
        return page
    }
    func updateUIViewController(_ controller: SFSafariViewController, context: Context) { context.coordinator.close = { dismiss() } }
}

struct StoryRow: View {
    @EnvironmentObject private var store: Store
    let story: Story
    var place = "row"

    var body: some View {
        Button { store.open(story, from: place) } label: {
            HStack(alignment: .top, spacing: 14) {
                Picture(story: story).frame(width: 104, height: 84).clipShape(Slab(cut: 13))
                VStack(alignment: .leading, spacing: 5) {
                    Text(story.title).font(Theme.headline(.headline))
                        .foregroundColor(store.read.contains(story.id) ? Theme.soft : Theme.ink)
                        .fixedSize(horizontal: false, vertical: true)
                    Text("\(story.source), \(Age.long(story.date))").font(.caption).foregroundColor(Theme.soft)
                }
                .multilineTextAlignment(.leading)
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 20).padding(.vertical, 10)
            .contentShape(Rectangle())
        }
        .buttonStyle(Press())
        .growSource(place + story.id)
        .storyMenu(story, place: place)
    }
}

private struct StoryMenu: ViewModifier {
    @EnvironmentObject private var store: Store
    let story: Story
    let place: String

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
            }
            .accessibilityAction(named: store.isSaved(story) ? "Remove from Saved" : "Save") { store.toggleSaved(story) }
    }
}

extension View {
    func storyMenu(_ story: Story, place: String) -> some View { modifier(StoryMenu(story: story, place: place)) }
}

struct Notice: View {
    let icon: String
    let title: String
    let detail: String
    var body: some View {
        VStack(spacing: 10) {
            Image(systemName: icon).font(.largeTitle).foregroundColor(Theme.accent)
            Text(title).font(Theme.headline(.title3)).foregroundColor(Theme.ink)
            Text(detail).font(.subheadline).foregroundColor(Theme.soft)
        }
        .multilineTextAlignment(.center)
        .padding(40)
        .frame(maxWidth: .infinity)
    }
}
