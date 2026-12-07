import AppKit
import SwiftUI

/// Reel Plozz for Mac: Plozz's look, Reel's engine. Signs in with Google and streams the original films straight
/// from Google Drive (no home network or Reel Server needed while watching), with Reel Server's live channels.
@main
struct ReelPlozzApp: App {
    @StateObject private var app = AppModel.shared
    @Environment(\.scenePhase) private var phase

    var body: some Scene {
        Window("Reel Plozz", id: "main") {
            PlozzRoot()
                .environmentObject(app)
                .environmentObject(app.account)
                .environmentObject(app.library)
                .environmentObject(app.downloads)
                .preferredColorScheme(.dark)
                .tint(Theme.gold)
                .frame(minWidth: 960, minHeight: 620)
        }
        .windowStyle(.hiddenTitleBar)
        .defaultSize(width: 1360, height: 860)
        .commands { PlozzCommands(app: app, player: app.player) }
        .onChange(of: phase) { _, phase in
            switch phase {
            case .background, .inactive:
                app.player.save(push: true)
                Task { await app.downloads.topUp() }
            case .active:
                Task { await app.downloads.topUp() }
            @unknown default:
                break
            }
        }

        Settings {
            NavigationStack { SettingsView() }
                .environmentObject(app)
                .environmentObject(app.account)
                .environmentObject(app.library)
                .environmentObject(app.downloads)
                .preferredColorScheme(.dark)
                .tint(Theme.gold)
                .frame(width: 560, height: 640)
        }
    }
}

struct PlozzCommands: Commands {
    @ObservedObject var app: AppModel
    @ObservedObject var player: PlayerModel

    var body: some Commands {
        CommandGroup(replacing: .newItem) {}
        CommandMenu("Go") {
            Button("Home") { app.tab = .home }.keyboardShortcut("1")
            Button("Live TV") { app.tab = .live }.keyboardShortcut("2")
            Button("Films") { app.tab = .films }.keyboardShortcut("3")
            Button("TV Shows") { app.tab = .shows }.keyboardShortcut("4")
            Button("Downloads") { app.tab = .downloads }.keyboardShortcut("5")
            Button("Search") { app.tab = .search }.keyboardShortcut("f")
            Divider()
            Button("Refresh Library") { Task { await app.library.refresh(); await app.library.refreshGuide() } }
                .keyboardShortcut("r")
        }
        CommandMenu("Playback") {
            Button(player.playing ? "Pause" : "Play") { player.togglePlay() }
                .keyboardShortcut(.space, modifiers: [])
                .disabled(!player.isPresented)
            Button("Back 10 Seconds") { player.skip(-10) }
                .keyboardShortcut(.leftArrow, modifiers: [])
                .disabled(!player.isPresented)
            Button("Forward 10 Seconds") { player.skip(10) }
                .keyboardShortcut(.rightArrow, modifiers: [])
                .disabled(!player.isPresented)
            Button("Enter Full Screen") { PlayerWindow.current?.toggleFullScreen(nil) }
                .keyboardShortcut("f", modifiers: [])
                .disabled(!player.isPresented)
            Divider()
            if let next = player.nextEpisode {
                Button("Next Episode") { player.playNext() }
                    .keyboardShortcut(.rightArrow, modifiers: [.command])
                    .help("Plays \(next.episodeLabel ?? next.title)")
            }
            Button("Stop Playing") {
                if let window = PlayerWindow.current, window.styleMask.contains(.fullScreen) { window.toggleFullScreen(nil) }
                else { player.isPresented = false }
            }
                .keyboardShortcut(.escape, modifiers: [])
                .disabled(!player.isPresented)
        }
    }
}
