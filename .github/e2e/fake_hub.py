#!/usr/bin/env python3
import argparse
import base64
import collections
import hashlib
import io
import json
import os
import re
import struct
import sys
import threading
import time
import traceback
import unicodedata
import uuid
import zipfile
import zlib
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from urllib.parse import parse_qs, quote, unquote, urlencode, urlsplit

HEARTBEAT = 15
TYPED_AFTER = 60
STREAM_LIMIT = 25 * 60
PUBLIC = ("/health", "/i/", "/x/f/", "/x/pair", "/x/auth/", "/login", "/fake/")
STATUS = {"queued": "queued", "running": "running", "waiting": "waiting_for_approval", "completed": "completed",
          "failed": "completed", "cancelled": "cancelled", "interrupted": "interrupted"}
TERMINAL = {"completed", "failed", "cancelled"}
OPAQUE = re.compile(r"[A-Za-z0-9][A-Za-z0-9._~:+/=\-]{0,511}")
LEVELS = {"sonnet": "Sonnet", "opus": "Opus", "fable": "Fable"}
EFFORTS = ["low", "medium", "high", "xhigh", "max"]
DEFAULT_EFFORTS = {"sonnet": "high", "opus": "xhigh", "fable": "xhigh"}
LABELS = {
    "ru": {"Bash": "Команда", "Read": "Читаю файл", "Write": "Пишу файл", "Edit": "Правлю файл", "Glob": "Ищу файлы",
           "Grep": "Ищу в файлах", "WebSearch": "Ищу в интернете", "WebFetch": "Открываю страницу", "TodoWrite": "План"},
    "en": {"Bash": "Command", "Read": "Reading a file", "Write": "Writing a file", "Edit": "Editing a file", "Glob": "Finding files",
           "Grep": "Searching in files", "WebSearch": "Searching the web", "WebFetch": "Opening a page", "TodoWrite": "Plan"},
}
TOOL_ERROR = {"ru": "ошибка", "en": "error"}
SKILLS = {
    "ru": [("sonnet", "Отвечает Sonnet: быстрее и экономнее"), ("opus", "Отвечает Opus: обычный режим"),
           ("fable", "Отвечает Fable: самый умный, лимит меньше"), ("status", "Кто отвечает и сколько лимита осталось"),
           ("login", "Подключить подписку Claude заново"), ("logout", "Отключить подписку Claude")],
    "en": [("sonnet", "Sonnet answers: faster and lighter on limits"), ("opus", "Opus answers: the usual mode"),
           ("fable", "Fable answers: the smartest, with a smaller limit"), ("status", "Who answers and how much of the limits is left"),
           ("login", "Connect the Claude subscription again"), ("logout", "Disconnect the Claude subscription")],
}
COPY = {"ru": "{title} (копия)", "en": "{title} (copy)"}
UNTITLED = {"ru": "Без названия", "en": "Untitled"}
WORKDIR = "/home/person/files"
SKILL_NAME = re.compile(r"[a-z0-9]+(?:-[a-z0-9]+)*")
MAX_PROJECTS = 100
MIME = {"png": "image/png", "jpg": "image/jpeg", "jpeg": "image/jpeg", "pdf": "application/pdf", "csv": "text/csv", "md": "text/markdown",
        "txt": "text/plain", "json": "application/json", "zip": "application/zip",
        "xlsx": "application/vnd.openxmlformats-officedocument.spreadsheetml.sheet",
        "docx": "application/vnd.openxmlformats-officedocument.wordprocessingml.document"}

COND = threading.Condition(threading.RLock())
ASSETS = None


def new_id(prefix):
    return f"{prefix}_{uuid.uuid4().hex[:24]}"


def opaque(value):
    return isinstance(value, str) and bool(OPAQUE.fullmatch(value))


def short(text, limit=160):
    text = " ".join(str(text or "").split())
    return text if len(text) <= limit else text[: limit - 1] + "…"


def language_of(header):
    if not header:
        return "ru"
    best, rank = None, -1.0
    for index, item in enumerate(header.split(",")):
        parts = item.strip().split(";")
        code = parts[0].strip().lower()
        weight = 1.0
        for extra in parts[1:]:
            extra = extra.strip()
            if extra.startswith("q="):
                try:
                    weight = float(extra[2:])
                except ValueError:
                    weight = 0.0
        if code.startswith("ru") or code.startswith("en"):
            score = weight - index * 1e-6
            if score > rank:
                best, rank = code[:2], score
    return best or "en"


def sent_answer(value):
    if isinstance(value, (list, tuple)):
        return json.dumps([str(item) for item in value], ensure_ascii=False)
    return value if isinstance(value, str) else str(value)


def clarify_answer(value):
    if isinstance(value, str) and value.startswith("["):
        try:
            items = json.loads(value)
            if isinstance(items, list):
                return ", ".join(str(item) for item in items)
        except ValueError:
            pass
    if isinstance(value, (list, tuple)):
        return ", ".join(str(item) for item in value)
    return str(value)


def plain(text):
    text = re.sub(r"```.*?```", " ", text or "", flags=re.DOTALL)
    text = re.sub(r"\[([^\]]*)\]\([^)]*\)", r"\1", text)
    text = re.sub(r"[*_`#>]+", "", text)
    text = re.sub(r"[ \t]+", " ", text)
    return re.sub(r"\n{3,}", "\n\n", text).strip()[:2000]


def behaviour_of(text):
    low = (text or "").lower()
    if "в фоне" in low or "background" in low:
        return "background"
    if "долго" in low or "hold" in low:
        return "hold"
    if "подробно" in low:
        return "long"
    if "вопрос" in low:
        return "question"
    if "разреши" in low:
        return "approval"
    return "short"


def topic_of(text):
    low = (text or "").lower()
    if "продаж" in low or "crm" in low or "отчёт по" in low:
        return "sales"
    if "португал" in low or "маршрут" in low or "поезд" in low:
        return "trip"
    if "поздрав" in low:
        return "greeting"
    return "generic"


MONTHS = ["ноября", "октября", "сентября", "августа", "июля", "июня"]

HOLD_STEPS = {
    "sales": [
        ("Read", "reports/crm_export_november.xlsx"),
        ("Bash", "Считаю выручку по регионам"),
        ("Grep", "возвраты и отмены за ноябрь"),
        ("Read", "reports/crm_export_october.xlsx"),
        ("Bash", "Сравниваю ноябрь с октябрём"),
        ("WebSearch", "средний чек в рознице ноябрь 2026"),
        ("Write", "reports/report_november.md"),
        ("Bash", "Строю график выручки по неделям"),
        ("Edit", "reports/report_november.md"),
    ],
    "contract": [
        ("Read", "договор_аренды_офиса.pdf"),
        ("Grep", "пункты об индексации ставки"),
        ("WebSearch", "индекс потребительских цен 2026"),
        ("Write", "протокол_разногласий.docx"),
    ],
    "trip": [
        ("WebSearch", "поезд Лиссабон — Порту расписание май"),
        ("WebFetch", "cp.pt/passageiros/en/train-times"),
        ("WebSearch", "отели в Порту у набережной Рибейра до 120 €"),
        ("WebSearch", "аренда авто в Фару без франшизы"),
        ("Bash", "Считаю бюджет поездки на двоих"),
        ("Write", "portugal_route.md"),
    ],
}


