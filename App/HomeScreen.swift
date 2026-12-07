import SwiftUI

struct HomeScreen: View {
    @EnvironmentObject private var app: AppModel
    @EnvironmentObject private var library: Library
    @EnvironmentObject private var downloads: DownloadCenter

    /// What the hero cycles through: what you're watching first, then the newest films.
    private var heroes: [Film] {
        var seen = Set<String>()
        let pool = library.continueWatching.filter { !$0.isEpisode } + library.movies.sorted { $0.addedAt > $1.addedAt }
        return pool.filter { seen.insert($0.id).inserted }.prefix(6).map { $0 }
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 34) {
                if heroes.isEmpty {
                    EmptyHome()
                } else {
                    HeroCarousel(films: heroes)
                }
                if let problem = library.problem {
                    Label(problem, systemImage: "wifi.exclamationmark")
                        .font(.callout).foregroundStyle(.secondary)
                        .padding(.horizontal, Plozz.margin)
                }
                if !library.continueWatching.isEmpty {
                    Rail(title: "Continue Watching") {
                        ForEach(library.continueWatching) { LandscapeCard(film: $0, playsDirectly: true) }
                    }
                }
                if let channels = library.guide?.channels, !channels.isEmpty {
                    Rail(title: "Live Now") {
                        ForEach(channels) { LiveNowCard(channel: $0) }
                    }
                }
                if !library.nextUp.isEmpty {
                    Rail(title: "Next Up") {
                        ForEach(library.nextUp) { LandscapeCard(film: $0, playsDirectly: true) }
                    }
                }
                if !library.movies.isEmpty {
                    Rail(title: "Recently Added Films") {
                        ForEach(library.movies.sorted { $0.addedAt > $1.addedAt }.prefix(20)) { LandscapeCard(film: $0) }
                    }
                }
                if !library.shows.isEmpty {
                    Rail(title: "TV Shows") {
                        ForEach(library.shows.sorted { $0.addedAt > $1.addedAt }.prefix(20)) { ShowLandscapeCard(show: $0) }
                    }
                }
                ForEach(library.genreRows, id: \.genre) { row in
                    Rail(title: row.genre) {
                        ForEach(row.films.prefix(20)) { PosterCard(film: $0, width: 170) }
                    }
                }
                if !library.myList.isEmpty {
                    Rail(title: "My List") {
                        ForEach(library.myList) { PosterCard(film: $0, width: 170) }
                    }
                }
                let saved = library.films.filter { downloads.download(for: $0)?.state == .ready }
                if !saved.isEmpty {
                    Rail(title: "On This Mac") {
                        ForEach(saved) { LandscapeCard(film: $0) }
                    }
                }
            }
            .padding(.bottom, 40)
        }
        .scrollIndicators(.hidden)
        .ignoresSafeArea(edges: .top)
        .refreshable { await library.refresh() }
    }
}

/// Plozz's hero: a full-bleed backdrop that changes every few seconds, big title, a line about it, the overview,
/// and Play / My List / Details. Dots underneath pick a film; it stops changing while the pointer is over it.
struct HeroCarousel: View {
    let films: [Film]
    @EnvironmentObject private var library: Library
    @State private var index = 0
    @State private var hovering = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var film: Film { films[min(index, films.count - 1)] }

