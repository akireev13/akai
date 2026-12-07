import subprocess
import sys
import time


def seconds(text):
    days = 0
    if "-" in text:
        day, text = text.split("-", 1)
        days = int(day)
    parts = [float(part) for part in text.split(":")]
    total = 0.0
    for part in parts:
        total = total * 60 + part
    return days * 86400 + total


def main(path, stop, *patterns):
    with open(path, "w") as out:
        out.write("t,pid,cpu,rss_kb,label\n")
        while True:
            try:
                with open(stop):
                    return
            except OSError:
                pass
            now = time.time()
            listing = subprocess.run(["ps", "-axo", "pid=,time=,rss=,command="], capture_output=True, text=True).stdout
            for line in listing.splitlines():
                fields = line.split(None, 3)
                if len(fields) < 4:
                    continue
                for pattern in patterns:
                    label, _, needle = pattern.partition("=")
                    if needle in fields[3]:
                        out.write(f"{now:.3f},{fields[0]},{seconds(fields[1]):.3f},{fields[2]},{label}\n")
                        break
            out.flush()
            time.sleep(0.5)


if __name__ == "__main__":
    main(*sys.argv[1:])
