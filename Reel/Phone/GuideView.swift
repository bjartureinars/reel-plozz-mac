import SwiftUI

/// The TV guide for iPhone, iPad and Mac: every channel with what's on and what's coming, to scroll sideways through time.
/// Choosing a programme tunes that channel.
struct GuideView: View {
    @EnvironmentObject private var library: Library
    /// Called with the channel to tune.
    let tune: (GuideChannel) -> Void
    @State private var query = ""

    private var channels: [GuideChannel] {
        let all = library.guide?.channels ?? []
        guard !query.isEmpty else { return all }
        return all.filter { channel in
            channel.name.localizedCaseInsensitiveContains(query)
                || channel.programs.contains { $0.title.localizedCaseInsensitiveContains(query) && $0.end > .now }
        }
    }

    var body: some View {
        TimelineView(.periodic(from: .now, by: 30)) { context in
            ScrollView {
                LazyVStack(spacing: 14) {
                    ForEach(channels) { channel in
                        GuideRow(channel: channel, date: context.date) { tune(channel) }
                    }
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 12)
            }
        }
        .searchable(text: $query, prompt: "Channels and shows")
        .navigationTitle("TV Guide")
        .overlay {
            if library.guide?.channels.isEmpty ?? true {
                ContentUnavailableView("No Channels Yet", systemImage: "tv.and.mediabox",
                                       description: Text("Make channels in Reel Server on your Mac, under Channels."))
            }
        }
    }
}

private struct GuideRow: View {
    let channel: GuideChannel
    let date: Date
    let tune: () -> Void

    /// What's on now, then what follows for the next several hours.
    private var lineup: [GuideProgram] {
        let from = channel.airing(at: date)?.program.start ?? date
        return Array(channel.programs.filter { $0.end > from && $0.start < date.addingTimeInterval(8 * 3600) }.prefix(12))
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 10) {
                Text("\(channel.number)")
                    .font(.system(.title3, design: .rounded).weight(.bold)).monospacedDigit()
                    .foregroundStyle(Theme.gold)
                Label(channel.name, systemImage: channel.symbol).font(.headline)
                Spacer()
                Button("Watch", action: tune).buttonStyle(.bordered).controlSize(.small).tint(Theme.gold)
            }
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(lineup) { program in
                        Chip(program: program, date: date, tune: tune)
                    }
                }
            }
        }
        .padding(14)
        .background(.quaternary.opacity(0.5), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
    }
}

private struct Chip: View {
    let program: GuideProgram
    let date: Date
    let tune: () -> Void

    private var isNow: Bool { program.start <= date && program.end > date }

    var body: some View {
        Button(action: tune) {
            VStack(alignment: .leading, spacing: 3) {
                Text(isNow ? "NOW" : program.start.formatted(date: .omitted, time: .shortened))
                    .font(.caption2.weight(.bold)).foregroundStyle(isNow ? Theme.gold : .secondary)
                Text(program.title).font(.subheadline.weight(.semibold)).lineLimit(1)
                Text(program.subtitle ?? " ").font(.caption).foregroundStyle(.secondary).lineLimit(1)
                if isNow {
                    ProgressView(value: min(max(date.timeIntervalSince(program.start), 0), program.seconds),
                                 total: max(program.seconds, 1)).tint(Theme.gold)
                } else {
                    Color.clear.frame(height: 4)
                }
            }
            .frame(width: min(max(program.seconds / 60 * 3.2, 150), 340), alignment: .leading)
            .padding(10)
            .background(isNow ? Theme.gold.opacity(0.16) : Color.primary.opacity(0.06), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(isNow ? Theme.gold.opacity(0.6) : .clear))
        }
        .buttonStyle(.plain)
    }
}