    var body: some View {
        GeometryReader { geometry in
            let height = geometry.size.height
            ZStack(alignment: .bottomLeading) {
                ZStack {
                    ForEach(films.indices, id: \.self) { i in
                        Artwork(url: films[i].backdropURL)
                            .opacity(i == index ? 1 : 0)
                    }
                }
                .frame(width: geometry.size.width, height: height)
                .clipped()
                .overlay {
                    LinearGradient(stops: [.init(color: Plozz.background.opacity(0.0), location: 0.35),
                                           .init(color: Plozz.background.opacity(0.75), location: 0.78),
                                           .init(color: Plozz.background, location: 1)],
                                   startPoint: .top, endPoint: .bottom)
                }
                .overlay {
                    LinearGradient(colors: [Plozz.background.opacity(0.85), .clear], startPoint: .leading, endPoint: .center)
                }
                .accessibilityHidden(true)

                VStack(alignment: .leading, spacing: 12) {
                    Text(film.title)
                        .font(.system(size: 52, weight: .heavy))
                        .lineLimit(2)
                        .minimumScaleFactor(0.6)
                        .shadow(color: .black.opacity(0.4), radius: 12)
                    if !film.plozzMeta.isEmpty {
                        Text(film.plozzMeta).font(.system(size: 15, weight: .medium)).foregroundStyle(.white.opacity(0.85))
                    }
                    if let overview = film.info?.tagline ?? film.info?.overview {
                        Text(overview)
                            .font(.system(size: 15))
                            .foregroundStyle(.white.opacity(0.7))
                            .lineLimit(3)
                            .frame(maxWidth: 520, alignment: .leading)
                    }
                    HStack(spacing: 12) {
                        PlozzPlayButton(film: film)
                        let favorite = library.state(film).favorite
                        PlozzRoundButton(symbol: favorite ? "bookmark.fill" : "bookmark",
                                         label: favorite ? "Remove from My List" : "Add to My List") {
                            library.update(film) { $0.favorite.toggle() }
                        }
                        NavigationLink(value: film) {
                            Image(systemName: "info")
                                .font(.system(size: 17, weight: .bold))
                                .foregroundStyle(.white)
                                .frame(width: 50, height: 50)
                                .background(.ultraThinMaterial, in: Circle())
                                .overlay(Circle().strokeBorder(.white.opacity(0.18), lineWidth: 1))
                        }
                        .buttonStyle(PressFade())
                        .help("Details")
                        .accessibilityLabel("Details")
                    }
                    .padding(.top, 6)
                    if films.count > 1 {
                        HStack(spacing: 7) {
                            ForEach(films.indices, id: \.self) { i in
                                Capsule()
                                    .fill(.white.opacity(i == index ? 0.95 : 0.3))
                                    .frame(width: i == index ? 22 : 7, height: 7)
                                    .onTapGesture { withAnimation(.easeInOut(duration: 0.5)) { index = i } }
                            }
                        }
                        .padding(.top, 12)
                        .accessibilityHidden(true)
                    }
                }
                .padding(.horizontal, Plozz.margin)
                .padding(.bottom, 8)
                .id(film.id)
                .transition(.opacity)
            }
        }
        .frame(height: 600)
        .onHover { hovering = $0 }
        .task(id: films.map(\.id)) {
            while !Task.isCancelled {
                try? await Task.sleep(nanoseconds: 8_000_000_000)
                guard !hovering, !reduceMotion, films.count > 1 else { continue }
                withAnimation(.easeInOut(duration: 0.8)) { index = (index + 1) % films.count }
            }
        }
    }
}

/// Plozz's landscape card: the backdrop, rounded, with the title and a line under it.
struct LandscapeCard: View {
    let film: Film
    var playsDirectly = false
    @EnvironmentObject private var app: AppModel
    @EnvironmentObject private var library: Library

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Group {
                if playsDirectly {
                    Button { app.play(film) } label: { picture }
                } else {
                    NavigationLink(value: film) { picture }
                }
            }
            .buttonStyle(.plain)
            .reelContextMenu {
                FilmMenu(film: film, inContinueWatching: playsDirectly)
                Section { NavigationLink(value: film) { Label("Details", systemImage: "info.circle") } }
            } preview: { EmptyView() }
            .accessibilityLabel(film.fullTitle)
            VStack(alignment: .leading, spacing: 2) {
                Text(film.episode?.show ?? film.title).font(.system(size: 14, weight: .semibold)).lineLimit(1)
                Text(subtitle).font(.system(size: 12)).foregroundStyle(.white.opacity(0.55)).lineLimit(1)
            }
            .frame(width: Plozz.cardWidth, alignment: .leading)
            .accessibilityHidden(true)
        }
    }

    private var subtitle: String {
        if let label = film.episodeLabel { return "\(label) · \(film.title)" }
        let at = library.resumeSeconds(film)
        if at > 0, let total = film.seconds { return "\((total - at).runtimeText) left" }
        return film.plozzMeta
    }

    private var picture: some View {
        Artwork(url: film.backdropURL, symbol: film.isEpisode ? "tv" : "film")
            .frame(width: Plozz.cardWidth, height: Plozz.cardWidth * 9 / 16)
            .clipShape(RoundedRectangle(cornerRadius: Plozz.corner, style: .continuous))
            .overlay(alignment: .bottom) {
                if let progress = library.progress(film) { ProgressLine(value: progress).padding(12) }
            }
            .overlay(alignment: .topLeading) {
                if !film.badges.isEmpty, film.isUHD {
                    Text("4K").font(.system(size: 10, weight: .heavy)).padding(.horizontal, 6).padding(.vertical, 3)
                        .background(.black.opacity(0.55), in: RoundedRectangle(cornerRadius: 5)).padding(10)
                }
            }
            .reelHoverLift(cornerRadius: Plozz.corner)
    }
}

