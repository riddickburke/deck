# Deck

Deck is a keyboard-first macOS front end for the Music app. Music remains the audio player; Deck controls it with Apple Events. The interface uses a terminal-inspired palette and a wide Now Playing layout based on the supplied golden references.

## Build and run

Open `Deck/Deck.xcodeproj` in Xcode 27 or later and run the `Deck` scheme on **My Mac**. The project targets macOS only. On first use, macOS asks whether Deck may control Music. If access is denied, allow it under **System Settings → Privacy & Security → Automation**.

JetBrains Mono is used when installed; the system monospaced font is the fallback.

## Features

- **Now Playing:** a wide album-art record over a slowly moving track-metadata field inspired by Toaster's live code visuals, a tempo-driven 16-step grid, seek/volume controls, transport, and queue strip. The moving text uses real track metadata; Deck does not claim to analyze the audio or generate playable code.
- **Library:** You, Albums, Artists, and Lists views with library search and album/playlist track details.
- **Charts:** a local feed, 12-month listening heatmap and calendar, and week/month/year/all top artists, albums, and songs.
- **Themes:** golden, gruvbox, dracula, nord, catppuccin mocha, rosé pine, solarized dark, Tokyo Night, Night Owl, One Dark, and CRT colors.
- **Keyboard:** Space play/pause, brackets for previous/next, comma/period to seek, `1`/`2`/`3` to switch sections, `:` for commands, and `?` for help. Text fields keep key input for typing.
- **Compact player:** the Library and Charts keep a square-button mini player and queue access fixed at the bottom, following the supplied golden screens.

Charts start empty and are stored locally with SwiftData. A listen counts after 30 seconds of actual playback or on completion; pauses and seeks do not add listening time. There is no history import, Apple Music catalog search, or radio feature in v1.

## Music integration

The bridge uses `NSAppleScript`, `com.apple.Music.playerInfo` notifications, and a one-second player-state/position poll. Track artwork is fetched only when the current track changes. Music does the audio playback; Deck does not stream or decode music.

See [`docs/music-bridge-brief.md`](docs/music-bridge-brief.md) and [`docs/deck-design-charts-keybindings.md`](docs/deck-design-charts-keybindings.md) for design decisions and edge cases.
