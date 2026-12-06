#if DEBUG
import SwiftUI
#if os(macOS)
import AppKit
#endif

enum HubHook {
    @MainActor
    static func apply() {
        let defaults = UserDefaults.standard
        guard DemoMode.screen == nil, let server = defaults.string(forKey: "AkaiHubURL").flatMap(URL.init(string:)), let key = defaults.string(forKey: "AkaiHubKey"), !key.isEmpty else { return }
        AccountStore.shared.credentials = HubCredentials(baseURL: server, apiKey: key, name: "probe", display: "Андрей", email: nil)
        DemoMode.applyWindow()
    }
}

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
        account.level = UserDefaults.standard.string(forKey: "AkaiLevel") ?? "opus"
        account.efforts = UserDefaults.standard.string(forKey: "AkaiEffort").map { [account.level: $0] } ?? [:]
        if UserDefaults.standard.string(forKey: "AkaiClaude") == "off" {
            let json = #"{"state":"not_connected","connected":false,"banner":{"state":"not_connected","title":"","text":"","action":""}}"#
            account.claude = try? JSONDecoder().decode(HubClaudeStatus.self, from: Data(json.utf8))
        } else if screen == "connections" {
            let json = #"{"state":"connected","connected":true,"email":"andrei@example.org","plan":"max"}"#
            account.claude = try? JSONDecoder().decode(HubClaudeStatus.self, from: Data(json.utf8))
        }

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
        if let title = UserDefaults.standard.string(forKey: "AkaiTitle") {
            chats.conversations[0].title = title
        }
        let pinned = (UserDefaults.standard.string(forKey: "AkaiPinned") ?? "").split(separator: ",").map(String.init)
        for index in chats.conversations.indices where pinned.contains(chats.conversations[index].id) {
            chats.conversations[index].pinned = true
        }

        if screen == "new" || screen == "folder-draft" {
            chats.selectedConversation = nil
            chats.messages = []
            if screen == "folder-draft" {
                chats.draftFolders = [ChatAttachment.macFolder(id: "demo-shop", name: "Shop", path: "/Users/andrei/Projects/Shop", macName: "MacBook Air Андрея")]
            }
        } else {
            chats.selectedConversation = chats.conversations[0]
            if screen.hasPrefix("markdown") {
                chats.messages = markdownMessages(full: screen == "markdown")
            } else if screen == "approval" {
                chats.messages = messages + approvalMessages
            } else if screen == "approval-mac" {
                chats.messages = messages + macApprovalMessages
            } else {
                chats.messages = messages
            }
        }

        if screen.hasPrefix("voice") {
            UserDefaults.standard.set(screen == "voice-speaking", forKey: "voiceCaptions")
            AppStore.shared.appState = .voice
        }

#if os(macOS)
        if screen == "mac-access" || screen == "mac-access-bottom" || screen == "mac-access-commands" || screen == "connections" || screen == "approval-mac" {
            MacAccess.shared.applyDemo()
        }
