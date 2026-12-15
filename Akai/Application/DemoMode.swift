#if DEBUG
import SwiftUI
#if os(macOS)
import AppKit
#endif

enum HubHook {
    @MainActor
    static func apply() {
        let defaults = UserDefaults.standard
        guard DemoMode.screen == nil, let server = defaults.string(forKey: "AkaiHubURL").flatMap(URL.init(string:)), let key = defaults.string(forKey: "AkaiHubKey") ?? ProcessInfo.processInfo.environment["AKAI_HUB_KEY"], !key.isEmpty else { return }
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
        } else if screen == "connections" || SettingsDemo.opensLimits {
            let json = #"{"state":"connected","connected":true,"email":"andrei@example.org","plan":"max"}"#
            account.claude = try? JSONDecoder().decode(HubClaudeStatus.self, from: Data(json.utf8))
        }
        if UserDefaults.standard.string(forKey: "AkaiLimits") != "off" {
            account.limits = limits(now: Date(), weekly: screen.hasSuffix("weekly"))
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
        chats.conversations[1].runs = [HubRunRef(runID: "demo-c2", status: .running)]
        let pinned = (UserDefaults.standard.string(forKey: "AkaiPinned") ?? "").split(separator: ",").map(String.init)
        for index in chats.conversations.indices where pinned.contains(chats.conversations[index].id) {
            chats.conversations[index].pinned = true
        }
        ProjectStore.shared.projects = projects(now: now)
        chats.conversations += [
            Conversation(id: "p1c1", title: "Отчёт по продажам за ноябрь", preview: "Сделай отчёт за ноябрь по выгрузке склада", updatedAt: now - 0.5 * hour, projectID: shopProject),
            Conversation(id: "p1c2", title: "Карточка для серёг «Луна»", preview: "Напиши описание для новой карточки", updatedAt: now - 5 * hour, projectID: shopProject),
            Conversation(id: "p1c3", title: "Ошибка оплаты на сайте", preview: "Покупатели жалуются, что оплата не проходит", updatedAt: now - 2 * 24 * hour, projectID: shopProject),
            Conversation(id: "p1c4", title: "Цены на зимнюю коллекцию", preview: "Пересчитай цены по новому прайсу", updatedAt: now - 3 * 24 * hour, projectID: shopProject),
            Conversation(id: "p1c5", title: "Ответ покупательнице про возврат", preview: "Как вежливо отказать в возврате серёг", updatedAt: now - 4 * 24 * hour, projectID: shopProject),
            Conversation(id: "p1c6", title: "Рассылка к Новому году", preview: "Напиши текст новогодней рассылки", updatedAt: now - 5 * 24 * hour, projectID: shopProject),
            Conversation(id: "p1c7", title: "Список кадров для каталога", preview: "Какие фото нужны для каталога", updatedAt: now - 8 * 24 * hour, projectID: shopProject),
            Conversation(id: "p1c8", title: "Новый поставщик застёжек", preview: "Сравни условия двух поставщиков", updatedAt: now - 12 * 24 * hour, projectID: shopProject),
            Conversation(id: "p2c1", title: "Экран проектов", preview: "Добавь проекты в сайдбар", updatedAt: now - 3 * hour, projectID: appProject),
            Conversation(id: "p2c2", title: "Сборка падает на часах", preview: "Watch не собирается после обновления", updatedAt: now - 4 * 24 * hour, projectID: appProject),
            Conversation(id: "p3c1", title: "Документы для визы D8", preview: "Какие документы нужны для D8?", updatedAt: now - 6 * 24 * hour, projectID: movingProject),
        ]
        if UserDefaults.standard.object(forKey: "sidebar.openProjects") == nil || screen.hasPrefix("project") || screen == "sidebar" {
            UserDefaults.standard.set(shopProject, forKey: "sidebar.openProjects")
        }

        if screen == "project" {
            chats.selectedConversation = nil
            chats.messages = []
            chats.draftProjectID = shopProject
        } else if screen == "project-chat" {
            chats.selectedConversation = chats.conversations.first { $0.id == "p1c1" }
            chats.messages = projectMessages
        } else if screen == "new" || screen == "folder-draft" {
            chats.selectedConversation = nil
            chats.messages = []
            if screen == "folder-draft" {
                chats.draftFolders = [ChatAttachment.macFolder(id: "demo-shop", name: "Shop", path: "/Users/andrei/Projects/Shop", macName: "MacBook Air Андрея")]
            }
        } else {
            chats.selectedConversation = chats.conversations[0]
            if screen.hasPrefix("markdown") {
                chats.messages = markdownMessages(full: screen == "markdown")
            } else if screen == "select" {
                chats.messages = selectMessages
                MessageDisclosures.shared.set("m2.think", open: true)
            } else if screen == "approval" {
                chats.messages = messages + approvalMessages
            } else if screen == "approval-mac" {
                chats.messages = messages + macApprovalMessages
            } else if screen.hasPrefix("limit-card") {
                chats.messages = messages + limitMessages(now: Date(), weekly: screen.hasSuffix("weekly"))
            } else {
                chats.messages = messages
            }
            if screen == "thinking" {
                chats.demoThinking()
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
                try? await Task.sleep(for: .seconds(BrowserHook.isOn ? 12 : 2))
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

    private static let shopProject = "prj_demo_shop"
    private static let appProject = "prj_demo_akai"
    private static let movingProject = "prj_demo_lisbon"

    private static func projects(now: Date) -> [HubProject] {
        let hour: TimeInterval = 3600
        let mac = "MacBook Air Андрея"
        let shop = HubProject(
            id: shopProject,
            name: "Магазин",
            description: "Сайт и склад магазина украшений: каталог, заказы, отчёты.",
            instructions: "Отвечай коротко и по делу. Цены всегда в евро, с НДС.\nПеред изменениями в коде сайта сначала предложи план и дождись моего «да».\nОтчёты делай по выгрузке из папки «Склад», таблицы — в Excel.",
            skills: [
                HubProjectSkill(name: "weekly-report", description: "Еженедельный отчёт по продажам из выгрузки склада: выручка, топ товаров, остатки."),
                HubProjectSkill(name: "price-update", description: "Обновляет цены в каталоге сайта по новому прайсу поставщика."),
            ],
            folders: [
                HubProjectFolder(mac: "12", folder: "demo-shop", name: "Shop", path: "/Users/andrei/Projects/Shop", macName: mac, online: true),
                HubProjectFolder(mac: "12", folder: "demo-stock", name: "Склад", path: "/Users/andrei/Documents/Склад", macName: mac, online: true),
            ],
            files: [
                HubProjectFile(name: "Прайс поставщика.xlsx", path: ".projects/prj_demo_shop/Прайс поставщика.xlsx", size: 18_233, mime: "application/vnd.openxmlformats-officedocument.spreadsheetml.sheet", modified: (now - 30 * hour).timeIntervalSince1970),
                HubProjectFile(name: "Договор поставки.pdf", path: ".projects/prj_demo_shop/Договор поставки.pdf", size: 412_000, mime: "application/pdf", modified: (now - 80 * hour).timeIntervalSince1970),
                HubProjectFile(name: "Логотип.png", path: ".projects/prj_demo_shop/Логотип.png", size: 96_400, mime: "image/png", modified: (now - 200 * hour).timeIntervalSince1970),
            ],
            chats: 8,
            lastActive: now - 0.5 * hour
        )
        let app = HubProject(
            id: appProject,
            name: "AK.AI",
            description: "Приложение для iPhone, iPad и Mac.",
            instructions: "Пиши на Swift и SwiftUI, повторяй дизайн Conduit. Без комментариев в коде.",
            skills: [
                HubProjectSkill(name: "release-notes", description: "Пишет заметки к сборке TestFlight по коммитам с прошлой сборки."),
            ],
            folders: [
                HubProjectFolder(mac: "12", folder: "demo-akai", name: "akai", path: "/Users/andrei/Projects/akai", macName: mac, online: true),
            ],
            files: [
                HubProjectFile(name: "design-mapping.md", path: ".projects/prj_demo_akai/design-mapping.md", size: 132_000, mime: "text/markdown", modified: (now - 20 * hour).timeIntervalSince1970),
            ],
            chats: 2,
            lastActive: now - 3 * hour
        )
        let moving = HubProject(
            id: movingProject,
            name: "Переезд в Лиссабон",
            description: "Документы, жильё и бюджет на первый год.",
            instructions: "Считай всё в евро. Ссылайся на официальные сайты AIMA и Finanças.",
            files: [
                HubProjectFile(name: "Бюджет.xlsx", path: ".projects/prj_demo_lisbon/Бюджет.xlsx", size: 24_100, mime: "application/vnd.openxmlformats-officedocument.spreadsheetml.sheet", modified: (now - 140 * hour).timeIntervalSince1970),
            ],
            chats: 1,
            lastActive: now - 6 * 24 * hour
        )
        return [shop, app, moving]
    }

    private static func limits(now: Date, weekly: Bool) -> HubLimits {
        let hour: TimeInterval = 3600
        let session = HubLimitWindow(id: "five_hour", used: 23, resetsAt: now + 2 * hour + 1200, status: "allowed")
        let week = HubLimitWindow(id: "seven_day", used: weekly ? 64 : 51, resetsAt: now + 3 * 24 * hour, status: "allowed")
        let fable = HubLimitWindow(id: "fable", used: weekly ? 12 : 86, resetsAt: now + 5 * 24 * hour, status: weekly ? "allowed" : "allowed_warning")
        return HubLimits(windows: weekly ? [week, fable] : [session, week, fable], checkedAt: now)
    }

    private static func limitMessages(now: Date, weekly: Bool) -> [ChatMessage] {
        let notice = HubLimitNotice(window: weekly ? "seven_day" : "five_hour", resetsAt: now + (weekly ? 2 * 24 * 3600 : 6780), text: "")
        return [
            ChatMessage(id: "m5", role: "user", content: "Сравни эти два договора аренды и выпиши, чем они отличаются."),
            ChatMessage(id: "m6", role: "assistant", content: "Начал сравнивать: в первом договоре залог — два месячных платежа, во втором — один.", limit: notice),
        ]
    }

    private static let projectMessages: [ChatMessage] = [
        ChatMessage(id: "pm1", role: "user", content: "Сделай отчёт за ноябрь по выгрузке склада."),
        ChatMessage(
            id: "pm2",
            role: "assistant",
            content: """
            Готово — отчёт по навыку **weekly-report**, по выгрузке из папки «Склад».

            | Показатель | Ноябрь | Октябрь |
            |---|---|---|
            | Выручка | 18 420 € | 15 960 € |
            | Заказов | 312 | 287 |
            | Средний чек | 59 € | 56 € |

            Лучше всего продавались серьги «Луна» и браслет «Волна». Заканчиваются кольца «Сатурн»: осталось 4 штуки.
            """
        ),
    ]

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

    private static let selectQuestion = """
    Начало вопроса: собираюсь переезжать в Лиссабон весной.
    С чего начать и что сделать в первую очередь?

    Конец вопроса: сколько времени займут документы?
    """

    private static let selectAnswer = """
    Начало ответа: переезд проще разбить на три этапа и начать с документов.

    - **NIF** — налоговый номер, оформляется за один день.
    - Счёт в банке: Millennium или ActivoBank.

    ```bash
    curl -s https://example.org/slots | jq '.free'
    ```

    | Этап | Срок |
    |---|---|
    | NIF | день |

    Конец ответа: если хотите, распишу бюджет на первый месяц.
    """

    private static var selectMessages: [ChatMessage] {
        [
            ChatMessage(id: "m1", role: "user", content: selectQuestion),
            ChatMessage(id: "m2", role: "assistant", content: selectAnswer, reasoning: "Первая мысль: сначала документы.\n\nВторая мысль: потом жильё и банк.", reasoningSeconds: 4),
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
    private static var snapshotWindow: NSWindow? {
        if BrowserHook.isOn, let window = Browser.lastWindow, window.isVisible {
            return window
        }
        return NSApp.windows.first(where: { $0.isVisible })
    }

    @MainActor
    private static func resizeWindow() {
        guard let window = snapshotWindow else { return }
        let visible = window.screen?.visibleFrame ?? NSScreen.main?.visibleFrame ?? NSRect(x: 0, y: 0, width: 1240, height: 800)
        let size = NSSize(width: min(1240, visible.width), height: min(800, visible.height))
        window.setFrame(NSRect(x: visible.minX, y: visible.maxY - size.height, width: size.width, height: size.height), display: true)
    }

    @MainActor
    private static func shrinkWindow() {
        guard let window = snapshotWindow else { return }
        let target = NSSize(width: max(window.contentMinSize.width, 1), height: max(window.contentMinSize.height, 1))
        window.setContentSize(target)
        window.setFrameTopLeftPoint(NSPoint(x: 0, y: window.screen?.visibleFrame.maxY ?? 700))
    }

    @MainActor
    private static func describeWindow() -> String {
        guard let window = snapshotWindow else { return "no window" }
        let fitting = window.contentView?.fittingSize ?? .zero
        let visible = window.screen?.visibleFrame ?? .zero
        return "frame \(window.frame.size) contentMin \(window.contentMinSize) min \(window.minSize) fitting \(fitting) screen \(visible.size)"
    }

    @MainActor
    private static func snapshot(_ name: String, info: String) {
        let folder = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try? info.write(to: folder.appendingPathComponent("\(name).info"), atomically: true, encoding: .utf8)
        if let window = snapshotWindow {
            try? String(window.windowNumber).write(to: folder.appendingPathComponent("\(name).window"), atomically: true, encoding: .utf8)
        }
    }
#endif
}
#endif
