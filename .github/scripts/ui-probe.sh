#!/bin/bash
set -euo pipefail

selection=${1:-all}
iterations=""
if [[ "$selection" == *--x[0-9]* ]]; then
  iterations=${selection##*--x}
  iterations=${iterations%%[!0-9]*}
fi
selection=${selection%%--*}
root="$PWD"
probe="$root/.github/uiprobe"
out="$root/probe"
channel="$root/.probe-channel"
results="$root/.probe.xcresult"
rm -rf "$out" "$channel" "$results"
mkdir -p "$out" "$channel"

available() {
  (cd "$probe/Tests" && ls ./*Probe.swift | sed 's|^\./||; s|\.swift$||' | tr '\n' ' ')
}

only=()
if [ "$selection" != all ]; then
  IFS='+' read -ra parts <<< "$selection"
  for part in "${parts[@]}"; do
    name=${part%%.*}
    method=""
    if [ "$name" != "$part" ]; then
      method=${part#*.}
    fi
    key=$(printf '%s' "$name" | tr -d '_-' | tr '[:upper:]' '[:lower:]')
    match=""
    for file in "$probe"/Tests/*Probe.swift; do
      base=$(basename "$file" .swift)
      short=$(printf '%s' "${base%Probe}" | tr '[:upper:]' '[:lower:]')
      full=$(printf '%s' "$base" | tr '[:upper:]' '[:lower:]')
      if [ "$key" = "$short" ] || [ "$key" = "$full" ]; then
        match=$base
      fi
    done
    if [ -z "$match" ]; then
      echo "::error::No probe class for '$part'. Available: $(available)"
      exit 1
    fi
    only+=("-only-testing:ProbeTests/$match${method:+/$method}")
  done
fi
echo "Selection: ${selection} -> ${only[*]+${only[*]}}"

command -v xcodegen >/dev/null || brew install xcodegen
(cd "$probe" && xcodegen generate --quiet)

flags=(-project Akai.xcodeproj -scheme Akai -configuration Debug -clonedSourcePackagesDirPath .spm -derivedDataPath .build COMPILER_INDEX_STORE_ENABLE=NO ENABLE_DEBUG_DYLIB=NO "OTHER_LDFLAGS=\$(inherited) -Wl,-stack_size,0x100000")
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
xcrun simctl status_bar "$device" override --time 9:41 --dataNetwork wifi --wifiMode active --wifiBars 3 --cellularMode active --cellularBars 4 --batteryState charged --batteryLevel 100 || true
xcrun simctl ui "$device" appearance light
xcrun simctl launch "$device" dev.kireyeu.akai -AkaiDemo new
sleep 15
xcrun simctl terminate "$device" dev.kireyeu.akai || true

xcodebuild build-for-testing -project "$probe/UIProbe.xcodeproj" -scheme UIProbe -destination "platform=iOS Simulator,id=$device" -derivedDataPath "$root/.build-probe" COMPILER_INDEX_STORE_ENABLE=NO | xcbeautify --renderer github-actions

serve() {
  local recorder=""
  stop_recording() {
    if [ -n "$recorder" ] && kill -0 "$recorder" 2>/dev/null; then
      kill -INT "$recorder" || true
      wait "$recorder" || true
    fi
    recorder=""
  }
  while [ ! -e "$channel/quit" ]; do
    for request in "$channel"/*.req; do
      [ -e "$request" ] || continue
      command="" argument=""
      read -r command argument < "$request" || true
      argument=${argument//../}
      echo "host: $command $argument"
      case "$command" in
        appearance)
          xcrun simctl ui "$device" appearance "$argument" || true
          sleep 1
          ;;
        record)
          stop_recording
          mkdir -p "$(dirname "$out/$argument")"
          : > "$channel/record.log"
          xcrun simctl io "$device" recordVideo --codec h264 --force "$out/$argument.mp4" > "$channel/record.log" 2>&1 &
          recorder=$!
          for _ in $(seq 1 40); do
            if grep -q "Recording started" "$channel/record.log"; then
              break
            fi
            sleep 0.1
          done
          ;;
        stop)
          stop_recording
          ;;
        shot)
          mkdir -p "$(dirname "$out/$argument")"
          xcrun simctl io "$device" screenshot "$out/$argument.png" >/dev/null 2>&1 || true
          ;;
        scrolllog)
          mkdir -p "$(dirname "$out/$argument")"
          app_data=$(xcrun simctl get_app_container "$device" dev.kireyeu.akai data 2>/dev/null || true)
          cp "$app_data/Documents/probe-scroll.txt" "$out/$argument.txt" 2>/dev/null || : > "$out/$argument.txt"
          ;;
        sample)
          mkdir -p "$(dirname "$out/$argument")"
          app_pid=$(pgrep -f '/Akai\.app/Akai( |$)' | head -1 || true)
          if [ -n "$app_pid" ]; then
            ps -o pid=,%cpu=,state= -p "$app_pid" > "$out/$argument.txt" 2>&1 || true
            sample "$app_pid" 3 -mayDie -file "$out/$argument-stack.txt" >> "$out/$argument.txt" 2>&1 || true
          else
            echo "no app process" > "$out/$argument.txt"
          fi
          ;;
      esac
      mv "$request" "${request%.req}.done"
    done
    sleep 0.1
  done
  stop_recording
}
serve &
server=$!

fake_port=$(python3 -c 'import socket; s = socket.socket(); s.bind(("127.0.0.1", 0)); print(s.getsockname()[1]); s.close()')
fake_url="http://127.0.0.1:$fake_port"
python3 "$root/.github/e2e/fake_hub.py" --port "$fake_port" > "$out/fake-hub.log" 2>&1 &
fake=$!
stop_fake() {
  if [ -n "${fake:-}" ] && kill -0 "$fake" 2>/dev/null; then
    kill "$fake" 2>/dev/null || true
    wait "$fake" 2>/dev/null || true
  fi
  fake=""
}
trap stop_fake EXIT
for _ in $(seq 1 50); do
  curl -sf "$fake_url/health" >/dev/null && break
  sleep 0.2
done
if curl -sf "$fake_url/health" >/dev/null; then
  echo "Fake hub: $fake_url"
else
  echo "::warning::Fake hub did not start on $fake_url"
  cat "$out/fake-hub.log" || true
fi

runner_ip=$(curl -s --max-time 10 https://api.ipify.org || true)
set +e
TEST_RUNNER_PROBE_CHANNEL="$channel" TEST_RUNNER_PROBE_OUT="$out" TEST_RUNNER_PROBE_HUB="$fake_url" \
TEST_RUNNER_PROBE_REAL_KEY="${AKAI_E2E_KEY:-}" TEST_RUNNER_PROBE_REAL_SERVER="${AKAI_E2E_SERVER:-}" TEST_RUNNER_PROBE_RUNNER_IP="$runner_ip" \
xcodebuild test-without-building \
  -project "$probe/UIProbe.xcodeproj" -scheme UIProbe \
  -destination "platform=iOS Simulator,id=$device" \
  -derivedDataPath "$root/.build-probe" \
  -resultBundlePath "$results" \
  -parallel-testing-enabled NO \
  -test-timeouts-enabled YES -default-test-execution-time-allowance 480 \
  ${iterations:+-test-iterations "$iterations"} \
  ${only[@]+"${only[@]}"} 2>&1 | tee "$out/test.log" | xcbeautify --renderer github-actions
status=${PIPESTATUS[0]}
set -e

touch "$channel/quit"
wait "$server" || true
stop_fake
container=$(xcrun simctl get_app_container "$device" dev.kireyeu.akai data 2>/dev/null || true)
if [ -n "$container" ] && ls "$container"/Documents/probe-browser-*.txt >/dev/null 2>&1; then
  mkdir -p "$out/BrowserProbe"
  cp "$container"/Documents/probe-browser-*.txt "$out/BrowserProbe/" || true
fi
if [ -n "$container" ] && [ -e "$container/Documents/probe-scroll.txt" ]; then
  mkdir -p "$out/ScrollProbe"
  cp "$container/Documents/probe-scroll.txt" "$out/ScrollProbe/" || true
fi

mkdir -p "$out/crashes"
find "$HOME/Library/Logs/DiagnosticReports" -name 'Akai*.ips' -exec cp {} "$out/crashes/" \; 2>/dev/null || true

if [ -d "$results" ]; then
  xcrun xcresulttool get test-results tests --path "$results" > "$out/tests.json" 2>/dev/null || true
  xcrun xcresulttool get test-results summary --path "$results" > "$out/summary.json" 2>/dev/null || true
  if [ -z "$(find "$out" -name '*.png' -print -quit)" ]; then
    xcrun xcresulttool export attachments --path "$results" --output-path "$out/attachments" || true
  fi
fi

find "$out" -type f | sort | sed "s|^$out/||"
exit "$status"
