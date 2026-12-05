//
//  OptionsMenuView.swift
//  Enchanted
//
//  Created by Augustinas Malinauskas on 12/05/2024.
//

import SwiftUI

struct MoreOptionsMenuView: View {
    var copyChat: (_ json: Bool) -> ()
    var body: some View {
        Menu {
            Button(action: { copyChat(false) }) {
                Label("Copy Chat", systemImage: "doc.on.doc")
            }
            Button(action: { copyChat(true) }) {
                Label("Copy Chat as JSON", systemImage: "curlybraces")
            }
        } label: {
            Label("More", systemImage: "ellipsis")
        }
#if os(macOS)
        .menuIndicator(.hidden)
#endif
        .help(Text("More"))
    }
}

#Preview {
    MoreOptionsMenuView(copyChat: {_ in})
}
