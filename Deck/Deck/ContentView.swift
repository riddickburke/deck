import AppKit
import SwiftUI
import SwiftData

struct ContentView: View {
    @ObservedObject var bridge: MusicBridge
    @Environment(\.modelContext) private var modelContext
    @AppStorage("deck.theme") private var themeName = DeckTheme.golden.rawValue
    @State private var section: DeckSection = .nowPlaying
    @State private var settingsOpen = false
    @State private var helpOpen = false
    @State private var paletteOpen = false
    @State private var commandText = ""
    @State private var libraryTab = 0
    @State private var chartTab = 0
    @State private var selectedDay = Calendar.current.startOfDay(for: .now)
    @State private var queueIndex = 0
    @State private var keyboardMonitor: Any?
    @State private var closeSettingsToken: NSObjectProtocol?
    private var theme: DeckTheme { DeckTheme(rawValue: themeName) ?? .golden }
    private var accent: Color { Color(nsColor: theme.nsAccent) }

    var body: some View {
        VStack(spacing: 0) {
            topBar
            Group {
                switch section {
                case .nowPlaying: NowPlayingView(bridge: bridge, theme: theme)
                case .library: LibraryView(bridge: bridge, theme: theme)
                case .charts: ChartsView(bridge: bridge, theme: theme)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            if section != .nowPlaying { MiniPlayerBar(bridge: bridge, theme: theme) }
        }
        .background(.black).foregroundStyle(.white).font(DeckStyle.mono)
        .overlay { if helpOpen { HelpOverlay(section: section, close: { helpOpen = false }, accent: accent) } }
        .sheet(isPresented: $settingsOpen) { SettingsView(bridge: bridge).frame(minWidth: 680, minHeight: 620).preferredColorScheme(.dark) }
        .overlay(alignment: .center) { if paletteOpen { commandPalette } }
        .onAppear(perform: installKeyboardMonitor)
        .onDisappear(perform: removeKeyboardMonitor)
        .onReceive(NotificationCenter.default.publisher(for: .deckCloseSettings)) { _ in settingsOpen = false }
        .onReceive(NotificationCenter.default.publisher(for: .deckSwitchSection)) { note in
            if let value = note.object as? String { switchSection(value) }
        }
        .onReceive(NotificationCenter.default.publisher(for: .deckShowHelp)) { _ in helpOpen = true }
        .onAppear { bridge.onQualifyingPlay = recordPlay }
    }

    private var topBar: some View {
        HStack(spacing: 0) {
            Button { settingsOpen = true } label: {
                HStack(spacing: 12) {
                    Circle().fill(accent).frame(width: 10, height: 10)
                    Text("deck").font(DeckStyle.font(19, weight: .bold))
                }
                .frame(width: 220, height: 56, alignment: .leading).padding(.leading, 20)
            }
            .buttonStyle(.plain).foregroundStyle(.white).background(DeckStyle.panel)
            Spacer(minLength: 30)
            ForEach(DeckSection.allCases) { item in
                Button { section = item } label: {
                    Image(systemName: item.symbol)
                        .font(.system(size: 20, weight: .semibold))
                        .frame(width: 76, height: 56)
                        .foregroundStyle(section == item ? .black : .white)
                        .background(section == item ? Color.white : DeckStyle.panel)
                        .overlay(Rectangle().stroke(DeckStyle.line, lineWidth: 1))
                }.buttonStyle(.plain)
                    .help(item.rawValue)
            }
            Button { helpOpen = true } label: { Text("?").font(DeckStyle.font(18, weight: .bold)).frame(width: 58, height: 56) }
                .buttonStyle(.plain).foregroundStyle(.white).background(DeckStyle.panel).overlay(Rectangle().stroke(DeckStyle.line, lineWidth: 1)).padding(.leading, 5).padding(.trailing, 18)
        }
        .padding(.top, 8).padding(.bottom, 8)
        .background(.black)
        .overlay(alignment: .bottom) { Rectangle().fill(DeckStyle.line).frame(height: 1) }
    }

    private var commandPalette: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(": command").font(DeckStyle.font(12, weight: .bold)).foregroundStyle(accent)
            TextField("type a command", text: $commandText, onCommit: runCommand)
                .textFieldStyle(.plain).font(DeckStyle.font(14)).padding(10).overlay(Rectangle().stroke(DeckStyle.line, lineWidth: 1))
            Text("now · library · charts · theme <name> · refresh · help").font(DeckStyle.font(10)).foregroundStyle(DeckStyle.muted)
        }
        .padding(16).frame(width: 490).background(DeckStyle.panel).overlay(Rectangle().stroke(accent, lineWidth: 1)).shadow(color: .black.opacity(0.8), radius: 30)
    }