def hold_step(topic, index):
    fixed = HOLD_STEPS.get(topic, [])
    if index < len(fixed):
        return fixed[index]
    n = index - len(fixed)
    day = n // 3 % 30 + 1
    month = MONTHS[n // 90 % len(MONTHS)]
    kind = n % 3
    if topic == "sales":
        return [("Read", f"reports/store_{n // 3 + 1:03d}.csv"), ("Bash", f"Сверяю выручку магазина №{n // 3 + 1}"),
                ("Grep", f"расхождения по магазину №{n // 3 + 1}")][kind]
    if topic == "trip":
        return [("WebSearch", f"отзывы об отелях Алгарве, вариант {n // 3 + 1}"), ("WebFetch", f"booking.com/hotel/pt/algarve-{n // 3 + 1}"),
                ("Bash", f"Пересчитываю бюджет, вариант {n // 3 + 1}")][kind]
    return [("Read", f"logs/api-{day:02d}-{month}.log"), ("Grep", f"ERROR и timeout за {day} {month}"),
            ("Bash", f"Считаю ошибки за {day} {month}")][kind]


def hold_answer(topic, text):
    if topic == "sales":
        return ("Отчёт готов: выручка за ноябрь — 48,6 млн ₽, на 12 % выше октября.\n\n"
                "- **Средний чек:** 3 240 ₽, плюс 4 %.\n"
                "- **Топ-5 товаров** дали 31 % выручки, лидер — кофемашины.\n"
                "- **Возвраты:** 2,1 %, в пределах нормы.\n\n"
                "Полный отчёт с графиками — в файле report_november.md.")
    if topic == "trip":
        return ("Маршрут готов: 10 дней, Лиссабон — Порту — Алгарве, около 1 900 € на двоих без перелёта.\n\n"
                "- **Лиссабон, 4 дня:** Алфама, Белен и день в Синтре.\n"
                "- **Порту, 3 дня:** набережная Рибейра и поездка в долину Дору.\n"
                "- **Алгарве, 3 дня:** Лагуш и пляжи Бенажила, машина из Фару.\n\n"
                "Поезда лучше брать за месяц: так дешевле на треть.")
    return (f"Готово: «{short(text, 40)}». Разобрал логи за неделю, ошибок стало меньше на 18 %.\n\n"
            "- **Пик:** с 03:00 до 03:20, когда бэкап блокирует таблицы.\n"
            "- **Что сделать:** перенести бэкап на 05:00 и поднять таймаут пула до 30 секунд.")


STRUCTURED_ANSWER = (
    "Вижу, что это осуществимо. Проверяю ещё одну деталь: как приложение для чатов подтверждает, что это вы.\n\n"
    "Да, так можно, но только в этом приложении, где мы сейчас разговариваем. В обычном приложении другая программа сама открыть чат не может.\n\n"
    "**Как это будет работать:**\n\n"
    "1. В карточке задачи появится кнопка «Запустить».\n"
    "2. Вы нажимаете, задачник проверяет: есть ли готовый промт, к какому проекту относится список, не запущена ли задача уже.\n"
    "3. Он открывает новый чат в нужном проекте. Чат сам берёт задачу, работает по промту, отмечает шаги и записывает результат обратно в задачу.\n"
    "4. В задаче появляется ссылка на этот чат, чтобы вы могли заглянуть, как идут дела.\n\n"
    "Задачник подключается к вашему аккаунту так же, как подключаются iPhone и Mac: по одноразовому коду. Это штатная возможность приложения.\n\n"
    "**Ограничения:**\n\n"
    "- Если чату понадобится что-то сделать на Маке, он всё равно спросит вашего разрешения. Полностью без вас такие задачи не пройдут.\n"
    "- Каждый запуск расходует ваш лимит. Поэтому сначала лучше запускать задачи по одной и только по кнопке.\n"
    "- Позже можно сделать, чтобы зелёные задачи запускались сами, без кнопки.\n\n"
    "### Как поступим?\n\n"
    "1. Записать это задачей в задачник и пока не делать.\n"
    "2. Сразу попробовать на одной тестовой задаче.\n"
    "3. Сначала спросить, потом решать.\n\n"
    "Конец структурного ответа."
)


BLOCK_LINES = [
    "Сдаётся светлая квартира рядом с парком, 54 м², этаж 7",
    "Кухня 12 метров, техника новая, посуда и текстиль есть",
    "До метро пешком восемь минут, во дворе детская площадка",
    "Договор на год, оплата раз в месяц, залог 50 %",
    "Можно с кошкой, курить нельзя, соседи тихие и вежливые",
]


def block_answer(lines):
    rows = [f"{number}. {BLOCK_LINES[number % len(BLOCK_LINES)]}" for number in range(1, lines + 1)]
    return "Готово, скопируйте целиком:\n\n```\n" + "\n".join(rows) + "\nПоследняя строка блока\n```\n\nЕсли длинно, сокращу."


CODE_ANSWER = (
    "Скрипт:\n\n"
    "```swift\nimport Foundation\n\nstruct Payment: Codable {\n    let id: Int\n    var amount = 12.5 // евро\n    let note: String?\n}\n\n"
    "func total(_ items: [Payment]) -> Double {\n    print(\"Всего \\(items.count)\")\n    return items.reduce(0) { $0 + $1.amount }\n}\n```\n\n"
    "Запуск:\n\n```bash\npython3 check.py --month 2026-11 | tee report.txt\n```\n\n"
    "Текст письма:\n\n```\nДобрый день!\nСверку за ноябрь отправил, 3 расхождения.\n    Итого: 1 250 €\n```"
)


def short_answer(text):
    low = (text or "").lower()
    if "одним блоком" in low:
        return block_answer(32)
    if "по пунктам" in low:
        return STRUCTURED_ANSWER
    if "тут" in low or "здесь" in low:
        return "Да, я тут! Дописываю ответ на прошлое сообщение — сразу после него отвечу и на это."
    if "ссылк" in low or "link" in low:
        return "Вот страница: [example.com](https://example.com/). Откройте её, там всё написано."
    return (f"Принял: «{short(text, 40)}». Коротко: всё сходится.\n\n"
            "- Проверил исходные данные.\n"
            "- Итог сверил с прошлой неделей, расхождений нет.")


def join_ack(text):
    low = (text or "").lower()
    if "тут" in low or "здесь" in low:
        return "Да, я тут! Продолжаю — отчёт почти готов.\n\n"
    return f"Учту и это: «{short(text, 60)}». Продолжаю.\n\n"


def join_reply(text):
    return f"Про «{short(text, 60)}»: посмотрел, там всё в порядке."


def short_step(text):
    low = (text or "").lower()
    if "тут" in low or "здесь" in low:
        return ("Read", "reports/report_november.md")
    return ("Grep", "итоги недели")


def project_line(project):
    parts = [f"инструкции «{project['instruction']}»" if project["instruction"] else "инструкций нет"]
    parts.append("скиллы " + ", ".join(project["skills"]) if project["skills"] else "скиллов нет")
    parts.append("папки " + ", ".join(project["folders"]) if project["folders"] else "папок с Мака нет")
    if project["files"]:
        parts.append("файлы " + ", ".join(project["files"]))
    return f"Проект «{project['name']}»: {', '.join(parts)}; работаю в {WORKDIR}/.projects/{project['id']}."


def project_answer(project, text):
    return (f"{project_line(project)}\n\n"
            f"Принял: «{short(text, 40)}». Учту инструкции проекта и его скиллы.")


def mime_of(name):
    return MIME.get(name.rsplit(".", 1)[-1].lower() if "." in name else "", "application/octet-stream")


def b64url(raw):
    return base64.urlsafe_b64encode(raw).rstrip(b"=").decode()


def signed_token(path):
    payload = f"1:{int(time.time()) + 30 * 86400}:{path}".encode()
    return b64url(payload) + "." + b64url(hashlib.sha256(payload).digest()[:18])


def signed_path(token):
    try:
        body = token.split(".", 1)[0]
        fields = base64.urlsafe_b64decode(body + "=" * (-len(body) % 4)).decode().split(":", 2)
    except (ValueError, UnicodeDecodeError):
        return None
    return fields[2] if len(fields) == 3 else None


def png(width, height, paint):
    rows = bytearray()
    for y in range(height):
        rows.append(0)
        for x in range(width):
            rows.extend(paint(x, y))
    def chunk(kind, data):
        return struct.pack(">I", len(data)) + kind + data + struct.pack(">I", zlib.crc32(kind + data) & 0xFFFFFFFF)
    header = struct.pack(">IIBBBBB", width, height, 8, 2, 0, 0, 0)
    return b"\x89PNG\r\n\x1a\n" + chunk(b"IHDR", header) + chunk(b"IDAT", zlib.compress(bytes(rows), 9)) + chunk(b"IEND", b"")


def logo_png():
    def paint(x, y):
        dx, dy = x - 128, y - 128
        if dx * dx + dy * dy < 88 * 88:
            return (217, 119, 87) if (dx * dx + dy * dy > 60 * 60 or abs(dx) < 14) else (250, 244, 238)
        return (250, 244, 238)
    return png(256, 256, paint)


def plan_png():
    def paint(x, y):
        inside = 20 <= x < 300 and 20 <= y < 200
        if inside and (x < 24 or x >= 296 or y < 24 or y >= 196 or (160 <= x < 164 and y < 120) or (164 <= x < 296 and 120 <= y < 124 and not 200 <= x < 240)):
            return (60, 60, 70)
        if 24 <= x < 160 and 24 <= y < 196:
            return (236, 230, 218)
        return (248, 248, 250)
    return png(320, 220, paint)


def frontmatter(text):
    meta, body = {}, text
    lines = text.replace("\r\n", "\n").split("\n")
    if lines and lines[0].strip() == "---":
        for index in range(1, len(lines)):
            if lines[index].strip() == "---":
                for line in lines[1:index]:
                    key, sep, value = line.partition(":")
                    if sep:
                        meta[key.strip()] = value.strip().strip("\"'")
                body = "\n".join(lines[index + 1:]).lstrip("\n")
                break
    return meta, body


def slug(text):
    return re.sub(r"-+", "-", re.sub(r"[^a-z0-9]+", "-", (text or "").lower())).strip("-")[:64]


class SkillError(Exception):
    pass


def skill_from_zip(data):
    try:
        archive = zipfile.ZipFile(io.BytesIO(data))
    except (zipfile.BadZipFile, ValueError):
        raise SkillError("The file is not a zip archive")
    names = []
    for info in archive.infolist():
        name = info.filename
        if name.startswith("/") or "\\" in name or ".." in name.split("/"):
            raise SkillError("The archive has an unsafe path")
        if info.is_dir() or name.startswith("__MACOSX/") or name.rsplit("/", 1)[-1].startswith("._"):
            continue
        names.append(name)
    found = sorted((name for name in names if name.rsplit("/", 1)[-1] == "SKILL.md" and name.count("/") <= 1), key=lambda name: name.count("/"))
    if not found:
        raise SkillError("No SKILL.md at the top of the archive or one level down")
    top = found[0]
    prefix = top[: -len("SKILL.md")]
    meta, body = frontmatter(archive.read(top).decode("utf-8", "replace"))
    name = slug(meta.get("name") or prefix.strip("/"))
    if not name:
        raise SkillError("The skill has no name")
    description = meta.get("description") or next((line.strip("# ").strip() for line in body.splitlines() if line.strip()), name)
    files = sorted(item[len(prefix):] for item in names if item.startswith(prefix) and item != top)
    return {"name": name, "description": description[:1024], "body": body, "files": files}


QUESTIONS = {
    "greeting": ("Какой тон выбрать для поздравления?", "Тон", ["Тёплый и неформальный", "Деловой", "С юмором"]),
    "generic": ("В каком формате подготовить результат?", "Формат", ["Таблица", "Короткий текст", "Презентация"]),
}


def question_answer(topic, answer):
    if topic == "greeting":
        return (f"Беру тон «{answer}». Вот черновик:\n\n"
                "Дорогие коллеги! Этот год был непростым, но мы справились — и сделали больше, чем планировали. "
                "Спасибо каждому за смелость и поддержку. Пусть в новом году будет меньше авралов и больше поводов гордиться. С праздником!")
    return (f"Сделаю в формате «{answer}».\n\n"
            "- Собрал данные за последний месяц.\n"
            "- Свёл ключевые цифры и выводы на одну страницу.")


class Cancelled(Exception):
    pass


class Abandoned(Exception):
    pass


class Prompt:
    def __init__(self, kind, payload):
        self.kind = kind
        self.payload = payload
        self.done = False
        self.value = None


class Run:
    def __init__(self, state, session_id, text, attachments, behaviour, topic, language):
        self.state = state
        self.id = new_id("run")
        self.session_id = session_id
        self.text = text
        self.attachments = attachments
        self.behaviour = behaviour
        self.topic = topic
        self.language = language
        self.status = "queued"
        self.created = time.time()
        self.started = None
        self.finished = None
        self.events = []
        self.parts = []
        self.prompts = {}
        self.cancelled = False
        self.released = False
        self.abandoned = False
        self.message_id = new_id("msg")
        self.user_message_id = None
        self.usage = None
        self.steps = 0
        self.ago = 0.0
        self.joins = []
        self.closed = False
        self.level = state.level
        self.effort = state.effort_of(state.level)
        self.kind = "user"
        self.wake_row = False
        self.background = None
        self.hold = False
        self.project = state.project_context(session_id)
        self.refusal = None
        self.limit = None

    @property
    def done(self):
        return self.status in TERMINAL

    def publish(self, kind, data=None):
        event = {"seq": len(self.events) + 1, "type": kind, "data": data or {}, "ts": time.time() - self.ago}
        self.events.append(event)
        COND.notify_all()
        return event

    def text_so_far(self):
        return "".join(part["text"] for part in self.parts if part["type"] == "text")

    def add_text(self, delta):
        if self.parts and self.parts[-1]["type"] == "text":
            self.parts[-1]["text"] += delta
        else:
            self.parts.append({"type": "text", "text": delta})

    def add_reasoning(self, delta):
        if self.parts and self.parts[-1]["type"] == "reasoning":
            self.parts[-1]["text"] += delta
        else:
            self.parts.append({"type": "reasoning", "text": delta})

    def frame(self, event):
        kind, data = event["type"], event["data"]
        base = {"run_id": self.id, "seq": event["seq"], "timestamp": event["ts"]}
        if kind == "run.created":
            return dict(base, event="run.created", session_id=self.session_id, kind=self.kind)
        if kind == "run.started":
            return dict(base, event="run.running")
        if kind == "run.queued":
            return dict(base, event="run.queued")
        if kind in ("message.delta", "reasoning.delta"):
            return dict(base, event=kind, delta=data["delta"])
        if kind == "tool.started":
            return dict(base, event="tool.started", tool=data.get("label") or data.get("name"), preview=data.get("preview") or "", tool_call_id=data["id"])
        if kind == "tool.completed":
            return dict(base, event="tool.completed", tool=data.get("label") or data.get("name"), preview=data.get("preview") or "",
                        tool_call_id=data["id"], error=not data.get("ok"))
        if kind == "approval.request":
            return dict(base, event="approval.request", prompt_id=data["id"], execution_generation=0,
                        description=data.get("description"), choices=data.get("choices"), connection=data.get("connection"))
        if kind == "approval.resolved":
            return dict(base, event="approval.settled", prompt_id=data["id"], execution_generation=0)
        if kind == "clarify.request":
            return dict(base, event="clarify.request", prompt_id=data["id"], execution_generation=0, question=data.get("question"),
                        choices=data.get("choices") or [], multi_select=bool(data.get("multi_select")))
        if kind == "clarify.resolved":
            return dict(base, event="clarify.settled", prompt_id=data["id"], execution_generation=0)
        if kind in ("run.completed", "run.failed"):
            frame = dict(base, event="run.completed", output=data.get("output") or "", usage=data.get("usage"), message_id=data.get("message_id"),
                         files=[], background=data.get("background") or [])
            if data.get("limit"):
                frame.update(error="limit", limit=data["limit"])
            return frame
        if kind == "run.cancelled":
            return dict(base, event="run.cancelled")
        if kind == "message.joined":
            return dict(base, event="message.joined", joined_run_id=data["joined_run_id"], user_message_id=data["user_message_id"],
                        message_id=data.get("message_id"), output=data.get("output") or "", next_message_id=data["next_message_id"])
        if kind == "message.requeued":
            return dict(base, event="message.requeued", followup_run_id=data["followup_run_id"], user_message_id=data["user_message_id"])
        return None

    def as_json(self):
        pending = []
        for prompt_id, prompt in self.prompts.items():
            if prompt.done:
                continue
            if prompt.kind == "approval":
                pending.append({"kind": "approval", "prompt_id": prompt_id, "execution_generation": 0,
                                "description": prompt.payload.get("description"), "choices": prompt.payload.get("choices"),
                                "connection": prompt.payload.get("connection")})
            else:
                pending.append({"kind": "clarify", "prompt_id": prompt_id, "execution_generation": 0,
                                "question": prompt.payload.get("question"), "choices": prompt.payload.get("choices"),
                                "multi_select": prompt.payload.get("multi_select")})
        return {
            "object": "hermes.run",
            "run_id": self.id,
            "id": self.id,
            "status": STATUS.get(self.status, self.status),
            "kind": self.kind,
            "session_id": self.session_id,
            "created_at": self.created,
            "output": self.text_so_far() if self.done else None,
            "speech_text": plain(self.text_so_far()) if self.done else None,
            "error": "limit" if self.limit else None,
            "usage": self.usage,
            "pending_controls": pending,
        }


class Script:
    def __init__(self, run):
        self.run = run

    def check(self):
        if self.run.abandoned:
            raise Abandoned()
        if self.run.cancelled:
            raise Cancelled()

    def sleep(self, seconds):
        with COND:
            self.check()
            if self.run.ago > 0:
                self.run.ago = max(0.0, self.run.ago - seconds)
                return
            deadline = time.monotonic() + seconds
            while True:
                self.check()
                left = deadline - time.monotonic()
                if left <= 0:
                    return
                COND.wait(left)

    def released(self):
        with COND:
            self.check()
            return self.run.released

    def think(self, text):
        with COND:
            self.check()
            self.run.add_reasoning(text)
            self.run.publish("reasoning.delta", {"delta": text})

    def take_joins(self, final=False, early=False):
        with COND:
            self.check()
            texts = self.run.state.read_joins(self.run, early)
        for text in texts:
            self.say(join_reply(text) if final else join_ack(text), seconds=1.0)

    def tool(self, name, preview, seconds=1.4, ok=True):
        run = self.run
        tool_id = "toolu_" + uuid.uuid4().hex[:24]
        label = LABELS.get(run.language, LABELS["ru"]).get(name, name)
        with COND:
            self.check()
            run.parts.append({"type": "tool", "id": tool_id, "name": name, "input": {}, "status": "running", "label": label, "preview": preview})
            run.publish("tool.started", {"id": tool_id, "name": name, "input": {}, "label": label, "preview": preview})
        self.sleep(seconds)
        with COND:
            self.check()
            for part in run.parts:
                if part["type"] == "tool" and part["id"] == tool_id:
                    part["status"] = "completed" if ok else "failed"
            run.publish("tool.completed", {"id": tool_id, "name": name, "ok": ok, "output": "", "label": label, "preview": preview})
            run.steps += 1
        self.take_joins()

    def say(self, text, seconds=2.4):
        words = re.findall(r"\S+\s*", text)
        chunks = ["".join(words[index:index + 3]) for index in range(0, len(words), 3)] or [text]
        pause = seconds / max(1, len(chunks))
        for chunk in chunks:
            with COND:
                self.check()
                self.run.add_text(chunk)
                self.run.publish("message.delta", {"delta": chunk})
            self.sleep(pause)

    def wait_prompt(self, kind, data):
        run = self.run
        with COND:
            self.check()
            prompt = Prompt(kind, data)
            run.prompts[data["id"]] = prompt
            previous = run.status
            run.status = "waiting"
            run.publish("approval.request" if kind == "approval" else "clarify.request", data)
            run.ago = 0.0
            while not prompt.done:
                if run.abandoned:
                    raise Abandoned()
                COND.wait(5)
            run.prompts.pop(data["id"], None)
            if not run.done:
                run.status = previous if previous != "waiting" else "running"
            return prompt.value

    def approval(self, tool, description, choices):
        run = self.run
        prompt_id = "req-" + uuid.uuid4().hex[:8]
        data = {"id": prompt_id, "tool": tool, "description": description, "choices": choices, "connection": None}
        value = self.wait_prompt("approval", data)
        choice = value if value in ("once", "session", "always", "deny") else "deny"
        with COND:
            run.parts.append({"type": "approval", "id": prompt_id, "tool": tool, "choice": choice, "description": description,
                              "choices": choices, "answered": value is not None})
            run.publish("approval.resolved", {"id": prompt_id, "choice": choice})
        self.check()
        return choice, value is not None

    def question(self, question, header, choices, multi=False):
        run = self.run
        request_id = "req-" + uuid.uuid4().hex[:8]
        item = {"id": f"{request_id}.0", "question": question, "header": header, "choices": choices, "multi_select": multi}
        value = self.wait_prompt("question", item)
        with COND:
            run.publish("clarify.resolved", {"id": item["id"], "answer": value})
            part = {"type": "question", "id": request_id, "answers": None,
                    "items": [dict(item, answer=None if value is None else sent_answer(value))]}
            if value is not None:
                part["answers"] = {question: clarify_answer(value)}
            run.parts.append(part)
        self.check()
        return value


def play_hold(script):
    run = script.run
    script.think("Сначала посмотрю данные, потом посчитаю и сведу всё в одно место.")
    script.sleep(0.6)
    index = 0
    while not script.released():
        name, preview = hold_step(run.topic, index)
        index += 1
        script.tool(name, preview, seconds=1.4)
        script.sleep(1.6)
    script.say(hold_answer(run.topic, run.text), seconds=2.4)


def play_question(script):
    run = script.run
    topic = run.topic if run.topic in QUESTIONS else "generic"
    question, header, choices = QUESTIONS[topic]
    script.think("Нужно уточнить одну деталь, прежде чем писать.")
    script.tool("Read", "итоги_года_команды.md" if topic == "greeting" else "notes/brief.md", seconds=1.0)
    script.sleep(0.6)
    value = script.question(question, header, choices)
    if value is None:
        script.say("Хорошо, вернусь к этому позже — сначала отвечу на новое сообщение.", seconds=1.2)
        return
    answer = clarify_answer(value) or choices[0]
    script.tool("Write", "draft.md", seconds=1.0)
    script.say(question_answer(topic, answer), seconds=2.4)


def play_approval(script):
    script.think("Для этого нужно запустить команду на сервере.")
    script.tool("Read", "deploy.sh", seconds=1.0)
    script.sleep(0.5)
    description = "Claude просит разрешения выполнить команду:\n`./deploy.sh staging`\nВыкладываю сборку на тестовый сервер"
    choice, answered = script.approval("Bash", description, ["once", "session", "always", "deny"])
    if choice == "deny":
        text = "Хорошо, не запускаю. Скажите, когда можно будет выложить сборку." if answered else "Команду не запускал — отвечу на новое сообщение."
        script.say(text, seconds=1.2)
        return
    script.tool("Bash", "Выкладываю сборку на тестовый сервер", seconds=2.0)
    script.say("Готово: сборка 1.4.2 на тестовом сервере, все проверки прошли.", seconds=1.6)


def play_short(script):
    run = script.run
    if run.project:
        project = run.project
        script.think(f"Это чат проекта «{project['name']}»: следую его инструкциям.")
        script.tool("Glob", f".projects/{project['id']}", seconds=0.8)
        script.sleep(0.3)
        script.say(project_answer(project, run.text), seconds=2.0)
        return
    script.think("Короткий вопрос, отвечу сразу.")
    name, preview = short_step(run.text)
    script.tool(name, preview, seconds=0.8)
    script.sleep(0.3)
    script.say(short_answer(run.text), seconds=2.0)


BACKGROUND_JOBS = [
    ("Сборка проекта (npm run build)", "Запускаю сборку в фоне"),
    ("Прогон тестов (npm test)", "Запускаю тесты в фоне"),
    ("Выгрузка отчётов за год", "Запускаю выгрузку в фоне"),
]


def play_background(script):
    run = script.run
    with COND:
        index = len(run.state.background.get(run.session_id, [])) % len(BACKGROUND_JOBS)
    description, preview = BACKGROUND_JOBS[index]
    script.think("Это надолго, запущу в фоне и вернусь, когда закончится.")
    script.tool("Bash", preview, seconds=1.0)
    with COND:
        script.check()
        run.state.add_background(run.session_id, description)
    script.say(f"Запустил в фоне: {description.lower()}. Это займёт несколько минут — напишу, когда закончится.", seconds=1.6)


def play_wake(script):
    run = script.run
    script.think("Фоновая задача закончилась, посмотрю результат.")
    script.tool("Read", "logs/background.log", seconds=1.0)
    index = 0
    while run.hold and not script.released():
        index += 1
        script.tool("Bash", f"Проверяю результат, шаг {index}", seconds=1.2)
        script.sleep(1.0)
    script.say(wake_answer(run.text), seconds=2.0)


def wake_answer(description):
    return (f"Готово: {short(description, 60).lower()} — закончилась без ошибок.\n\n"
            "- **Время:** 4 мин 12 с.\n"
            "- **Предупреждения:** 2, оба про устаревшие зависимости.")


def play_long(script):
    script.think("Отвечу подробно, по шагам.")
    script.sleep(0.4)
    script.say(scroll_answer("Д", 1, 14), seconds=float(os.environ.get("FAKE_LONG_SECONDS") or 30))


LIMIT_TEXT = {"five_hour": "Лимит Claude на 5 часов исчерпан.", "seven_day": "Недельный лимит Claude исчерпан.", "fable": "Лимит Fable исчерпан."}


def limit_text(window, resets_at):
    head = LIMIT_TEXT.get(window, "Лимит подписки Claude исчерпан.")
    if not resets_at:
        return head + " Попробуйте позже."
    minutes = max(1, int((resets_at - time.time() + 59) // 60))
    when = time.strftime("%H:%M", time.localtime(resets_at))
    return f"{head} Claude снова ответит в {when} (через {minutes // 60} ч {minutes % 60} мин)."


def play_limit(script):
    run = script.run
    refusal = run.refusal or {}
    if refusal.get("partial"):
        script.think("Сравню договоры по пунктам.")
        script.say("Начал сравнивать: в первом договоре залог — два месячных платежа, во втором — один.", seconds=1.2)
    resets_at = refusal.get("resets_at")
    text = limit_text(refusal.get("window"), resets_at)
    with COND:
        script.check()
        delta = ("\n\n" + text) if run.text_so_far() else text
        run.add_text(delta)
        run.publish("message.delta", {"delta": delta})
        run.limit = {"window": refusal.get("window"), "resets_at": resets_at, "text": text}


PLAYS = {"long": play_long, "hold": play_hold, "question": play_question, "approval": play_approval, "short": play_short, "background": play_background, "wake": play_wake,
         "limit": play_limit}


class State:
    def __init__(self, scenario, person_runs, join=False):
        self.scenario = scenario
        self.person_runs = person_runs
        self.join = join
        self.joined = {}
        self.hold_joins = False
        self.start_delay = 0.0
        self.messages_delay = 0.0
        self.files_delay = 0.0
        self.sessions = {}
        self.messages = {}
        self.runs = {}
        self.level = "opus"
        self.efforts = {}
        self.chat_holder = {}
        self.chat_waiters = collections.defaultdict(collections.deque)
        self.slot_holders = set()
        self.slot_waiters = collections.deque()
        self.background = {}
        self.events = []
        self.display = "Андрей"
        self.listeners = 0
        self.projects = {}
        self.macs = []
        self.blobs = {}
        self.chat_files = {}
        self.requests = []
        self.connections = []
        self.connection_callbacks = []
        self.limits = {"windows": [], "checked_at": None}
        self.limits_enabled = True
        self.limits_refreshes = 0
        self.refuse = None
        self.timezone = None
        self.groups_enabled = True

    def add_session(self, session_id=None, title=None, created=None, project_id=None):
        now = created or time.time()
        session_id = session_id or new_id("ses")
        self.sessions[session_id] = {"id": session_id, "title": title, "created": now, "updated": now, "pinned": False, "archived": False,
                                     "hidden": False, "unread": False, "deleted": False, "title_by_user": False, "level": None,
                                     "project_id": project_id, "group_id": None, "group_by": None, "model": self.level,
                                     "effort": self.efforts.get(self.level)}
        self.messages[session_id] = []
        return self.sessions[session_id]

    def effort_of(self, level, requested=None):
        for choice in (requested, self.efforts.get(level)):
            if choice in EFFORTS:
                return choice
        return DEFAULT_EFFORTS[level]

    def choose_effort(self, level, effort):
        if effort in (None, "default"):
            self.efforts.pop(level, None)
        else:
            self.efforts[level] = effort

    def chat_effort(self, row, level, requested=None):
        if row.get("model") != level:
            return self.effort_of(level, requested)
        for choice in (requested, row.get("effort")):
            if choice in EFFORTS:
                return choice
        return DEFAULT_EFFORTS[level]

    def choose(self, row, model=None, effort=None):
        current = row.get("model") or self.level
        level = model if model in LEVELS else current
        if level != current and level != self.level:
            self.level = level
        before = row.get("effort") if level == current else self.efforts.get(level)
        chosen = before
        if effort == "default" or effort in EFFORTS:
            chosen = None if effort == "default" else effort
            if chosen != before:
                self.choose_effort(level, chosen)
        if (row.get("model"), row.get("effort")) != (level, chosen):
            row["model"], row["effort"] = level, chosen
            self.notify({"event": "session.updated", "session_id": row["id"], "level": level, "effort": chosen})

    def levels_json(self):
        return [{"id": key, "title": title, "efforts": list(EFFORTS), "default_effort": DEFAULT_EFFORTS[key], "effort": self.efforts.get(key)}
                for key, title in LEVELS.items()]

    def add_mac(self, mac_id, name, folders, online=True):
        now = time.time()
        mac = {"id": str(mac_id), "name": name, "online": online, "model": "Mac15,12", "os": "macOS 26.1", "app": "1.6 (230)", "mode": "full",
               "connected_at": now - 3600, "last_seen": now,
               "folders": [{"id": folder_id, "name": folder_name, "path": path, "server_path": f"Mac/{name}/{folder_name}"}
                           for folder_id, folder_name, path in folders]}
        self.macs.append(mac)
        return mac

    def mac(self, mac_id):
        return next((mac for mac in self.macs if mac["id"] == str(mac_id)), None)

    def add_project(self, name, description="", instructions="", project_id=None, created=None):
        now = created or time.time()
        project_id = project_id or "prj_" + uuid.uuid4().hex[:24]
        self.projects[project_id] = {"id": project_id, "name": name, "description": description, "instructions": instructions,
                                     "skills": {}, "folders": [], "files": {}, "groups": [], "created": now, "updated": now}
        return self.projects[project_id]

    def group_json(self, group):
        return {"id": group["id"], "name": group["name"], "created_at": group["created"]}

    def find_group(self, project, group_id):
        return next((group for group in project["groups"] if group["id"] == group_id), None) if project else None

    def group_named(self, project, name):
        key = name.casefold()
        return next((group for group in project["groups"] if group["name"].casefold() == key), None)

    def add_group(self, project, name, group_id=None, created=None):
        group = {"id": group_id or "grp_" + uuid.uuid4().hex[:16], "name": name, "created": created or time.time()}
        project["groups"].append(group)
        project["groups"].sort(key=lambda item: item["created"])
        return group

    def place(self, row, group_id, by="person"):
        before = (row.get("group_id"), row.get("group_by"))
        row["group_id"] = group_id
        row["group_by"] = by if group_id else None
        if (row["group_id"], row["group_by"]) != before:
            self.notify({"event": "session.updated", "session_id": row["id"], "group_id": row["group_id"], "group_by": row["group_by"]})

    def prune(self, project_id, group_id):
        project = self.project(project_id)
        if not project or not group_id or any(row.get("group_id") == group_id for row in self.project_chats(project_id)):
            return False
        kept = [group for group in project["groups"] if group["id"] != group_id]
        if len(kept) == len(project["groups"]):
            return False
        project["groups"] = kept
        self.notify({"event": "project.updated", "project_id": project_id})
        return True

    def project(self, project_id):
        return self.projects.get(project_id) if isinstance(project_id, str) else None

    def project_chats(self, project_id):
        return [row for row in self.sessions.values() if not row["deleted"] and row.get("project_id") == project_id]

    def put_skill(self, project, name, description, body, files=None, at=None):
        old = project["skills"].get(name)
        kept = files if files is not None else (old["files"] if old else [])
        project["skills"][name] = {"name": name, "description": description, "body": body, "files": kept, "updated_at": at or time.time()}
        project["updated"] = time.time()
        return project["skills"][name]

    def put_file(self, project, name, data, mime=None, at=None):
        name = name.replace("/", "_").strip() or "file"
        if name in project["files"]:
            stem, dot, ext = name.rpartition(".")
            stem, ext = (stem, "." + ext) if dot and stem else (name, "")
            number = 2
            while f"{stem} ({number}){ext}" in project["files"]:
                number += 1
            name = f"{stem} ({number}){ext}"
        token = uuid.uuid4().hex
        now = at or time.time()
        project["files"][name] = {"name": name, "data": data, "mime": mime or mime_of(name), "modified": now, "token": token,
                                  "etag": f"{len(data):x}-{hashlib.sha1(data).hexdigest()[:16]}"}
        self.blobs[token] = (project["id"], name)
        project["updated"] = time.time()
        return project["files"][name]

    def file_json(self, project, item, base):
        return {"name": item["name"], "path": f".projects/{project['id']}/{item['name']}", "dir": False, "size": len(item["data"]),
                "mime": item["mime"], "modified": item["modified"], "etag": item["etag"],
                "url": f"{base}/x/f/{item['token']}/{quote(item['name'])}"}

    def put_chat_file(self, path, data, mime=None, at=None):
        name = path.rsplit("/", 1)[-1]
        self.chat_files[path] = {"name": name, "path": path, "data": data, "mime": mime or mime_of(name), "modified": at or time.time(),
                                 "etag": f"{len(data):x}-{hashlib.sha1(data).hexdigest()[:16]}"}
        return {"chat_file": path}

    def attachment_json(self, item, base):
        path = item.get("chat_file") if isinstance(item, dict) else None
        found = self.chat_files.get(path) if path else None
        if not found:
            return item
        return {"name": found["name"], "path": path, "size": len(found["data"]), "mime": found["mime"], "modified": found["modified"],
                "etag": found["etag"], "url": f"{base}/x/f/{signed_token(path)}/{quote(found['name'])}"}

    def folder_json(self, item):
        mac = self.mac(item["mac"])
        shared = next((folder for folder in mac["folders"] if folder["id"] == item["folder"]), None) if mac else None
        return {"mac": item["mac"], "folder": item["folder"], "name": shared["name"] if shared else item.get("name") or item["folder"],
                "path": shared["path"] if shared else item.get("path") or "", "mac_name": mac["name"] if mac else "",
                "online": bool(mac and mac["online"] and shared)}

    def project_json(self, project, base):
        chats = self.project_chats(project["id"])
        return {
            "id": project["id"],
            "name": project["name"],
            "description": project["description"],
            "instructions": project["instructions"],
            "skills": [{"name": skill["name"], "description": skill["description"], "updated_at": skill["updated_at"]}
                       for skill in sorted(project["skills"].values(), key=lambda skill: skill["name"])],
            "folders": [self.folder_json(item) for item in project["folders"]],
            "files": [self.file_json(project, item, base) for item in sorted(project["files"].values(), key=lambda item: item["name"].lower())],
            "groups": [self.group_json(group) for group in sorted(project["groups"], key=lambda group: group["created"])],
            "chats": len(chats),
            "created_at": project["created"],
            "updated_at": project["updated"],
            "last_active": max([project["updated"]] + [row["updated"] for row in chats]),
        }

    def projects_sorted(self, base):
        found = [self.project_json(project, base) for project in self.projects.values()]
        return sorted(found, key=lambda item: item["last_active"], reverse=True)

    def project_context(self, session_id):
        row = self.sessions.get(session_id)
        project = self.project(row.get("project_id")) if row else None
        if not project:
            return None
        first = next((line.strip() for line in project["instructions"].splitlines() if line.strip()), "")
        return {"id": project["id"], "name": project["name"], "instruction": short(first, 80),
                "skills": sorted(project["skills"]), "folders": [self.folder_json(item)["name"] for item in project["folders"]],
                "files": sorted(project["files"], key=str.lower)}

    def delete_project(self, project):
        chats = self.project_chats(project["id"])
        for row in chats:
            for run in list(self.runs.values()):
                if run.session_id == row["id"] and not run.done:
                    self.stop(run)
            row["deleted"] = True
        for item in project["files"].values():
            self.blobs.pop(item["token"], None)
        del self.projects[project["id"]]
        return len(chats)

    def session(self, session_id):
        row = self.sessions.get(session_id) if opaque(session_id) else None
        return row if row and not row["deleted"] else None

    def add_message(self, message_id, session_id, role, data, run_id=None, created=None, joined_run_id=None):
        self.messages[session_id].append({"id": message_id, "session_id": session_id, "role": role, "created": created or time.time(),
                                          "run_id": run_id, "joined_run_id": joined_run_id, "data": data})

    def notify(self, frame):
        self.events.append(dict(frame, timestamp=time.time()))
        COND.notify_all()

    def add_background(self, session_id, description, started=None):
        task = {"task_id": "bash_" + uuid.uuid4().hex[:8], "description": description, "started_at": started or time.time()}
        self.background.setdefault(session_id, []).append(task)
        self.notify({"event": "session.background", "session_id": session_id, "tasks": list(self.background[session_id])})
        return task

    def set_display(self, display):
        self.display = display
        self.notify({"event": "me.updated", "display": display})

    def set_limits(self, windows):
        self.limits = {"windows": windows, "checked_at": time.time() if windows else None}
        self.notify({"event": "limits.updated", "limits": json.loads(json.dumps(self.limits))})

    def exhaust(self, limit):
        windows = [dict(window) for window in self.limits["windows"]]
        for window in windows:
            if window["id"] == limit.get("window"):
                window.update(used=100, status="rejected", resets_at=limit.get("resets_at"))
        self.set_limits(windows)

    def drop_background(self, session_id, task_id=None):
        tasks = self.background.get(session_id, [])
        dropped = [task for task in tasks if task_id is None or task["task_id"] == task_id]
        if dropped:
            self.background[session_id] = [task for task in tasks if task not in dropped]
            self.notify({"event": "session.background", "session_id": session_id, "tasks": list(self.background[session_id])})
        return dropped

    def wake(self, session_id, task, hold=False):
        run = Run(self, session_id, task["description"], [], "wake", "generic", "ru")
        run.kind = "wake"
        run.hold = hold
        self.runs[run.id] = run
        run.publish("run.created", {"session_id": session_id, "user_message_id": None})
        run.status = "running"
        run.started = time.time()
        run.publish("run.started", {})
        self.notify({"event": "run.created", "session_id": session_id, "run_id": run.id, "kind": "wake"})
        threading.Thread(target=work, args=(run,), daemon=True).start()
        return run

    def join_target(self, session_id):
        found = [run for run in self.runs.values() if run.session_id == session_id and not run.done and not run.cancelled and not run.closed]
        return min(found, key=lambda run: run.created) if found else None

    def join_run(self, target, text, attachments):
        joined_id = new_id("run")
        user_message_id = new_id("msg")
        self.add_message(user_message_id, target.session_id, "user", {"text": text, "attachments": attachments or []}, run_id=joined_id,
                         joined_run_id=target.id)
        self.touch(target.session_id)
        self.joined[joined_id] = {"run_id": joined_id, "target": target.id, "session_id": target.session_id, "created": time.time()}
        target.joins.append({"run_id": joined_id, "user_message_id": user_message_id, "text": text, "attachments": attachments or [],
                             "early": target.status == "queued"})
        for prompt in target.prompts.values():
            if not prompt.done:
                prompt.done, prompt.value = True, None
        COND.notify_all()
        return joined_id

    def read_joins(self, run, early=False):
        texts = []
        if self.hold_joins:
            return texts
        while run.joins and (run.joins[0]["early"] or not early):
            item = run.joins.pop(0)
            rows = self.messages[run.session_id]
            at = next((index for index, row in enumerate(rows) if row["id"] == item["user_message_id"]), len(rows))
            closed = None
            output = ""
            if run.parts:
                closed = run.message_id
                output = run.text_so_far()
                data = {"parts": run.parts, "files": [], "model": LEVELS.get(run.level), "status": "completed", "usage": None}
                if run.kind == "wake" and not run.wake_row:
                    data["wake"] = True
                    run.wake_row = True
                rows.insert(at, {"id": closed, "session_id": run.session_id, "role": "assistant", "created": time.time(), "run_id": run.id,
                                 "joined_run_id": None, "data": data})
                run.parts = []
                run.message_id = new_id("msg")
            run.publish("message.joined", {"joined_run_id": item["run_id"], "user_message_id": item["user_message_id"], "message_id": closed,
                                           "output": output, "next_message_id": run.message_id})
            texts.append(item["text"])
        return texts

    def requeue_joins(self, run):
        while run.joins:
            item = run.joins.pop(0)
            followup = Run(self, run.session_id, item["text"], item["attachments"], behaviour_of(item["text"]), topic_of(item["text"]), run.language)
            followup.user_message_id = item["user_message_id"]
            for row in self.messages[run.session_id]:
                if row["id"] == item["user_message_id"]:
                    row["run_id"] = followup.id
                    row["joined_run_id"] = None
            self.joined.pop(item["run_id"], None)
            self.runs[followup.id] = followup
            run.publish("message.requeued", {"followup_run_id": followup.id, "user_message_id": item["user_message_id"]})
            followup.publish("run.created", {"session_id": run.session_id, "user_message_id": item["user_message_id"]})
            followup.publish("run.queued", {})
            self.enqueue(followup)

    def touch(self, session_id, at=None):
        self.sessions[session_id]["updated"] = at or time.time()

    def live_runs(self, session_id):
        runs = sorted((run for run in self.runs.values() if run.session_id == session_id and not run.done), key=lambda run: run.created)
        return [{"run_id": run.id, "status": STATUS.get(run.status, run.status), "kind": run.kind} for run in runs]

    def session_json(self, row, runs=True):
        preview = ""
        for item in reversed(self.messages[row["id"]][-12:]):
            data = item["data"]
            if data.get("service"):
                continue
            preview = data.get("text") or "".join(part.get("text", "") for part in data.get("parts") or [] if part.get("type") == "text")
            break
        found = {
            "id": row["id"],
            "session_id": row["id"],
            "object": "hermes.session",
            "title": row.get("title") or "",
            "preview": " ".join(preview.split())[:200],
            "source": "api_server",
            "started_at": row["created"],
            "last_active": row["updated"],
            "updated_at": row["updated"],
            "pinned": row["pinned"],
            "archived": row["archived"],
            "hidden": row["hidden"],
            "unread": row["unread"],
            "message_count": len(self.messages[row["id"]]),
            "model": LEVELS.get(row.get("level") or ""),
            "level": row.get("model"),
            "effort": row.get("effort"),
            "background": list(self.background.get(row["id"], [])),
            "project_id": row.get("project_id"),
            "group_id": row.get("group_id"),
            "group_by": row.get("group_by"),
        }
        if runs:
            found["runs"] = self.live_runs(row["id"])
        return found

    def sessions_sorted(self):
        return sorted((row for row in self.sessions.values() if not row["deleted"]), key=lambda row: row["updated"], reverse=True)

    def history(self, session_id, language, base=""):
        rows = []
        for row in self.messages[session_id]:
            data = row["data"]
            if row["role"] == "user":
                item = {"id": row["id"], "session_id": session_id, "role": "user", "content": data.get("text") or "",
                        "attachments": [self.attachment_json(entry, base) for entry in data.get("attachments") or []],
                        "created_at": row["created"], "timestamp": row["created"]}
                item["run_id"] = row["run_id"]
                if row.get("joined_run_id"):
                    item["joined_run_id"] = row["joined_run_id"]
                rows.append(item)
                continue
            tools = [part for part in data.get("parts") or [] if part.get("type") == "tool"]
            item = {
                "id": row["id"],
                "session_id": session_id,
                "role": "assistant",
                "content": "".join(part.get("text", "") for part in data.get("parts") or [] if part.get("type") == "text"),
                "attachments": [self.attachment_json(entry, base) for entry in data.get("files") or [] if isinstance(entry, dict) and entry.get("chat_file")],
                "created_at": row["created"],
                "timestamp": row["created"],
                "run_id": row["run_id"],
            }
            if data.get("wake"):
                item["wake"] = True
            if data.get("limit"):
                item["limit"] = data["limit"]
            prompts = history_prompts(data)
            if prompts:
                item["prompts"] = prompts
            if tools:
                item["tool_calls"] = [
                    {"id": tool["id"], "type": "function",
                     "function": {"name": tool.get("label") or tool.get("name"), "arguments": json.dumps({"preview": tool.get("preview") or ""}, ensure_ascii=False)}}
                    for tool in tools
                ]
            rows.append(item)
            for tool in tools:
                rows.append({
                    "id": f"{row['id']}.{tool['id']}",
                    "session_id": session_id,
                    "role": "tool",
                    "tool_call_id": tool["id"],
                    "tool_name": tool.get("label") or tool.get("name"),
                    "content": (tool.get("preview") or "") if tool.get("status") != "failed" else "",
                    "error": TOOL_ERROR.get(language, "ошибка") if tool.get("status") == "failed" else None,
                    "created_at": row["created"],
                    "timestamp": row["created"],
                })
        return rows

    def start(self, session, text, attachments=None, language="ru", behaviour=None, topic=None, ago=0.0, level=None, effort=None):
        for other in self.runs.values():
            if other.session_id == session["id"] and not other.done:
                for prompt in other.prompts.values():
                    if not prompt.done:
                        prompt.done, prompt.value = True, None
        run = Run(self, session["id"], text, attachments or [], behaviour or behaviour_of(text), topic or topic_of(text), language)
        if self.refuse and not behaviour:
            run.behaviour, run.refusal, self.refuse = "limit", self.refuse, None
        run.level = level if level in LEVELS else session.get("model") or self.level
        run.effort = self.chat_effort(session, run.level, effort)
        run.ago = ago
        run.created = time.time() - ago
        run.user_message_id = new_id("msg")
        self.add_message(run.user_message_id, session["id"], "user", {"text": text, "attachments": attachments or []}, run_id=run.id, created=run.created)
        self.touch(session["id"], run.created)
        self.runs[run.id] = run
        run.publish("run.created", {"session_id": session["id"], "user_message_id": run.user_message_id})
        self.notify({"event": "run.created", "session_id": session["id"], "run_id": run.id, "kind": run.kind})
        if self.chat_holder.get(session["id"]) or self.slots_locked():
            run.publish("run.queued", {})
        self.enqueue(run)
        if run.status == "queued":
            run.ago = 0.0
        COND.notify_all()
        return run

    def slots_locked(self):
        return len(self.slot_holders) >= self.person_runs or bool(self.slot_waiters)

    def enqueue(self, run):
        if not self.chat_holder.get(run.session_id):
            self.chat_holder[run.session_id] = run.id
            self.want_slot(run)
        else:
            self.chat_waiters[run.session_id].append(run.id)

    def want_slot(self, run):
        if not self.slots_locked():
            self.grant(run)
        else:
            self.slot_waiters.append(run.id)

    def grant(self, run):
        self.slot_holders.add(run.id)
        if run.cancelled:
            self.finish(run, "cancelled")
            self.release(run)
            return
        run.status = "running"
        run.started = time.time() - run.ago
        run.publish("run.started", {})
        threading.Thread(target=work, args=(run,), daemon=True).start()

    def release(self, run):
        if run.id in self.slot_holders:
            self.slot_holders.discard(run.id)
            while self.slot_waiters and len(self.slot_holders) < self.person_runs:
                self.grant(self.runs[self.slot_waiters.popleft()])
        elif run.id in self.slot_waiters:
            self.slot_waiters.remove(run.id)
        waiters = self.chat_waiters[run.session_id]
        if self.chat_holder.get(run.session_id) == run.id:
            self.chat_holder[run.session_id] = None
            if waiters:
                following = self.runs[waiters.popleft()]
                self.chat_holder[run.session_id] = following.id
                self.want_slot(following)
        elif run.id in waiters:
            waiters.remove(run.id)

    def finish(self, run, status):
        if run.done:
            return
        self.requeue_joins(run)
        if run.started:
            output = run.text_so_far()
            run.usage = {"input_tokens": 1800 + 3 * len(run.text), "output_tokens": max(1, len(output) // 3),
                         "duration_ms": int((time.time() - run.started) * 1000)}
        if run.parts or status != "cancelled":
            data = {"parts": run.parts, "files": [], "model": LEVELS.get(run.level), "status": status, "usage": run.usage}
            if run.kind == "wake" and not run.wake_row:
                data["wake"] = True
            if run.limit:
                data["limit"] = run.limit
            self.add_message(run.message_id, run.session_id, "assistant", data, run_id=run.id)
            self.touch(run.session_id)
            session = self.sessions[run.session_id]
            if run.kind == "wake" and run.parts:
                session["unread"] = True
            session["level"] = run.level
            if not session.get("title"):
                first = next((row["data"].get("text") for row in self.messages[run.session_id] if row["role"] == "user"), "") or ""
                session["title"] = short(first, 48) or None
        run.status = status
        run.finished = time.time()
        run.background = list(self.background.get(run.session_id, []))
        run.publish(f"run.{status}", {"message_id": run.message_id, "files": [], "output": run.text_so_far(), "usage": run.usage,
                                      "error": "limit" if run.limit else None, "limit": run.limit, "background": run.background})
        self.notify({"event": "run.finished", "session_id": run.session_id, "run_id": run.id, "kind": run.kind, "status": status})
        if run.limit:
            self.exhaust(run.limit)

    def stop(self, run):
        run.cancelled = True
        for prompt in run.prompts.values():
            if not prompt.done:
                prompt.done, prompt.value = True, None
        if run.status == "queued":
            self.release(run)
            self.finish(run, "cancelled")
        COND.notify_all()

    def answer(self, run, prompt_id, value):
        prompt = run.prompts.get(prompt_id)
        if not prompt or prompt.done:
            return False
        prompt.done, prompt.value = True, value
        COND.notify_all()
        return True

    def abandon(self):
        for run in self.runs.values():
            run.abandoned = True
            for prompt in run.prompts.values():
                prompt.done = True
        COND.notify_all()

    def summary(self):
        runs = []
        for run in sorted(self.runs.values(), key=lambda item: item.created):
            runs.append({
                "run_id": run.id,
                "session_id": run.session_id,
                "status": STATUS.get(run.status, run.status),
                "behaviour": run.behaviour,
                "text": run.text,
                "steps": run.steps,
                "events": len(run.events),
                "released": run.released,
                "kind": run.kind,
                "pending": [dict(prompt.payload, kind="approval" if prompt.kind == "approval" else "clarify")
                            for prompt in run.prompts.values() if not prompt.done],
                "output": run.text_so_far() if run.done else None,
                "created": run.created,
                "level": run.level,
                "effort": run.effort,
            })
        return {
            "scenario": self.scenario,
            "display": self.display,
            "listeners": self.listeners,
            "person_runs": self.person_runs,
            "running": sum(1 for run in self.runs.values() if run.status in ("running", "waiting")),
            "join": self.join,
            "hold_joins": self.hold_joins,
            "pending_joins": sum(len(run.joins) for run in self.runs.values()),
            "start_delay": self.start_delay,
            "level": self.level,
            "efforts": dict(self.efforts),
            "limits": json.loads(json.dumps(self.limits)),
            "limits_enabled": self.limits_enabled,
            "limits_refreshes": self.limits_refreshes,
            "timezone": self.timezone,
            "connections": [dict(item) for item in self.connections],
            "connection_callbacks": list(self.connection_callbacks),
            "sessions": [dict(self.session_json(row), message_ids=[item["id"] for item in self.messages[row["id"]]],
                              user_texts=[item["data"].get("text") or "" for item in self.messages[row["id"]] if item["role"] == "user"])
                         for row in self.sessions_sorted()],
            "runs": runs,
        }


def history_prompts(data):
    found, text = [], ""
    for part in data.get("parts") or []:
        kind = part.get("type")
        if kind == "text":
            text += part.get("text") or ""
            continue
        anchor = len(text)
        if kind == "approval":
            answered = part.get("answered", True)
            found.append({"prompt_id": part.get("id"), "kind": "approval", "description": part.get("description") or part.get("tool") or "",
                          "choices": part.get("choices") or ["once", "deny"], "multi_select": False,
                          "answer": part.get("choice") if answered else None, "state": "answered" if answered else "expired", "anchor": anchor})
        elif kind == "question":
            for item in part.get("items") or []:
                found.append({"prompt_id": item.get("id"), "kind": "clarify", "question": item.get("question") or "", "header": item.get("header") or "",
                              "choices": item.get("choices") or [], "multi_select": bool(item.get("multi_select")), "answer": item.get("answer"),
                              "state": "expired" if item.get("answer") is None else "answered", "anchor": anchor})
    return found


def work(run):
    try:
        script = Script(run)
        script.take_joins(early=True)
        PLAYS[run.behaviour](script)
        script.take_joins(final=True)
        with COND:
            run.closed = True
            if not run.abandoned:
                run.state.finish(run, "cancelled" if run.cancelled else "failed" if run.limit else "completed")
    except Cancelled:
        with COND:
            if not run.abandoned:
                run.state.finish(run, "cancelled")
    except Abandoned:
        return
    except Exception as failure:
        sys.stderr.write(f"run {run.id} failed: {failure!r}\n")
        with COND:
            if not run.abandoned and not run.done:
                run.add_text("Что-то сломалось на сервере. Повторите, пожалуйста, сообщение.")
                run.state.finish(run, "failed")
    finally:
        with COND:
            if not run.abandoned:
                run.state.release(run)
            COND.notify_all()


def seed_turn(state, session_id, at, question, answer, tools=(), reasoning=None):
    run_id = new_id("run")
    state.add_message(new_id("msg"), session_id, "user", {"text": question, "attachments": []}, run_id=run_id, created=at)
    parts = []
    if reasoning:
        parts.append({"type": "reasoning", "text": reasoning})
    for name, preview in tools:
        parts.append({"type": "tool", "id": "toolu_" + uuid.uuid4().hex[:24], "name": name, "input": {}, "status": "completed",
                      "label": LABELS["ru"].get(name, name), "preview": preview})
    parts.append({"type": "text", "text": answer})
    state.add_message(new_id("msg"), session_id, "assistant", {"parts": parts, "files": [], "model": "Opus", "status": "completed",
                                                                "usage": None}, run_id=run_id, created=at + 25)


def seed_chat(state, session_id, title, minutes_ago, turns, project_id=None):
    now = time.time()
    created = now - minutes_ago * 60 - 600
    row = state.add_session(session_id, title, created, project_id)
    row["level"] = "opus"
    at = created + 60
    for turn in turns:
        seed_turn(state, session_id, at, *turn)
        at += 120
    row["updated"] = now - minutes_ago * 60
    return row


def scenario_probe(state):
    seed_chat(state, "ses_one", "Разбор логов сервера", 10, [
        ("Почему ночью растёт время ответа API?",
         "Скорее всего, мешает ночной бэкап базы: он блокирует таблицы с 03:00. Пришлите логи — проверю.",
         [("Grep", "slow query за ночь")]),
    ])
    seed_chat(state, "ses_two", "Планы на выходные", 60, [
        ("Куда сходить в субботу, если весь день дождь?",
         "Подойдут музеи и крытые рынки: художественный музей, планетарий и фудкорт у вокзала — всё под крышей и рядом с метро."),
    ])
    seed_chat(state, "ses_three", "Перевод письма в банк", 26 * 60, [
        ("Переведи на английский: «Прошу закрыть мой счёт с 1 декабря».", "Please close my account as of December 1."),
    ])


def scenario_shots(state):
    seed_chat(state, "ses_work", "Отчёт по продажам за ноябрь", 30, [
        ("Какие метрики включить в ежемесячный отчёт по продажам для руководства?",
         "Для руководства хватит шести метрик, остальное лучше вынести в приложение.\n\n"
         "1. **Выручка** и её динамика к прошлому месяцу.\n"
         "2. **Средний чек** и число чеков.\n"
         "3. **Топ-5 товаров** по выручке.\n"
         "4. **Доля возвратов.**\n"
         "5. **Выполнение плана** по регионам.\n"
         "6. **Прогноз** на следующий месяц.\n\n"
         "Пришлите выгрузку из CRM — соберу отчёт по этой структуре.",
         (), "Руководству важны итоги и динамика, детали — в приложение."),
    ])
    seed_chat(state, "ses_ask", "Поздравление команды с Новым годом", 3, [])
    seed_shelf(state)
    sessions = state.sessions
    work = state.start(sessions["ses_work"], "Выгрузки из CRM за октябрь и ноябрь положил в папку reports. Собери отчёт по этой структуре и сравни месяцы.",
                       behaviour="hold", topic="sales", ago=16)
    if state.join:
        state.join_run(work, "алё, ты тут?", [])
    else:
        state.start(sessions["ses_work"], "алё, ты тут?", behaviour="short", topic="generic", ago=5)
    state.start(sessions["ses_ask"], "Напиши поздравление команде с Новым годом для общего чата, нас человек сорок.",
                behaviour="question", topic="greeting", ago=40)
    state.start(sessions["ses_trip"], "Да, собери подробный маршрут: поезда, отели до 120 € за ночь и общий бюджет.",
                behaviour="hold", topic="trip", ago=90)
    state.start(sessions["ses_contract"], "Да, подготовь протокол разногласий с этими правками.", behaviour="hold", topic="contract", ago=25)
    state.start(sessions["ses_python"], "Добавь выгрузку расхождений в Excel, по листу на каждый месяц.", behaviour="short", topic="generic")


def seed_shelf(state):
    seed_chat(state, "ses_trip", "Маршрут по Португалии на 10 дней", 50, [
        ("Хотим в Португалию на 10 дней в мае, вдвоём. С чего начать?",
         "Май — отличное время: уже тепло, но ещё без летних толп.\n\n"
         "Предлагаю связку **Лиссабон → Порту → Алгарве**:\n"
         "- 4 дня в Лиссабоне с поездкой в Синтру;\n"
         "- 3 дня в Порту и долине Дору;\n"
         "- 3 дня на побережье Алгарве.\n\n"
         "Могу собрать подробный маршрут с бюджетом и бронями.",
         [("WebSearch", "погода в Португалии в мае")]),
    ])
    seed_chat(state, "ses_contract", "Проверка договора аренды офиса", 3 * 60, [
        ("Проверь пункт 7.2 договора аренды: арендодатель может поднимать ставку на 15 % раз в полгода. Это нормально?",
         "Нет, это заметно выше рынка. Обычно ставку индексируют раз в год и в пределах инфляции или 5–7 %.\n\n"
         "**Что предложить арендодателю:**\n"
         "- индексацию не чаще раза в год;\n"
         "- потолок — индекс потребительских цен плюс 2 %;\n"
         "- уведомление за 60 дней.\n\n"
         "Если хотите, подготовлю протокол разногласий с этими правками.",
         [("Read", "договор_аренды_офиса.pdf")]),
    ])
    seed_chat(state, "ses_python", "Скрипт для сверки платежей", 26 * 60, [
        ("Нужен скрипт на Python: сверить выписку банка в CSV с платежами из 1С и показать расхождения.",
         "Вот рабочий вариант — сравнивает по номеру платёжки и сумме:\n\n"
         "```python\n"
         "import pandas as pd\n\n"
         "bank = pd.read_csv(\"bank.csv\", parse_dates=[\"date\"])\n"
         "erp = pd.read_csv(\"erp.csv\", parse_dates=[\"date\"])\n\n"
         "merged = bank.merge(erp, on=[\"number\", \"amount\"], how=\"outer\", indicator=True)\n"
         "print(merged[merged[\"_merge\"] != \"both\"])\n"
         "```\n\n"
         "Строки `left_only` есть только в банке, `right_only` — только в 1С.",
         [("Write", "reconcile.py"), ("Bash", "Проверяю скрипт на тестовых данных")]),
    ])
    seed_chat(state, "ses_english", "Письмо партнёру на английском", 2 * 24 * 60, [
        ("Переведи на английский, деловой стиль: «Спасибо за встречу. Пришлём коммерческое предложение до пятницы».",
         "Thank you for the meeting today. We will send you our commercial proposal by Friday.\n\n"
         "Если нужно мягче: *We appreciated the conversation and will follow up with a proposal by the end of the week.*"),
    ])
    seed_chat(state, "ses_okr", "OKR отдела продаж на первый квартал", 5 * 24 * 60, [
        ("Помоги сформулировать OKR для отдела продаж на первый квартал.",
         "**Цель:** выйти на устойчивый рост в B2B.\n\n"
         "- **KR1:** выручка B2B плюс 20 % к IV кварталу.\n"
         "- **KR2:** 15 новых корпоративных клиентов.\n"
         "- **KR3:** цикл сделки — с 45 до 30 дней.\n\n"
         "Каждый KR измерим и проверяется в CRM без ручных подсчётов."),
    ])


def scenario_background(state):
    now = time.time()
    build = seed_chat(state, "ses_build", "Релизная сборка приложения", 4, [
        ("Собери релизную сборку и прогони все тесты.",
         "Запустил в фоне: сборка проекта (npm run build). Это займёт несколько минут — напишу, когда закончится.",
         [("Bash", "Запускаю сборку в фоне")], "Это надолго, запущу в фоне и вернусь, когда закончится."),
    ])
    state.add_background(build["id"], "Сборка проекта (npm run build)", now - 252)
    export = seed_chat(state, "ses_export", "Выгрузка отчётов за год", 1, [
        ("Выгрузи все отчёты за год в один архив.",
         "Запустил в фоне: выгрузка отчётов за год. Это займёт несколько минут — напишу, когда закончится.",
         [("Bash", "Запускаю выгрузку в фоне")]),
    ])
    parts = [{"type": "reasoning", "text": "Выгрузка закончилась, проверю архив."},
             {"type": "tool", "id": "toolu_" + uuid.uuid4().hex[:24], "name": "Read", "input": {}, "status": "completed", "label": LABELS["ru"]["Read"],
              "preview": "exports/reports_2026.zip"},
             {"type": "text", "text": "Выгрузка закончилась: 12 отчётов за год в архиве reports_2026.zip, 48 МБ.\n\n"
                                      "- **Пропусков нет:** все месяцы на месте.\n"
                                      "- **Самый большой отчёт** — декабрьский, 9 МБ."}]
    state.add_message(new_id("msg"), export["id"], "assistant", {"parts": parts, "files": [], "model": "Opus", "status": "completed", "usage": None, "wake": True},
                      run_id=new_id("run"), created=now - 60)
    export["unread"] = True
    tests = seed_chat(state, "ses_tests", "Тесты платёжного модуля", 25, [
        ("Прогони тесты платёжного модуля и линтер, это долго.",
         "Запустил в фоне две команды: тесты и линтер. Напишу, когда обе закончатся.",
         [("Bash", "Запускаю тесты в фоне"), ("Bash", "Запускаю линтер в фоне")]),
    ])
    state.add_background(tests["id"], "Прогон тестов (npm test)", now - 1500)
    state.add_background(tests["id"], "Линтер (npm run lint)", now - 1490)
    seed_shelf(state)
    state.events.clear()


MAC_FOLDERS = [("f1", "Shop", "/Users/andrei/Projects/Shop"), ("f2", "Договоры", "/Users/andrei/Documents/Договоры"),
               ("f3", "Ремонт", "/Users/andrei/Documents/Ремонт")]


def scenario_projects(state):
    scenario_probe(state)
    state.add_mac("2", "MacBook Air", MAC_FOLDERS)


PRICE_CSV = """Товар;Закупка, €;Цена, €;Остаток
Эфиопия Иргачеффе, 1 кг;18,40;25,00;42
Колумбия Супремо, 1 кг;15,20;20,50;65
Бразилия Сантос, 1 кг;12,80;17,50;80
Кофемашина Lelit Anna;310,00;418,50;6
Кемекс на 6 чашек;32,00;43,00;14
"""

SUPPLIERS_MD = """# Поставщики

- **Kawa Import, Варшава** — зерно, поставка раз в две недели, оплата 14 дней.
- **Lelit Italia** — кофемашины, предоплата 50 %, срок 3–4 недели.
- **Chemex Corp** — посуда, только через дистрибьютора.
"""

ESTIMATE_CSV = """Помещение;Работы, ₽;Материалы, ₽
Кухня;180 000;240 000
Ванная;150 000;210 000
Комната;120 000;160 000
Коридор;60 000;70 000
Итого;510 000;680 000
"""

WORDS_MD = """# Слова недели

- **to touch base** — коротко созвониться, свериться
- **a heads-up** — предупреждение заранее
- **to follow up** — вернуться к вопросу, напомнить
- **ballpark figure** — примерная цифра
"""


BUILD_GROUPS = [("grp_tetris", "Тетрис"), ("grp_seasons", "Русские сезоны"), ("grp_shakhovskaya", "Шаховская"), ("grp_tax", "Налоговая"),
                ("grp_kvm", "Метроном КВМ"), ("grp_molokovo", "Молоково")]

BUILD_CHATS = [
    ("ses_advance", None, "Счёт на аванс по Шаховской", 40,
     "Выставь счёт на аванс по Шаховской, 30 % от договора.",
     "Готово, счёт лежит в папке. Проверьте реквизиты заказчика перед отправкой."),
    ("ses_glass", "grp_tetris", "Сумма за стеклопакеты с царапинами", 55,
     "Посчитай сумму за стеклопакеты с царапинами по всем четырём расчётам Тетриса.",
     "Изучаю четыре расчёта по Тетрису построчно, отбираю позиции с царапинами — ответ будет через несколько минут."),
    ("ses_tetris_report", "grp_tetris", "Тетрис: разбор работы и мини-отчёт", 3 * 24 * 60 + 200,
     "Разбери фото с Тетриса и сделай мини-отчёт.",
     "Фото разобрал: шесть квартир, 14 пар «до/после». Сверяю пары между собой и собираю отчёт."),
    ("ses_seasons", "grp_seasons", "Гарантийное письмо и пропуск для Русских сезонов", 26 * 60,
     "Нужно гарантийное письмо и пропуск на объект Русские сезоны.",
     "PDF письма готов и лежит в папке. Черновик письма — в «Черновиках»."),
    ("ses_ks", "grp_shakhovskaya", "КС по Шаховской", 3 * 24 * 60,
     "Собери КС-2 и КС-3 по Шаховской.",
     "Собираю КС-2 и КС-3 по согласованному объёмнику (143 шт., 428 м²), дальше сделаю PDF и пришлю."),
    ("ses_volumes", "grp_shakhovskaya", "Объёмы Шаховская: от Окна-Магнит к заказчику", 6 * 24 * 60,
     "Подготовь письмо заказчику с объёмами по Шаховской.",
     "Письмо заказчику уже готово и лежит в «Черновиках». Осталось открыть его и нажать «Отправить»."),
    ("ses_opr", "grp_shakhovskaya", "Редактируем ОПР Шаховской", 6 * 24 * 60 + 90,
     "Отредактируй ОПР по Шаховской.",
     "Ищу в прошлой переписке и заметках, как правильно обращаться к заказчику и о чём он писал."),
    ("ses_tax", "grp_tax", "Требование ИФНС по ИП за 2025 год", 3 * 24 * 60 + 300,
     "Пришло требование из ИФНС за 2025 год, помоги ответить.",
     "Ответ на требование готов: пояснения по трём пунктам и список документов, которые нужно приложить."),
    ("ses_kvm_fronts", "grp_kvm", "Письмо Метроном КВМ-02 о фронтах", 4 * 24 * 60,
     "Напиши письмо Метроному о готовности фронтов на КВМ-02.",
     "Письмо готово: перечислил готовые фронты по секциям и попросил подтвердить сроки монтажа."),
    ("ses_kvm_volume", "grp_kvm", "Расчёт объёма КВМ-01 первый этаж", 7 * 24 * 60,
     "Посчитай объём по КВМ-01, первый этаж.",
     "Первый этаж КВМ-01: 86 конструкций, 214 м². Таблица в папке проекта."),
    ("ses_kvm_frames", "grp_kvm", "Письмо о согласовании уменьшения каркасов КВМ-02", 8 * 24 * 60,
     "Нужно письмо о согласовании уменьшения каркасов на КВМ-02.",
     "Черновик письма готов, приложил расчёт разницы по каркасам."),
    ("ses_facades", "grp_molokovo", "Посчитай фасады по проекту Молоково", 5 * 24 * 60,
     "Посчитай фасады по проекту Молоково.",
     "Фасады по проекту: 312 м² остекления, 48 конструкций. Разбивка по осям в таблице."),
    ("ses_kp", "grp_molokovo", "Оформление КП «Молоково» по шаблону", 9 * 24 * 60,
     "Оформи КП по Молоково по нашему шаблону.",
     "КП оформлено по шаблону и лежит в папке проекта."),
]


def seed_build(state, now):
    build = state.add_project("Стройка", "Строительные объекты: сметы, письма, акты и отчёты.",
                              "Отвечай коротко и по делу. Суммы в рублях с НДС.\nПисьма заказчикам — официальным тоном.",
                              project_id="prj_build000000000000000000", created=now - 60 * 86400)
    for index, (group_id, name) in enumerate(BUILD_GROUPS):
        state.add_group(build, name, group_id=group_id, created=now - (50 - index) * 86400)
    for session_id, group_id, title, minutes, question, answer in BUILD_CHATS:
        row = seed_chat(state, session_id, title, minutes, [(question, answer)], project_id=build["id"])
        row["group_id"] = group_id
        row["group_by"] = "person" if group_id else None
    state.sessions["ses_tax"]["unread"] = True
    state.add_background("ses_glass", "Сверка расчётов по Тетрису", now - 300)
    build["updated"] = now - 30 * 86400
    state.events.clear()


def scenario_projects_shots(state):
    state.add_mac("2", "MacBook Air", MAC_FOLDERS)
    now = time.time()
    shop = state.add_project("Магазин", "Интернет-магазин кофе и склад в Варшаве",
                             "Отвечай коротко и по делу. Цены всегда в евро.\n"
                             "Магазин продаёт зерновой кофе и кофемашины, склад в Варшаве.\n"
                             "Отчёты оформляй таблицей: товар, продажи, остаток.",
                             project_id="prj_shop0000000000000000000", created=now - 20 * 86400)
    state.put_skill(shop, "weekly-report", "Еженедельный отчёт по продажам: выручка, топ товаров и остатки на складе",
                    "Собери продажи за последние 7 дней из выгрузки в папке Shop/exports.\n\n1. Выручка и число заказов.\n2. Топ-5 товаров.\n3. Остатки ниже 10 штук.",
                    files=["scripts/report.py"], at=now - 6 * 86400)
    state.put_skill(shop, "price-check", "Сверяет цены конкурентов с нашим прайсом и предлагает правки",
                    "Найди цены тех же товаров у трёх конкурентов и сравни с прайсом проекта. Предложи новую цену, если разница больше 10 %.",
                    at=now - 4 * 86400)
    shop["folders"] = [{"mac": "2", "folder": "f1"}]
    state.put_file(shop, "Прайс зима 2026.csv", PRICE_CSV.encode(), at=now - 5 * 86400)
    state.put_file(shop, "Логотип.png", logo_png(), at=now - 19 * 86400)
    state.put_file(shop, "Поставщики.md", SUPPLIERS_MD.encode(), at=now - 12 * 86400)
    shop["updated"] = now - 2 * 86400

    flat = state.add_project("Ремонт квартиры", "Двушка на Петроградской, сдача в марте",
                             "Бюджет — 1,2 млн ₽, всё сверх него согласуй со мной.\n"
                             "Сроки: черновые работы до конца января, сдача — 15 марта.",
                             project_id="prj_flat0000000000000000000", created=now - 40 * 86400)
    state.put_skill(flat, "smeta", "Считает смету по помещениям: работы и материалы с запасом 10 %",
                    "Для каждого помещения посчитай работы и материалы, добавь 10 % запаса и сравни с бюджетом проекта.", at=now - 30 * 86400)
    flat["folders"] = [{"mac": "2", "folder": "f3"}]
    state.put_file(flat, "План кухни.png", plan_png(), at=now - 35 * 86400)
    state.put_file(flat, "Смета.csv", ESTIMATE_CSV.encode(), at=now - 10 * 86400)
    flat["updated"] = now - 10 * 86400

    english = state.add_project("Английский", "Разговорная практика перед поездкой в Лондон",
                                "Говори со мной по-английски и исправляй ошибки.\nНовые слова собирай в карточки.",
                                project_id="prj_english0000000000000000", created=now - 15 * 86400)
    state.put_skill(english, "vocabulary-cards", "Делает карточки со словами из разговора: слово, перевод, пример",
                    "Выбери из разговора 5–10 новых слов и сделай карточки: слово, перевод, пример из нашего диалога.", at=now - 14 * 86400)
    state.put_file(english, "Слова недели.md", WORDS_MD.encode(), at=now - 3 * 86400)
    english["updated"] = now - 3 * 86400

    seed_chat(state, "ses_prices", "Цены на зимнюю коллекцию", 25, [
        ("Посчитай новые цены на зимнюю коллекцию: наценка 35 %, округли до 0,50 €.",
         "Готово, взял закупочные цены из прайса проекта:\n\n"
         "| Товар | Закупка | Цена |\n"
         "|---|---|---|\n"
         "| Эфиопия Иргачеффе, 1 кг | 18,40 € | 25,00 € |\n"
         "| Колумбия Супремо, 1 кг | 15,20 € | 20,50 € |\n"
         "| Бразилия Сантос, 1 кг | 12,80 € | 17,50 € |\n"
         "| Кемекс на 6 чашек | 32,00 € | 43,00 € |\n\n"
         "Новые цены дописал в «Прайс зима 2026.csv» в файлах проекта.",
         [("Read", "Прайс зима 2026.csv"), ("Bash", "Считаю цены с наценкой 35 %")],
         "Цены в евро, как просит проект. Беру закупку из прайса."),
        ("А у конкурентов сейчас дороже?",
         "Сверил по скиллу **price-check** с тремя магазинами:\n\n"
         "- **Иргачеффе:** у них 26–28 €, мы дешевле на 1–3 €.\n"
         "- **Колумбия:** 19,90–21 €, мы в середине.\n"
         "- **Кемекс:** 39 € у всех трёх — наша цена на 4 € выше, предлагаю 39,50 €.\n\n"
         "Остальное можно оставить как есть.",
         [("WebSearch", "Ethiopia Yirgacheffe 1kg цена Польша"), ("WebSearch", "Chemex 6 cup цена Польша")]),
    ], project_id=shop["id"])
    seed_chat(state, "ses_weekly", "Отчёт за 1–7 декабря", 26 * 60, [
        ("Сделай еженедельный отчёт.",
         "Отчёт за 1–7 декабря по скиллу **weekly-report**:\n\n"
         "| Товар | Продажи | Остаток |\n"
         "|---|---|---|\n"
         "| Колумбия Супремо | 1 240 € | 65 |\n"
         "| Эфиопия Иргачеффе | 980 € | 42 |\n"
         "| Кофемашина Lelit Anna | 837 € | 6 |\n\n"
         "Выручка 4 120 €, плюс 9 % к прошлой неделе. Lelit осталось 6 штук — пора заказывать.",
         [("Read", "Shop/exports/orders_week49.csv"), ("Bash", "python scripts/report.py --week 49")]),
    ], project_id=shop["id"])
    seed_chat(state, "ses_supplier", "Ответ поставщику про задержку", 3 * 24 * 60, [
        ("Kawa Import опять задерживает поставку на неделю. Напиши им вежливо, но твёрдо.",
         "Вот текст:\n\n"
         "Добрый день! Поставка по заказу №418 задерживается уже вторую неделю, и это срывает наши продажи к праздникам. "
         "Прошу подтвердить новую дату до пятницы. Если сроки снова сдвинутся, нам придётся искать второго поставщика."),
    ], project_id=shop["id"])
    seed_chat(state, "ses_kitchen", "Смета на кухню", 2 * 60, [
        ("Посчитай кухню: фартук из плитки, ламинат, потолок и электрика.",
         "Смета на кухню с запасом 10 %:\n\n"
         "- **Работы:** 180 000 ₽.\n"
         "- **Материалы:** 240 000 ₽.\n"
         "- **Итого:** 420 000 ₽, это 35 % бюджета проекта.\n\n"
         "Вместе с остальными помещениями выходит 1,19 млн ₽ — укладываемся в 1,2 млн, но запаса почти нет.",
         [("Read", "Ремонт/план_кухни.pdf"), ("Bash", "Считаю смету по скиллу smeta")]),
    ], project_id=flat["id"])
    seed_chat(state, "ses_tiles", "Плитка для ванной", 2 * 24 * 60, [
        ("Какую плитку взять в ванную, чтобы не скользила?",
         "Берите плитку с классом противоскольжения **R10** или выше для пола и матовую глазурь. "
         "Для стен подойдёт любая, но светлая визуально расширит маленькую ванную."),
    ], project_id=flat["id"])
    seed_chat(state, "ses_smalltalk", "Small talk at a conference", 5 * 60, [
        ("How to start a conversation at a conference coffee break?",
         "Try something simple and open: *“Which talk did you like most so far?”*\n\n"
         "Small fix: say **“at a coffee break”**, not “on a coffee break”. I added *to touch base* and *a heads-up* to your cards."),
    ], project_id=english["id"])
    seed_build(state, now)
    seed_chat(state, "ses_trip", "Маршрут по Португалии на 10 дней", 50, [
        ("Хотим в Португалию на 10 дней в мае, вдвоём. С чего начать?",
         "Май — отличное время: уже тепло, но ещё без летних толп.\n\n"
         "Предлагаю связку **Лиссабон → Порту → Алгарве**:\n"
         "- 4 дня в Лиссабоне с поездкой в Синтру;\n"
         "- 3 дня в Порту и долине Дору;\n"
         "- 3 дня на побережье Алгарве.",
         [("WebSearch", "погода в Португалии в мае")]),
    ])
    seed_chat(state, "ses_gift", "Подарок маме на Новый год", 20 * 60, [
        ("Что подарить маме на Новый год, она любит сад и книги?",
         "Подойдут красивая книга о садовом дизайне, набор семян редких томатов или сертификат в ботанический сад на весну."),
    ])
    seed_chat(state, "ses_english", "Письмо партнёру на английском", 2 * 24 * 60, [
        ("Переведи на английский, деловой стиль: «Спасибо за встречу. Пришлём коммерческое предложение до пятницы».",
         "Thank you for the meeting today. We will send you our commercial proposal by Friday."),
    ])


PERF_ANSWERS = [
    "## Что видно на фото\n\n"
    "Судя по снимку, это **кирпичная стена с высолами**: белый налёт выступает по швам и в нижней части кладки.\n\n"
    "### Почему так бывает\n\n"
    "1. Вода поднимается из фундамента по капиллярам и выносит соли.\n"
    "2. Раствор с добавками против замерзания даёт налёт в первые годы.\n"
    "3. Протекает отлив или водосток над этим участком.\n\n"
    "### Что делать\n\n"
    "- Сначала найти и убрать источник влаги: проверить отлив, водосток и отмостку.\n"
    "- Высушить стену хотя бы месяц, затем снять налёт жёсткой щёткой **без воды**.\n"
    "- Обработать очистителем высолов и пропитать гидрофобизатором.\n\n"
    "Если налёт вернётся через сезон, значит, вода всё ещё идёт снизу и нужна отсечная гидроизоляция.",
    "Вот скрипт, который соберёт отчёт из этих выгрузок. Он читает все CSV из папки, сводит продажи по месяцам и сохраняет Excel с листом на каждый месяц.\n\n"
    "```python\nimport csv\nimport pathlib\nfrom collections import defaultdict\n\nfrom openpyxl import Workbook\n\n"
    "ROOT = pathlib.Path(\"reports\")\n\n\ndef load(path):\n    with path.open(encoding=\"utf-8\") as handle:\n        for row in csv.DictReader(handle, delimiter=\";\"):\n"
    "            yield row[\"month\"], row[\"sku\"], float(row[\"revenue\"].replace(\",\", \".\"))\n\n\n"
    "def main():\n    months = defaultdict(lambda: defaultdict(float))\n    for path in sorted(ROOT.glob(\"*.csv\")):\n        for month, sku, revenue in load(path):\n"
    "            months[month][sku] += revenue\n    book = Workbook()\n    book.remove(book.active)\n    for month, items in sorted(months.items()):\n"
    "        sheet = book.create_sheet(month)\n        sheet.append([\"Товар\", \"Выручка\"])\n        for sku, revenue in sorted(items.items(), key=lambda item: -item[1]):\n"
    "            sheet.append([sku, round(revenue, 2)])\n    book.save(ROOT / \"report.xlsx\")\n\n\nif __name__ == \"__main__\":\n    main()\n```\n\n"
    "Запустите `python3 report.py` из папки проекта. Если в выгрузках другой разделитель, поменяйте `delimiter` в функции `load`.",
    "Сравнил три варианта по цене, весу и автономности.\n\n"
    "| Модель | Цена | Вес | Батарея | Экран |\n|---|---|---|---|---|\n"
    "| MacBook Air 13 | 1 199 € | 1,24 кг | до 18 ч | 13,6\" |\n"
    "| MacBook Air 15 | 1 499 € | 1,51 кг | до 18 ч | 15,3\" |\n"
    "| MacBook Pro 14 | 1 999 € | 1,55 кг | до 22 ч | 14,2\" |\n\n"
    "Для поездок и работы с текстом хватит **Air 13**: он легче, а разница в автономности с Pro почти не ощущается. "
    "Pro имеет смысл, только если вы монтируете видео или держите открытыми десятки тяжёлых вкладок.\n\n"
    "> Совет: возьмите 16 ГБ памяти вместо 8 — это продлит жизнь ноутбуку на пару лет.",
    "На скриншоте ошибка сборки: Xcode не находит модуль `MarkdownUI`, потому что пакет не успел скачаться.\n\n"
    "Попробуйте по порядку:\n\n"
    "1. **File → Packages → Reset Package Caches.**\n"
    "2. Удалите папку `DerivedData`:\n"
    "   - откройте *Settings → Locations*;\n"
    "   - нажмите стрелку рядом с путём и удалите папку проекта.\n"
    "3. Соберите заново с чистого листа (`⇧⌘K`, затем `⌘B`).\n\n"
    "Если не поможет, пришлите полный лог из Report Navigator — там будет видно, на каком пакете всё падает.",
    "Короткий ответ: да, можно, но с оговорками.\n\n"
    "Договор аренды в Польше обычно позволяет съехать раньше срока, если в нём есть пункт о **расторжении с уведомлением** "
    "(чаще всего за один или три месяца). Если такого пункта нет, арендодатель вправе удержать залог.\n\n"
    "Что стоит сделать прямо сейчас:\n\n"
    "- найти в договоре раздел *Wypowiedzenie umowy*;\n"
    "- написать арендодателю письмо с датой выезда и просьбой вернуть залог;\n"
    "- сфотографировать квартиру при выезде и подписать протокол передачи.\n\n"
    "Пришлите фото договора — подскажу, какой пункт на что влияет.",
    "Сделал две картинки: график выручки по неделям и разбивку по категориям. Обе лежат в папке чата.\n\n"
    "Главное по цифрам:\n\n"
    "- выручка за ноябрь выросла на **12 %** к октябрю;\n"
    "- лучшая неделя — с 18 по 24 ноября, из-за распродажи;\n"
    "- кофемашины дают 41 % выручки, но только 9 % заказов.\n\n"
    "Если нужно, соберу из этого презентацию на пять слайдов.",
]
PERF_QUESTIONS = [
    "Что это за белый налёт на стене дома и как от него избавиться?",
    "Вот выгрузки из CRM за три месяца, напиши скрипт для отчёта",
    "Какой ноутбук взять для работы в поездках?",
    "Почему не собирается проект? Скрин ошибки ниже",
    "Можно ли съехать из квартиры раньше срока договора?",
    "Сделай графики по продажам за ноябрь",
]
PERF_LAYOUT = [("photo", 1, 0), ("photo", 3, 0), ("", 0, 0), ("shot", 2, 0), ("", 0, 0), ("shot", 1, 2)]


def perf_assets():
    found = {"photo": [], "shot": [], "chart": []}
    if ASSETS and os.path.isdir(ASSETS):
        for name in sorted(os.listdir(ASSETS)):
            kind = name.split("-", 1)[0]
            if kind in found:
                with open(os.path.join(ASSETS, name), "rb") as handle:
                    found[kind].append((name, handle.read()))
    for kind, colour in (("photo", (120, 150, 180)), ("shot", (236, 236, 240)), ("chart", (250, 244, 238))):
        if not found[kind]:
            found[kind] = [(f"{kind}-1.png", png(320, 240, lambda x, y, c=colour: (c[0], (c[1] + x) % 256, (c[2] + y) % 256)))]
    return found


def scenario_perf(state):
    assets = perf_assets()
    turns = int(os.environ.get("FAKE_PERF_TURNS") or 30)
    now = time.time()
    created = now - turns * 180 - 600
    row = state.add_session("ses_perf", "Длинный чат с картинками", created)
    row["level"] = "opus"
    used = {"photo": 0, "shot": 0, "chart": 0}

    def take(kind, at):
        pool = assets[kind]
        name, data = pool[used[kind] % len(pool)]
        used[kind] += 1
        stem, dot, ext = name.rpartition(".")
        return state.put_chat_file(f"uploads/{stem}-{used[kind]}.{ext}", data, at=at)

    at = created + 60
    for index in range(turns):
        kind, count, made = PERF_LAYOUT[index % len(PERF_LAYOUT)]
        run_id = new_id("run")
        attachments = [take(kind, at) for _ in range(count)]
        state.add_message(new_id("msg"), "ses_perf", "user", {"text": PERF_QUESTIONS[index % len(PERF_QUESTIONS)], "attachments": attachments},
                          run_id=run_id, created=at)
        files = [take("chart", at + 20) for _ in range(made)]
        parts = [{"type": "tool", "id": "toolu_" + uuid.uuid4().hex[:24], "name": "Read", "input": {}, "status": "completed",
                  "label": LABELS["ru"]["Read"], "preview": "uploads"}] if count else []
        parts.append({"type": "text", "text": PERF_ANSWERS[index % len(PERF_ANSWERS)]})
        state.add_message(new_id("msg"), "ses_perf", "assistant", {"parts": parts, "files": files, "model": "Opus", "status": "completed", "usage": None},
                          run_id=run_id, created=at + 25)
        at += 180
    row["updated"] = now - 120
    scenario_probe(state)


SCROLL_SENTENCES = [
    "Сначала соберите документы и проверьте сроки, иначе всё остальное придётся переделывать.",
    "Бюджет лучше считать с запасом в пятнадцать процентов на непредвиденные расходы.",
    "Если что-то непонятно, запишите вопрос и вернитесь к нему после основных шагов.",
    "Для каждого пункта полезно указать ответственного и дату, к которой он должен быть готов.",
    "Сравните два-три варианта, прежде чем выбирать: разница часто видна только рядом.",
    "Итоговый список держите в одном месте, чтобы не искать его по перепискам.",
]


def scroll_answer(tag, number, paragraphs):
    lines = []
    for index in range(1, paragraphs + 1):
        first = SCROLL_SENTENCES[(number + index) % len(SCROLL_SENTENCES)]
        second = SCROLL_SENTENCES[(number + index * 2 + 1) % len(SCROLL_SENTENCES)]
        lines.append(f"Абзац {tag}{number}.{index}: {first} {second}")
    return "\n\n".join(lines)


def seed_scroll_chat(state, session_id, title, minutes_ago, topic, turns):
    turn_list = []
    for number in range(1, turns + 1):
        question = f"Вопрос {topic}-{number}: что делать на шаге {number}?"
        turn_list.append((question, scroll_answer(topic, number, [1, 3, 6, 2, 9][number % 5])))
    return seed_chat(state, session_id, title, minutes_ago, turn_list)


def photo_answer(number, paragraphs, closing=""):
    lines = [scroll_answer("В", number, paragraphs)]
    if closing:
        lines.append(closing)
    return "\n\n".join(lines)


PHOTO_CHAT = "ses_scroll_c"


def photo_turn(state, at, question, attachments, tools, answer, files):
    run_id = new_id("run")
    state.add_message(new_id("msg"), PHOTO_CHAT, "user", {"text": question, "attachments": attachments}, run_id=run_id, created=at)
    parts = [{"type": "tool", "id": "toolu_" + uuid.uuid4().hex[:24], "name": name, "input": {}, "status": "completed",
              "label": LABELS["ru"].get(name, name), "preview": preview} for name, preview in tools]
    parts.append({"type": "text", "text": answer})
    state.add_message(new_id("msg"), PHOTO_CHAT, "assistant", {"parts": parts, "files": files, "model": "Opus", "status": "completed", "usage": None},
                      run_id=run_id, created=at + 25)


def photo_report(state, at, suffix):
    return [state.put_chat_file(f"out/Сводная готовность витражей {suffix}.pdf", b"%PDF-1.4\n" + b"0" * 4000, at=at + 20),
            state.put_chat_file(f"out/Сводная готовность витражей {suffix}.xlsx", b"PK\x03\x04" + b"0" * 4000, at=at + 20)]


def photo_shot(state, at, number):
    shade = 236 + number % 3 * 6
    return state.put_chat_file(f"uploads/скриншот таблицы {number}.png", png(390, 844, lambda x, y: (250, 250, 252) if (y // 40) % 2 else (shade, 238, 242)), at=at)


def add_photo_turn(state, number, at=None):
    at = at or time.time() - 30
    closing = (f"Вопрос В{number}: на картинке огнестойкие ВН-11 и ВН-12 в счёт не идут, а в сводной они посчитаны. Как сделать?\n\n"
               "1. Оставить, как сейчас.\n2. Убрать их из расчёта, как на картинке.")
    photo_turn(state, at, "Сделай проценты по этой картинке", [photo_shot(state, at, number)], [("Bash", f"шаг {index}") for index in range(1, 29)],
               photo_answer(number, 6, closing), photo_report(state, at, f"{number} этаж"))
    row = state.session(PHOTO_CHAT)
    row["updated"] = at + 25
    return number


def seed_photo_chat(state):
    now = time.time()
    created = now - 2 * 60 - 3600
    row = state.add_session(PHOTO_CHAT, "Сводная готовность витражей", created)
    row["level"] = "opus"
    at = created + 60
    for number in range(1, 11):
        attachments = [photo_shot(state, at, number)] if number % 3 == 0 else []
        files = photo_report(state, at, f"черновик {number}") if number % 4 == 0 else []
        tools = [("Bash", "считаю площади"), ("Read", "сводная.xlsx")] if number % 2 else []
        photo_turn(state, at, f"Вопрос В-{number}: что с витражами на этаже {number}?", attachments, tools,
                   photo_answer(number, [2, 5, 3, 6, 4][number % 5]), files)
        at += 120
    photo_turn(state, at, "давай файлы, буду отправлять", [], [("Bash", "смотрю, какие файлы лежат в чате"), ("Bash", "выкладываю сводную в чат")],
               photo_answer(11, 3), photo_report(state, at, "1 этаж"))
    at += 120
    add_photo_turn(state, 12, at)
    row["updated"] = now - 2 * 60


def scenario_scroll(state):
    scenario_probe(state)
    seed_scroll_chat(state, "ses_scroll_b", "Ремонт кухни по шагам", 3, "Б", 12)
    seed_photo_chat(state)
    seed_scroll_chat(state, "ses_scroll_a", "Переезд в Лиссабон по шагам", 1, "А", 16)


def scenario_code(state):
    scenario_probe(state)
    seed_chat(state, "ses_code", "Сверка платежей скриптом", 5, [("Пришли скрипт, запуск и письмо.", CODE_ANSWER)])
    seed_chat(state, "ses_block", "Текст объявления", 2, [("Собери объявление в один блок для копирования.", block_answer(32))])


SCENARIOS = {"code": scenario_code, "scroll": scenario_scroll, "probe": scenario_probe, "shots": scenario_shots, "background": scenario_background, "projects": scenario_projects, "projects-shots": scenario_projects_shots, "perf": scenario_perf}


class Hub:
    def __init__(self, scenario, person_runs, join=False):
        self.person_runs = person_runs
        self.join = join
        self.state = None
        self.reset(scenario)

    def reset(self, scenario, join=None):
        with COND:
            if self.state:
                self.state.abandon()
            self.state = State(scenario, self.person_runs, self.join if join is None else join)
            SCENARIOS[scenario](self.state)
            COND.notify_all()
            return self.state


HUB = None


class Handler(BaseHTTPRequestHandler):
    protocol_version = "HTTP/1.1"
    server_version = "fake-hub/1"

    def log_message(self, format, *args):
        sys.stderr.write("%s %s\n" % (time.strftime("%H:%M:%S"), format % args))
        sys.stderr.flush()

    def do_GET(self):
        self.dispatch("GET")

    def do_POST(self):
        self.dispatch("POST")

    def do_PUT(self):
        self.dispatch("PUT")

    def do_PATCH(self):
        self.dispatch("PATCH")

    def do_DELETE(self):
        self.dispatch("DELETE")

    def do_HEAD(self):
        self.dispatch("HEAD")

    def send_json(self, status, payload, headers=None):
        data = json.dumps(payload, ensure_ascii=False).encode()
        self.send_response(status)
        self.send_header("Content-Type", "application/json; charset=utf-8")
        self.send_header("Content-Length", str(len(data)))
        for key, value in (headers or {}).items():
            self.send_header(key, value)
        self.end_headers()
        self.wfile.write(data)

    def error(self, status, code, message):
        self.send_json(status, {"error": {"code": code, "message": message, "type": code}})

    def read_body(self):
        length = int(self.headers.get("Content-Length") or 0)
        raw = self.rfile.read(length) if length > 0 else b""
        self.raw = raw
        kind = (self.headers.get("Content-Type") or "").lower()
        if not raw or kind.startswith(("multipart/", "audio/", "video/", "application/octet-stream")):
            return {}
        data = json.loads(raw.decode("utf-8"))
        return data if isinstance(data, dict) else {}

    def dispatch(self, method):
        parts = urlsplit(self.path)
        path = parts.path
        self.query = {key: values[-1] for key, values in parse_qs(parts.query).items()}
        self.language = language_of(self.headers.get("Accept-Language"))
        try:
            self.data = self.read_body()
        except (ValueError, UnicodeDecodeError):
            return self.error(400, "bad_request", "Invalid JSON")
        self.logged = None
        if self.headers.get("X-Timezone") and not path.startswith("/fake/"):
            with COND:
                HUB.state.timezone = self.headers.get("X-Timezone")
        if path.startswith("/x/f/") or (method not in ("GET", "HEAD") and path.startswith(("/x/projects", "/api/sessions", "/v1/runs"))
                                         and not path.endswith(("/approval", "/clarify"))):
            self.log_request_body(method, path, parts.query)
        if not path.startswith(PUBLIC):
            header = self.headers.get("Authorization", "")
            key = header[7:].strip() if header.lower().startswith("bearer ") else ""
            if not key:
                return self.error(401, "unauthorized", "Invalid or missing API key")
        for route_method, pattern, handler in ROUTES:
            if route_method != method:
                continue
            found = pattern.fullmatch(path)
            if found:
                try:
                    return handler(self, *found.groups())
                except (BrokenPipeError, ConnectionResetError):
                    self.close_connection = True
                    return None
                except Exception:
                    traceback.print_exc()
                    self.close_connection = True
                    try:
                        return self.error(500, "internal_error", "Internal error")
                    except OSError:
                        return None
        return self.error(404, "not_found", "Not Found")

    def health(self):
        self.send_json(200, {"status": "ok", "platform": "claude-hub"})

    def capabilities(self):
        self.send_json(200, {
            "object": "hermes.api_server.capabilities",
            "platform": "claude-hub",
            "features": {
                "responses_api": False,
                "responses_streaming": True,
                "run_approval_response": True,
                "approval_events": True,
                "session_resources": True,
                "skills_api": False,
                "run_unknown_resolution": False,
                "jobs": False,
                "toolsets": False,
                "hub_files": True,
                "hub_transcribe": False,
                "hub_transcribe_stream": False,
                "hub_connections": True,
                "hub_mac": True,
                "hub_join": HUB.state.join,
                "hub_speech": False,
                "hub_voice_runs": False,
                "hub_login": True,
                "hub_devices": True,
                "hub_google_signin": False,
                "hub_claude_status": True,
                "hub_login_proxy": False,
                "hub_fork_turns": True,
                "hub_background": True,
                "hub_events": True,
                "hub_display_name": True,
                "hub_chat_models": True,
                "hub_projects": True,
                "hub_groups": HUB.state.groups_enabled,
                "hub_limits": HUB.state.limits_enabled,
                "hub_levels": list(LEVELS),
                "hub_efforts": {key: {"efforts": list(EFFORTS), "default": DEFAULT_EFFORTS[key]} for key in LEVELS},
            },
            "endpoints": {"responses": {"method": "POST", "path": "/v1/responses"}},
        })

    def empty_list(self):
        self.send_json(200, {"object": "list", "data": []})

    def models(self):
        self.send_json(200, {"object": "list", "data": [{"id": "claude", "object": "model"}]})

    def skills(self):
        self.send_json(200, {"object": "list", "data": [{"name": name, "description": text} for name, text in SKILLS.get(self.language, SKILLS["ru"])]})

    def devices(self):
        now = time.time()
        self.send_json(200, {"object": "list", "data": [
            {"id": 1, "name": "iPhone", "created_at": now - 30 * 86400, "last_seen": now, "current": True, "added_by": None, "via": "code"},
            {"id": 2, "name": "MacBook Air", "created_at": now - 20 * 86400, "last_seen": now - 3600, "current": False, "added_by": 1, "via": "device"},
        ]})

    def add_device(self):
        self.send_json(201, {"api_key": "fake-" + uuid.uuid4().hex, "name": str(self.data.get("name") or "device")[:80]})

    def pair_code(self):
        self.send_json(201, {"code": "ABCD-EFGH", "url": "https://hub.example.org/i/fake", "token": "fake", "qr": "https://hub.example.org/i/fake",
                             "base_url": "https://hub.example.org/v1", "expires_at": time.time() + 900})

    def revoke_device(self, device_id):
        self.send_json(200, {"id": int(device_id) if device_id.isdigit() else device_id, "revoked": True})

    def pair(self):
        self.send_json(200, {"api_key": "fake-" + uuid.uuid4().hex, "base_url": f"http://{self.headers.get('Host')}/v1", "name": "andrei",
                             "display": "Андрей", "email": "andrei@example.org"})

    def claude_record(self):
        return {"state": "ok", "connected": True, "email": "andrei@example.org", "plan": "max", "expires_at": time.time() + 30 * 86400,
                "checked_at": time.time() - 600, "login_pending": False, "banner": None}

    def me(self):
        with COND:
            state = HUB.state
            level, effort, levels = state.level, state.effort_of(state.level), state.levels_json()
            display = state.display
        self.send_json(200, {
            "name": "andrei",
            "display": display,
            "email": "andrei@example.org",
            "level": level,
            "effort": effort,
            "levels": levels,
            "login": {"logged_in": True, "email": "andrei@example.org"},
            "claude": self.claude_record(),
            "storage": {"used": 1288490188, "total": 10737418240, "free": 9448928052},
            "limits": {},
            "fable_blocked_until": None,
        })

    def set_display(self):
        raw = self.data.get("display")
        if not isinstance(raw, str) or "\n" in raw or "\r" in raw:
            return self.error(400, "invalid_params", "display must be one line")
        display = " ".join(raw.split())
        if not 1 <= len(display) <= 60:
            return self.error(400, "invalid_params", "display must be 1 to 60 characters")
        with COND:
            HUB.state.set_display(display)
        self.send_json(200, {"name": "andrei", "display": display})

    def fake_display(self):
        display = str(self.data.get("display") or "").strip()
        if not display:
            return self.error(400, "invalid_params", "display is required")
        with COND:
            HUB.state.set_display(display)
        self.send_json(200, {"display": display})

    def set_level(self):
        if self.data.get("level") not in LEVELS:
            return self.error(400, "invalid_params", "Unknown level")
        with COND:
            HUB.state.level = self.data["level"]
        self.send_json(200, {"level": self.data["level"]})

    def set_effort(self):
        if self.data.get("level") is not None and self.data.get("level") not in LEVELS:
            return self.error(400, "invalid_params", "Unknown level")
        effort = self.data.get("effort")
        if effort not in (None, "default") and effort not in EFFORTS:
            return self.error(400, "invalid_params", f"Effort must be one of: {', '.join(EFFORTS)}")
        with COND:
            state = HUB.state
            level = self.data.get("level") or state.level
            state.choose_effort(level, effort)
            payload = {"level": level, "effort": state.effort_of(level), "levels": state.levels_json()}
        self.send_json(200, payload)

    def claude(self):
        self.send_json(200, self.claude_record())

    def limits(self):
        with COND:
            state = HUB.state
            if not state.limits_enabled:
                payload = None
            else:
                if self.query.get("refresh") == "1":
                    state.limits_refreshes += 1
                payload = json.loads(json.dumps(state.limits))
        if payload is None:
            return self.error(404, "not_found", "Not Found")
        self.send_json(200, payload)

    def fake_limits(self):
        with COND:
            state = HUB.state
            if isinstance(self.data.get("enabled"), bool):
                state.limits_enabled = self.data["enabled"]
            windows = self.data.get("windows")
            if isinstance(windows, list):
                now = time.time()
                shaped = []
                for item in windows:
                    if not isinstance(item, dict) or not item.get("id"):
                        continue
                    resets_in = item.get("resets_in")
                    shaped.append({"id": item["id"], "used": int(item.get("used") or 0),
                                   "resets_at": now + float(resets_in) if isinstance(resets_in, (int, float)) else item.get("resets_at"),
                                   "status": item.get("status") or "allowed"})
                state.set_limits(shaped)
            refuse = self.data.get("refuse")
            if isinstance(refuse, dict):
                resets_in = refuse.get("resets_in")
                state.refuse = {"window": refuse.get("window"), "partial": refuse.get("partial") is True,
                                "resets_at": time.time() + float(resets_in) if isinstance(resets_in, (int, float)) else None}
            payload = {"limits": json.loads(json.dumps(state.limits)), "enabled": state.limits_enabled, "refuse": state.refuse,
                       "refreshes": state.limits_refreshes}
        self.send_json(200, payload)

    def reconnect(self):
        self.error(503, "login_unavailable", "Could not start the Claude sign-in; try again later")

    def claude_code(self):
        self.send_json(400, {"ok": False, "reason": "no_login", "claude": self.claude_record()})

    def ok(self, *args):
        self.send_json(200, {"ok": True})

    def log_request_body(self, method, path, query):
        kind = (self.headers.get("Content-Type") or "").lower()
        body = {"files": [item["filename"] for item in self.multipart() if item.get("filename")]} if kind.startswith("multipart/") else self.data
        self.logged = {"method": method, "path": path, "query": query, "body": body, "status": None, "at": time.time()}
        with COND:
            log = HUB.state.requests
            log.append(self.logged)
            del log[:-300]

    def send_response(self, code, message=None):
        if getattr(self, "logged", None) is not None and self.logged["status"] is None:
            self.logged["status"] = code
        super().send_response(code, message)

    def base(self):
        return f"http://{self.headers.get('Host') or '127.0.0.1'}"

    def multipart(self):
        kind = self.headers.get("Content-Type") or ""
        found = re.search(r'boundary="?([^";]+)"?', kind)
        if not found:
            return []
        boundary = b"--" + found.group(1).encode()
        items = []
        for chunk in (getattr(self, "raw", b"") or b"").split(boundary)[1:]:
            if chunk.startswith(b"--"):
                break
            if chunk.startswith(b"\r\n"):
                chunk = chunk[2:]
            head, _, body = chunk.partition(b"\r\n\r\n")
            if body.endswith(b"\r\n"):
                body = body[:-2]
            headers = head.decode("utf-8", "replace")
            field = re.search(r';\s*name="([^"]*)"', headers)
            extended = re.search(r"filename\*=(?:UTF-8|utf-8)''([^;\r\n]+)", headers)
            plain_name = re.search(r'filename="([^"]*)"', headers)
            mime = re.search(r"content-type:\s*([^\r\n;]+)", headers, re.IGNORECASE)
            filename = unquote(extended.group(1)) if extended else (plain_name.group(1) if plain_name else None)
            items.append({"field": field.group(1) if field else "", "filename": filename, "mime": mime.group(1).strip() if mime else None, "data": body})
        return items

    def project_or_404(self, project_id):
        project = HUB.state.project(project_id)
        if not project:
            self.error(404, "not_found", "Project not found")
        return project

    def project_path(self, path):
        found = re.fullmatch(r"\.projects/([^/]+)(?:/(.*))?", (path or "").strip("/"))
        if not found:
            return None, None
        return HUB.state.project(found.group(1)), found.group(2) or ""

    def files(self):
        with COND:
            project, name = self.project_path(self.query.get("path"))
            items = []
            if project and not name:
                items = [HUB.state.file_json(project, item, self.base()) for item in sorted(project["files"].values(), key=lambda item: item["name"].lower())]
        self.send_json(200, {"items": items})

    def file_raw(self):
        with COND:
            project, name = self.project_path(self.query.get("path"))
            item = project["files"].get(name) if project else None
        if not item:
            return self.error(404, "not_found", "No such file")
        self.serve_bytes(item)

    def file_delete(self):
        with COND:
            project, name = self.project_path(self.query.get("path"))
            if project and name in project["files"]:
                HUB.state.blobs.pop(project["files"].pop(name)["token"], None)
                project["updated"] = time.time()
        self.send_json(200, {"ok": True})

    def signed_file(self, token, name):
        if HUB.state.files_delay:
            time.sleep(HUB.state.files_delay)
        with COND:
            found = HUB.state.blobs.get(token)
            project = HUB.state.project(found[0]) if found else None
            item = project["files"].get(found[1]) if project else None
            path = None if item else signed_path(token)
            chat_file = HUB.state.chat_files.get(path) if path else None
        if chat_file:
            return self.serve_bytes(chat_file, {"Cache-Control": "private, max-age=3600"})
        if not item:
            return self.error(404, "not_found", "No such file")
        self.serve_bytes(item)

    def serve_bytes(self, item, extra=None):
        data = item["data"]
        etag = f'"{item["etag"]}"'
        modified = time.strftime("%a, %d %b %Y %H:%M:%S GMT", time.gmtime(item["modified"]))
        mime = item["mime"] + ("; charset=utf-8" if item["mime"].startswith("text/") else "")
        headers = {"Accept-Ranges": "bytes", "ETag": etag, "Last-Modified": modified, "Content-Type": mime,
                   "Content-Disposition": f"inline; filename*=UTF-8''{quote(item['name'])}", **(extra or {})}
        if self.headers.get("If-None-Match") == etag:
            return self.send_raw(304, b"", headers)
        status, body = 200, data
        found = re.fullmatch(r"bytes=(\d*)-(\d*)", (self.headers.get("Range") or "").strip())
        if found and (found.group(1) or found.group(2)) and self.headers.get("If-Range") in (None, etag, modified):
            size = len(data)
            if found.group(1):
                start = int(found.group(1))
                end = min(size - 1, int(found.group(2))) if found.group(2) else size - 1
            else:
                start, end = max(0, size - int(found.group(2))), size - 1
            if start >= size or start > end:
                return self.send_raw(416, b"", dict(headers, **{"Content-Range": f"bytes */{size}"}))
            status, body = 206, data[start:end + 1]
            headers["Content-Range"] = f"bytes {start}-{end}/{size}"
        self.send_raw(status, body, headers)

    def send_raw(self, status, body, headers):
        self.send_response(status)
        for key, value in headers.items():
            self.send_header(key, value)
        self.send_header("Content-Length", str(len(body)))
        self.end_headers()
        if self.command != "HEAD" and status != 304:
            self.wfile.write(body)

    def text_field(self, key, limit, required=False):
        value = self.data.get(key)
        if value is None and not required:
            return None, None
        if not isinstance(value, str):
            return None, f"{key} must be a string"
        value = value.strip() if key == "name" else value
        if required and not value.strip():
            return None, f"{key} is required"
        if len(value) > limit:
            return None, f"{key} is longer than {limit} characters"
        return value, None

    def list_projects(self):
        with COND:
            payload = HUB.state.projects_sorted(self.base())
        self.send_json(200, {"projects": payload})

    def create_project(self):
        name, problem = self.text_field("name", 100, required=True)
        description, problem2 = self.text_field("description", 500)
        instructions, problem3 = self.text_field("instructions", 100000)
        problem = problem or problem2 or problem3
        if problem:
            return self.error(400, "invalid_params", problem)
        with COND:
            state = HUB.state
            if len(state.projects) >= MAX_PROJECTS:
                return self.error(409, "too_many_projects", "A person has at most 100 projects")
            project = state.add_project(name, description or "", instructions or "")
            payload = state.project_json(project, self.base())
        self.send_json(201, {"project": payload})

    def get_project(self, project_id):
        with COND:
            project = self.project_or_404(project_id)
            if not project:
                return None
            payload = HUB.state.project_json(project, self.base())
        self.send_json(200, {"project": payload})

    def patch_project(self, project_id):
        with COND:
            state = HUB.state
            project = self.project_or_404(project_id)
            if not project:
                return None
            changes = {}
            for key, limit in (("name", 100), ("description", 500), ("instructions", 100000)):
                if key in self.data:
                    value, problem = self.text_field(key, limit, required=key == "name")
                    if problem:
                        return self.error(400, "invalid_params", problem)
                    changes[key] = value
            if "folders" in self.data:
                folders = self.data["folders"]
                if not isinstance(folders, list) or len(folders) > 20 or not all(isinstance(item, dict) for item in folders):
                    return self.error(400, "invalid_params", "folders must be a list of at most 20 objects")
                kept = []
                for item in folders:
                    folder = item.get("folder")
                    if not isinstance(folder, str) or not folder:
                        return self.error(400, "invalid_params", "Every folder needs its folder id")
                    mac_id = str(item.get("mac")) if item.get("mac") not in (None, "") else (state.macs[0]["id"] if state.macs else "")
                    if not state.mac(mac_id):
                        continue
                    if any(other["mac"] == mac_id and other["folder"] == folder for other in kept):
                        continue
                    kept.append({"mac": mac_id, "folder": folder, "name": item.get("name") if isinstance(item.get("name"), str) else None,
                                 "path": item.get("path") if isinstance(item.get("path"), str) else None})
                changes["folders"] = kept
            project.update(changes)
            if changes:
                project["updated"] = time.time()
            payload = state.project_json(project, self.base())
        self.send_json(200, {"project": payload})

    def delete_project(self, project_id):
        with COND:
            project = self.project_or_404(project_id)
            if not project:
                return None
            count = HUB.state.delete_project(project)
        self.send_json(200, {"ok": True, "chats": count})

    def group_name(self):
        value = self.data.get("name")
        if not isinstance(value, str):
            return None, "name must be a string"
        name = " ".join(value.split())
        if not name or len(name) > 40 or any(unicodedata.category(char) == "Cc" for char in name):
            return None, "A group name is 1 to 40 characters on one line"
        return name, None

    def create_group(self, project_id):
        name, problem = self.group_name()
        session_id = self.data.get("session_id")
        if problem or not isinstance(session_id, str) or not session_id:
            return self.error(400, "invalid_params", problem or "session_id is required")
        with COND:
            state = HUB.state
            project = state.project(project_id)
            if not project:
                return self.error(404, "project_not_found", "Project not found")
            row = state.session(session_id)
            if not row or row.get("project_id") != project_id:
                return self.error(404, "session_not_found", "The chat is not in this project")
            group = state.group_named(project, name)
            status = 200 if group else 201
            if not group:
                group = state.add_group(project, name)
                state.notify({"event": "project.updated", "project_id": project_id})
            previous = row.get("group_id")
            state.place(row, group["id"])
            if previous and previous != group["id"]:
                state.prune(project_id, previous)
            payload = {"group": state.group_json(group), "project": state.project_json(project, self.base()),
                       "session": state.session_json(row, runs=False)}
        self.send_json(status, payload)

    def rename_group(self, project_id, group_id):
        name, problem = self.group_name()
        if problem:
            return self.error(400, "invalid_params", problem)
        with COND:
            state = HUB.state
            project = state.project(project_id)
            if not project:
                return self.error(404, "project_not_found", "Project not found")
            group = state.find_group(project, group_id)
            if not group:
                return self.error(404, "group_not_found", "Group not found")
            other = state.group_named(project, name)
            if other and other["id"] != group["id"]:
                return self.error(409, "group_exists", "The project already has a group with this name")
            if group["name"] != name:
                group["name"] = name
                state.notify({"event": "project.updated", "project_id": project_id})
            payload = {"group": state.group_json(group), "project": state.project_json(project, self.base())}
        self.send_json(200, payload)

    def delete_group(self, project_id, group_id):
        with COND:
            state = HUB.state
            project = state.project(project_id)
            if not project:
                return self.error(404, "project_not_found", "Project not found")
            group = state.find_group(project, group_id)
            if not group:
                return self.error(404, "group_not_found", "Group not found")
            count = 0
            for row in state.project_chats(project_id):
                if row.get("group_id") == group_id:
                    state.place(row, None)
                    count += 1
            project["groups"] = [item for item in project["groups"] if item["id"] != group_id]
            state.notify({"event": "project.updated", "project_id": project_id})
            payload = {"ok": True, "chats": count, "project": state.project_json(project, self.base())}
        self.send_json(200, payload)

    def fake_groups(self):
        with COND:
            if isinstance(self.data.get("enabled"), bool):
                HUB.state.groups_enabled = self.data["enabled"]
            payload = {"enabled": HUB.state.groups_enabled}
        self.send_json(200, payload)

    def get_skill(self, project_id, name):
        name = unquote(name)
        with COND:
            project = self.project_or_404(project_id)
            if not project:
                return None
            skill = project["skills"].get(name)
            payload = dict(skill) if skill else None
        if not payload:
            return self.error(404, "not_found", "Skill not found")
        self.send_json(200, {"skill": payload})

    def put_skill(self, project_id, name):
        name = unquote(name)
        if len(name) > 64 or not SKILL_NAME.fullmatch(name):
            return self.error(400, "invalid_params", "name: lowercase Latin letters, digits and single hyphens, up to 64")
        description, problem = self.text_field("description", 1024, required=True)
        body, problem2 = self.text_field("body", 100000)
        if problem or problem2:
            return self.error(400, "invalid_params", problem or problem2)
        with COND:
            state = HUB.state
            project = self.project_or_404(project_id)
            if not project:
                return None
            skill = dict(state.put_skill(project, name, description, body or ""))
            payload = state.project_json(project, self.base())
        self.send_json(200, {"skill": skill, "project": payload})

    def delete_skill(self, project_id, name):
        name = unquote(name)
        with COND:
            state = HUB.state
            project = self.project_or_404(project_id)
            if not project:
                return None
            if name not in project["skills"]:
                return self.error(404, "not_found", "Skill not found")
            del project["skills"][name]
            project["updated"] = time.time()
            payload = state.project_json(project, self.base())
        self.send_json(200, {"project": payload})

    def import_skill(self, project_id):
        upload = next((item for item in self.multipart() if item["field"] == "file"), None)
        if not upload:
            return self.error(400, "invalid_params", "Send the archive in the multipart field file")
        try:
            found = skill_from_zip(upload["data"])
        except SkillError as problem:
            return self.send_json(400, {"error": {"code": "invalid_skill", "message": str(problem), "type": "invalid_skill"}})
        with COND:
            state = HUB.state
            project = self.project_or_404(project_id)
            if not project:
                return None
            skill = dict(state.put_skill(project, found["name"], found["description"], found["body"], files=found["files"]))
            payload = state.project_json(project, self.base())
        self.send_json(201, {"skill": skill, "project": payload})

    def upload_project_files(self, project_id):
        uploads = [item for item in self.multipart() if item["field"] == "file" and item.get("filename") is not None]
        if not uploads:
            return self.error(400, "invalid_params", "Send files in the multipart field file")
        with COND:
            state = HUB.state
            project = self.project_or_404(project_id)
            if not project:
                return None
            saved = [state.put_file(project, item["filename"], item["data"], item["mime"] if item["mime"] not in (None, "application/octet-stream") else None)
                     for item in uploads]
            files = [state.file_json(project, item, self.base()) for item in saved]
            payload = state.project_json(project, self.base())
        self.send_json(201, {"files": files, "project": payload})

    def delete_project_file(self, project_id):
        name = self.query.get("name") or ""
        with COND:
            state = HUB.state
            project = self.project_or_404(project_id)
            if not project:
                return None
            item = project["files"].pop(name, None)
            if not item:
                return self.error(404, "not_found", "No such file")
            state.blobs.pop(item["token"], None)
            project["updated"] = time.time()
            payload = state.project_json(project, self.base())
        self.send_json(200, {"project": payload})

    def upload(self):
        name = "file"
        found = re.search(rb'filename="([^"]*)"', getattr(self, "raw", b"") or b"")
        if found:
            name = found.group(1).decode("utf-8", "replace") or "file"
        item = {"name": name, "path": f"inbox/{name}", "dir": False, "size": len(self.raw or b""), "mime": "application/octet-stream",
                "modified": time.time(), "etag": uuid.uuid4().hex[:16], "url": None}
        self.send_json(200, dict(item, files=[item]))

    def connections(self):
        with COND:
            items = [dict(item) for item in HUB.state.connections]
        self.send_json(200, {"connections": items, "checked_at": int(time.time()), "claude": {"connected": True, "email": "andrei@example.org", "plan": "max"}})

    def connection_missing(self, name, *args):
        self.error(404, "not_found", "No such connection")

    def find_connection(self, name):
        name = unquote(name)
        return next((item for item in HUB.state.connections if item["name"] == name), None)

    def connection_login(self, name):
        with COND:
            item = self.find_connection(name)
            if not item:
                return self.error(404, "not_found", "No such connection")
            if item["source"] == "claude.ai":
                payload = {"mode": "claude.ai", "url": "https://example.com/?connector=" + quote(item["title"])}
            else:
                callback = "http://localhost:47913/callback"
                payload = {"mode": "redirect", "url": f"{self.base()}/fake/oauth?redirect={quote(callback, safe='')}&state=probe",
                           "callback": callback, "expires_in": 900}
        self.send_json(200, payload)

    def connection_callback(self, name):
        with COND:
            item = self.find_connection(name)
            if not item:
                return self.error(404, "not_found", "No such connection")
            url = self.data.get("url") or ""
            HUB.state.connection_callbacks.append({"name": item["name"], "url": url})
            if "code=" not in url:
                return self.error(400, "invalid_params", "not this sign-in's callback")
            item["status"] = "connected"
            payload = {"status": "connected", "connection": dict(item)}
        self.send_json(200, payload)

    def connection_action(self, name, action):
        if action == "login":
            return self.connection_login(name)
        if action == "callback":
            return self.connection_callback(name)
        return self.connection_missing(name)

    def fake_connections(self):
        items = []
        for item in self.data.get("connections") or []:
            name = item.get("name") or ""
            managed = name.startswith("claude.ai ")
            items.append({"name": name, "title": item.get("title") or (name[len("claude.ai "):] if managed else name),
                          "source": "claude.ai" if managed else "own", "url": None if managed else item.get("url") or "https://mcp.example.com/mcp",
                          "transport": "http", "status": item.get("status") or "needs_auth", "confirm": "ask"})
        with COND:
            HUB.state.connections = items
        self.fake_state()

    def fake_oauth(self):
        target = self.query.get("redirect") or "http://localhost:47913/callback"
        location = target + "?" + urlencode({"code": "probe-code", "state": self.query.get("state") or ""})
        body = b"<html><body>Redirecting</body></html>"
        self.send_response(302)
        self.send_header("Location", location)
        self.send_header("Content-Type", "text/html")
        self.send_header("Content-Length", str(len(body)))
        self.end_headers()
        self.wfile.write(body)

    def macs(self):
        with COND:
            payload = json.loads(json.dumps(HUB.state.macs))
        self.send_json(200, {"macs": payload})

    def speech(self):
        self.send_json(200, {"available": False, "formats": [], "voice": None, "voices": []})

    def speech_off(self, *args):
        self.error(503, "speech_unavailable", "Speech is unavailable")

    def transcribe(self):
        self.error(503, "voice_unavailable", "Speech recognition is unavailable")

    def list_sessions(self):
        try:
            limit = max(1, min(500, int(self.query.get("limit", "200"))))
            offset = max(0, int(self.query.get("offset", "0")))
        except ValueError:
            limit, offset = 200, 0
        project_id = self.query.get("project_id")
        with COND:
            state = HUB.state
            rows = state.sessions_sorted()
            if project_id == "none":
                rows = [row for row in rows if not row.get("project_id")]
            elif project_id:
                rows = [row for row in rows if row.get("project_id") == project_id]
            rows = rows[offset:offset + limit + 1]
            data = [state.session_json(row) for row in rows[:limit]]
        self.send_json(200, {"object": "list", "data": data, "limit": limit, "offset": offset, "has_more": len(rows) > limit})

    def create_session(self):
        title = self.data.get("title") if isinstance(self.data.get("title"), str) else None
        project_id = self.data.get("project_id")
        with COND:
            state = HUB.state
            if project_id is not None and not state.project(project_id):
                return self.error(404, "project_not_found", "Project not found")
            row = state.add_session(title=(title or "").strip()[:128] or None, project_id=project_id)
            payload = state.session_json(row, runs=False)
        self.send_json(201, {"object": "hermes.session", "id": row["id"], "session": payload})

    def get_session(self, session_id):
        with COND:
            state = HUB.state
            row = state.session(session_id)
            payload = state.session_json(row) if row else None
        if not payload:
            return self.error(404, "not_found", "Not Found")
        self.send_json(200, {"object": "hermes.session", "session": payload})

    def patch_session(self, session_id):
        with COND:
            state = HUB.state
            row = state.session(session_id)
            moving = False
            if row and "project_id" in self.data:
                target = self.data["project_id"]
                if target is not None and not state.project(target):
                    return self.error(404, "project_not_found", "Project not found")
                if target != row.get("project_id") and state.live_runs(session_id):
                    return self.error(409, "chat_busy", "The chat has an answer running")
                moving = target != row.get("project_id")
            if row and "group_id" in self.data and self.data["group_id"] is not None:
                group_id = self.data["group_id"]
                home = self.data["project_id"] if "project_id" in self.data else row.get("project_id")
                if not home:
                    return self.error(400, "invalid_params", "The chat is not in a project")
                if not isinstance(group_id, str) or not state.find_group(state.project(home), group_id):
                    return self.error(404, "group_not_found", "Group not found")
            if row:
                if moving:
                    old_project, old_group = row.get("project_id"), row.get("group_id")
                    row["project_id"] = self.data["project_id"]
                    row["updated"] = time.time()
                    state.place(row, None)
                    state.prune(old_project, old_group)
                if "group_id" in self.data:
                    previous = row.get("group_id")
                    state.place(row, self.data["group_id"])
                    if previous and previous != row.get("group_id"):
                        state.prune(row.get("project_id"), previous)
                if isinstance(self.data.get("title"), str):
                    row["title"] = self.data["title"].strip()[:128] or None
                    row["title_by_user"] = True
                for flag in ("pinned", "archived", "hidden", "unread"):
                    if flag in self.data:
                        row[flag] = self.data[flag] in (True, 1, "1", "true")
                if "model" in self.data or "effort" in self.data:
                    if "model" in self.data and self.data["model"] not in LEVELS:
                        return self.error(400, "invalid_params", "Unknown model")
                    effort = None
                    if "effort" in self.data:
                        effort = "default" if self.data["effort"] in (None, "default") else self.data["effort"]
                        if effort != "default" and effort not in EFFORTS:
                            return self.error(400, "invalid_params", "Unknown effort")
                    state.choose(row, self.data.get("model"), effort)
                payload = state.session_json(row, runs=False)
        if not row:
            return self.error(404, "not_found", "Not Found")
        self.send_json(200, {"object": "hermes.session", "session": payload})

    def delete_session(self, session_id):
        with COND:
            state = HUB.state
            row = state.session(session_id)
            if row:
                for run in list(state.runs.values()):
                    if run.session_id == session_id and not run.done:
                        state.stop(run)
                state.drop_background(session_id)
                row["deleted"] = True
                state.prune(row.get("project_id"), row.get("group_id"))
        if not row:
            return self.error(404, "not_found", "Not Found")
        self.send_json(200, {"object": "hermes.session.deleted", "id": session_id, "deleted": True})

    def fork_session(self, session_id):
        with COND:
            state = HUB.state
            row = state.session(session_id)
            if not row:
                return self.error(404, "not_found", "Not Found")
            rows = state.messages[session_id]
            upto = None
            turns = self.data.get("turns")
            if turns is not None:
                if isinstance(turns, bool) or not isinstance(turns, int) or turns < 0:
                    return self.error(400, "invalid_params", "turns must be a whole number, 0 or more")
                questions = [index for index, item in enumerate(rows) if item["role"] == "user"]
                upto = questions[turns] if turns < len(questions) else len(rows)
            for key, offset in (("before_message_id", 0), ("through_message_id", 1)):
                if upto is not None:
                    break
                if self.data.get(key):
                    index = next((index for index, item in enumerate(rows) if item["id"] == self.data[key]), None)
                    if index is None:
                        return self.error(404, "not_found", "Message not found in this chat")
                    upto = index + offset
            if upto is None:
                title = COPY[self.language].format(title=row.get("title") or UNTITLED[self.language])
                kept = rows
            else:
                title = row.get("title")
                kept = rows[:upto]
            child = state.add_session(title=(title or "")[:128] or None, project_id=row.get("project_id"))
            child["title_by_user"] = True
            child["level"] = row.get("level")
            child["model"], child["effort"] = row.get("model"), row.get("effort")
            for item in kept:
                state.add_message(new_id("msg"), child["id"], item["role"], json.loads(json.dumps(item["data"])), run_id=item["run_id"], created=item["created"])
            payload = state.session_json(child, runs=False)
        self.send_json(201, {"object": "hermes.session", "id": child["id"], "session": payload})

    def messages(self, session_id):
        if HUB.state.messages_delay:
            time.sleep(HUB.state.messages_delay)
        with COND:
            state = HUB.state
            row = state.session(session_id)
            if row:
                row["unread"] = False
                rows = state.history(session_id, self.language, self.base())
        if not row:
            return self.error(404, "not_found", "Not Found")
        self.send_json(200, {"object": "list", "session_id": session_id, "data": rows})

    def create_run(self):
        text = self.data.get("input")
        if isinstance(text, list):
            text = " ".join(part.get("text", "") for part in text if isinstance(part, dict))
        if not isinstance(text, str):
            return self.error(400, "invalid_params", "input must be a string")
        session_id = self.data.get("session_id") or self.headers.get("X-Hermes-Session-Id")
        attachments = [item for item in self.data.get("attachments") or [] if isinstance(item, dict) and item.get("path")]
        files = [{"path": item["path"], "name": str(item["path"]).rsplit("/", 1)[-1], "mime": "application/octet-stream", "size": 0} for item in attachments]
        with COND:
            state = HUB.state
            project_id = None
            if session_id:
                session = state.session(session_id)
                if not session:
                    return self.error(404, "not_found", "Session not found")
            else:
                session = None
                project_id = self.data.get("project_id")
                if project_id is not None and not state.project(project_id):
                    return self.error(404, "project_not_found", "Project not found")
            if not text.strip() and not files:
                return self.error(400, "bad_request", "Empty input")
            options = self.data.get("model_options")
            reasoning = options.get("reasoning") if isinstance(options, dict) else None
            requested = reasoning.get("effort") if isinstance(reasoning, dict) else None
            if session is None:
                session = state.add_session(project_id=project_id)
            model = self.data.get("model") if self.data.get("model") in LEVELS else None
            level = self.data.get("level") if self.data.get("level") in LEVELS else None
            effort = self.data.get("effort") if self.data.get("effort") == "default" or self.data.get("effort") in EFFORTS else None
            if level and level != (model or session.get("model") or state.level):
                state.choose(session, model)
                if effort:
                    state.choose_effort(level, effort)
            else:
                state.choose(session, model, effort)
            joinable = state.join and self.data.get("join") is True and not re.match(r"^/(sonnet|opus|fable|status|login|logout)\b", text, re.IGNORECASE)
            target = state.join_target(session["id"]) if joinable else None
            if target:
                joined_id = state.join_run(target, text, files)
            else:
                run = state.start(session, text, files, language=self.language, level=level, effort=requested)
        if target:
            self.log_message("run %s joined %s session=%s", joined_id, target.id, session["id"])
            return self.send_json(202, {"run_id": joined_id, "id": joined_id, "session_id": session["id"], "status": "joined", "joined": target.id})
        self.log_message("run %s session=%s behaviour=%s", run.id, session["id"], run.behaviour)
        if not session_id and HUB.state.start_delay:
            time.sleep(HUB.state.start_delay)
        self.send_json(202, {"run_id": run.id, "id": run.id, "session_id": session["id"], "status": "started", "replayed": False})

    def stop_background(self, session_id):
        task_id = self.data.get("task_id") if isinstance(self.data.get("task_id"), str) else None
        with COND:
            state = HUB.state
            row = state.session(session_id)
            stopped = [task["task_id"] for task in state.drop_background(session_id, task_id)] if row else []
        if not row:
            return self.error(404, "not_found", "Not Found")
        self.log_message("background stop session=%s tasks=%d", session_id, len(stopped))
        self.send_json(200, {"session_id": session_id, "stopped": stopped})

    def person_events(self):
        self.close_connection = True
        self.send_response(200)
        self.send_header("Content-Type", "text/event-stream; charset=utf-8")
        self.send_header("Cache-Control", "no-cache, no-transform")
        self.send_header("X-Accel-Buffering", "no")
        self.send_header("Connection", "close")
        self.end_headers()
        self.wfile.write(b": open\n\n")
        self.wfile.flush()
        with COND:
            state = HUB.state
            index = len(state.events)
            state.listeners += 1
        started = time.monotonic()
        try:
            while time.monotonic() - started < STREAM_LIMIT:
                with COND:
                    deadline = time.monotonic() + HEARTBEAT
                    while HUB.state is state and index >= len(state.events):
                        left = deadline - time.monotonic()
                        if left <= 0:
                            break
                        COND.wait(left)
                    if HUB.state is not state:
                        break
                    fresh = state.events[index:]
                    index += len(fresh)
                if not fresh:
                    self.wfile.write(b": keepalive\n\n")
                for frame in fresh:
                    self.wfile.write(f"data: {json.dumps(frame, ensure_ascii=False)}\n\n".encode())
                self.wfile.flush()
        finally:
            with COND:
                state.listeners -= 1
        self.wfile.write(b": stream closed\n\n")
        self.wfile.flush()

    def own_run(self, run_id):
        with COND:
            return HUB.state.runs.get(run_id)

    def get_run(self, run_id):
        run = self.own_run(run_id)
        if not run:
            with COND:
                joined = HUB.state.joined.get(run_id)
            if joined:
                return self.send_json(200, {"object": "hermes.run", "run_id": run_id, "id": run_id, "status": "joined", "joined": joined["target"],
                                            "session_id": joined["session_id"], "created_at": joined["created"], "output": None, "pending_controls": []})
            return self.error(404, "run_not_found", "Run not found")
        try:
            wait = min(60.0, max(0.0, float(self.query.get("wait", "0"))))
        except ValueError:
            wait = 0.0
        with COND:
            deadline = time.monotonic() + wait
            while wait and not run.done and not run.abandoned and not any(not prompt.done for prompt in run.prompts.values()):
                left = deadline - time.monotonic()
                if left <= 0:
                    break
                COND.wait(left)
            payload = run.as_json()
        self.send_json(200, payload)

    def run_events(self, run_id):
        run = self.own_run(run_id)
        if not run:
            return self.error(404, "run_not_found", "Run not found")
        after = self.headers.get("Last-Event-ID") or self.query.get("last_seq") or "0"
        try:
            after = max(0, int(after))
        except ValueError:
            after = 0
        self.close_connection = True
        self.send_response(200)
        self.send_header("Content-Type", "text/event-stream; charset=utf-8")
        self.send_header("Cache-Control", "no-cache, no-transform")
        self.send_header("X-Accel-Buffering", "no")
        self.send_header("Connection", "close")
        self.end_headers()
        self.wfile.write(b": open\n\n")
        started = time.monotonic()
        last_typed = time.monotonic()
        last_seq = after
        index = after
        while True:
            with COND:
                deadline = time.monotonic() + HEARTBEAT
                while index >= len(run.events) and not run.done and not run.abandoned:
                    left = deadline - time.monotonic()
                    if left <= 0:
                        break
                    COND.wait(left)
                fresh = run.events[index:]
                finished = run.done or run.abandoned
                status = run.status
                frames = [(event["seq"], run.frame(event)) for event in fresh]
            if not fresh and not finished:
                if time.monotonic() - last_typed > TYPED_AFTER:
                    self.write_frame({"event": "run.queued" if status == "queued" else "run.running", "run_id": run.id, "seq": last_seq}, last_seq)
                    last_typed = time.monotonic()
                else:
                    self.wfile.write(b": keepalive\n\n")
            for seq, frame in frames:
                last_seq = seq
                if frame is not None:
                    self.write_frame(frame, seq)
                    last_typed = time.monotonic()
            index += len(fresh)
            if finished and index >= len(run.events):
                break
            if time.monotonic() - started > STREAM_LIMIT:
                break
        self.wfile.write(b": stream closed\n\n")
        self.wfile.flush()

    def write_frame(self, frame, seq):
        self.wfile.write(f"id: {seq}\ndata: {json.dumps(frame, ensure_ascii=False)}\n\n".encode())
        self.wfile.flush()

    def stop_run(self, run_id):
        run = self.own_run(run_id)
        if not run:
            return self.error(404, "run_not_found", "Run not found")
        with COND:
            if not run.done:
                run.state.stop(run)
        self.send_json(200, {"run_id": run.id, "status": "stopping"})

    def approval(self, run_id):
        run = self.own_run(run_id)
        if not run:
            return self.error(404, "run_not_found", "Run not found")
        prompt_id = self.data.get("request_id") or self.data.get("approval_id")
        choice = self.data.get("choice")
        if choice not in ("once", "session", "always", "deny"):
            choice = "once" if self.data.get("approved") is True else "deny"
        with COND:
            prompt = run.prompts.get(prompt_id)
            ok = bool(prompt) and prompt.kind == "approval" and run.state.answer(run, prompt_id, choice)
        if not ok:
            return self.error(409, "approval_not_pending", "Nothing to approve")
        self.send_json(200, {"status": "resolved", "prompt_id": prompt_id})

    def clarify(self, run_id):
        run = self.own_run(run_id)
        if not run:
            return self.error(404, "run_not_found", "Run not found")
        prompt_id = self.data.get("request_id") or self.data.get("prompt_id")
        answer = self.data.get("answer")
        with COND:
            prompt = run.prompts.get(prompt_id)
            ok = bool(prompt) and prompt.kind == "question" and run.state.answer(run, prompt_id, "" if answer is None else answer)
        if not ok:
            return self.error(409, "approval_not_pending", "Nothing to answer")
        self.send_json(200, {"status": "resolved", "prompt_id": prompt_id})

    def resolve_unknown(self, run_id):
        self.send_json(200, {"status": "resolved"})

    def fake_reset(self):
        scenario = self.data.get("scenario") or "probe"
        if scenario not in SCENARIOS:
            return self.error(400, "invalid_params", f"Unknown scenario {scenario}")
        HUB.reset(scenario, self.data["join"] if isinstance(self.data.get("join"), bool) else None)
        self.fake_state()

    def fake_send(self):
        text = self.data.get("text")
        if not isinstance(text, str) or not text.strip():
            return self.error(400, "invalid_params", "text is required")
        with COND:
            state = HUB.state
            session_id = self.data.get("session_id")
            if session_id:
                session = state.session(session_id)
                if not session:
                    return self.error(404, "not_found", "Session not found")
            else:
                session = state.add_session()
            run = state.start(session, text, language=self.data.get("language") or "ru")
            payload = {"run_id": run.id, "session_id": session["id"], "status": STATUS.get(run.status, run.status), "behaviour": run.behaviour}
        self.send_json(200, payload)

    def fake_release(self):
        run_id, session_id = self.data.get("run_id"), self.data.get("session_id")
        with COND:
            state = HUB.state
            if run_id:
                if run_id not in state.runs:
                    return self.error(404, "run_not_found", "Run not found")
                targets = [state.runs[run_id]]
            elif session_id:
                targets = [run for run in state.runs.values() if run.session_id == session_id]
            else:
                return self.error(400, "invalid_params", "run_id or session_id is required")
            released = []
            for run in targets:
                if (run.behaviour == "hold" or run.hold) and not run.done and not run.released:
                    run.released = True
                    released.append(run.id)
            COND.notify_all()
        self.send_json(200, {"released": released})

    def fake_join(self):
        text = self.data.get("text")
        if not isinstance(text, str) or not text.strip():
            return self.error(400, "invalid_params", "text is required")
        with COND:
            state = HUB.state
            target = state.join_target(self.data.get("session_id") or "")
            if not target:
                return self.error(409, "nothing_to_join", "No running run in this chat")
            joined_id = state.join_run(target, text, [])
        self.send_json(200, {"run_id": joined_id, "status": "joined", "joined": target.id})

    def fake_joins(self):
        with COND:
            HUB.state.hold_joins = self.data.get("hold") is True
            COND.notify_all()
        self.fake_state()

    def fake_delay(self):
        with COND:
            value = self.data.get("new_chat_seconds")
            HUB.state.start_delay = max(0.0, min(float(value), 10.0)) if isinstance(value, (int, float)) else 0.0
            for key, name in (("messages_seconds", "messages_delay"), ("files_seconds", "files_delay")):
                value = self.data.get(key)
                setattr(HUB.state, name, max(0.0, min(float(value), 10.0)) if isinstance(value, (int, float)) else 0.0)
        self.fake_state()

    def fake_photo(self):
        with COND:
            state = HUB.state
            if not state.session(PHOTO_CHAT):
                return self.error(404, "not_found", "No photo chat in this scenario")
            asked = sum(1 for row in state.messages.get(PHOTO_CHAT, []) if row["role"] == "user" and row["data"].get("text") == "Сделай проценты по этой картинке")
            number = add_photo_turn(state, 11 + asked + 1)
            state.session(PHOTO_CHAT)["unread"] = True
            COND.notify_all()
        self.send_json(200, {"number": number})

    def fake_background(self):
        session_id = self.data.get("session_id")
        description = self.data.get("description") or BACKGROUND_JOBS[0][0]
        with COND:
            state = HUB.state
            if not state.session(session_id):
                return self.error(404, "not_found", "Session not found")
            task = state.add_background(session_id, str(description), time.time() - float(self.data.get("ago") or 0))
        self.send_json(200, task)

    def fake_background_finish(self):
        session_id = self.data.get("session_id")
        with COND:
            state = HUB.state
            if not state.session(session_id):
                return self.error(404, "not_found", "Session not found")
            tasks = state.background.get(session_id) or []
            task_id = self.data.get("task_id") or (tasks[0]["task_id"] if tasks else None)
            dropped = state.drop_background(session_id, task_id) if task_id else []
            if not dropped:
                return self.error(409, "nothing_running", "No background work in this chat")
            run = state.wake(session_id, dropped[0], hold=self.data.get("hold") is True)
        self.log_message("background finished session=%s wake=%s", session_id, run.id)
        self.send_json(200, {"run_id": run.id, "session_id": session_id, "task_id": dropped[0]["task_id"]})

    def fake_state(self):
        with COND:
            payload = HUB.state.summary()
        self.send_json(200, payload)

    def fake_projects(self):
        with COND:
            state = HUB.state
            projects = []
            for item in state.projects_sorted(self.base()):
                project = state.projects[item["id"]]
                item["skills"] = [dict(skill) for skill in sorted(project["skills"].values(), key=lambda skill: skill["name"])]
                item["folder_ids"] = [dict(folder) for folder in project["folders"]]
                projects.append(item)
            sessions = [{"id": row["id"], "title": row.get("title") or "", "project_id": row.get("project_id"), "updated_at": row["updated"],
                         "group_id": row.get("group_id"), "group_by": row.get("group_by"), "unread": row["unread"],
                         "background": list(state.background.get(row["id"], [])), "runs": state.live_runs(row["id"]),
                         "user_texts": [item["data"].get("text") or "" for item in state.messages[row["id"]] if item["role"] == "user"],
                         "answers": ["".join(part.get("text", "") for part in item["data"].get("parts") or [] if part.get("type") == "text")
                                     for item in state.messages[row["id"]] if item["role"] == "assistant"]}
                        for row in state.sessions_sorted()]
            payload = {"scenario": state.scenario, "projects": projects, "sessions": sessions, "macs": json.loads(json.dumps(state.macs)),
                       "requests": list(state.requests)}
        self.send_json(200, payload)


def route(method, pattern, handler):
    return method, re.compile(pattern), handler


SEGMENT = r"([^/]+)"
ROUTES = [
    route("GET", r"/health", Handler.health),
    route("GET", r"/v1/capabilities", Handler.capabilities),
    route("GET", r"/v1/toolsets", Handler.empty_list),
    route("GET", r"/api/jobs", Handler.empty_list),
    route("GET", r"/v1/models", Handler.models),
    route("GET", r"/v1/skills", Handler.skills),
    route("GET", r"/api/devices", Handler.devices),
    route("POST", r"/api/devices", Handler.add_device),
    route("POST", r"/api/devices/pair", Handler.pair_code),
    route("DELETE", rf"/api/devices/{SEGMENT}", Handler.revoke_device),
    route("GET", r"/api/sessions", Handler.list_sessions),
    route("POST", r"/api/sessions", Handler.create_session),
    route("GET", rf"/api/sessions/{SEGMENT}", Handler.get_session),
    route("PATCH", rf"/api/sessions/{SEGMENT}", Handler.patch_session),
    route("DELETE", rf"/api/sessions/{SEGMENT}", Handler.delete_session),
    route("POST", rf"/api/sessions/{SEGMENT}/fork", Handler.fork_session),
    route("GET", rf"/api/sessions/{SEGMENT}/messages", Handler.messages),
    route("POST", rf"/api/sessions/{SEGMENT}/background/stop", Handler.stop_background),
    route("GET", r"/x/events", Handler.person_events),
    route("POST", r"/v1/runs", Handler.create_run),
    route("GET", rf"/v1/runs/{SEGMENT}", Handler.get_run),
    route("GET", rf"/v1/runs/{SEGMENT}/events", Handler.run_events),
    route("POST", rf"/v1/runs/{SEGMENT}/stop", Handler.stop_run),
    route("POST", rf"/v1/runs/{SEGMENT}/approval", Handler.approval),
    route("POST", rf"/v1/runs/{SEGMENT}/clarify", Handler.clarify),
    route("POST", rf"/v1/runs/{SEGMENT}/resolve-unknown", Handler.resolve_unknown),
    route("GET", r"/x/me", Handler.me),
    route("PUT", r"/x/me", Handler.set_display),
    route("PUT", r"/x/level", Handler.set_level),
    route("PUT", r"/x/effort", Handler.set_effort),
    route("GET", r"/x/claude", Handler.claude),
    route("GET", r"/x/limits", Handler.limits),
    route("GET", r"/x/login", Handler.claude),
    route("POST", r"/x/claude/reconnect", Handler.reconnect),
    route("POST", r"/x/login", Handler.reconnect),
    route("POST", r"/x/claude/code", Handler.claude_code),
    route("POST", r"/x/login/code", Handler.claude_code),
    route("POST", r"/x/logout", Handler.ok),
    route("GET", r"/x/files", Handler.files),
    route("POST", r"/x/files", Handler.upload),
    route("DELETE", r"/x/files", Handler.file_delete),
    route("GET", r"/x/files/raw", Handler.file_raw),
    route("HEAD", r"/x/files/raw", Handler.file_raw),
    route("GET", rf"/x/f/{SEGMENT}/{SEGMENT}", Handler.signed_file),
    route("HEAD", rf"/x/f/{SEGMENT}/{SEGMENT}", Handler.signed_file),
    route("GET", r"/x/projects", Handler.list_projects),
    route("POST", r"/x/projects", Handler.create_project),
    route("GET", rf"/x/projects/{SEGMENT}", Handler.get_project),
    route("PATCH", rf"/x/projects/{SEGMENT}", Handler.patch_project),
    route("DELETE", rf"/x/projects/{SEGMENT}", Handler.delete_project),
    route("POST", rf"/x/projects/{SEGMENT}/skills", Handler.import_skill),
    route("GET", rf"/x/projects/{SEGMENT}/skills/{SEGMENT}", Handler.get_skill),
    route("PUT", rf"/x/projects/{SEGMENT}/skills/{SEGMENT}", Handler.put_skill),
    route("DELETE", rf"/x/projects/{SEGMENT}/skills/{SEGMENT}", Handler.delete_skill),
    route("POST", rf"/x/projects/{SEGMENT}/files", Handler.upload_project_files),
    route("DELETE", rf"/x/projects/{SEGMENT}/files", Handler.delete_project_file),
    route("POST", rf"/x/projects/{SEGMENT}/groups", Handler.create_group),
    route("PATCH", rf"/x/projects/{SEGMENT}/groups/{SEGMENT}", Handler.rename_group),
    route("DELETE", rf"/x/projects/{SEGMENT}/groups/{SEGMENT}", Handler.delete_group),
    route("GET", r"/x/connections", Handler.connections),
    route("PUT", rf"/x/connections/{SEGMENT}/confirm", Handler.connection_missing),
    route("DELETE", rf"/x/connections/{SEGMENT}", Handler.connection_missing),
    route("POST", rf"/x/connections/{SEGMENT}/{SEGMENT}", Handler.connection_action),
    route("GET", r"/x/macs", Handler.macs),
    route("DELETE", rf"/x/macs/{SEGMENT}", Handler.connection_missing),
    route("GET", r"/x/speech", Handler.speech),
    route("PUT", r"/x/speech", Handler.speech),
    route("POST", r"/x/speech/say", Handler.speech_off),
    route("GET", rf"/x/speech/runs/{SEGMENT}", Handler.speech_off),
    route("GET", rf"/x/speech/runs/{SEGMENT}/events", Handler.speech_off),
    route("POST", r"/x/transcribe", Handler.transcribe),
    route("POST", r"/x/pair", Handler.pair),
    route("POST", r"/x/auth/google", Handler.pair),
    route("POST", r"/fake/reset", Handler.fake_reset),
    route("POST", r"/fake/send", Handler.fake_send),
    route("POST", r"/fake/release", Handler.fake_release),
    route("POST", r"/fake/joins", Handler.fake_joins),
    route("POST", r"/fake/delay", Handler.fake_delay),
    route("POST", r"/fake/join", Handler.fake_join),
    route("POST", r"/fake/photo", Handler.fake_photo),
    route("POST", r"/fake/background", Handler.fake_background),
    route("POST", r"/fake/background/finish", Handler.fake_background_finish),
    route("POST", r"/fake/display", Handler.fake_display),
    route("POST", r"/fake/limits", Handler.fake_limits),
    route("GET", r"/fake/state", Handler.fake_state),
    route("POST", r"/fake/connections", Handler.fake_connections),
    route("GET", r"/fake/oauth", Handler.fake_oauth),
    route("GET", r"/fake/projects", Handler.fake_projects),
    route("POST", r"/fake/groups", Handler.fake_groups),
]


def main():
    global HUB
    parser = argparse.ArgumentParser()
    parser.add_argument("--port", type=int, default=8765)
    parser.add_argument("--host", default="127.0.0.1")
    parser.add_argument("--scenario", default="probe", choices=sorted(SCENARIOS))
    parser.add_argument("--person-runs", type=int, default=4)
    parser.add_argument("--join", action="store_true")
    parser.add_argument("--assets")
    options = parser.parse_args()
    global ASSETS
    ASSETS = options.assets
    HUB = Hub(options.scenario, max(1, options.person_runs), options.join)
    server = ThreadingHTTPServer((options.host, options.port), Handler)
    server.daemon_threads = True
    sys.stderr.write(f"fake hub on http://{options.host}:{options.port} scenario={options.scenario} join={options.join}\n")
    sys.stderr.flush()
    try:
        server.serve_forever()
    except KeyboardInterrupt:
        pass
    finally:
        server.server_close()


if __name__ == "__main__":
    main()
