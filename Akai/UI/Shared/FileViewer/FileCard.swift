import SwiftUI

struct FileCard: View {
    let file: ChatAttachment
    var isLoading: Bool = false

    var body: some View {
        HStack(spacing: 8) {
            ZStack {
                Text(verbatim: file.emoji)
                    .appFont(size: Metrics.type(22))
                    .opacity(isLoading ? 0 : 1)
                if isLoading {
                    ProgressView()
                        .controlSize(.small)
                }
            }

            VStack(alignment: .leading, spacing: 0) {
                Text(verbatim: file.name)
                    .appFont(size: Metrics.type(16), weight: .semibold)
                    .foregroundStyle(Palette.text)
                    .lineLimit(1)
                    .truncationMode(.tail)

                let meta = file.cardMeta
                if !meta.isEmpty {
                    Text(verbatim: meta)
                        .appFont(size: Metrics.type(13), weight: .semibold)
                        .foregroundStyle(Palette.secondaryText.opacity(0.7))
                        .lineLimit(1)
                }
            }
        }
        .padding(16)
        .background(Palette.containerHighest, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .stroke(Palette.ink(0.12, 0.12), lineWidth: 1)
        }
        .opacity(file.isDeleted ? 0.5 : 1)
        .contentShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
        .accessibilityElement(children: .combine)
    }
}

struct AttachmentFlow: Layout {
    var spacing: CGFloat
    var maxItemWidth: CGFloat
    var trailing: Bool = false

    private struct Item {
        let index: Int
        let size: CGSize
    }

    private func rows(_ subviews: Subviews, width: CGFloat) -> [[Item]] {
        let limit = min(maxItemWidth, width)
        var rows: [[Item]] = [[]]
        var x: CGFloat = 0
        for index in subviews.indices {
            let ideal = subviews[index].sizeThatFits(.unspecified)
            let itemWidth = min(ideal.width, limit)
            let size = itemWidth < ideal.width ? subviews[index].sizeThatFits(ProposedViewSize(width: itemWidth, height: nil)) : ideal
            let fitted = CGSize(width: min(size.width, limit), height: size.height)
            if let last = rows.last, !last.isEmpty, x + spacing + fitted.width > width {
                rows.append([])
                x = 0
            }
            if let last = rows.last, !last.isEmpty {
                x += spacing
            }
            rows[rows.count - 1].append(Item(index: index, size: fitted))
            x += fitted.width
        }
        return rows.filter { !$0.isEmpty }
    }

    private func rowWidth(_ row: [Item]) -> CGFloat {
        row.reduce(0) { $0 + $1.size.width } + spacing * CGFloat(max(0, row.count - 1))
    }

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let width = proposal.width ?? .infinity
        let arranged = rows(subviews, width: width)
        let contentWidth = arranged.map(rowWidth).max() ?? 0
        let height = arranged.reduce(0) { $0 + ($1.map(\.size.height).max() ?? 0) } + spacing * CGFloat(max(0, arranged.count - 1))
        return CGSize(width: contentWidth, height: height)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var y = bounds.minY
        for row in rows(subviews, width: bounds.width) {
            let height = row.map(\.size.height).max() ?? 0
            var x = trailing ? bounds.maxX - rowWidth(row) : bounds.minX
            for item in row {
                subviews[item.index].place(at: CGPoint(x: x, y: y), anchor: .topLeading, proposal: ProposedViewSize(item.size))
                x += item.size.width + spacing
            }
            y += height + spacing
        }
    }
}
