import ImageIO
import SwiftUI

/// A paving slab: two opposite corners cut off.
struct Slab: Shape {
    var cut: CGFloat = 18
    func path(in box: CGRect) -> Path {
        let c = min(cut, min(box.width, box.height) / 3)
        return Path { path in
            path.move(to: CGPoint(x: box.minX, y: box.minY))
            path.addLine(to: CGPoint(x: box.maxX - c, y: box.minY))
            path.addLine(to: CGPoint(x: box.maxX, y: box.minY + c))
            path.addLine(to: CGPoint(x: box.maxX, y: box.maxY))
            path.addLine(to: CGPoint(x: box.minX + c, y: box.maxY))
            path.addLine(to: CGPoint(x: box.minX, y: box.maxY - c))
            path.closeSubpath()
        }
    }
}

/// Diamond paving, drawn over a colour when a story has no picture.
struct Paving: View {
    var body: some View {
        Canvas { context, size in
            let step: CGFloat = 58
            for row in 0...Int(size.height / (step * 0.31)) + 1 {
                for column in 0...Int(size.width / step) + 1 where (row * 7 + column * 5) % 4 == 0 {
                    let x = CGFloat(column) * step + (row % 2 == 0 ? 0 : step / 2), y = CGFloat(row) * step * 0.31
                    var slab = Path()
                    slab.move(to: CGPoint(x: x, y: y - step * 0.28)); slab.addLine(to: CGPoint(x: x + step * 0.46, y: y))
                    slab.addLine(to: CGPoint(x: x, y: y + step * 0.28)); slab.addLine(to: CGPoint(x: x - step * 0.46, y: y))
                    slab.closeSubpath()
                    context.fill(slab, with: .color(.white.opacity(0.16)))
                }
            }
        }
        .accessibilityHidden(true)
    }
}

enum Pictures {
    private static let memory: NSCache<NSString, UIImage> = {
        let cache = NSCache<NSString, UIImage>()
        cache.totalCostLimit = 90_000_000
        return cache
    }()

    static func ready(_ link: String) -> UIImage? { memory.object(forKey: link as NSString) }

    private static let found = NSCache<NSString, NSString>()

    /// The feed's picture, or the one the page offers for link previews.
    static func link(for story: Story) async -> String? {
        if let image = story.image { return image }
        guard !Demo.isOn else { return nil }
        let key = "preview " + story.link
        if let old = found.object(forKey: key as NSString) as String? ?? UserDefaults.standard.string(forKey: key) { return old.isEmpty ? nil : old }
        let image = await LinkPreview.find(story.link)
        if Task.isCancelled { return image }
        found.setObject((image ?? "") as NSString, forKey: key as NSString)
        if let image { remember(key, image) }
        return image
    }

    /// Keeps the most recent few hundred answers between launches.
    private static func remember(_ key: String, _ image: String) {
        var keys = UserDefaults.standard.stringArray(forKey: "previews") ?? []
        keys.append(key)
        while keys.count > 400 { UserDefaults.standard.removeObject(forKey: keys.removeFirst()) }
        UserDefaults.standard.set(keys, forKey: "previews")
        UserDefaults.standard.set(image, forKey: key)
    }

    static func load(_ link: String) async -> UIImage? {
        if let image = ready(link) { return image }
        if Demo.isOn { return Demo.picture(link) }
        guard let url = SafeLink.web(link) else { return nil }
        let request = URLRequest(url: url, cachePolicy: .returnCacheDataElseLoad, timeoutInterval: 25)
        guard let (data, _) = try? await URLSession.shared.data(for: request) else { return nil }
        return await Task.detached(priority: .userInitiated) { () -> UIImage? in
            let options: [CFString: Any] = [kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceCreateThumbnailWithTransform: true,
                                            kCGImageSourceShouldCacheImmediately: true, kCGImageSourceThumbnailMaxPixelSize: 1300]
            guard let source = CGImageSourceCreateWithData(data as CFData, nil),
                  let small = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary) else { return nil }
            let image = UIImage(cgImage: small)
            memory.setObject(image, forKey: link as NSString, cost: small.bytesPerRow * small.height)
            return image
        }.value
    }
}

struct Picture: View {
    let story: Story
    @State private var image: UIImage?

