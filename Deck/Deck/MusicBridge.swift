import AppKit
import Combine
import Foundation

@MainActor
final class MusicBridge: ObservableObject {
    private struct AppleScriptResult: Sendable {
        let text: String?
        let data: Data?
        let errorNumber: Int?
        let errorMessage: String?
    }
    @Published private(set) var state = MusicState()
    @Published private(set) var library = LibrarySnapshot()
    @Published private(set) var isConnected = false
    @Published private(set) var automationDenied = false
    @Published private(set) var lastError: String?
    @Published private(set) var queue: [MusicTrack] = []
    @Published var selectedQueueIndex = 0

    var onQualifyingPlay: ((MusicTrack, Double, Bool) -> Void)?
    private var pollTimer: Timer?
    private var notificationToken: NSObjectProtocol?
    private var listenedSeconds: Double = 0
    private var observedTrackID: String?
    private var lastPosition: Double = 0
    private var lastPoll = Date()
    private var artCache: [String: NSImage] = [:]
    private var libraryLoaded = false
    private let separator = "¦"

    init() {
        guard ProcessInfo.processInfo.environment["XCODE_RUNNING_FOR_PREVIEWS"] == nil else { return }
        notificationToken = DistributedNotificationCenter.default().addObserver(
            forName: NSNotification.Name("com.apple.Music.playerInfo"), object: nil, queue: .main
        ) { [weak self] _ in
            Task { @MainActor in await self?.refreshTrack() }
        }
        NotificationCenter.default.addObserver(self, selector: #selector(appWillTerminate), name: NSApplication.willTerminateNotification, object: nil)
        startMusicIfNeeded()
        Task { await refreshTrack(); await refreshLibrary() }
        pollTimer = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in
            Task { @MainActor in await self?.pollPlayback() }
        }
    }

    deinit {
        if let notificationToken { DistributedNotificationCenter.default().removeObserver(notificationToken) }
        NotificationCenter.default.removeObserver(self)
    }

