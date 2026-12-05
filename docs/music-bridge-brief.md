# Deck — Controlling Apple Music via the Mac Music app (no paid dev account)

Research brief from the Music bridge agent, 2026-12-04. Saved for the build.

## TL;DR — recommended approach

Use **ScriptingBridge for commands + `com.apple.Music.playerInfo` distributed notifications as a change trigger + a short poll timer for position**. This is the exact architecture used by the Atoll/DynamicIsland project's `AppleMusicController` (a real shipping Swift app doing this): it observes `com.apple.Music.playerInfo` via `DistributedNotificationCenter`, then re-fetches full state with one AppleScript call, and sends commands as AppleScript strings (`tell application "Music" to play`). That hybrid is more robust than pure ScriptingBridge, because the `sdp`-generated Swift header is lossy (see §2).

No MusicKit token, no paid account, no App Store needed. The app drives the user's own Music app; Apple Music subscription tracks play exactly as if the user pressed play in Music.

## 1. Connecting to Music.app

- Bundle identifier: **`com.apple.Music`**
- App location: **`/System/Applications/Music.app`** (`/Applications/Music.app` is a firmlink to it)
- ScriptingBridge entry: `SBApplication(bundleIdentifier: "com.apple.Music")` — returns an `SBApplication` conforming to the generated `MusicApplication` protocol.
- Generate the header yourself (always regenerate against the installed macOS — the dictionary changes between releases):
  ```
  sdef /System/Applications/Music.app | sdp -fh --basename Music
  ```
  Import the resulting `Music.h` via an Objective-C bridging header. **Prefer the Obj-C header over the community Swift gist** (gist.github.com/Maqsim/db8950193761e7c0c2bf60c2455e8ba2): the Swift port types nearly every property as `Int` (codegen lossiness) — in the Obj-C header they are correctly `NSString *`, `BOOL`, `NSDate *`, `double`, `NSImage *`, etc.
- Alternative that avoids the header entirely: **`NSAppleScript`** with source strings (`tell application "Music" … end tell`, `executeAndReturnError`). Same TCC consent, less type safety, zero generated code. Good fallback if SB proves flaky (there are reports of SB misbehaving on macOS Tahoe 26).
- Check `music.isRunning` (or `NSWorkspace.shared.runningApplications` for `com.apple.Music`) before calling — sending an event to a non-running Music.app launches it. Offer to launch it on first use rather than surprising the user.
- `currentTrack` is `nil` when the player is stopped; always nil-check.

## 2. Playback control — `MusicApplication` protocol

| Action | Method / property |
|---|---|
| Play | `play()` (also `playOnce(_:)` — "play the current track or the specified track or file") |
| Pause | `pause()` |
| Toggle | `playpause()` |
| Stop | `stop()` |
| Next track | `nextTrack()` |
| Previous track | `previousTrack()` |
| Restart track / prev if at start | `backTrack()` |
| Seek | `setPlayerPosition(_:)` — seconds (`Double`); read via `playerPosition: Double` |
| Fast-forward / rewind | `fastForward()`, `rewind()`, `resume()` (cancel FF/RW and resume) |
| Player state | `playerState: MusicEPlS` — `.stopped` (`kPSS`), `.playing` (`kPSP`), `.paused` (`kPSp`), `.fastForwarding` (`kPSF`), `.rewinding` (`kPSR`) |
| Volume | `soundVolume: Int` 0–100 (get/set), `mute: Bool` (get/set) |
| Current track | `currentTrack: MusicTrack` |
| Current playlist | `currentPlaylist: MusicPlaylist` |

AppleScript equivalents: `tell application "Music" to play / pause / playpause / next track / previous track`, `set player position to 60`.

## 3. Current track — `MusicTrack` properties

All on the `MusicTrack` protocol (`music.currentTrack`):

