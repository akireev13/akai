import collections
import datetime
import json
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


class Bucket:
    def __init__(self):
        self.total = 0.0
        self.threads = collections.Counter()
        self.leaf = collections.Counter()
        self.leaf_main = collections.Counter()
        self.binaries = collections.Counter()
        self.inclusive_main = collections.Counter()
        self.inclusive_app = collections.Counter()

    def add(self, thread_name, ms, frames):
        main = thread_name.startswith("Main Thread")
        self.total += ms
        self.threads["main thread" if main else thread_name.split(" 0x")[0]] += ms
        if not frames:
            return
        top = f"{frames[0][0]}  [{frames[0][1]}]"
        self.leaf[top] += ms
        self.binaries[frames[0][1]] += ms
        if main:
            self.leaf_main[top] += ms
            for item in set(f"{frame}  [{binary}]" for frame, binary in frames):
                self.inclusive_main[item] += ms
        for item in set(frame for frame, binary in frames if binary.startswith("Akai") or binary in ("MarkdownUI", "Splash")):
            self.inclusive_app[item] += ms

    def write(self, label, out, limit=40):
        total = self.total

        def table(title, counter, count=limit):
            out.write(f"\n### {title}\n\n")
            for key, value in counter.most_common(count):
                out.write(f"{value:9.1f} ms  {value / total * 100 if total else 0:5.1f}%  {key}\n")

        out.write(f"\n## {label}: {total:.0f} ms of samples\n")
        table("Threads", self.threads, 12)
        table("Self time by library", self.binaries, 20)
        table("Self time, all threads", self.leaf)
        table("Self time, main thread", self.leaf_main)
        table("Inclusive, main thread", self.inclusive_main, 90)
        table("Inclusive, app and Markdown code (all threads)", self.inclusive_app, 50)


def summarise(path, label, out, phases=None, start=None):
    ids = {}
    buckets = collections.OrderedDict()
    if phases:
        for phase in phases:
            buckets[phase["name"]] = Bucket()
    else:
        buckets[label] = Bucket()
    for _, element in ET.iterparse(path, events=("end",)):
        if element.get("id"):
            ids[element.get("id")] = element
        if element.tag != "row":
            continue
        thread = child(ids, element, "thread")
        weight = child(ids, element, "weight")
        stack = child(ids, element, "backtrace", "tagged-backtrace")
        moment = child(ids, element, "sample-time")
        ms = (int(weight.text) / 1e6) if weight is not None and (weight.text or "").strip().isdigit() else 1.0
        name = thread.get("fmt", "?") if thread is not None else "?"
        if phases:
            if moment is None or start is None:
                continue
            at = start + int(moment.text) / 1e9
            bucket = next((buckets[phase["name"]] for phase in phases if phase["start"] <= at < phase["end"]), None)
            if bucket is None:
                continue
        else:
            bucket = buckets[label]
        bucket.add(name, ms, frames_of(ids, stack))
    for name, bucket in buckets.items():
        if bucket.total:
            bucket.write(f"{label} {name}" if phases else label, out)


def trace_start(toc):
    root = ET.parse(toc).getroot()
    found = root.find(".//start-date")
    if found is None or not found.text:
        return None
    text = found.text.strip().replace("Z", "+00:00")
    if len(text) > 5 and text[-5] in "+-" and text[-3] != ":":
        text = text[:-2] + ":" + text[-2:]
    return datetime.datetime.fromisoformat(text).timestamp()


if __name__ == "__main__":
    if len(sys.argv) > 4:
        phases = json.load(open(sys.argv[3]))["phases"]
        summarise(sys.argv[1], sys.argv[2], sys.stdout, phases, trace_start(sys.argv[4]))
    else:
        summarise(sys.argv[1], sys.argv[2], sys.stdout)
