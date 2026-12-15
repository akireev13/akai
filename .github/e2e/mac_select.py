import argparse
import json
import os
import subprocess
import sys
import time

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import mac_probe_ax as ax
import mac_probe_cg as cg

COMMAND = 0x100000
KEY_A = 0
KEY_C = 8
ESCAPE = 53
LEFT_DRAGGED = 6
RIGHT_DOWN = 3
RIGHT_UP = 4
RIGHT_BUTTON = 1
CODE = "curl -s https://example.org/slots | jq '.free'"


def press(code, flags=0):
    for down in (True, False):
        event = cg.CG.CGEventCreateKeyboardEvent(None, code, down)
        cg.CG.CGEventSetFlags(event, flags)
        cg.post(event)
        time.sleep(0.03)


class Select:
    def __init__(self, args):
        self.binary = os.path.join(args.app, "Contents", "MacOS", "Akai")
        self.out = os.path.abspath(args.out)
        os.makedirs(self.out, exist_ok=True)
        self.docs = os.path.expanduser("~/Library/Containers/dev.kireyeu.akai/Data/Documents")
        self.process = None
        self.app = None
        self.wid = None
        self.up = 1
        self.results = []
        self.notes = []
        self.started = time.time()

    def log(self, text):
        print(f"[{time.time() - self.started:6.1f}s] {text}", flush=True)

    def note(self, text):
        self.notes.append(text)
        self.log(text)

    def record(self, ok, title, detail="", counted=True):
        self.results.append({"ok": bool(ok), "title": title, "detail": detail, "counted": counted})
        mark = ("PASS" if ok else "FAIL") if counted else "INFO"
        print(f"{mark} {title}" + (f" — {detail}" if detail else ""), flush=True)
        return ok

    def launch(self, screen, style="Light", native=True):
        self.quit()
        folders = (self.docs, os.path.expanduser("~/Documents"))
        for folder in folders:
            try:
                os.remove(os.path.join(folder, "macselect.window"))
            except OSError:
                pass
        log = open(os.path.join(self.out, "app.log"), "a")
        arguments = [self.binary, "-AkaiDemo", screen, "-AkaiClaude", "on", "-AkaiSnapshot", "macselect", "-AkaiWindow", "fit",
                     "-AkaiNativeText", "YES" if native else "NO", "-AppleInterfaceStyle", style,
                     "-AppleLanguages", "(ru)", "-AppleLocale", "ru_RU"]
        self.process = subprocess.Popen(arguments, stdout=log, stderr=subprocess.STDOUT)
        self.app = ax.App(self.process.pid)
        self.wid = None
        deadline = time.monotonic() + 45
        while time.monotonic() < deadline and self.wid is None:
            for folder in folders:
                try:
                    with open(os.path.join(folder, "macselect.window")) as handle:
                        self.wid = handle.read().strip()
                except OSError:
                    pass
            time.sleep(0.5)
        time.sleep(1.5)
        if self.app.activate():
            subprocess.run(["osascript", "-e", f'tell application "System Events" to set frontmost of (first process whose unix id is {self.process.pid}) to true'],
                           capture_output=True, timeout=20)
        time.sleep(0.8)
        self.log(f"launched {screen} {style} native={native} window={self.wid}")
        if self.wid is None:
            self.diagnose(f"{screen}-{style.lower()}-{'new' if native else 'old'}")
            self.record(False, f"The app shows its window ({screen}, {style}, {'new' if native else 'old'} view)")
            return False
        return True

    def diagnose(self, name):
        alive = self.process is not None and self.process.poll() is None
        self.note(f"no window for {name}; process alive {alive}, exit {None if alive else self.process.returncode}")
        if alive:
            subprocess.run(["sample", str(self.process.pid), "3", "-file", os.path.join(self.out, f"sample-{name}.txt")], capture_output=True, timeout=60)
        result = subprocess.run(["log", "show", "--last", "2m", "--style", "compact", "--predicate",
                                 'process == "Akai" AND (eventMessage CONTAINS[c] "exception" OR eventMessage CONTAINS[c] "terminating" OR messageType == fault)'],
                                capture_output=True, text=True, timeout=120)
        with open(os.path.join(self.out, f"log-{name}.txt"), "w") as handle:
            handle.write(result.stdout[:30000] + "\n…\n" + result.stdout[-8000:] + result.stderr[-2000:])
        reports = os.path.expanduser("~/Library/Logs/DiagnosticReports")
        try:
            for item in os.listdir(reports):
                if item.startswith("Akai"):
                    subprocess.run(["cp", os.path.join(reports, item), self.out], capture_output=True, timeout=10)
        except OSError:
            pass

    def quit(self):
        if self.process and self.process.poll() is None:
            self.process.terminate()
            try:
                self.process.wait(timeout=10)
            except subprocess.TimeoutExpired:
                self.process.kill()
        self.process = None
        time.sleep(1)

    def shot(self, name):
        path = os.path.join(self.out, f"{name}.png")
        if self.wid:
            result = subprocess.run(["screencapture", "-x", "-o", f"-l{self.wid}", path], capture_output=True, timeout=30)
            if result.returncode == 0:
                self.log(f"shot {path}")
                return path
        subprocess.run(["screencapture", "-x", path], capture_output=True, timeout=30)
        self.log(f"shot {path} (screen)")
        return path

    def dump(self, name):
        snap = self.app.snapshot()
        snap.dump(os.path.join(self.out, f"tree-{name}.txt"))
        rows = [{"role": element.role, "text": element.text()[:80], **element.frame()} for element in snap.elements
                if element.role in ("AXStaticText", "AXGroup", "AXButton") and element.w > 0 and element.text()]
        with open(os.path.join(self.out, f"ax-{name}.json"), "w") as handle:
            json.dump(rows, handle, ensure_ascii=False, indent=1)
        return snap

    @staticmethod
    def find(snap, prefix):
        found = [element for element in snap.elements if element.role == "AXStaticText" and element.w > 0 and element.h > 0
                 and any(isinstance(text, str) and text.startswith(prefix) for text in (element.value, element.description, element.title))]
        return found[0] if found else None

    @staticmethod
    def limits(snap):
        areas = [element for element in snap.elements if element.role == "AXScrollArea" and element.w > 300]
        area = max(areas, key=lambda element: element.w * element.h) if areas else snap.window
        if area is None:
            return None, 0, 0
        top, bottom = area.y + 4, area.y + area.h - 4
        fields = [element for element in snap.elements if element.role in ("AXTextField", "AXTextArea") and element.w > 400 and element.y > area.y + area.h * 0.5]
        if fields:
            bottom = min(bottom, max(fields, key=lambda element: element.y).y - 8)
        return area, top, bottom

    def reveal(self, first, last, tries=40):
        for _ in range(tries):
            snap = self.app.snapshot()
            area, top, bottom = self.limits(snap)
            if area is None:
                return snap, None, None
            a, b = self.find(snap, first), self.find(snap, last)
            if a and b and a.y >= top and b.y + b.h <= bottom:
                return snap, a, b
            if a is None or a.y < top:
                toward_top = True
            elif b is None or b.y + b.h > bottom:
                toward_top = False
            else:
                return snap, a, b
            reference = a or b
            x, y = area.x + area.w / 2, area.y + area.h / 2
            cg.wheel(x, y, (2 if toward_top else -2) * self.up)
            time.sleep(0.5)
            if reference is not None:
                after = self.find(self.app.snapshot(), first if reference is a else last)
                if after is not None and after.y != reference.y and (after.y > reference.y) != toward_top:
                    self.up = -self.up
                    self.log("wheel direction flipped")
        snap = self.app.snapshot()
        return snap, self.find(snap, first), self.find(snap, last)

    def to_top(self, prefix, tries=40):
        for _ in range(tries):
            snap = self.app.snapshot()
            area, top, _ = self.limits(snap)
            if area is None:
                return None
            element = self.find(snap, prefix)
            if element is not None and element.y >= top:
                return element
            cg.wheel(area.x + area.w / 2, area.y + area.h / 2, 3 * self.up)
            time.sleep(0.4)
            if element is not None:
                after = self.find(self.app.snapshot(), prefix)
                if after is not None and after.y < element.y:
                    self.up = -self.up
        return None

    def drag(self, start, end, steps=30):
        cg.move_checked(start[0], start[1], 0.2)
        down = cg.CG.CGEventCreateMouseEvent(None, cg.LEFT_DOWN, cg.CGPoint(*start), 0)
        cg.CG.CGEventSetIntegerValueField(down, cg.CLICK_STATE, 1)
        cg.post(down)
        time.sleep(0.2)
        for index in range(1, steps + 1):
            x = start[0] + (end[0] - start[0]) * index / steps
            y = start[1] + (end[1] - start[1]) * index / steps
            cg.post(cg.CG.CGEventCreateMouseEvent(None, LEFT_DRAGGED, cg.CGPoint(x, y), 0))
            time.sleep(0.03)
        time.sleep(0.3)
        up = cg.CG.CGEventCreateMouseEvent(None, cg.LEFT_UP, cg.CGPoint(*end), 0)
        cg.CG.CGEventSetIntegerValueField(up, cg.CLICK_STATE, 1)
        cg.post(up)
        time.sleep(0.4)

    def double_click(self, x, y):
        cg.move_checked(x, y, 0.15)
        for count in (1, 2):
            for kind in (cg.LEFT_DOWN, cg.LEFT_UP):
                event = cg.CG.CGEventCreateMouseEvent(None, kind, cg.CGPoint(x, y), 0)
                cg.CG.CGEventSetIntegerValueField(event, cg.CLICK_STATE, count)
                cg.post(event)
                time.sleep(0.04)
        time.sleep(0.4)

    def right_click(self, x, y):
        cg.move_checked(x, y, 0.15)
        for kind in (RIGHT_DOWN, RIGHT_UP):
            event = cg.CG.CGEventCreateMouseEvent(None, kind, cg.CGPoint(x, y), RIGHT_BUTTON)
            cg.CG.CGEventSetIntegerValueField(event, cg.CLICK_STATE, 1)
            cg.post(event)
            time.sleep(0.08)

    def menu_titles(self, x, y, timeout=6):
        deadline = time.monotonic() + timeout
        system = ax.AX.AXUIElementCreateSystemWide()
        points = [(x + dx, y + dy) for dy in (14, 40, -14, -40, 80, -80) for dx in (40, -40, 120)]
        while time.monotonic() < deadline:
            for px, py in points:
                out = ax.c_void_p()
                if ax.AX.AXUIElementCopyElementAtPosition(system, px, py, ax.byref(out)) != 0 or not out.value:
                    continue
                handle = ax.Handle(out.value)
                for _ in range(4):
                    role, _ = ax.copy(handle.ref, "AXRole")
                    if role == "AXMenu":
                        kids, _ = ax.copy(handle.ref, "AXChildren")
                        titles = []
                        for kid in kids or []:
                            if isinstance(kid, ax.Handle):
                                title, _ = ax.copy(kid.ref, "AXTitle")
                                if isinstance(title, str) and title:
                                    titles.append(title)
                        if titles:
                            return titles
                    parent, _ = ax.copy(handle.ref, "AXParent")
                    if not isinstance(parent, ax.Handle):
                        break
                    handle = parent
            time.sleep(0.3)
        return []

    @staticmethod
    def clipboard(value=None):
        if value is not None:
            subprocess.run(["pbcopy"], input=value.encode(), timeout=10)
            return value
        return subprocess.run(["pbpaste"], capture_output=True, timeout=10).stdout.decode("utf-8", "replace")

    def copy_selection(self):
        self.clipboard("sentinel")
        press(KEY_C, COMMAND)
        time.sleep(0.6)
        return self.clipboard()

    @staticmethod
    def brief(text):
        flat = text.replace("\n", "⏎")
        return flat if len(flat) <= 220 else f"{flat[:110]} … {flat[-100:]}"

    def drag_copy(self, title, first, last, expected, name, counted=True, forbidden=()):
        snap, a, b = self.reveal(first, last)
        if a is None or b is None:
            self.dump(f"{name}-missing")
            return self.record(False, title, f"not on screen: {first!r} {'found' if a else 'missing'}, {last!r} {'found' if b else 'missing'}", counted)
        start = (a.x + 1, a.y + min(9, a.h / 2))
        end = (b.x + b.w - 2, b.y + b.h - min(7, b.h / 2))
        self.drag(start, end)
        self.shot(f"{name}-selected")
        text = self.copy_selection()
        missing = [part for part in expected if part not in text]
        extra = [part for part in forbidden if part in text]
        return self.record(not missing and not extra, title, f"{'missing ' + str(missing) + '; ' if missing else ''}{'extra ' + str(extra) + '; ' if extra else ''}pasteboard «{self.brief(text)}»", counted)

    def look(self):
        for style in ("Light", "Dark"):
            for native in (False, True):
                tag = f"{'new' if native else 'old'}-{style.lower()}"
                if not self.launch("markdown", style, native):
                    continue
                time.sleep(2)
                self.shot(f"look-{tag}-bottom")
                self.dump(f"look-{tag}-bottom")
                heading = self.to_top("Переезд в Лиссабон")
                time.sleep(1)
                self.shot(f"look-{tag}-top")
                self.dump(f"look-{tag}-top")
                self.record(heading is not None, f"Rich answer scrolled to its heading ({tag})", counted=False)
        for native in (False, True):
            tag = "new" if native else "old"
            if not self.launch("select", "Light", native):
                continue
            time.sleep(2)
            self.to_top("Начало вопроса")
            time.sleep(1)
            self.shot(f"look-select-{tag}-light")
            self.dump(f"look-select-{tag}-light")

    def selection(self):
        if not self.launch("select", "Light", True):
            return
        time.sleep(2)
        self.dump("select-start")
        self.drag_copy("Drag from the first paragraph of an answer to its last copies the list, code and table between",
                       "Начало ответа", "Конец ответа", ["Начало ответа", "NIF", "ActivoBank", "curl -s", "Этап", "Конец ответа"], "answer")
        snap, a, b = self.reveal("Начало ответа", "Конец ответа")
        nif = self.find(snap, "NIF")
        if nif is not None:
            self.right_click(nif.x + min(40, nif.w / 2), nif.y + nif.h / 2)
            titles = self.menu_titles(nif.x + 40, nif.y + nif.h / 2)
            self.shot("answer-menu-in-selection")
            self.record(any("Скопировать" in title or "Копировать" in title or "Copy" in title for title in titles),
                        "Right click inside a selection opens the text menu with Copy", ", ".join(titles))
            press(ESCAPE)
            time.sleep(0.6)
        if a is not None:
            cg.click(a.x + 30, a.y + min(9, a.h / 2))
            time.sleep(0.4)
            press(KEY_A, COMMAND)
            time.sleep(0.4)
            self.shot("answer-select-all")
            text = self.copy_selection()
            ok = all(part in text for part in ("Начало ответа", "curl -s", "Конец ответа")) and "Начало вопроса" not in text and "Первая мысль" not in text
            self.record(ok, "Cmd+A selects the whole answer and only it", f"pasteboard «{self.brief(text)}»")
        snap, a, b = self.reveal("Начало ответа", "Конец ответа")
        if b is not None:
            cg.click(b.x + 30, b.y + min(9, b.h / 2))
            time.sleep(0.4)
            self.right_click(b.x + 60, b.y + min(9, b.h / 2))
            titles = self.menu_titles(b.x + 60, b.y + min(9, b.h / 2))
            self.shot("answer-menu-outside-selection")
            self.record(bool(titles), "Right click on unselected answer text opens a menu", ", ".join(titles), counted=False)
            press(ESCAPE)
            time.sleep(0.6)
            words = b.text().split()
            self.double_click(b.x + 4, b.y + min(9, b.h / 2))
            text = self.copy_selection()
            self.record(text.strip() and len(text.split()) == 1 and text.strip() in b.text(), "Double click selects one word", f"pasteboard «{self.brief(text)}», first word {words[0] if words else ''!r}")
        snap = self.app.snapshot()
        buttons = [element for element in snap.elements if element.role == "AXButton" and abs(element.h - 36) < 1.5 and 43 <= element.w <= 120
                   and any(isinstance(text, str) and ("Скопировать" in text or "Copy" in text) for text in (element.description, element.title))]
        if buttons:
            self.clipboard("sentinel")
            cg.click(*buttons[0].center())
            time.sleep(0.5)
            self.shot("code-copied")
            text = self.clipboard()
            self.record(text.strip() == CODE, "The code block copy button copies the code", f"pasteboard «{self.brief(text)}»")
        else:
            self.record(False, "The code block copy button is in the accessibility tree")
        self.drag_copy("Drag across a multi-line user message copies both ends", "Начало вопроса", "Конец вопроса",
                       ["Начало вопроса", "С чего начать", "Конец вопроса"], "user", forbidden=("Первая мысль",))
        self.drag_copy("Drag across the thoughts copies both paragraphs", "Первая мысль", "Вторая мысль",
                       ["Первая мысль", "Вторая мысль"], "thoughts")
        if not self.launch("select", "Light", False):
            return
        time.sleep(2)
        self.drag_copy("Old view (MarkdownUI): the same drag across the answer", "Начало ответа", "Конец ответа",
                       ["Начало ответа", "NIF", "curl -s", "Конец ответа"], "old-answer", counted=False)

    def run(self):
        self.log(f"display {cg.display()} preflight {cg.preflight()} trusted {ax.trusted()}")
        try:
            self.selection()
            self.look()
        finally:
            self.quit()
        counted = [result for result in self.results if result["counted"]]
        failed = [result for result in counted if not result["ok"]]
        lines = [f"## Mac selection probe: {len(counted) - len(failed)}/{len(counted)} passed", ""]
        for result in self.results:
            mark = ("✅" if result["ok"] else "❌") if result["counted"] else "ℹ️"
            lines.append(f"- {mark} {result['title']}" + (f" — {result['detail']}" if result["detail"] else ""))
        with open(os.path.join(self.out, "summary.md"), "w") as handle:
            handle.write("\n".join(lines) + "\n")
        with open(os.path.join(self.out, "results.json"), "w") as handle:
            json.dump({"results": self.results, "notes": self.notes}, handle, ensure_ascii=False, indent=1)
        return 1 if failed or not counted else 0


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("--app", required=True)
    parser.add_argument("--hub", default="")
    parser.add_argument("--out", required=True)
    args = parser.parse_args()
    sys.exit(Select(args).run())


if __name__ == "__main__":
    main()