| Property | Type | Notes |
|---|---|---|
| `name` (via `MusicItem`) | `String` | Title |
| `artist` | `String` | |
| `album` | `String` | |
| `albumArtist` | `String` | |
| `composer` | `String` | |
| `genre` | `String` | |
| `year` | `Int` | |
| `duration` | `Double` | seconds |
| `time` | `String` | length as "MM:SS" |
| `bpm` | `Int` | **tempo in BPM** — this is what feeds golden's beat display; often 0/unset for Apple Music tracks, so Deck must handle missing BPM |
| `trackNumber` / `trackCount` | `Int` | |
| `discNumber` / `discCount` | `Int` | |
| `rating` | `Int` | 0–100 (20 per star); `ratingKind: MusicERtK` (`.user` / `.computed`) |
| `loved` / `disliked` | `Bool` | settable (`setLoved(_:)`) |
| `albumLoved` / `albumDisliked`, `albumRating` | `Bool`/`Int` | |
| `lyrics` | `String` | |
| `cloudStatus` | `MusicEClS` | `.subscription` = Apple Music subscription track, `.matched`, `.purchased`, `.uploaded`, etc. |
| `mediaKind` | `MusicEMdK` | `.song`, `.musicVideo`, `.unknown` |
| `dateAdded` | `Date` | |
| `persistentID` | `String` | hex string, **stable over time — use as Deck's track key** |
| `databaseID` | `Int` | unique ID, shared by the same track in different playlists |
| `location` (on `MusicFileTrack`) | `URL` | local file path, for downloaded/local tracks |
| `kind` | `String` | e.g. "AAC audio file" / "Apple Music AAC audio file" |

## 4. Play counts / history — future import is possible

`MusicTrack` exposes (all read **and** write):

- `playedCount: Int` — number of times played
- `playedDate: Date` — last played
- `skippedCount: Int`, `skippedDate: Date`

So a one-time history import can iterate the library playlist and read `playedCount`/`playedDate` per track, keyed by `persistentID`. Caveats:

- Every property fetch is an Apple Event round-trip; iterating tens of thousands of tracks one-by-one is slow. Bulk-fetch with one event instead: AppleScript `get properties of every track of library playlist 1` (or the SB equivalent) returns everything in a single reply.
- Counts only update for plays through Music.app; plays inside Deck still go through Music.app, so they count automatically.
- No per-play *history log* exists — only the aggregate count + last-played date. Deck's own charts (already decided) remain the source for feed/days/top.

## 5. Playlists

- `music.sources()` → `SBElementArray` of `MusicSource`. Find the library source: `kind == .library` (`MusicESrc.library`).
- `source.userPlaylists()` → all user playlists; `source.libraryPlaylists()` → the Library playlist (all tracks); `source.subscriptionPlaylists()` → Apple Music subscription playlists.
- `MusicPlaylist`: `name`, `tracks()` → `SBElementArray` of `MusicTrack`, `duration`, `specialKind: MusicESpK` (`.none`, `.folder`, `.library`, `.music`, `.purchasedMusic`, `.genius`), `searchFor(_:only:)` — playlist-scoped search (`MusicESrA`: `.albums`, `.artists`, `.names`, `.all`, …).
- `MusicUserPlaylist` adds `fileTracks()`, `URLTracks()`, `sharedTracks()`, `smart`, `shared`, `genius`.
- **Play a playlist by name:** find the playlist in `userPlaylists()` by `name`, then call `playOnce(false)` on it (generic method on `MusicGenericMethods`). AppleScript: `tell application "Music" to play playlist "Favs"`.
- **Play a specific track:** `track.playOnce(false)`, or AppleScript `play track 5 of playlist "Favs"` / `play (first track of playlist "Favs" whose name is "…")`.
- Library-wide: AppleScript `tracks of library playlist 1` = every track in the library. Search: `search library playlist 1 for "query"`.

## 6. Shuffle & repeat

Application-level (affects current playback):

- `shuffleEnabled: Bool` (get/set) — `setShuffleEnabled(_:)`
- `shuffleMode: MusicEShM` (get/set) — `.songs` (`kShS`), `.albums` (`kShA`), `.groupings` (`kShG`)
- `songRepeat: MusicERpt` (get/set) — `.off` (`kRpO`), `.one` (`kRp1`), `.all` (`kAll`)

AppleScript: `shuffle enabled`, `shuffle mode` (songs/albums/groupings), `song repeat` (off/one/all).

## 7. Observing track changes — don't poll for this

- **Notification name: `com.apple.Music.playerInfo`** (iTunes era: `com.apple.iTunes.playerInfo`; renamed when iTunes split in Catalina). Observe via `DistributedNotificationCenter.default().addObserver(..., name: NSNotification.Name("com.apple.Music.playerInfo"), ...)`.
- It fires whenever the player state or current track changes (play/pause/skip/new track/stop). Treat it as a **trigger only** and re-fetch state via SB/AppleScript on receipt — the `userInfo` payload keys are undocumented and changed between iTunes and Music (e.g. the old `Display Line 0` field is gone); iTunes-era keys included `Name`, `Artist`, `Album`, `Player State`, `Total Time`, `Track ID`, `PersistentID`, but don't depend on them.
- Do **not** pass `nil` as the notification name to listen to everything — since Catalina that silently delivers nothing to unprivileged processes.
- **Position needs polling anyway**: the notification doesn't fire continuously. Poll `playerPosition` on a ~0.5–1 s timer while playing (cheap — one property), or extrapolate from last-known position + timestamp like Atoll's `MusicManager.estimatedPlaybackPosition(at:)` and re-sync on each notification. The timer is also what drives Deck's progress bar and bar/step readout.
- Fallback if notifications ever stop arriving: poll `currentTrack.persistentID` + `playerState` on the same timer.

