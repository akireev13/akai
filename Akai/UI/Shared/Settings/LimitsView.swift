import SwiftUI

struct LimitsView: View {
    @Environment(\.dismiss) private var dismiss
    var onDone: (() -> Void)?

    private var account: AccountStore {
        AccountStore.shared
    }

    var body: some View {
        VStack(spacing: 0) {
#if os(macOS)
            header
#endif

            Form {
                Section {
                    if account.shownLimits.isEmpty && account.limitsRefreshing {
                        HStack {
                            Spacer()
                            ProgressView()
                                .controlSize(.small)
                            Spacer()
                        }
                        .padding(.vertical, 6)
                    }

                    ForEach(account.shownLimits) { window in
                        LimitRow(window: window)
                            .padding(.vertical, 6)
                    }
                }
                .groupedRow()
            }
            .formStyle(.grouped)
#if os(iOS)
            .refreshable {
                await account.refreshLimits(fresh: true)
            }
#endif
        }
        .groupedSurface()
        .navigationTitle("Limits")
#if os(iOS)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar(.visible, for: .navigationBar)
        .toolbar {
            if let onDone {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done", action: onDone)
                }
            }
        }
#else
        .navigationBarBackButtonHidden(true)
        .toolbar(.hidden, for: .windowToolbar)
#endif
        .task {
            await account.refreshLimits(fresh: true)
        }
    }

#if os(macOS)
    private var header: some View {
        ZStack {
            HStack {
                Button(action: { dismiss() }) {
                    HStack(spacing: 4) {
                        Image(systemName: "chevron.left")
                        Text("Settings")
                    }
                    .appFont(size: 16)
                    .foregroundStyle(Color(.label))
                }

                Spacer()
            }

            HStack {
                Spacer()
                Text("Limits")
                    .appFont(size: 16)
                    .fontWeight(.medium)
                    .foregroundStyle(Color(.label))
                Spacer()
            }
        }
        .padding()
    }
#endif
}
