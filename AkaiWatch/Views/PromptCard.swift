import SwiftUI

struct PromptCard: View {
    let prompt: WatchPrompt
    let answer: (String) -> Void

    private var isApproval: Bool {
        prompt.prompt.kind == .approval
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            header
            Text(message)
                .font(.footnote)
                .fixedSize(horizontal: false, vertical: true)
            controls
        }
        .padding(10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 16, style: .continuous).fill(.ultraThinMaterial))
        .overlay {
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .strokeBorder(AkaiPalette.diagonal, lineWidth: 1)
                .opacity(0.7)
        }
    }

    private var message: String {
        let text = prompt.prompt.text.trimmingCharacters(in: .whitespacesAndNewlines)
        if !text.isEmpty {
            return text
        }
        return isApproval ? String(localized: "AK.AI wants to continue. Allow it?") : String(localized: "AK.AI has a question.")
    }

    @ViewBuilder
    private var header: some View {
        if isApproval {
            Label("Permission", systemImage: "hand.raised.fill")
                .font(.caption.weight(.semibold))
                .foregroundStyle(AkaiPalette.horizontal)
        } else {
            Label("Question", systemImage: "questionmark.bubble.fill")
                .font(.caption.weight(.semibold))
                .foregroundStyle(AkaiPalette.horizontal)
        }
    }

    @ViewBuilder
    private var controls: some View {
        switch prompt.state {
        case .sending:
            ProgressView()
                .frame(maxWidth: .infinity)
        case .answered(let value):
            Label(answeredTitle(value), systemImage: "checkmark.circle.fill")
                .font(.footnote)
                .foregroundStyle(.secondary)
        case .open:
            if isApproval {
                HStack(spacing: 6) {
                    Button {
                        answer("deny")
                    } label: {
                        Text("Deny")
                    }
                    Button {
                        answer("once")
                    } label: {
                        Text("Allow")
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(AkaiPalette.violet)
                }
            } else if prompt.prompt.choices.isEmpty {
                TextFieldLink(prompt: Text(message), label: {
                    Label("Answer", systemImage: "mic.fill")
                        .frame(maxWidth: .infinity)
                }, onSubmit: { text in
                    answer(text)
                })
            } else {
                ForEach(prompt.prompt.choices, id: \.self) { choice in
                    Button {
                        answer(choice)
                    } label: {
                        Text(choice)
                            .multilineTextAlignment(.center)
                            .frame(maxWidth: .infinity)
                    }
                }
            }
        }
    }

    private func answeredTitle(_ value: String) -> String {
        guard isApproval else { return value }
        switch value {
        case "deny":
            return String(localized: "Denied")
        case "once", "session", "always":
            return String(localized: "Allowed")
        default:
            return value
        }
    }
}