## 8. Artwork

- `track.artworks()` → `SBElementArray` of `MusicArtwork`. Take the first.
- `MusicArtwork.data` — the picture (in the Obj-C header: `NSImage *`); `MusicArtwork.rawData` — `NSData` in original format; `format` — the data format; `downloaded` — whether Music downloaded it.
- AppleScript: `data of artwork 1 of current track` returns TIFF data → `NSImage(data:)`.
- Artwork fetch is the slowest call in the dictionary — cache aggressively, keyed by `persistentID`, and never fetch it on the position-poll timer (only on track change).
- Artwork is exactly what Deck's ASCII visualizer needs: downsample the `NSImage` to a small bitmap, map luminance to a character ramp. (Golden's own visualizer is built on "toaster" by Colin, MIT — a similar ASCII renderer; Deck will need its own or a fresh implementation.)

## 9. Sandbox / entitlements / TCC — the gotchas

**If Deck is NOT sandboxed** (distributed outside the App Store, ad-hoc signed with a free Apple ID — exactly how the old Deck ships):

- No entitlements are strictly required. The first Apple Event triggers a one-time macOS consent dialog ("Deck wants to control Music"), recorded under **System Settings → Privacy & Security → Automation**. User must allow it. If denied, calls fail (see below) and the user re-enables it in that same pane.
- This is the recommended path for Deck v1 — it matches the old Deck's distribution model and avoids sandbox fights with file access, the charts database, etc.

**If Deck IS sandboxed** (Mac App Store, or sandboxed + notarized), the entitlements file must contain:

```xml
<key>com.apple.security.app-sandbox</key><true/>
<key>com.apple.security.automation.apple-events</key><true/>
<key>com.apple.security.scripting-targets</key>
<dict>
  <key>com.apple.Music</key>
  <array>
    <!-- access-group strings as declared in Music.app's .sdef; verify with:
         sdef /System/Applications/Music.app | grep -i access-group -->
    <string>…</string>
  </array>
</dict>
<!-- optional belt-and-braces, used by WolfWave: -->
<key>com.apple.security.temporary-exception.apple-events</key>
<array><string>com.apple.Music</string></array>
```

Plus in `Info.plist` (required in both cases for a proper prompt):

```xml
<key>NSAppleEventsUsageDescription</key>
<string>Deck controls playback in the Music app.</string>
```

And with Hardened Runtime, the **Apple Events exception must be enabled** in Signing & Capabilities.

**Failure modes:** missing entitlement or denied TCC → calls fail *silently* (SB returns `nil`/`0`; `NSAppleScript` returns error **-1743** `errAEEventNotPermitted`, "Not authorized to send Apple events to Music"). Deck must detect this (nil `currentTrack` while Music is running + playing) and show a "grant Automation permission" hint pointing at System Settings, not a crash. Note: SB objects must be released promptly — unreleased `SBApplication` references can delay app quit (~20 s hang reported in the wild).

## 10. How the old Deck handled this (context)

The old Deck repo (now `deck-classic`) never had a Music.app bridge at all:

- **macOS Deck** plays **local files** via `AVAudioEngine`, with its own library indexer, tag reader, and artwork resolver. No AppleScript/ScriptingBridge anywhere.
- **iOS Deck** reads the Apple Music library via the **MediaPlayer framework** (`MPMediaQuery`) — which exists on iOS only. Its README states it "deliberately avoids MusicKit, whose entitlement needs a paid developer account" and "No catalog search. Only what is in your library — searching all of Apple Music needs MusicKit, and MusicKit needs a paid account."
- So the old repo's answer to "no paid account" was *platform-native library access* (MediaPlayer on iOS, local files on macOS). There is **no MediaPlayer equivalent on macOS**, which is why the new Deck needs this new ScriptingBridge layer — it's genuinely new code, not a port. The old repo is still useful as a reference for its theme system, keyboard-driven UI, and now-playing screen.

