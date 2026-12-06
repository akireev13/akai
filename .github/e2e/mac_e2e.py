import base64
import json
import os
import sys
import time
import urllib.error
import urllib.request

SERVER = os.environ["AKAI_E2E_SERVER"].rstrip("/")
KEY = os.environ["AKAI_E2E_KEY"]
FOLDER = os.path.realpath(os.environ["AKAI_E2E_FOLDER"])
NAME = os.path.basename(FOLDER)
REPORT = os.environ.get("AKAI_E2E_REPORT", "e2e/report.json")
HELLO = "hello from the CI Mac\n"
CHAT = os.environ.get("AKAI_E2E_CHAT", "")

results = []


def request(method, path, body=None, timeout=200):
    data = json.dumps(body).encode() if body is not None else None
    headers = {"Authorization": "Bearer " + KEY, "Content-Type": "application/json", "User-Agent": "akai-mac-e2e"}
    req = urllib.request.Request(SERVER + path, data=data, method=method, headers=headers)
    try:
        with urllib.request.urlopen(req, timeout=timeout) as response:
            raw = response.read()
            return response.status, json.loads(raw) if raw else {}
    except urllib.error.HTTPError as failure:
        raw = failure.read()
        try:
            return failure.code, json.loads(raw)
        except ValueError:
            return failure.code, {"raw": raw.decode(errors="replace")[:500]}


def record(name, passed, detail=None):
    results.append({"check": name, "passed": bool(passed), "detail": detail})
    print(("PASS " if passed else "FAIL ") + name + ("" if passed or detail is None else f": {json.dumps(detail, ensure_ascii=False)[:600]}"), flush=True)


def save():
    os.makedirs(os.path.dirname(REPORT) or ".", exist_ok=True)
    previous = []
    if os.path.exists(REPORT):
        with open(REPORT) as handle:
            previous = json.load(handle)
    with open(REPORT, "w") as handle:
        json.dump(previous + results, handle, ensure_ascii=False, indent=2)


def wait_online(mode, limit=150):
    deadline = time.time() + limit
    last = None
    while time.time() < deadline:
        status, body = request("GET", "/x/macs", timeout=30)
        last = (status, body)
        if status == 200:
            for mac in body.get("macs", []):
                folders = [folder.get("name") for folder in mac.get("folders") or []]
                if mac.get("online") and mac.get("mode") == mode and NAME in folders:
                    record(f"{mode}: the Mac is online on the server with the shared folder", True)
                    return mac
        time.sleep(2)
    record(f"{mode}: the Mac is online on the server with the shared folder", False, last)
    return None


class Mac:
    def __init__(self, mac):
        self.id = mac["id"]

    def call(self, tool, args, timeout=200):
        status, body = request("POST", "/x/mac/call", {"tool": tool, "args": args, "mac": self.id}, timeout=timeout)
        if status != 200:
            return False, {"http": status, "body": body}
        if body.get("ok"):
            return True, body.get("result") or {}
        return False, body.get("error") or {}


def local(rel):
    return os.path.join(FOLDER, rel)


def text_of(path):
    with open(path, encoding="utf-8") as handle:
        return handle.read()


def b64(text):
    return base64.b64encode(text.encode()).decode()


