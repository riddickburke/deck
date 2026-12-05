import SwiftUI

/// The three-section shell: Library / Charts / Now Playing.
/// Real views land here next — Codex owns the UI, Muse owns the bridge + charts storage.
struct ContentView: View {
    var body: some View {
        TabView {
            LibraryView()
                .tabItem { Label("Library", systemImage: "music.note.list") }
            ChartsView()
                .tabItem { Label("Charts", systemImage: "chart.bar") }
            NowPlayingView()
                .tabItem { Label("Now Playing", systemImage: "play.circle") }
        }
    }
}

struct LibraryView: View {
    var body: some View {
        Text("Library — you / albums / artists / lists")
    }
}

struct ChartsView: View {
    var body: some View {
        Text("Charts — feed / days / top")
    }
}

struct NowPlayingView: View {
    var body: some View {
        Text("Now Playing — duo view")
    }
}
