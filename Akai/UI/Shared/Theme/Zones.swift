import SwiftUI

extension Palette {
    static let paperShadow = dynamic(0x000000, 0x000000, lightAlpha: 0.12, darkAlpha: 0.5)
}

enum Zones {
    static let panelRadius: CGFloat = 12
    static let gap: CGFloat = 8
    static let shadowRadius: CGFloat = 8
    static let shadowY: CGFloat = 3
}

struct PaperSurface: ViewModifier {
    var shape: AnyShape

    func body(content: Content) -> some View {
        content
            .background(shape.fill(Palette.sidebar).paperShadow())
            .overlay(shape.stroke(Palette.border, lineWidth: 0.5))
    }
}

extension View {
    func paperShadow() -> some View {
        shadow(color: Palette.paperShadow, radius: Zones.shadowRadius, y: Zones.shadowY)
    }

    func paperSurface(_ shape: some Shape) -> some View {
        modifier(PaperSurface(shape: AnyShape(shape)))
    }

    func paperControl(_ shape: some Shape) -> some View {
        background(shape.fill(Palette.background))
            .overlay(shape.stroke(Palette.border, lineWidth: 0.5))
    }

    func sidePanel() -> some View {
        let shape = RoundedRectangle(cornerRadius: Zones.panelRadius, style: .continuous)
        return clipShape(shape)
            .background(shape.fill(Palette.sidebar).paperShadow())
            .padding([.trailing, .bottom], Zones.gap)
            .background(Palette.background)
    }
}