def files_checks(mac):
    ok, result = mac.call("list", {"path": NAME})
    names = {entry.get("name"): entry for entry in result.get("entries", [])} if ok else {}
    record("list shows the folder's files", ok and "hello.txt" in names and names.get("docs", {}).get("dir") is True, result)

    ok, result = mac.call("read", {"path": f"{NAME}/hello.txt"})
    data = base64.b64decode(result.get("data", "")).decode(errors="replace") if ok else None
    record("read returns the file made on the Mac", ok and data == HELLO and result.get("size") == len(HELLO.encode()), result)

    ok, result = mac.call("stat", {"path": f"{NAME}/hello.txt"})
    record("stat gives the size", ok and result.get("size") == len(HELLO.encode()) and result.get("dir") is False, result)

    content = "written by the server ✓\n"
    ok, result = mac.call("write", {"path": f"{NAME}/docs/from-server.txt", "data": b64(content)})
    on_disk = text_of(local("docs/from-server.txt")) if os.path.exists(local("docs/from-server.txt")) else None
    record("write puts a file on the Mac", ok and on_disk == content, {"result": result, "on_disk": on_disk})

    first, second = "first chunk|", "second chunk\n"
    ok1, result1 = mac.call("write", {"path": f"{NAME}/docs/chunks.txt", "data": b64(first), "offset": 0, "final": False})
    partial = os.path.exists(local("docs/chunks.txt"))
    ok2, result2 = mac.call("write", {"path": f"{NAME}/docs/chunks.txt", "data": b64(second), "offset": len(first.encode()), "final": True})
    on_disk = text_of(local("docs/chunks.txt")) if os.path.exists(local("docs/chunks.txt")) else None
    leftovers = [name for name in os.listdir(local("docs")) if name.endswith(".akai-part")]
    record("write in chunks shows the file only when it is whole", ok1 and ok2 and not partial and on_disk == first + second and not leftovers,
           {"first": result1, "second": result2, "partial_visible": partial, "on_disk": on_disk, "leftovers": leftovers})

    ok, result = mac.call("mkdir", {"path": f"{NAME}/new/deeper"})
    record("mkdir makes nested folders", ok and os.path.isdir(local("new/deeper")), result)

    ok, result = mac.call("move", {"from": f"{NAME}/docs/from-server.txt", "to": f"{NAME}/new/moved.txt"})
    record("move renames a file", ok and os.path.exists(local("new/moved.txt")) and not os.path.exists(local("docs/from-server.txt")), result)

    ok, result = mac.call("move", {"from": f"{NAME}/docs/chunks.txt", "to": f"{NAME}/new/moved.txt"})
    record("move refuses to replace a file", not ok and result.get("code") == "exists", result)

    ok, result = mac.call("tree", {"path": NAME})
    paths = {entry.get("path") for entry in result.get("entries", [])} if ok else set()
    record("tree lists everything below", ok and {f"{NAME}/hello.txt", f"{NAME}/new/moved.txt", f"{NAME}/new/deeper"} <= paths and result.get("truncated") is False, result)

    ok, result = mac.call("delete", {"path": f"{NAME}/new/moved.txt"})
    record("delete moves a file to the Trash", ok and not os.path.exists(local("new/moved.txt")), result)

    ok, result = mac.call("read", {"path": f"{NAME}/../.zshrc"})
    record("a path with .. is refused", not ok and result.get("code") == "denied", result)

    ok, result = mac.call("read", {"path": "/etc/passwd"})
    record("a path outside the shared folders is refused", not ok and result.get("code") == "denied", result)

    ok, result = mac.call("read", {"path": f"{NAME}/outside/hosts"})
    record("a symlink out of the folder is refused", not ok and result.get("code") == "denied", result)

    ok, result = mac.call("read", {"path": f"{NAME}/nothing-here.txt"})
    record("a missing file is not_found", not ok and result.get("code") == "not_found", result)