#endif
        applyWindow()
    }

    @MainActor
    static func applyWindow() {
#if os(macOS)
        if UserDefaults.standard.string(forKey: "AppleInterfaceStyle") == "Dark" {
            Task { @MainActor in
                NSApplication.shared.appearance = NSAppearance(named: .darkAqua)
            }
        }
        if let name = UserDefaults.standard.string(forKey: "AkaiSnapshot") {
            Task { @MainActor in
                try? await Task.sleep(for: .seconds(2))
                let before = describeWindow()
                if UserDefaults.standard.string(forKey: "AkaiWindow") == "min" {
                    shrinkWindow()
                } else {
                    resizeWindow()
                }
                try? await Task.sleep(for: .seconds(3))
                snapshot(name, info: "before: \(before)\nafter: \(describeWindow())\n")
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

    private static let markdownAnswer = """
    # Переезд в Лиссабон

    Переезд проще разбить на три этапа. **Главное** — начать с документов: без них не откроют счёт и не сдадут квартиру на долгий срок.

    ## Документы

    - **NIF** — налоговый номер, оформляется за один день.
    - Счёт в банке: Millennium или ActivoBank.
    - Договор аренды минимум на год.

    1. Подать на визу D8 в консульстве.
    2. Записаться в AIMA сразу после приезда.

    ### Совет

    > Очередь в AIMA занимает два-три месяца, поэтому запись лучше сделать в первую неделю.

    ```bash
    curl -s https://example.org/slots | jq '.free'
    ```

    | Этап | Срок |
    |---|---|
    | NIF | день |
    | AIMA | два месяца |

    | Документ | Ведомство | Оформление | Стоимость | Подтверждение | Особенности |
    |---|---|---|---|---|---|
    | NIF | Финансы | Однодневное | Бесплатно | Распечатка | Представитель |
    | Виза D8 | Консульство | Шестидесятидневное | Девяносто евро | Наклейка | Подтверждение доходов |

    Если хотите, распишу бюджет на первый месяц.
    """

    private static var approvalMessages: [ChatMessage] {
        let card = ChatPrompt(
            id: "approval-slack",
            kind: .approval,
            text: "Claude хочет выполнить действие в Slack: Send Message.\n\nchannel_id: C0123\nmessage: Завтра созвон в 10, ссылка в календаре.",
            choices: ["once", "always", "deny"],
            multiSelect: false,
            runID: "demo",
            connection: "claude.ai Slack"
        )
        return [
            ChatMessage(id: "m5", role: "user", content: "Напиши команде в Slack, что созвон завтра в 10."),
            ChatMessage(id: "m6", role: "assistant", content: "Отправлю сообщение в канал команды.", prompts: [card]),
        ]
    }

    private static var macApprovalMessages: [ChatMessage] {
        let card = ChatPrompt(
            id: "approval-mac",
            kind: .approval,
            text: "Claude хочет выполнить команду на Маке «MacBook Air Андрея»:\n\nxcodebuild -scheme Shop -destination 'platform=macOS' build\nпапка: Shop",
            choices: ["once", "always", "deny"],
            multiSelect: false,
            runID: "demo",
            connection: "mac"
        )
        return [
            ChatMessage(id: "m5", role: "user", content: "Собери Shop на моём маке и скажи, если будут ошибки.", attachments: [ChatAttachment.macFolder(id: "demo-shop", name: "Shop", path: "/Users/andrei/Projects/Shop", macName: "MacBook Air Андрея")]),
            ChatMessage(id: "m6", role: "assistant", content: "Запущу сборку в папке Shop на вашем Mac.", prompts: [card]),
        ]
    }

    private static func markdownMessages(full: Bool) -> [ChatMessage] {
        let answer = full ? markdownAnswer : String(markdownAnswer.prefix { $0 != "1" })
        return [
            ChatMessage(id: "m1", role: "user", content: "Собираюсь переезжать в Лиссабон. С чего начать?"),
            ChatMessage(id: "m2", role: "assistant", content: answer.trimmingCharacters(in: .whitespacesAndNewlines)),
        ]
    }

#if os(macOS)
    @MainActor
    private static func resizeWindow() {
        guard let window = NSApp.windows.first(where: { $0.isVisible }) else { return }
        let visible = window.screen?.visibleFrame ?? NSScreen.main?.visibleFrame ?? NSRect(x: 0, y: 0, width: 1240, height: 800)
        let size = NSSize(width: min(1240, visible.width), height: min(800, visible.height))
        window.setFrame(NSRect(x: visible.minX, y: visible.maxY - size.height, width: size.width, height: size.height), display: true)
    }

    @MainActor
    private static func shrinkWindow() {
        guard let window = NSApp.windows.first(where: { $0.isVisible }) else { return }
        let target = NSSize(width: max(window.contentMinSize.width, 1), height: max(window.contentMinSize.height, 1))
        window.setContentSize(target)
        window.setFrameTopLeftPoint(NSPoint(x: 0, y: window.screen?.visibleFrame.maxY ?? 700))
    }

    @MainActor
    private static func describeWindow() -> String {
        guard let window = NSApp.windows.first(where: { $0.isVisible }) else { return "no window" }
        let fitting = window.contentView?.fittingSize ?? .zero
        let visible = window.screen?.visibleFrame ?? .zero
        return "frame \(window.frame.size) contentMin \(window.contentMinSize) min \(window.minSize) fitting \(fitting) screen \(visible.size)"
    }

    @MainActor
    private static func snapshot(_ name: String, info: String) {
        let folder = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try? info.write(to: folder.appendingPathComponent("\(name).info"), atomically: true, encoding: .utf8)
        if let window = NSApp.windows.first(where: { $0.isVisible }) {
            try? String(window.windowNumber).write(to: folder.appendingPathComponent("\(name).window"), atomically: true, encoding: .utf8)
        }
    }
#endif
}
#endif
