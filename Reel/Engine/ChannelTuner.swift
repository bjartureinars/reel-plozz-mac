import AVFoundation
import Foundation
import os

private let tunerLog = Logger(subsystem: "com.bjartur.reel", category: "tuner")

/// Plays live channels, and keeps flipping between them fast.
///
/// A channel is a clock: what is on, and how far in, comes from the schedule Reel Server made. The tuner keeps the
/// channels around the current one ready at different depths, so flipping is a swap and not a load:
///  - "hot" (the channel on either side): the film is open and AVPlayer has the picture at the live position buffered.
///  - "open" (the next few in the direction you're flipping): the film's index is read, so tuning only fetches
///    the first seconds.
///  - everything else is closed, using nothing.
/// Keeping hot channels light (small buffer, little read-ahead, refreshed only when the live position runs
/// away) is what lets a phone or Mac do this over a Google Drive link without drowning it.
@MainActor
final class ChannelTuner: ObservableObject {
    typealias OpenReader = @Sendable (GuideProgram) async throws -> FilmReader

    enum Phase: Equatable {
        case idle
        case tuning
        case playing
        case offAir
        case problem(String)
    }

    @Published private(set) var channels: [GuideChannel] = []
    @Published private(set) var current: Int?
    @Published private(set) var phase: Phase = .idle
    /// The picture of the channel being watched.
    @Published private(set) var layer: AVPlayerLayer?
    @Published private(set) var airing: GuideProgram?
    /// How long the last flip took, and whether the channel was already ready.
    @Published private(set) var lastTune: (seconds: Double, ready: Bool)?
    @Published var muted = false { didSet { slots[currentSlotID]?.player?.isMuted = muted } }

    /// Channels kept hot on each side of the current one (0 saves data, e.g. on a cellular connection).
    var hotRadius = 1
    /// How many channels are kept open, nearest first.
    var openCount = 12

    private let openReader: OpenReader
    private var slots: [String: Slot] = [:]
    private var currentSlotID = ""
    private var generation = 0
    private var direction = 1
    private var upcoming: String?
    private var maintainer: Task<Void, Never>?
    private var work: Task<Void, Never>?
    private var workSlot = ""
    /// Films being opened in the background, a few at a time (opening is waiting on the network, not heavy).
    private var openTasks: [String: Task<Void, Never>] = [:]
    private static let openAtOnce = 3
    /// A channel the user is probably about to pick (the guide rests on it, digits are being typed).
    private var hinted: String?
    private var failed: Set<String> = []
    private var endObserver: NSObjectProtocol?
    private var lastFlip = Date.distantPast

    init(openReader: @escaping OpenReader) {
        self.openReader = openReader
    }

    // MARK: Control

    /// Sets the schedule. The channel being watched stays tuned, even if numbers move.
    func setChannels(_ new: [GuideChannel]) {
        let watching = current.flatMap { channels.indices.contains($0) ? channels[$0].id : nil }
        channels = new.sorted { $0.number < $1.number }
        if let watching { current = channels.firstIndex { $0.id == watching } }
    }

    func start(at channelID: String? = nil) {
        guard !channels.isEmpty else { return }
        #if !os(macOS)
        try? AVAudioSession.sharedInstance().setCategory(.playback, mode: .moviePlayback)
        try? AVAudioSession.sharedInstance().setActive(true)
        #endif
        if maintainer == nil {
            maintainer = Task { [weak self] in
                while !Task.isCancelled {
                    try? await Task.sleep(nanoseconds: 400_000_000)
                    self?.maintain()
                }
            }
        }
        let index = channelID.flatMap { id in channels.firstIndex { $0.id == id } } ?? current ?? 0
        tune(to: index)
    }

    func stop() {
        generation += 1
        maintainer?.cancel()
        maintainer = nil
        work?.cancel()
        work = nil
        openTasks.values.forEach { $0.cancel() }
        openTasks = [:]
        hinted = nil
        slots.values.forEach { $0.close() }
        slots = [:]
        upcoming = nil
        currentSlotID = ""
        layer = nil
        airing = nil
        phase = .idle
        removeEndObserver()
    }

