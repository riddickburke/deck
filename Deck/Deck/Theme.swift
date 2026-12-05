import SwiftUI

enum DeckStyle {
    static let background = Color.black
    static let panel = Color(red: 0.075, green: 0.075, blue: 0.075)
    static let line = Color.white.opacity(0.22)
    static let muted = Color.white.opacity(0.48)
    static let secondary = Color.white.opacity(0.72)
    static let mono = Font.custom("JetBrainsMono-Regular", size: 13, relativeTo: .body)
    static let monoMedium = Font.custom("JetBrainsMono-Medium", size: 13, relativeTo: .body)
    static let monoBold = Font.custom("JetBrainsMono-Bold", size: 13, relativeTo: .body)
    static func font(_ size: CGFloat, weight: Font.Weight = .regular) -> Font {
        let suffix: String = weight == .bold ? "Bold" : weight == .medium ? "Medium" : "Regular"
        return .custom("JetBrainsMono-\(suffix)", size: size, relativeTo: .body)
    }
}

struct DeckButtonStyle: ButtonStyle {
    var accent: Color = .white
    var filled = false
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(DeckStyle.font(13, weight: .medium))
            .foregroundStyle(filled ? Color.black : accent)
            .frame(minWidth: 38, minHeight: 34)
            .background(filled ? accent : .clear)
            .overlay(Rectangle().stroke(accent.opacity(configuration.isPressed ? 0.95 : 0.35), lineWidth: 1))
            .opacity(configuration.isPressed ? 0.72 : 1)
            .contentShape(Rectangle())
    }
}

struct ArtworkView: View {
    var image: NSImage?
    var size: CGFloat
    var body: some View {
        Group {
            if let image {
                Image(nsImage: image).resizable().aspectRatio(contentMode: .fill)
            } else {
                ZStack {
                    Rectangle().fill(DeckStyle.panel)
                    Image(systemName: "opticaldisc").font(.system(size: size * 0.42, weight: .light)).foregroundStyle(DeckStyle.muted)
                }
            }
        }
        .frame(width: size, height: size)
        .clipped()
        .overlay(Rectangle().stroke(DeckStyle.line, lineWidth: 1))
    }
}

struct SectionHeading: View {
    let title: String
    var trailing: String? = nil
    var body: some View {
        HStack(alignment: .firstTextBaseline) {
            Text(title).font(DeckStyle.font(22, weight: .bold))
            Spacer()
            if let trailing { Text(trailing).font(DeckStyle.font(12)).foregroundStyle(DeckStyle.muted) }
        }
    }
}

extension View {
    func deckSurface() -> some View {
        self.background(DeckStyle.background).foregroundStyle(.white).font(DeckStyle.mono)
    }
}
