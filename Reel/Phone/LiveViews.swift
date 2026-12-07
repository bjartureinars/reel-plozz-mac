import AVFoundation
import SwiftUI

/// Live channels on iPhone, iPad and Mac: Reel Server's schedule, a tuner that keeps neighbouring channels ready,
/// and a screen to flip through them.
@MainActor
final class LiveModel: ObservableObject {
    static let shared = LiveModel()

    let tuner: ChannelTuner
    @Published private(set) var isOpen = false
    private var refresher: Task<Void, Never>?
    private var observation: Any?

    private init() {
        tuner = ChannelTuner { program in
            try await MainActor.run {
                let app = AppModel.shared
                guard let film = app.library.film(program.filmID) else { throw LiveError.missing(program.title) }
                if let download = app.downloads.download(for: film), download.state == .ready { return download.reader }
                return DriveReader(remote: film.remote, size: film.size, drive: app.library.drive)
            }
        }
    }

    var lastChannelID: String? {
        get { UserDefaults.standard.string(forKey: "live.channel") }
        set { UserDefaults.standard.set(newValue, forKey: "live.channel") }
    }

    func open() {
        let app = AppModel.shared
        guard !isOpen else { return }
        isOpen = true
        tuner.hotRadius = app.onCellular ? 0 : 1
        tuner.openCount = app.onCellular ? 2 : 12
        tuner.setChannels(app.library.guide?.channels ?? [])
        tuner.start(at: lastChannelID)
        refresher = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(nanoseconds: 180_000_000_000)
                await AppModel.shared.library.refreshGuide()
                self?.tuner.setChannels(AppModel.shared.library.guide?.channels ?? [])
            }
        }
    }

    func close() {
        guard isOpen else { return }
        isOpen = false
        refresher?.cancel()
        refresher = nil
        tuner.stop()
    }

    func tune(to index: Int) {
        tuner.tune(to: index)
        remember()
    }

    func flip(by step: Int) {
        tuner.flip(by: step)
        remember()
    }

    func jump(toNumber number: Int) {
        guard let index = tuner.channels.firstIndex(where: { $0.number == number }) else { return }
        tune(to: index)
    }

    private func remember() {
        if let current = tuner.current, tuner.channels.indices.contains(current) { lastChannelID = tuner.channels[current].id }
    }
}

enum LiveError: LocalizedError {
    case missing(String)
    var errorDescription: String? {
        switch self {
        case .missing(let title): return "“\(title)” isn’t in your library on this device yet."
        }
    }
}

