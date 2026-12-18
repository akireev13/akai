#!/bin/bash
set -euo pipefail

root="$PWD"
out="$root/macprobe"
rm -rf "$out"
mkdir -p "$out"

python3 -m venv "$root/.macprobe-venv"
"$root/.macprobe-venv/bin/pip" -q install pillow

flags=(-project Akai.xcodeproj -scheme Akai -configuration Debug -clonedSourcePackagesDirPath .spm -derivedDataPath .build COMPILER_INDEX_STORE_ENABLE=NO)
xcodebuild build "${flags[@]}" -destination "generic/platform=macOS" CODE_SIGN_STYLE=Manual "CODE_SIGN_IDENTITY=-" DEVELOPMENT_TEAM= PROVISIONING_PROFILE_SPECIFIER= CODE_SIGN_ENTITLEMENTS=.github/e2e/Akai-e2e.entitlements | xcbeautify --renderer github-actions
app="$root/.build/Build/Products/Debug/Akai.app"

fake_port=$(python3 -c 'import socket; s = socket.socket(); s.bind(("127.0.0.1", 0)); print(s.getsockname()[1]); s.close()')
hub="http://127.0.0.1:$fake_port"
FAKE_LONG_SECONDS=${FAKE_LONG_SECONDS:-50} python3 "$root/.github/e2e/fake_hub.py" --port "$fake_port" --scenario scroll > "$out/fake-hub.log" 2>&1 &
fake=$!
cleanup() {
  pkill -f "$app/Contents/MacOS/Akai" 2>/dev/null || true
  kill "$fake" 2>/dev/null || true
}
trap cleanup EXIT
for _ in $(seq 1 50); do
  curl -sf "$hub/health" >/dev/null && break
  sleep 0.2
done
curl -sf "$hub/health" >/dev/null

system_profiler SPDisplaysDataType > "$out/display.txt" 2>&1 || true

case "${GITHUB_REF_NAME:-}" in
  check/macprobe-stream-*)
    export MAC_PROBE_ONLY=${MAC_PROBE_ONLY:-stream}
    export MAC_PROBE_REPEAT=${MAC_PROBE_REPEAT:-3}
    ;;
  check/macprobe-quiet-*)
    export MAC_PROBE_ONLY=${MAC_PROBE_ONLY:-quiet}
    export MAC_PROBE_REPEAT=${MAC_PROBE_REPEAT:-3}
    ;;
  check/macprobe-combo-*)
    export MAC_PROBE_ONLY=${MAC_PROBE_ONLY:-combo}
    export MAC_PROBE_REPEAT=${MAC_PROBE_REPEAT:-3}
    ;;
  check/macprobe-composer-*)
    export MAC_PROBE_ONLY=${MAC_PROBE_ONLY:-composer}
    ;;
esac
case "${GITHUB_REF_NAME:-}" in
  *-nomomentum*) export MAC_PROBE_GESTURE=${MAC_PROBE_GESTURE:-nomomentum} ;;
  *-wheel*) export MAC_PROBE_GESTURE=${MAC_PROBE_GESTURE:-wheel} ;;
esac
case "${GITHUB_REF_NAME:-}" in
  check/macprobe-combo-all-*)
    export MAC_PROBE_LAST=${MAC_PROBE_LAST:-8}
    export MAC_PROBE_WHEEL_REPEAT=${MAC_PROBE_WHEEL_REPEAT:-2}
    ;;
esac
case "${GITHUB_REF_NAME:-}" in
  *-nothoughts*) export MAC_PROBE_THOUGHTS=${MAC_PROBE_THOUGHTS:-no} ;;
esac

probe_script="$root/.github/e2e/mac_probe.py"
case "${GITHUB_REF_NAME:-}" in
  check/macprobe-groups-*) probe_script="$root/.github/e2e/mac_groups.py" ;;
  check/macprobe-select-*) probe_script="$root/.github/e2e/mac_select.py" ;;
  check/macprobe-chat-*) probe_script="$root/.github/e2e/mac_chat.py" ;;
esac

status=0
"$root/.macprobe-venv/bin/python" "$probe_script" --app "$app" --hub "$hub" --out "$out" || status=$?

if [ -f "$out/summary.md" ]; then
  cat "$out/summary.md" >> "${GITHUB_STEP_SUMMARY:-/dev/null}"
else
  echo "## Mac probe: no report" >> "${GITHUB_STEP_SUMMARY:-/dev/null}"
  status=1
fi
ls -la "$out"
exit $status
