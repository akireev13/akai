import SwiftUI

extension LimitLevel {
    var barTint: Color {
        switch self {
        case .normal:
            return Palette.primary
        case .warning:
            return Palette.warning
        case .exhausted:
            return Palette.danger
        }
    }

    var ringTint: Color {
        switch self {
        case .normal:
            return Palette.secondaryText
        case .warning:
            return Palette.warning
        case .exhausted:
            return Palette.danger
        }
    }
}

struct LimitBar: View {
    var window: HubLimitWindow

    var body: some View {
        Capsule()
            .fill(Palette.secondaryText.opacity(0.2))
            .overlay(alignment: .leading) {
                GeometryReader { proxy in
                    let share = CGFloat(window.used) / 100
                    Capsule()
                        .fill(UsageLimits.level(window).barTint)
                        .frame(width: window.used > 0 ? max(proxy.size.height, proxy.size.width * share) : 0)
                }
            }
            .scaledFrame(width: Metrics.type(120), height: Metrics.type(6))
            .animation(.easeOut(duration: 0.3), value: window.used)
            .accessibilityHidden(true)
    }
}

struct LimitRing: View {
    @Environment(\.textScale) private var textScale
    var window: HubLimitWindow

    var body: some View {
        let line = 2 * textScale / CGFloat(TextScale.platformDefault)
        ZStack {
            Circle()
                .stroke(Palette.secondaryText.opacity(0.25), lineWidth: line)
            Circle()
                .trim(from: 0, to: CGFloat(window.used) / 100)
                .stroke(UsageLimits.level(window).ringTint, style: StrokeStyle(lineWidth: line, lineCap: .round))
                .rotationEffect(.degrees(-90))
        }
        .padding(line / 2)
        .scaledFrame(width: Metrics.type(16), height: Metrics.type(16))
        .animation(.easeOut(duration: 0.3), value: window.used)
    }
}

struct LimitRow: View {
    var window: HubLimitWindow

    var body: some View {
        HStack(alignment: .center, spacing: 16) {
            VStack(alignment: .leading, spacing: 2) {
                Text(verbatim: UsageLimits.title(window.id) ?? window.id)
                    .appFont(size: Metrics.type(15), weight: .medium)
                    .foregroundStyle(Palette.text)
                if let reset = UsageLimits.resets(window.resetsAt) {
                    Text(verbatim: reset)
                        .appFont(size: Metrics.type(13))
                        .foregroundStyle(Palette.secondaryText)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            VStack(alignment: .trailing, spacing: 5) {
                LimitBar(window: window)
                Text(verbatim: UsageLimits.left(window))
                    .appFont(size: Metrics.type(13))
                    .monospacedDigit()
                    .foregroundStyle(Palette.secondaryText)
            }
            .fixedSize()
        }
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("limit-\(window.id)")
    }
}

struct LimitsList: View {
    var accountStore: AccountStore

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text("Limits")
                .appFont(size: Metrics.type(15), weight: .semibold)
                .foregroundStyle(Palette.text)
                .frame(maxWidth: .infinity, alignment: .leading)
                .overlay(alignment: .trailing) {
                    if accountStore.limitsRefreshing {
                        ProgressView()
                            .controlSize(.small)
                            .scaleEffect(0.8)
                    }
                }

            let windows = accountStore.shownLimits
            ForEach(Array(windows.enumerated()), id: \.element.id) { index, window in
                LimitRow(window: window)
                    .padding(.vertical, 10)
                    .overlay(alignment: .top) {
                        if index > 0 {
                            Rectangle()
                                .fill(Palette.border)
                                .frame(height: 0.5)
                        }
                    }
            }
        }
        .padding(16)
        .frame(width: 300)
    }
}

struct LimitNoticeCard: View {
    var notice: HubLimitNotice

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 10) {
            Image(systemName: "hourglass")
                .appFont(size: Metrics.type(15), weight: .medium)
                .foregroundStyle(Palette.secondaryText)
            VStack(alignment: .leading, spacing: 3) {
                Text(verbatim: UsageLimits.noticeTitle(notice))
                    .appFont(size: Metrics.type(15), weight: .semibold)
                    .foregroundStyle(Palette.text)
                Text(verbatim: UsageLimits.noticeText(notice))
                    .appFont(size: Metrics.type(14))
                    .foregroundStyle(Palette.secondaryText)
            }
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(.horizontal, 15)
        .padding(.vertical, 13)
        .background(Color.gray5Custom, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .stroke(Color.gray4Custom.opacity(0.35), lineWidth: 1)
        }
        .frame(maxWidth: 520, alignment: .leading)
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("limit-notice")
    }
}
