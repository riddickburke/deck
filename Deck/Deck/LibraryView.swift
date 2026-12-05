import SwiftUI

struct LibraryView: View {
    @ObservedObject var bridge: MusicBridge
    let theme: DeckTheme
    @State private var tab: LibraryTab = .you
    @State private var query = ""
    @State private var selected: LibrarySelection?
    @State private var selectedIndex = 0
    @FocusState private var searchFocused: Bool
    private var accent: Color { Color(nsColor: theme.nsAccent) }

    var body: some View {
        VStack(spacing: 0) {
            HStack(alignment: .center, spacing: 18) {
                Text("Library").font(DeckStyle.font(34, weight: .bold))
                TextField("Search your library", text: $query)
                    .textFieldStyle(.plain).font(DeckStyle.font(13))
                    .padding(.horizontal, 12).padding(.vertical, 10)
                    .overlay(Rectangle().stroke(DeckStyle.line, lineWidth: 1))
                    .frame(maxWidth: 500)
                    .focused($searchFocused)
                Button { Task { await bridge.refreshLibrary() } } label: { Image(systemName: "arrow.clockwise") }
                    .buttonStyle(DeckButtonStyle(accent: accent)).help("Refresh library")
                Spacer()
                Text("\(bridge.library.tracks.count) TRACKS").font(DeckStyle.font(10)).foregroundStyle(DeckStyle.muted)
            }
            .padding(.horizontal, 22).padding(.vertical, 18)

            HStack(spacing: 0) {
                ForEach(LibraryTab.allCases) { item in
                    Button { tab = item } label: {
                        Text(item.rawValue.lowercased()).font(DeckStyle.font(15, weight: tab == item ? .bold : .regular))
                            .frame(maxWidth: .infinity).padding(.vertical, 13)
                            .foregroundStyle(tab == item ? .white : DeckStyle.secondary)
                            .background(tab == item ? Color.black : DeckStyle.panel)
                            .overlay(Rectangle().stroke(tab == item ? DeckStyle.line : Color.clear, lineWidth: 1))
                            .overlay(alignment: .bottom) { Rectangle().fill(DeckStyle.line).frame(height: 1) }
                    }.buttonStyle(.plain)
                }
            }
            .padding(.horizontal, 18)
            ScrollView {
                Group {
                    switch tab {
                    case .you: youView
                    case .albums: albumsView
                    case .artists: artistsView
                    case .lists: playlistsView
                    }
                }.frame(maxWidth: .infinity, alignment: .leading).padding(22)
            }
        }
        .background(DeckStyle.background).foregroundStyle(.white)
        .sheet(item: $selected) { selection in
            LibraryDetailView(selection: selection, bridge: bridge, theme: theme)
                .frame(minWidth: 580, minHeight: 500).preferredColorScheme(.dark)
        }
        .task { await bridge.refreshLibrary() }
        .onReceive(NotificationCenter.default.publisher(for: .deckLibraryTabMove)) { note in
            guard let step = note.object as? Int, let index = LibraryTab.allCases.firstIndex(of: tab) else { return }
            tab = LibraryTab.allCases[(index + step + LibraryTab.allCases.count) % LibraryTab.allCases.count]
            selectedIndex = 0
        }
        .onReceive(NotificationCenter.default.publisher(for: .deckFocusSearch)) { _ in searchFocused = true }
        .onReceive(NotificationCenter.default.publisher(for: .deckBlurSearch)) { _ in searchFocused = false }
        .onReceive(NotificationCenter.default.publisher(for: .deckLibraryMoveSelection)) { note in
            guard let step = note.object as? Int else { return }
            let count = currentSelectionCount
            guard count > 0 else { return }
            selectedIndex = step == Int.max ? count - 1 : min(max(selectedIndex + step, 0), count - 1)
        }
        .onReceive(NotificationCenter.default.publisher(for: .deckLibraryActivate)) { _ in activateSelection() }
        .onReceive(NotificationCenter.default.publisher(for: .deckLibraryQueueSelection)) { note in
            queueSelection(playNext: (note.object as? Bool) ?? false)
        }
    }