struct LiveView: View {
    @EnvironmentObject private var app: AppModel
    @EnvironmentObject private var library: Library
    @ObservedObject private var live = LiveModel.shared
    @ObservedObject private var tuner = LiveModel.shared.tuner
    @State private var showGuide = false
    @State private var overlay = true
    @State private var hideTask: Task<Void, Never>?
    @State private var digits = ""
    @State private var digitTask: Task<Void, Never>?
    @FocusState private var focused: Bool

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()
            if (library.guide?.channels.isEmpty ?? true) {
                empty
            } else {
                TunerSurface(layer: tuner.layer).ignoresSafeArea()
                if tuner.phase == .tuning { slate }
                if overlay || tuner.phase != .playing { banner }
                if !digits.isEmpty { digitEntry }
                controls
            }
        }
        .contentShape(Rectangle())
        .onTapGesture { showOverlay() }
        #if os(iOS)
        .gesture(DragGesture(minimumDistance: 36).onEnded { value in
            guard abs(value.translation.height) > abs(value.translation.width) else { return }
            live.flip(by: value.translation.height < 0 ? 1 : -1)
            showOverlay()
        })
        #endif
        .focusable()
        .focused($focused)
        .focusEffectDisabled()
        .onKeyPress(.upArrow) { live.flip(by: 1); showOverlay(); return .handled }
        .onKeyPress(.downArrow) { live.flip(by: -1); showOverlay(); return .handled }
        #if os(macOS)
        .onKeyPress(.escape) {
            if let window = PlayerWindow.current, window.styleMask.contains(.fullScreen) { window.toggleFullScreen(nil) }
            else { app.tab = .home }
            return .handled
        }
        .onKeyPress("f") { PlayerWindow.current?.toggleFullScreen(nil); return .handled }
        #endif
        .onKeyPress(characters: .decimalDigits, phases: .down) { press in
            enter(press.characters)
            return .handled
        }
        .sheet(isPresented: $showGuide) { GuideSheet(live: live, close: { showGuide = false }) }
        .onAppear { start() }
        .onDisappear { live.close() }
        .onChange(of: library.guide) { _, new in tuner.setChannels(new?.channels ?? []); if !live.isOpen { start() } }
        .navigationTitle("Live")
        #if os(iOS)
        .toolbar(.hidden, for: .navigationBar)
        .statusBarHidden(overlay ? false : true)
        #endif
    }

    private func start() {
        focused = true
        guard !(app.onCellular && !app.streamOverCellular) else { return }
        guard app.account.isSignedIn else { app.signInPrompt = true; return }
        live.open()
        Task { await library.refreshGuide() }
        showOverlay()
    }

    private func showOverlay() {
        overlay = true
        hideTask?.cancel()
        hideTask = Task {
            try? await Task.sleep(nanoseconds: 4_500_000_000)
            if !Task.isCancelled { withAnimation(.easeOut(duration: 0.3)) { overlay = false } }
        }
    }

    private func enter(_ characters: String) {
        digits = String((digits + characters).suffix(3))
        digitTask?.cancel()
        // With no longer number that starts the same way, there's nothing to wait for.
        let numbers = live.tuner.channels.map(\.number)
        if let number = Int(digits), numbers.contains(number),
           !numbers.contains(where: { $0 != number && String($0).hasPrefix(digits) }) {
            live.jump(toNumber: number)
            digits = ""
            showOverlay()
            return
        }
        if let first = numbers.first(where: { String($0).hasPrefix(digits) }),
           let index = live.tuner.channels.firstIndex(where: { $0.number == first }) {
            live.tuner.hint(index)
        }
        digitTask = Task {
            try? await Task.sleep(nanoseconds: 1_400_000_000)
            guard !Task.isCancelled else { return }
            if let number = Int(digits) { live.jump(toNumber: number) }
            digits = ""
            showOverlay()
        }
    }

    // MARK: Pieces

    private var empty: some View {
        ContentUnavailableView {
            Label("No Channels Yet", systemImage: "tv.and.mediabox")
        } description: {
            Text(app.onCellular && !app.streamOverCellular
                 ? "Live TV streams the original films. Allow streaming over mobile data in Settings, or connect to Wi-Fi."
                 : "Make channels in Reel Server on your Mac, under Channels. They show up here by themselves.")
        }
        .foregroundStyle(.white)
    }

    private var current: GuideChannel? {
        tuner.current.flatMap { tuner.channels.indices.contains($0) ? tuner.channels[$0] : nil }
    }

    /// What shows between channels, like the static of an old TV.
    private var slate: some View {
        ZStack {
            Color.black.opacity(0.55)
            if let current {
                VStack(spacing: 6) {
                    Text("\(current.number)").font(.system(size: 72, weight: .bold, design: .rounded)).monospacedDigit()
                    Label(current.name, systemImage: current.symbol).font(.title3)
                }
                .foregroundStyle(.white)
            }
        }
        .ignoresSafeArea()
        .allowsHitTesting(false)
    }

    private var banner: some View {
        VStack {
            Spacer()
            HStack(alignment: .bottom, spacing: 14) {
                if let current {
                    Text("\(current.number)")
                        .font(.system(size: 44, weight: .bold, design: .rounded)).monospacedDigit()
                        .foregroundStyle(Theme.gold)
                    VStack(alignment: .leading, spacing: 3) {
                        Label(current.name, systemImage: current.symbol).font(.caption.weight(.semibold)).foregroundStyle(.white.opacity(0.7))
                        if case .problem(let message) = tuner.phase {
                            Text(message).font(.headline)
                        } else if tuner.phase == .offAir {
                            Text("Off the air").font(.headline)
                        } else if let program = tuner.airing {
                            Text(program.title).font(.headline).lineLimit(1)
                            if let subtitle = program.subtitle { Text(subtitle).font(.subheadline).foregroundStyle(.white.opacity(0.75)).lineLimit(1) }
                            ProgramProgress(program: program)
                        }
                    }
                    Spacer(minLength: 0)
                }
            }
            .foregroundStyle(.white)
            .padding(18)
            .background(.black.opacity(0.62), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
            .padding(.horizontal, 16).padding(.bottom, 26)
        }
        .transition(.opacity)
        .allowsHitTesting(false)
    }

    private var digitEntry: some View {
        VStack {
            HStack {
                Spacer()
                Text(digits).font(.system(size: 54, weight: .bold, design: .rounded)).monospacedDigit()
                    .foregroundStyle(.white).padding(16).background(.black.opacity(0.6), in: RoundedRectangle(cornerRadius: 12))
            }
            Spacer()
        }
        .padding(24)
        .allowsHitTesting(false)
    }

    @ViewBuilder private var controls: some View {
        if overlay {
            VStack {
                HStack(spacing: 14) {
                    Spacer()
                    Button { tuner.muted.toggle() } label: {
                        Image(systemName: tuner.muted ? "speaker.slash.fill" : "speaker.wave.2.fill")
                    }
                    Button { showGuide = true } label: { Image(systemName: "list.bullet.rectangle.fill") }
                    #if os(macOS)
                    FullScreenButton()
                    Button { app.tab = .home } label: { Image(systemName: "xmark") }
                    #endif
                    VStack(spacing: 2) {
                        Button { live.flip(by: 1); showOverlay() } label: { Image(systemName: "chevron.up") }
                        Button { live.flip(by: -1); showOverlay() } label: { Image(systemName: "chevron.down") }
                    }
                }
                .font(.title3)
                .buttonStyle(LiveButtonStyle())
                .padding(18)
                Spacer()
            }
            .transition(.opacity)
        }
    }
}

private struct ProgramProgress: View {
    let program: GuideProgram

    var body: some View {
        TimelineView(.periodic(from: .now, by: 15)) { context in
            let done = min(max(context.date.timeIntervalSince(program.start), 0), program.seconds)
            VStack(alignment: .leading, spacing: 3) {
                ProgressView(value: done, total: max(program.seconds, 1)).tint(Theme.gold)
                Text("\(program.start.formatted(date: .omitted, time: .shortened)) – \(program.end.formatted(date: .omitted, time: .shortened))")
                    .font(.caption).foregroundStyle(.white.opacity(0.65))
            }
            .frame(maxWidth: 320)
        }
    }
}

// MARK: - Guide

private struct GuideSheet: View {
    @ObservedObject var live: LiveModel
    let close: () -> Void

    var body: some View {
        NavigationStack {
            GuideView { channel in
                if let index = live.tuner.channels.firstIndex(where: { $0.id == channel.id }) { live.tune(to: index) }
                close()
            }
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done", action: close) } }
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
        }
        #if os(macOS)
        .frame(width: 560, height: 620)
        #endif
    }
}

/// Round, dark controls over the picture.
struct LiveButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .foregroundStyle(.white)
            .frame(width: 38, height: 38)
            .background(.black.opacity(0.55), in: Circle())
            .contentShape(Circle())
            .opacity(configuration.isPressed ? 0.6 : 1)
    }
}
