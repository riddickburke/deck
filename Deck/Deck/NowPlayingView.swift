import SwiftUI

struct NowPlayingView: View {
    @ObservedObject var bridge: MusicBridge
    let theme: DeckTheme
    @State private var theaterMode = false
    @State private var readout = 0
    @State private var visualizerPreset = 0
    private var accent: Color { Color(nsColor: theme.nsAccent) }

    var body: some View {
        VStack(spacing: 0) {
            if !theaterMode { nowPlayingTitle.padding(.horizontal, 28).padding(.top, 18) }
            HStack(spacing: 26) {
                ToasterSceneView(track: bridge.state.track, isPlaying: bridge.state.isPlaying, tint: accent, preset: visualizerPreset)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                VStack(alignment: .leading, spacing: 24) {
                    idCard
                    beatGrid
                    Spacer(minLength: 0)
                    Text("\(["code", "beat", "track", "album", "artist"][readout])  ·  \(["vinyl", "orb", "cuts"][visualizerPreset])")
                        .font(DeckStyle.font(10)).foregroundStyle(DeckStyle.muted)
                }
                .frame(minWidth: 330, idealWidth: 430, maxWidth: 520, maxHeight: .infinity, alignment: .topLeading)
            }
            .padding(.horizontal, 28).padding(.vertical, 20)
            bottomPlayer
        }
        .background(DeckStyle.background)
        .foregroundStyle(.white)
        .frame(minWidth: 850, minHeight: 520)
        .onReceive(NotificationCenter.default.publisher(for: .deckCycleReadout)) { _ in readout = (readout + 1) % 5 }
        .onReceive(NotificationCenter.default.publisher(for: .deckCycleVisualizer)) { note in
            visualizerPreset = (visualizerPreset + ((note.object as? Int) ?? 1) + 3) % 3
        }
        .onReceive(NotificationCenter.default.publisher(for: .deckToggleTheater)) { _ in theaterMode.toggle() }
    }

    private var nowPlayingTitle: some View {
        HStack(alignment: .center, spacing: 18) {
            Text(bridge.state.track?.album ?? "NOW PLAYING")
                .font(DeckStyle.font(15)).foregroundStyle(DeckStyle.muted).lineLimit(1)
            Spacer()
            Text("\(bridge.state.track?.duration ?? 0 > 0 ? String(format: "%02d:%02d", Int(bridge.state.position) / 60, Int(bridge.state.position) % 60) : "--:--")")
                .font(DeckStyle.font(12)).foregroundStyle(DeckStyle.muted)
            Button { theaterMode.toggle() } label: { Image(systemName: theaterMode ? "arrow.down.right.and.arrow.up.left" : "arrow.up.left.and.arrow.down.right") }
                .buttonStyle(DeckButtonStyle(accent: accent))
        }
        .padding(.horizontal, 22).padding(.top, 18)
    }

    private var idCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(bridge.state.track?.displayArtist ?? "MUSIC APP")
                .font(DeckStyle.font(18)).foregroundStyle(DeckStyle.muted).lineLimit(1)
            Text(bridge.state.track?.title ?? "Waiting for Music")
                .font(DeckStyle.font(28, weight: .bold)).lineLimit(2).minimumScaleFactor(0.72)
            HStack(spacing: 10) {
                Text(bridge.state.track?.displayAlbum ?? "Open Music to start playback").lineLimit(1)
                Spacer(minLength: 4)
                Text("\(max(1, bridge.state.track?.bpm ?? 120)) BPM").foregroundStyle(accent)
                Button { bridge.toggleLove() } label: {
                    Image(systemName: bridge.state.track?.loved == true ? "heart.fill" : "heart")
                        .foregroundStyle(bridge.state.track?.loved == true ? accent : DeckStyle.secondary)
                }.buttonStyle(.plain).help("Love current track (f)")
            }.font(DeckStyle.font(11)).foregroundStyle(DeckStyle.muted)
            if bridge.automationDenied {
                Text("Allow Deck to control Music in System Settings → Privacy & Security → Automation.")
                    .font(DeckStyle.font(11)).foregroundStyle(accent).fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(.bottom, 16)
        .overlay(alignment: .bottom) { Rectangle().fill(DeckStyle.line).frame(height: 1) }
    }

