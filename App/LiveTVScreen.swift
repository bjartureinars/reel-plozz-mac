import SwiftUI

/// Plozz's Live TV, playing Reel Server's channels from Google Drive: the live picture with what's on beside it,
/// and under it a guide of rounded tiles on a timeline. Click a tile to tune; double-click the picture (or F)
/// to fill the window. ↑/↓ change channel, digits jump to one.
struct LiveTVScreen: View {
    @EnvironmentObject private var app: AppModel
    @EnvironmentObject private var library: Library
    @ObservedObject private var live = LiveModel.shared
    @ObservedObject private var tuner = LiveModel.shared.tuner
    @State private var expanded = false
    @State private var digits = ""
    @State private var digitTask: Task<Void, Never>?
    @FocusState private var focused: Bool

    private var channels: [GuideChannel] { library.guide?.channels ?? [] }
    private var current: GuideChannel? {
        tuner.current.flatMap { tuner.channels.indices.contains($0) ? tuner.channels[$0] : nil }
    }

    var body: some View {
        Group {
            if channels.isEmpty {
                empty
            } else if expanded {
                picture(cornerRadius: 0)
                    .ignoresSafeArea()
                    .background(Color.black)
                    .onTapGesture(count: 2) { expanded = false }
            } else {
                VStack(alignment: .leading, spacing: 0) {
                    header
                    HStack(alignment: .top, spacing: 28) {
                        picture(cornerRadius: 18)
                            .aspectRatio(16 / 9, contentMode: .fit)
                            .frame(maxHeight: 380)
                            .onTapGesture(count: 2) { expanded = true }
                        nowPlaying.frame(maxWidth: .infinity, alignment: .leading)
                    }
                    .padding(.horizontal, Plozz.margin)
                    .padding(.bottom, 24)
                    GuideGrid(channels: channels, current: current?.id) { channel in
                        if let index = tuner.channels.firstIndex(where: { $0.id == channel.id }) { live.tune(to: index) }
                    }
                }
            }
        }
        .animation(.easeInOut(duration: 0.25), value: expanded)
        .focusable()
        .focused($focused)
        .focusEffectDisabled()
        .onKeyPress(.upArrow) { live.flip(by: 1); return .handled }
        .onKeyPress(.downArrow) { live.flip(by: -1); return .handled }
        .onKeyPress(.escape) {
            if let window = PlayerWindow.current, window.styleMask.contains(.fullScreen) { window.toggleFullScreen(nil) }
            else if expanded { expanded = false }
            else { app.tab = .home }
            return .handled
        }
        .onKeyPress("f") { expanded.toggle(); return .handled }
        .onKeyPress("m") { tuner.muted.toggle(); return .handled }
        .onKeyPress(characters: .decimalDigits, phases: .down) { press in enter(press.characters); return .handled }
        .onAppear(perform: start)
        .onDisappear { live.close() }
        .onChange(of: library.guide) { _, new in
            tuner.setChannels(new?.channels ?? [])
            if !live.isOpen { start() }
        }
    }

    private func start() {
        focused = true
        guard !channels.isEmpty else { Task { await library.refreshGuide() }; return }
        guard app.account.isSignedIn else { app.signInPrompt = true; return }
        live.open()
        Task { await library.refreshGuide() }
    }

    private func enter(_ characters: String) {
        digits = String((digits + characters).suffix(3))
        digitTask?.cancel()
        digitTask = Task {
            try? await Task.sleep(nanoseconds: 1_200_000_000)
            guard !Task.isCancelled else { return }
            if let number = Int(digits) { live.jump(toNumber: number) }
            digits = ""
        }
    }

    // MARK: Pieces

    private var header: some View {
        HStack(alignment: .firstTextBaseline) {
            Text("Live TV").font(.system(size: 34, weight: .heavy))
            Text("\(channels.count) channels from Reel").font(.system(size: 14)).foregroundStyle(.white.opacity(0.5))
            Spacer()
        }
        .padding(.horizontal, Plozz.margin)
        .padding(.top, 44)
        .padding(.bottom, 18)
    }