**Hard limits of this approach (say them plainly in the app):** no Apple Music *catalog* search (library only), no starting Apple Music radio stations (radio tuner playlists exist in the dictionary but station playback isn't scriptable in practice), no offline playback control beyond what Music.app itself does, and Deck can't play anything unless Music.app is running (Deck should auto-launch it).

## 11. Minimal Swift sketch

```swift
import ScriptingBridge
import AppKit

// Generate Music.h with: sdef /System/Applications/Music.app | sdp -fh --basename Music
// and import it through the bridging header, giving you the MusicApplication /
// MusicTrack / MusicPlaylist protocols with proper types.

final class MusicBridge {
    private var music: MusicApplication {
        // SBApplication is toll-free bridged; keep one long-lived instance.
        SBApplication(bundleIdentifier: "com.apple.Music") as! MusicApplication
    }

    var isMusicRunning: Bool {
        NSWorkspace.shared.runningApplications.contains { $0.bundleIdentifier == "com.apple.Music" }
    }

    struct NowPlaying {
        let persistentID: String
        let title, artist, album, albumArtist, genre: String
        let duration: TimeInterval
        let bpm: Int
        let loved: Bool
        let year: Int
        let isPlaying: Bool
    }

    /// Current track + state. Returns nil when stopped / nothing playing.
    func nowPlaying() -> NowPlaying? {
        guard isMusicRunning, let track = music.currentTrack else { return nil }
        return NowPlaying(
            persistentID: track.persistentID ?? "",
            title: track.name ?? "", artist: track.artist ?? "",
            album: track.album ?? "", albumArtist: track.albumArtist ?? "",
            genre: track.genre ?? "",
            duration: track.duration,
            bpm: track.bpm, loved: track.loved,
            year: track.year,
            isPlaying: music.playerState == .playing
        )
    }

    /// Artwork for the current track, cached by persistentID by the caller.
    func artwork(for track: MusicTrack) -> NSImage? {
        guard let artworks = track.artworks() as? [MusicArtwork],
              let art = artworks.first else { return nil }
        if let data = art.rawData as? Data { return NSImage(data: data) }
        return art.data as? NSImage
    }

    // MARK: - Transport
    func play()  { music.play() }
    func pause() { music.pause() }
    func togglePlayPause() { music.playpause() }
    func next()     { music.nextTrack() }
    func previous() { music.previousTrack() }
    func seek(to seconds: Double) { music.setPlayerPosition(seconds) }
    var position: Double { music.playerPosition }

    // MARK: - Play a playlist by name (e.g. "Favs")
    func playPlaylist(named name: String) {
        guard let sources = music.sources() as? [MusicSource] else { return }
        guard let library = sources.first(where: { $0.kind == .library }),
              let playlists = library.userPlaylists() as? [MusicPlaylist],
              let playlist = playlists.first(where: { $0.name == name }) else { return }
        playlist.playOnce(false)
    }

    // MARK: - Track-change observation (trigger only; re-fetch state on fire)
    func startObserving(onChange: @escaping () -> Void) {
        DistributedNotificationCenter.default().addObserver(
            forName: NSNotification.Name("com.apple.Music.playerInfo"),
            object: nil, queue: .main) { _ in onChange() }
    }
}
```

AppleScript equivalents (for the `NSAppleScript` fallback or one-off commands):

```applescript
tell application "Music"
    if player state is playing then pause
    next track
    set player position to 60
    play playlist "Favs"
    set t to current track
    return {name of t, artist of t, album of t, duration of t, played count of t, persistent ID of t}
end tell
```

## Sources

- Generated Music.app ScriptingBridge header (Swift port): https://gist.github.com/Maqsim/db8950193761e7c0c2bf60c2455e8ba2
- `com.apple.Music.playerInfo` discovery: https://dev.to/technocoder/finding-distributed-notifications-on-macos-catalina-c9p
- Proven Swift architecture (notification trigger + AppleScript fetch + AppleScript commands): https://deepwiki.com/Ebullioscopic/Atoll/4.1-musicmanager-and-media-controllers
- Track properties / played count / played date: https://raw.githubusercontent.com/xdtimdx/awesome-openclaw-skills2/refs/heads/main/skills/apple-music-2/SKILL.md
- Sandbox entitlements incl. `scripting-targets` + `temporary-exception.apple-events`: https://wolfwave.mrdemonwolf.dev/docs/security/ and https://deepwiki.com/hhas/Swift-AppleScriptObjC/3.2-security-and-permissions
- Old Deck repo approach (MediaPlayer on iOS, local files on macOS, no MusicKit by design): https://github.com/riddickburke/deck (now renamed `deck-classic`)
