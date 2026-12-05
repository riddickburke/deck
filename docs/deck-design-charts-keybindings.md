# Deck — Design: Charts Storage & Vim Keybindings

**Status:** design only, no code yet. **Decisions baked in:** SwiftUI macOS app in Xcode; music from Apple Music via the Mac Music app (ScriptingBridge/AppleScript — no paid dev account, so no MusicKit); charts tracked in the app's own storage; no history import; name is Deck; design language follows golden (itsgolden.app), especially the iPhone Duo hero layout (wide now-playing: ASCII vinyl left, ID card + beat grid right, queue strip + transport along the bottom).

---

## Part 1 — Charts data model + storage

### Principles

- **One source of truth:** a single `PlayEvent` row per qualifying listen. Everything on every charts screen is derived from it.
- **Denormalize the snapshot:** title / artist / album are copied into the event at record time, so charts keep working if a track is later removed from the library, renamed, or the Music app isn't running.
- **Stable identity:** the Music app's track persistent ID is the join key (for artwork lookup and for grouping the same song across renames).
- **Local only:** SwiftData store on disk, no network, no iCloud sync in v1.
- **Derived cache, not a second truth:** `DaySummary` is a cache for the heatmap/calendar. It can always be rebuilt from `PlayEvent`s.

### Entities

#### `PlayEvent` — one row per qualifying listen

| Field | Type | Notes |
|---|---|---|
| `id` | UUID | Primary key |
| `trackPersistentID` | String (indexed) | Music app persistent ID; stable across launches |
| `title` | String | Snapshot at play time |
| `artist` | String | Snapshot at play time |
| `album` | String | Snapshot at play time |
| `albumArtist` | String? | Album grouping key is (album, albumArtist) |
| `genre` | String? | Optional; enables genre rows later |
| `durationSeconds` | Double | Track length |
| `playedAt` | Date (indexed) | Moment the play *qualified* (see recording rule) |
| `listenedSeconds` | Double | Actual time listened (pauses/seeks excluded) |
| `completed` | Bool | Played to the end (position ≥ duration − 2s) |
| `sourceKind` | String | `playlist` / `album` / `artist` / `queue` / `search` |
| `sourceName` | String? | e.g. `"Favs"`, `"Skewl"` — nil for plain queue/library plays |
| `artworkFileName` | String? | Cached 200px JPEG in `Application Support/Deck/Artwork/<persistentID>.jpg`; nil if no art |

Artwork is cached **once, at record time** (grab it from the Music app while the track is playing). Charts screens never ask the Music app for art at render time — they read the cached thumbnail or show a placeholder.

#### `DaySummary` — derived per-day cache (one row per day)

| Field | Type | Notes |
|---|---|---|
| `day` | Date (`@Attribute(.unique)`, start of day) | The day this row summarizes |
| `playCount` | Int | Qualifying plays that day |
| `listenSeconds` | Double | Total listened time that day |
| `topTrackPersistentID` | String? | Most-played track that day (ties: most listened seconds) |
| `topTrackTitle` / `topArtist` / `topAlbum` | String? | Denormalized, for display without a join |
| `artworkFileName` | String? | Top track's cached art — this is what the month-calendar cell shows |
| `updatedAt` | Date | Last recompute |

