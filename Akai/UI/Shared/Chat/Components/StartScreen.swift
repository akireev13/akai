import SwiftUI
#if canImport(UIKit)
import UIKit
#elseif canImport(AppKit)
import AppKit
#endif

extension Palette {
    static let engraving = dynamic(0x722552, 0xC4669C)
    static let wordmark = dynamic(0x151A29, 0xECECEC)
    static let plateEdge = ink(0.06, 0.1)
    static let logoGlow = dynamic(0x722552, 0xC4669C, lightAlpha: 0.1, darkAlpha: 0.16)
}

struct StartScreen: View {
    var conversationStore: ConversationStore
    var projectStore = ProjectStore.shared
    @State private var appeared = false

    private var projects: [HubProject] {
        guard projectStore.enabled else { return [] }
        let sorted = projectStore.projects.sorted { ($0.lastActive ?? .distantPast) > ($1.lastActive ?? .distantPast) }
        return Array(sorted.prefix(4))
    }

    var body: some View {
        GeometryReader { proxy in
            let wide = proxy.size.width >= 560
            ScrollView {
                VStack(spacing: wide ? 44 : 32) {
                    StartLogo(size: wide ? 210 : 150)
                    if !projects.isEmpty {
                        projectGrid(wide: wide)
                    }
                }
                .frame(maxWidth: Metrics.column)
                .padding(.horizontal, wide ? 24 : 16)
                .padding(.vertical, 24)
                .frame(maxWidth: .infinity, minHeight: max(proxy.size.height, 0))
                .opacity(appeared ? 1 : 0)
            }
            .scrollBounceBehavior(.basedOnSize)
        }
        .onAppear {
            withAnimation(.easeOut(duration: 0.26)) {
                appeared = true
            }
        }
    }

    private func projectGrid(wide: Bool) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Projects")
                .appFont(size: Metrics.type(13), weight: .semibold)
                .foregroundStyle(Palette.secondaryText)
                .padding(.horizontal, 4)
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 12), count: wide ? 2 : 1), spacing: 12) {
                ForEach(projects) { project in
                    ProjectPlate(project: project) {
                        conversationStore.openProject(project.id)
                    }
                }
            }
        }
    }
}

struct StartLogo: View {
    var size: CGFloat

    private var letterSize: CGFloat {
        max(size * 0.12, 17)
    }

    private var spacing: CGFloat {
        letterSize * 0.42
    }

    var body: some View {
        VStack(spacing: size * 0.07) {
            Image("akai-logo")
                .resizable()
                .interpolation(.high)
                .scaledToFit()
                .frame(width: size, height: size)
                .background {
                    RadialGradient(stops: [
                        .init(color: Palette.logoGlow, location: 0),
                        .init(color: Palette.logoGlow.opacity(0.45), location: 0.3),
                        .init(color: Palette.logoGlow.opacity(0.12), location: 0.62),
                        .init(color: Palette.logoGlow.opacity(0), location: 1),
                    ], center: .center, startRadius: 0, endRadius: size * 1.1)
                    .frame(width: size * 2.2, height: size * 2.2)
                    .allowsHitTesting(false)
                }
            HStack(spacing: letterSize * 1.1) {
                rule(from: .leading, to: .trailing)
                HStack(spacing: spacing) {
                    letter("A")
                    letter("K")
                    Circle()
                        .fill(Palette.engraving)
                        .frame(width: letterSize * 0.17, height: letterSize * 0.17)
                    letter("A")
                    letter("I")
                }
                rule(from: .trailing, to: .leading)
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(verbatim: "AK.AI"))
    }

    private func letter(_ text: String) -> some View {
        Text(verbatim: text)
            .font(.system(size: letterSize, weight: .semibold))
            .foregroundStyle(Palette.wordmark)
    }

    private func rule(from start: UnitPoint, to end: UnitPoint) -> some View {
        LinearGradient(colors: [Palette.engraving.opacity(0), Palette.engraving.opacity(0.55)], startPoint: start, endPoint: end)
            .frame(width: size * 0.34, height: 1)
    }
}

struct ProjectPlate: View {
    var project: HubProject
    var action: () -> Void
    @State private var hovering = false

    private var meta: String {
        let count = String(localized: "\(project.chats) chats")
        guard let date = project.lastActive else { return count }
        return count + " · " + RecencyStamp.text(date).lowercased(with: AppLanguage.locale)
    }

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 16, style: .continuous)
        Button(action: action) {
            VStack(alignment: .leading, spacing: 6) {
                Text(verbatim: project.displayName)
                    .appFont(size: Metrics.type(17), weight: .semibold)
                    .foregroundStyle(Palette.text)
                    .lineLimit(2)
                    .multilineTextAlignment(.leading)
                Text(verbatim: meta)
                    .appFont(size: Metrics.type(13))
                    .foregroundStyle(Palette.secondaryText)
                    .lineLimit(1)
            }
            .padding(.leading, 18)
            .padding(.top, 18)
            .padding(.trailing, 128)
            .padding(.bottom, 18)
            .frame(maxWidth: .infinity, minHeight: 116, alignment: .topLeading)
            .background {
                Engraving(symbol: ProjectEmblem.symbol(for: project), strength: hovering ? 1 : 0.8)
                    .clipShape(shape)
            }
            .background(shape.fill(Palette.containerHighest).paperShadow())
            .overlay(shape.strokeBorder(Palette.plateEdge, lineWidth: 0.5))
            .contentShape(shape)
        }
        .buttonStyle(PlateStyle())
        .onHover { inside in
            withAnimation(.easeOut(duration: 0.2)) {
                hovering = inside
            }
        }
        .accessibilityLabel(Text(verbatim: project.displayName))
        .accessibilityValue(Text(verbatim: meta))
        .accessibilityIdentifier("start.project")
    }
}

