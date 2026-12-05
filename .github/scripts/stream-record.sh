#!/bin/bash
set -euo pipefail
platforms=${1:-both}
scenario=${2:-stream}
case "$scenario" in
  questions) args=(-AkaiQuestions auto); seconds=38 ;;
  history) args=(-AkaiHistoryPrompts 1); seconds=10 ;;
  *) scenario=stream; args=(-AkaiStream 1); seconds=24 ;;
esac
out="$PWD/recordings"
mkdir -p "$out"
flags=(-project Akai.xcodeproj -scheme Akai -configuration Debug -clonedSourcePackagesDirPath .spm -derivedDataPath .build COMPILER_INDEX_STORE_ENABLE=NO)
if [ "$platforms" != macos ]; then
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
  xcrun simctl boot "$device" || true
  xcrun simctl bootstatus "$device" -b
  xcrun simctl install "$device" .build/Build/Products/Debug-iphonesimulator/Akai.app
  xcrun simctl status_bar "$device" override --time 9:41 --dataNetwork wifi --wifiMode active --wifiBars 3 --cellularMode active --cellularBars 4 --batteryState charged --batteryLevel 100 || true
  xcrun simctl launch "$device" dev.kireyeu.akai -AkaiDemo new
  sleep 25
  record() {
    local name=$1 appearance=$2
    xcrun simctl ui "$device" appearance "$appearance"
    xcrun simctl terminate "$device" dev.kireyeu.akai >/dev/null 2>&1 || true
    xcrun simctl launch "$device" dev.kireyeu.akai -AkaiDemo chat "${args[@]}" -AkaiClaude on -AppleLanguages "(ru)" -AppleLocale ru_RU
    sleep 2
    xcrun simctl io "$device" recordVideo --codec h264 --force "$out/$name.mp4" &
    local rec=$!
    sleep "$seconds"
    kill -INT "$rec"
    wait "$rec" || true
  }
  record "iphone-$scenario" light
  xcrun simctl shutdown "$device" || true
fi
if [ "$platforms" = ios ]; then
  ls -la "$out"
  exit 0
fi
xcodebuild build "${flags[@]}" -destination "generic/platform=macOS" CODE_SIGN_STYLE=Manual "CODE_SIGN_IDENTITY=-" DEVELOPMENT_TEAM= PROVISIONING_PROFILE_SPECIFIER= | xcbeautify --renderer github-actions
app="$PWD/.build/Build/Products/Debug/Akai.app"
"$app/Contents/MacOS/Akai" -AkaiDemo chat "${args[@]}" -AkaiClaude on -AkaiWindow fit -AppleInterfaceStyle Light -AppleLanguages "(ru)" -AppleLocale ru_RU &
pid=$!
sleep 3
screencapture -v -V "$((seconds - 4))" -x "$out/mac-$scenario.mov" &
rec=$!
sleep "$seconds"
kill "$rec" 2>/dev/null || true
kill "$pid" 2>/dev/null || true
ls -la "$out"
