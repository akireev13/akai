import SwiftUI

struct PromptCardView: View {
    var prompt: ChatPrompt
    var onAnswer: (ChatPrompt, String) -> Void
    @State private var selected: Set<String> = []
    @State private var freeText = ""

    private func clean(_ choice: String) -> String {
        choice.replacingOccurrences(of: "(Recommended)", with: "").replacingOccurrences(of: "(рекомендуется)", with: "").trimmingCharacters(in: .whitespaces)
    }

    private var approvalChoices: [String] {
        let known = prompt.choices.filter { ["once", "session", "always", "deny"].contains($0) }
        return known.isEmpty ? ["once", "deny"] : known
    }

    private var service: String? {
        guard let connection = prompt.connection, !connection.isEmpty else { return nil }
        return connection.hasPrefix(HubConnection.claudePrefix) ? String(connection.dropFirst(HubConnection.claudePrefix.count)) : connection
    }

    private func approvalTitle(_ choice: String) -> String {
        switch choice {
        case "once":
            return String(localized: "Allow")
        case "session":
            return String(localized: "Allow in this chat")
        case "always":
            if prompt.connection == HubConnection.macName {
                return String(localized: "Always allow on Mac")
            }
            if let service {
                return String(localized: "Always allow in \(service)")
            }
            return String(localized: "Always allow")
        default:
            return String(localized: "Deny")
        }
    }

    private var answeredText: String? {
        switch prompt.state {
        case .answered(let answer):
            if prompt.kind == .approval {
                switch answer {
                case "deny":
                    return String(localized: "Denied")
                case "always":
                    if prompt.connection == HubConnection.macName {
                        return String(localized: "Always allowed on Mac")
                    }
                    if let service {
                        return String(localized: "Always allowed in \(service)")
                    }
                    return String(localized: "Always allowed")
                default:
                    return String(localized: "Allowed")
                }
            }
            if answer.isEmpty {
                return String(localized: "Skipped")
            }
            if let data = answer.data(using: .utf8), let list = try? JSONDecoder().decode([String].self, from: data) {
                return list.map(clean).joined(separator: ", ")
            }
            return clean(answer)
        case .expired:
            return String(localized: "No longer needed")
        default:
            return nil
        }
    }

    var body: some View {
        if prompt.isOpen {
            card
                .transition(.asymmetric(insertion: .opacity, removal: .identity))
        } else {
            summary
                .transition(.opacity)
        }
    }

