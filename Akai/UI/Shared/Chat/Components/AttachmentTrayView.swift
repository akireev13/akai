import SwiftUI

struct AttachmentTrayView: View {
    var items: [PendingAttachment]
    var onRemove: (UUID) -> Void

    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(items) { item in
                    ZStack(alignment: .topTrailing) {
                        content(for: item)
                            .overlay {
                                switch item.state {
                                case .uploading:
                                    ProgressView()
                                        .controlSize(.small)
                                        .padding(6)
                                        .background(.regularMaterial, in: Circle())
                                case .failed:
                                    Image(systemName: "exclamationmark.triangle.fill")
                                        .foregroundStyle(Color(.systemRed))
                                        .padding(6)
                                        .background(.regularMaterial, in: Circle())
                                case .ready:
                                    EmptyView()
                                }
                            }

                        Button(action: { onRemove(item.id) }) {
                            Image(systemName: "xmark.circle.fill")
                                .resizable()
                                .scaledToFit()
                                .scaledFrame(width: 18, height: 18)
                                .foregroundStyle(Color.white, Color(.systemGray))
                        }
                        .buttonStyle(GrowingButton())
                        .accessibilityLabel(Text("Remove"))
                        .offset(x: 6, y: -6)
                    }
                    .padding(.top, 6)
                    .padding(.trailing, 6)
                    .help(Text(failureText(item) ?? item.name))
                    .transition(.scale.combined(with: .opacity))
                }
            }
            .padding(.horizontal, 2)
        }
    }

    private func failureText(_ item: PendingAttachment) -> String? {
        if case .failed(let message) = item.state {
            return message
        }
        return nil
    }

    @ViewBuilder
    private func content(for item: PendingAttachment) -> some View {
        if item.isImage, let data = item.preview, let image = Image(data: data) {
            image
                .resizable()
                .scaledToFill()
                .frame(width: 56, height: 56)
                .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                .overlay {
                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .stroke(Color.gray4Custom.opacity(0.35), lineWidth: 1)
                }
        } else {
            FileChip(
                name: item.name,
                detail: FileChip.sizeText(item.size),
                systemImage: FileChip.icon(forName: item.name, mime: item.mime)
            )
        }
    }
}