    private func runCommand() {
        let parts = commandText.trimmingCharacters(in: .whitespacesAndNewlines).lowercased().split(separator: " ", maxSplits: 1).map(String.init)
        guard let command = parts.first else { paletteOpen = false; return }
        switch command {
        case "now", "1": section = .nowPlaying
        case "library", "2": section = .library
        case "charts", "3": section = .charts
        case "refresh": Task { await bridge.refreshLibrary() }
        case "help": helpOpen = true
        case "theme":
            if parts.count > 1, let match = DeckTheme.allCases.first(where: { $0.rawValue.localizedCaseInsensitiveContains(parts[1]) }) { themeName = match.rawValue }
            else { cycleTheme(1) }
        default: break
        }
        commandText = ""; paletteOpen = false
    }

    private func installKeyboardMonitor() {
        guard keyboardMonitor == nil else { return }
        keyboardMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { event in
            let isCommand = event.modifierFlags.contains(.command)
            if isCommand, let chars = event.charactersIgnoringModifiers, ["1", "2", "3"].contains(chars) {
                self.switchSection(chars); return nil
            }
            if self.textFieldHasFocus {
                if event.keyCode == 53 { NotificationCenter.default.post(name: .deckBlurSearch, object: nil); return nil }
                return event
            }
            guard let key = event.charactersIgnoringModifiers, !isCommand else { return event }
            if self.helpOpen || self.paletteOpen || self.settingsOpen {
                if key == "?" || key == "escape" || event.keyCode == 53 { self.helpOpen = false; self.paletteOpen = false }
                return event
            }
            switch key {
            case "1", "2", "3": self.switchSection(key)
            case " ": self.bridge.togglePlayback()
            case "[": self.bridge.previous()
            case "]": self.bridge.next()
            case ",": self.bridge.seek(by: -10)
            case ".": self.bridge.seek(by: 10)
            case "0": self.bridge.seek(to: 0)
            case "$": if let duration = self.bridge.state.track?.duration { self.bridge.seek(to: duration) }
            case "+", "=": self.bridge.setVolume(self.bridge.state.volume + 5)
            case "-": self.bridge.setVolume(self.bridge.state.volume - 5)
            case "m": if self.section == .charts { NotificationCenter.default.post(name: .deckSetChartRange, object: "month") } else { self.bridge.toggleMute() }
            case "s": self.bridge.toggleShuffle()
            case "r": self.bridge.cycleRepeat()
            case "f": self.bridge.toggleLove()
            case "?": self.helpOpen = true
            case ":": self.paletteOpen = true
            case "/": self.focusSearch()
            case "q", "\u{1b}": if self.helpOpen { self.helpOpen = false } else if self.paletteOpen { self.paletteOpen = false }
            case "H": if self.section == .library { self.postLibraryTab(-1) } else if self.section == .charts { self.postChartTab(-1) }
            case "L": if self.section == .library { self.postLibraryTab(1) } else if self.section == .charts { self.postChartTab(1) }
            case "h", "l": self.screenHorizontal(key == "l" ? 1 : -1)
            case "j", "k":
                if self.section == .nowPlaying, !self.bridge.queue.isEmpty { self.bridge.selectedQueueIndex = min(max(0, self.bridge.selectedQueueIndex + (key == "j" ? 1 : -1)), self.bridge.queue.count - 1) }
                else if self.section == .library { NotificationCenter.default.post(name: .deckLibraryMoveSelection, object: key == "j" ? 1 : -1) }
            case "t": if self.section == .charts { self.selectedDay = Calendar.current.startOfDay(for: .now) } else { self.cycleTheme(1) }
            case "w": if self.section == .charts { NotificationCenter.default.post(name: .deckSetChartRange, object: "week") }
            case "y": if self.section == .charts { NotificationCenter.default.post(name: .deckSetChartRange, object: "year") }
            case "c": if self.section == .nowPlaying { NotificationCenter.default.post(name: .deckCycleReadout, object: nil) }
            case "v": if self.section == .nowPlaying { NotificationCenter.default.post(name: .deckCycleVisualizer, object: 1) }
            case "T": if self.section == .nowPlaying { self.cycleTheme(-1) }
            case "F": if self.section == .nowPlaying { NotificationCenter.default.post(name: .deckToggleTheater, object: nil) }
            case "a": if self.section == .library { NotificationCenter.default.post(name: .deckLibraryQueueSelection, object: false) } else if self.section == .charts { NotificationCenter.default.post(name: .deckSetChartRange, object: "all") }
            case "A": if self.section == .library { NotificationCenter.default.post(name: .deckLibraryQueueSelection, object: true) }
            case "G": if self.section == .library { NotificationCenter.default.post(name: .deckLibraryMoveSelection, object: Int.max) }
            case "\r": if self.section == .library { NotificationCenter.default.post(name: .deckLibraryActivate, object: nil) }
            default:
                if event.keyCode == 53 { if self.helpOpen { self.helpOpen = false } else if self.paletteOpen { self.paletteOpen = false } }
            }
            return nil
        }
    }