    private var filteredTracks: [MusicTrack] {
        guard !query.isEmpty else { return bridge.library.tracks }
        return bridge.library.tracks.filter { "\($0.title) \($0.artist) \($0.album)".localizedCaseInsensitiveContains(query) }
    }
    private var filteredAlbums: [MusicAlbum] {
        bridge.library.albums.filter { query.isEmpty || "\($0.title) \($0.artist)".localizedCaseInsensitiveContains(query) }
    }
    private var filteredArtists: [MusicArtist] {
        bridge.library.artists.filter { query.isEmpty || $0.name.localizedCaseInsensitiveContains(query) }
    }
    private var filteredPlaylists: [MusicPlaylist] {
        bridge.library.playlists.filter { query.isEmpty || $0.name.localizedCaseInsensitiveContains(query) }
    }
    private var currentSelectionCount: Int {
        switch tab { case .you: bridge.state.track == nil ? 0 : 1; case .albums: filteredAlbums.count; case .artists: filteredArtists.count; case .lists: filteredPlaylists.count }
    }

    private var youView: some View {
        VStack(alignment: .leading, spacing: 28) {
            if let track = bridge.state.track {
                Button { bridge.togglePlayback() } label: {
                    HStack(spacing: 18) {
                        ArtworkView(image: track.artwork, size: 92)
                        VStack(alignment: .leading, spacing: 7) {
                            Text("NOW PLAYING").font(DeckStyle.font(10, weight: .bold)).foregroundStyle(accent)
                            Text(track.title).font(DeckStyle.font(20, weight: .bold))
                            Text("\(track.displayArtist) · \(track.displayAlbum)").font(DeckStyle.font(12)).foregroundStyle(DeckStyle.muted)
                        }
                        Spacer()
                        Image(systemName: bridge.state.isPlaying ? "pause.fill" : "play.fill").font(.system(size: 20)).foregroundStyle(accent)
                    }.padding(14).background(DeckStyle.panel).overlay(Rectangle().stroke(DeckStyle.line, lineWidth: 1))
                }.buttonStyle(.plain)
            }
            if !bridge.library.albums.isEmpty {
                VStack(alignment: .leading, spacing: 12) {
                    SectionHeading(title: "Recently added", trailing: "\(bridge.library.albums.count) albums")
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 140), spacing: 16)], alignment: .leading, spacing: 18) {
                        ForEach(Array(bridge.library.albums.prefix(8).enumerated()), id: \.element.id) { index, album in albumCard(album, selected: tab == .you && index == selectedIndex) }
                    }
                }
            }
            if !bridge.library.playlists.isEmpty {
                VStack(alignment: .leading, spacing: 12) {
                    SectionHeading(title: "Playlists", trailing: "\(bridge.library.playlists.count) lists")
                    ForEach(bridge.library.playlists.prefix(8)) { playlistRow($0) }
                }
            }
            if bridge.library.tracks.isEmpty {
                emptyState(title: "Your library is empty", note: bridge.automationDenied ? "Allow Deck to control Music in System Settings → Privacy & Security → Automation." : "Refresh after your Music library has loaded.")
            }
        }
    }

    private var albumsView: some View {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 180), spacing: 22)], alignment: .leading, spacing: 26) {
            ForEach(Array(filteredAlbums.enumerated()), id: \.element.id) { index, album in albumCard(album, selected: index == selectedIndex) }
        }
        .overlay {
            if bridge.library.albums.isEmpty { emptyState(title: "No albums found", note: "Refresh Music library to load albums.") }
        }
    }

    private var artistsView: some View {
        VStack(alignment: .leading, spacing: 0) {
            ForEach(Array(filteredArtists.enumerated()), id: \.element.id) { index, artist in
                Button { selected = .artist(artist) } label: {
                    HStack(spacing: 14) {
                        ZStack { Circle().fill(DeckStyle.panel); Image(systemName: "person.fill").foregroundStyle(DeckStyle.muted) }
                            .frame(width: 46, height: 46).overlay(Circle().stroke(DeckStyle.line, lineWidth: 1))
                        VStack(alignment: .leading, spacing: 4) {
                            Text(artist.name).font(DeckStyle.font(15, weight: .medium))
                            Text("\(Set(artist.tracks.map(\.album)).count) albums · \(artist.tracks.count) tracks")
                                .font(DeckStyle.font(11)).foregroundStyle(DeckStyle.muted)
                        }
                        Spacer(); Image(systemName: "chevron.right").font(.system(size: 10)).foregroundStyle(DeckStyle.muted)
                    }.padding(.vertical, 9).contentShape(Rectangle()).background(index == selectedIndex ? accent.opacity(0.1) : .clear)
                }.buttonStyle(.plain).overlay(alignment: .bottom) { Rectangle().fill(DeckStyle.line.opacity(0.6)).frame(height: 1) }
            }
        }
        .overlay { if bridge.library.artists.isEmpty { emptyState(title: "No artists found", note: "Refresh Music library to load artists.") } }
    }

    private var playlistsView: some View {
        VStack(alignment: .leading, spacing: 0) {
            ForEach(Array(filteredPlaylists.enumerated()), id: \.element.id) { index, playlist in playlistRow(playlist, selected: index == selectedIndex) }
        }
        .overlay { if bridge.library.playlists.isEmpty { emptyState(title: "No playlists found", note: "Deck shows playlists from your Music library.") } }
    }

    private func albumCard(_ album: MusicAlbum, selected isSelected: Bool = false) -> some View {
        Button { selected = .album(album) } label: {
            VStack(alignment: .leading, spacing: 6) {
                ArtworkView(image: album.artwork, size: 180).frame(maxWidth: .infinity)
                    .overlay(Rectangle().stroke(isSelected ? accent : .clear, lineWidth: 2))
                Text(album.title).font(DeckStyle.font(13, weight: .bold)).lineLimit(2).multilineTextAlignment(.leading)
                Text(album.artist).font(DeckStyle.font(11)).foregroundStyle(DeckStyle.muted).lineLimit(1)
            }.contentShape(Rectangle())
        }.buttonStyle(.plain).help("Open \(album.title)")
    }

    private func playlistRow(_ playlist: MusicPlaylist, selected isSelected: Bool = false) -> some View {
        Button { selected = .playlist(playlist) } label: {
            HStack(spacing: 14) {
                ArtworkView(image: playlist.artwork, size: 54)
                VStack(alignment: .leading, spacing: 5) {
                    Text(playlist.name).font(DeckStyle.font(15, weight: .medium))
                    Text(playlist.tracks.isEmpty ? "PLAYLIST" : "\(playlist.tracks.count) tracks")
                        .font(DeckStyle.font(11)).foregroundStyle(DeckStyle.muted)
                }
                Spacer(); Image(systemName: "chevron.right").foregroundStyle(DeckStyle.muted)
            }.padding(.vertical, 8).contentShape(Rectangle()).background(isSelected ? accent.opacity(0.1) : .clear)
        }.buttonStyle(.plain).overlay(alignment: .bottom) { Rectangle().fill(DeckStyle.line.opacity(0.6)).frame(height: 1) }
    }

    private func emptyState(title: String, note: String) -> some View {
        VStack(spacing: 9) {
            Text(title).font(DeckStyle.font(20, weight: .bold))
            Text(note).font(DeckStyle.font(12)).foregroundStyle(DeckStyle.muted).multilineTextAlignment(.center)
            Button("Refresh library") { Task { await bridge.refreshLibrary() } }.buttonStyle(DeckButtonStyle(accent: accent))
        }.frame(maxWidth: .infinity, minHeight: 220)
    }

    private func activateSelection() {
        switch tab {
        case .you: if let track = bridge.state.track { bridge.play(track: track) }
        case .albums: if filteredAlbums.indices.contains(selectedIndex) { selected = .album(filteredAlbums[selectedIndex]) }
        case .artists: if filteredArtists.indices.contains(selectedIndex) { selected = .artist(filteredArtists[selectedIndex]) }
        case .lists: if filteredPlaylists.indices.contains(selectedIndex) { selected = .playlist(filteredPlaylists[selectedIndex]) }
        }
    }

    private func queueSelection(playNext: Bool) {
        let items: [MusicTrack]
        switch tab {
        case .you: items = bridge.state.track.map { [$0] } ?? []
        case .albums: items = filteredAlbums.indices.contains(selectedIndex) ? filteredAlbums[selectedIndex].tracks : []
        case .artists: items = filteredArtists.indices.contains(selectedIndex) ? filteredArtists[selectedIndex].tracks : []
        case .lists:
            guard filteredPlaylists.indices.contains(selectedIndex) else { return }
            let playlist = filteredPlaylists[selectedIndex]
            Task {
                let loaded = await bridge.loadPlaylist(playlist.name)
                if playNext { loaded.reversed().forEach(bridge.playNext) } else { loaded.forEach(bridge.appendToQueue) }
            }
            return
        }
        if playNext { items.reversed().forEach(bridge.playNext) } else { items.forEach(bridge.appendToQueue) }
    }
}

