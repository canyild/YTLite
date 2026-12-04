import AppIntents
import SwiftUI
import WidgetKit

struct ListEntry: TimelineEntry {
    let date: Date
    let apps: [AppEntry]
    let offset: Int
}

struct ListProvider: TimelineProvider {
    private func current() -> ListEntry {
        ListEntry(date: .now, apps: AppLibrary.load().launcherOrder, offset: AppLibrary.widgetOffset)
    }

    func placeholder(in context: Context) -> ListEntry {
        ListEntry(date: .now, apps: Catalog.starter.launcherOrder, offset: 0)
    }

    func getSnapshot(in context: Context, completion: @escaping (ListEntry) -> Void) {
        completion(current())
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<ListEntry>) -> Void) {
        completion(Timeline(entries: [current()], policy: .never))
    }
}

struct CascadeWidgetView: View {
    @Environment(\.widgetFamily) private var family
    let entry: ListEntry

    private var pageSize: Int { family == .systemLarge ? 7 : 3 }

    private var start: Int { min(entry.offset, max(0, entry.apps.count - pageSize)) }

    private var visible: ArraySlice<AppEntry> {
        entry.apps[start..<min(start + pageSize, entry.apps.count)]
    }

    var body: some View {
        HStack(spacing: 8) {
            VStack(alignment: .leading, spacing: 0) {
                if entry.apps.isEmpty {
                    Text("Open Cascade to add apps")
                        .font(.callout)
                        .foregroundStyle(.secondary)
                }
                ForEach(visible) { app in
                    Link(destination: app.widgetURL) {
                        HStack(spacing: 10) {
                            MonogramTile(app: app, size: 28)
                            Text(app.name)
                                .font(.system(size: 19, weight: .medium, design: .rounded))
                                .lineLimit(1)
                            Spacer(minLength: 0)
                            if app.isFavorite {
                                Image(systemName: "star.fill")
                                    .font(.caption2)
                                    .foregroundStyle(.secondary)
                            }
                        }
                        .frame(maxHeight: .infinity)
                    }
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)

            // The rail: the widget's stand-in for the app's wave scroller.
            VStack {
                pager("chevron.up", delta: -pageSize, enabled: start > 0)
                Spacer(minLength: 0)
                Text(visible.first?.isFavorite == true ? "★" : visible.first?.letter ?? "")
                    .font(.system(size: 13, weight: .bold, design: .rounded))
                    .foregroundStyle(.secondary)
                Spacer(minLength: 0)
                pager("chevron.down", delta: pageSize, enabled: start + pageSize < entry.apps.count)
            }
        }
        .foregroundStyle(.white)
    }

    private func pager(_ symbol: String, delta: Int, enabled: Bool) -> some View {
        Button(intent: PageIntent(delta: delta)) {
            Image(systemName: symbol)
                .font(.system(size: 13, weight: .bold))
                .frame(width: 30, height: 30)
                .background(.white.opacity(0.14), in: Circle())
        }
        .buttonStyle(.plain)
        .opacity(enabled ? 1 : 0.3)
        .disabled(!enabled)
    }
}

struct CascadeWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "CascadeWidget", provider: ListProvider()) { entry in
            CascadeWidgetView(entry: entry)
                .containerBackground(for: .widget) {
                    LinearGradient(
                        colors: [Color(red: 0.10, green: 0.11, blue: 0.20), Color(red: 0.03, green: 0.03, blue: 0.07)],
                        startPoint: .top, endPoint: .bottom)
                }
        }
        .configurationDisplayName("App List")
        .description("Your favourites and apps as one list. Use the arrows to move through it.")
        .supportedFamilies([.systemMedium, .systemLarge])
    }
}

@main
struct CascadeWidgetBundle: WidgetBundle {
    var body: some Widget { CascadeWidget() }
}
