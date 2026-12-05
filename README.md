# Deck

A golden-inspired Apple Music client for Mac.

Music comes from Apple Music through the Mac Music app (ScriptingBridge / AppleScript) — no paid Apple Developer account, so no MusicKit. Charts are tracked in Deck's own storage (SwiftData), starting empty on first use. Keyboard-first with vim bindings throughout.

## Architecture

- `Deck/` — SwiftUI app. `DeckApp.swift` is the entry point, `ContentView.swift` is the three-section shell (Library / Charts / Now Playing).
- Music bridge: ScriptingBridge to `com.apple.Music` for playback control, current track, artwork, and playlists; `com.apple.Music.playerInfo` notifications for track changes. See `docs/music-bridge-brief.md`.
- Charts: SwiftData `PlayEvent` plus a derived `DaySummary` cache. See `docs/deck-design-charts-keybindings.md` for the data model and the vim keybinding map.

## Build

Open `Deck/Deck.xcodeproj` in Xcode and build for My Mac. Ad-hoc signed, not sandboxed (the Music bridge needs Apple Events access — allow it on first launch under System Settings → Privacy & Security → Automation).
