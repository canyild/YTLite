import SwiftUI

struct LauncherView: View {
    @Environment(LauncherStore.self) private var store
    @State private var query = ""
    @State private var showingManage = false
    @FocusState private var searching: Bool

    private static let favouritesID = "★"

    private var matches: [AppEntry] {
        store.apps.alphabetical.filter { $0.name.localizedCaseInsensitiveContains(query) }
    }

    private var railLetters: [String] {
        (store.favourites.isEmpty ? [] : [Self.favouritesID]) + store.sections.map(\.id)
    }

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 2) {
                    if query.isEmpty {
                        ClockHeader()
                        if !store.favourites.isEmpty {
                            sectionLabel("Favourites").id(Self.favouritesID)
                            ForEach(store.favourites) { row($0) }
                        }
                        ForEach(store.sections) { section in
                            sectionLabel(section.id).id(section.id)
                            ForEach(section.apps) { row($0) }
                        }
                    } else {
                        ForEach(matches) { row($0) }
                        if matches.isEmpty {
                            Text("No apps match “\(query)”")
                                .foregroundStyle(.secondary)
                                .padding(.top, 40)
                                .frame(maxWidth: .infinity)
                        }
                    }
                }
                .padding(.leading, 22)
                .padding(.trailing, 58)
                .padding(.bottom, 24)
            }
            .scrollIndicators(.hidden)
            .scrollDismissesKeyboard(.immediately)
            .overlay(alignment: .trailing) {
                if query.isEmpty && !searching {
                    WaveScroller(letters: railLetters) { letter in
                        proxy.scrollTo(letter, anchor: .top)
                    }
                    .padding(.trailing, 4)
                }
            }
        }
        .background(Backdrop())
        .safeAreaInset(edge: .bottom) { bottomBar }
        .sheet(isPresented: $showingManage) {
            ManageView().environment(store)
        }
        .alert(
            "Couldn’t open \(store.failedApp?.name ?? "app")",
            isPresented: Binding(
                get: { store.failedApp != nil },
                set: { if !$0 { store.failedApp = nil } })
        ) {
            Button("OK", role: .cancel) {}
        } message: {
            Text("It may not be installed, or its link has changed. You can remove it or add it again with a different link.")
        }
    }

    private func sectionLabel(_ text: String) -> some View {
        Text(text)
            .font(.system(size: 13, weight: .semibold, design: .rounded))
            .foregroundStyle(.secondary)
            .padding(.top, 18)
            .padding(.bottom, 4)
    }

    private func row(_ app: AppEntry) -> some View {
        Button {
            store.launch(app)
        } label: {
            HStack(spacing: 14) {
                MonogramTile(app: app)
                Text(app.name)
                    .font(.system(size: 24, weight: .medium, design: .rounded))
                    .lineLimit(1)
                Spacer(minLength: 0)
            }
            .padding(.vertical, 7)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .contextMenu {
            Button {
                store.toggleFavourite(app)
            } label: {
                Label(app.isFavorite ? "Remove from Favourites" : "Add to Favourites",
                      systemImage: app.isFavorite ? "star.slash" : "star")
            }
            Button(role: .destructive) {
                store.remove(app)
            } label: {
                Label("Remove from List", systemImage: "trash")
            }
        }
    }

    /// Floating glass controls: a search pill and the manage button.
    private var bottomBar: some View {
        GlassEffectContainer(spacing: 10) {
            HStack(spacing: 10) {
                HStack(spacing: 8) {
                    Image(systemName: "magnifyingglass")
                        .foregroundStyle(.secondary)
                    TextField("Search apps", text: $query)
                        .focused($searching)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .submitLabel(.go)
                        .onSubmit {
                            // Return opens the top match, so typing two letters is enough.
                            if let first = matches.first {
                                store.launch(first)
                                query = ""
                            }
                        }
                    if !query.isEmpty {
                        Button {
                            query = ""
                        } label: {
                            Image(systemName: "xmark.circle.fill")
                                .foregroundStyle(.secondary)
                        }
                        .accessibilityLabel("Clear search")
                    }
                }
                .padding(.horizontal, 16)
                .frame(height: 48)
                .glassEffect(.regular.interactive(), in: .capsule)

                Button {
                    showingManage = true
                } label: {
                    Image(systemName: "plus")
                        .font(.system(size: 18, weight: .semibold))
                        .frame(width: 48, height: 48)
                }
                .buttonStyle(.plain)
                .glassEffect(.regular.interactive(), in: .circle)
                .accessibilityLabel("Add or remove apps")
            }
        }
        .padding(.horizontal, 16)
        .padding(.bottom, 8)
    }
}

private struct ClockHeader: View {
    var body: some View {
        TimelineView(.everyMinute) { context in
            VStack(alignment: .leading, spacing: 0) {
                Text(context.date, format: .dateTime.hour().minute())
                    .font(.system(size: 64, weight: .semibold, design: .rounded))
                Text(context.date, format: .dateTime.weekday(.wide).day().month(.wide))
                    .font(.system(size: 17, weight: .medium, design: .rounded))
                    .foregroundStyle(.secondary)
            }
            .padding(.top, 28)
            .padding(.bottom, 8)
        }
    }
}

/// Dark, softly coloured backdrop so the glass controls have something to refract.
private struct Backdrop: View {
    var body: some View {
        MeshGradient(
            width: 3, height: 3,
            points: [
                .init(0, 0), .init(0.5, 0), .init(1, 0),
                .init(0, 0.5), .init(0.6, 0.45), .init(1, 0.5),
                .init(0, 1), .init(0.5, 1), .init(1, 1),
            ],
            colors: [
                Color(red: 0.07, green: 0.08, blue: 0.18), Color(red: 0.10, green: 0.07, blue: 0.22), Color(red: 0.04, green: 0.10, blue: 0.20),
                Color(red: 0.05, green: 0.05, blue: 0.12), Color(red: 0.16, green: 0.10, blue: 0.30), Color(red: 0.03, green: 0.12, blue: 0.18),
                Color(red: 0.02, green: 0.02, blue: 0.05), Color(red: 0.04, green: 0.04, blue: 0.10), Color(red: 0.02, green: 0.05, blue: 0.09),
            ])
        .ignoresSafeArea()
    }
}