def run_checks(mac, mode):
    ok, result = mac.call("run", {"command": "echo hello-from-mac && pwd", "cwd": NAME, "timeout": 60})
    record(f"{mode}: run echo in the shared folder", ok and result.get("exit") == 0 and "hello-from-mac" in result.get("stdout", "")
           and FOLDER in result.get("stdout", "") and result.get("mode") == mode, result)

    ok, result = mac.call("run", {"command": "cat hello.txt", "cwd": NAME, "timeout": 60})
    record(f"{mode}: run reads a file in the folder", ok and result.get("exit") == 0 and result.get("stdout") == HELLO, result)

    ok, result = mac.call("run", {"command": f"echo {mode} > made-by-{mode}.txt", "cwd": NAME, "timeout": 60})
    path = local(f"made-by-{mode}.txt")
    record(f"{mode}: run writes a file in the folder", ok and result.get("exit") == 0 and os.path.exists(path) and text_of(path) == mode + "\n", result)

    ok, result = mac.call("run", {"command": "echo out; echo err >&2; exit 3", "cwd": NAME, "timeout": 60})
    record(f"{mode}: run keeps stdout, stderr and the exit status apart", ok and result.get("exit") == 3 and result.get("stdout") == "out\n"
           and result.get("stderr") == "err\n", result)

    started = time.time()
    ok, result = mac.call("run", {"command": "sleep 60", "cwd": NAME, "timeout": 2})
    elapsed = time.time() - started
    record(f"{mode}: run stops a command at its timeout", ok and result.get("timed_out") is True and result.get("exit") is None and elapsed < 8,
           {"result": result, "elapsed": round(elapsed, 1)})

    if mode == "full":
        ok, result = mac.call("run", {"command": "xcodebuild -version && git --version", "cwd": NAME, "timeout": 300})
        record("full: run xcodebuild and git outside the sandbox", ok and result.get("exit") == 0 and "Xcode" in result.get("stdout", "")
               and "git version" in result.get("stdout", ""), result)
    else:
        ok, result = mac.call("run", {"command": "ls " + os.path.expanduser("~/Desktop"), "cwd": NAME, "timeout": 60})
        record("sandbox: run cannot read outside the shared folders", ok and result.get("exit") != 0, result)


def rows(body):
    if isinstance(body, list):
        return body
    for key in ("data", "sessions", "messages", "items"):
        if isinstance(body.get(key), list):
            return body[key]
    return []


def chat_check():
    if not CHAT:
        return
    found, last = None, None
    deadline = time.time() + 90
    while time.time() < deadline and not found:
        status, body = request("GET", "/api/sessions", timeout=30)
        last = {"sessions": status}
        for session in rows(body)[:8] if status == 200 else []:
            status, messages = request("GET", f"/api/sessions/{session['id']}/messages", timeout=30)
            for row in rows(messages) if status == 200 else []:
                text = row.get("content") if isinstance(row.get("content"), str) else json.dumps(row.get("content"), ensure_ascii=False)
                if row.get("role") == "user" and CHAT in (text or ""):
                    found = (session["id"], row)
                    break
            if found:
                break
        if not found:
            time.sleep(3)
    if not found:
        record("a message sent from the composer with an attached folder reaches the server", False, last)
        return
    session_id, row = found
    folders = [item for item in row.get("attachments") or [] if item.get("kind") == "mac_folder"]
    record("a message sent from the composer with an attached folder reaches the server", bool(folders) and folders[0].get("folder") == "e2e"
           and folders[0].get("name") == NAME and folders[0].get("path") == FOLDER, {"attachments": row.get("attachments")})
    status, body = request("DELETE", f"/api/sessions/{session_id}", timeout=30)
    record("the test chat is deleted", status in (200, 204), {"status": status})


def forget():
    status, body = request("GET", "/x/macs", timeout=30)
    macs = body.get("macs", []) if status == 200 else []
    for mac in macs:
        status, body = request("DELETE", f"/x/macs/{mac['id']}", timeout=30)
        record(f"forget the CI Mac {mac['id']}", status == 200 and body.get("ok") is True, body)
    if not macs:
        record("forget the CI Mac", False, "no Mac listed")


def main():
    stage = sys.argv[1]
    try:
        if stage in ("sandbox", "full"):
            mac = wait_online(stage)
            if mac:
                mac = Mac(mac)
                if stage == "sandbox":
                    files_checks(mac)
                    chat_check()
                run_checks(mac, stage)
        elif stage == "forget":
            forget()
    finally:
        save()
    failed = [item for item in results if not item["passed"]]
    print(f"{stage}: {len(results) - len(failed)} passed, {len(failed)} failed", flush=True)
    sys.exit(1 if failed else 0)


if __name__ == "__main__":
    main()
