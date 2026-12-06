import SwiftUI

struct ConnectionLoginView: View {
    let login: ConnectionWebLogin
    var onCallback: (String) -> Void
    var onCancel: () -> Void

    var body: some View {
        BrowserView(url: login.url, callback: login.callback, onCallback: onCallback, closeTitle: "Cancel", close: onCancel)
#if os(macOS)
            .frame(minWidth: 560, idealWidth: 760, minHeight: 640, idealHeight: 800)
#endif
    }
}
