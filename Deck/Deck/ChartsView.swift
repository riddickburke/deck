import SwiftUI
import SwiftData

struct ChartsView: View {
    @Query(sort: \PlayEvent.playedAt, order: .reverse) private var events: [PlayEvent]
    @Query(sort: \DaySummary.day) private var daySummaries: [DaySummary]
    @ObservedObject var bridge: MusicBridge
    let theme: DeckTheme
    @State private var tab = "feed"
    @State private var range = "week"
    @State private var month = Calendar.current.startOfMonth(for: .now)
    @State private var selectedDay = Calendar.current.startOfDay(for: .now)
    private var accent: Color { Color(nsColor: theme.nsAccent) }
    private let calendar = Calendar.current

    var body: some View {
        VStack(spacing: 0) {
            HStack { Text("charts").font(DeckStyle.font(32, weight: .bold)); Spacer(); Text("LOCAL LISTENING HISTORY").font(DeckStyle.font(10)).foregroundStyle(DeckStyle.muted) }
                .padding(.horizontal, 22).padding(.vertical, 18)
            HStack(spacing: 0) {
                ForEach(["feed", "days", "top"], id: \.self) { item in
                    Button { tab = item } label: {
                        Text(item).font(DeckStyle.font(15, weight: tab == item ? .bold : .regular))
                            .frame(maxWidth: .infinity).padding(.vertical, 13)
                            .background(tab == item ? Color.black : DeckStyle.panel)
                            .overlay(Rectangle().stroke(tab == item ? DeckStyle.line : Color.clear, lineWidth: 1))
                            .overlay(alignment: .bottom) { Rectangle().fill(DeckStyle.line).frame(height: 1) }
                    }.buttonStyle(.plain)
                }
            }.padding(.horizontal, 18)
            ScrollView {
                Group {
                    switch tab {
                    case "days": daysTab
                    case "top": topTab
                    default: feedTab
                    }
                }.frame(maxWidth: .infinity, alignment: .leading).padding(22)
            }
        }.background(.black).foregroundStyle(.white)
        .onReceive(NotificationCenter.default.publisher(for: .deckChartTabMove)) { note in
            guard let step = note.object as? Int, let index = ["feed", "days", "top"].firstIndex(of: tab) else { return }
            tab = ["feed", "days", "top"][(index + step + 3) % 3]
        }
        .onReceive(NotificationCenter.default.publisher(for: .deckChartDayMove)) { note in
            guard let step = note.object as? Int else { return }
            selectedDay = Calendar.current.date(byAdding: .day, value: step, to: selectedDay) ?? selectedDay
        }
        .onReceive(NotificationCenter.default.publisher(for: .deckSetChartRange)) { note in
            if let value = note.object as? String { range = value }
        }
    }

    private var feedTab: some View {
        let day = selectedDay
        let todayEvents = events.filter { calendar.isDate($0.playedAt, inSameDayAs: day) }
        let sections = Dictionary(grouping: todayEvents) { $0.sourceName ?? "Library" }
        return VStack(alignment: .leading, spacing: 20) {
            HStack(alignment: .firstTextBaseline) {
                Text(calendar.isDateInToday(day) ? "today" : day.formatted(.dateTime.month(.wide).day().year()))
                    .font(DeckStyle.font(22, weight: .bold))
                Spacer()
                Text("\(todayEvents.count) plays · \(minutes(todayEvents))m")
                    .font(DeckStyle.font(12)).foregroundStyle(DeckStyle.muted)
            }
            if todayEvents.isEmpty {
                emptyCharts("No plays recorded for this day", note: "Deck records a listen after 30 seconds or when a track finishes.")
            } else {
                ForEach(sections.keys.sorted(), id: \.self) { source in
                    VStack(alignment: .leading, spacing: 10) {
                        HStack { Text(source).font(DeckStyle.font(17, weight: .bold)); Spacer(); Text("\(sections[source]?.count ?? 0) plays") .font(DeckStyle.font(11)).foregroundStyle(DeckStyle.muted) }
                        ForEach(sections[source] ?? []) { event in eventRow(event) }
                    }
                }
            }
        }
    }

