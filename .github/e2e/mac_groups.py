import argparse
import json
import os
import subprocess
import sys
import time
import urllib.request

import mac_probe_ax as ax
import mac_probe_cg as cg

BUILD = "prj_build000000000000000000"
ROW = "Счёт на аванс по Шаховской"
TARGET = "Тетрис"
TARGET_GROUP = "grp_tetris"
ANSWER = "Готово, счёт лежит в папке"
RIGHT_DOWN = 3
RIGHT_UP = 4
LEFT_DRAGGED = 6
RIGHT_BUTTON = 1
ESCAPE = 53


class Groups:
    def __init__(self, args):
        self.binary = os.path.join(args.app, "Contents", "MacOS", "Akai")
        self.hub = args.hub.rstrip("/")
        self.out = os.path.abspath(args.out)
        os.makedirs(self.out, exist_ok=True)
        self.docs = os.path.expanduser("~/Library/Containers/dev.kireyeu.akai/Data/Documents")
        self.process = None
        self.app = None
        self.results = []
        self.started = time.time()
        self.shots = 0

    def log(self, text):
        print(f"[{time.time() - self.started:6.1f}s] {text}", flush=True)

    def record(self, ok, title, detail=""):
        self.results.append({"ok": bool(ok), "title": title, "detail": detail})
        print(f"{'PASS' if ok else 'FAIL'} {title}" + (f" — {detail}" if detail else ""), flush=True)
        return ok

    def http(self, method, path, body=None):
        data = json.dumps(body).encode() if body is not None else None
        request = urllib.request.Request(self.hub + path, data=data, method=method,
                                         headers={"Authorization": "Bearer macgroups", "Content-Type": "application/json"})
        with urllib.request.urlopen(request, timeout=10) as response:
            return json.loads(response.read() or b"{}")

    def session(self, session_id):
        world = self.http("GET", "/fake/projects")
        return next((item for item in world.get("sessions", []) if item.get("id") == session_id), {})

    def shot(self, name):
        self.shots += 1
        path = os.path.join(self.out, f"{self.shots:02d}-{name}.png")
        subprocess.run(["screencapture", "-x", path], capture_output=True, timeout=30)
        self.log(f"shot {path}")

    def launch(self, style="Light"):
        self.quit()
        for folder in (self.docs, os.path.expanduser("~/Documents")):
            try:
                os.remove(os.path.join(folder, "macgroups.window"))
            except OSError:
                pass
        log = open(os.path.join(self.out, "app.log"), "a")
        arguments = [self.binary, "-AkaiHubURL", self.hub, "-AkaiHubKey", "macgroups", "-AkaiOpenProject", BUILD, "-AkaiSnapshot", "macgroups",
                     "-AkaiWindow", "fit", "-AppleInterfaceStyle", style, "-AppleLanguages", "(ru)", "-AppleLocale", "ru_RU"]
        self.process = subprocess.Popen(arguments, stdout=log, stderr=subprocess.STDOUT)
        self.app = ax.App(self.process.pid)
        deadline = time.monotonic() + 45
        while time.monotonic() < deadline:
            if any(os.path.exists(os.path.join(folder, "macgroups.window")) for folder in (self.docs, os.path.expanduser("~/Documents"))):
                break
            time.sleep(0.5)
        time.sleep(2)
        self.dismiss_prompts()
        self.activate()

    def activate(self):
        if self.app.activate():
            subprocess.run(["osascript", "-e", f'tell application "System Events" to set frontmost of (first process whose unix id is {self.process.pid}) to true'],
                           capture_output=True, timeout=20)
        time.sleep(0.5)

    def quit(self):
        if self.process and self.process.poll() is None:
            self.process.terminate()
            try:
                self.process.wait(timeout=10)
            except subprocess.TimeoutExpired:
                self.process.kill()
        self.process = None
        time.sleep(1)

    def find(self, identifier, text, timeout=20):
        deadline = time.monotonic() + timeout
        while time.monotonic() < deadline:
            snap = self.app.snapshot()
            found = [element for element in snap.elements if element.identifier == identifier and text in element.text() and element.w > 0]
            if found:
                return found[0], snap
            time.sleep(0.5)
        snap = self.app.snapshot()
        snap.dump(os.path.join(self.out, f"tree-{identifier}.txt"))
        return None, snap

    def element_at(self, x, y):
        out = ax.c_void_p()
        system = ax.AX.AXUIElementCreateSystemWide()
        if ax.AX.AXUIElementCopyElementAtPosition(system, x, y, ax.byref(out)) != 0 or not out.value:
            return None
        return ax.Handle(out.value)

    def menu_near(self, points):
        for x, y in points:
            handle = self.element_at(x, y)
            for _ in range(4):
                if handle is None:
                    break
                role, _ = ax.copy(handle.ref, "AXRole")
                if role == "AXMenu":
                    return handle
                parent, _ = ax.copy(handle.ref, "AXParent")
                handle = parent if isinstance(parent, ax.Handle) else None
        return None

    def items_of(self, menu):
        items = []
        kids, _ = ax.copy(menu.ref, "AXChildren")
        for kid in kids or []:
            if not isinstance(kid, ax.Handle):
                continue
            title, _ = ax.copy(kid.ref, "AXTitle")
            position, _ = ax.copy(kid.ref, "AXPosition")
            size, _ = ax.copy(kid.ref, "AXSize")
            if isinstance(title, str) and title and isinstance(position, tuple) and isinstance(size, tuple) and size[0] > 0:
                items.append({"title": title, "x": position[0], "y": position[1], "w": size[0], "h": size[1]})
        return items

    def wait_menu(self, points, timeout=8):
        deadline = time.monotonic() + timeout
        while time.monotonic() < deadline:
            menu = self.menu_near(points)
            if menu is not None:
                items = self.items_of(menu)
                if items:
                    return items
            time.sleep(0.4)
        return []

    @staticmethod
    def around(x, y):
        return [(x + dx, y + dy) for dy in (14, 40, -14, -40, 80, -80) for dx in (40, -40)]

    def dismiss_prompts(self):
        script = """
tell application "System Events"
    repeat with candidate in (every process whose name is "UserNotificationCenter")
        repeat with alert in (every window of candidate)
            try
                click button "Allow" of alert
                return "allowed"
            end try
        end repeat
    end repeat
end tell
return "none"
"""
        result = subprocess.run(["osascript", "-e", script], capture_output=True, text=True, timeout=30)
        self.log(f"prompts: {(result.stdout or result.stderr).strip()}")

    def right_click(self, x, y):
        cg.move_checked(x, y, 0.15)
        for kind in (RIGHT_DOWN, RIGHT_UP):
            event = cg.CG.CGEventCreateMouseEvent(None, kind, cg.CGPoint(x, y), RIGHT_BUTTON)
            cg.CG.CGEventSetIntegerValueField(event, cg.CLICK_STATE, 1)
            cg.post(event)
            time.sleep(0.08)

    def drag(self, start, end, steps=24):
        cg.move_checked(start[0], start[1], 0.15)
        down = cg.CG.CGEventCreateMouseEvent(None, cg.LEFT_DOWN, cg.CGPoint(*start), 0)
        cg.CG.CGEventSetIntegerValueField(down, cg.CLICK_STATE, 1)
        cg.post(down)
        time.sleep(0.25)
        for index in range(1, steps + 1):
            x = start[0] + (end[0] - start[0]) * index / steps
            y = start[1] + (end[1] - start[1]) * index / steps
            cg.post(cg.CG.CGEventCreateMouseEvent(None, LEFT_DRAGGED, cg.CGPoint(x, y), 0))
            time.sleep(0.04)
        time.sleep(0.5)
        cg.post(cg.CG.CGEventCreateMouseEvent(None, LEFT_DRAGGED, cg.CGPoint(*end), 0))
        time.sleep(0.3)
        up = cg.CG.CGEventCreateMouseEvent(None, cg.LEFT_UP, cg.CGPoint(*end), 0)
        cg.CG.CGEventSetIntegerValueField(up, cg.CLICK_STATE, 1)
        cg.post(up)

    def step_click(self):
        self.launch()
        row, _ = self.find("project.chat", ROW)
        if not self.record(row is not None, "The project screen lists the chat in no group", ROW):
            return
        self.shot("project")
        cg.click(*row.center())
        deadline = time.monotonic() + 15
        opened = False
        while time.monotonic() < deadline and not opened:
            snap = self.app.snapshot()
            opened = not snap.by_identifier("project.screen") and any(ANSWER in element.text() for element in snap.elements)
            time.sleep(0.5)
        self.shot("after-click")
        self.record(opened, "A real click on a draggable row opens the chat")

    def step_header(self):
        self.launch()
        header, _ = self.find("project.group", TARGET)
        if not self.record(header is not None, f"The project screen shows the «{TARGET}» header"):
            return
        before = header.value
        cg.click(*header.center())
        time.sleep(1.2)
        after, _ = self.find("project.group", TARGET, timeout=5)
        changed = after is not None and after.value != before
        self.shot("header-clicked")
        self.record(changed, "A real click on a group header collapses it", f"{before!r} → {after.value if after else None!r}")
        if changed:
            cg.click(*after.center())
            time.sleep(1)

    def step_right_click(self, style="Light"):
        suffix = "" if style == "Light" else "-dark"
        self.launch(style)
        row, _ = self.find("project.chat", ROW)
        if not self.record(row is not None, f"The row is there for a right click ({style})"):
            return
        self.right_click(*row.center())
        items = self.wait_menu(self.around(*row.center()))
        titles = [item["title"] for item in items]
        self.shot(f"row-menu{suffix}")
        self.record("Группа" in titles and "Переместить в проект" in titles, f"A real right click on a row opens its menu with «Группа» ({style})", ", ".join(titles))
        group = next((item for item in items if item["title"] == "Группа"), None)
        if group:
            middle = group["y"] + group["h"] / 2
            cg.move_checked(group["x"] + 20, middle, 0.15)
            cg.move_checked(group["x"] + group["w"] / 2, middle, 0.15)
            right = group["x"] + group["w"]
            points = [(right + 50, middle + dy) for dy in (0, 30, -30, 60)] + [(group["x"] - 50, middle + dy) for dy in (0, 30, -30)]
            submenu = self.wait_menu(points)
            names = [item["title"] for item in submenu]
            self.shot(f"group-submenu{suffix}")
            self.record(all(name in names for name in (TARGET, "Без группы", "Новая группа…")), f"Hovering «Группа» opens the group list ({style})", ", ".join(names))
        cg.key(ESCAPE)
        time.sleep(0.4)
        cg.key(ESCAPE)
        time.sleep(0.8)

    def step_header_menu(self, style="Light"):
        suffix = "" if style == "Light" else "-dark"
        self.launch(style)
        header, _ = self.find("project.group", TARGET)
        if not self.record(header is not None, f"The «{TARGET}» header is there for a right click ({style})"):
            return
        self.right_click(*header.center())
        items = self.wait_menu(self.around(*header.center()))
        titles = [item["title"] for item in items]
        self.shot(f"header-menu{suffix}")
        self.record("Переименовать" in titles and "Удалить группу" in titles, f"A real right click on a group header offers Rename and Delete Group ({style})", ", ".join(titles))
        cg.key(ESCAPE)
        time.sleep(0.8)

    def tooltip_texts(self):
        texts = []
        children, _ = ax.copy(self.app.ref, "AXChildren")
        queue = [item for item in (children or []) if isinstance(item, ax.Handle)]
        seen = 0
        while queue and seen < 400:
            handle = queue.pop(0)
            seen += 1
            role, _ = ax.copy(handle.ref, "AXRole")
            if role == "AXMenuBar":
                continue
            for attribute in ("AXHelp", "AXDescription", "AXValue", "AXTitle"):
                value, _ = ax.copy(handle.ref, attribute)
                if isinstance(value, str) and value in ("Работает в фоне", "Claude работает"):
                    texts.append(f"{role}:{attribute}={value}")
            if role in ("AXWindow", "AXGroup", "AXHelpTag", "AXUnknown"):
                kids, _ = ax.copy(handle.ref, "AXChildren")
                queue.extend(item for item in (kids or []) if isinstance(item, ax.Handle))
        return texts

    def step_tooltip(self):
        self.launch()
        row, snap = self.find("project.chat", "Сумма за стеклопакеты")
        spots = []
        texts = [element for element in snap.elements if element.role == "AXStaticText" and (element.value or "").startswith("Сумма за стеклопакеты") and 0 < element.x < 330]
        if texts:
            spots.append(("sidebar", texts[0].x - 11, texts[0].y + texts[0].h / 2))
        else:
            side = [element for element in snap.elements if element.identifier == "chat-row-ses_glass" and element.w > 0]
            if side:
                spots.append(("sidebar", side[0].x + 18, side[0].y + side[0].h / 2))
        if row is not None:
            spots.append(("project", row.x + 24, row.y + row.h / 2))
        more = [element for element in snap.elements if element.x > 330 and element.w > 0 and element.text().strip() in ("Ещё", "More")]
        if more:
            spots.append(("project-more", more[0].x + more[0].w / 2, more[0].y + more[0].h / 2))
        if not spots:
            self.log("tooltip: no background row found")
        for place, x, y in spots:
            cg.move_checked(x - 30, y, 0.15)
            cg.move_checked(x, y, 0.15)
            time.sleep(2.5)
            found = self.tooltip_texts()
            self.shot(f"tooltip-{place}")
            self.log(f"tooltip {place} at {round(x)},{round(y)}: {found or 'not in the AX tree, see the shot'}")

    def step_drag(self):
        self.http("POST", "/fake/reset", {"scenario": "projects-shots"})
        self.launch()
        row, _ = self.find("project.chat", ROW)
        header, _ = self.find("project.group", TARGET)
        if not self.record(row is not None and header is not None, "The row and the target header are there for a drag"):
            return
        self.drag(row.center(), header.center())
        moved = False
        deadline = time.monotonic() + 15
        while time.monotonic() < deadline and not moved:
            moved = self.session("ses_advance").get("group_id") == TARGET_GROUP
            time.sleep(0.5)
        time.sleep(1)
        self.shot("after-drag")
        self.record(moved, "Dragging a row onto another group's header moves the chat there", json.dumps(self.session("ses_advance"), ensure_ascii=False)[:300])

    def run(self):
        self.log(f"trusted {ax.trusted()} preflight {cg.preflight()} display {cg.display()}")
        self.http("POST", "/fake/reset", {"scenario": "projects-shots"})
        steps = [self.step_click, self.step_header, self.step_right_click, lambda: self.step_right_click("Dark"),
                 self.step_header_menu, lambda: self.step_header_menu("Dark"), self.step_tooltip, self.step_drag]
        for step in steps:
            try:
                step()
            except Exception as error:
                self.record(False, f"{getattr(step, '__name__', 'step')} crashed", repr(error))
        self.quit()
        lines = ["## Mac groups probe", "", "| Result | Check | Detail |", "|---|---|---|"]
        for item in self.results:
            lines.append(f"| {'PASS' if item['ok'] else 'FAIL'} | {item['title']} | {item['detail'].replace('|', '/')} |")
        with open(os.path.join(self.out, "summary.md"), "w") as handle:
            handle.write("\n".join(lines) + "\n")
        return 0 if all(item["ok"] for item in self.results) else 1


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("--app", required=True)
    parser.add_argument("--hub", required=True)
    parser.add_argument("--out", required=True)
    sys.exit(Groups(parser.parse_args()).run())


if __name__ == "__main__":
    main()