    var body: some View {
        let shown = image ?? story.image.flatMap(Pictures.ready)
        ZStack {
            Topic.of(story).fill
            Paving()
            if let shown { Color.clear.overlay { Image(uiImage: shown).resizable().scaledToFill() }.transition(.opacity) }
        }
        .clipped()
        .accessibilityHidden(true)
        .task(id: story.id) {
            guard let link = await Pictures.link(for: story), !Task.isCancelled else { image = nil; return }
            let loaded = await Pictures.load(link)
            guard !Task.isCancelled else { return }
            withAnimation(.easeOut(duration: 0.2)) { image = loaded }
        }
    }
}

struct Topic {
    let name: String
    let fill: Color
    let ink: Color

    private static let labels = NSCache<NSString, NSString>()

    static func of(_ story: Story) -> Topic {
        let key = (story.link + story.title) as NSString
        let name = labels.object(forKey: key) as String? ?? Newsroom.label(story)
        labels.setObject(name as NSString, forKey: key)
        switch name {
        case "Forest": return Topic(name: name, fill: Theme.hex(0xC42A60), ink: .white)
        case "Food": return Topic(name: name, fill: Theme.hex(0xFFC93C), ink: Theme.hex(0x3B2A00))
        case "Traffic": return Topic(name: name, fill: Theme.hex(0xBF4A08), ink: .white)
        case "Council": return Topic(name: name, fill: Theme.hex(0x0F766E), ink: .white)
        case "Crime": return Topic(name: name, fill: Theme.hex(0x5B3DB8), ink: .white)
        case "Health": return Topic(name: name, fill: Theme.hex(0x02708E), ink: .white)
        case "Schools": return Topic(name: name, fill: Theme.hex(0x8A2F7A), ink: .white)
        case "Weather": return Topic(name: name, fill: Theme.hex(0x2F62AD), ink: .white)
        default: return Topic(name: name, fill: Theme.hex(0x2438C9), ink: .white)
        }
    }
}

struct Press: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? 0.965 : 1)
            .animation(.spring(response: 0.28, dampingFraction: 0.7), value: configuration.isPressed)
    }
}

struct StoryTile: View {
    enum Size { case tall, small, wide, wideFlipped }
    @EnvironmentObject private var store: Store
    let story: Story
    let place: String
    let size: Size

    private var topic: Topic { Topic.of(story) }

    private var words: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 6) {
                Text(topic.name).lineLimit(1)
                if store.isNew(story) { Text("New").fontWeight(.heavy) }
                Spacer(minLength: 0)
                if store.isSaved(story) { Image(systemName: "bookmark.fill").accessibilityLabel("Saved") }
                Text(Age.short(story.date)).accessibilityLabel(Age.long(story.date))
            }
            .font(.caption.weight(.medium)).opacity(0.9)
            Text(story.title)
                .font(Theme.headline(size == .tall ? .title3 : .subheadline))
                .lineLimit(size == .tall ? 6 : 4).minimumScaleFactor(0.85)
                .fixedSize(horizontal: false, vertical: size == .tall)
        }
        .foregroundColor(topic.ink)
        .multilineTextAlignment(.leading)
        .padding(.top, 11).padding(.bottom, 14).padding(.leading, 15).padding(.trailing, 12)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    var body: some View {
        Button { store.open(story, from: place) } label: {
            Group {
                switch size {
                case .tall, .small:
                    VStack(spacing: 0) {
                        Picture(story: story)
                        words.background(topic.fill)
                    }
                case .wide:
                    HStack(spacing: 0) { words.frame(maxHeight: .infinity); Picture(story: story).frame(width: 158) }
                case .wideFlipped:
                    HStack(spacing: 0) { Picture(story: story).frame(width: 158); words.frame(maxHeight: .infinity) }
                }
            }
            .background(topic.fill)
            .clipShape(Slab())
            .contentShape(Slab())
        }
        .buttonStyle(Press())
        .growSource(place + story.id)
        .storyMenu(story, place: place)
    }
}

/// Tiles laid like paving: one tall, two small, one wide, then the mirror image.
struct Mosaic: View {
    @Environment(\.dynamicTypeSize) private var type
    let stories: [Story]
    let place: String

