import SwiftUI

struct ToolActivityView: View {
    var tools: [ToolActivity]
    @State private var expanded = false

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
                            .font(.system(size: 10, weight: .semibold))
                        Text(String(localized: "\(tools.count) steps"))
                            .font(.system(size: 13, weight: .medium))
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
                    .font(.system(size: 12))
                    .frame(width: 14)

                    Text(tool.name.isEmpty ? String(localized: "Working") : tool.name)
                        .font(.system(size: 13, weight: .medium))
                        .foregroundStyle(Color.labelCustom)

                    Text(tool.preview)
                        .font(.system(size: 13))
                        .foregroundStyle(Color(.systemGray))
                        .lineLimit(1)
                        .truncationMode(.middle)
                        .showIf(!tool.preview.isEmpty)
                }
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
