import csv
import glob
import json
import os
import sys


def series(path):
    found = {}
    if not os.path.exists(path):
        return found
    with open(path) as handle:
        for row in csv.DictReader(handle):
            key = (row["label"], row["pid"])
            found.setdefault(key, []).append((float(row["t"]), float(row["cpu"]), int(row["rss_kb"])))
    return found


def at(points, moment):
    before = [point for point in points if point[0] <= moment]
    after = [point for point in points if point[0] >= moment]
    if not before or not after:
        return None
    a, b = before[-1], after[0]
    if b[0] == a[0]:
        return a[1]
    return a[1] + (b[1] - a[1]) * (moment - a[0]) / (b[0] - a[0])


def busy(found, label, start, end):
    total = 0.0
    seen = False
    for (name, _), points in found.items():
        if name != label:
            continue
        first, last = at(points, start), at(points, end)
        if first is None or last is None:
            continue
        total += last - first
        seen = True
    return total / (end - start) * 100 if seen else None


def number(value, digits=0):
    if value is None:
        return "–"
    return f"{value:.{digits}f}"


def main(folder):
    out = sys.stdout
    for path in sorted(glob.glob(os.path.join(folder, "*.json"))):
        name = os.path.splitext(os.path.basename(path))[0]
        data = json.load(open(path))
        found = series(os.path.join(folder, name + ".csv"))
        render = "WindowServer" if data.get("platform") == "macos" else "backboardd"
        out.write(f"\n### {name}\n\n")
        out.write(f"messages {data.get('messages')}, images {data.get('images')}, history loaded in {number(data.get('load_seconds'), 1)} s, "
                  f"memory after settle {number(data.get('footprint_mb_settled'))} MB, at the end {number(data.get('footprint_mb_end'))} MB\n\n")
        out.write(f"| phase | app CPU % | main thread % | app CPU % (ps) | {render} CPU % | memory MB | fps | dropped % | hitch ms/s | worst frame ms | scrolled pt |\n")
        out.write("|---|---|---|---|---|---|---|---|---|---|---|\n")
        for phase in data.get("phases", []):
            start, end = phase["start"], phase["end"]
            out.write(f"| {phase['name']} | {number(phase['cpu_percent'])} | {number(phase['main_thread_percent'])} | "
                      f"{number(busy(found, 'app', start, end))} | {number(busy(found, 'render', start, end))} | {number(phase['footprint_mb'])} | "
                      f"{number(phase.get('fps'))} | {number(phase.get('dropped_percent'), 1)} | {number(phase.get('hitch_ms_per_s'))} | "
                      f"{number(phase.get('worst_frame_ms'))} | {number(phase.get('scrolled_points'))} |\n")
        for phase in data.get("phases", []):
            if "keys" in phase:
                out.write(f"\ntyping ({phase['name']}): {phase['keys']} keys, latency p50 {number(phase['key_latency_p50_ms'])} ms, "
                          f"p95 {number(phase['key_latency_p95_ms'])} ms, max {number(phase['key_latency_max_ms'])} ms, "
                          f"insert call {number(phase['key_call_mean_ms'], 1)} ms on average\n")
        out.write(f"\nscroll views: {data.get('scroll_views')}\n")
        out.write(f"\ntext fields: {data.get('text_fields')} {data.get('typing_error') or ''}\n")


if __name__ == "__main__":
    main(sys.argv[1])