    private var daysTab: some View {
        VStack(alignment: .leading, spacing: 26) {
            VStack(alignment: .leading, spacing: 10) {
                Text("PAST 12 MONTHS").font(DeckStyle.font(10, weight: .bold)).foregroundStyle(DeckStyle.muted)
                heatmap
            }
            VStack(alignment: .leading, spacing: 14) {
                HStack {
                    Text(month.formatted(.dateTime.month(.wide).year())).font(DeckStyle.font(21, weight: .bold))
                    Spacer()
                    Text("\(monthEvents.filter { calendar.isDate($0.playedAt, equalTo: month, toGranularity: .month) }.count) plays")
                        .font(DeckStyle.font(11)).foregroundStyle(DeckStyle.muted)
                    Button { month = calendar.date(byAdding: .month, value: -1, to: month) ?? month } label: { Image(systemName: "chevron.left") }
                        .buttonStyle(DeckButtonStyle(accent: accent))
                    Button { month = calendar.date(byAdding: .month, value: 1, to: month) ?? month } label: { Image(systemName: "chevron.right") }
                        .buttonStyle(DeckButtonStyle(accent: accent))
                }
                calendarGrid
                HStack { Text("SELECTED DAY").font(DeckStyle.font(10, weight: .bold)).foregroundStyle(DeckStyle.muted); Spacer(); Text(selectedDay.formatted(date: .long, time: .omitted)).font(DeckStyle.font(12)) }
                let selected = events.filter { calendar.isDate($0.playedAt, inSameDayAs: selectedDay) }
                if selected.isEmpty { Text("No plays on this day.").font(DeckStyle.font(12)).foregroundStyle(DeckStyle.muted) }
                else { ForEach(selected) { eventRow($0) } }
            }
        }
    }

    private var topTab: some View {
        let periodEvents = events.filter { event in guard let start = rangeStart else { return true }; return event.playedAt >= start }
        let songGroups = Dictionary(grouping: periodEvents, by: \.trackPersistentID)
        var songs: [(PlayEvent, Int)] = []
        for rows in songGroups.values {
            if let latest = rows.max(by: { $0.playedAt < $1.playedAt }) { songs.append((latest, rows.count)) }
        }
        songs.sort { left, right in
            if left.1 != right.1 { return left.1 > right.1 }
            return left.0.listenedSeconds > right.0.listenedSeconds
        }
        songs = Array(songs.prefix(50))
        let artistCounts = Dictionary(grouping: periodEvents, by: \.artist).map { ($0.key, $0.value.count) }.sorted { $0.1 > $1.1 }.prefix(50)
        let albumCounts = Dictionary(grouping: periodEvents, by: { "\($0.album)\u{1f}\($0.albumArtist ?? $0.artist)" })
            .map { ($0.key, $0.value.count) }.sorted { $0.1 > $1.1 }.prefix(50)
        return VStack(alignment: .leading, spacing: 24) {
            HStack(spacing: 18) {
                ForEach(["week", "month", "year", "all"], id: \.self) { option in
                    Button { range = option } label: { Text(option).font(DeckStyle.font(14, weight: range == option ? .bold : .regular)).foregroundStyle(range == option ? accent : .white).underline(range == option, color: accent) }
                        .buttonStyle(.plain)
                }
            }
            VStack(alignment: .leading, spacing: 4) {
                Text("\(minutes(periodEvents))m").font(DeckStyle.font(34, weight: .bold))
                Text("\(periodEvents.count) plays · \(Set(periodEvents.map(\.artist)).count) artists · \(Set(periodEvents.map(\.album)).count) albums")
                    .font(DeckStyle.font(12)).foregroundStyle(DeckStyle.muted)
            }
            HStack(alignment: .top, spacing: 22) {
                VStack(alignment: .leading, spacing: 12) {
                    SectionHeading(title: "artists", trailing: "plays")
                    ForEach(Array(artistCounts.enumerated()), id: \.offset) { index, item in ranking(index + 1, title: item.0, count: item.1) }
                }
                VStack(alignment: .leading, spacing: 12) {
                    SectionHeading(title: "albums", trailing: "plays")
                    ForEach(Array(albumCounts.enumerated()), id: \.offset) { index, item in
                        let bits = item.0.components(separatedBy: "\u{1f}")
                        ranking(index + 1, title: bits.first ?? "—", subtitle: bits.last, count: item.1)
                    }
                }
                VStack(alignment: .leading, spacing: 12) {
                    SectionHeading(title: "songs", trailing: "plays")
                    ForEach(Array(songs.enumerated()), id: \.offset) { index, pair in
                        Button { bridge.play(track: track(from: pair.0)) } label: {
                        HStack(spacing: 8) {
                            Text("\(index + 1)").font(DeckStyle.font(10)).foregroundStyle(DeckStyle.muted)
                            ArtworkView(image: loadArtwork(pair.0.artworkFileName), size: 38)
                            VStack(alignment: .leading, spacing: 4) {
                                Text(pair.0.title).font(DeckStyle.font(11, weight: .medium)).lineLimit(1)
                                Text(pair.0.artist).font(DeckStyle.font(9)).foregroundStyle(DeckStyle.muted).lineLimit(1)
                            }
                            Spacer(minLength: 4); Text("\(pair.1)").font(DeckStyle.font(10))
                        }
                        }.buttonStyle(.plain)
                    }
                }
            }
            if periodEvents.isEmpty { emptyCharts("Your charts start here", note: "Deck keeps listening history on this Mac and starts with today.") }
        }
    }

