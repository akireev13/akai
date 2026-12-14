import argparse
import ctypes
import json
import os
import re
import shutil
import subprocess
import sys
import threading
import time
import traceback
import urllib.request

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))

import mac_probe_cg as cg
from mac_probe_ax import App, trusted

try:
    from PIL import Image, ImageChops, ImageStat
except ImportError:
    Image = None

PARAGRAPH = re.compile(r"^Абзац ([АБД])(\d+)\.(\d+)")
BUTTON_ID = "chat.scrollToBottom"
BUTTON_LABELS = ("Прокрутить вниз", "Scroll to bottom")
CHAT_A = "ses_scroll_a"
CHAT_B = "ses_scroll_b"
LAST_A = "А16.3"
LAST_B = "Б12.6"
LAST_D = "Д1.14"
SAME_CROP = 0.002
LIVE = ("queued", "running", "waiting_for_approval")
THOUGHT_TITLES = ("Мысли", "Думаю", "Думал", "Thoughts", "Thinking", "Thought for")
REASONING = "Отвечу подробно"
CAPTURE_FROM = 105
SHIFT = 0x20000
COMMAND = 0x100000
KEY_A = 0
KEY_V = 9
KEY_DELETE = 51
COMPOSER_LIMIT = 12
LONG_LINE = ("Да, звучит неплохо. Давай попробуем такую симуляцию прогнать на один год и посмотрим, как поведут себя зонты, войны и сажа, "
             "что станет с климатом к концу года и где модель ошибается сильнее всего.")


def press(code, flags=0):
    for down in (True, False):
        event = cg.CG.CGEventCreateKeyboardEvent(None, code, down)
        cg.CG.CGEventSetFlags(event, flags)
        cg.post(event)
        time.sleep(0.02)


