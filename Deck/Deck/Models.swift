import Foundation
import AppKit
import SwiftData

enum DeckSection: String, CaseIterable, Identifiable {
    case nowPlaying = "Now Playing"
    case library = "Library"
    case charts = "Charts"
    var id: String { rawValue }
    var symbol: String {
        switch self { case .nowPlaying: "waveform"; case .library: "square.stack.3d.up"; case .charts: "chart.bar.xaxis" }
    }
}

enum LibraryTab: String, CaseIterable, Identifiable {
    case you = "you", albums = "albums", artists = "artists", lists = "lists"
    var id: String { rawValue }
}

struct MusicTrack: Identifiable, Hashable {
    var id: String { persistentID }
    let persistentID: String
    let title: String
    let artist: String
    let album: String
    let albumArtist: String
    let duration: Double
    let bpm: Int
    let trackNumber: Int
    let loved: Bool
    var artwork: NSImage? = nil
    var displayArtist: String { artist.isEmpty ? "Unknown artist" : artist }
    var displayAlbum: String { album.isEmpty ? "Unknown album" : album }
}

struct MusicState {
    var track: MusicTrack?
    var position: Double = 0
    var isPlaying = false
    var volume = 50
    var muted = false
    var shuffle = false
    var repeatMode = "off"
    var bpm: Int { track?.bpm ?? 0 }
}

struct LibrarySnapshot {
    var tracks: [MusicTrack] = []
    var playlists: [MusicPlaylist] = []
    var albums: [MusicAlbum] {
        Dictionary(grouping: tracks, by: { "\($0.album)\u{1f}\($0.albumArtist)" })
            .values.compactMap { group in
                guard let first = group.first else { return nil }
                return MusicAlbum(id: "\(first.album)\u{1f}\(first.albumArtist)", title: first.displayAlbum,
                                  artist: first.albumArtist.isEmpty ? first.displayArtist : first.albumArtist,
                                  tracks: group.sorted { $0.trackNumber < $1.trackNumber })
            }.sorted { $0.title.localizedCaseInsensitiveCompare($1.title) == .orderedAscending }
    }
    var artists: [MusicArtist] {
        Dictionary(grouping: tracks, by: { $0.artist.isEmpty ? "Unknown artist" : $0.artist })
            .map { MusicArtist(name: $0.key, tracks: $0.value) }
            .sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
    }
}

struct MusicAlbum: Identifiable, Hashable {
    let id: String
    let title: String
    let artist: String
    let tracks: [MusicTrack]
    var artwork: NSImage? { tracks.first?.artwork }
}

struct MusicArtist: Identifiable, Hashable {
    var id: String { name }
    let name: String
    let tracks: [MusicTrack]
}

struct MusicPlaylist: Identifiable, Hashable {
    var id: String { name }
    let name: String
    let tracks: [MusicTrack]
    var artwork: NSImage? { tracks.first?.artwork }
}

@Model final class PlayEvent {
    var id: UUID
    var trackPersistentID: String
    var title: String
    var artist: String
    var album: String
    var albumArtist: String?
    var genre: String?
    var durationSeconds: Double
    var playedAt: Date
    var listenedSeconds: Double
    var completed: Bool
    var sourceKind: String
    var sourceName: String?
    var artworkFileName: String?

    init(track: MusicTrack, playedAt: Date = .now, listenedSeconds: Double, completed: Bool,
         sourceKind: String = "queue", sourceName: String? = nil, artworkFileName: String? = nil) {
        id = UUID(); trackPersistentID = track.persistentID; title = track.title; artist = track.artist
        album = track.album; albumArtist = track.albumArtist; genre = nil; durationSeconds = track.duration
        self.playedAt = playedAt; self.listenedSeconds = listenedSeconds; self.completed = completed
        self.sourceKind = sourceKind; self.sourceName = sourceName; self.artworkFileName = artworkFileName
    }
}

@Model final class DaySummary {
    @Attribute(.unique) var day: Date
    var playCount: Int
    var listenSeconds: Double
    var topTrackPersistentID: String?
    var topTrackTitle: String?
    var topArtist: String?
    var topAlbum: String?
    var artworkFileName: String?
    var updatedAt: Date

    init(day: Date, playCount: Int, listenSeconds: Double, top: PlayEvent?) {
        self.day = day; self.playCount = playCount; self.listenSeconds = listenSeconds
        topTrackPersistentID = top?.trackPersistentID; topTrackTitle = top?.title
        topArtist = top?.artist; topAlbum = top?.album; artworkFileName = top?.artworkFileName; updatedAt = .now
    }
}

enum DeckTheme: String, CaseIterable, Identifiable {
    case golden, gruvbox, dracula, catppuccinMocha = "catppuccin mocha", nord, rosePine = "rosé pine", solarizedDark = "solarized dark", tokyoNight = "tokyo night", nightOwl = "night owl", oneDark = "one dark", crtRed = "crt red", crtAmber = "crt amber", crtGreen = "crt green", crtBlue = "crt blue"
    var id: String { rawValue }
    var accent: String {
        switch self {
        case .golden, .gruvbox, .crtAmber: "#E5C95C"
        case .dracula, .catppuccinMocha: "#BD93F9"
        case .nord: "#88C0D0"
        case .rosePine: "#EBBCBA"
        case .solarizedDark: "#2AA198"
        case .tokyoNight, .crtBlue: "#7AA2F7"
        case .nightOwl: "#82AAFF"
        case .oneDark: "#61AFEF"
        case .crtRed: "#F65A4F"
        case .crtGreen: "#75F078"
        }
    }
    var nsAccent: NSColor { NSColor(hex: accent) }
}

extension NSColor {
    convenience init(hex: String) {
        let raw = hex.trimmingCharacters(in: CharacterSet(charactersIn: "#"))
        let value = UInt64(raw, radix: 16) ?? 0xE5C95C
        self.init(srgbRed: CGFloat((value >> 16) & 0xff) / 255,
                  green: CGFloat((value >> 8) & 0xff) / 255,
                  blue: CGFloat(value & 0xff) / 255, alpha: 1)
    }
}