    private var beatGrid: some View {
        VStack(alignment: .leading, spacing: 9) {
            HStack {
                Text("beat").font(DeckStyle.font(16, weight: .bold))
                Spacer()
                Text("16 steps · \(max(1, bridge.state.track?.bpm ?? 120)) bpm")
                    .font(DeckStyle.font(10)).foregroundStyle(DeckStyle.muted)
            }
            TimelineView(.periodic(from: .now, by: 0.12)) { _ in
                let bpm = max(1, bridge.state.track?.bpm ?? 120)
                let active = Int(bridge.state.position * Double(bpm) / 60 * 4) % 16
                VStack(spacing: 5) {
                    stepRow("bd", pattern: [0, 4, 8, 12], active: active)
                    stepRow("cp", pattern: [4, 12], active: active)
                    stepRow("hh", pattern: Array(stride(from: 0, to: 16, by: 2)), active: active)
                    stepRow("oh", pattern: [6, 14], active: active)
                }
            }
        }
        .padding(.vertical, 10)
    }

    private func stepRow(_ label: String, pattern: [Int], active: Int) -> some View {
        HStack(spacing: 5) {
            Text(label).font(DeckStyle.font(11, weight: .bold)).foregroundStyle(DeckStyle.muted).frame(width: 30, alignment: .leading)
            ForEach(0..<16, id: \.self) { index in
                Rectangle()
                    .fill(pattern.contains(index) ? (index == active ? accent : Color.white.opacity(0.8)) : Color.white.opacity(index == active ? 0.28 : 0.08))
                    .frame(height: 19)
                    .overlay(Rectangle().stroke(index % 4 == 0 ? Color.white.opacity(0.32) : DeckStyle.line.opacity(0.25), lineWidth: 1))
            }
        }
    }

    private var bottomPlayer: some View {
        VStack(spacing: 8) {
            Rectangle().fill(DeckStyle.line).frame(height: 1)
            HStack(spacing: 8) {
                transportButton("backward.end.fill", action: bridge.previous, label: "Previous")
                transportButton(bridge.state.isPlaying ? "pause.fill" : "play.fill", action: bridge.togglePlayback, label: "Play or pause", filled: true)
                transportButton("forward.end.fill", action: bridge.next, label: "Next")
                if let track = bridge.state.track {
                    ArtworkView(image: track.artwork, size: 38)
                    VStack(alignment: .leading, spacing: 3) {
                        Text(track.title).lineLimit(1).font(DeckStyle.font(12, weight: .medium))
                        Text(track.displayArtist).lineLimit(1).font(DeckStyle.font(10)).foregroundStyle(DeckStyle.muted)
                    }.frame(maxWidth: .infinity, alignment: .leading)
                } else { Spacer() }
                Text("\(stateText)  ·  \(bridge.state.shuffle ? "shuffle" : "linear")")
                    .font(DeckStyle.font(10)).foregroundStyle(DeckStyle.muted)
                transportButton(bridge.state.shuffle ? "shuffle" : "shuffle", action: bridge.toggleShuffle, label: "Shuffle", tint: bridge.state.shuffle ? accent : .white)
                transportButton("repeat", action: bridge.cycleRepeat, label: "Repeat \(bridge.state.repeatMode)", tint: bridge.state.repeatMode == "off" ? .white : accent)
            }
            HStack(spacing: 8) {
                Text(timeText(bridge.state.position)).font(DeckStyle.font(10)).foregroundStyle(DeckStyle.muted)
                Slider(value: Binding(get: { bridge.state.position }, set: { bridge.seek(to: $0) }), in: 0...max(1, bridge.state.track?.duration ?? 1))
                    .tint(accent)
                Text(timeText(bridge.state.track?.duration ?? 0)).font(DeckStyle.font(10)).foregroundStyle(DeckStyle.muted)
                Image(systemName: bridge.state.muted ? "speaker.slash" : "speaker.wave.2").foregroundStyle(DeckStyle.muted)
                Slider(value: Binding(get: { Double(bridge.state.volume) }, set: { bridge.setVolume(Int($0)) }), in: 0...100).frame(width: 110).tint(accent)
                Button { bridge.toggleMute() } label: { Image(systemName: "speaker.wave.2") }.buttonStyle(.plain)
            }
            .font(DeckStyle.font(11))
            HStack {
                Text("BPM \(max(1, bridge.state.track?.bpm ?? 120))  ·  KEY —  ·  BAR \(String(format: "%03d", Int(bridge.state.position * Double(max(1, bridge.state.track?.bpm ?? 120)) / 240) + 1))")
                    .font(DeckStyle.font(10)).foregroundStyle(DeckStyle.muted)
                Spacer()
                if !bridge.queue.isEmpty {
                    Text("UP NEXT").font(DeckStyle.font(10, weight: .bold)).foregroundStyle(accent)
                    ForEach(Array(bridge.queue.prefix(3).enumerated()), id: \.offset) { index, track in
                        Button { bridge.play(track: track) } label: { Text(track.title).lineLimit(1).frame(maxWidth: 130) }
                            .buttonStyle(.plain).font(DeckStyle.font(10)).foregroundStyle(index == bridge.selectedQueueIndex ? .white : DeckStyle.muted)
                    }
                }
            }
        }
        .padding(.horizontal, 18).padding(.bottom, 14).padding(.top, 8)
    }