    private func picture(cornerRadius: CGFloat) -> some View {
        ZStack {
            Color.black
            TunerSurface(layer: tuner.layer)
            if tuner.phase == .tuning, let current {
                VStack(spacing: 6) {
                    Text("\(current.number)").font(.system(size: 64, weight: .heavy, design: .rounded)).monospacedDigit()
                    Label(current.name, systemImage: current.symbol).font(.title3)
                }
                .foregroundStyle(.white)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(.black.opacity(0.55))
            }
            if case .problem(let message) = tuner.phase {
                Text(message).font(.headline).multilineTextAlignment(.center).padding(24)
                    .frame(maxWidth: .infinity, maxHeight: .infinity).background(.black.opacity(0.6))
            } else if tuner.phase == .offAir {
                Text("Off the air").font(.title2.weight(.semibold))
            }
            if !digits.isEmpty {
                Text(digits).font(.system(size: 54, weight: .bold, design: .rounded)).monospacedDigit()
                    .padding(16).background(.black.opacity(0.6), in: RoundedRectangle(cornerRadius: 12))
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topTrailing).padding(20)
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
        .overlay(alignment: .bottomTrailing) { pictureControls.padding(14) }
        .contentShape(Rectangle())
    }

    private var pictureControls: some View {
        HStack(spacing: 10) {
            Button { live.flip(by: -1) } label: { Image(systemName: "chevron.down") }.help("Previous Channel (↓)")
            Button { live.flip(by: 1) } label: { Image(systemName: "chevron.up") }.help("Next Channel (↑)")
            Button { tuner.muted.toggle() } label: { Image(systemName: tuner.muted ? "speaker.slash.fill" : "speaker.wave.2.fill") }
                .help(tuner.muted ? "Unmute (M)" : "Mute (M)")
            Button { expanded.toggle() } label: {
                Image(systemName: expanded ? "arrow.down.right.and.arrow.up.left" : "arrow.up.left.and.arrow.down.right")
            }
            .help(expanded ? "Show Guide (F)" : "Fill Window (F)")
        }
        .font(.system(size: 14, weight: .semibold))
        .buttonStyle(LiveButtonStyle())
    }

    private var nowPlaying: some View {
        VStack(alignment: .leading, spacing: 10) {
            if let current {
                HStack(spacing: 8) {
                    Circle().fill(.red).frame(width: 8, height: 8)
                    Text("LIVE · CHANNEL \(current.number)").font(.system(size: 12, weight: .heavy)).foregroundStyle(.white.opacity(0.7))
                }
                Label(current.name, systemImage: current.symbol).font(.system(size: 15, weight: .semibold)).foregroundStyle(Plozz.accent)
                if let program = tuner.airing {
                    Text(program.title).font(.system(size: 30, weight: .heavy)).lineLimit(2)
                    if let subtitle = program.subtitle { Text(subtitle).font(.system(size: 15)).foregroundStyle(.white.opacity(0.75)) }
                    TimelineView(.periodic(from: .now, by: 15)) { context in
                        let done = min(max(context.date.timeIntervalSince(program.start), 0), program.seconds)
                        VStack(alignment: .leading, spacing: 5) {
                            ProgressLine(value: done / max(program.seconds, 1)).frame(maxWidth: 360)
                            Text("\(program.start.formatted(date: .omitted, time: .shortened)) – \(program.end.formatted(date: .omitted, time: .shortened)) · \((program.seconds - done).runtimeText) left")
                                .font(.system(size: 12)).foregroundStyle(.white.opacity(0.55))
                        }
                    }
                    if let film = library.film(program.filmID), let overview = film.info?.overview {
                        Text(overview).font(.system(size: 14)).foregroundStyle(.white.opacity(0.65)).lineLimit(5)
                            .frame(maxWidth: 520, alignment: .leading)
                    }
                    if let next = current.next(after: program.end.addingTimeInterval(-1)) {
                        Text("Up next at \(next.start.formatted(date: .omitted, time: .shortened)): \(next.title)")
                            .font(.system(size: 13, weight: .medium)).foregroundStyle(.white.opacity(0.5))
                    }
                }
            } else {
                Text("Tuning…").font(.title2.weight(.semibold)).foregroundStyle(.secondary)
            }
        }
        .padding(.top, 6)
    }

    private var empty: some View {
        ContentUnavailableView {
            Label("No Channels Yet", systemImage: "dot.radiowaves.left.and.right")
        } description: {
            Text("Make channels in Reel Server on your Mac, under Channels. Reel Server puts the schedule in your Google Drive, and they show up here by themselves.")
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

/// The programme grid: channels down the side, half-hour marks along the top, one rounded tile per programme,
/// sized by its length. The tile on air now is lighter, with how far in it is.
struct GuideGrid: View {
    let channels: [GuideChannel]
    let current: String?
    let tune: (GuideChannel) -> Void

    private let perMinute: CGFloat = 7
    private let rowHeight: CGFloat = 74
    private let channelWidth: CGFloat = 190
    private let hours: Double = 4

    var body: some View {
        TimelineView(.periodic(from: .now, by: 60)) { context in
            let now = context.date
            let start = Self.floorHalfHour(now)
            let end = start.addingTimeInterval(hours * 3600)
            ScrollView(.vertical) {
                HStack(alignment: .top, spacing: 10) {
                    VStack(spacing: 8) {
                        Text("Channels").font(.system(size: 12, weight: .semibold)).foregroundStyle(.white.opacity(0.5))
                            .frame(maxWidth: .infinity, minHeight: 24, alignment: .leading)
                        ForEach(channels) { channel in channelTile(channel) }
                    }
                    .frame(width: channelWidth)
                    ScrollView(.horizontal) {
                        VStack(alignment: .leading, spacing: 8) {
                            timeHeader(start: start, now: now)
                            ForEach(channels) { channel in lane(channel, start: start, end: end, now: now) }
                        }
                        .overlay(alignment: .topLeading) {
                            Rectangle().fill(Plozz.accent).frame(width: 2)
                                .offset(x: x(now, from: start))
                                .padding(.top, 24)
                                .allowsHitTesting(false)
                        }
                        .padding(.trailing, Plozz.margin)
                    }
                    .scrollIndicators(.hidden)
                }
                .padding(.leading, Plozz.margin)
                .padding(.bottom, 32)
            }
            .scrollIndicators(.hidden)
        }
    }

    private static func floorHalfHour(_ date: Date) -> Date {
        let t = date.timeIntervalSinceReferenceDate
        return Date(timeIntervalSinceReferenceDate: (t / 1800).rounded(.down) * 1800)
    }

    private func x(_ date: Date, from start: Date) -> CGFloat {
        CGFloat(date.timeIntervalSince(start) / 60) * perMinute
    }

    private func timeHeader(start: Date, now: Date) -> some View {
        ZStack(alignment: .topLeading) {
            ForEach(0..<Int(hours * 2), id: \.self) { i in
                let mark = start.addingTimeInterval(Double(i) * 1800)
                Text(mark.formatted(date: .omitted, time: .shortened))
                    .font(.system(size: 12, weight: .semibold)).foregroundStyle(.white.opacity(0.5))
                    .offset(x: x(mark, from: start) + 6)
            }
            Image(systemName: "arrowtriangle.down.fill").font(.system(size: 9)).foregroundStyle(Plozz.accent)
                .offset(x: x(now, from: start) - 4, y: 12)
        }
        .frame(width: CGFloat(hours * 60) * perMinute, height: 24, alignment: .topLeading)
    }

    private func channelTile(_ channel: GuideChannel) -> some View {
        let selected = channel.id == current
        return Button { tune(channel) } label: {
            HStack(spacing: 10) {
                Text("\(channel.number)").font(.system(size: 20, weight: .heavy, design: .rounded)).monospacedDigit()
                    .frame(width: 34)
                VStack(alignment: .leading, spacing: 2) {
                    Image(systemName: channel.symbol).font(.system(size: 13)).foregroundStyle(.white.opacity(0.6))
                    Text(channel.name).font(.system(size: 13, weight: .semibold)).lineLimit(2)
                }
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 12)
            .frame(height: rowHeight)
            .background(selected ? Plozz.accent.opacity(0.35) : Plozz.tile,
                        in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous)
                .strokeBorder(selected ? Plozz.accent : .clear, lineWidth: 2))
            .contentShape(RoundedRectangle(cornerRadius: 14))
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Channel \(channel.number), \(channel.name)")
    }

    private func lane(_ channel: GuideChannel, start: Date, end: Date, now: Date) -> some View {
        let shown = channel.programs.filter { $0.end > start && $0.start < end }
        return ZStack(alignment: .topLeading) {
            ForEach(shown) { program in
                let from = max(program.start, start)
                let to = min(program.end, end)
                let width = max(x(to, from: from) - 4, 6)
                ProgramTile(program: program, width: width, height: rowHeight, now: now, clippedStart: program.start < start) {
                    tune(channel)
                }
                .offset(x: x(from, from: start))
            }
        }
        .frame(width: CGFloat(hours * 60) * perMinute, height: rowHeight, alignment: .topLeading)
    }
}

private struct ProgramTile: View {
    let program: GuideProgram
    let width: CGFloat
    let height: CGFloat
    let now: Date
    let clippedStart: Bool
    let action: () -> Void
    @State private var hovering = false

    var body: some View {
        let onNow = program.start <= now && now < program.end
        Button(action: action) {
            ZStack(alignment: .leading) {
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .fill(onNow ? Plozz.tileHover : (hovering ? Plozz.tileHover : Plozz.tile))
                if onNow {
                    GeometryReader { g in
                        RoundedRectangle(cornerRadius: 14, style: .continuous)
                            .fill(.white.opacity(0.07))
                            .frame(width: g.size.width * min(1, max(0, now.timeIntervalSince(program.start) / max(program.seconds, 1))))
                    }
                }
                if width > 40 {
                    VStack(alignment: .leading, spacing: 3) {
                        Text(program.kind == .trailer ? "Trailers" : program.title)
                            .font(.system(size: 13, weight: .semibold)).lineLimit(1)
                        Text(program.subtitle ?? program.start.formatted(date: .omitted, time: .shortened))
                            .font(.system(size: 11)).foregroundStyle(.white.opacity(0.5)).lineLimit(1)
                    }
                    .padding(.horizontal, 12)
                } else {
                    Text("…").foregroundStyle(.white.opacity(0.5)).frame(maxWidth: .infinity)
                }
            }
            .frame(width: width, height: height)
            .contentShape(RoundedRectangle(cornerRadius: 14))
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
        .help("\(program.title) · \(program.start.formatted(date: .omitted, time: .shortened))–\(program.end.formatted(date: .omitted, time: .shortened))")
        .accessibilityLabel("\(program.title), \(program.start.formatted(date: .omitted, time: .shortened))")
    }
}
