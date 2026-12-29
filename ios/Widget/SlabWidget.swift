import SwiftUI
import WidgetKit

struct Headlines: TimelineEntry {
    let date: Date
    let stories: [Story]
}

struct Provider: TimelineProvider {
    func placeholder(in context: Context) -> Headlines { Headlines(date: Date(), stories: []) }

    func getSnapshot(in context: Context, completion: @escaping (Headlines) -> Void) {
        Task { completion(Headlines(date: Date(), stories: await load())) }
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<Headlines>) -> Void) {
        Task {
            let stories = await load()
            let wait: TimeInterval = stories.isEmpty ? 10 * 60 : 30 * 60
            completion(Timeline(entries: [Headlines(date: Date(), stories: stories)], policy: .after(Date().addingTimeInterval(wait))))
        }
    }

    private func load() async -> [Story] {
        await withTaskGroup(of: [Story].self) { group in
            for feed in Feed.builtIn where feed.kind == .news {
                group.addTask {
                    guard let data = try? await Fetch.data(feed.url) else { return [] }
                    return Array(FeedParser.stories(data, source: feed.name).prefix(20))
                }
            }
            var all: [Story] = []
            for await stories in group { all += stories }
            return Array(Newsroom.group(all).prefix(5))
        }
    }
}

struct HeadlinesView: View {
    @Environment(\.widgetFamily) private var family
    let entry: Headlines
    private let green = Color(red: 15 / 255, green: 92 / 255, blue: 70 / 255)

    var body: some View {
        let count = family == .systemSmall ? 1 : family == .systemMedium ? 2 : 5
        VStack(alignment: .leading, spacing: 9) {
            Text("Slab Square").font(.system(.subheadline, design: .serif).weight(.semibold)).foregroundColor(Color(red: 233 / 255, green: 180 / 255, blue: 76 / 255))
            if entry.stories.isEmpty {
                Text("Headlines will appear here shortly").font(.subheadline)
            }
            ForEach(entry.stories.prefix(count)) { story in
                if family == .systemSmall { line(story) } else if let link = SafeLink.toApp(story.link) {
                    Link(destination: link) { line(story) }
                }
            }
            Spacer(minLength: 0)
        }
        .foregroundColor(.white)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .widgetURL(entry.stories.first.flatMap { SafeLink.toApp($0.link) })
        .filled(green)
    }

    private func line(_ story: Story) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(story.title).font(.system(.subheadline, design: .serif).weight(.semibold)).lineLimit(family == .systemSmall ? 5 : 2)
            Text(story.source).font(.caption2).opacity(0.8)
        }
    }
}

extension View {
    @ViewBuilder func filled(_ color: Color) -> some View {
        if #available(iOS 17.0, *) { containerBackground(color, for: .widget) } else { padding().background(color) }
    }
}

@main
struct SlabWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "headlines", provider: Provider()) { HeadlinesView(entry: $0) }
            .configurationDisplayName("Nottingham headlines")
            .description("The latest local stories.")
            .supportedFamilies([.systemSmall, .systemMedium, .systemLarge])
    }
}
