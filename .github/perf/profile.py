import collections
import sys
import xml.etree.ElementTree as ET


def resolve(ids, element):
    ref = element.get("ref")
    return ids.get(ref, element) if ref else element


def child(ids, row, *tags):
    for item in row:
        if item.tag in tags:
            return resolve(ids, item)
    return None


def frames_of(ids, stack):
    if stack is None:
        return []
    if stack.tag == "tagged-backtrace":
        inner = child(ids, stack, "backtrace")
        stack = inner if inner is not None else stack
    found = []
    for item in stack:
        if item.tag != "frame":
            continue
        frame = resolve(ids, item)
        binary = child(ids, frame, "binary")
        found.append((frame.get("name") or frame.get("addr") or "?", binary.get("name") if binary is not None else "?"))
    return found


def summarise(path, label, out, limit=40):
    ids = {}
    total = 0.0
    threads = collections.Counter()
    leaf = collections.Counter()
    leaf_main = collections.Counter()
    binaries = collections.Counter()
    inclusive_main = collections.Counter()
    inclusive_app = collections.Counter()
    for _, element in ET.iterparse(path, events=("end",)):
        if element.get("id"):
            ids[element.get("id")] = element
        if element.tag != "row":
            continue
        thread = child(ids, element, "thread")
        weight = child(ids, element, "weight")
        stack = child(ids, element, "backtrace", "tagged-backtrace")
        ms = (int(weight.text) / 1e6) if weight is not None and (weight.text or "").strip().isdigit() else 1.0
        name = thread.get("fmt", "?") if thread is not None else "?"
        main = name.startswith("Main Thread")
        total += ms
        threads["main thread" if main else name.split(" 0x")[0]] += ms
        frames = frames_of(ids, stack)
        if not frames:
            continue
        top = f"{frames[0][0]}  [{frames[0][1]}]"
        leaf[top] += ms
        binaries[frames[0][1]] += ms
        if main:
            leaf_main[top] += ms
            for item in set(f"{frame}  [{binary}]" for frame, binary in frames):
                inclusive_main[item] += ms
        for item in set(frame for frame, binary in frames if binary.startswith("Akai") or binary in ("MarkdownUI", "Splash")):
            inclusive_app[item] += ms
    def table(title, counter, count=limit):
        out.write(f"\n### {title}\n\n")
        for key, value in counter.most_common(count):
            out.write(f"{value:9.1f} ms  {value / total * 100 if total else 0:5.1f}%  {key}\n")
    out.write(f"\n## {label}: {total:.0f} ms of samples\n")
    table("Threads", threads, 12)
    table("Self time by library", binaries, 20)
    table("Self time, all threads", leaf)
    table("Self time, main thread", leaf_main)
    table("Inclusive, main thread", inclusive_main, 70)
    table("Inclusive, app and Markdown code (all threads)", inclusive_app, 50)


if __name__ == "__main__":
    summarise(sys.argv[1], sys.argv[2], sys.stdout)
