import argparse
import json
import os
import subprocess
import sys
import time

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import mac_probe_ax as ax
import mac_probe_cg as cg
from mac_probe import LIVE, Probe
from mac_select import Select

from PIL import Image, ImageChops

PROJECT = "Магазин"
STRUCTURED = "Распиши по пунктам, как это будет работать"
STRUCTURED_END = "Конец структурного ответа"


class Demo(Select):
    def launch(self, screen, style="Light", native=True, window="fit"):
        self.quit()
        folders = (self.docs, os.path.expanduser("~/Documents"))
        for folder in folders:
            try:
                os.remove(os.path.join(folder, "macselect.window"))
            except OSError:
                pass
        log = open(os.path.join(self.out, "app.log"), "a")
        arguments = [self.binary, "-AkaiDemo", screen, "-AkaiClaude", "on", "-AkaiSnapshot", "macselect", "-AkaiWindow", window,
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
        self.log(f"launched {screen} {style} window={window} id={self.wid}")
        return self.wid is not None


class Chat:
    def __init__(self, args):
        self.args = args
        self.out = os.path.abspath(args.out)
        os.makedirs(self.out, exist_ok=True)
        self.results = []
        self.notes = []
        self.started = time.time()

    def log(self, text):
        print(f"[{time.time() - self.started:6.1f}s] {text}", flush=True)

    def record(self, ok, title, detail="", counted=True):
        self.results.append({"ok": bool(ok), "title": title, "detail": detail, "counted": counted})
        mark = ("PASS" if ok else "FAIL") if counted else "INFO"
        print(f"{mark} {title}" + (f" — {detail}" if detail else ""), flush=True)
        return ok

    def band(self, demo, style, window, counted):
        name = f"band-{style.lower()}-{window}"
        if not demo.launch("project-chat", style, window=window):
            return self.record(False, f"The project chat opens ({style}, {window} window)", counted=counted)
        time.sleep(2)
        snap = demo.app.snapshot()
        win = snap.window
        crumbs = [element for element in snap.elements if element.role == "AXButton" and element.w > 0 and PROJECT in element.text()]
        path = demo.shot(name)
        if win is None or not crumbs:
            demo.dump(name)
            return self.record(False, f"{style}, {window} window: the project name and the window are in the accessibility tree", counted=counted)
        crumb = min(crumbs, key=lambda element: element.y)
        image = Image.open(path).convert("L")
        scale = image.width / win.w
        left, right = crumb.x + crumb.w + 24, win.x + win.w - 90
        top, bottom = win.y + 2, crumb.y - 2
        if right - left < 60 or bottom - top < 8:
            return self.record(False, f"{style}, {window} window: room above the project name to check", f"crumb {crumb.frame()}, window {win.frame()}", counted)
        box = tuple(round(value) for value in ((left - win.x) * scale, (top - win.y) * scale, (right - win.x) * scale, (bottom - win.y) * scale))
        region = image.crop(box)
        pixels = sorted(region.getdata())
        median = pixels[len(pixels) // 2]
        ink = sum(1 for value in pixels if abs(value - median) > 40) / len(pixels)
        image.convert("RGB").crop((0, 0, image.width, min(image.height, round((crumb.y + crumb.h + 80 - win.y) * scale)))).save(os.path.join(self.out, f"{name}-top.png"))
        return self.record(ink < 0.002, f"{style}, {window} window: no message text shows above the project name",
                           f"ink {ink:.4f} in {box}, crumb {crumb.frame()}, window {win.frame()}", counted)

    def copy_answer(self, demo):
        if not demo.launch("markdown", "Light"):
            return self.record(False, "The markdown demo opens")
        time.sleep(2)
        snap = demo.app.snapshot()
        windows = [element for element in snap.elements if element.role == "AXWindow" and element.w > 0]
        frame = (windows[0].x, windows[0].y, windows[0].w, windows[0].h) if windows else (0, 0, 1e9, 1e9)
        candidates = [element for element in snap.elements if element.role == "AXButton" and element.w > 0 and element.h <= 48
                      and any(isinstance(text, str) and text in ("Скопировать", "Copy") for text in (element.description, element.title, element.help))]
        visible = [element for element in candidates
                   if frame[0] <= element.center()[0] <= frame[0] + frame[2] and frame[1] <= element.center()[1] <= frame[1] + frame[3]]
        found = ", ".join(f"{round(element.x)},{round(element.y)} {round(element.w)}x{round(element.h)}" for element in candidates)
        self.log(f"copy buttons {found}; window {frame}")
        if not visible:
            demo.dump("copy-missing")
            return self.record(False, "The answer's copy button is in the accessibility tree", f"{len(candidates)} found, none inside the window")
        button = max(visible, key=lambda element: element.y)
        demo.clipboard("sentinel")
        cg.move_checked(*button.center())
        time.sleep(0.3)
        cg.click(*button.center())
        time.sleep(0.6)
        demo.shot("copy-answer")
        text = demo.clipboard()
        how = "click"
        if text == "sentinel":
            demo.dump("copy-click")
            demo.app.press(button)
            time.sleep(0.6)
            text = demo.clipboard()
            how = "AXPress after a click that changed nothing"
        info = subprocess.run(["osascript", "-e", "clipboard info"], capture_output=True, text=True, timeout=20).stdout
        expected = ["Переезд в Лиссабон", "Главное", "NIF", "Совет", "curl -s"]
        missing = [part for part in expected if part not in text]
        marks = [mark for mark in ("**", "# ", "```", "|---") if mark in text]
        place = f"button at {round(button.x)},{round(button.y)} of {found}; window {tuple(round(value) for value in frame)}"
        self.record(how == "click", "A click on the answer's copy button copies", f"{place}, {how}")
        self.record(not missing and not marks, "The answer's copy button copies the whole answer without Markdown marks",
                    f"{how}, missing {missing}, marks {marks}, pasteboard «{demo.brief(text)}»")
        self.record("RTF" in info, "The copied answer has rich text too", f"clipboard info {info.strip()[:300]}")

    def frames(self, probe, view, seconds):
        x, y, w, h = view.chat_rect()
        found = []
        started = time.monotonic()
        while time.monotonic() - started < seconds:
            grabbed = cg.grab(x, y, w, h)
            if grabbed is None:
                path = os.path.join(self.out, ".grab.png")
                subprocess.run(["screencapture", "-x", f"-R{round(x)},{round(y)},{round(w)},{round(h)}", path], capture_output=True, timeout=10)
                try:
                    image = Image.open(path).convert("RGB")
                except OSError:
                    continue
            else:
                width, height, row, raw = grabbed
                image = Image.frombuffer("RGBA", (width, height), raw, "raw", "BGRA", row, 1).convert("RGB")
            found.append((time.monotonic() - started, image))
            time.sleep(0.05)
        return found

    def still(self, probe, view, seconds, name):
        captured = self.frames(probe, view, seconds)
        changes = []
        for (before_time, before), (moment, image) in zip(captured, captured[1:]):
            if before.size != image.size:
                changes.append((moment, 1.0))
                continue
            histogram = ImageChops.difference(before.convert("L"), image.convert("L")).histogram()
            share = sum(histogram[25:]) / (image.width * image.height)
            if share > 0.0005:
                changes.append((moment, share))
        if captured:
            captured[0][1].save(os.path.join(self.out, f"{name}-first.png"))
            captured[-1][1].save(os.path.join(self.out, f"{name}-last.png"))
        for index, (moment, _) in enumerate(changes[:4]):
            for stamp, image in captured:
                if stamp == moment:
                    image.save(os.path.join(self.out, f"{name}-change-{index + 1}.png"))
        rate = round(len(captured) / seconds, 1)
        return changes, captured, rate

    def bottom(self, probe):
        probe.launch("Light", "-chat")
        view, ok = probe.wait_for(lambda item: item.area is not None and len(item.paragraphs) > 0, 40)
        if not ok:
            return self.record(False, "Chat A opens against the fake hub")
        view, _ = probe.settle(8)
        since = time.time() - 1
        method = probe.send(view, STRUCTURED, "structured")
        deadline = time.monotonic() + 30
        done = False
        while time.monotonic() < deadline and not done:
            runs = [run for run in probe.runs() if run.get("text") == STRUCTURED and run.get("created", 0) >= since]
            done = bool(runs) and runs[-1].get("status") not in LIVE
            time.sleep(0.3)
        self.record(done, "The structured answer streamed and finished", f"sent via {method}")
        time.sleep(3)
        probe.park(view)
        view, _ = probe.settle(6)
        probe.shot("bottom-streamed")
        changes, captured, rate = self.still(probe, view, 10, "bottom-streamed")
        self.record(not changes, "At the end of a chat after a streamed answer with lists and headings, nothing moves for 10 s",
                    f"{len(captured)} frames at {rate} fps, changes at {[(round(moment, 2), round(share, 4)) for moment, share in changes[:10]]}")
        settled = captured[-1][1] if captured else None
        x, y = probe.scroll_point(view)
        for lines in (3, -3, 2, -6):
            probe.wheel(x, y, lines * probe.up)
            time.sleep(0.6)
        time.sleep(2)
        view = probe.view()
        if view.button is not None:
            self.log("not back at the end after the wheel; pressing the scroll-to-bottom button")
            cg.click(*view.button.center())
            time.sleep(1.5)
        view, _ = probe.settle(6)
        changes, captured, rate = self.still(probe, view, 5, "bottom-back")
        same = None
        if settled is not None and captured and settled.size == captured[-1][1].size:
            histogram = ImageChops.difference(settled.convert("L"), captured[-1][1].convert("L")).histogram()
            same = sum(histogram[25:]) / (settled.width * settled.height)
        self.record(not changes, "Back at the end after scrolling up and down a little, nothing moves for 5 s",
                    f"{len(captured)} frames at {rate} fps, changes at {[(round(moment, 2), round(share, 4)) for moment, share in changes[:10]]}")
        self.record(same is not None and same < 0.002, "Back at the end the answer looks as it did before scrolling", f"changed share {same}")
        probe.quit()
        probe.launch("Light", "-chat-again")
        view, ok = probe.wait_for(lambda item: item.area is not None and len(item.paragraphs) > 0, 40)
        view, _ = probe.settle(8)
        probe.park(view)
        time.sleep(3)
        probe.shot("bottom-reopened")
        changes, captured, rate = self.still(probe, view, 8, "bottom-reopened")
        self.record(not changes, "After a relaunch the chat ends with the same answer and nothing moves for 8 s",
                    f"{len(captured)} frames at {rate} fps, changes at {[(round(moment, 2), round(share, 4)) for moment, share in changes[:10]]}")
        probe.quit()

    @staticmethod
    def returns(captured):
        gray = [(moment, image.convert("L").resize((max(1, image.width // 8), max(1, image.height // 8)))) for moment, image in captured]

        def distance(a, b):
            histogram = ImageChops.difference(a, b).histogram()
            return sum(index * count for index, count in enumerate(histogram)) / (a.width * a.height)

        found = []
        for index in range(2, len(gray)):
            moment, image = gray[index]
            step = distance(image, gray[index - 1][1])
            if step <= 6:
                continue
            for earlier in range(index - 2, -1, -1):
                if moment - gray[earlier][0] > 0.35:
                    break
                if distance(image, gray[earlier][1]) < step * 0.3:
                    found.append((round(moment, 2), round(step, 1)))
                    break
        return found

    def switch(self, probe):
        probe.launch("Light", "-switch")
        view, ok = probe.wait_for(lambda item: item.area is not None and "ses_scroll_c" in item.rows, 40)
        if not ok:
            return self.record(False, "Chat A opens with chat C in the sidebar")
        view, _ = probe.settle(6)
        for attempt in range(1, 4):
            view = probe.view()
            row = view.rows.get("ses_scroll_c" if attempt % 2 else "ses_scroll_a")
            target = "ses_scroll_c" if attempt % 2 else "ses_scroll_a"
            if row is None:
                return self.record(False, f"Sidebar row {target} is in the accessibility tree")
            cg.click(*row.center())
            captured = self.frames(probe, view, 2.5)
            found = self.returns(captured)
            name = f"switch-{attempt}-{target}"
            if captured:
                captured[-1][1].save(os.path.join(self.out, f"{name}-last.png"))
            self.record(not found, f"Opening {target} from the sidebar is one clean change, no screen comes back ({attempt})",
                        f"{len(captured)} frames, returns {found[:10]}")
            time.sleep(1)
        probe.quit()

    def run(self):
        demo = Demo(self.args)
        try:
            for style in ("Light", "Dark"):
                self.band(demo, style, "min", True)
                self.band(demo, style, "fit", False)
            self.copy_answer(demo)
        except Exception as error:
            self.record(False, "Demo checks crashed", f"{type(error).__name__}: {error}")
        finally:
            demo.quit()
        probe = Probe(self.args)
        try:
            self.switch(probe)
        except Exception as error:
            self.record(False, "Chat switch checks crashed", f"{type(error).__name__}: {error}")
        finally:
            probe.quit()
        probe = Probe(self.args)
        try:
            self.bottom(probe)
        except Exception as error:
            self.record(False, "Bottom-of-chat checks crashed", f"{type(error).__name__}: {error}")
        finally:
            probe.quit()
        counted = [result for result in self.results if result["counted"]]
        failed = [result for result in counted if not result["ok"]]
        lines = [f"## Mac chat probe: {len(counted) - len(failed)}/{len(counted)} passed", ""]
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
    parser.add_argument("--hub", required=True)
    parser.add_argument("--out", required=True)
    args = parser.parse_args()
    sys.exit(Chat(args).run())


if __name__ == "__main__":
    main()
