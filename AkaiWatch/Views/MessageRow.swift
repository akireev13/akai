import SwiftUI

struct MessageRow: View {
    let message: WatchMessage
    var showsListen = false

    var body: some View {
        switch message.role {
        case .user:
            HStack(spacing: 0) {
                Spacer(minLength: 18)
                Text(message.text)
                    .font(.body)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 8)
                    .background(RoundedRectangle(cornerRadius: 18, style: .continuous).fill(.regularMaterial))
            }
        case .assistant:
            VStack(alignment: .leading, spacing: 6) {
                AkaiMark(size: 18)
                if message.failed {
                    Label {
                        Text(message.text)
                    } icon: {
                        Image(systemName: "exclamationmark.triangle.fill")
                            .foregroundStyle(AkaiPalette.rose)
                    }
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                } else {
                    Text(message.rendered)
                        .font(.body)
                }
                if showsListen {
                    ListenButton(message: message)
                        .padding(.top, 2)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }
}

struct ListenButton: View {
    let message: WatchMessage

    var body: some View {
        let speaking = Speaker.shared.speakingID == message.id
        Button {
            Speaker.shared.toggle(message.spokenText, id: message.id)
        } label: {
            if speaking {
                Label("Stop", systemImage: "stop.fill")
            } else {
                Label("Listen", systemImage: "speaker.wave.2.fill")
            }
        }
        .tint(speaking ? AkaiPalette.rose : AkaiPalette.violet)
    }
}
