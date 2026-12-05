//
//  SideBarMenuView.swift
//  Enchanted
//
//  Created by Augustinas Malinauskas on 09/12/2023.
//  Modified for Akai by Andrei Kireyeu, 2026.
//

import SwiftUI

struct SideBarStack<SidebarContent: View, Content: View>: View {
    let sidebarContent: SidebarContent
    let mainContent: Content
    let fraction: CGFloat
    @Binding var showSidebar: Bool
    @GestureState private var drag: CGFloat = 0

    static var spring: Animation {
        .interpolatingSpring(stiffness: 600, damping: 44)
    }

    init(fraction: CGFloat = 0.84, showSidebar: Binding<Bool>, @ViewBuilder sidebar: () -> SidebarContent, @ViewBuilder content: () -> Content) {
        self.mainContent = content()
        self.sidebarContent = sidebar()
        self.fraction = fraction
        self._showSidebar = showSidebar
    }

    var body: some View {
        GeometryReader { proxy in
            let width = (proxy.size.width * fraction).rounded()
            let offset = min(max((showSidebar ? width : 0) + drag, 0), width)
            let progress = width > 0 ? offset / width : 0
            let radius = 36 * progress

            ZStack(alignment: .leading) {
                sidebarContent
                    .frame(width: width)
                    .offset(x: offset - width)
                    .gesture(closeGesture(width: width))

                mainContent
                    .overlay {
                        if progress > 0 {
                            Palette.dynamic(0xD6D6D6, 0x262626)
                                .opacity(0.5 * progress)
                                .ignoresSafeArea()
                                .contentShape(Rectangle())
                                .onTapGesture(perform: close)
                                .gesture(closeGesture(width: width))
                        }
                    }
                    .mask {
                        RoundedRectangle(cornerRadius: radius, style: .continuous)
                            .ignoresSafeArea()
                    }
                    .overlay {
                        if progress > 0 {
                            RoundedRectangle(cornerRadius: radius, style: .continuous)
                                .stroke(Palette.text.opacity(0.12 * progress), lineWidth: 1)
                                .ignoresSafeArea()
                                .allowsHitTesting(false)
                        }
                    }
                    .overlay(alignment: .leading) {
                        if !showSidebar {
                            Color.clear
                                .frame(width: 16)
                                .contentShape(Rectangle())
                                .gesture(openGesture(width: width))
                        }
                    }
                    .offset(x: offset)
            }
        }
    }

    private func close() {
        withAnimation(Self.spring) {
            showSidebar = false
        }
    }

    private func closeGesture(width: CGFloat) -> some Gesture {
        DragGesture(minimumDistance: 10)
            .updating($drag) { value, state, _ in
                state = min(value.translation.width, 0)
            }
            .onEnded { value in
                let projected = value.predictedEndTranslation.width
                withAnimation(Self.spring) {
                    showSidebar = !(value.translation.width < -width / 3 || projected < -width / 2)
                }
            }
    }

    private func openGesture(width: CGFloat) -> some Gesture {
        DragGesture(minimumDistance: 10)
            .updating($drag) { value, state, _ in
                state = max(value.translation.width, 0)
            }
            .onEnded { value in
                let projected = value.predictedEndTranslation.width
                withAnimation(Self.spring) {
                    showSidebar = value.translation.width > width / 3 || projected > width / 2
                }
            }
    }
}
