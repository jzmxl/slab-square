import MapKit
import SwiftUI

struct AreaPin: Identifiable {
    var id: String { name }
    let name: String
    let count: Int
    let fresh: Bool
    let spot: CLLocationCoordinate2D
}

private enum Region {
    static func home(_ span: Double) -> MKCoordinateRegion {
        MKCoordinateRegion(center: CLLocationCoordinate2D(latitude: 52.957, longitude: -1.165), span: MKCoordinateSpan(latitudeDelta: span, longitudeDelta: span))
    }
}

extension Store {
    var pins: [AreaPin] {
        byArea.compactMap { item in
            MapSpots.all[item.area].map {
                AreaPin(name: item.area, count: item.stories.count, fresh: item.stories.contains(where: isNew),
                        spot: CLLocationCoordinate2D(latitude: $0.0, longitude: $0.1))
            }
        }
    }
}

private struct PinMark: View {
    let pin: AreaPin
    let chosen: Bool
    var body: some View {
        Text("\(pin.count)").font(.system(.headline, design: .rounded).weight(.heavy))
            .foregroundColor(chosen ? Theme.hex(0x3B2A00) : .white)
            .frame(minWidth: 40, minHeight: 36).padding(.horizontal, 3)
            .background(chosen ? Theme.hex(0xFFC93C) : pin.fresh ? Theme.hex(0xC42A60) : Theme.hex(0x2438C9), in: Slab(cut: 10))
            .scaleEffect(chosen ? 1.25 : 1)
    }
}

/// The still map on the home page. Tapping it opens the full one.
struct MapCard: View {
    @EnvironmentObject private var store: Store
    @State private var region = Region.home(0.13)

    var body: some View {
        NavigationLink { MapPage() } label: {
            VStack(spacing: 0) {
                Map(coordinateRegion: $region, interactionModes: [], annotationItems: store.pins) { pin in
                    MapAnnotation(coordinate: pin.spot) { PinMark(pin: pin, chosen: false) }
                }
                .frame(height: 210)
                .allowsHitTesting(false)
                HStack {
                    Text("See what's happening near you").font(Theme.headline(.headline))
                    Spacer()
                    Image(systemName: "arrow.right").font(.headline)
                }
                .foregroundColor(.white).padding(18).background(Theme.hex(0x2438C9))
            }
            .clipShape(Slab(cut: 26)).contentShape(Slab(cut: 26))
        }
        .buttonStyle(Press())
        .padding(.horizontal, 12)
        .accessibilityElement(children: .ignore).accessibilityLabel("Map of stories by area").accessibilityAddTraits(.isButton)
    }
}

struct MapPage: View {
    @EnvironmentObject private var store: Store
    @State private var region = Region.home(0.16)
    @State private var chosen: String?

    var body: some View {
        let stories = store.byArea.first { $0.area == chosen }?.stories ?? []
        VStack(spacing: 0) {
            Map(coordinateRegion: $region, annotationItems: store.pins) { pin in
                MapAnnotation(coordinate: pin.spot) {
                    Button {
                        UISelectionFeedbackGenerator().selectionChanged()
                        withAnimation(.spring(response: 0.35, dampingFraction: 0.8)) { chosen = chosen == pin.name ? nil : pin.name }
                    } label: { PinMark(pin: pin, chosen: chosen == pin.name) }
                    .accessibilityLabel("\(pin.name), \(pin.count) stories")
                }
            }
            .ignoresSafeArea(edges: .top)
            ScrollView {
                VStack(alignment: .leading, spacing: 6) {
                    HStack {
                        Text(chosen ?? "Pick a place").font(Theme.headline(.title2)).foregroundColor(Theme.ink)
                        Spacer()
                        if let chosen { FollowChip(area: chosen) }
                    }
                    .padding(.horizontal, 20).padding(.top, 18)
                    if stories.isEmpty {
                        Text(store.pins.isEmpty ? "No recent stories name a local area yet." : "Tap a number to see that area's stories. Pink means something new since your last visit.")
                            .font(.subheadline).foregroundColor(Theme.soft).padding(.horizontal, 20)
                    }
                    ForEach(stories) { StoryRow(story: $0, place: "map") }
                }
                .padding(.bottom, 20)
            }
            .frame(height: chosen == nil ? 130 : 340)
            .background(Theme.page.ignoresSafeArea())
        }
        .navigationTitle("Around Nottingham").navigationBarTitleDisplayMode(.inline)
    }
}

struct FollowChip: View {
    @EnvironmentObject private var store: Store
    let area: String
    var body: some View {
        let isTopic = Newsroom.topics.contains { $0.name == area }
        let on = isTopic ? store.choices.topics.contains(area) : store.choices.areas.contains(area)
        Button {
            UIImpactFeedbackGenerator(style: .medium).impactOccurred()
            if isTopic {
                if on { store.choices.topics.remove(area) } else { store.choices.topics.insert(area) }
            } else {
                if on { store.choices.areas.remove(area) } else { store.choices.areas.insert(area) }
            }
        } label: {
            Label(on ? "Following \(area)" : "Follow \(area)", systemImage: on ? "checkmark" : "plus")
                .font(.subheadline.weight(.semibold)).foregroundColor(on ? .white : Theme.ink)
                .padding(.horizontal, 16).frame(minHeight: 44)
                .background(on ? Theme.hex(0x2438C9) : Theme.card, in: Slab(cut: 11))
        }
        .buttonStyle(Press())
    }
}

/// First launch: choose places before seeing any news.
struct WelcomeView: View {
    @EnvironmentObject private var store: Store
    let done: () -> Void
    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    Text("Which parts of Nottingham matter to you?").font(.system(.largeTitle, design: .rounded).weight(.heavy)).foregroundColor(Theme.ink)
                    Text("Their stories move up your page. You can change this any time.").font(.body).foregroundColor(Theme.soft)
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 150), spacing: 8)], spacing: 8) {
                        ForEach(Newsroom.areas) { area in
                            let on = store.choices.areas.contains(area.name)
                            Button {
                                UISelectionFeedbackGenerator().selectionChanged()
                                if on { store.choices.areas.remove(area.name) } else { store.choices.areas.insert(area.name) }
                            } label: {
                                Text(area.name).font(Theme.headline(.headline)).foregroundColor(on ? .white : Theme.ink)
                                    .frame(maxWidth: .infinity, minHeight: 58)
                                    .background(on ? Theme.hex(0x2438C9) : Theme.card, in: Slab(cut: 13))
                            }
                            .buttonStyle(Press()).accessibilityAddTraits(on ? .isSelected : [])
                        }
                    }
                }
                .padding(20).padding(.top, 20)
            }
            Button(action: done) {
                Text(store.choices.areas.isEmpty ? "Show me everything" : "Start reading").font(.headline).foregroundColor(Theme.hex(0x3B2A00))
                    .frame(maxWidth: .infinity, minHeight: 58).background(Theme.hex(0xFFC93C), in: Slab())
            }
            .buttonStyle(Press()).padding(20)
        }
        .background(Theme.page.ignoresSafeArea())
        .interactiveDismissDisabled()
    }
}