def typing(text, interval=0.03):
    for character in text:
        units = character.encode("utf-16-le")
        codes = (ctypes.c_uint16 * (len(units) // 2)).from_buffer_copy(units)
        for down in (True, False):
            event = cg.CG.CGEventCreateKeyboardEvent(None, 0, down)
            cg.CG.CGEventKeyboardSetUnicodeString(event, len(codes), codes)
            cg.CG.CGEventSetFlags(event, 0)
            cg.post(event)
            time.sleep(0.01)
        time.sleep(interval)


def key_order(key):
    match = re.match(r"([АБД])(\d+)\.(\d+)", key)
    return (match.group(1), int(match.group(2)), int(match.group(3))) if match else (key, 0, 0)


class Failure(Exception):
    pass


class View:
    def __init__(self, snap):
        self.snap = snap
        self.window = snap.window
        self.paragraphs = []
        matched = {}
        for element in snap.elements:
            if element.w <= 0 or element.h <= 0:
                continue
            for text in (element.value, element.description, element.title):
                if isinstance(text, str):
                    match = PARAGRAPH.match(text)
                    if match:
                        matched[element.index] = f"{match.group(1)}{match.group(2)}.{match.group(3)}"
                        break
        redundant = set()
        for index in matched:
            for ancestor in snap.ancestors(snap.elements[index]):
                if ancestor.index in matched:
                    redundant.add(ancestor.index)
        for index, key in matched.items():
            if index not in redundant:
                self.paragraphs.append((key, snap.elements[index]))
        self.paragraphs.sort(key=lambda item: item[1].y)
        counts = {}
        for _, element in self.paragraphs:
            for ancestor in snap.ancestors(element):
                if ancestor.role == "AXScrollArea":
                    counts[ancestor.index] = counts.get(ancestor.index, 0) + 1
                    break
        if counts:
            self.area = snap.elements[max(counts, key=counts.get)]
        else:
            areas = [element for element in snap.elements if element.role == "AXScrollArea" and element.w > 300]
            self.area = max(areas, key=lambda element: element.w * element.h) if areas else None
        self.field = None
        if self.area:
            fields = [element for element in snap.elements if element.role in ("AXTextField", "AXTextArea") and element.w > 0
                      and self.area.x - 1 <= element.x <= self.area.x + self.area.w and element.y > self.area.y + self.area.h * 0.5]
            self.field = max(fields, key=lambda element: element.y) if fields else None
        if self.area:
            self.top = self.area.y
            self.bottom = min(self.area.y + self.area.h, self.field.y - 8) if self.field else self.area.y + self.area.h
            self.center_x = self.area.x + self.area.w / 2
            inside = set()
            self.content_bottom = None
            for element in snap.elements:
                if element.index == self.area.index or element.h <= 0 or element.h >= self.area.h:
                    continue
                chain = list(snap.ancestors(element))
                if any(item.role == "AXScrollBar" for item in [element] + chain):
                    continue
                if any(item.index == self.area.index for item in chain):
                    inside.add(element.index)
                    self.content_bottom = max(self.content_bottom or 0, element.y + element.h)
        else:
            self.top = self.bottom = self.center_x = self.content_bottom = None
        self.button = None
        for element in snap.elements:
            if element.w <= 0 or element.h <= 0:
                continue
            if element.identifier == BUTTON_ID:
                self.button = element
                break
            if element.role == "AXButton" and (element.description in BUTTON_LABELS or element.title in BUTTON_LABELS or element.help in BUTTON_LABELS):
                self.button = element
        titled = [element for element in snap.elements if element.w > 0 and element.h > 0
                  and any(isinstance(text, str) and text.startswith(THOUGHT_TITLES) for text in (element.description, element.title, element.value))]
        buttons = [element for element in titled if element.role == "AXButton"]
        self.thoughts = max(buttons or titled, key=lambda element: element.y) if titled else None
        reasoning = [element for element in snap.elements if element.w > 0 and element.h > 0
                     and any(isinstance(text, str) and text.startswith(REASONING) for text in (element.description, element.title, element.value))]
        self.reasoning = max(reasoning, key=lambda element: element.y) if reasoning else None
        self.rows = {element.identifier[len("chat-row-"):]: element for element in snap.elements if isinstance(element.identifier, str) and element.identifier.startswith("chat-row-")}

    @property
    def height(self):
        return (self.bottom - self.top) if self.area else 0

    def overlap(self, element):
        if not self.area:
            return 0
        return max(0.0, min(element.y + element.h, self.bottom) - max(element.y, self.top))

    def visible(self, element, share=0.5):
        overlap = self.overlap(element)
        return overlap >= share * element.h or overlap >= 60

    def visible_paragraphs(self, share=0.5):
        return [(key, element) for key, element in self.paragraphs if self.visible(element, share)]

    def find(self, key):
        found = [element for item, element in self.paragraphs if item == key]
        return found[-1] if found else None

    def shows(self, key, share=0.9):
        element = self.find(key)
        return bool(element) and self.visible(element, share)

    def keys(self, prefix=None):
        return [key for key, _ in self.visible_paragraphs() if prefix is None or key.startswith(prefix)]

    def newest(self, prefix):
        items = [(key, element) for key, element in self.paragraphs if key.startswith(prefix)]
        if not items:
            return None, None
        return max(items, key=lambda item: (item[1].y, key_order(item[0])))

    def signature(self):
        return tuple((key, round(element.y)) for key, element in self.visible_paragraphs()) + (("button", bool(self.button)),)

    def frames(self):
        return [{"key": key, **element.frame()} for key, element in self.visible_paragraphs()]

    def chat_rect(self):
        if not self.area:
            return None
        return (self.area.x, self.top, self.area.w - 20, self.bottom - self.top - 12)

    def summary(self):
        keys = self.keys()
        return {
            "visible": f"{keys[0]}…{keys[-1]} ({len(keys)})" if keys else "none",
            "button": self.button.frame() if self.button else None,
            "area": self.area.frame() if self.area else None,
            "field": self.field.frame() if self.field else None,
            "elements": len(self.snap),
            "ax_seconds": round(self.snap.seconds, 2),
        }


def cpu_seconds(pid):
    result = subprocess.run(["ps", "-o", "cputime=", "-p", str(pid)], capture_output=True, text=True)
    text = result.stdout.strip()
    if not text:
        return None
    days = 0
    if "-" in text:
        day, text = text.split("-", 1)
        days = int(day)
    total = 0.0
    for part in text.split(":"):
        total = total * 60 + float(part)
    return days * 86400 + total


class CpuMonitor(threading.Thread):
    def __init__(self, pid, path, started):
        super().__init__(daemon=True)
        self.pid = pid
        self.path = path
        self.started = started
        self.samples = []
        self.stopped = threading.Event()

    def run(self):
        with open(self.path, "w") as handle:
            handle.write("seconds,cpu_seconds,busy\n")
            while not self.stopped.is_set():
                value = cpu_seconds(self.pid)
                if value is None:
                    break
                now = time.monotonic()
                busy = None
                if self.samples:
                    last_time, last_value = self.samples[-1]
                    busy = (value - last_value) / max(now - last_time, 0.001)
                self.samples.append((now, value))
                handle.write(f"{now - self.started:.1f},{value:.2f},{'' if busy is None else f'{busy:.2f}'}\n")
                handle.flush()
                self.stopped.wait(1.0)

    def busy(self, seconds):
        if len(self.samples) < 2:
            return None
        end_time, end_value = self.samples[-1]
        for sample_time, sample_value in reversed(self.samples):
            if end_time - sample_time >= seconds:
                return round((end_value - sample_value) / (end_time - sample_time), 2)
        start_time, start_value = self.samples[0]
        return round((end_value - start_value) / max(end_time - start_time, 0.001), 2)


class Probe:
    def __init__(self, args):
        self.binary = os.path.join(args.app, "Contents", "MacOS", "Akai")
        self.hub = args.hub.rstrip("/")
        self.out = os.path.abspath(args.out)
        self.docs = os.path.expanduser("~/Library/Containers/dev.kireyeu.akai/Data/Documents")
        os.makedirs(self.out, exist_ok=True)
        self.results = []
        self.shots = []
        self.notes = []
        self.process = None
        self.ax = None
        self.wid = None
        self.shot_index = 0
        self.up = 1
        self.input_method = None
        self.started = time.time()
        self.display = cg.display()
        self.input_ok = None
        self.ax_ok = None
        self.saved = {}
        self.step = 0
        self.good = None
        self.hangs = {}
        self.thoughts = os.environ.get("MAC_PROBE_THOUGHTS", "yes") != "no"
        self.attempt = 0

    def log(self, text):
        print(f"[{time.time() - self.started:6.1f}s] {text}", flush=True)

    def note(self, text):
        self.notes.append(text)
        self.log(f"NOTE {text}")

    def record(self, step, ident, kind, ok, title, detail="", data=None, shots=None, status=None):
        status = status or ("PASS" if ok else "FAIL")
        entry = {"step": step, "id": ident, "kind": kind, "status": status, "title": title, "detail": detail, "data": data or {}, "shots": shots or []}
        self.results.append(entry)
        print(f"{status} [{kind}] {ident} {title}" + (f" — {detail}" if detail else ""), flush=True)
        return ok

    def http(self, method, path, body=None):
        data = json.dumps(body).encode() if body is not None else None
        request = urllib.request.Request(self.hub + path, data=data, method=method, headers={"Authorization": "Bearer macprobe", "Content-Type": "application/json"})
        with urllib.request.urlopen(request, timeout=10) as response:
            return json.loads(response.read() or b"{}")

    def runs(self, session=CHAT_A):
        try:
            state = self.http("GET", "/fake/state")
        except Exception as error:
            self.log(f"fake state failed: {error}")
            return []
        return [run for run in state.get("runs", []) if run.get("session_id") == session]

    def long_run(self, since=0):
        runs = [run for run in self.runs() if run.get("behaviour") == "long" and run.get("created", 0) >= since]
        return runs[-1] if runs else None

    def launch(self, style, tag="", extra=()):
        for folder in (self.docs, os.path.expanduser("~/Documents")):
            for name in ("macprobe.window", "macprobe.info", "probe-scroll.txt"):
                try:
                    os.remove(os.path.join(folder, name))
                except OSError:
                    pass
        self.style = style.lower() + tag
        log = open(os.path.join(self.out, f"app-{self.style}.log"), "w")
        arguments = [self.binary, "-AkaiHubURL", self.hub, "-AkaiHubKey", "macprobe", "-AkaiOpenChat", CHAT_A, "-AkaiSnapshot", "macprobe",
                     "-AkaiWindow", "fit", "-AkaiScrollLog", "YES", "-AppleInterfaceStyle", style, "-AppleLanguages", "(ru)", "-AppleLocale", "ru_RU"] + list(extra)
        self.wheels = []
        self.launched_wall = time.time()
        self.process = subprocess.Popen(arguments, stdout=log, stderr=subprocess.STDOUT)
        self.log(f"launched {style} pid {self.process.pid}")
        self.cpu = CpuMonitor(self.process.pid, os.path.join(self.out, f"app-cpu-{self.style}.csv"), time.monotonic())
        self.cpu.start()
        self.ax = App(self.process.pid)
        self.wid = None
        deadline = time.monotonic() + 45
        while time.monotonic() < deadline and not self.wid:
            for folder in (self.docs, os.path.expanduser("~/Documents")):
                try:
                    with open(os.path.join(folder, "macprobe.window")) as handle:
                        self.wid = handle.read().strip() or None
                except OSError:
                    pass
            if self.process.poll() is not None:
                raise Failure(f"app exited with {self.process.returncode}")
            time.sleep(0.5)
        self.log(f"window id {self.wid}")
        self.activate()

    def activate(self):
        error = self.ax.activate()
        if error:
            subprocess.run(["osascript", "-e", f'tell application "System Events" to set frontmost of (first process whose unix id is {self.process.pid}) to true'],
                           capture_output=True, timeout=20)
        time.sleep(0.4)

    def quit(self):
        if getattr(self, "cpu", None):
            self.cpu.stopped.set()
        if self.process and self.process.poll() is None:
            self.process.terminate()
            try:
                self.process.wait(10)
            except subprocess.TimeoutExpired:
                self.process.kill()
        if self.process:
            for folder in (self.docs, os.path.expanduser("~/Documents")):
                source = os.path.join(folder, "probe-scroll.txt")
                if os.path.exists(source):
                    target = os.path.join(self.out, f"probe-scroll-{self.style}.txt")
                    origin = getattr(os.stat(source), "st_birthtime", None) or getattr(self, "launched_wall", None)
                    shutil.copyfile(source, target)
                    self.check_unfollow(target, origin, list(getattr(self, "wheels", [])))
                    break
        self.process = None

    def check_unfollow(self, path, origin=None, wheels=()):
        pattern = re.compile(r"^\s*(-?\d+\.\d+)\s+(.*)$")
        gesture, count, found, excused = None, None, [], []
        windows = [(start - origin - 0.5, end - origin + 2.0) for start, end in wheels] if origin else []
        with open(path, errors="replace") as handle:
            for line in handle:
                match = pattern.match(line)
                if not match:
                    continue
                moment, event = float(match.group(1)), match.group(2)
                if event.startswith(("phase interacting", "phase decelerating")):
                    gesture = moment
                elif event.startswith("count "):
                    count = (moment, event.split(" positioned")[0])
                elif event.startswith("unfollow: moved up"):
                    if gesture is not None and moment - gesture <= 2.0:
                        continue
                    if any(low <= moment <= high for low, high in windows):
                        excused.append(f"{moment:.3f}")
                        continue
                    found.append(f"{moment:.3f}" + (f" ({moment - count[0]:.2f}s after «{count[1]}»)" if count else ""))
        name = os.path.basename(path)
        self.record(f"log-{self.style}", f"{self.style}.unfollow", "behaviour", not found, "No «unfollow: moved up» without a user scroll (trackpad phase or harness wheel events) in the 2 s before it",
                    f"{name}: " + ("; ".join(found) if found else "none") + (f"; after harness wheel events (not counted): {', '.join(excused)}" if excused else "")
                    + ("" if origin else "; log start time unknown, wheel events not matched"), {"times": found, "wheel": excused, "windows": windows})
        time.sleep(1)

    def view(self):
        if self.process and self.process.poll() is not None:
            raise Failure(f"app exited with {self.process.returncode}")
        snap = self.ax.snapshot()
        if not len(snap) and self.process and self.process.poll() is None:
            self.unresponsive(snap)
        view = View(snap)
        if view.area is not None and view.window is not None:
            self.good = view
        return view

    def wait_for(self, condition, timeout, interval=0.3):
        deadline = time.monotonic() + timeout
        view = self.view()
        while not condition(view):
            if time.monotonic() > deadline:
                return view, False
            time.sleep(interval)
            view = self.view()
        return view, True

    def settle(self, timeout=6, quiet=2):
        deadline = time.monotonic() + timeout
        view = self.view()
        last = view.signature()
        stable = 0
        while time.monotonic() < deadline:
            time.sleep(0.35)
            view = self.view()
            current = view.signature()
            stable = stable + 1 if current == last else 0
            last = current
            if stable >= quiet:
                return view, True
        return view, False

    def dump(self, view, name):
        view.snap.dump(os.path.join(self.out, f"ax-{name}.txt"))

    def park(self, view=None):
        width, height = self.display["points"]
        window = view.window if view else None
        x, y = width - 30, height - 30
        if window and window.x <= x <= window.x + window.w and window.y <= y <= window.y + window.h:
            x, y = window.x + window.w / 2, window.y + 6
        cg.move(x, y)
        time.sleep(0.4)

    def shot(self, name):
        self.shot_index += 1
        path = os.path.join(self.out, f"{self.shot_index:02d}-{name}.png")
        command = ["screencapture", "-x", "-o", f"-l{self.wid}", path] if self.wid else ["screencapture", "-x", path]
        result = subprocess.run(command, capture_output=True, timeout=30)
        if result.returncode != 0 or not os.path.exists(path):
            subprocess.run(["screencapture", "-x", path], capture_output=True, timeout=30)
        self.shots.append(os.path.basename(path))
        return os.path.basename(path)

    def crop(self, shot, view, name):
        if view is None or not view.area or not view.window:
            view = self.good
        if Image is None or view is None or not os.path.exists(os.path.join(self.out, shot)):
            return None
        image = Image.open(os.path.join(self.out, shot)).convert("RGB")
        window = view.window
        if self.wid:
            scale = image.width / window.w if window.w else 1
            originx, originy = window.x, window.y
        else:
            scale = image.width / self.display["points"][0]
            originx, originy = 0, 0
        x, y, w, h = view.chat_rect()
        box = (round((x - originx) * scale), round((y - originy) * scale), round((x - originx + w) * scale), round((y - originy + h) * scale))
        cropped = image.crop(box)
        path = os.path.join(self.out, f"crop-{name}.png")
        cropped.save(path)
        return os.path.basename(path)

    def compare(self, first, second, name=None):
        if Image is None or not first or not second:
            return None
        a = Image.open(os.path.join(self.out, first)).convert("RGB")
        b = Image.open(os.path.join(self.out, second)).convert("RGB")
        if a.size != b.size:
            return {"changed": 1.0, "mean": None, "note": f"sizes differ {a.size} vs {b.size}"}
        difference = ImageChops.difference(a, b).convert("L")
        histogram = difference.histogram()
        total = a.size[0] * a.size[1]
        changed = sum(histogram[25:]) / total
        mean = sum(index * count for index, count in enumerate(histogram)) / total
        if name and changed > 0:
            difference.point(lambda value: 255 if value > 24 else 0).save(os.path.join(self.out, f"diff-{name}.png"))
        return {"changed": round(changed, 5), "mean": round(mean, 3)}

    def scroll_point(self, view):
        if view.area is None:
            view = self.good
        if view is None:
            raise Failure("no chat scroll area in the accessibility tree")
        return (view.center_x, view.top + view.height * 0.35)

    def phased(self, view, screens, momentum=True):
        x, y = self.scroll_point(view)
        distance = int(view.height * screens)
        started = time.monotonic()
        sent, events = cg.phased_scroll(x, y, self.up * distance, momentum=momentum)
        self.log(f"phased scroll {sent:+d} px in {events} events over {time.monotonic() - started:.2f}s at {round(x)},{round(y)}")
        return sent

    def unresponsive(self, snap):
        self.log(f"accessibility tree came back empty (AX error {snap.error}, {snap.seconds:.1f}s) while the app is running")
        hang = self.hangs.setdefault(self.hang_key(self.step), {"first": time.time() - self.started, "count": 0, "sample": None})
        hang["count"] += 1
        hang["last"] = time.time() - self.started
        if hang["sample"] is None:
            path = os.path.join(self.out, f"app-sample-step{self.hang_key(self.step)}.txt")
            self.sample(path)
            hang["sample"] = os.path.basename(path)
            hang["cpu"] = self.cpu.busy(5) if getattr(self, "cpu", None) else None
            self.note(f"step {self.step}: the app stopped answering accessibility requests (AX error {snap.error}); app CPU over the last 5 s {hang['cpu']}; main thread sampled into {hang['sample']}")

    def wheel(self, x, y, lines, interval=0.03):
        started = time.time()
        result = cg.wheel(x, y, lines, interval)
        self.wheels.append((started, time.time()))
        return result

    def hang_key(self, step):
        return f"{step}r{self.attempt}" if self.attempt else str(step)

    def gesture(self, view, screens, kind=None):
        kind = kind or os.environ.get("MAC_PROBE_GESTURE") or "phased"
        x, y = self.scroll_point(view)
        distance = int(view.height * screens)
        started = time.monotonic()
        if kind == "wheel":
            lines = max(1, distance // 10)
            self.wheel(x, y, self.up * lines, interval=0.02)
            self.log(f"classic wheel {lines} lines over {time.monotonic() - started:.2f}s")
        else:
            sent, events = cg.phased_scroll(x, y, self.up * distance, momentum=kind != "nomomentum")
            self.log(f"{kind} scroll {sent:+d} px in {events} events over {time.monotonic() - started:.2f}s")

    def sample(self, path):
        if not self.process:
            return
        try:
            subprocess.run(["sample", str(self.process.pid), "3", "-file", path], capture_output=True, timeout=90)
        except (OSError, subprocess.TimeoutExpired) as error:
            self.log(f"sample failed: {error}")

    def to_bottom_fallback(self, view):
        x, y = self.scroll_point(view)
        cg.phased_scroll(x, y, -self.up * 40000, step=400, momentum=False)
        time.sleep(1)

    def require(self, timeout=30):
        view = self.view()
        if view.area is not None:
            return view
        view = self.responsive(timeout)
        if view.area is None:
            raise Failure("the app stopped answering accessibility requests; the remaining steps are skipped")
        return view

    def responsive(self, timeout=20):
        view, ok = self.wait_for(lambda item: item.area is not None, timeout, 0.5)
        if not ok:
            self.note(f"no chat scroll area in the accessibility tree for {timeout}s")
        return view

    def check_input(self):
        target = (self.display["points"][0] / 2 + 13, self.display["points"][1] / 2 + 7)
        moved, at = cg.move_checked(*target, settle=0.3)
        self.input_ok = moved
        return moved, at

    def step1(self):
        self.launch("Light")
        view, loaded = self.wait_for(lambda item: item.find(LAST_A) is not None or len(item.paragraphs) > 0, 40)
        self.ax_ok = len(view.snap) > 0
        if not self.ax_ok:
            self.record(1, "1.ax", "mechanics", False, "Accessibility tree is readable", f"AXWindows error {view.snap.error}; AXIsProcessTrusted={trusted()} — the AX API is blocked for this process (TCC)")
            raise Failure("no accessibility tree")
        view, _ = self.settle(8)
        self.dump(view, "1-open")
        shot = self.shot("1-open")
        self.record(1, "1.ax", "mechanics", bool(view.paragraphs) and bool(view.area), "Accessibility tree shows the chat paragraphs and the scroll area",
                    f"{len(view.snap)} elements in {view.snap.seconds:.2f}s, {len(view.paragraphs)} paragraphs, area {view.area.frame() if view.area else None}, field {view.field.frame() if view.field else None}",
                    view.summary(), [shot])
        self.record(1, "1.rows", "mechanics", CHAT_A in view.rows and CHAT_B in view.rows, "Sidebar rows found by identifier", ", ".join(sorted(view.rows)))
        moved, at = self.check_input()
        self.record(1, "1.events", "mechanics", moved, "Synthetic mouse events reach the system (cursor follows a posted move)",
                    f"cursor at {round(at[0])},{round(at[1])}" + ("" if moved else " — CGEventPost events are dropped; TCC Accessibility/PostEvent is not granted to this process"),
                    {"preflight": cg.preflight(), "ax_trusted": trusted()})
        self.park(view)
        view, _ = self.settle(4)
        self.record(1, "1.bottom", "behaviour", view.shows(LAST_A), f"Chat A opens at the bottom: «Абзац {LAST_A}» visible", json.dumps(view.summary(), ensure_ascii=False), view.summary(), [shot])
        self.record(1, "1.nobutton", "feature", view.button is None, "No scroll-to-bottom button at the bottom", f"button {view.button.frame() if view.button else None}")
        return view

    def step2(self, before):
        before_shot = self.shot("2-before-scroll")
        before_crop = self.crop(before_shot, before, "2-before")
        top_before = before.keys()[:1]
        self.phased(before, 3)
        view, settled = self.settle(8)
        if view.shows(LAST_A) and view.keys()[:1] == top_before:
            self.note("phased scroll did not move the list; retrying with the opposite sign")
            self.up = -self.up
            self.phased(view, 3)
            view, settled = self.settle(8)
        self.park(view)
        view, settled = self.settle(4)
        shot = self.shot("2-scrolled")
        crop = self.crop(shot, view, "2-scrolled")
        change = self.compare(before_crop, crop)
        self.dump(view, "2-scrolled")
        moved = not view.shows(LAST_A, 0.1) and view.keys()[:1] != top_before
        self.record(2, "2.moved", "mechanics", moved, "Phased (trackpad) scroll moved the list up",
                    f"top paragraph {top_before} → {view.keys()[:1]}, crop changed {change}, settled={settled}", {"crop_change": change, **view.summary()}, [before_shot, shot])
        button = view.button
        ok = button is not None
        self.record(2, "2.button", "feature", ok, "Button appears after scrolling up", f"button {button.describe() if button else 'not in the accessibility tree'}", {}, [shot])
        if button:
            offset = button.center()[0] - view.center_x
            self.record(2, "2.centred", "feature", abs(offset) <= 6, "Button is centred over the chat column", f"button centre x {round(button.center()[0], 1)}, column centre {round(view.center_x, 1)}, offset {round(offset, 1)} pt")
            if view.field:
                gap = view.field.y - (button.y + button.h)
                self.record(2, "2.above", "feature", 0 <= gap <= 48, "Button sits just above the composer", f"gap from button bottom to composer text top {round(gap, 1)} pt, size {round(button.w)}x{round(button.h)}")
            else:
                self.record(2, "2.above", "feature", False, "Button sits just above the composer", "composer field not found")
        self.saved = {"frames": view.frames(), "crop": crop, "shot": shot}
        return view

    def open_chat(self, view, session, marker):
        row = view.rows.get(session)
        if not row:
            raise Failure(f"sidebar row {session} not found")
        moved, _ = cg.click(*row.center())
        view, ok = self.wait_for(lambda item: any(key.startswith(marker) for key in item.keys()), 8)
        return view, ok

    def step3(self, view):
        view, switched = self.open_chat(view, CHAT_B, "Б")
        self.park(view)
        view, _ = self.settle(6)
        shot = self.shot("3-chat-b")
        self.dump(view, "3-chat-b")
        self.record(3, "3.switch", "mechanics", switched and not view.keys("А"), "Click on «Ремонт кухни по шагам» opened chat B", f"visible {view.summary()['visible']}", view.summary(), [shot])
        self.record(3, "3.bottom", "behaviour", view.shows(LAST_B), f"Chat B shows its bottom: «Абзац {LAST_B}» visible", f"visible {view.summary()['visible']}")
        self.record(3, "3.nobutton", "feature", view.button is None, "No button in chat B at its bottom", f"button {view.button.frame() if view.button else None}")
        return view

    def step4(self, view):
        view, switched = self.open_chat(view, CHAT_A, "А")
        self.park(view)
        view, _ = self.settle(6)
        shot = self.shot("4-back-to-a")
        crop = self.crop(shot, view, "4-back")
        self.dump(view, "4-back-to-a")
        self.record(4, "4.switch", "mechanics", switched and not view.keys("Б"), "Click on «Переезд в Лиссабон по шагам» opened chat A", f"visible {view.summary()['visible']}", view.summary(), [shot])
        saved = {item["key"]: item for item in self.saved.get("frames", [])}
        now = {item["key"]: item for item in view.frames()}
        common = [key for key in saved if key in now]
        worst = max((max(abs(saved[key]["x"] - now[key]["x"]), abs(saved[key]["y"] - now[key]["y"])) for key in common), default=None)
        same_set = set(saved) == set(now)
        ok = bool(saved) and same_set and worst is not None and worst <= 2
        self.record(4, "4.frames", "feature", ok, "Same paragraphs at the same frames as before switching (±2 pt)",
                    f"before {sorted(saved, key=key_order)} after {sorted(now, key=key_order)}, max shift {worst} pt", {"before": self.saved.get("frames"), "after": view.frames()}, [self.saved.get("shot"), shot])
        change = self.compare(self.saved.get("crop"), crop, "2-4")
        self.record(4, "4.pixels", "feature", change is not None and change["changed"] <= SAME_CROP, "Chat area pixels match the step-2 crop",
                    f"changed pixels {change}", {"diff": change})
        self.record(4, "4.button", "feature", view.button is not None, "Button is shown after coming back", f"button {view.button.frame() if view.button else None}")
        return view

    def step5(self, view):
        button = view.button
        if not button:
            self.record(5, "5.click", "feature", False, "Click the button: list goes to the bottom and the button disappears", "no button to click; scrolling down with a phased gesture to continue")
            self.to_bottom_fallback(view)
            view, _ = self.settle(6)
            self.record(5, "5.fallback", "mechanics", view.shows(LAST_A), "Phased scroll down reached the bottom (fallback)", f"visible {view.summary()['visible']}")
            self.park(view)
            return view
        started = time.monotonic()
        cg.click(*button.center())
        view, ok = self.wait_for(lambda item: item.shows(LAST_A) and item.button is None, 2.5, 0.15)
        elapsed = time.monotonic() - started
        self.park(view)
        shot = self.shot("5-after-button")
        self.record(5, "5.click", "feature", ok, "Click the button: within ~2 s at the bottom and the button is gone",
                    f"after {elapsed:.1f}s: «Абзац {LAST_A}» visible={view.shows(LAST_A)}, button={view.button.frame() if view.button else None}", view.summary(), [shot])
        if not view.shows(LAST_A):
            self.to_bottom_fallback(view)
            view, _ = self.settle(6)
        return view

    def sent(self, text, since, timeout):
        deadline = time.monotonic() + timeout
        while time.monotonic() < deadline:
            if any(run.get("text") == text and run.get("created", 0) >= since for run in self.runs()):
                return True
            time.sleep(0.3)
        return False

    def send(self, view, text, tag):
        before = time.time() - 1
        method = None
        if view.field:
            cg.click(*view.field.center())
            time.sleep(0.4)
            cg.type_text(text)
            time.sleep(0.6)
            typed = self.view()
            value = typed.field.value if typed.field else None
            self.shot(f"typed-{tag}")
            if isinstance(value, str) and text in value:
                for attempt in (1, 2):
                    cg.key(cg.KEY_RETURN)
                    if self.sent(text, before, 4):
                        method = "typed in the composer and pressed Return" + (" twice" if attempt == 2 else "")
                        break
                    after = self.view()
                    self.shot(f"return-{attempt}-{tag}")
                    self.dump(after, f"return-{attempt}-{tag}")
                    self.note(f"Return #{attempt} did not send «{text}»: field value {(after.field.value if after.field else None)!r}, {len(after.snap)} AX elements")
            else:
                self.note(f"typing into the composer failed (field value {value!r})")
        else:
            self.note("composer field not found")
        if not method:
            self.http("POST", "/fake/send", {"text": text, "session_id": CHAT_A})
            method = "POST /fake/send"
        self.input_method = self.input_method or method
        self.log(f"sent «{text}» via {method}")
        return method

    def wait_stream(self, since, timeout=12):
        deadline = time.monotonic() + timeout
        while time.monotonic() < deadline:
            run = self.long_run(since)
            if run and run.get("events", 0) > 3:
                view = self.view()
                if any(key.startswith("Д") for key, _ in view.paragraphs):
                    return view, True
            time.sleep(0.3)
        return self.view(), False

    def at_end(self, view, prefix):
        key, element = view.newest(prefix)
        if not element or view.content_bottom is None:
            return key, False, None
        gap = view.bottom - view.content_bottom
        return key, view.overlap(element) > 0 and -40 <= gap <= 200, round(gap, 1)

    def open_thoughts(self, view):
        view, found = self.wait_for(lambda item: item.thoughts is not None and item.area is not None and item.visible(item.thoughts, 0.9), 4, 0.25)
        if not found:
            self.record(6, "6.thoughts", "feature", False, "Open the «Мысли» disclosure while streaming", "the fake stream showed no visible «Мысли» disclosure; check B skipped", status="SKIP")
            return
        title = view.thoughts.description or view.thoughts.title or view.thoughts.value
        cg.click(*view.thoughts.center())
        view, opened = self.wait_for(lambda item: item.reasoning is not None, 3, 0.2)
        shot = self.shot("6-thoughts-open")
        self.saved["thoughts"] = opened
        self.record(6, "6.thoughts", "mechanics", opened, "Click on «Мысли» while streaming opens the reasoning",
                    f"disclosure {title!r}; reasoning text {'shown at ' + str(view.reasoning.frame()) if opened else 'not in the accessibility tree'}", {}, [shot])

    def check_thoughts_kept(self):
        if not self.saved.get("thoughts"):
            return
        view = self.view()
        for _ in range(12):
            if view.thoughts is not None and view.area is not None and view.visible(view.thoughts, 0.9):
                break
            x, y = self.scroll_point(view)
            cg.phased_scroll(x, y, self.up * int(view.height * 0.6), momentum=False)
            time.sleep(0.8)
            view = self.view()
        self.park(view)
        time.sleep(0.4)
        view = self.view()
        shot = self.shot("7-thoughts-after")
        kept = view.thoughts is not None and view.reasoning is not None and view.visible(view.reasoning, 0.5)
        self.record(7, "7.thoughts", "feature", kept, "«Мысли» opened during streaming is still open after the answer finished and moved",
                    f"disclosure {view.thoughts.frame() if view.thoughts else None}, reasoning text {view.reasoning.frame() if view.reasoning else None}", {}, [shot])
        if view.button is not None:
            cg.click(*view.button.center())
        else:
            self.to_bottom_fallback(view)
        self.park(view)
        self.settle(4)

    def capture_end(self, view):
        x, y, w, h = view.chat_rect()
        end = {"time": None}
        stop = threading.Event()

        def watch():
            while not stop.is_set():
                run = self.long_run()
                if run and run.get("status") not in LIVE and end["time"] is None:
                    end["time"] = time.monotonic()
                stop.wait(0.1)

        watcher = threading.Thread(target=watch, daemon=True)
        watcher.start()
        frames = []
        mode = "CGWindowListCreateImage"
        started = time.monotonic()
        scratch = os.path.join(self.out, ".grab.png")
        while time.monotonic() - started < 60:
            now = time.monotonic()
            if end["time"] is not None and now - end["time"] > 2.5:
                break
            grabbed = cg.grab(x, y, w, h) if mode == "CGWindowListCreateImage" else None
            if grabbed is None:
                if mode == "CGWindowListCreateImage":
                    mode = "screencapture -R"
                    self.note("CGWindowListCreateImage returned nothing; check A falls back to screencapture -R, a few frames per second")
                subprocess.run(["screencapture", "-x", f"-R{round(x)},{round(y)},{round(w)},{round(h)}", scratch], capture_output=True, timeout=10)
                try:
                    image = Image.open(scratch).convert("RGB")
                except OSError:
                    continue
            else:
                width, height, row, raw = grabbed
                image = Image.frombuffer("RGBA", (width, height), raw, "raw", "BGRA", row, 1).convert("RGB")
            frames.append((now, image))
            if end["time"] is None:
                while frames and now - frames[0][0] > 1.5:
                    frames.pop(0)
        stop.set()
        watcher.join(2)
        try:
            os.remove(scratch)
        except OSError:
            pass
        return self.analyse_end(frames, end["time"], mode)

    def analyse_end(self, frames, end, mode):
        if not frames or end is None:
            return {"ok": False, "detail": f"no capture (frames {len(frames)}, end seen {end is not None})", "shots": [], "mode": mode}
        band, reach = 100, 90
        slide = os.environ.get("MAC_PROBE_END", "slide") == "slide"
        pure = 4.0 if slide else 2.5
        gray = [(moment, image.convert("L").resize((max(1, image.width // 2), image.height), Image.BOX)) for moment, image in frames]
        final = gray[-1][1]
        width, height = final.size
        tops = list(range(0, height - band, band))

        def mean(a, b):
            return ImageStat.Stat(ImageChops.difference(a, b)).mean[0]

        def offsets(image):
            result = []
            for top in tops:
                piece = final.crop((0, top, width, top + band))
                best = None
                for offset in sorted(range(-reach, reach + 1), key=abs):
                    start = top + offset
                    if start < 0 or start + band > height:
                        continue
                    value = mean(piece, image.crop((0, start, width, start + band)))
                    if best is None or value < best[1] - 1e-6:
                        best = (offset, value)
                        if value == 0:
                            break
                result.append((best[0], round(best[1], 2)) if best else (None, None))
            return result

        rows = []
        for moment, image in gray:
            if moment - end < -0.3:
                continue
            found = offsets(image)
            values = [offset for offset, _ in found if offset is not None]
            residual = max((value for _, value in found if value is not None), default=None)
            rows.append({"t": round(moment - end, 3), "bands": [offset for offset, _ in found], "residual": residual,
                         "spread": (max(values) - min(values)) if values else None, "offset": sorted(values)[len(values) // 2] if values else None})
        after = [row for row in rows if row["t"] >= 0]
        states = []
        for row in after:
            if not states or row["offset"] != states[-1]["offset"]:
                states.append(row)
        uneven = [row for row in after if row["spread"] is not None and row["spread"] > 2]
        blended = [row for row in after if row["residual"] is not None and row["residual"] > pure]
        reversal = False
        direction = 0
        for previous, current in zip(states, states[1:]):
            if previous["offset"] is None or current["offset"] is None:
                continue
            step = 1 if current["offset"] < previous["offset"] else -1
            if direction and step != direction:
                reversal = True
            direction = step
        first = after[0]["offset"] if after else None
        steps = len(states) - 1
        moving = [row["t"] for row in states[1:]]
        duration = round(moving[-1] - states[0]["t"], 3) if len(states) > 1 else 0
        began = round(states[1]["t"], 3) if len(states) > 1 else None
        settled = states[-1]["offset"] == 0 if states else False
        if slide:
            ok = bool(after) and not uneven and not blended and not reversal and settled
        else:
            ok = bool(after) and steps <= 1 and not uneven and not blended and not reversal and settled
        keep = set()
        times = [row["t"] for row in after]
        for row in states + uneven[:4] + blended[:4]:
            keep.add(row["t"])
        for mark in (-0.3, 0.0, 0.2, 0.4, 0.6, 1.0, 2.0):
            if times:
                keep.add(min(times + [rows[0]["t"]], key=lambda value: abs(value - mark)))
        shots = []
        for moment, image in frames:
            stamp = round(moment - end, 3)
            if stamp in keep:
                name = f"A-{round(stamp * 1000):+05d}ms.png"
                image.save(os.path.join(self.out, name))
                shots.append(name)
        with open(os.path.join(self.out, "A-frames.json"), "w") as handle:
            json.dump({"mode": mode, "frames": len(frames), "band": band, "note": "bands: where each 100 px band of the final frame sits in this frame (positive = lower here, so it later moves up)", "rows": rows}, handle, indent=1)
        span = frames[-1][0] - frames[0][0]
        fps = round((len(frames) - 1) / span, 1) if span > 0 else None
        described = "; ".join(f"t={row['t']:+.2f}s bands {row['bands']} residual {row['residual']}" for row in states[:12])
        problems = []
        if steps > 1 and not slide:
            problems.append(f"{steps} position changes after the end, not one")
        if reversal:
            problems.append("the list reverses direction (bounce or slide back)")
        if uneven:
            problems.append(f"{len(uneven)} frames move bands by different amounts (re-layout), first at t={uneven[0]['t']:+.2f}s spread {uneven[0]['spread']}px")
        if blended:
            problems.append(f"{len(blended)} frames match no pure shift (blend or flash), first at t={blended[0]['t']:+.2f}s residual {blended[0]['residual']}")
        if states and states[-1]["offset"] != 0:
            problems.append("never settles on the final frame")
        summary = (f"moved {first}px in {steps} frame step(s) from t={began:+.2f}s over {duration - (began or 0):.2f}s" if steps else "no movement")
        detail = (f"graded as {'a monotonic slide' if slide else 'one instant shift'}; {len(frames)} frames at {fps} fps via {mode}, {len(after)} after the end; offset at the end {first}px; {summary}; "
                  + (f"position changes: {described}" if states else "no frames after the end")
                  + ("; " + "; ".join(problems) if problems else "; clean"))
        return {"ok": ok, "detail": detail, "shots": shots, "mode": mode, "fps": fps, "shift": first, "steps": steps, "began": began, "duration": duration}

    def step6(self, view):
        view, _ = self.settle(4)
        self.record(6, "6.start", "behaviour", view.shows(LAST_A) or (self.attempt > 0 and view.button is None), f"At the bottom before sending: «Абзац {LAST_A}» visible (after a relaunch: no button)",
                    f"visible {view.summary()['visible']}, button {view.button.frame() if view.button else None}, relaunch {self.attempt}")
        since = time.time() - 1
        method = self.send(view, "Расскажи подробно", "6")
        view, streaming = self.wait_stream(since)
        self.record(6, "6.send", "mechanics", streaming, "Long answer started streaming", f"sent via {method}; Д paragraphs {view.keys('Д')}")
        if self.thoughts:
            self.open_thoughts(view)
        self.park(view)
        samples = []
        shots = []
        for index in range(5):
            time.sleep(1.6)
            view = self.view()
            key, ok, gap = self.at_end(view, "Д")
            shot = self.shot(f"6-stream-{index + 1}")
            shots.append(shot)
            samples.append({"newest": key, "at_end": ok, "gap": gap, "button": view.button.frame() if view.button else None, "elements": len(view.snap)})
            self.log(f"stream sample {index + 1}: newest {key} at_end={ok} gap={gap} button={bool(view.button)}")
        keys = [sample["newest"] for sample in samples if sample["newest"]]
        grew = len(keys) >= 2 and key_order(keys[-1]) > key_order(keys[0])
        self.record(6, "6.follow", "behaviour", all(sample["at_end"] for sample in samples) and grew, "While streaming at the bottom the newest «Абзац Д1.k» stays visible",
                    "; ".join(f"{sample['newest']} gap {sample['gap']}" for sample in samples), {"samples": samples}, shots)
        self.record(6, "6.nobutton", "feature", not any(sample["button"] for sample in samples), "No button while following the stream",
                    f"button seen in {sum(1 for sample in samples if sample['button'])} of {len(samples)} samples")
        return view

    def step7(self, view):
        run = self.long_run()
        self.record(7, "7.streaming", "mechanics", bool(run) and run.get("status") in LIVE, "Answer still streaming when step 7 starts",
                    f"run status {(run or {}).get('status')}, events {(run or {}).get('events')}")
        newest_before, _ = view.newest("Д")
        events_before = (run or {}).get("events", 0)
        self.phased(view, 1.5)
        time.sleep(1.2)
        self.park(view)
        view = self.view()
        shot = self.shot("7-scrolled-up")
        first_crop = self.crop(shot, view, "7-0")
        key, at_end, gap = self.at_end(view, "Д")
        readable = view.area is not None
        self.record(7, "7.moved", "mechanics", readable and not at_end, "Phased scroll during streaming moved the list up",
                    f"newest {key} gap {gap}, visible {view.summary()['visible']}" + ("" if readable else " — accessibility tree unavailable, the app is not responding"), view.summary(), [shot])
        self.record(7, "7.button", "feature", view.button is not None, "Button appears after scrolling up during streaming", f"button {view.button.frame() if view.button else None}")
        changes = []
        shots = [shot]
        for index in range(5):
            time.sleep(1.0)
            frame = self.shot(f"7-hold-{index + 1}")
            shots.append(frame)
            changes.append(self.compare(first_crop, self.crop(frame, view, f"7-{index + 1}"), f"7-{index + 1}" if index == 4 else None))
        view = self.view()
        run_after = self.long_run()
        events_after = (run_after or {}).get("events", 0)
        stayed = all(change is not None and change["changed"] <= SAME_CROP for change in changes)
        hung = self.hang_key(7) in self.hangs
        self.record(7, "7.hold", "behaviour", stayed and events_after > events_before and not hung, "Viewport stays put for ~5 s while the answer keeps growing",
                    f"crop changes {[change['changed'] if change else None for change in changes]}, run events {events_before} → {events_after}"
                    + (" — the app was not responding, so the still picture proves nothing" if hung else ""), {"changes": changes}, shots)
        if view.area is None:
            waited = time.monotonic()
            view = self.responsive(90)
            self.note(f"step 7: waited {time.monotonic() - waited:.0f}s for the app to answer again, recovered={view.area is not None}")
        clicked = view.button is not None
        if clicked:
            cg.click(*view.button.center())
            self.log("clicked the button during streaming")
        else:
            self.note("no button during streaming; scrolling down with a phased gesture instead")
            self.to_bottom_fallback(view)
        self.park(view)
        samples = []
        capture = None
        deadline = time.monotonic() + 70
        while time.monotonic() < deadline:
            time.sleep(1.5)
            run_now = self.long_run()
            if capture is None and run_now and run_now.get("status") in LIVE and run_now.get("events", 0) >= CAPTURE_FROM and self.good is not None:
                self.log(f"check A: capturing the chat area from run event {run_now.get('events')} until 2.5 s after the end")
                capture = self.capture_end(self.good)
                continue
            view = self.view()
            key, ok, gap = self.at_end(view, "Д")
            samples.append({"newest": key, "at_end": ok, "gap": gap, "button": bool(view.button), "status": (run_now or {}).get("status")})
            self.log(f"follow sample: newest {key} at_end={ok} gap={gap} button={bool(view.button)} status={(run_now or {}).get('status')}")
            if run_now and run_now.get("status") not in LIVE:
                break
        time.sleep(1.5)
        view, _ = self.settle(4)
        shot = self.shot("7-finished")
        self.dump(view, "7-finished")
        following = [sample for sample in samples if sample["status"] in LIVE]
        self.record(7, "7.follow", "feature" if clicked else "behaviour", bool(following) and all(sample["at_end"] and not sample["button"] for sample in following),
                    "After the click the list follows the stream to the end", "; ".join(f"{sample['newest']}/{sample['gap']}{'/button' if sample['button'] else ''}" for sample in following), {"samples": samples})
        self.record(7, "7.end", "behaviour", view.shows(LAST_D) and view.button is None, f"Answer ended at the bottom: «Абзац {LAST_D}» visible, no button",
                    f"visible {view.summary()['visible']}, button {view.button.frame() if view.button else None}", view.summary(), [shot])
        if capture is None:
            self.record(7, "7.end-motion", "feature", False, "End of the answer: nothing above it shifts, jumps or flashes", "the capture did not run (the answer ended before the capture point)", status="SKIP")
        else:
            self.record(7, "7.end-motion", "feature", capture["ok"], "End of the answer: the list moves up by the action row in one direction only, every band by the same amount, no bounce, re-layout or flash",
                        capture["detail"] + f"; button after the end {view.button.frame() if view.button else 'none'}", {key: capture.get(key) for key in ("fps", "mode", "shift", "steps", "began", "duration")}, capture["shots"])
        if self.thoughts:
            self.check_thoughts_kept()
        return self.view()

    def wheel_up(self, view, screens, batch=3, limit=80):
        target = view.height * screens
        x, y = self.scroll_point(view)
        moved = 0.0
        trace = []
        previous = view
        for _ in range(limit):
            self.wheel(x, y, self.up * batch)
            time.sleep(0.12)
            current = self.view()
            before = {key: element.y for key, element in previous.visible_paragraphs(0.01)}
            after = {key: element.y for key, element in current.visible_paragraphs(0.01)}
            common = [after[key] - before[key] for key in before if key in after]
            shift = sorted(common)[len(common) // 2] if common else None
            trace.append(round(shift, 1) if shift is not None else None)
            if shift is not None:
                moved += shift
            previous = current
            if moved >= target:
                break
        return previous, moved, trace

    def step8(self, view):
        view, _ = self.settle(4)
        start_ok = view.shows(LAST_D, 0.5) or self.at_end(view, "Д")[1]
        view, moved, trace = self.wheel_up(view, 2)
        time.sleep(1.2)
        self.park(view)
        view = self.view()
        shot = self.shot("8-wheel-rest")
        first = self.crop(shot, view, "8a-0")
        time.sleep(3)
        later = self.view()
        shot2 = self.shot("8-wheel-rest-later")
        change = self.compare(first, self.crop(shot2, later, "8a-1"))
        self.record(8, "8a.moved", "mechanics", view.area is not None and moved >= view.height * 1.5, "Classic wheel (no phases) moved the list up ~2 screens",
                    f"started at bottom={start_ok}, moved {round(moved)} pt in {len(trace)} batches of 3 lines", {"trace": trace}, [shot])
        self.record(8, "8a.button", "feature", view.button is not None, "Classic wheel at rest: button appears", f"button {view.button.frame() if view.button else None}")
        self.record(8, "8a.stays", "behaviour", later.area is not None and change is not None and change["changed"] <= SAME_CROP, "Classic wheel at rest: viewport stays put for 3 s", f"crop change {change}", {}, [shot2])
        since = time.time() - 1
        method = self.send(later, "Ещё раз подробно", "8b")
        view, streaming = self.wait_stream(since, 40 if method.startswith("POST") else 12)
        time.sleep(3)
        view = self.responsive()
        key, at_end, gap = self.at_end(view, "Д")
        self.record(8, "8b.start", "behaviour", at_end, "Second long answer streams at the bottom", f"newest {key} gap {gap}")
        events_before = (self.long_run(since) or {}).get("events", 0)
        view, moved, trace = self.wheel_up(view, 2)
        time.sleep(1.2)
        self.park(view)
        view = self.view()
        button_seen = view.button
        shot = self.shot("8-wheel-stream")
        first = self.crop(shot, view, "8b-0")
        changes = []
        shots = [shot]
        for index in range(5):
            time.sleep(1.0)
            frame = self.shot(f"8-wheel-stream-{index + 1}")
            shots.append(frame)
            changes.append(self.compare(first, self.crop(frame, view, f"8b-{index + 1}")))
        view = self.view()
        events_after = (self.long_run(since) or {}).get("events", 0)
        key, at_end, gap = self.at_end(view, "Д")
        self.record(8, "8b.moved", "mechanics", view.area is not None and moved >= view.height, "Classic wheel during streaming moved the list up", f"moved {round(moved)} pt, trace {trace}", {"trace": trace}, shots[:1])
        self.record(8, "8b.button", "feature", button_seen is not None, "Classic wheel during streaming: button appears", f"button {button_seen.frame() if button_seen else None}")
        stayed = all(change is not None and change["changed"] <= SAME_CROP for change in changes)
        self.record(8, "8b.stays", "behaviour", view.area is not None and self.hang_key(8) not in self.hangs and stayed and not at_end, "Classic wheel during streaming: viewport stays put while the answer grows",
                    f"crop changes {[change['changed'] if change else None for change in changes]}, newest {key} gap {gap}, run events {events_before} → {events_after}", {"changes": changes}, shots)
        run = self.long_run(since)
        if run and run.get("status") in LIVE:
            try:
                self.http("POST", f"/v1/runs/{run['run_id']}/stop", {})
            except Exception as error:
                self.log(f"stop failed: {error}")
        return view

    def recover(self, attempt, failed, resume):
        self.stop_live()
        self.quit()
        self.attempt = attempt
        self.note(f"step {failed}: the app hung, relaunched it (relaunch {attempt}) and went on from step {resume}")
        self.launch("Light", f"-relaunch{attempt}")
        view, _ = self.wait_for(lambda item: item.area is not None and len(item.paragraphs) > 0, 40)
        if view.area is None:
            raise Failure("the relaunched app shows no chat")
        self.park(view)
        self.settle(4)

    def step9(self):
        self.quit()
        self.launch("Dark")
        view, _ = self.wait_for(lambda item: len(item.paragraphs) > 0, 40)
        view, _ = self.settle(8)
        before = view.keys()
        opened = self.crop(self.shot("9-dark-open"), view, "9-open")
        self.phased(view, 3)
        view, _ = self.settle(8)
        self.park(view)
        view, _ = self.settle(4)
        shot = self.shot("9-dark-scrolled")
        self.dump(view, "9-dark")
        after = view.keys()
        change = self.compare(opened, self.crop(shot, view, "9-scrolled"))
        moved = bool(before) and bool(after) and (key_order(after[0]) < key_order(before[0]) or bool(change and change["changed"] > 0.05))
        self.record(9, "9.moved", "mechanics", moved, "Dark appearance: phased scroll moved the list up",
                    f"visible before {before[:1]}…{before[-1:]}, after {view.summary()['visible']}; chat area changed {change}", view.summary(), [shot])
        self.record(9, "9.button", "feature", view.button is not None, "Dark appearance: button shown after scrolling up", f"button {view.button.frame() if view.button else None}", {}, [shot])
        if view.button and Image is not None:
            image = Image.open(os.path.join(self.out, shot))
            window = view.window
            scale = image.width / window.w if self.wid and window.w else 1
            button = view.button
            pad = 24
            box = (round((button.x - window.x - pad) * scale), round((button.y - window.y - pad) * scale),
                   round((button.x - window.x + button.w + pad) * scale), round((button.y - window.y + button.h + pad) * scale))
            image.crop(box).resize(((box[2] - box[0]) * 3, (box[3] - box[1]) * 3)).save(os.path.join(self.out, "9-dark-button-zoom.png"))
            self.shots.append("9-dark-button-zoom.png")

    def run_stream(self, repeat):
        self.step = "stream"
        self.launch("Light")
        view, _ = self.wait_for(lambda item: len(item.paragraphs) > 0, 40)
        view, _ = self.settle(6)
        self.dump(view, "stream-open")
        for index in range(1, repeat + 1):
            self.step = f"stream{index}"
            self.log(f"— stream repeat {index}")
            view = self.responsive(120)
            since = time.time() - 1
            method = self.send(view, "Расскажи подробно", f"r{index}")
            view, streaming = self.wait_stream(since, 40 if method.startswith("POST") else 12)
            if not streaming:
                self.record(self.step, f"{self.step}.send", "mechanics", False, "Long answer started streaming", f"sent via {method}")
                continue
            deadline = time.monotonic() + 30
            while time.monotonic() < deadline and ((self.long_run(since) or {}).get("events", 0) < 25):
                time.sleep(0.5)
            key, at_end, gap = self.at_end(self.view(), "Д")
            run = self.long_run(since) or {}
            events_before = run.get("events", 0)
            geometry = self.good
            self.gesture(geometry, 1.5)
            gesture_end = time.monotonic()
            time.sleep(1.2)
            self.park(geometry)
            shot = self.shot(f"r{index}-scrolled-up")
            first = self.crop(shot, geometry, f"r{index}-0")
            changes = []
            for frame_index in range(5):
                time.sleep(1.0)
                frame = self.shot(f"r{index}-hold-{frame_index + 1}")
                changes.append(self.compare(first, self.crop(frame, geometry, f"r{index}-{frame_index + 1}")))
            checked = time.monotonic()
            view = self.view()
            hung = view.area is None
            recovered = None
            if hung:
                deadline = time.monotonic() + 150
                while time.monotonic() < deadline:
                    time.sleep(1)
                    view = self.view()
                    if view.area is not None:
                        recovered = time.monotonic()
                        break
            events_after = (self.long_run(since) or {}).get("events", 0)
            earlier = self.hangs.get(self.step)
            data = {
                "hang": hung or earlier is not None,
                "timeouts": earlier,
                "hang_seconds_at_least": round(checked - gesture_end, 1) if hung else 0,
                "unresponsive_until": round(recovered - gesture_end, 1) if recovered else None,
                "sample": self.hangs.get(self.step, {}).get("sample"),
                "events": [events_before, events_after],
                "at_bottom_before_scroll": at_end,
                "gap_before_scroll": gap,
                "crop_changes": [change["changed"] if change else None for change in changes],
                "button": view.button.frame() if view.button else None,
            }
            if hung:
                detail = (f"HANG: no accessibility answer from {round(checked - gesture_end, 1)}s after the gesture until "
                          + (f"{round(recovered - gesture_end, 1)}s" if recovered else "the end of the 150 s wait"))
            elif earlier:
                detail = f"HANG earlier in this repeat: {earlier['count']} snapshots timed out between {earlier['first']:.0f}s and {earlier['last']:.0f}s of the run"
            else:
                detail = "answered right after the hold"
            self.record(self.step, f"{self.step}.responsive", "behaviour", not data["hang"], "App stays responsive after a phased scroll up during the stream",
                        f"{detail}; sent via {method}; at bottom before the gesture {at_end} (gap {gap}); run events {events_before} → {events_after}; crop changes {data['crop_changes']}; sample {data['sample']}",
                        data, [shot])
            self.record(self.step, f"{self.step}.button", "feature", view.button is not None, "Button shown after scrolling up during the stream", f"button {view.button.frame() if view.button else None}")
            run = self.long_run(since)
            if run and run.get("status") in LIVE:
                try:
                    self.http("POST", f"/v1/runs/{run['run_id']}/stop", {})
                except Exception as error:
                    self.log(f"stop failed: {error}")
            deadline = time.monotonic() + 15
            while time.monotonic() < deadline and (self.long_run(since) or {}).get("status") in LIVE:
                time.sleep(0.5)
            time.sleep(2)
        hangs = [entry for entry in self.results if entry["id"].endswith(".responsive") and entry["status"] == "FAIL"]
        self.note(f"stream repeats: {len(hangs)} of {repeat} hung")
        self.quit()
        self.write()

    def run_quiet(self, repeat, kind=None, prefix="quiet"):
        text = "Расскажи подробно"
        kind = kind or os.environ.get("MAC_PROBE_GESTURE") or "phased"
        for index in range(1, repeat + 1):
            self.step = f"{prefix}{index}"
            self.log(f"— quiet repeat {index}: fresh launch")
            self.launch("Light", f"-{prefix[0]}{index}")
            view, _ = self.wait_for(lambda item: len(item.paragraphs) > 0 and item.field is not None, 40)
            view, _ = self.settle(6)
            geometry = self.good
            if geometry is None or geometry.field is None:
                raise Failure("no chat area or composer in the accessibility tree")
            field = geometry.field.center()
            self.log(f"gesture {kind}: no accessibility requests until this repeat ends")
            since = time.time() - 1
            cg.click(*field)
            time.sleep(0.4)
            cg.type_text(text)
            time.sleep(0.5)
            cg.key(cg.KEY_RETURN)
            method = "typed in the composer and pressed Return"
            if not self.sent(text, since, 6):
                self.http("POST", "/fake/send", {"text": text, "session_id": CHAT_A})
                method = "POST /fake/send"
            self.park(geometry)
            previous = None
            stream_changes = []
            deadline = time.monotonic() + 40
            while time.monotonic() < deadline:
                time.sleep(1.5)
                shot = self.shot(f"{prefix[0]}{index}-stream")
                crop = self.crop(shot, geometry, f"{prefix[0]}{index}-stream-{len(stream_changes)}")
                if previous:
                    change = self.compare(previous, crop)
                    stream_changes.append(change["changed"] if change else None)
                previous = crop
                if (self.long_run(since) or {}).get("events", 0) >= 25 and len(stream_changes) >= 3:
                    break
            busy_stream = self.cpu.busy(4)
            events_before = (self.long_run(since) or {}).get("events", 0)
            self.gesture(geometry, 1.5, kind)
            time.sleep(1.2)
            self.park(geometry)
            first = self.crop(self.shot(f"{prefix[0]}{index}-scrolled-up"), geometry, f"{prefix[0]}{index}-0")
            holds = []
            for frame_index in range(5):
                time.sleep(1.0)
                holds.append(self.compare(first, self.crop(self.shot(f"{prefix[0]}{index}-hold-{frame_index + 1}"), geometry, f"{prefix[0]}{index}-{frame_index + 1}")))
            busy_hold = self.cpu.busy(4)
            run = self.long_run(since)
            events_after = (run or {}).get("events", 0)
            if run and run.get("status") in LIVE:
                try:
                    self.http("POST", f"/v1/runs/{run['run_id']}/stop", {})
                except Exception as error:
                    self.log(f"stop failed: {error}")
            deadline = time.monotonic() + 15
            while time.monotonic() < deadline and (self.long_run(since) or {}).get("status") in LIVE:
                time.sleep(0.5)
            time.sleep(5)
            busy_idle = self.cpu.busy(4)
            answer = self.view()
            hung = (busy_idle is not None and busy_idle >= 0.5) or answer.area is None
            data = {"area": geometry.area.frame(), "field": geometry.field.frame(), "ax_after": len(answer.snap),"cpu_streaming": busy_stream, "cpu_hold": busy_hold, "cpu_after_stop": busy_idle, "stream_screen_changes": stream_changes,
                    "hold_changes": [change["changed"] if change else None for change in holds], "events": [events_before, events_after], "method": method}
            self.record(self.step, f"{self.step}.responsive", "behaviour", not hung,
                        f"App goes idle after the stream is stopped ({kind} scroll up while streaming, no accessibility requests during the repeat)",
                        f"app CPU (1.0 = one core) while streaming {busy_stream}, during hold {busy_hold}, 5 s after the stop {busy_idle}; AX answer after the stop: {len(answer.snap)} elements; "
                        f"chat-area change between stream shots {stream_changes}; sent via {method}; run events {events_before} → {events_after}", data)
            if hung and not self.hangs.get(self.step, {}).get("sample"):
                path = os.path.join(self.out, f"app-sample-{self.step}.txt")
                self.sample(path)
                self.note(f"{self.step}: app stays busy after the stream stopped (CPU {busy_idle}); main thread sampled into {os.path.basename(path)}")
            self.quit()
        self.step = prefix
        hangs = [entry for entry in self.results if entry["id"].startswith(prefix) and entry["id"].endswith(".responsive") and entry["status"] == "FAIL"]
        self.note(f"{prefix} repeats ({kind}): {len(hangs)} of {repeat} left the app busy")
        self.quit()

    def find_composer(self, view):
        fields = [element for element in view.snap.elements if element.role in ("AXTextField", "AXTextArea") and element.w > 400 and element.h > 0]
        return max(fields, key=lambda element: element.y + element.h) if fields else None

    def composer_field(self, timeout=10):
        view, ok = self.wait_for(lambda item: self.find_composer(item) is not None, timeout, 0.3)
        return view, self.find_composer(view) if ok else None

    def composer_frames(self, view):
        return [element.describe() for element in view.snap.elements if element.role in ("AXTextField", "AXTextArea") and element.w > 400]

    def field_height(self, settle=0.6):
        time.sleep(settle)
        view, field = self.composer_field(4)
        return view, (round(field.h, 1) if field else None)

    def clear_field(self):
        press(KEY_A, COMMAND)
        time.sleep(0.2)
        press(KEY_DELETE)

    def composer_variant(self, variant, style="Light"):
        tag = f"-{variant}" if variant else ""
        prefix = f"composer{tag}-{style.lower()}"
        self.launch(style, tag, ["-AkaiComposerLines", variant] if variant else [])
        view, field = self.composer_field(45)
        if not field:
            self.record(prefix, f"{prefix}.field", "mechanics", False, "Composer field is in the accessibility tree", f"{len(view.snap)} elements")
            self.quit()
            return
        self.settle(6)
        view, empty = self.field_height(0.2)
        shots = [self.shot(f"{prefix}-empty")]
        self.dump(view, f"{prefix}-empty")
        cg.click(*field.center())
        time.sleep(0.6)
        heights = []
        for line in range(1, 15):
            if line > 1:
                press(cg.KEY_RETURN, SHIFT)
                time.sleep(0.3)
            typing(f"Строка {line}", 0.02)
            view, height = self.field_height()
            heights.append(height)
            if line in (1, 6, 12, 14):
                shots.append(self.shot(f"{prefix}-lines-{line}"))
        field = self.find_composer(view)
        typed = field.value if field else None
        lines_typed = typed.count("Строка") if isinstance(typed, str) else None
        self.dump(view, f"{prefix}-lines-14")
        self.note(f"{prefix}: field frames at 14 lines {self.composer_frames(view)}")
        self.clear_field()
        view, cleared = self.field_height(0.8)
        shots.append(self.shot(f"{prefix}-cleared"))
        typing(LONG_LINE, 0.02)
        view, wrapped = self.field_height(0.8)
        field = self.find_composer(view)
        wrapped_value = field.value if field else None
        shots.append(self.shot(f"{prefix}-wrapped"))
        self.clear_field()
        time.sleep(0.6)
        paste = "\n".join(f"Вставка {index}: длинный текст из буфера обмена" for index in range(1, 21))
        subprocess.run(["pbcopy"], input=paste.encode(), timeout=10)
        press(KEY_V, COMMAND)
        view, pasted = self.field_height(0.8)
        shots.append(self.shot(f"{prefix}-pasted"))
        before = time.time() - 1
        press(cg.KEY_RETURN)
        sent = self.sent(paste, before, 10)
        view, after = self.field_height(1.2)
        shots.append(self.shot(f"{prefix}-sent"))
        one = heights[0]
        steps = [round(b - a, 1) for a, b in zip(heights, heights[1:]) if a is not None and b is not None]
        line_height = max(set(steps[:5]), key=steps[:5].count) if steps[:5] else None
        detail = f"empty {empty}, lines 1–14 {heights}, cleared {cleared}, long line {wrapped}, pasted {pasted}, after send {after} (sent={sent}); typed lines {lines_typed}"
        data = {"empty": empty, "lines": heights, "cleared": cleared, "wrapped": wrapped, "pasted": pasted, "after_send": after, "sent": sent, "line_height": line_height,
                "typed_lines": lines_typed, "wrapped_value": wrapped_value}
        near = lambda a, b: a is not None and b is not None and abs(a - b) <= 2
        grows = line_height is not None and line_height > 8 and all(near(heights[index], one + index * line_height) for index in range(0, 6))
        self.record(prefix, f"{prefix}.grow", "feature", grows, "Field grows by one line per line for lines 1–6", detail, data, shots)
        capped = line_height is not None and near(heights[COMPOSER_LIMIT - 1], one + (COMPOSER_LIMIT - 1) * line_height) and near(heights[13], heights[COMPOSER_LIMIT - 1])
        self.record(prefix, f"{prefix}.cap", "feature", capped, f"Field stops at {COMPOSER_LIMIT} lines (14 typed)", f"line {line_height} pt; 12 lines {heights[COMPOSER_LIMIT - 1]}, 14 lines {heights[13]}")
        self.record(prefix, f"{prefix}.empty", "feature", near(empty, one), "Empty field (placeholder) is one line high", f"empty {empty}, one line {one}")
        self.record(prefix, f"{prefix}.cleared", "feature", near(cleared, one), "Clearing the text brings the field back to one line", f"cleared {cleared}, one line {one}")
        self.record(prefix, f"{prefix}.wrapped", "feature", line_height is not None and wrapped is not None and wrapped >= one + line_height - 2,
                    "A long wrapped line makes the field taller", f"long line {wrapped}, one line {one}")
        self.record(prefix, f"{prefix}.pasted", "feature", near(pasted, heights[COMPOSER_LIMIT - 1]), "Pasting 20 lines grows the field to its limit at once", f"pasted {pasted}, limit {heights[COMPOSER_LIMIT - 1]}")
        self.record(prefix, f"{prefix}.sent", "feature", sent and near(after, one), "After sending the field is one line again", f"sent={sent}, after {after}, one line {one}")
        self.quit()

    def field_value(self):
        view, field = self.composer_field(4)
        value = field.value if field else None
        return view, value if isinstance(value, str) else ""

    def drafts_check(self):
        prefix = "drafts"
        self.launch("Light", "-drafts")
        view, field = self.composer_field(45)
        if not field:
            self.record(prefix, f"{prefix}.field", "mechanics", False, "Composer field is in the accessibility tree", f"{len(view.snap)} elements")
            self.quit()
            return
        self.settle(6)
        view, field = self.composer_field(6)
        text_a, text_b = "Черновик А на Маке", "Черновик Б на Маке"
        cg.click(*field.center())
        time.sleep(0.5)
        typing(text_a, 0.02)
        view, typed_a = self.field_value()
        shots = [self.shot(f"{prefix}-a-typed")]
        view, opened_b = self.open_chat(view, CHAT_B, "Б")
        view, in_b = self.field_value()
        shots.append(self.shot(f"{prefix}-b-opened"))
        self.record(prefix, f"{prefix}.b-empty", "feature", in_b == "", "Chat B's field is empty after typing in chat A",
                    f"opened B {opened_b}; A typed {typed_a!r}; B field {in_b!r}", {}, shots[-1:])
        typing(text_b, 0.02)
        view, typed_b = self.field_value()
        focused_b = typed_b == text_b
        if not focused_b:
            self.note(f"typing right after opening B gave {typed_b!r}; clicking the field")
            view, field = self.composer_field(4)
            cg.click(*field.center())
            time.sleep(0.5)
            typing(text_b, 0.02)
            view, typed_b = self.field_value()
        self.record(prefix, f"{prefix}.focus", "feature", focused_b, "Opening a chat puts the caret in its field", f"typed without a click: {typed_b!r}")
        view, opened_a = self.open_chat(view, CHAT_A, "А")
        view, back_a = self.field_value()
        shots.append(self.shot(f"{prefix}-a-back"))
        self.record(prefix, f"{prefix}.a-back", "feature", back_a == text_a, "Chat A shows its own draft after coming back from B",
                    f"opened A {opened_a}; A field {back_a!r}", {}, shots[-1:])
        typing("!", 0.02)
        view, appended = self.field_value()
        shots.append(self.shot(f"{prefix}-a-appended"))
        self.record(prefix, f"{prefix}.caret", "feature", appended == text_a + "!", "Typing after coming back continues at the end of the draft",
                    f"after typing «!» without a click: {appended!r}", {}, shots[-1:])
        view, opened_b = self.open_chat(view, CHAT_B, "Б")
        view, back_b = self.field_value()
        shots.append(self.shot(f"{prefix}-b-back"))
        self.record(prefix, f"{prefix}.b-back", "feature", back_b == text_b, "Chat B keeps its own draft", f"opened B {opened_b}; B field {back_b!r}", {}, shots[-1:])
        view, one = self.field_height(0.3)
        view, _ = self.open_chat(view, CHAT_A, "А")
        time.sleep(0.6)
        for line in ("Вторая строка черновика", "Третья строка черновика", "Четвёртая строка черновика"):
            press(cg.KEY_RETURN, SHIFT)
            typing(line, 0.02)
        view, tall = self.field_height(0.8)
        view, _ = self.open_chat(view, CHAT_B, "Б")
        view, short = self.field_height(1.0)
        shots.append(self.shot(f"{prefix}-b-short"))
        view, _ = self.open_chat(view, CHAT_A, "А")
        view, restored = self.field_height(1.0)
        view, value = self.field_value()
        shots.append(self.shot(f"{prefix}-a-tall"))
        heights_ok = None not in (one, tall, short, restored) and tall >= one * 3.5 and abs(short - one) <= 2 and abs(restored - tall) <= 2
        self.record(prefix, f"{prefix}.height", "feature", heights_ok, "A restored four-line draft gets its full height back and a one-line draft shrinks the field",
                    f"one line {one}; A after typing 4 lines {tall}; B after switching {short}; A after coming back {restored}; A lines {value.count(chr(10)) + 1}",
                    {"one": one, "tall": tall, "short": short, "restored": restored}, shots[-2:])
        for session, marker in ((CHAT_A, None), (CHAT_B, "Б")):
            if marker:
                view, _ = self.open_chat(view, session, marker)
            view, field = self.composer_field(4)
            if field:
                cg.click(*field.center())
                time.sleep(0.3)
                self.clear_field()
                time.sleep(0.5)
        self.quit()

    def run_composer(self):
        variants = [item for item in (os.environ.get("MAC_PROBE_VARIANTS") or "").split(",") if item] or [""]
        for variant in variants:
            try:
                self.log(f"— composer {variant or 'default'}")
                self.composer_variant(variant)
            except Exception as error:
                self.record("composer", f"composer-{variant}.error", "mechanics", False, "Composer check crashed", f"{type(error).__name__}: {error}")
                traceback.print_exc()
                self.quit()
        try:
            self.composer_variant(variants[-1], "Dark")
        except Exception as error:
            self.record("composer", "composer-dark.error", "mechanics", False, "Composer check crashed", f"{type(error).__name__}: {error}")
            traceback.print_exc()
            self.quit()
        if os.environ.get("MAC_PROBE_DRAFTS", "yes") != "no":
            try:
                self.drafts_check()
            except Exception as error:
                self.record("drafts", "drafts.error", "mechanics", False, "Drafts check crashed", f"{type(error).__name__}: {error}")
                traceback.print_exc()
                self.quit()

    def run(self):
        self.log(f"display {self.display}, AXIsProcessTrusted={trusted()}, preflight {cg.preflight()}, pillow={Image is not None}")
        mode = os.environ.get("MAC_PROBE_ONLY") or ""
        repeat = int(os.environ.get("MAC_PROBE_REPEAT") or 3)
        if mode == "composer":
            self.run_composer()
            self.write()
            return
        if mode == "quiet":
            self.quiet(repeat)
            self.write()
            return
        if os.environ.get("MAC_PROBE_ONLY") == "stream":
            try:
                self.run_stream(int(os.environ.get("MAC_PROBE_REPEAT") or 3))
            except Exception as error:
                self.record(self.step, "stream.error", "mechanics", False, "Stream repeats crashed", f"{type(error).__name__}: {error}")
                traceback.print_exc()
                self.quit()
                self.write()
            return
        last = int(os.environ.get("MAC_PROBE_LAST") or (6 if mode == "combo" else 8))
        self.steps(last)
        self.attempt = 0
        if last >= 8:
            try:
                self.log("— step 9")
                self.step = 9
                self.step9()
            except Exception as error:
                self.record(9, "9.error", "mechanics", False, "Step 9 crashed", f"{type(error).__name__}: {error}")
                traceback.print_exc()
            finally:
                self.quit()
        if mode == "combo":
            self.stop_live()
            self.quit()
            self.quiet(repeat)
            wheels = int(os.environ.get("MAC_PROBE_WHEEL_REPEAT") or 0)
            if wheels:
                self.stop_live()
                self.quiet(wheels, "wheel", "wheel")
        self.write()

    def quiet(self, repeat, kind=None, prefix="quiet"):
        try:
            self.run_quiet(repeat, kind, prefix)
        except Exception as error:
            self.record(self.step, f"{prefix}.error", "mechanics", False, "Quiet stream repeats crashed", f"{type(error).__name__}: {error}")
            traceback.print_exc()
            self.quit()

    def stop_live(self):
        for run in self.runs():
            if run.get("status") in LIVE:
                try:
                    self.http("POST", f"/v1/runs/{run['run_id']}/stop", {})
                except Exception as error:
                    self.log(f"stop failed: {error}")

    def steps(self, last):
        steps = [("1", self.step1), ("2", self.step2), ("3", self.step3), ("4", self.step4), ("5", self.step5), ("6", self.step6), ("7", self.step7), ("8", self.step8)][:last]
        view = None
        index = 0
        relaunches = 0
        limit = int(os.environ.get("MAC_PROBE_RELAUNCHES") or 2)
        while index < len(steps):
            name, function = steps[index]
            try:
                self.log(f"— step {name}")
                self.step = int(name)
                view = function(self.require()) if name != "1" else function()
                index += 1
            except Exception as error:
                self.record(int(name), f"{name}.error", "mechanics", False, f"Step {name} crashed", f"{type(error).__name__}: {error}")
                traceback.print_exc()
                if not isinstance(error, Failure) or index == 0 or relaunches >= limit:
                    break
                relaunches += 1
                index = 7 if name == "8" and self.hang_key(7) not in self.hangs else 5
                if index >= len(steps):
                    break
                try:
                    self.recover(relaunches, name, steps[index][0])
                except Exception as failure:
                    self.record(int(name), f"{name}.relaunch", "mechanics", False, "Relaunch after the hang", f"{type(failure).__name__}: {failure}")
                    traceback.print_exc()
                    break

    def write(self):
        reported = {entry["id"] for entry in self.results if entry["id"].endswith(".responsive")}
        for step, hang in sorted(self.hangs.items()):
            if f"{step}.responsive" in reported:
                continue
            self.record(step, f"{step}.responsive", "behaviour", False, "App keeps answering accessibility requests (main thread not stuck)",
                        f"{hang['count']} snapshots timed out between {hang['first']:.0f}s and {hang['last']:.0f}s; main-thread sample {hang['sample']}", hang)
        if not self.hangs:
            self.record(0, "0.responsive", "behaviour", True, "No accessibility request timed out during the run")
        counts = {}
        for entry in self.results:
            bucket = counts.setdefault(entry["kind"], {"PASS": 0, "FAIL": 0, "SKIP": 0})
            bucket[entry["status"]] = bucket.get(entry["status"], 0) + 1
        report = {
            "display": self.display,
            "ax_trusted": trusted(),
            "preflight": cg.preflight(),
            "input_events_delivered": self.input_ok,
            "input_method": self.input_method,
            "scroll_up_sign": self.up,
            "counts": counts,
            "notes": self.notes,
            "checks": self.results,
            "shots": self.shots,
        }
        with open(os.path.join(self.out, "report.json"), "w") as handle:
            json.dump(report, handle, ensure_ascii=False, indent=2)
        lines = ["## Mac probe", ""]
        for kind, bucket in counts.items():
            lines.append(f"- **{kind}**: {bucket['PASS']} passed, {bucket['FAIL']} failed")
        lines.append(f"- input events delivered: {self.input_ok}; message sent via: {self.input_method}")
        for note in self.notes:
            lines.append(f"- note: {note}")
        lines += ["", "| Check | Kind | Result | What | Detail |", "|---|---|---|---|---|"]
        for entry in self.results:
            detail = entry["detail"].replace("|", "/").replace("\n", " ")[:300]
            mark = {"PASS": "✅ PASS", "FAIL": "❌ FAIL"}.get(entry["status"], entry["status"])
            lines.append(f"| {entry['id']} | {entry['kind']} | {mark} | {entry['title']} | {detail} |")
        with open(os.path.join(self.out, "summary.md"), "w") as handle:
            handle.write("\n".join(lines) + "\n")

    def failed(self):
        return any(entry["status"] == "FAIL" for entry in self.results)


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("--app", required=True)
    parser.add_argument("--hub", required=True)
    parser.add_argument("--out", required=True)
    args = parser.parse_args()
    probe = Probe(args)
    probe.run()
    sys.exit(1 if probe.failed() else 0)


if __name__ == "__main__":
    main()
