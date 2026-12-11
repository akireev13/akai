#!/bin/bash
set -euo pipefail

platform=${1:-macos}
runs=${PERF_RUNS:-2}
root="$PWD"
out="$root/perf"
assets="$root/.perf-assets"
rm -rf "$out" "$assets"
mkdir -p "$out"

python3 -m venv "$root/.perf-venv"
"$root/.perf-venv/bin/pip" -q install pillow
"$root/.perf-venv/bin/python" -I "$root/.github/perf/assets.py" "$assets" > "$out/assets.txt"

fake_port=$(python3 -c 'import socket; s = socket.socket(); s.bind(("127.0.0.1", 0)); print(s.getsockname()[1]); s.close()')
fake_url="http://127.0.0.1:$fake_port"
python3 "$root/.github/e2e/fake_hub.py" --port "$fake_port" --scenario perf --assets "$assets" > "$out/fake-hub.log" 2>&1 &
fake=$!
sampler=""
pid=""
cleanup() {
  touch "$out/.stop"
  [ -n "$sampler" ] && wait "$sampler" 2>/dev/null || true
  [ -n "$pid" ] && kill "$pid" 2>/dev/null || true
  kill "$fake" 2>/dev/null || true
}
trap cleanup EXIT
for _ in $(seq 1 50); do
  curl -sf "$fake_url/health" >/dev/null && break
  sleep 0.2
done
curl -sf "$fake_url/health" >/dev/null

flags=(-project Akai.xcodeproj -scheme Akai -configuration Debug -clonedSourcePackagesDirPath .spm -derivedDataPath .build COMPILER_INDEX_STORE_ENABLE=NO
  SWIFT_OPTIMIZATION_LEVEL=-O SWIFT_COMPILATION_MODE=wholemodule GCC_OPTIMIZATION_LEVEL=s)
arguments=(-AkaiHubURL "$fake_url" -AkaiHubKey perf -AkaiOpenChat ses_perf -AkaiPerfQuit YES -AppleLanguages "(ru)" -AppleLocale ru_RU)

if [ "$platform" = macos ]; then
  xcodebuild build "${flags[@]}" -destination "generic/platform=macOS" CODE_SIGN_STYLE=Manual "CODE_SIGN_IDENTITY=-" DEVELOPMENT_TEAM= PROVISIONING_PROFILE_SPECIFIER= CODE_SIGN_ENTITLEMENTS=.github/e2e/Akai-e2e.entitlements | xcbeautify --renderer github-actions
  app="$root/.build/Build/Products/Debug/Akai.app"
  docs="$HOME/Library/Containers/dev.kireyeu.akai/Data/Documents"
  patterns=("app=Akai.app/Contents/MacOS/Akai" "render=/WindowServer")
  system_profiler SPDisplaysDataType SPHardwareDataType > "$out/machine.txt" 2>&1 || true