private struct PlateStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? 0.985 : 1)
            .animation(.easeOut(duration: 0.12), value: configuration.isPressed)
    }
}

struct Engraving: View {
    var symbol: String
    var strength: Double

    var body: some View {
        GeometryReader { proxy in
            let size = proxy.size
            let icon = min(size.height * 0.56, 64)
            let center = CGPoint(x: size.width - 70, y: size.height / 2)
            let fade = min(0.5 + 90 / max(size.width, 1), 1)
            ZStack {
                Guilloche(start: 0.5, span: 0.52, inset: 4)
                    .stroke(Palette.engraving, lineWidth: 0.6)
                    .opacity(0.42 * strength)
                    .mask {
                        LinearGradient(stops: [.init(color: .clear, location: 0.5), .init(color: .black, location: fade)], startPoint: .leading, endPoint: .trailing)
                    }
                    .mask {
                        Rectangle()
                            .overlay {
                                emblem(icon, weight: .black)
                                    .blur(radius: 2.5)
                                    .position(center)
                                    .blendMode(.destinationOut)
                            }
                            .compositingGroup()
                    }
                emblem(icon, weight: .regular)
                    .foregroundStyle(Palette.engraving)
                    .position(center)
            }
            .frame(width: size.width, height: size.height)
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    private func emblem(_ size: CGFloat, weight: Font.Weight) -> some View {
        Image(systemName: symbol)
            .font(.system(size: size, weight: weight))
            .frame(width: 92, height: 92)
    }
}

struct Guilloche: Shape {
    var start: CGFloat
    var span: CGFloat
    var inset: CGFloat
    var lines = 18
    var steps = 240

    func path(in rect: CGRect) -> Path {
        var path = Path()
        let x0 = rect.minX + rect.width * start
        let width = rect.width * span
        let h = max(rect.height - inset * 2, 0)
        for k in 0..<lines {
            let phase = Double(k) * 2 * .pi / Double(lines)
            for i in 0...steps {
                let t = Double(i) / Double(steps)
                let wave: Double = 0.36 * sin(2 * .pi * t * 2.2 + phase) * cos(2 * .pi * t * 0.7 - phase / 2)
                let ripple: Double = 0.08 * sin(2 * .pi * t * 9 + phase * 3)
                let point = CGPoint(x: x0 + CGFloat(t) * width, y: rect.midY + h * CGFloat(wave + ripple))
                if i == 0 {
                    path.move(to: point)
                } else {
                    path.addLine(to: point)
                }
            }
        }
        return path
    }
}

enum ProjectEmblem {
    private static let themes: [(keys: [String], symbols: [String])] = [
        (["akai", "ai", "ии", "приложен", "app", "код", "code", "программ", "software", "нейросет"], ["sparkles"]),
        (["строй", "стройк", "ремонт", "монтаж", "фасад", "окн", "кладк", "объект", "construction", "build", "repair"], ["building.2"]),
        (["лес", "сад", "парк", "дерев", "природ", "forest", "garden", "park", "tree"], ["tree", "leaf"]),
        (["ип", "бухгалт", "налог", "финанс", "деньг", "банк", "счет", "счёт", "бюджет", "tax", "finance", "money", "bank", "budget", "account"], ["banknote"]),
        (["магазин", "shop", "store", "продаж", "товар", "украшен", "sales"], ["bag"]),
        (["одежд", "clothing", "fashion", "wear"], ["tshirt"]),
        (["переезд", "moving", "relocation"], ["shippingbox"]),
        (["путешеств", "поездк", "отпуск", "виза", "travel", "trip", "visa", "vacation"], ["suitcase", "globe"]),
        (["youtube", "видео", "канал", "стрим", "video", "stream"], ["play.rectangle"]),
        (["роман", "книг", "рассказ", "book", "novel", "story"], ["book"]),
        (["почт", "письм", "mail", "letter"], ["envelope"]),
        (["документ", "договор", "doc", "contract"], ["doc.text"]),
        (["учеб", "курс", "школ", "study", "course", "school"], ["graduationcap"]),
        (["спорт", "трениров", "sport", "fitness", "training"], ["figure.run"]),
        (["дом", "квартир", "home", "house", "flat"], ["house"]),
        (["авто", "машин", "car", "auto"], ["car"]),
        (["музык", "гитар", "music", "guitar"], ["music.note"]),
    ]

    static func symbol(for project: HubProject) -> String {
        for text in [project.name, project.description] {
            let words = text.lowercased().split { !$0.isLetter && !$0.isNumber }.map(String.init)
            for theme in themes where theme.keys.contains(where: { key in words.contains { key.count <= 2 ? $0 == key : $0.hasPrefix(key) } }) {
                if let symbol = theme.symbols.first(where: available) {
                    return symbol
                }
            }
        }
        return "folder"
    }

    private static func available(_ name: String) -> Bool {
#if canImport(UIKit)
        return UIImage(systemName: name) != nil
#elseif canImport(AppKit)
        return NSImage(systemSymbolName: name, accessibilityDescription: nil) != nil
#endif
    }
}
