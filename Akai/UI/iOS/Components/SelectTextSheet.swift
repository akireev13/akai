//
//  SelectTextSheet.swift
//  Enchanted
//
//  Created by Augustinas Malinauskas on 01/05/2024.
//  Modified for Akai by Andrei Kireyeu, 2026.
//

#if os(iOS) || os(visionOS)
import SwiftUI
import UIKit

struct SelectTextSheet: View {
    @Environment(\.presentationMode) var presentationMode
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.textScale) private var textScale

    var text: String
    var isUser = false

    var body: some View {
        VStack(spacing: 0) {
            ZStack {
                Text("Select Text")
                    .appFont(size: 16)
                    .fontWeight(.bold)

                HStack {
                    Spacer()
                    Button(action: { presentationMode.wrappedValue.dismiss() }) {
                        Image(systemName: "x.circle.fill")
                            .padding(7)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(Text("Close"))
                }
                .padding()
            }

            SelectableMessageText(rendered: MessageMarkdown.render(text, role: isUser ? .user : .assistant, scale: textScale, dark: colorScheme == .dark, flat: true))
            #if os(visionOS)
                .frame(width: 600, height: 600)
            #endif
        }
        .groupedSheet()
    }
}

private struct SelectableMessageText: UIViewRepresentable {
    let rendered: RenderedMarkdown
    @Environment(\.openURL) private var openURL

    func makeCoordinator() -> Coordinator {
        Coordinator()
    }

    func makeUIView(context: Context) -> UITextView {
        let view = UITextView()
        view.isEditable = false
        view.isSelectable = true
        view.backgroundColor = .clear
        view.textContainerInset = UIEdgeInsets(top: 4, left: 20, bottom: 24, right: 20)
        view.textContainer.lineFragmentPadding = 0
        view.alwaysBounceVertical = true
        view.dataDetectorTypes = []
        view.adjustsFontForContentSizeCategory = false
        view.accessibilityIdentifier = "select-text"
        view.delegate = context.coordinator
        return view
    }

    func updateUIView(_ view: UITextView, context: Context) {
        context.coordinator.openURL = openURL
        if context.coordinator.shown !== rendered {
            context.coordinator.shown = rendered
            view.attributedText = rendered.string
            view.linkTextAttributes = [
                .foregroundColor: rendered.link,
                .underlineStyle: NSUnderlineStyle.single.rawValue,
            ]
        }
    }

    final class Coordinator: NSObject, UITextViewDelegate {
        var openURL: OpenURLAction?
        var shown: RenderedMarkdown?

        func textView(_ textView: UITextView, primaryActionFor textItem: UITextItem, defaultAction: UIAction) -> UIAction? {
            guard case .link(let url) = textItem.content, let openURL else { return defaultAction }
            return UIAction { _ in openURL(url) }
        }
    }
}
#endif