else
  xcodebuild build "${flags[@]}" -destination "generic/platform=iOS Simulator" CODE_SIGNING_ALLOWED=NO | xcbeautify --renderer github-actions
  device=$(xcrun simctl list devices available --json | python3 -c '
import json, sys
devices = json.load(sys.stdin)["devices"]
fallback = ""
for runtime in sorted(devices, reverse=True):
    if "iOS" not in runtime:
        continue
    for item in devices[runtime]:
        if item["name"] == "iPhone 17 Pro":
            print(item["udid"])
            sys.exit()
        if not fallback and item["name"].startswith("iPhone"):
            fallback = item["udid"]
print(fallback)
')
  echo "Simulator: $device"
  xcrun simctl boot "$device" || true
  xcrun simctl bootstatus "$device" -b
  xcrun simctl install "$device" .build/Build/Products/Debug-iphonesimulator/Akai.app
  xcrun simctl ui "$device" appearance light
  docs="$(xcrun simctl get_app_container "$device" dev.kireyeu.akai data)/Documents"
  patterns=("app=Akai.app/Akai" "render=backboardd")
fi

phase() {
  cut -d' ' -f1 "$docs/perf-phase.txt" 2>/dev/null || true
}

wait_phase() {
  local want=$1 limit=${2:-300}
  for _ in $(seq 1 $((limit * 5))); do
    [ "$(phase)" = "$want" ] && return 0
    kill -0 "$pid" 2>/dev/null || return 1
    sleep 0.2
  done
  return 1
}

shot() {
  if [ "$platform" = macos ]; then
    local window
    window=$(cat "$docs/perf.window" 2>/dev/null || true)
    if [ -n "$window" ]; then
      screencapture -x -o -l"$window" "$out/$1.png" || screencapture -x "$out/$1.png" || true
    else
      screencapture -x "$out/$1.png" || true
    fi
  else
    xcrun simctl io "$device" screenshot "$out/$1.png" >/dev/null 2>&1 || true
  fi
}

recorder=""

profile() {
  local name=$1 seconds=$2
  sudo xctrace record --template "Time Profiler" --attach "$pid" --time-limit "${seconds}s" --output "$out/$name.trace" --no-prompt > "$out/$name-xctrace.log" 2>&1 &
  recorder=$!
}

summarise() {
  local name=$1 phases=$2
  [ -n "$recorder" ] || return 0
  for _ in $(seq 1 90); do
    ps -p "$recorder" >/dev/null 2>&1 || break
    sleep 1
  done
  if ps -p "$recorder" >/dev/null 2>&1; then
    echo "::warning::xctrace still running 90 s after the run; stopping it"
    sudo pkill -INT -x xctrace || true
    for _ in $(seq 1 90); do
      ps -p "$recorder" >/dev/null 2>&1 || break
      sleep 1
    done
    sudo pkill -KILL -x xctrace || true
  fi
  wait "$recorder" || true
  recorder=""
  [ -d "$out/$name.trace" ] || return 0
  sudo chown -R "$(id -u)" "$out/$name.trace" || true
  xctrace export --input "$out/$name.trace" --toc --output "$out/$name-toc.xml" >> "$out/$name-xctrace.log" 2>&1 || true
  xctrace export --input "$out/$name.trace" --xpath '/trace-toc/run[@number="1"]/data/table[@schema="time-profile"]' --output "$out/$name.xml" >> "$out/$name-xctrace.log" 2>&1 || true
  if [ -s "$out/$name.xml" ] && [ -s "$phases" ]; then
    python3 "$root/.github/perf/traces.py" "$out/$name.xml" "$name" "$phases" "$out/$name-toc.xml" > "$out/$name-profile.txt" || true
  fi
  rm -rf "$out/$name.trace" "$out/$name.xml"
}

launch() {
  local name=$1
  if [ "$platform" = macos ]; then
    "$app/Contents/MacOS/Akai" "${arguments[@]}" -AkaiPerf "$name" > "$out/$name-app.log" 2>&1 &
    pid=$!
  else
    xcrun simctl terminate "$device" dev.kireyeu.akai >/dev/null 2>&1 || true
    pid=$(xcrun simctl launch "$device" dev.kireyeu.akai "${arguments[@]}" -AkaiPerf "$name" | awk '{print $NF}')
  fi
  echo "$name: pid $pid"
}

measure() {
  local name=$1 profiled=${2:-no}
  rm -f "$docs"/perf-*.json "$docs/perf-phase.txt" "$docs/perf.window" "$out/.stop"
  python3 "$root/.github/perf/sample.py" "$out/$name.csv" "$out/.stop" "${patterns[@]}" &
  sampler=$!
  launch "$name"
  if wait_phase settle 240; then
    sleep 16
    shot "$name-chat"
  else
    echo "::warning::$name never reached settle"
  fi
  if [ "$profiled" = yes ]; then
    wait_phase idle 120 && profile "$name" 110
  else
    wait_phase after-scroll 240 && sleep 4 && shot "$name-mid"
    wait_phase scroll-after-reload 240 && sleep 12 && shot "$name-after-reload"
  fi
  for _ in $(seq 1 600); do
    kill -0 "$pid" 2>/dev/null || break
    [ "$(phase)" = done ] && sleep 2 && break
    sleep 0.5
  done
  kill "$pid" 2>/dev/null || true
  touch "$out/.stop"
  wait "$sampler" || true
  sampler=""
  cp "$docs/perf-$name.json" "$out/$platform-$name.json" 2>/dev/null || echo "::warning::$name wrote no results"
  summarise "$name" "$out/$platform-$name.json"
  [ -f "$out/$name.csv" ] && mv "$out/$name.csv" "$out/$platform-$name.csv"
  sleep 3
}

for run in $(seq 1 "$runs"); do
  measure "run$run"
done
measure profile yes

python3 "$root/.github/perf/report.py" "$out" > "$out/summary.md"
cat "$out/summary.md"
{
  echo "## $platform"
  cat "$out/summary.md"
} >> "${GITHUB_STEP_SUMMARY:-/dev/null}"
for file in "$out"/*-profile.txt; do
  [ -e "$file" ] || continue
  echo "::group::$(basename "$file")"
  head -150 "$file"
  echo "::endgroup::"
done
ls -la "$out"