    private var textFieldHasFocus: Bool {
        guard let responder = NSApp.keyWindow?.firstResponder else { return false }
        return responder is NSTextView || responder is NSTextField || responder is NSSearchField
    }
    private func removeKeyboardMonitor() { if let keyboardMonitor { NSEvent.removeMonitor(keyboardMonitor); self.keyboardMonitor = nil } }
    private func switchSection(_ value: String) { section = value == "1" ? .nowPlaying : value == "2" ? .library : .charts }
    private func cycleTheme(_ step: Int) {
        let themes = DeckTheme.allCases
        let current = themes.firstIndex(where: { $0.rawValue == themeName }) ?? 0
        themeName = themes[(current + step + themes.count) % themes.count].rawValue
    }
    private func screenHorizontal(_ step: Int) {
        if section == .nowPlaying { bridge.selectedQueueIndex = min(max(0, bridge.selectedQueueIndex + step), max(0, bridge.queue.count - 1)) }
        else if section == .library { postLibraryTab(step) }
        else { postChartDay(step) }
    }
    private func postLibraryTab(_ step: Int) { NotificationCenter.default.post(name: .deckLibraryTabMove, object: step) }
    private func postChartTab(_ step: Int) { NotificationCenter.default.post(name: .deckChartTabMove, object: step) }
    private func postChartDay(_ step: Int) { NotificationCenter.default.post(name: .deckChartDayMove, object: step) }
    private func focusSearch() { NotificationCenter.default.post(name: .deckFocusSearch, object: nil) }

    private func recordPlay(_ track: MusicTrack, _ seconds: Double, _ completed: Bool) {
        let artworkName = saveArtwork(track)
        let event = PlayEvent(track: track, listenedSeconds: seconds, completed: completed, artworkFileName: artworkName)
        modelContext.insert(event)
        do {
            try modelContext.save()
            let day = Calendar.current.startOfDay(for: event.playedAt)
            let all = try modelContext.fetch(FetchDescriptor<PlayEvent>()).filter { Calendar.current.isDate($0.playedAt, inSameDayAs: day) }
            let top = Dictionary(grouping: all, by: \.trackPersistentID).values.max { a, b in
                if a.count != b.count { return a.count < b.count }
                return a.reduce(0) { $0 + $1.listenedSeconds } < b.reduce(0) { $0 + $1.listenedSeconds }
            }?.max(by: { $0.playedAt < $1.playedAt })
            let existing = try modelContext.fetch(FetchDescriptor<DaySummary>()).filter { Calendar.current.isDate($0.day, inSameDayAs: day) }
            existing.forEach(modelContext.delete)
            modelContext.insert(DaySummary(day: day, playCount: all.count, listenSeconds: all.reduce(0) { $0 + $1.listenedSeconds }, top: top))
            try modelContext.save()
        } catch { bridge.reportError("Could not save local chart history: \(error.localizedDescription)") }
    }

