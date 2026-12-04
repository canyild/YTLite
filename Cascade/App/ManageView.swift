import SwiftUI

/// Add apps from the catalog, or any app or Shortcut by hand.
struct ManageView: View {
    @Environment(LauncherStore.self) private var store
    @Environment(\.dismiss) private var dismiss

    private enum Kind: String, CaseIterable {
        case scheme = "URL scheme"
        case shortcut = "Shortcut"
    }

    @State private var filter = ""
    @State private var name = ""
    @State private var target = ""
    @State private var kind = Kind.scheme

    private var catalog: [AppEntry] {
        filter.isEmpty ? Catalog.all : Catalog.all.filter { $0.name.localizedCaseInsensitiveContains(filter) }
    }

    private var customURL: String {
        kind == .shortcut ? AppEntry.shortcut(named: target.trimmingCharacters(in: .whitespaces))
                          : AppEntry.normalizedScheme(target)
    }

    private var canAdd: Bool {
        !name.trimmingCharacters(in: .whitespaces).isEmpty && !target.trimmingCharacters(in: .whitespaces).isEmpty
    }

    var body: some View {
        NavigationStack {
            List {
                Section {
                    TextField("Name", text: $name)
                    Picker("Opens with", selection: $kind) {
                        ForEach(Kind.allCases, id: \.self) { Text($0.rawValue) }
                    }
                    TextField(kind == .shortcut ? "Shortcut name" : "e.g. spotify://", text: $target)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                    Button("Add to List") {
                        store.add(AppEntry(name: name.trimmingCharacters(in: .whitespaces), url: customURL))
                        name = ""
                        target = ""
                    }
                    .disabled(!canAdd)
                } header: {
                    Text("Add your own")
                } footer: {
                    Text("For an app that isn’t in the catalog, make a Shortcut with the “Open App” action and enter its name here.")
                }

                Section("Catalog") {
                    ForEach(catalog) { app in
                        let added = store.contains(url: app.url)
                        Button {
                            if added { store.remove(url: app.url) } else { store.add(app) }
                        } label: {
                            HStack(spacing: 12) {
                                MonogramTile(app: app, size: 32)
                                Text(app.name).foregroundStyle(.primary)
                                Spacer()
                                Image(systemName: added ? "checkmark.circle.fill" : "plus.circle")
                                    .foregroundStyle(added ? Color.green : Color.secondary)
                            }
                        }
                        .accessibilityValue(added ? "In your list" : "Not in your list")
                    }
                }
            }
            .searchable(text: $filter, prompt: "Search catalog")
            .navigationTitle("Apps")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
            }
        }
    }
}
