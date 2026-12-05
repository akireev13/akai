#if DEBUG
import SwiftUI
#if os(macOS)
import AppKit
#endif

enum DemoMode {
    static let screen: String? = UserDefaults.standard.string(forKey: "AkaiDemo")

    static var isOn: Bool {
        screen != nil
    }

    @MainActor
    static func apply() {
        guard let screen else { return }
        let account = AccountStore.shared
        account.credentials = HubCredentials(baseURL: URL(string: "https://ai.example.org")!, apiKey: "demo", name: "andrei", display: "Андрей", email: nil)
        account.level = "opus"

        let chats = ConversationStore.shared
        let now = Date()
        let hour: TimeInterval = 3600
        chats.conversations = [
            Conversation(id: "c1", title: "Выходные в Хельсинки", updatedAt: now),
            Conversation(id: "c2", title: "Ответ арендодателю про залог", updatedAt: now - 2 * hour),
            Conversation(id: "c3", title: "Разбор логов claude-hub", updatedAt: now - 26 * hour, unread: true),
            Conversation(id: "c4", title: "Подарок маме на Новый год", updatedAt: now - 28 * hour),
            Conversation(id: "c5", title: "Тренировки на неделю", updatedAt: now - 3 * 24 * hour),
            Conversation(id: "c6", title: "Перевод письма в банк", updatedAt: now - 5 * 24 * hour),
            Conversation(id: "c7", title: "Почему небо голубое", updatedAt: now - 9 * 24 * hour),
        ]

        if screen == "new" {
            chats.selectedConversation = nil
            chats.messages = []
        } else {
            chats.selectedConversation = chats.conversations[0]
            chats.messages = messages
        }

#if os(macOS)
        if let name = UserDefaults.standard.string(forKey: "AkaiSnapshot") {
            Task { @MainActor in
                try? await Task.sleep(for: .seconds(2))
                resizeWindow()
                try? await Task.sleep(for: .seconds(5))
                snapshot(name)
            }
        }
#endif
    }

    static var hour: Int? {
        isOn ? 19 : nil
    }

    private static let messages: [ChatMessage] = [
        ChatMessage(
            id: "m1",
            role: "user",
            content: "Хочу на выходные в Хельсинки. Составь план на два дня: что посмотреть и где недорого поесть.",
            attachments: [ChatAttachment(name: "Билеты HEL.pdf", mime: "application/pdf", size: 182_000)]
        ),
        ChatMessage(
            id: "m2",
            role: "assistant",
            content: """
            Отличная идея — в декабре город уже в огнях, а светлого времени мало, так что план построен вокруг него.

            ### Суббота
            - **Утро:** Сенатская площадь и Кафедральный собор, потом рынок у порта — суп из лосося за 12 €.
            - **День:** паром на Суоменлинну, 20 минут. Крепость, музеи и вид на залив.
            - **Вечер:** рамен в Камппи или ужин в Kappeli.

            ### Воскресенье
            - **Утро:** Храм в скале и библиотека Oodi — с третьего этажа лучший вид на город.
            - **День:** сауна Löyly с выходом в море, бронируйте заранее.

            Пришлите время вылета из билетов — подстрою план под рейсы.
            """
        ),
        ChatMessage(id: "m3", role: "user", content: "А если весь день будет дождь?"),
        ChatMessage(
            id: "m4",
            role: "assistant",
            content: """
            Тогда меняем улицу на крыши и музеи: **Атенеум** и **Kiasma** стоят рядом, а в **Amos Rex** выставки прямо под площадью. Обед — на крытом рынке Hakaniemi.

            Сауна остаётся в плане: в дождь она даже лучше.
            """
        ),
    ]

#if os(macOS)
    @MainActor
    private static func resizeWindow() {
        guard let window = NSApp.windows.first(where: { $0.isVisible }) else { return }
        window.setContentSize(NSSize(width: 1240, height: 800))
        window.center()
    }

    @MainActor
    private static func snapshot(_ name: String) {
        let folder = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        if let window = NSApp.windows.first(where: { $0.isVisible }) {
            if let frame = window.contentView?.superview {
                save(frame, to: folder.appendingPathComponent("\(name).png"))
            }
            if let content = window.contentView {
                save(content, to: folder.appendingPathComponent("\(name)-content.png"))
            }
        }
        NSApp.terminate(nil)
    }

    @MainActor
    private static func save(_ view: NSView, to url: URL) {
        let bounds = view.bounds
        guard let rep = view.bitmapImageRepForCachingDisplay(in: bounds) else { return }
        view.cacheDisplay(in: bounds, to: rep)
        try? rep.representation(using: .png, properties: [:])?.write(to: url)
    }
#endif
}
#endif