    private var stateText: String { bridge.isConnected ? (bridge.state.isPlaying ? "playing" : "paused") : "offline" }

    private func transportButton(_ icon: String, action: @escaping () -> Void, label: String, filled: Bool = false, tint: Color = .white) -> some View {
        Button(action: action) { Image(systemName: icon).font(.system(size: 14, weight: .semibold)).frame(width: 39, height: 37) }
            .buttonStyle(DeckButtonStyle(accent: tint, filled: filled)).help(label)
    }

    private func timeText(_ value: Double) -> String { String(format: "%d:%02d", Int(value) / 60, Int(value) % 60) }
}

private struct ToasterSceneView: View {
    let track: MusicTrack?
    let isPlaying: Bool
    let tint: Color
    let preset: Int
    @State private var spin = false

    private var phrase: String {
        let artist = track?.displayArtist ?? "DECK · MUSIC APP"
        let title = track?.title ?? "WAITING FOR THE NEXT TRACK"
        let album = track?.displayAlbum ?? "LOCAL LIBRARY"
        return "  \(artist)  ·  \(title)  ·  \(album)  ·  "
    }

    var body: some View {
        GeometryReader { proxy in
            let side = max(0, min(proxy.size.width * 0.64, proxy.size.height * 0.64, 430))
            ZStack {
                Color.black
                Canvas { context, size in
                    let repeated = String(repeating: phrase, count: 12)
                    let time = Date.timeIntervalSinceReferenceDate
                    let lineHeight: CGFloat = 17
                    let rows = max(1, Int(size.height / lineHeight))
                    for row in 0..<rows {
                        let y = CGFloat(row) * lineHeight
                        let vertical = Double(y / max(1, size.height) - 0.5)
                        let warp = sin(Double(row) * 0.28 + (isPlaying ? time * 0.45 : 0)) * 48
                        let softness = max(0.14, 0.88 - abs(vertical) * 0.9)
                        let fontSize = 10 + CGFloat(max(0, 1 - abs(vertical) * 1.9)) * 2
                        let line = Text(repeated)
                            .font(DeckStyle.font(fontSize))
                            .foregroundColor(Color.white.opacity(softness))
                        context.draw(line, at: CGPoint(x: size.width / 2 + warp, y: y), anchor: .leading)
                    }
                }
                .mask {
                    RadialGradient(colors: [.white, .white.opacity(0.86), .clear], center: .center, startRadius: side * 0.24, endRadius: side * 0.95)
                }
                .overlay {
                    RadialGradient(colors: [tint.opacity(0.12), .clear], center: .center, startRadius: side * 0.25, endRadius: side * 0.95)
                }
                if let image = track?.artwork {
                    Image(nsImage: image)
                        .resizable().scaledToFill()
                        .frame(width: side * 0.48, height: side * 0.48)
                        .clipShape(Circle())
                        .overlay(Circle().stroke(Color.white.opacity(0.75), lineWidth: 1))
                        .overlay(Circle().stroke(Color.black.opacity(0.7), lineWidth: 8).padding(9))
                        .overlay(Circle().stroke(Color.white.opacity(0.24), lineWidth: 1).padding(13))
                        .rotationEffect(.degrees(isPlaying && preset == 0 ? 360 : 0))
                        .animation(isPlaying && preset == 0 ? .linear(duration: 18).repeatForever(autoreverses: false) : .default, value: isPlaying)
                        .shadow(color: tint.opacity(0.2), radius: 25)
                } else {
                    Circle().fill(DeckStyle.panel).frame(width: side * 0.48, height: side * 0.48)
                        .overlay(Circle().stroke(Color.white.opacity(0.35), lineWidth: 1))
                        .overlay(Image(systemName: "opticaldisc").font(.system(size: side * 0.16)).foregroundStyle(DeckStyle.muted))
                }
            }
            .overlay(alignment: .bottomLeading) {
                Text("\(track?.displayArtist ?? "DECK")  /  \(track?.title ?? "NO TRACK")")
                    .font(DeckStyle.font(10)).foregroundStyle(DeckStyle.muted).lineLimit(1)
                    .padding(.leading, 4).padding(.bottom, 2)
            }
        }
        .accessibilityLabel("Toaster inspired album code visualizer")
    }
}
