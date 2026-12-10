import SwiftUI

private struct LicensedComponent: Identifiable {
    let id: String
    let name: String
    let kind: String
    let copyright: String
    var note: String? = nil

    var text: String {
        guard let url = Bundle.main.url(forResource: id, withExtension: "txt"),
              let text = try? String(contentsOf: url, encoding: .utf8) else {
            return ""
        }
        return text
    }

    static var all: [LicensedComponent] {
        [
            LicensedComponent(
                id: "licence-enchanted",
                name: "Enchanted",
                kind: "Apache License 2.0",
                copyright: "Copyright © Augustinas Malinauskas",
                note: String(localized: "AK.AI is based on Enchanted by Augustinas Malinauskas and has been modified.")
            ),
            LicensedComponent(
                id: "licence-markdownui",
                name: "swift-markdown-ui",
                kind: "MIT License",
                copyright: "Copyright © 2020 Guillermo Gonzalez"
            ),
            LicensedComponent(
                id: "licence-networkimage",
                name: "NetworkImage",
                kind: "MIT License",
                copyright: "Copyright © 2020 Guille Gonzalez"
            ),
            LicensedComponent(
                id: "licence-cmark",
                name: "swift-cmark",
                kind: "BSD 2-Clause License",
                copyright: "Copyright © 2014 John MacFarlane"
            ),
            LicensedComponent(
                id: "licence-splash",
                name: "Splash",
                kind: "MIT License",
                copyright: "Copyright © 2018 John Sundell"
            ),
            LicensedComponent(
                id: "licence-activityindicatorview",
                name: "ActivityIndicatorView",
                kind: "MIT License",
                copyright: "Copyright © 2020 exyte"
            )
        ]
    }
}

struct LicencesView: View {
    private let components = LicensedComponent.all

    var body: some View {
        Form {
            Section {
                ForEach(components) { component in
                    NavigationLink {
                        LicenceTextView(component: component)
                    } label: {
                        VStack(alignment: .leading, spacing: 4) {
                            HStack(alignment: .firstTextBaseline) {
                                Text(verbatim: component.name)
                                    .appFont(size: 15, weight: .medium)
                                    .foregroundStyle(Color(.label))

                                Spacer(minLength: 8)

                                Text(verbatim: component.kind)
                                    .appFont(size: 14)
                                    .foregroundStyle(Color(.systemGray))
                            }

                            Text(verbatim: component.copyright)
                                .appFont(size: 14)
                                .foregroundStyle(Color(.systemGray))
                        }
                        .padding(.vertical, 4)
                    }
                }
            } footer: {
                Text("AK.AI is built with these open-source components.")
                    .appFont(size: 14)
            }
            .groupedRow()
        }
        .formStyle(.grouped)
        .groupedSurface()
        .navigationTitle("Licences")
#if os(iOS)
        .navigationBarTitleDisplayMode(.inline)
#endif
    }
}

private struct LicenceTextView: View {
    let component: LicensedComponent

    var body: some View {
        let text = component.text
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                if let note = component.note {
                    Text(note)
                        .appFont(size: 15)
                        .foregroundStyle(Color(.label))
                        .fixedSize(horizontal: false, vertical: true)
                }

                Text(verbatim: component.copyright)
                    .appFont(size: 14)
                    .foregroundStyle(Color(.systemGray))

                Text(verbatim: text)
                    .appFont(size: 11, design: .monospaced)
                    .foregroundStyle(Color(.label))
                    .fixedSize(horizontal: false, vertical: true)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding()
            .textSelection(.enabled)
        }
        .groupedSurface()
        .navigationTitle(Text(verbatim: component.name))
#if os(iOS)
        .navigationBarTitleDisplayMode(.inline)
#endif
    }
}

#Preview {
    NavigationStack {
        LicencesView()
    }
}