    private func startMusicIfNeeded() {
        guard !NSWorkspace.shared.runningApplications.contains(where: { $0.bundleIdentifier == "com.apple.Music" }),
              let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: "com.apple.Music") else { return }
        NSWorkspace.shared.openApplication(at: url, configuration: NSWorkspace.OpenConfiguration()) { _, _ in }
    }

    private nonisolated static func runAppleScript(_ source: String) -> AppleScriptResult {
        var info: NSDictionary?
        let result = NSAppleScript(source: source)?.executeAndReturnError(&info)
        if let info {
            let number = (info[NSAppleScript.errorNumber] as? NSNumber)?.intValue
            let message = info[NSAppleScript.errorMessage] as? String ?? "Music did not respond."
            return AppleScriptResult(text: nil, data: nil, errorNumber: number, errorMessage: message)
        }
        return AppleScriptResult(text: result?.stringValue, data: result?.data, errorNumber: nil, errorMessage: nil)
    }

    private func execute(_ source: String) async -> AppleScriptResult {
        let result = await Task.detached(priority: .userInitiated) { Self.runAppleScript(source) }.value
        if let message = result.errorMessage {
            if result.errorNumber == -1743 {
                automationDenied = true
                lastError = "Allow Deck to control Music in System Settings → Privacy & Security → Automation."
            } else { lastError = message }
            isConnected = false
        } else {
            lastError = nil
            isConnected = true
            automationDenied = false
        }
        return result
    }

    func reportError(_ message: String) { lastError = message }

    private func escaped(_ text: String) -> String {
        text.replacingOccurrences(of: "\\", with: "\\\\").replacingOccurrences(of: "\"", with: "\\\"")
    }

    private var currentTrackScript: String {
        """
        tell application "Music"
            if player state is stopped then return ""
            try
                set t to current track
                set tid to persistent ID of t
                set nm to name of t
                if nm is missing value then set nm to ""
                set ar to artist of t
                if ar is missing value then set ar to ""
                set al to album of t
                if al is missing value then set al to ""
                set aa to album artist of t
                if aa is missing value then set aa to ""
                set dur to duration of t
                if dur is missing value then set dur to 0
                set tempo to bpm of t
                if tempo is missing value then set tempo to 0
                set tr to track number of t
                if tr is missing value then set tr to 0
                set lov to loved of t
                if lov is missing value then set lov to false
                return (tid as text) & "¦" & nm & "¦" & ar & "¦" & al & "¦" & aa & "¦" & (dur as text) & "¦" & (tempo as text) & "¦" & (tr as text) & "¦" & (lov as text)
            on error
                return ""
            end try
        end tell
        """
    }

    private func parseTrack(_ line: String, image: NSImage? = nil) -> MusicTrack? {
        let c = line.components(separatedBy: separator)
        guard c.count >= 9 else { return nil }
        return MusicTrack(persistentID: c[0], title: c[1], artist: c[2], album: c[3], albumArtist: c[4],
                          duration: Double(c[5]) ?? 0, bpm: Int(c[6]) ?? 0, trackNumber: Int(c[7]) ?? 0,
                          loved: c[8].lowercased() == "true", artwork: image)
    }

    func refreshTrack() async {
        let result = await execute(currentTrackScript)
        let text = result.text ?? ""
        guard !text.isEmpty, let track = parseTrack(text) else {
            state.track = nil
            if state.isPlaying { flushPlay(completed: false) }
            state.isPlaying = false
            return
        }
        if observedTrackID != track.persistentID {
            if observedTrackID != nil { flushPlay(completed: false) }
            observedTrackID = track.persistentID
            listenedSeconds = 0
            let image = await fetchArtwork(trackID: track.persistentID)
            let updated = MusicTrack(persistentID: track.persistentID, title: track.title, artist: track.artist,
                                     album: track.album, albumArtist: track.albumArtist, duration: track.duration,
                                     bpm: track.bpm, trackNumber: track.trackNumber, loved: track.loved, artwork: image)
            state.track = updated
            if !library.tracks.isEmpty { library.tracks = library.tracks.map { $0.persistentID == updated.persistentID ? updated : $0 } }
        } else {
            state.track = MusicTrack(persistentID: track.persistentID, title: track.title, artist: track.artist,
                                     album: track.album, albumArtist: track.albumArtist, duration: track.duration,
                                     bpm: track.bpm, trackNumber: track.trackNumber, loved: track.loved, artwork: artCache[track.persistentID])
        }
        await pollPlayback()
    }

    private func fetchArtwork(trackID: String) async -> NSImage? {
        if let cached = artCache[trackID] { return cached }
        let result = await execute("tell application \"Music\" to get data of artwork 1 of current track")
        guard let data = result.data, let image = NSImage(data: data) else { return nil }
        artCache[trackID] = image
        return image
    }

    private func pollPlayback() async {
        let script = "tell application \"Music\" to return (player state as text) & \"¦\" & (player position as text) & \"¦\" & (persistent ID of current track as text) & \"¦\" & (sound volume as text) & \"¦\" & (mute as text) & \"¦\" & (shuffle enabled as text) & \"¦\" & (song repeat as text)"
        let result = await execute(script)
        let values = (result.text ?? "").components(separatedBy: separator)
        guard values.count >= 7 else { lastPoll = .now; return }
        let position = Double(values[1]) ?? 0
        let playing = values[0].lowercased().contains("playing")
        let pid = values[2]
        let now = Date()
        let elapsed = min(max(now.timeIntervalSince(lastPoll), 0), 2.5)
        if pid != observedTrackID { await refreshTrack() }
        if state.track != nil, playing, pid == observedTrackID { listenedSeconds += elapsed }
        if let track = state.track, track.duration > 0, position >= track.duration - 2, playing {
            flushPlay(completed: true)
            listenedSeconds = 0
            if state.repeatMode == "one" { observedTrackID = track.persistentID }
        } else if state.track != nil, state.repeatMode == "one", lastPosition > 10, position < 3 {
            flushPlay(completed: false); listenedSeconds = 0
        }
        state.position = position
        state.isPlaying = playing
        state.volume = Int(values[3]) ?? state.volume
        state.muted = values[4].lowercased() == "true"
        state.shuffle = values[5].lowercased() == "true"
        state.repeatMode = values[6].lowercased().replacingOccurrences(of: "k", with: "")
        if state.repeatMode.contains("one") { state.repeatMode = "one" }
        else if state.repeatMode.contains("all") { state.repeatMode = "all" }
        else { state.repeatMode = "off" }
        lastPosition = position
        lastPoll = now
    }

    private func flushPlay(completed: Bool) {
        guard let track = state.track, listenedSeconds >= 30 || completed else { return }
        onQualifyingPlay?(track, listenedSeconds, completed)
        listenedSeconds = 0
    }

    @objc private func appWillTerminate() { flushPlay(completed: false) }

    func refreshLibrary() async {
        guard !libraryLoaded else { return }
        libraryLoaded = true
        let script = """
        tell application "Music"
            set resultText to ""
            repeat with t in (get tracks of library playlist 1)
                try
                    set tid to persistent ID of t
                    set nm to name of t
                    if nm is missing value then set nm to ""
                    set ar to artist of t
                    if ar is missing value then set ar to ""
                    set al to album of t
                    if al is missing value then set al to ""
                    set aa to album artist of t
                    if aa is missing value then set aa to ""
                    set dur to duration of t
                    if dur is missing value then set dur to 0
                    set tempo to bpm of t
                    if tempo is missing value then set tempo to 0
                    set tr to track number of t
                    if tr is missing value then set tr to 0
                    set lov to loved of t
                    if lov is missing value then set lov to false
                    set resultText to resultText & (tid as text) & "¦" & nm & "¦" & ar & "¦" & al & "¦" & aa & "¦" & (dur as text) & "¦" & (tempo as text) & "¦" & (tr as text) & "¦" & (lov as text) & linefeed
                end try
            end repeat
            return resultText
        end tell
        """
        let result = await execute(script)
        let lines = (result.text ?? "").components(separatedBy: .newlines).filter { !$0.isEmpty }
        library.tracks = lines.compactMap { parseTrack($0, image: artCache[$0.components(separatedBy: separator).first ?? ""]) }

        let playlistScript = """
        tell application "Music"
            set resultText to ""
            repeat with p in (get user playlists)
                try
                    set pn to name of p
                    if pn is missing value then set pn to ""
                    set resultText to resultText & pn & linefeed
                end try
            end repeat
            return resultText
        end tell
        """
        let playlistResult = await execute(playlistScript)
        let names = (playlistResult.text ?? "").components(separatedBy: .newlines).filter { !$0.isEmpty }
        library.playlists = names.map { MusicPlaylist(name: $0, tracks: []) }
    }

    func loadPlaylist(_ name: String) async -> [MusicTrack] {
        let safe = escaped(name)
        let script = """
        tell application "Music"
            set resultText to ""
            repeat with t in (get tracks of user playlist "\(safe)")
                try
                    set tid to persistent ID of t
                    set nm to name of t
                    if nm is missing value then set nm to ""
                    set ar to artist of t
                    if ar is missing value then set ar to ""
                    set al to album of t
                    if al is missing value then set al to ""
                    set aa to album artist of t
                    if aa is missing value then set aa to ""
                    set dur to duration of t
                    if dur is missing value then set dur to 0
                    set tempo to bpm of t
                    if tempo is missing value then set tempo to 0
                    set tr to track number of t
                    if tr is missing value then set tr to 0
                    set lov to loved of t
                    if lov is missing value then set lov to false
                    set resultText to resultText & (tid as text) & "¦" & nm & "¦" & ar & "¦" & al & "¦" & aa & "¦" & (dur as text) & "¦" & (tempo as text) & "¦" & (tr as text) & "¦" & (lov as text) & linefeed
                end try
            end repeat
            return resultText
        end tell
        """
        let result = await execute(script)
        return (result.text ?? "").components(separatedBy: .newlines).filter { !$0.isEmpty }.compactMap { parseTrack($0) }
    }

    func play() { Task { _ = await execute("tell application \"Music\" to play") } }
    func pause() { Task { _ = await execute("tell application \"Music\" to pause") } }
    func togglePlayback() { Task { _ = await execute("tell application \"Music\" to playpause") } }
    func next() {
        if !queue.isEmpty, selectedQueueIndex < queue.count - 1 {
            selectedQueueIndex += 1; play(track: queue[selectedQueueIndex])
        } else { Task { _ = await execute("tell application \"Music\" to next track") } }
    }
    func previous() { Task { _ = await execute("tell application \"Music\" to previous track") } }
    func seek(by seconds: Double) { seek(to: max(0, state.position + seconds)) }
    func seek(to seconds: Double) { Task { _ = await execute("tell application \"Music\" to set player position to \(max(0, seconds))") } }
    func setVolume(_ value: Int) { Task { _ = await execute("tell application \"Music\" to set sound volume to \(min(100, max(0, value)))") } }
    func toggleMute() { Task { _ = await execute("tell application \"Music\" to set mute to not mute") } }
    func toggleShuffle() { Task { _ = await execute("tell application \"Music\" to set shuffle enabled to not shuffle enabled") } }
    func cycleRepeat() {
        let next: String = state.repeatMode == "off" ? "all" : state.repeatMode == "all" ? "one" : "off"
        let value = next == "one" ? "one" : next == "all" ? "all" : "off"
        Task { _ = await execute("tell application \"Music\" to set song repeat to \(value)") }
    }
    func toggleLove() {
        guard let track = state.track else { return }
        let value = track.loved ? "false" : "true"
        Task { _ = await execute("tell application \"Music\" to set loved of current track to \(value)") }
        Task { await refreshTrack() }
    }
    func play(track: MusicTrack) {
        let source = "tell application \"Music\" to play (first track of library playlist 1 whose persistent ID is \"\(escaped(track.persistentID))\")"
        Task { _ = await execute(source) }
    }
    func play(playlist: String) {
        let source = "tell application \"Music\" to play playlist \"\(escaped(playlist))\""
        Task { _ = await execute(source) }
    }
    func appendToQueue(_ track: MusicTrack) { queue.append(track) }
    func playNext(_ track: MusicTrack) { queue.insert(track, at: min(selectedQueueIndex + 1, queue.count)) }
    func replaceQueue(_ tracks: [MusicTrack]) { queue = tracks; selectedQueueIndex = 0 }
}
