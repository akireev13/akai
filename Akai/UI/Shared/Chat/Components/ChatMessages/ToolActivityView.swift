import SwiftUI

struct ToolActivityView: View {
    var messageID: String
    var tools: [ToolActivity]

    private var expanded: Bool {
        get { MessageDisclosures.shared.isOpen("\(messageID).tools") }
        nonmutating set { MessageDisclosures.shared.set("\(messageID).tools", open: newValue) }
    }

    private var visible: [ToolActivity] {
        if expanded || tools.count <= 3 {
            return tools
        }
        return Array(tools.suffix(2))
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            if tools.count > 3 {
                Button(action: { withAnimation(.easeOut(duration: 0.2)) { expanded.toggle() } }) {
                    HStack(spacing: 6) {
                        Image(systemName: expanded ? "chevron.down" : "chevron.right")
                            .appFont(size: 10, weight: .semibold)
                        Text(String(localized: "\(tools.count) steps"))
                            .appFont(size: 13, weight: .medium)
                        Spacer()
                    }
                    .foregroundStyle(Color(.systemGray))
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }

            ForEach(visible) { tool in
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Group {
                        if !tool.done {
                            ProgressView()
                                .controlSize(.mini)
                        } else if tool.failed {
                            Image(systemName: "exclamationmark.triangle.fill")
                                .foregroundStyle(Color(.systemRed))
                        } else {
                            Image(systemName: "checkmark.circle.fill")
                                .foregroundStyle(Color(.systemGray))
                        }
                    }
                    .appFont(size: 12)
                    .frame(width: 14)

                    Text(tool.name.isEmpty ? String(localized: "Working") : tool.name)
                        .appFont(size: 13, weight: .medium)
                        .foregroundStyle(Color.labelCustom)

                    Text(tool.preview)
                        .appFont(size: 13)
                        .foregroundStyle(Color(.systemGray))
                        .lineLimit(1)
                        .truncationMode(.middle)
                        .showIf(!tool.preview.isEmpty)
                }
                .accessibilityElement(children: .combine)
                .accessibilityIdentifier("tool-step")
                .transition(.opacity)
            }
        }
        .padding(.vertical, 8)
        .padding(.horizontal, 10)
        .background(Color.gray5Custom, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .stroke(Color.gray4Custom.opacity(0.35), lineWidth: 1)
        }
        .frame(maxWidth: 520, alignment: .leading)
    }
}