    func flip(by step: Int) {
        guard !channels.isEmpty else { return }
        direction = step >= 0 ? 1 : -1
        let from = current ?? 0
        tune(to: ((from + step) % channels.count + channels.count) % channels.count, keepDirection: true)
    }

    /// Call when a channel is likely to be picked next (the guide rests on it, digits that match it are typed):
    /// it is opened and its picture buffered now, so choosing it is a swap.
    func hint(_ index: Int) {
        guard channels.indices.contains(index), index != current, hotRadius > 0,
              let program = channels[index].airing(at: Date())?.program, !failed.contains(program.id) else { return }
        hinted = program.id
        let slot = slot(for: program)
        guard !slot.isBusy, work == nil, !slot.isHot, openTasks[program.id] == nil else { return }
        let factory = openReader
        let live = max(0, Date().timeIntervalSince(program.start))
        workSlot = program.id
        work = Task { [weak self] in
            await self?.run {
                if !slot.isOpen { try await slot.open(factory, light: true) }
                try await slot.prepare(at: min(live, max(slot.duration - 4, 0)), forward: 4)
            }
            self?.work = nil
        }
    }

    func tune(to index: Int, keepDirection: Bool = false) {
        guard channels.indices.contains(index) else { return }
        if !keepDirection, let current, current != index { direction = index > current ? 1 : -1 }
        generation += 1
        let mine = generation
        lastFlip = Date()
        current = index
        phase = .tuning
        airing = channels[index].airing(at: Date())?.program
        Task { await perform(index, mine) }
    }

    // MARK: Tuning

    private func perform(_ index: Int, _ mine: Int) async {
        let started = CFAbsoluteTimeGetCurrent()
        let now = Date()
        guard let (program, offset) = channels[index].airing(at: now) else {
            guard mine == generation else { return }
            deactivate()
            airing = nil
            phase = .offAir
            return
        }
        airing = program
        if failed.contains(program.id) {
            await advance(past: program, channel: index, mine, message: "“\(program.title)” can’t play here. Skipping to what’s next.")
            return
        }
        let slot = slot(for: program)
        do {
            try await slot.untilIdle()
            guard mine == generation else { return }
            let ready = slot.isHot
            let waited = CFAbsoluteTimeGetCurrent() - started
            let wasOpen = slot.isOpen
            if !slot.isHot {
                // A cold tune gets the whole line: whatever was being prepared for other channels waits.
                if workSlot != program.id { work?.cancel() }
                hinted = nil
            }
            if !slot.isOpen { try await slot.open(openReader, light: false) }
            guard mine == generation else { return }
            let opened = CFAbsoluteTimeGetCurrent() - started
            var position = min(offset, max(slot.duration - 4, 0))
            if slot.isHot {
                position = slot.landing(live: position)
            } else {
                slot.boost()
                try await slot.prepare(at: position, forward: 3, preroll: false)
                guard mine == generation else { return }
            }
            let built = CFAbsoluteTimeGetCurrent() - started
            tunerLog.notice("Channel \(self.channels[index].number): waited \(waited, format: .fixed(precision: 2)), opened(\(wasOpen)) \(opened, format: .fixed(precision: 2)), built \(built, format: .fixed(precision: 2))")
            await activate(slot, at: position, mine)
            guard mine == generation else { return }
            try await Slot.until(timeout: 25) { slot.isShowing }
            guard mine == generation else { return }
            phase = .playing
            let took = CFAbsoluteTimeGetCurrent() - started
            lastTune = (took, ready)
            tunerLog.notice("Tuned channel \(self.channels[index].number) in \(took, format: .fixed(precision: 2)) s, ready: \(ready)")
            maintain()
        } catch is CancellationError {
        } catch {
            guard mine == generation else { return }
            tunerLog.error("Couldn't tune: \(error.localizedDescription, privacy: .public)")
            failed.insert(program.id)
            slot.close()
            slots[program.id] = nil
            await advance(past: program, channel: index, mine, message: "“\(program.title)” can’t play here. Skipping to what’s next.")
        }
    }

