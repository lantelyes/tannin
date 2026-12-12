import SwiftUI
import TanninCore

struct GameLibraryView: View {
    @Environment(AppModel.self) private var model
    @FocusState private var searching: Bool
    @State private var filter = Filter.all

    private enum Filter: String, CaseIterable, Identifiable {
        case all = "All Games", installed = "Installed", missing = "Not Installed"
        var id: Self { self }
    }

    var body: some View {
        @Bindable var model = model
        let matches = model.library.matching(model.search)
        let games = filtered(matches)
        VStack(spacing: 0) {
            HStack(spacing: 17) {
                Text("Library").font(.largeTitle.bold()).accessibilityAddTraits(.isHeader)
                Text(games.count.formatted()).font(.title3).foregroundStyle(.secondary)
                Spacer()
                Picker("Show games", selection: $filter) {
                    ForEach(Filter.allCases) { Text($0.rawValue).tag($0) }
                }
                .labelsHidden().fixedSize()
                HStack(spacing: 7) {
                    Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
                    TextField("Search games", text: $model.search)
                        .textFieldStyle(.plain)
                        .focused($searching)
                        .onSubmit {
                            if let first = games.first { model.selection = .game(first.id) }
                        }
                        .onExitCommand { model.search = ""; searching = false }
                    if !model.search.isEmpty {
                        Button("Clear search", systemImage: "xmark.circle.fill") { model.search = "" }
                            .buttonStyle(.plain).labelStyle(.iconOnly)
                    }
                }
                .padding(.horizontal, 11).padding(.vertical, 8)
                .background(Color.primary.opacity(0.065), in: Capsule()).frame(width: 225)
            }
            .padding(.horizontal, 36).padding(.top, 22).padding(.bottom, 18)
            if games.isEmpty {
                if model.library.all.isEmpty {
                    NoGamesView()
                } else {
                    ContentUnavailableView {
                        Label("No Games Found", systemImage: "magnifyingglass")
                    } description: { Text("Try another search or show all games.") } actions: {
                        Button("Show All Games") { model.search = ""; filter = .all }
                    }
                }
            } else {
                ScrollView {
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 140, maximum: 200), spacing: 23)],
                              alignment: .leading, spacing: 24) {
                        ForEach(games) { game in
                            VStack(alignment: .leading, spacing: 9) {
                                GameCoverButton(game: game).aspectRatio(2 / 3, contentMode: .fit)
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(game.name).fontWeight(.semibold)
                                        .lineLimit(2, reservesSpace: true)
                                        .truncationMode(.middle)
                                        .help(game.name)
                                    Text(caption(game)).foregroundStyle(.secondary).font(.callout).lineLimit(1)
                                }
                            }
                        }
                    }
                    .padding(.horizontal, 36).padding(.top, 8).padding(.bottom, 28)
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .onChange(of: model.focusSearch, initial: true) {
            if model.focusSearch {
                searching = true
                model.focusSearch = false
            }
        }
    }

    private func filtered(_ list: Library) -> [LibraryGame] {
        switch filter {
        case .all: list.all
        case .installed: list.installed
        case .missing: list.notInstalled
        }
    }

    private func caption(_ game: LibraryGame) -> String {
        if let text = model.profileSubtitle(game.id) { return text }
        if model.runningGames.contains(game.id) { return "Running" }
        if model.pendingInstalls.contains(game.id) || game.install == .installing { return "Installing in Steam" }
        return game.isInstalled ? "Installed" : "Not installed"
    }
}