    private var card: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 8) {
                Image(systemName: prompt.kind == .approval ? "hand.raised.fill" : "questionmark.bubble.fill")
                    .foregroundStyle(Color.accentColor)
                Text(prompt.kind == .approval ? String(localized: "Claude asks for permission") : String(localized: "Claude asks"))
                    .appFont(size: 14, weight: .semibold)
                    .foregroundStyle(Color.labelCustom)
                Spacer()
                if prompt.state == .sending {
                    ProgressView()
                        .controlSize(.small)
                }
            }

            Text(prompt.text)
                .appFont(size: 14, design: prompt.kind == .approval ? .monospaced : .default)
                .foregroundStyle(Color.labelCustom)
                .textSelection(.enabled)
                .fixedSize(horizontal: false, vertical: true)
                .showIf(!prompt.text.isEmpty)

            Group {
                if prompt.kind == .approval {
                    approvalButtons
                } else {
                    clarifyControls
                }
            }
            .disabled(prompt.state == .sending)
            .opacity(prompt.state == .sending ? 0.5 : 1)
        }
        .padding(15)
        .background(Color.gray5Custom, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .stroke(Color.gray4Custom.opacity(0.35), lineWidth: 1)
        }
        .frame(maxWidth: 520, alignment: .leading)
    }

    private var summary: some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Image(systemName: summaryIcon)
                .appFont(size: Metrics.type(13), weight: .semibold)
                .foregroundStyle(Palette.secondaryText)
            summaryText
                .appFont(size: Metrics.type(15))
                .lineLimit(2)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        .accessibilityElement(children: .combine)
    }

    private var summaryIcon: String {
        switch prompt.state {
        case .expired:
            return "clock"
        case .answered(let answer) where prompt.kind == .approval && answer == "deny":
            return "xmark.circle.fill"
        default:
            return "checkmark.circle.fill"
        }
    }

    private var summaryText: Text {
        let subject = prompt.text.split(whereSeparator: \.isNewline).first.map(String.init) ?? ""
        let outcome = Text(answeredText ?? "").foregroundStyle(Palette.text)
        guard !subject.isEmpty else { return outcome }
        return Text(subject).foregroundStyle(Palette.secondaryText) + Text(verbatim: " — ").foregroundStyle(Palette.secondaryText) + outcome
    }

    private var approvalButtons: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 8) {
                ForEach(approvalChoices, id: \.self) { choice in
                    choiceButton(approvalTitle(choice), primary: choice == "once", destructive: choice == "deny") {
                        onAnswer(prompt, choice)
                    }
                }
            }
            VStack(alignment: .leading, spacing: 8) {
                ForEach(approvalChoices, id: \.self) { choice in
                    choiceButton(approvalTitle(choice), primary: choice == "once", destructive: choice == "deny") {
                        onAnswer(prompt, choice)
                    }
                }
            }
        }
    }

    @ViewBuilder
    private var clarifyControls: some View {
        VStack(alignment: .leading, spacing: 8) {
            ForEach(prompt.choices, id: \.self) { choice in
                if prompt.multiSelect {
                    Button(action: {
                        if selected.contains(choice) {
                            selected.remove(choice)
                        } else {
                            selected.insert(choice)
                        }
                    }) {
                        HStack(spacing: 8) {
                            Image(systemName: selected.contains(choice) ? "checkmark.square.fill" : "square")
                                .foregroundStyle(selected.contains(choice) ? Color.accentColor : Color(.systemGray))
                            Text(clean(choice))
                                .appFont(size: 14)
                                .foregroundStyle(Color.labelCustom)
                                .multilineTextAlignment(.leading)
                            Spacer()
                        }
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                } else {
                    choiceButton(clean(choice), primary: false, destructive: false) {
                        onAnswer(prompt, choice)
                    }
                }
            }

            HStack(spacing: 8) {
                TextField(String(localized: "Your answer"), text: $freeText, axis: .vertical)
                    .textFieldStyle(.plain)
                    .appFont(size: 14)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 8)
                    .overlay(
                        RoundedRectangle(cornerRadius: 20)
                            .strokeBorder(Color.gray2Custom, style: StrokeStyle(lineWidth: 0.5))
                    )
                    .onSubmit(submitFree)

                if prompt.multiSelect && !selected.isEmpty && freeText.isEmpty {
                    choiceButton(String(localized: "Send"), primary: true, destructive: false) {
                        let ordered = prompt.choices.filter { selected.contains($0) }
                        let data = (try? JSONEncoder().encode(ordered)) ?? Data("[]".utf8)
                        onAnswer(prompt, String(data: data, encoding: .utf8) ?? "[]")
                    }
                } else if !freeText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    choiceButton(String(localized: "Send"), primary: true, destructive: false, action: submitFree)
                } else {
                    choiceButton(String(localized: "Skip"), primary: false, destructive: false) {
                        onAnswer(prompt, "")
                    }
                }
            }
        }
    }

    private func submitFree() {
        let text = freeText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return }
        onAnswer(prompt, text)
    }

    private func choiceButton(_ title: String, primary: Bool, destructive: Bool, action: @escaping () -> Void) -> some View {
        Button(action: {
            Haptics.shared.mediumTap()
            action()
        }) {
            Text(title)
                .appFont(size: 14, weight: .semibold)
                .foregroundStyle(primary ? Palette.onPrimary : (destructive ? Color(.systemRed) : Color.labelCustom))
                .padding(.horizontal, 12)
                .padding(.vertical, 8)
                .background(primary ? Palette.primary : Color.gray4Custom.opacity(0.5), in: Capsule())
        }
        .buttonStyle(GrowingButton())
    }
}