    /// A program that can't play (or whose film ran short) is passed over: the channel carries on with the next
    /// one, from its start.
    private func advance(past program: GuideProgram, channel index: Int, _ mine: Int, message: String?) async {
        if let message {
            phase = .problem(message)
            try? await Task.sleep(nanoseconds: 1_800_000_000)
        }
        guard mine == generation, channels.indices.contains(index) else { return }
        var after = program.end
        var candidate = channels[index].next(after: after)
        while let next = candidate, failed.contains(next.id) {
            after = next.end
            candidate = channels[index].next(after: after)
        }
        guard let next = candidate else {
            phase = .problem("Nothing else is on this channel yet.")
            return
        }
        generation += 1
        let again = generation
        phase = .tuning
        airing = next
        let slot = slot(for: next)
        do {
            try await slot.untilIdle()
            if !slot.isOpen { try await slot.open(openReader, light: false) }
            if !slot.isHot { slot.boost(); try await slot.prepare(at: 0, forward: 6) }
            guard again == generation else { return }
            await activate(slot, at: 0, again)
            try await Slot.until(timeout: 25) { slot.isShowing }
            guard again == generation else { return }
            phase = .playing
        } catch {
            guard again == generation else { return }
            failed.insert(next.id)
            slot.close()
            slots[next.id] = nil
            await advance(past: next, channel: index, again, message: "“\(next.title)” can’t play here. Skipping to what’s next.")
        }
    }

    private func activate(_ slot: Slot, at position: Double, _ mine: Int) async {
        if let old = slots[currentSlotID], old !== slot { old.silence() }
        currentSlotID = slot.program.id
        slot.becomeCurrent()
        layer = slot.layer
        slot.player?.isMuted = muted
        removeEndObserver()
        if let item = slot.player?.currentItem {
            endObserver = NotificationCenter.default.addObserver(forName: .AVPlayerItemDidPlayToEndTime, object: item,
                                                                  queue: .main) { [weak self] _ in
                Task { @MainActor in self?.programEnded(slot.program.id) }
            }
        }
        await slot.player?.seek(to: CMTime(seconds: position, preferredTimescale: 600),
                                toleranceBefore: .positiveInfinity, toleranceAfter: .positiveInfinity)
        guard mine == generation else { return }
        slot.player?.play()
    }

    private func deactivate() {
        slots[currentSlotID]?.silence()
        currentSlotID = ""
        layer = nil
    }

    private func removeEndObserver() {
        if let endObserver { NotificationCenter.default.removeObserver(endObserver) }
        endObserver = nil
    }

    private func programEnded(_ id: String) {
        guard id == currentSlotID, let current, let program = slots[id]?.program else { return }
        generation += 1
        let mine = generation
        Task { await advance(past: program, channel: current, mine, message: nil) }
    }

    private func slot(for program: GuideProgram) -> Slot {
        if let found = slots[program.id] { return found }
        let slot = Slot(program: program)
        slots[program.id] = slot
        return slot
    }

    // MARK: Keeping neighbours ready