    private var heatmap: some View {
        let start = calendar.date(byAdding: .month, value: -11, to: calendar.startOfMonth(for: .now)) ?? .now
        let startWeek = calendar.dateInterval(of: .weekOfYear, for: start)?.start ?? start
        let days = (0..<364).compactMap { calendar.date(byAdding: .day, value: $0, to: startWeek) }
        let counts = Dictionary(grouping: events, by: { calendar.startOfDay(for: $0.playedAt) }).mapValues(\.count)
        return VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 3) {
                ForEach(Array(days.enumerated()), id: \.offset) { _, date in
                    if calendar.component(.weekday, from: date) == 1 { VStack(spacing: 3) {
                        ForEach(0..<7, id: \.self) { weekday in
                            let day = calendar.date(byAdding: .day, value: weekday, to: date) ?? date
                            let n = counts[calendar.startOfDay(for: day)] ?? 0
                            Rectangle().fill(intensity(n)).frame(width: 11, height: 11)
                                .help("\(n) plays · \(day.formatted(date: .abbreviated, time: .omitted))")
                        }
                    } }
                }
            }
            HStack(spacing: 5) {
                Text("LESS").font(DeckStyle.font(8)).foregroundStyle(DeckStyle.muted)
                ForEach([0, 1, 3, 6, 10], id: \.self) { value in Rectangle().fill(intensity(value)).frame(width: 11, height: 11) }
                Text("MORE").font(DeckStyle.font(8)).foregroundStyle(DeckStyle.muted)
            }
        }
    }

    private var calendarGrid: some View {
        let range = calendar.range(of: .day, in: .month, for: month) ?? 1..<2
        let first = calendar.date(from: calendar.dateComponents([.year, .month], from: month)) ?? month
        let offset = (calendar.component(.weekday, from: first) + 6) % 7
        let cells = Array(repeating: nil as Date?, count: offset) + range.compactMap { calendar.date(byAdding: .day, value: $0 - 1, to: first) as Date? }
        let summaries = Dictionary(grouping: daySummaries, by: { calendar.startOfDay(for: $0.day) }).compactMapValues(\.first)
        return VStack(spacing: 5) {
            HStack { ForEach(["M", "T", "W", "T", "F", "S", "S"].indices, id: \.self) { i in Text(["M", "T", "W", "T", "F", "S", "S"][i]).frame(maxWidth: .infinity).font(DeckStyle.font(10)).foregroundStyle(DeckStyle.muted) } }
            ForEach(0..<((cells.count + 6) / 7), id: \.self) { row in
                HStack(spacing: 5) {
                    ForEach(0..<7, id: \.self) { col in
                        let index = row * 7 + col
                        if index < cells.count, let date = cells[index] {
                            let summary = summaries[calendar.startOfDay(for: date)]
                            Button { selectedDay = date } label: {
                                ZStack(alignment: .bottomTrailing) {
                                    if let file = summary?.artworkFileName, let image = loadArtwork(file) { Image(nsImage: image).resizable().scaledToFill() }
                                    else { Rectangle().fill(summary == nil ? DeckStyle.panel : accent.opacity(0.18)) }
                                    Text("\(calendar.component(.day, from: date))").font(DeckStyle.font(10)).padding(3)
                                        .foregroundStyle(summary == nil ? DeckStyle.muted : .white)
                                    if let count = summary?.playCount { Text("\(count)").font(DeckStyle.font(8, weight: .bold)).padding(2).background(.black.opacity(0.65)).foregroundStyle(.white).offset(x: -3, y: -20) }
                                }.frame(maxWidth: .infinity).aspectRatio(1.25, contentMode: .fit)
                                    .overlay(Rectangle().stroke(calendar.isDate(date, inSameDayAs: selectedDay) ? accent : DeckStyle.line.opacity(0.5), lineWidth: 1))
                            }.buttonStyle(.plain)
                        } else { Rectangle().fill(.clear).frame(maxWidth: .infinity).aspectRatio(1.25, contentMode: .fit) }
                    }
                }
            }
        }
    }

    private var monthEvents: [PlayEvent] { events.filter { calendar.isDate($0.playedAt, equalTo: month, toGranularity: .month) } }
    private var rangeStart: Date? {
        let days: Int? = range == "week" ? 7 : range == "month" ? 30 : range == "year" ? 365 : nil
        return days.flatMap { calendar.date(byAdding: .day, value: -$0, to: .now) }
    }
    private func intensity(_ count: Int) -> Color {
        guard count > 0 else { return DeckStyle.panel }
        let opacity = count == 1 ? 0.27 : count <= 4 ? 0.48 : count <= 9 ? 0.72 : 1
        return accent.opacity(opacity)
    }
    private func eventRow(_ event: PlayEvent) -> some View {
        Button { bridge.play(track: track(from: event)) } label: {
        HStack(spacing: 10) {
            ArtworkView(image: loadArtwork(event.artworkFileName), size: 42)
            VStack(alignment: .leading, spacing: 3) {
                Text(event.title).font(DeckStyle.font(12, weight: .medium)).lineLimit(1)
                Text("\(event.artist) · \(event.album)").font(DeckStyle.font(10)).foregroundStyle(DeckStyle.muted).lineLimit(1)
            }
            Spacer()
            Text(event.playedAt.formatted(date: .omitted, time: .shortened)).font(DeckStyle.font(10)).foregroundStyle(DeckStyle.muted)
            Text(time(event.listenedSeconds)).font(DeckStyle.font(10)).foregroundStyle(DeckStyle.muted)
        }.padding(.vertical, 6)
        }.buttonStyle(.plain)
    }
    private func track(from event: PlayEvent) -> MusicTrack {
        MusicTrack(persistentID: event.trackPersistentID, title: event.title, artist: event.artist,
                   album: event.album, albumArtist: event.albumArtist ?? event.artist, duration: event.durationSeconds,
                   bpm: 0, trackNumber: 0, loved: false, artwork: loadArtwork(event.artworkFileName))
    }
    private func ranking(_ position: Int, title: String, subtitle: String? = nil, count: Int) -> some View {
        HStack(spacing: 8) {
            Text("\(position)").font(DeckStyle.font(10)).foregroundStyle(DeckStyle.muted).frame(width: 20, alignment: .leading)
            VStack(alignment: .leading, spacing: 5) {
                Text(title).font(DeckStyle.font(12, weight: .medium)).lineLimit(1)
                if let subtitle { Text(subtitle).font(DeckStyle.font(9)).foregroundStyle(DeckStyle.muted).lineLimit(1) }
                GeometryReader { geo in ZStack(alignment: .leading) { Rectangle().fill(DeckStyle.line).frame(height: 2); Rectangle().fill(accent).frame(width: min(geo.size.width, CGFloat(count) * 8), height: 2) } }
                    .frame(height: 2)
            }
            Spacer(minLength: 2); Text("\(count)").font(DeckStyle.font(10))
        }
    }
    private func emptyCharts(_ title: String, note: String) -> some View {
        VStack(spacing: 8) { Text(title).font(DeckStyle.font(18, weight: .bold)); Text(note).font(DeckStyle.font(11)).foregroundStyle(DeckStyle.muted).multilineTextAlignment(.center) }
            .frame(maxWidth: .infinity, minHeight: 190)
    }
    private func minutes(_ rows: [PlayEvent]) -> Int { Int(rows.reduce(0) { $0 + $1.listenedSeconds } / 60) }
    private func time(_ seconds: Double) -> String { String(format: "%d:%02d", Int(seconds) / 60, Int(seconds) % 60) }
    private func loadArtwork(_ name: String?) -> NSImage? {
        guard let name else { return nil }
        let root = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        return NSImage(contentsOf: root.appendingPathComponent("Deck/Artwork/\(name)"))
    }
}

private extension Calendar {
    func startOfMonth(for date: Date) -> Date {
        let parts = dateComponents([.year, .month], from: date)
        return self.date(from: parts) ?? date
    }
}