    var body: some View {
        if type.isAccessibilitySize {
            LazyVStack(spacing: 0) { ForEach(stories) { StoryRow(story: $0, place: place) } }
        } else {
            let sets = stride(from: 0, to: stories.count, by: 4).map { Array(stories[$0..<min($0 + 4, stories.count)]) }
            LazyVStack(spacing: 8) {
                ForEach(Array(sets.enumerated()), id: \.offset) { index, set in
                    let flip = index % 2 == 1
                    if set.count == 4 {
                        HStack(spacing: 8) {
                            if flip { pair(set[1], set[2]) }
                            StoryTile(story: set[0], place: place, size: .tall)
                            if !flip { pair(set[1], set[2]) }
                        }
                        .frame(height: 392)
                        StoryTile(story: set[3], place: place, size: flip ? .wideFlipped : .wide).frame(height: 146)
                    } else {
                        ForEach(set) { StoryTile(story: $0, place: place, size: flip ? .wideFlipped : .wide).frame(height: 146) }
                    }
                }
            }
            .padding(.horizontal, 12)
        }
    }

    private func pair(_ a: Story, _ b: Story) -> some View {
        VStack(spacing: 8) {
            StoryTile(story: a, place: place, size: .small)
            StoryTile(story: b, place: place, size: .small)
        }
    }
}

/// The biggest stories, one full-width picture at a time.
struct LeadPager: View {
    @EnvironmentObject private var store: Store
    let stories: [Story]
    @State private var page = 0

    var body: some View {
        VStack(spacing: 12) {
            TabView(selection: $page) {
                ForEach(Array(stories.enumerated()), id: \.element.id) { index, story in
                    let topic = Topic.of(story)
                    Button { store.open(story, from: "lead") } label: {
                        ZStack(alignment: .bottomLeading) {
                            Picture(story: story)
                            VStack(alignment: .leading, spacing: 8) {
                                Text("\(topic.name), \(Age.long(story.date))").font(.subheadline.weight(.medium)).opacity(0.9)
                                Text(story.title).font(Theme.headline(.title)).lineLimit(5).minimumScaleFactor(0.8)
                                Text(story.others.isEmpty ? story.source : "\(story.source) and \(story.others.count) more")
                                    .font(.footnote).opacity(0.9)
                            }
                            .foregroundColor(topic.ink)
                            .multilineTextAlignment(.leading)
                            .padding(20)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .background(topic.fill, in: Slab(cut: 26))
                            .padding(.trailing, 44)
                        }
                        .clipShape(Slab(cut: 34))
                    }
                    .buttonStyle(Press())
                    .growSource("lead" + story.id)
                    .storyMenu(story, place: "lead")
                    .padding(.horizontal, 12)
                    .tag(index)
                }
            }
            .tabViewStyle(.page(indexDisplayMode: .never))
            .frame(height: 470)
            HStack(spacing: 6) {
                ForEach(stories.indices, id: \.self) { index in
                    Rectangle().fill(index == page ? Theme.accent : Theme.soft.opacity(0.3)).frame(height: 4)
                }
            }
            .padding(.horizontal, 12)
            .animation(.easeOut(duration: 0.2), value: page)
            .accessibilityHidden(true)
        }
        .onChange(of: page) { _ in UISelectionFeedbackGenerator().selectionChanged() }
        .onChange(of: stories.count) { count in if page >= count { page = 0 } }
    }
}

enum Age {
    static func short(_ date: Date) -> String {
        let minutes = max(0, Int(Date().timeIntervalSince(date) / 60))
        return minutes < 60 ? "\(max(1, minutes))m" : minutes < 1440 ? "\(minutes / 60)h" : "\(minutes / 1440)d"
    }
    static func long(_ date: Date) -> String { date.formatted(.relative(presentation: .named)) }
}

private struct GrowSpace: EnvironmentKey { static let defaultValue: Namespace.ID? = nil }
extension EnvironmentValues {
    var growSpace: Namespace.ID? {
        get { self[GrowSpace.self] }
        set { self[GrowSpace.self] = newValue }
    }
}

private struct GrowSource: ViewModifier {
    @Environment(\.growSpace) private var space
    let id: String
    func body(content: Content) -> some View {
        if #available(iOS 18.0, *), let space { content.matchedTransitionSource(id: id, in: space) } else { content }
    }
}

extension View {
    func growSource(_ id: String) -> some View { modifier(GrowSource(id: id)) }

    @ViewBuilder func grows(from id: String, in space: Namespace.ID) -> some View {
        if #available(iOS 18.0, *) { navigationTransition(.zoom(sourceID: id, in: space)) } else { self }
    }
}