    private func maintain() {
        guard let current, channels.indices.contains(current), phase != .tuning else { return }
        let now = Date()
        let count = channels.count
        if phase == .playing, let playing = slots[currentSlotID]?.program, now >= playing.end {
            tune(to: current, keepDirection: true)   // the program is over: on to whatever is on air now
            return
        }

        // Which channels to keep how ready: nearest in the direction of travel first.
        var order: [Int] = []
        var step = 1
        while order.count < min(openCount, count - 1), step <= count {
            for sign in [direction, -direction] {
                let index = ((current + sign * step) % count + count) % count
                if index != current, !order.contains(index) { order.append(index) }
            }
            step += 1
        }
        var wanted: [(program: GuideProgram, hot: Bool)] = []
        for (rank, index) in order.enumerated() {
            guard let program = channels[index].airing(at: now)?.program, !failed.contains(program.id) else { continue }
            wanted.append((program, rank < hotRadius * 2))
        }
        // The next program of the channel being watched is made ready shortly before it starts.
        var keep = Set(wanted.map(\.program.id) + [currentSlotID])
        if let hinted { keep.insert(hinted) }
        if let (program, _) = channels[current].airing(at: now), program.end.timeIntervalSince(now) < 40,
           let next = channels[current].next(after: program.end), !failed.contains(next.id) {
            wanted.insert((next, true), at: 0)
            keep.insert(next.id)
            upcoming = next.id
        }

        for (id, slot) in slots where !keep.contains(id) { slot.close(); slots[id] = nil }
        let factory = openReader
        // Films open side by side, nearest first: opening is mostly waiting on the network.
        for target in wanted {
            let slot = slot(for: target.program)
            let id = target.program.id
            if slot.isOpen || slot.isBusy || openTasks[id] != nil { continue }
            if openTasks.count >= Self.openAtOnce { break }
            openTasks[id] = Task { [weak self] in
                await self?.run { try await slot.open(factory, light: true) }
                self?.openTasks[id] = nil
            }
        }
        guard work == nil else { return }
        for target in wanted {
            let slot = slot(for: target.program)
            if slot.isBusy || !slot.isOpen { continue }
            let hot = target.hot && hotRadius > 0
            if hot, !slot.isHot {
                let live = max(0, now.timeIntervalSince(target.program.start))
                let position = min(live, max(slot.duration - 4, 0))
                workSlot = target.program.id
                work = Task { [weak self] in await self?.run { try await slot.prepare(at: position, forward: 4) }; self?.work = nil }
                return
            }
            // The buffered picture is refreshed only now and then, and never while someone is flipping.
            if hot, slot.isHot, slot.age > 30, now.timeIntervalSince(lastFlip) > 6 {
                let live = min(max(0, now.timeIntervalSince(target.program.start)), max(slot.duration - 4, 0))
                workSlot = target.program.id
                work = Task { [weak self] in await slot.rewarm(at: live); self?.work = nil }
                return
            }
            if !hot, slot.isHot { slot.cool() }
        }
    }

    private func run(_ job: () async throws -> Void) async {
        do { try await job() } catch is CancellationError {} catch {
            tunerLog.error("Preparing a channel failed: \(error.localizedDescription, privacy: .public)")
        }
    }
}

// MARK: - One program, opened and maybe buffered

@MainActor
private final class Slot {
    let program: GuideProgram
    let layer = AVPlayerLayer()
    private(set) var player: AVPlayer?
    private var media: EngineMedia?
    private var server: StreamServer?
    private var reader: FilmReader?
    private var opening = false
    private var preparing = false
    private var rewarming = false
    private var preparedAt = 0.0
    private var preparedWhen = Date.distantPast
    private(set) var duration = 0.0
    private var isCurrent = false

    init(program: GuideProgram) {
        self.program = program
        layer.videoGravity = .resizeAspect
    }

    var isOpen: Bool { media != nil && server != nil }
    /// Any background work on this slot.
    var isBusy: Bool { opening || preparing || rewarming }
    var isHot: Bool { player?.currentItem?.status == .readyToPlay && !preparing && preparedWhen != .distantPast }
    /// Seconds since the buffered picture was prepared.
    var age: TimeInterval { isCurrent ? 0 : Date().timeIntervalSince(preparedWhen) }
    var isShowing: Bool { layer.isReadyForDisplay && player?.timeControlStatus == .playing }

    func open(_ factory: ChannelTuner.OpenReader, light: Bool) async throws {
        guard !opening, !isOpen else { return }
        opening = true
        defer { opening = false }
        let reader = try await factory(program)
        (reader as? RangeReader)?.lightweight = light
        let preferred = UserDefaults.standard.string(forKey: "soundLanguage")
        let media = try await Task.detached(priority: .userInitiated) {
            try EngineMedia(reader: reader, languages: [:])
        }.value
        let server = StreamServer(media: media)
        try await server.start()
        self.reader = reader
        self.media = media
        self.server = server
        self.duration = media.duration
        _ = preferred
    }

