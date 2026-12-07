import SwiftUI

/// A screen title in Plozz's style, with room for controls on the right.
struct ScreenHeader<Trailing: View>: View {
    let title: String
    var subtitle: String?
    @ViewBuilder var trailing: Trailing

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 12) {
            Text(title).font(.system(size: 34, weight: .heavy))
            if let subtitle { Text(subtitle).font(.system(size: 14)).foregroundStyle(.white.opacity(0.5)) }
            Spacer()
            trailing
        }
        .padding(.horizontal, Plozz.margin)
        .padding(.top, 44)
        .padding(.bottom, 8)
    }
}

extension ScreenHeader where Trailing == EmptyView {
    init(title: String, subtitle: String? = nil) {
        self.init(title: title, subtitle: subtitle) { EmptyView() }
    }
}

/// Plozz's filter chips.
struct FilterChip: View {
    let text: String
    let selected: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Text(text)
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(selected ? .black : .white.opacity(0.85))
                .padding(.horizontal, 14).padding(.vertical, 7)
                .background(selected ? AnyShapeStyle(.white) : AnyShapeStyle(.white.opacity(0.09)), in: Capsule())
                .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}

struct FilmsScreen: View {
    @EnvironmentObject private var library: Library
    @AppStorage("library.sort") private var sort = Sort.added.rawValue
    @State private var genre: String?

    enum Sort: String, CaseIterable, Identifiable {
        case added = "Recently Added", title = "Title", year = "Year"
        var id: String { rawValue }
    }

    private var shown: [Film] {
        var films = library.movies
        if let genre { films = films.filter { $0.info?.genres.contains(genre) == true } }
        switch Sort(rawValue: sort) ?? .added {
        case .added: return films.sorted { $0.addedAt > $1.addedAt }
        case .title: return films.sorted { $0.sortTitle.localizedStandardCompare($1.sortTitle) == .orderedAscending }
        case .year: return films.sorted { ($0.info?.year ?? 0) > ($1.info?.year ?? 0) }
        }
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                ScreenHeader(title: "Films", subtitle: "\(library.movies.count)") {
                    Picker("Sort By", selection: $sort) {
                        ForEach(Sort.allCases) { Text($0.rawValue).tag($0.rawValue) }
                    }
                    .pickerStyle(.menu)
                    .fixedSize()
                }
                if !library.genres.isEmpty {
                    ScrollView(.horizontal) {
                        HStack(spacing: 8) {
                            FilterChip(text: "All", selected: genre == nil) { genre = nil }
                            ForEach(library.genres, id: \.self) { g in FilterChip(text: g, selected: genre == g) { genre = g } }
                        }
                        .padding(.horizontal, Plozz.margin)
                    }
                    .scrollIndicators(.hidden)
                }
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 160), spacing: 22)], spacing: 28) {
                    ForEach(shown) { PosterCard(film: $0, width: 160) }
                }
                .padding(.horizontal, Plozz.margin)
                .padding(.top, 8)
            }
            .padding(.bottom, 40)
        }
        .scrollIndicators(.hidden)
    }
}

struct ShowsScreen: View {
    @EnvironmentObject private var library: Library

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                ScreenHeader(title: "TV Shows", subtitle: "\(library.shows.count)")
                if !library.nextUp.isEmpty {
                    Rail(title: "Next Up") {
                        ForEach(library.nextUp) { LandscapeCard(film: $0, playsDirectly: true) }
                    }
                    .padding(.bottom, 12)
                }
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 300), spacing: 22)], spacing: 28) {
                    ForEach(library.shows.sorted { $0.sortTitle.localizedStandardCompare($1.sortTitle) == .orderedAscending }) {
                        ShowLandscapeCard(show: $0)
                    }
                }
                .padding(.horizontal, Plozz.margin)
            }
            .padding(.bottom, 40)
        }
        .scrollIndicators(.hidden)
    }
}

struct SearchScreen: View {
    @EnvironmentObject private var library: Library
    @State private var query = ""
    @FocusState private var focused: Bool

    private var films: [Film] { query.trimmingCharacters(in: .whitespaces).isEmpty ? [] : library.search(query) }
    private var shows: [Show] {
        let q = query.trimmingCharacters(in: .whitespaces)
        guard !q.isEmpty else { return [] }
        return library.shows.filter { $0.title.localizedCaseInsensitiveContains(q) }
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 26) {
                HStack(spacing: 12) {
                    Image(systemName: "magnifyingglass").font(.system(size: 20, weight: .semibold)).foregroundStyle(.white.opacity(0.5))
                    TextField("Films, shows, people, genres", text: $query)
                        .textFieldStyle(.plain)
                        .font(.system(size: 22, weight: .semibold))
                        .focused($focused)
                    if !query.isEmpty {
                        Button { query = "" } label: { Image(systemName: "xmark.circle.fill").foregroundStyle(.white.opacity(0.5)) }
                            .buttonStyle(.plain).accessibilityLabel("Clear")
                    }
                }
                .padding(.horizontal, 22).frame(height: 58)
                .background(.white.opacity(0.08), in: Capsule())
                .padding(.horizontal, Plozz.margin)
                .padding(.top, 44)

                if query.isEmpty {
                    if !library.genres.isEmpty {
                        VStack(alignment: .leading, spacing: 12) {
                            RailTitle(text: "Genres")
                            FlowLayout(spacing: 8) {
                                ForEach(library.genres, id: \.self) { g in FilterChip(text: g, selected: false) { query = g } }
                            }
                        }
                        .padding(.horizontal, Plozz.margin)
                    }
                } else if films.isEmpty && shows.isEmpty {
                    ContentUnavailableView.search(text: query).padding(.top, 60)
                } else {
                    if !shows.isEmpty {
                        Rail(title: "TV Shows") { ForEach(shows) { ShowLandscapeCard(show: $0) } }
                    }
                    if !films.isEmpty {
                        VStack(alignment: .leading, spacing: 14) {
                            RailTitle(text: "Films and Episodes")
                            LazyVGrid(columns: [GridItem(.adaptive(minimum: 160), spacing: 22)], spacing: 28) {
                                ForEach(films) { PosterCard(film: $0, width: 160) }
                            }
                        }
                        .padding(.horizontal, Plozz.margin)
                    }
                }
            }
            .padding(.bottom, 40)
        }
        .scrollIndicators(.hidden)
        .onAppear { focused = true }
    }
}

