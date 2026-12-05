import SwiftUI

struct SettingsView: View {
    @AppStorage("deck.theme") private var themeName = DeckTheme.golden.rawValue
    @AppStorage("deck.keepScreenAwake") private var keepScreenAwake = false
    @AppStorage("deck.crossfade") private var crossfade = "off"
    @AppStorage("deck.sleepTimer") private var sleepTimer = "off"
    let bridge: MusicBridge
    private var theme: DeckTheme { DeckTheme(rawValue: themeName) ?? .golden }
    private var accent: Color { Color(nsColor: theme.nsAccent) }

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 5) {
                Text("deck / settings").font(DeckStyle.font(19, weight: .bold))
                Spacer()
                Button("Close") { NotificationCenter.default.post(name: .deckCloseSettings, object: nil) }
                    .buttonStyle(DeckButtonStyle(accent: accent))
            }.padding(18)
            ScrollView {
                VStack(alignment: .leading, spacing: 24) {
                    VStack(alignment: .leading, spacing: 12) {
                        SectionHeading(title: "theme", trailing: "\(DeckTheme.allCases.count) available")
                        LazyVGrid(columns: [GridItem(.adaptive(minimum: 140), spacing: 8)], spacing: 8) {
                            ForEach(DeckTheme.allCases) { item in
                                Button { themeName = item.rawValue } label: {
                                    VStack(alignment: .leading, spacing: 12) {
                                        Text(item.rawValue).font(DeckStyle.font(12, weight: .bold))
                                        Text(".:−=+*#%@").font(DeckStyle.font(10)).foregroundStyle(Color(nsColor: item.nsAccent))
                                    }.frame(maxWidth: .infinity, minHeight: 58, alignment: .leading).padding(10)
                                        .background(item == theme ? Color(nsColor: item.nsAccent).opacity(0.13) : DeckStyle.panel)
                                        .overlay(Rectangle().stroke(item == theme ? Color(nsColor: item.nsAccent) : DeckStyle.line, lineWidth: item == theme ? 2 : 1))
                                }.buttonStyle(.plain)
                            }
                        }
                    }
                    VStack(alignment: .leading, spacing: 14) {
                        SectionHeading(title: "options")
                        Toggle("Keep screen on", isOn: $keepScreenAwake).toggleStyle(.checkbox)
                        choiceRow("sleep timer", options: ["off", "10m", "20m", "30m", "60m", "90m", "120m"], selected: $sleepTimer)
                        choiceRow("crossfade", options: ["off", "short", "longer"], selected: $crossfade)
                    }
                    VStack(alignment: .leading, spacing: 8) {
                        SectionHeading(title: "music automation")
                        Text(bridge.automationDenied ? "Automation access is blocked." : bridge.isConnected ? "Music is connected." : "Deck controls playback through the Music app.")
                            .font(DeckStyle.font(12)).foregroundStyle(bridge.automationDenied ? accent : DeckStyle.muted)
                        Text("If access was denied, open System Settings → Privacy & Security → Automation and allow Deck to control Music.")
                            .font(DeckStyle.font(11)).foregroundStyle(DeckStyle.muted).fixedSize(horizontal: false, vertical: true)
                    }
                    Text("Deck 1.0 · no account · no ads · charts stay on this Mac")
                        .font(DeckStyle.font(10)).foregroundStyle(DeckStyle.muted)
                }.padding(18)
            }
        }.background(DeckStyle.background).foregroundStyle(.white)
    }

    private func choiceRow(_ title: String, options: [String], selected: Binding<String>) -> some View {
        VStack(alignment: .leading, spacing: 7) {
            Text(title).font(DeckStyle.font(11)).foregroundStyle(DeckStyle.muted)
            HStack(spacing: 0) {
                ForEach(options, id: \.self) { option in
                    Button { selected.wrappedValue = option } label: {
                        Text(option).font(DeckStyle.font(11)).frame(maxWidth: .infinity).padding(.vertical, 9)
                            .background(selected.wrappedValue == option ? accent : .clear)
                            .foregroundStyle(selected.wrappedValue == option ? .black : .white)
                            .overlay(Rectangle().stroke(DeckStyle.line, lineWidth: 1))
                    }.buttonStyle(.plain)
                }
            }
        }
    }
}

extension Notification.Name {
    static let deckCloseSettings = Notification.Name("deck.closeSettings")
}
