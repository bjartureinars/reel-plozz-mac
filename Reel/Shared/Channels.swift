import Foundation

// Live channels: Reel Server decides what every channel airs, as a schedule that carries on in the background,
// and every device tunes in to it. These are the pieces both sides share.

// MARK: - What a channel airs (set up in Reel Server)

/// A pool of programming and how to pick from it.
struct ChannelSource: Codable, Equatable {
    enum Content: String, Codable, CaseIterable, Identifiable {
        case films, episodes, both, lineup
        var id: String { rawValue }
        var title: String {
            switch self {
            case .films: return "Films"
            case .episodes: return "TV Episodes"
            case .both: return "Films and Episodes"
            case .lineup: return "My Own Lineup"
            }
        }
    }

    enum Order: String, Codable, CaseIterable, Identifiable {
        case shuffle, sequential, oldest, newest
        var id: String { rawValue }
        func title(for content: Content) -> String {
            switch (self, content) {
            case (.shuffle, _): return "Shuffled"
            case (.sequential, .films): return "A to Z"
            case (.sequential, _): return "In order, one show after another"
            case (.oldest, _): return "Oldest first"
            case (.newest, _): return "Newest first"
            }
        }
    }

    var content: Content = .films
    /// Any of these genres. Empty: any.
    var genres: [String] = []
    /// For episodes: only these shows (Jellyfin series ids). Empty: every show.
    var shows: [String] = []
    var yearFrom: Int?
    var yearTo: Int?
    /// Any of these ratings ("PG-13", "TV-14"). Empty: any.
    var ratings: [String] = []
    var minMinutes: Int?
    var maxMinutes: Int?
    var order: Order = .shuffle
    /// Episodes of one show in a row before moving to the next show (2 makes a double bill; 100 a marathon).
    var episodesInARow = 1
    /// For `.lineup`: played in this order, over and over.
    var lineup: [LineupEntry] = []

    init() {}

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: Keys.self)
        content = try c.decodeIfPresent(Content.self, forKey: .content) ?? .films
        genres = try c.decodeIfPresent([String].self, forKey: .genres) ?? []
        shows = try c.decodeIfPresent([String].self, forKey: .shows) ?? []
        yearFrom = try c.decodeIfPresent(Int.self, forKey: .yearFrom)
        yearTo = try c.decodeIfPresent(Int.self, forKey: .yearTo)
        ratings = try c.decodeIfPresent([String].self, forKey: .ratings) ?? []
        minMinutes = try c.decodeIfPresent(Int.self, forKey: .minMinutes)
        maxMinutes = try c.decodeIfPresent(Int.self, forKey: .maxMinutes)
        order = try c.decodeIfPresent(Order.self, forKey: .order) ?? .shuffle
        episodesInARow = try c.decodeIfPresent(Int.self, forKey: .episodesInARow) ?? 1
        lineup = try c.decodeIfPresent([LineupEntry].self, forKey: .lineup) ?? []
    }

    private enum Keys: String, CodingKey {
        case content, genres, shows, yearFrom, yearTo, ratings, minMinutes, maxMinutes, order, episodesInARow, lineup
    }
}

/// One thing in a hand-made lineup: a film, or a whole show (all its episodes, in order).
struct LineupEntry: Codable, Equatable, Identifiable {
    enum Kind: String, Codable { case film, show }
    var kind: Kind
    /// A film's id, or a show's id.
    var id: String
    var title: String
}

/// Different programming at certain times, e.g. sitcoms in the daytime and films in the evening.
struct Daypart: Codable, Equatable, Identifiable {
    var id = UUID().uuidString
    /// Calendar weekdays, 1 = Sunday … 7 = Saturday. Empty means every day.
    var days: [Int] = []
    /// Minutes after midnight. If `end` is not after `start`, it runs past midnight.
    var start = 20 * 60
    var end = 24 * 60
    var source = ChannelSource()

