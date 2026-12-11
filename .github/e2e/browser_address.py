import os
import re
import subprocess
import sys
import time

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))

import ctypes
from ctypes import byref, c_float, c_int32, c_void_p

import mac_probe_cg as cg
from mac_probe_ax import AX, App, Handle, copy, trusted

RETURN = 36

AX.AXUIElementCreateSystemWide.restype = c_void_p
AX.AXUIElementCopyElementAtPosition.argtypes = [c_void_p, c_float, c_float, ctypes.POINTER(c_void_p)]
AX.AXUIElementGetPid.argtypes = [c_void_p, ctypes.POINTER(c_int32)]


def owner_at(x, y):
    found = c_void_p()
    if AX.AXUIElementCopyElementAtPosition(AX.AXUIElementCreateSystemWide(), c_float(x), c_float(y), byref(found)) != 0 or not found.value:
        return None
    pid = c_int32()
    if AX.AXUIElementGetPid(found.value, byref(pid)) != 0:
        return None
    return pid.value


def dismiss_alerts(pid):
    width, height = cg.display()["points"]
    for x, y in ((width / 2, height / 3), (width / 2, height / 2), (width / 2, height / 4)):
        other = owner_at(x, y)
        if not other or other == pid:
            continue
        alert = App(other)
        buttons = [element for element in tree(alert) if element.role == "AXButton" and element.title in ("Allow", "OK", "Разрешить")]
        if buttons:
            print(f"pressing {buttons[0].title!r} in a system prompt of pid {other}")
            alert.press(buttons[0])
            time.sleep(1.5)
            return True
    return False


def frontmost():
    value, _ = copy(AX.AXUIElementCreateSystemWide(), "AXFocusedApplication")
    if not isinstance(value, Handle):
        return None
    pid = c_int32()
    if AX.AXUIElementGetPid(value.ref, byref(pid)) != 0:
        return None
    return pid.value


def bring_front(app, pid):
    app.activate()
    time.sleep(0.5)
    if frontmost() != pid:
        subprocess.run(["osascript", "-e", f'tell application "System Events" to set frontmost of (first process whose unix id is {pid}) to true'], capture_output=True, timeout=20)
        time.sleep(0.8)
    return frontmost()


def field_value(app):
    fields = find(app, "browser.address.field")
    if not fields:
        return None
    value, _ = copy(fields[0].handle.ref, "AXValue")
    return value if isinstance(value, str) else None


def focused_element(app):
    value, _ = copy(app.ref, "AXFocusedUIElement")
    if not isinstance(value, Handle):
        return "nothing"
    parts = []
    for attribute in ("AXRole", "AXIdentifier", "AXValue"):
        item, _ = copy(value.ref, attribute)
        if isinstance(item, str) and item:
            parts.append(f"{attribute[2:].lower()}={item[:80]!r}")
    return " ".join(parts) or "an element without a role"


def tree(app):
    elements = []
    for window in app.windows():
        app.windows = lambda window=window: [window]
        snapshot = app.snapshot()
        elements.extend(snapshot.elements)
        del app.windows
    return elements


def find(app, identifier):
    return [element for element in tree(app) if element.identifier == identifier]


def focused(element):
    value, _ = copy(element.handle.ref, "AXFocused")
    return bool(value)


def dumps(folder, name):
    found = {}
    for entry in os.listdir(folder):
        match = re.fullmatch(rf"{re.escape(name)}-(\d+)\.txt", entry)
        if match:
            found[int(match.group(1))] = os.path.join(folder, entry)
    return found


def field(text, key):
    found = re.search(rf"^{key}: (.*)$", text or "", re.MULTILINE)
    return found.group(1).strip() if found else ""


def shot(out, label):
    subprocess.run(["screencapture", "-x", os.path.join(out, f"address-{label}.png")], check=False)


def main():
    pid, folder, name, out = int(sys.argv[1]), sys.argv[2], sys.argv[3], sys.argv[4]
    targets = sys.argv[5:]
    print(f"accessibility trusted: {trusted()}, events: {cg.preflight()}")
    app = App(pid)
    dismissed = dismiss_alerts(pid)
    shot(out, "after-prompt" if dismissed else "no-prompt")
    print(f"keyboard goes to pid {bring_front(app, pid)} (the app is {pid})")
    failures = 0
    for index, target in enumerate(targets, 1):
        text, _, expect = target.partition("=")
        expect = expect or text
        label = re.sub(r"[^a-z0-9]+", "-", text.lower()).strip("-")
        cover = find(app, "browser.address")
        if not cover:
            print(f"FAIL {text}: no address bar in the browser window")
            failures += 1
            shot(out, f"{label}-no-bar")
            continue
        x, y = cover[0].center()
        before = set(dumps(folder, name))
        cg.click(x, y)
        time.sleep(1.2)
        fields = find(app, "browser.address.field")
        still = bool(find(app, "browser.address"))
        active = (bool(fields) and focused(fields[0])) or (bool(fields) and not still)
        print(f"{text}: clicked the address at {round(x)},{round(y)}; field focused: {active}, address cover still shown: {still}, focus on {focused_element(app)}")
        shot(out, f"{label}-clicked")
        if not active:
            print(f"FAIL {text}: a click on the address bar did not put the cursor in it")
            failures += 1
        print(f"{text}: keyboard goes to pid {frontmost()}")
        cg.key(0, 0x00100000)
        time.sleep(0.2)
        cg.type_text(text)
        time.sleep(0.5)
        typed = field_value(app)
        if typed != text:
            print(f"{text}: typed keys did not reach the field (it holds {typed!r}); typing through System Events")
            subprocess.run(["osascript", "-e", 'tell application "System Events" to keystroke "a" using command down'], capture_output=True, timeout=20)
            subprocess.run(["osascript", "-e", f'tell application "System Events" to keystroke "{text}"'], capture_output=True, timeout=20)
            time.sleep(0.5)
            typed = field_value(app)
        print(f"{text}: the field holds {typed!r}")
        shot(out, f"{label}-typed")
        cg.key(RETURN)
        report = ""
        deadline = time.monotonic() + (60 if active else 15)
        while time.monotonic() < deadline:
            fresh = [path for number, path in sorted(dumps(folder, name).items()) if number not in before]
            hits = []
            for path in fresh:
                with open(path, encoding="utf-8", errors="replace") as handle:
                    content = handle.read()
                if expect in field(content, "url") or expect in field(content, "failed"):
                    hits.append(content)
            if hits:
                report = hits[-1]
                break
            time.sleep(1)
        shot(out, f"{label}-page")
        with open(os.path.join(out, f"address-{index}-{label}.txt"), "w") as handle:
            handle.write(report)
        url, failed = field(report, "url"), field(report, "failed")
        head = report.split("\n\n", 1)[1][:160].replace("\n", " ") if "\n\n" in report else ""
        if not report:
            print(f"FAIL {text}: typing it and Return did not open a page with {expect!r} in 60 s")
            failures += 1
            cg.key(53)
            time.sleep(0.5)
        elif failed:
            print(f"FAIL {text}: the page failed: {failed} ({url})")
            failures += 1
        else:
            print(f"ok {text}: opened {url} through route {field(report, 'route')}: {head!r}")
    print(f"address bar checks: {len(targets) - failures} of {len(targets)} passed")
    return 1 if failures else 0


if __name__ == "__main__":
    sys.exit(main())
