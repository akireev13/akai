import SwiftUI

extension View {
    func groupedSurface() -> some View {
        scrollContentBackground(.hidden)
            .background(Palette.groupedBackground.ignoresSafeArea())
    }

    func groupedSheet() -> some View {
        groupedSurface()
#if os(iOS)
            .presentationBackground(Palette.groupedBackground)
#endif
    }

    func groupedRow() -> some View {
        listRowBackground(Palette.groupedRow)
            .listRowSeparatorTint(Palette.border)
    }
}
