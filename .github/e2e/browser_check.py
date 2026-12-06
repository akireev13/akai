import os
import re
import sys
import urllib.request

CHERRY = ("84.32.151.9", "84.32.215.35")


def read(folder, name, index):
    path = os.path.join(folder, f"{name}-{index}.txt")
    if not os.path.exists(path):
        return None
    with open(path, encoding="utf-8", errors="replace") as handle:
        return handle.read()


def field(text, key):
    found = re.search(rf"^{key}: (.*)$", text or "", re.MULTILINE)
    return found.group(1).strip() if found else ""


def body(text):
    return (text or "").split("\n\n", 1)[1] if "\n\n" in (text or "") else ""


def runner_address():
    try:
        with urllib.request.urlopen("https://api.ipify.org", timeout=10) as response:
            return response.read().decode().strip()
    except OSError:
        return ""


def main():
    folder, name = sys.argv[1], sys.argv[2]
    runner = runner_address()
    print(f"runner address: {runner or 'unknown'}")
    failures = 0

    def check(label, passed, detail):
        nonlocal failures
        print(("PASS " if passed else "FAIL ") + label + ("" if passed else f": {detail}"), flush=True)
        if not passed:
            failures += 1

    pages = [read(folder, name, index) for index in range(1, 6)]
    for index, page in enumerate(pages, 1):
        print(f"--- page {index} ---\n{(page or 'missing')[:600]}")
    trace, ipify, plain, login, files = pages
    traced = re.search(r"^ip=(.*)$", body(trace), re.MULTILINE)
    traced = traced.group(1).strip() if traced else ""
    check("trace went through the hub", field(trace, "route") == "hub", field(trace, "route"))
    check("claude.ai saw the Cherry address", traced in CHERRY, traced)
    check("claude.ai placed it in LT", re.search(r"^loc=LT$", body(trace), re.MULTILINE) is not None, body(trace)[:200])
    check("not the runner's own address", not runner or traced != runner, runner)
    check("https echo saw the Cherry address", any(item in body(ipify) for item in CHERRY), body(ipify)[:200])
    check("plain http echo saw the Cherry address", any(item in body(plain) for item in CHERRY), (plain or "")[:300])
    check("claude.ai login page loaded", field(login, "route") == "hub" and "claude.ai" in field(login, "url") and "failed:" not in (login or ""), (login or "missing")[:300])
    check("files.localhost opened the person's own files through the hub", field(files, "route") == "hub" and "files.box.internal" in field(files, "url") and "Directory listing for /" in body(files) and "outbox" in body(files), (files or "missing")[:300])
    return 1 if failures else 0


if __name__ == "__main__":
    sys.exit(main())