struct DownloadsScreen: View {
    @EnvironmentObject private var library: Library
    @EnvironmentObject private var downloads: DownloadCenter

    private var items: [(Film, Download)] {
        downloads.downloads.values.sorted { $0.added > $1.added }.compactMap { d in library.film(d.id).map { ($0, d) } }
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                ScreenHeader(title: "Downloads",
                             subtitle: "\(downloads.usedSpace.fileSize) used · \(Folders.freeSpace.fileSize) free")
                if items.isEmpty {
                    ContentUnavailableView("No Downloads", systemImage: "arrow.down.circle",
                                           description: Text("Download films to watch them without a connection: right-click a film, or use Download on its page."))
                        .padding(.top, 80)
                } else {
                    VStack(spacing: 10) {
                        ForEach(items, id: \.1.id) { film, download in
                            NavigationLink(value: film) {
                                DownloadRow(film: film, download: download)
                                    .padding(14)
                                    .background(Plozz.tile, in: RoundedRectangle(cornerRadius: Plozz.corner, style: .continuous))
                                    .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                            .contextMenu {
                                Button(download.state == .ready ? "Delete Download" : "Cancel Download", role: .destructive) {
                                    downloads.remove(download)
                                }
                            }
                        }
                    }
                    .padding(.horizontal, Plozz.margin)
                }
            }
            .padding(.bottom, 40)
        }
        .scrollIndicators(.hidden)
    }
}

struct SettingsScreen: View {
    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            ScreenHeader(title: "Settings")
            SettingsView()
                .formStyle(.grouped)
                .scrollContentBackground(.hidden)
                .frame(maxWidth: 760)
                .padding(.horizontal, Plozz.margin - 20)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }
}

/// First run: Plozz's dark gradient, the app's name, one white button.
struct PlozzSignIn: View {
    @EnvironmentObject private var account: GoogleAccount
    @EnvironmentObject private var library: Library
    @State private var working = false
    @State private var problem: String?

    var body: some View {
        ZStack {
            Plozz.backgroundGradient.ignoresSafeArea()
            RadialGradient(colors: [Plozz.accent.opacity(0.25), .clear], center: .top, startRadius: 10, endRadius: 600)
                .ignoresSafeArea()
            VStack(spacing: 0) {
                Spacer()
                Image("Reel")
                    .resizable().scaledToFit()
                    .frame(width: 112, height: 112)
                    .clipShape(RoundedRectangle(cornerRadius: 26, style: .continuous))
                    .shadow(color: Plozz.accent.opacity(0.45), radius: 40)
                    .accessibilityHidden(true)
                Text("Reel Plozz").font(.system(size: 46, weight: .heavy)).padding(.top, 26)
                Text("Your films and channels, straight from Google Drive. On any network, in their original quality.")
                    .font(.system(size: 17)).foregroundStyle(.white.opacity(0.65))
                    .multilineTextAlignment(.center).frame(maxWidth: 460).padding(.top, 10)
                Spacer()
                VStack(spacing: 14) {
                    if let problem {
                        Text(problem).font(.footnote).foregroundStyle(.orange).multilineTextAlignment(.center)
                    }
                    Button {
                        working = true
                        Task {
                            do {
                                try await account.signIn()
                                await library.refresh()
                                await library.refreshGuide()
                            } catch {
                                if (error as NSError).code != 1 { problem = error.localizedDescription }
                            }
                            working = false
                        }
                    } label: {
                        HStack(spacing: 10) {
                            if working { ProgressView().controlSize(.small).tint(.black) }
                            Text("Sign In with Google").font(.system(size: 16, weight: .semibold))
                        }
                        .foregroundStyle(.black)
                        .frame(width: 300, height: 50)
                        .background(.white, in: Capsule())
                        .contentShape(Capsule())
                    }
                    .buttonStyle(PressFade())
                    .disabled(working)
                    .keyboardShortcut(.defaultAction)
                    Text("Use the Google account Reel Server uploads to. Reel Plozz only sees the films Reel put in your Drive.")
                        .font(.footnote).foregroundStyle(.white.opacity(0.5))
                        .multilineTextAlignment(.center).frame(maxWidth: 420)
                }
                .padding(.bottom, 56)
            }
            .padding(.horizontal, 32)
        }
    }
}
