import SwiftData
import SwiftUI

@main
struct DeckApp: App {
    @StateObject private var bridge = MusicBridge()
    private let modelContainer: ModelContainer

    init() {
        do {
            modelContainer = try ModelContainer(for: PlayEvent.self, DaySummary.self)
        } catch {
            fatalError("Deck could not open its local charts store: \(error)")
        }
    }

    var body: some Scene {
        WindowGroup {
            ContentView(bridge: bridge)
                .frame(minWidth: 960, minHeight: 620)
                .preferredColorScheme(.dark)
        }
        .modelContainer(modelContainer)
        .defaultSize(width: 1180, height: 780)
        .commands {
            CommandGroup(replacing: .newItem) { }
            CommandMenu("Deck") {
                Button("Now Playing") { NotificationCenter.default.post(name: .deckSwitchSection, object: "1") }.keyboardShortcut("1", modifiers: .command)
                Button("Library") { NotificationCenter.default.post(name: .deckSwitchSection, object: "2") }.keyboardShortcut("2", modifiers: .command)
                Button("Charts") { NotificationCenter.default.post(name: .deckSwitchSection, object: "3") }.keyboardShortcut("3", modifiers: .command)
                Divider()
                Button("Keyboard Map") { NotificationCenter.default.post(name: .deckShowHelp, object: nil) }.keyboardShortcut("?", modifiers: [])
            }
        }
    }
}

extension Notification.Name {
    static let deckSwitchSection = Notification.Name("deck.switchSection")
    static let deckShowHelp = Notification.Name("deck.showHelp")
}