    private func saveArtwork(_ track: MusicTrack) -> String? {
        guard let image = track.artwork else { return nil }
        let folder = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].appendingPathComponent("Deck/Artwork", isDirectory: true)
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        guard let tiff = image.tiffRepresentation, let bitmap = NSBitmapImageRep(data: tiff),
              let jpg = bitmap.representation(using: .jpeg, properties: [.compressionFactor: 0.82]) else { return nil }
        let filename = "\(track.persistentID).jpg"
        try? jpg.write(to: folder.appendingPathComponent(filename), options: .atomic)
        return filename
    }
}

private struct MiniPlayerBar: View {
    @ObservedObject var bridge: MusicBridge
    let theme: DeckTheme
    @State private var queueOpen = false
    private var accent: Color { Color(nsColor: theme.nsAccent) }

    var body: some View {
        VStack(spacing: 0) {
            GeometryReader { proxy in
                ZStack(alignment: .leading) {
                    Rectangle().fill(DeckStyle.line)
                    Rectangle().fill(accent).frame(width: proxy.size.width * min(1, bridge.state.position / max(1, bridge.state.track?.duration ?? 1)))
                }
            }.frame(height: 2)
            HStack(spacing: 8) {
                miniButton("backward.end.fill", action: bridge.previous, label: "Previous")
                miniButton(bridge.state.isPlaying ? "pause.fill" : "play.fill", action: bridge.togglePlayback, label: "Play or pause", selected: bridge.state.isPlaying)
                miniButton("forward.end.fill", action: bridge.next, label: "Next")
                if let track = bridge.state.track {
                    ArtworkView(image: track.artwork, size: 42).padding(.leading, 10)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(track.title).font(DeckStyle.font(15)).lineLimit(1)
                        Text(track.displayArtist).font(DeckStyle.font(11)).foregroundStyle(DeckStyle.muted).lineLimit(1)
                    }.frame(maxWidth: .infinity, alignment: .leading)
                } else {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Nothing playing").font(DeckStyle.font(14))
                        Text("Start a track in Music").font(DeckStyle.font(11)).foregroundStyle(DeckStyle.muted)
                    }.padding(.leading, 12).frame(maxWidth: .infinity, alignment: .leading)
                }
                Text("\(bridge.state.track?.bpm ?? 120) bpm   key —   bar \(String(format: "%03d", Int(bridge.state.position * Double(max(1, bridge.state.track?.bpm ?? 120)) / 240) + 1))")
                    .font(DeckStyle.font(11)).foregroundStyle(DeckStyle.muted).lineLimit(1)
                Button { queueOpen.toggle() } label: {
                    Image(systemName: "plus").font(.system(size: 21, weight: .medium)).frame(width: 54, height: 50)
                }.buttonStyle(DeckButtonStyle(accent: .white)).padding(.leading, 12)
                    .popover(isPresented: $queueOpen, arrowEdge: .bottom) {
                        VStack(alignment: .leading, spacing: 8) {
                            Text("up next").font(DeckStyle.font(14, weight: .bold))
                            if bridge.queue.isEmpty { Text("Queue is empty").font(DeckStyle.font(12)).foregroundStyle(DeckStyle.muted) }
                            ForEach(Array(bridge.queue.enumerated()), id: \.offset) { index, track in
                                Button { bridge.play(track: track); queueOpen = false } label: {
                                    HStack { Text("\(index + 1)").foregroundStyle(DeckStyle.muted); Text(track.title).lineLimit(1); Spacer(); Text(track.displayArtist).foregroundStyle(DeckStyle.muted).lineLimit(1) }
                                        .font(DeckStyle.font(11)).frame(width: 420, alignment: .leading)
                                }.buttonStyle(.plain)
                            }
                        }.padding(14).frame(minWidth: 460).background(DeckStyle.panel)
                    }
            }
            .padding(.horizontal, 14).padding(.vertical, 8)
            .background(.black)
            .overlay(alignment: .top) { Rectangle().fill(DeckStyle.line).frame(height: 1) }
        }
    }

    private func miniButton(_ icon: String, action: @escaping () -> Void, label: String, selected: Bool = false) -> some View {
        Button(action: action) { Image(systemName: icon).font(.system(size: 15, weight: .semibold)).frame(width: 52, height: 50) }
            .buttonStyle(DeckButtonStyle(accent: .white, filled: selected)).help(label)
    }
}