private enum LibrarySelection: Identifiable {
    case album(MusicAlbum), artist(MusicArtist), playlist(MusicPlaylist)
    var id: String {
        switch self { case .album(let x): "a-\(x.id)"; case .artist(let x): "r-\(x.id)"; case .playlist(let x): "p-\(x.id)" }
    }
}

private struct LibraryDetailView: View {
    let selection: LibrarySelection
    @ObservedObject var bridge: MusicBridge
    let theme: DeckTheme
    @Environment(\.dismiss) private var dismiss
    @State private var tracks: [MusicTrack] = []
    private var title: String {
        switch selection { case .album(let x): x.title; case .artist(let x): x.name; case .playlist(let x): x.name }
    }
    private var baseTracks: [MusicTrack] {
        switch selection { case .album(let x): x.tracks; case .artist(let x): x.tracks; case .playlist(let x): x.tracks }
    }
    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 12) {
                Button { dismiss() } label: { Label("Back", systemImage: "chevron.left") }.buttonStyle(DeckButtonStyle(accent: Color(nsColor: theme.nsAccent)))
                Spacer()
                Button { bridge.replaceQueue(tracks); if let first = tracks.first { bridge.play(track: first) } } label: { Label("Play all", systemImage: "play.fill") }
                    .buttonStyle(DeckButtonStyle(accent: Color(nsColor: theme.nsAccent), filled: true))
            }.padding(16)
            HStack(spacing: 16) {
                if case .album(let album) = selection { ArtworkView(image: album.artwork, size: 110) }
                else { ArtworkView(image: tracks.first?.artwork, size: 110) }
                VStack(alignment: .leading, spacing: 7) {
                    Text(title).font(DeckStyle.font(23, weight: .bold))
                    Text(detailSubtitle).font(DeckStyle.font(12)).foregroundStyle(DeckStyle.muted)
                    Text("\(tracks.count) tracks").font(DeckStyle.font(11)).foregroundStyle(Color(nsColor: theme.nsAccent))
                }
                Spacer()
            }.padding(.horizontal, 18).padding(.bottom, 18)
            ScrollView {
                LazyVStack(spacing: 0) {
                    ForEach(Array(tracks.enumerated()), id: \.element.id) { index, track in
                        Button { bridge.play(track: track) } label: {
                            HStack(spacing: 12) {
                                Text(String(format: "%02d", index + 1)).font(DeckStyle.font(11)).foregroundStyle(DeckStyle.muted).frame(width: 30, alignment: .trailing)
                                VStack(alignment: .leading, spacing: 4) {
                                    Text(track.title).font(DeckStyle.font(13, weight: .medium))
                                    Text(track.displayArtist).font(DeckStyle.font(10)).foregroundStyle(DeckStyle.muted)
                                }
                                Spacer(); Text(String(format: "%d:%02d", Int(track.duration) / 60, Int(track.duration) % 60)).font(DeckStyle.font(11)).foregroundStyle(DeckStyle.muted)
                            }.padding(.horizontal, 18).padding(.vertical, 10).contentShape(Rectangle())
                        }.buttonStyle(.plain).overlay(alignment: .bottom) { Rectangle().fill(DeckStyle.line.opacity(0.55)).frame(height: 1) }
                    }
                }
            }
        }
        .background(DeckStyle.background).foregroundStyle(.white)
        .task {
            switch selection {
            case .playlist(let playlist): tracks = await bridge.loadPlaylist(playlist.name)
            default: tracks = baseTracks
            }
        }
    }
    private var detailSubtitle: String {
        switch selection { case .album(let x): x.artist; case .artist: "ARTIST"; case .playlist: "PLAYLIST" }
    }
}