    func covers(_ date: Date, calendar: Calendar = .current) -> Bool {
        let parts = calendar.dateComponents([.weekday, .hour, .minute], from: date)
        let minute = (parts.hour ?? 0) * 60 + (parts.minute ?? 0)
        let weekday = parts.weekday ?? 1
        let inside = start < end ? (minute >= start && minute < end) : (minute >= start || minute < end)
        guard inside else { return false }
        if days.isEmpty { return true }
        // After midnight, a daypart that began yesterday still counts for yesterday's weekday.
        let day = (start >= end && minute < end) ? (weekday + 5) % 7 + 1 : weekday
        return days.contains(day)
    }
}

struct Channel: Codable, Equatable, Identifiable {
    enum Breaks: String, Codable, CaseIterable, Identifiable {
        case none, trailers
        var id: String { rawValue }
        var title: String { self == .none ? "Nothing" : "Trailers from my library" }
    }

    var id = UUID().uuidString
    var number: Int
    var name: String
    /// An SF Symbol.
    var symbol = "tv"
    /// What it airs unless a daypart says otherwise.
    var source = ChannelSource()
    var dayparts: [Daypart] = []
    var breaks = Breaks.none
    var enabled = true

    init(number: Int, name: String, symbol: String = "tv", source: ChannelSource = ChannelSource()) {
        self.number = number
        self.name = name
        self.symbol = symbol
        self.source = source
    }

    func source(at date: Date) -> ChannelSource {
        dayparts.first { $0.covers(date) }?.source ?? source
    }

    /// Changes to this decide whether tomorrow's schedule has to be made again.
    var signature: String {
        let encoder = JSONEncoder()
        encoder.outputFormatting = .sortedKeys
        let data = (try? encoder.encode(ChannelContent(source: source, dayparts: dayparts, breaks: breaks))) ?? Data()
        return String(data: data, encoding: .utf8) ?? ""
    }

    private struct ChannelContent: Encodable {
        let source: ChannelSource
        let dayparts: [Daypart]
        let breaks: Breaks
    }

    /// SF Symbols to choose from in the editor.
    static let symbols = ["tv", "film", "popcorn", "theatermasks", "sparkles", "moon.stars", "star", "flame", "heart",
                          "bolt", "globe", "music.note", "figure.and.child.holdinghands", "face.smiling", "ghost", "clock"]
}

// MARK: - The schedule (what every device reads)

struct GuideProgram: Codable, Equatable, Identifiable {
    enum Kind: String, Codable { case film, episode, trailer }

    var id: String
    /// Reel's film id (the one Drive files carry).
    var filmID: String
    var title: String
    /// "S2 E5 · The One With…", or the year for a film.
    var subtitle: String?
    var kind: Kind
    var start: Date
    var end: Date
    /// For Apple TV, which reads through Jellyfin: the item, and the version (media source) to play.
    var itemID: String?
    var sourceID: String?

    var seconds: Double { end.timeIntervalSince(start) }
}

struct GuideChannel: Codable, Equatable, Identifiable {
    var id: String
    var number: Int
    var name: String
    var symbol: String
    var programs: [GuideProgram]

    /// What's on at `date` and how far in.
    func airing(at date: Date) -> (program: GuideProgram, offset: Double)? {
        // Programs are in time order; a binary search keeps this cheap enough to call every frame.
        var low = 0, high = programs.count - 1
        while low <= high {
            let mid = (low + high) / 2
            let program = programs[mid]
            if date < program.start { high = mid - 1 }
            else if date >= program.end { low = mid + 1 }
            else { return (program, date.timeIntervalSince(program.start)) }
        }
        return nil
    }

    func next(after date: Date) -> GuideProgram? {
        programs.first { $0.start >= date }
    }
}

struct Guide: Codable, Equatable {
    var generated: Date
    var channels: [GuideChannel]

    func channel(_ id: String) -> GuideChannel? { channels.first { $0.id == id } }

    static func decoder() -> JSONDecoder {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .secondsSince1970
        return decoder
    }

    static func encoder() -> JSONEncoder {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .secondsSince1970
        return encoder
    }
}

extension PhoneDrive {
    /// The schedule of every channel, one file.
    static let guide = "guide"
}