struct HelpOverlay: View {
    let section: DeckSection
    let close: () -> Void
    let accent: Color
    private var rows: [(String, String)] {
        [("Space", "play / pause"), ("[  ]", "previous / next"), (",  .", "seek −10 / +10s"), ("0  $", "track start / end"), ("+  −", "volume"), ("m", "mute"), ("s  r", "shuffle / repeat"), ("f", "love current track"), ("1  2  3", "now playing / library / charts"), ("?", "help for this screen"), (":", "command palette"), ("q  Esc", "back / close overlay")]
        + (section == .library ? [("H  L", "library tabs"), ("/", "search your library"), ("Enter", "open selection / play track")] : section == .charts ? [("H  L", "charts tabs"), ("w m y a", "top charts range"), ("t", "jump to today")] : [("h  l", "move pane focus"), ("t  T", "next / previous theme"), ("c", "cycle readout")])
    }
    var body: some View {
        VStack(alignment: .leading, spacing: 15) {
            HStack { Text("KEYBOARD MAP · \(section.rawValue.uppercased())").font(DeckStyle.font(13, weight: .bold)).foregroundStyle(accent); Spacer(); Button("close") { close() }.buttonStyle(DeckButtonStyle(accent: accent)) }
            ForEach(rows, id: \.0) { key, action in
                HStack { Text(key).font(DeckStyle.font(12, weight: .bold)).foregroundStyle(.white).frame(width: 90, alignment: .leading); Text(action).font(DeckStyle.font(11)).foregroundStyle(DeckStyle.muted) }
            }
            Text("Text fields capture keys · Cmd+Q quits · q never quits")
                .font(DeckStyle.font(9)).foregroundStyle(DeckStyle.muted).padding(.top, 5)
        }.padding(20).frame(width: 400).background(DeckStyle.panel).overlay(Rectangle().stroke(accent, lineWidth: 1)).shadow(color: .black.opacity(0.8), radius: 25)
    }
}

extension Notification.Name {
    static let deckLibraryTabMove = Notification.Name("deck.libraryTabMove")
    static let deckFocusSearch = Notification.Name("deck.focusSearch")
    static let deckBlurSearch = Notification.Name("deck.blurSearch")
    static let deckLibraryMoveSelection = Notification.Name("deck.libraryMoveSelection")
    static let deckLibraryActivate = Notification.Name("deck.libraryActivate")
    static let deckLibraryQueueSelection = Notification.Name("deck.libraryQueueSelection")
    static let deckChartTabMove = Notification.Name("deck.chartTabMove")
    static let deckChartDayMove = Notification.Name("deck.chartDayMove")
    static let deckSetChartRange = Notification.Name("deck.setChartRange")
    static let deckCycleReadout = Notification.Name("deck.cycleReadout")
    static let deckCycleVisualizer = Notification.Name("deck.cycleVisualizer")
    static let deckToggleTheater = Notification.Name("deck.toggleTheater")
}
