import SwiftUI

/// Sign-in until there's an account or a saved library, then Plozz's shell: a slim icon rail and the screen beside it.
struct PlozzRoot: View {
    @EnvironmentObject private var app: AppModel
    @EnvironmentObject private var account: GoogleAccount
    @EnvironmentObject private var library: Library
    @ObservedObject private var player = AppModel.shared.player
    @ObservedObject private var compare = CompareModel.shared

    var body: some View {
        ZStack {
            Plozz.background.ignoresSafeArea()
            if account.isSignedIn || !library.films.isEmpty {
                PlozzShell()
                    .task(id: account.isSignedIn) {
                        guard account.isSignedIn else { return }
                        await app.keepChecking()
                    }
                    .task(id: account.isSignedIn) {
                        guard account.isSignedIn else { return }
                        await library.refreshGuide()
                    }
            } else {
                PlozzSignIn()
            }
        }
        .ignoresSafeArea()
        .overlay {
            if player.isPresented {
                PlayerView(model: player)
                    .transition(.opacity)
                    .onDisappear { player.close() }
            }
        }
        .animation(.easeInOut(duration: 0.2), value: player.isPresented)
        .overlay {
            if compare.isPresented {
                CompareView(model: compare)
                    .transition(.opacity)
                    .onDisappear { compare.close() }
            }
        }
        .animation(.easeInOut(duration: 0.2), value: compare.isPresented)
        .alert("Sign In to Google Drive", isPresented: $app.signInPrompt) {
            Button("Sign In with Google") {
                Task {
                    do { try await account.signIn() } catch { app.notice = error.localizedDescription }
                }
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("Reel Plozz streams films straight from your Google Drive, and you’re signed out. Sign in to play them.")
        }
        .alert("Reel Plozz", isPresented: Binding(get: { app.notice != nil }, set: { if !$0 { app.notice = nil } })) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(app.notice ?? "")
        }
    }
}

/// One navigation stack per section, so going back to a section returns where you were.
@MainActor
final class PlozzNavigation: ObservableObject {
    @Published var paths: [AppTab: NavigationPath] = [:]

    func binding(_ tab: AppTab) -> Binding<NavigationPath> {
        Binding(get: { self.paths[tab] ?? NavigationPath() }, set: { self.paths[tab] = $0 })
    }

    func popToRoot(_ tab: AppTab) { paths[tab] = NavigationPath() }
}

struct PlozzShell: View {
    @EnvironmentObject private var app: AppModel
    @StateObject private var nav = PlozzNavigation()

    var body: some View {
        HStack(spacing: 0) {
            IconRail(selection: $app.tab, reselect: { nav.popToRoot($0) })
            ZStack {
                Plozz.background
                screen(app.tab).id(app.tab)
            }
            .clipped()
        }
    }

    @ViewBuilder private func screen(_ tab: AppTab) -> some View {
        switch tab {
        case .live, .guide:
            LiveTVScreen()
        default:
            NavigationStack(path: nav.binding(tab)) {
                Group {
                    switch tab {
                    case .films: FilmsScreen()
                    case .shows: ShowsScreen()
                    case .downloads: DownloadsScreen()
                    case .search: SearchScreen()
                    case .settings: SettingsScreen()
                    default: HomeScreen()
                    }
                }
                .navigationDestination(for: Film.self) { film in DetailFrame { FilmDetailView(film: film) } }
                .navigationDestination(for: Show.self) { show in DetailFrame { ShowDetailView(show: show) } }
                .toolbar(.hidden, for: .windowToolbar)
            }
            .environmentObject(nav)
        }
    }
}

/// Detail pages from Reel, on Plozz's background with a floating back button (there's no window toolbar).
struct DetailFrame<Content: View>: View {
    @ViewBuilder let content: Content
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        content
            .scrollContentBackground(.hidden)
            .background(Plozz.background)
            .overlay(alignment: .topLeading) {
                PlozzRoundButton(symbol: "chevron.left", label: "Back") { dismiss() }
                    .keyboardShortcut("[", modifiers: .command)
                    .padding(.leading, 28).padding(.top, 34)
            }
            .navigationBarBackButtonHidden(true)
    }
}

/// Plozz's slim column of icons; the selected one sits in a soft circle.
struct IconRail: View {
    @Binding var selection: AppTab
    let reselect: (AppTab) -> Void
    @EnvironmentObject private var account: GoogleAccount
    @EnvironmentObject private var downloads: DownloadCenter

    private let items: [(AppTab, String, String)] = [
        (.search, "magnifyingglass", "Search"),
        (.home, "house.fill", "Home"),
        (.live, "dot.radiowaves.left.and.right", "Live TV"),
        (.films, "film.stack", "Films"),
        (.shows, "tv", "TV Shows"),
        (.downloads, "arrow.down.circle", "Downloads"),
    ]

    var body: some View {
        VStack(spacing: 10) {
            Spacer().frame(height: 52) // clear of the window's traffic lights
            avatar.padding(.bottom, 14)
            ForEach(items, id: \.0) { tab, symbol, label in item(tab, symbol, label) }
            Spacer()
            item(.settings, "gearshape.fill", "Settings")
                .padding(.bottom, 22)
        }
        .frame(width: 76)
        .background(Plozz.rail.opacity(0.92))
        .overlay(alignment: .trailing) { Rectangle().fill(.white.opacity(0.05)).frame(width: 1) }
    }

    private var avatar: some View {
        let initial = (account.email?.first).map { String($0).uppercased() } ?? "R"
        return Text(initial)
            .font(.system(size: 14, weight: .bold))
            .foregroundStyle(.white)
            .frame(width: 30, height: 30)
            .background(LinearGradient(colors: [Plozz.accent, .purple], startPoint: .topLeading, endPoint: .bottomTrailing),
                        in: Circle())
            .help(account.email ?? "Reel Plozz")
            .accessibilityHidden(true)
    }

    private func item(_ tab: AppTab, _ symbol: String, _ label: String) -> some View {
        let selected = selection == tab || (tab == .live && selection == .guide)
        return RailButton(symbol: symbol, label: label, selected: selected,
                          badge: tab == .downloads ? downloads.downloads.values.filter { $0.state != .ready }.count : 0) {
            if selection == tab { reselect(tab) } else { selection = tab }
        }
    }
}

private struct RailButton: View {
    let symbol: String
    let label: String
    let selected: Bool
    var badge = 0
    let action: () -> Void
    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 17, weight: .semibold))
                .foregroundStyle(selected ? .white : .white.opacity(hovering ? 0.9 : 0.55))
                .frame(width: 44, height: 44)
                .background(Circle().fill(.white.opacity(selected ? 0.16 : hovering ? 0.07 : 0)))
                .overlay(alignment: .topTrailing) {
                    if badge > 0 {
                        Text("\(badge)").font(.system(size: 10, weight: .bold)).foregroundStyle(.white)
                            .padding(.horizontal, 5).padding(.vertical, 1)
                            .background(Plozz.accent, in: Capsule())
                    }
                }
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
        .help(label)
        .accessibilityLabel(label)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}