struct ShowLandscapeCard: View {
    let show: Show
    var body: some View {
        NavigationLink(value: show) {
            VStack(alignment: .leading, spacing: 8) {
                Artwork(url: show.backdropURL, symbol: "tv")
                    .frame(width: Plozz.cardWidth, height: Plozz.cardWidth * 9 / 16)
                    .clipShape(RoundedRectangle(cornerRadius: Plozz.corner, style: .continuous))
                    .reelHoverLift(cornerRadius: Plozz.corner)
                VStack(alignment: .leading, spacing: 2) {
                    Text(show.title).font(.system(size: 14, weight: .semibold)).lineLimit(1)
                    Text(show.metaLine).font(.system(size: 12)).foregroundStyle(.white.opacity(0.55)).lineLimit(1)
                }
                .frame(width: Plozz.cardWidth, alignment: .leading)
            }
        }
        .buttonStyle(.plain)
        .accessibilityLabel(show.title)
    }
}

/// A channel on the Home screen: what's on now, how far in, and the channel's number. Opens it in Live TV.
struct LiveNowCard: View {
    let channel: GuideChannel
    @EnvironmentObject private var app: AppModel
    @EnvironmentObject private var library: Library

    var body: some View {
        TimelineView(.periodic(from: .now, by: 30)) { context in
            let airing = channel.airing(at: context.date)
            let film = airing.flatMap { library.film($0.program.filmID) }
            Button {
                LiveModel.shared.lastChannelID = channel.id
                app.tab = .live
            } label: {
                VStack(alignment: .leading, spacing: 8) {
                    Group {
                        if let film {
                            Artwork(url: film.backdropURL, symbol: channel.symbol)
                        } else {
                            ZStack { Plozz.tile; Image(systemName: channel.symbol).font(.largeTitle).foregroundStyle(.white.opacity(0.4)) }
                        }
                    }
                    .frame(width: Plozz.cardWidth, height: Plozz.cardWidth * 9 / 16)
                    .clipShape(RoundedRectangle(cornerRadius: Plozz.corner, style: .continuous))
                    .overlay(alignment: .topLeading) {
                        HStack(spacing: 5) {
                            Circle().fill(.red).frame(width: 7, height: 7)
                            Text("LIVE · \(channel.number)").font(.system(size: 11, weight: .heavy))
                        }
                        .padding(.horizontal, 8).padding(.vertical, 4)
                        .background(.black.opacity(0.6), in: Capsule())
                        .padding(10)
                    }
                    .overlay(alignment: .bottom) {
                        if let airing { ProgressLine(value: airing.offset / max(airing.program.seconds, 1)).padding(12) }
                    }
                    .reelHoverLift(cornerRadius: Plozz.corner)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(channel.name).font(.system(size: 14, weight: .semibold)).lineLimit(1)
                        Text(airing.map { $0.program.title } ?? "Off the air")
                            .font(.system(size: 12)).foregroundStyle(.white.opacity(0.55)).lineLimit(1)
                    }
                    .frame(width: Plozz.cardWidth, alignment: .leading)
                }
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Channel \(channel.number), \(channel.name), \(airing?.program.title ?? "off the air")")
        }
    }
}

private struct EmptyHome: View {
    @EnvironmentObject private var library: Library

    var body: some View {
        VStack(spacing: 14) {
            if library.loading {
                ProgressView().controlSize(.large)
                Text("Looking in Google Drive…").foregroundStyle(.secondary)
            } else {
                Image(systemName: "film.stack").font(.system(size: 56, weight: .light)).foregroundStyle(.secondary)
                Text("No Films Yet").font(.title2.weight(.semibold))
                Text("Films appear here once Reel Server has uploaded and checked them.")
                    .foregroundStyle(.secondary).multilineTextAlignment(.center)
            }
        }
        .frame(maxWidth: .infinity)
        .padding(.top, 220)
    }
}