**Maintenance:** upsert on every new `PlayEvent` (increment counts, recompute that day's top track only). A full rebuild from `PlayEvent`s is always possible and is the recovery path if the cache ever disagrees.

### Recording rule — when a play counts

Poll the Music app's player state (~1s) and accumulate `listenTime` only while the track is actually playing.

- **On track change, playback stop, or app termination:** if `listenTime >= 30s` **or** the track played to completion (position ≥ duration − 2s), write one `PlayEvent` with `listenedSeconds = listenTime` and `completed` set accordingly.
- **Pause does not reset** `listenTime`. **Seeking does not add** position delta — only wall-clock time spent playing counts.
- **A skip is not a play.** Switching tracks before 30s writes nothing, so skips never pollute the charts.
- **Short tracks** (< 30s) qualify by completing.
- **Repeat-one:** each qualifying pass is its own event.
- **App quit mid-track:** flush pending `listenTime` on termination (best effort; a crash loses that partial play — acceptable).
- **Same track played twice in a row:** two events. Charts count plays, not unique tracks.

### Queries per screen

All aggregation happens in memory (`Dictionary(grouping:by:)`) over a `FetchDescriptor` fetch — SwiftData has no `GROUP BY`. At a single user's scale (thousands of events) this is fast; `DaySummary` keeps the calendar/heatmap reads to one small fetch.

#### Feed (today) — "what did I listen to today, and from where"

- **Fetch:** `playedAt >= startOfDay(today)`, sort `playedAt` descending.
- **Group** in memory by `sourceName` (nil → "Library"), preserving recency order.
- **Per group:** playlist name, song count, total minutes.
- **Per row:** title — artist, time of day, listened mm:ss.
- **Header stats:** N songs · M minutes today.

#### Days — GitHub-style heatmap + month calendar

- **Heatmap:** fetch events from the start of the month 11 months ago; group by day → counts. Fixed intensity buckets (stable across months): `0`, `1`, `2–4`, `5–9`, `10+` plays. Grid layout mirrors golden: columns = weeks, rows = days (Sun–Sat), month labels across the top.
- **Month calendar:** read `DaySummary` rows for the displayed month (one small fetch). Each day cell shows the top track's cached artwork + a play-count badge; empty days show nothing. Tapping/Enter on a day opens that day's feed (same query as Feed, with that date).
- **Header stats** (from `DaySummary`): days with plays · total minutes in the month.

#### Top — week / month / year / all

- **Windows:** week = last 7 days, month = last 30 days, year = last 365 days, all = everything. Predicate on `playedAt >= now − window`.
- **Songs:** group by `trackPersistentID` → count, tie-break by total `listenedSeconds`. Display the denormalized title/artist from the most recent event for that track.
- **Albums:** group by (`album`, `albumArtist`) → count. Display album · artist · plays.
- **Artists:** group by `artist` → count.
- **Header stats:** total minutes · N songs · N artists · N albums in the window.
- **Cap:** show top 50 per list; fetch is bounded by the window, not by a fetch limit.

### SwiftData notes

- `@Model final class PlayEvent` / `DaySummary`; default SwiftData store (Application Support). Schema v1; add a `SchemaMigrationPlan` when v2 changes fields — never a destructive migration.
- Indexes: `playedAt` and `trackPersistentID` on `PlayEvent`; `@Attribute(.unique)` on `DaySummary.day`.
- All queries run from MainActor view models; aggregation in memory.
- No import path in v1 by design — charts start empty and build up from the day Deck is first used. (If an import is ever added, it writes `PlayEvent`s through the same recording path, so charts can't tell the difference.)

### Edge cases

- **Track removed from library:** events keep their denormalized snapshot; artwork stays cached. Nothing breaks.
- **Track renamed:** old events keep the old name; grouping by persistent ID keeps song counts correct.
- **Music app not running:** charts still render fully from the store; only live playback state is unavailable.
- **Time zones / midnight:** `day` is start-of-day in the user's local time zone; Feed uses the same boundary.

---

## Part 2 — Vim keybinding map

### Modes & conflict resolution

- **Normal mode is the default.** Single keys navigate and control playback. There is **no leader key**.
- **Text capture:** any focused text field (search, playlist rename, etc.) captures all keys for typing. `Esc` leaves the field and returns focus to the list; `Enter` confirms. While typing, plain navigation keys are inert — **except `Cmd+1/2/3`**, which always jump sections.
- **`?`** opens a help overlay showing the bindings for the *current* screen (context-sensitive).
- **`q` never quits.** `Cmd-Q` quits; plain `q` (and `Esc`) goes back one level. `Cmd-W`, `Cmd-,` keep their system behavior.
- **Arrow keys mirror `j`/`k`/`h`/`l`** everywhere, for accessibility. They never seek — seeking is `,`/`.` only.
- **Screen-scoped keys:** a few keys mean different things on different screens (`a`, `t` — see conflicts). The help overlay always shows the current screen's meaning, and the screen you're on is always visible, so this is safe.

### Global — every screen, Normal mode

| Key | Action |
|---|---|
| `Space` | Play / pause |
| `[` / `]` | Previous / next track |
| `,` / `.` | Seek −10s / +10s |
| `0` / `$` | Seek to track start / end |
| `+` / `-` (`=` works too) | Volume up / down |
| `m` | Mute toggle |
| `s` | Shuffle toggle |
| `r` | Repeat cycle: off → all → one |
| `f` | Love / unlove current track |
| `1` / `2` / `3` | Go to Library / Charts / Radio (`Cmd+1/2/3` also work, even while typing) |
| `:` | Command palette |
| `?` | Keyboard shortcuts help (current screen) |
| `q` / `Esc` | Back / close detail or overlay |

### Library — tabs: you / albums / artists / lists

| Key | Action |
|---|---|
| `j` / `k` | Move selection down / up (in grids: down/up one row) |
| `h` / `l` | Move selection left / right in grids; in vertical lists, `l` opens the selection |
| `H` / `L` | Previous / next tab (you → albums → artists → lists) |
| `Enter` / `o` | Open album / artist / playlist detail; on a song row, play it |
| `a` | Add selection to queue (append) |
| `A` | Play selection next |
| `gg` / `G` | First / last item |
| `Ctrl-d` / `Ctrl-u` | Half-page down / up |
| `Ctrl-f` / `Ctrl-b` | Full page down / up |
| `/` | Search (focuses the search field) |
| `n` / `N` | Next / previous search match (after a search) |

### Charts — tabs: feed / days / top

| Key | Action | Screen |
|---|---|---|
| `H` / `L` | Previous / next tab (feed → days → top) | all |
| `j` / `k` | Move through rows / lists | all |
| `gg` / `G` | First / last row | all |
| `Ctrl-d` / `Ctrl-u` | Half-page down / up | all |
| `/` then `n` / `N` | Search within the view; next / previous match | all |
| `Enter` | Play the selected track | feed, top |
| `o` | Open the selected row's source playlist | feed |
| `h` / `l` | Move day cursor ∓1 day | days (heatmap) |
| `j` / `k` | Move day cursor ∓1 week | days (heatmap) |
| `Enter` | Open the cursor day's plays (that day's feed) | days |
| `t` | Jump cursor to today | days |
| `h` / `l` | Move between the three lists (artists → albums → songs) | top |
| `w` / `m` / `y` / `a` | Range: week / month / year / all | top |

### Now Playing — duo view (ASCII vinyl left, ID card + beat grid right, queue strip bottom)

| Key | Action |
|---|---|
| `h` / `l` | Move focus between panes: vinyl → ID card → queue → vinyl (never seek — seek is `,`/`.`) |
| `j` / `k` | In the queue pane: move through the queue; elsewhere: no-op |
| `Enter` | Play the focused queue row |
| `v` / `V` | Next / previous visualizer preset (era + stage + around combo) |
| `c` | Cycle the readout under the stage: code → beat → track → album → artist |
| `t` / `T` | Next / previous theme |
| `F` | Theater mode (hide chrome, just the duo view) |
| `Space`, `[`/`]`, `,`/`.`, `0`/`$`, `+`/`-`, `m`, `s`, `r`, `f` | Global player controls (as above) |
| `1` / `2` / `3` | Jump to Library / Charts / Radio |
| `q` / `Esc` | Back to the previous screen |

### Player bar — persistent, all screens

The bar is **not a focusable list** — `j`/`k` never move "into" it, because it is always visible and needs no navigation. It is driven entirely by the global keys: `Space` play/pause, `[`/`]` prev/next, `,`/`.` and `0`/`$` seek, `+`/`-` volume, `m` mute, `s` shuffle, `r` repeat, `f` love. Its buttons remain clickable with the mouse as normal.

### Known conflicts & how they're resolved

1. **Search vs. navigation:** modal. Keys type text only while a field is focused; `Esc` exits back to Normal mode; `n`/`N` work after exiting. `Cmd+1/2/3` work even while typing.
2. **`a` means two things:** Library = add to queue; Charts → Top = all-time range. Screen-scoped, both shown in the `?` overlay for the screen you're on.
3. **`t` means two things:** Days = jump to today; Now Playing = next theme. Same resolution as above.
4. **`h`/`l` are context-dependent:** grids move, lists open (`l`), tabs switch via `H`/`L`, Now Playing moves pane focus. The `?` overlay always shows the current screen's meaning.
5. **Digits vs. typing:** `1`/`2`/`3` navigate only in Normal mode; inert while typing (use `Cmd+1/2/3` there).
6. **`Space` is always play/pause, never "select."** Selection is `j`/`k` + `Enter` — this avoids the most common vim-in-an-app surprise.
7. **No collisions with macOS:** the map uses plain keys plus `Cmd+digits` only; every `Cmd+letter` shortcut keeps its system/app behavior.