    /// Builds the stream at `seconds` and has AVPlayer hold its first picture, paused.
    func prepare(at seconds: Double, forward: Double, preroll: Bool = true) async throws {
        guard let media, let server else { throw CancellationError() }
        preparing = true
        defer { preparing = false }
        let preferred = UserDefaults.standard.string(forKey: "soundLanguage")
        let sound = media.sounds.first { $0.language == preferred && !$0.isCommentary } ?? media.defaultSound
        let t0 = CFAbsoluteTimeGetCurrent()
        let url = try await Task.detached { try server.select(sound: sound?.id, subtitles: nil, from: seconds) }.value
        let tSelect = CFAbsoluteTimeGetCurrent() - t0
        let item = AVPlayerItem(url: url)
        item.preferredForwardBufferDuration = forward
        let player = AVPlayer(playerItem: item)
        player.automaticallyWaitsToMinimizeStalling = false
        player.isMuted = true
        player.allowsExternalPlayback = false
        self.player = player
        layer.player = player
        try await Self.until(timeout: 30) { item.status != .unknown }
        let tItem = CFAbsoluteTimeGetCurrent() - t0
        if item.status == .failed { throw item.error ?? CancellationError() }
        await player.seek(to: CMTime(seconds: seconds, preferredTimescale: 600),
                          toleranceBefore: .positiveInfinity, toleranceAfter: .positiveInfinity)
        if preroll { _ = await player.preroll(atRate: 1) }
        try await Self.until(timeout: 30) { self.layer.isReadyForDisplay }
        preparedAt = seconds
        preparedWhen = Date()
        tunerLog.notice("Prepared at \(seconds, format: .fixed(precision: 0)) s: select \(tSelect, format: .fixed(precision: 2)), item ready \(tItem, format: .fixed(precision: 2)), picture \(CFAbsoluteTimeGetCurrent() - t0, format: .fixed(precision: 2))")
    }

    /// Moves a hot, paused slot up to where its channel is now.
    func rewarm(at seconds: Double) async {
        guard let player, !isCurrent else { return }
        rewarming = true
        defer { rewarming = false }
        await player.seek(to: CMTime(seconds: seconds, preferredTimescale: 600),
                          toleranceBefore: .positiveInfinity, toleranceAfter: .positiveInfinity)
        _ = await player.preroll(atRate: 1)
        preparedAt = seconds
        preparedWhen = Date()
    }

    /// Where to start so the picture is already there: the live position, or as far in as is buffered.
    func landing(live: Double) -> Double {
        guard let item = player?.currentItem else { return live }
        let end = item.loadedTimeRanges.map { $0.timeRangeValue.end.seconds }.max() ?? preparedAt
        return min(live, max(end - 1.5, preparedAt))
    }

    /// Reads at full speed (several pieces at once) while this channel is being tuned.
    func boost() {
        (reader as? RangeReader)?.lightweight = false
    }

    func becomeCurrent() {
        isCurrent = true
        (reader as? RangeReader)?.lightweight = false
        player?.currentItem?.preferredForwardBufferDuration = 30
    }

    func silence() {
        isCurrent = false
        player?.pause()
        player?.isMuted = true
        preparedAt = player?.currentTime().seconds ?? preparedAt
        preparedWhen = Date()
        (reader as? RangeReader)?.lightweight = true
    }

    /// Gives back the buffered picture but keeps the film open.
    func cool() {
        guard !isCurrent else { return }
        player?.pause()
        player?.replaceCurrentItem(with: nil)
        layer.player = nil
        player = nil
        preparedWhen = .distantPast
    }

    func close() {
        (reader as? RangeReader)?.cancel()
        player?.pause()
        player?.replaceCurrentItem(with: nil)
        layer.player = nil
        player = nil
        server?.stop()
        server = nil
        media = nil
        reader = nil
        preparedWhen = .distantPast
    }

    /// Waits for background work on this slot to finish, so two jobs never build the same picture.
    func untilIdle() async throws {
        // A refresh of the buffered picture doesn't hold anything up: tuning in just takes over the player.
        try await Self.until(timeout: 40) { !self.opening && !self.preparing }
    }

    static func until(timeout: Double, _ condition: @escaping @MainActor () -> Bool) async throws {
        let end = CFAbsoluteTimeGetCurrent() + timeout
        while !condition() {
            if CFAbsoluteTimeGetCurrent() > end { throw URLError(.timedOut) }
            try await Task.sleep(nanoseconds: 4_000_000)
        }
    }
}
