#!/bin/bash
set -euo pipefail

platforms=${1:-both}
out="$PWD/screens"
mkdir -p "$out"
flags=(-project Akai.xcodeproj -scheme Akai -configuration Debug -clonedSourcePackagesDirPath .spm -derivedDataPath .build COMPILER_INDEX_STORE_ENABLE=NO)

if [ "$platforms" != macos ]; then
  xcodebuild build "${flags[@]}" -destination "generic/platform=iOS Simulator" CODE_SIGNING_ALLOWED=NO | xcbeautify --renderer github-actions
  app=.build/Build/Products/Debug-iphonesimulator/Akai.app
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
  echo "Simulator $device"
  xcrun simctl boot "$device" || true
  xcrun simctl bootstatus "$device" -b
  xcrun simctl status_bar "$device" override --time 9:41 --dataNetwork wifi --wifiMode active --wifiBars 3 --cellularMode active --cellularBars 4 --batteryState charged --batteryLevel 100 || true
  xcrun simctl install "$device" "$app"

  shot() {
    local name=$1 appearance=$2 screen=$3
    xcrun simctl ui "$device" appearance "$appearance"
    xcrun simctl terminate "$device" dev.kireyeu.akai >/dev/null 2>&1 || true
    xcrun simctl launch "$device" dev.kireyeu.akai -AkaiDemo "$screen" -AppleLanguages "(ru)" -AppleLocale ru_RU
    sleep 8
    xcrun simctl io "$device" screenshot "$out/$name.png"
  }

  shot iphone-chat light chat
  shot iphone-new light new
  shot iphone-sidebar light sidebar
  shot iphone-chat-dark dark chat
  xcrun simctl shutdown "$device" || true
fi

if [ "$platforms" != ios ]; then
  xcodebuild build "${flags[@]}" -destination "generic/platform=macOS" CODE_SIGN_STYLE=Manual "CODE_SIGN_IDENTITY=-" DEVELOPMENT_TEAM= PROVISIONING_PROFILE_SPECIFIER= | xcbeautify --renderer github-actions
  app="$PWD/.build/Build/Products/Debug/Akai.app"
  containers="$HOME/Library/Containers/dev.kireyeu.akai/Data/Documents"

  macshot() {
    local name=$1 style=$2 screen=$3
    "$app/Contents/MacOS/Akai" -AkaiDemo "$screen" -AkaiSnapshot "$name" -AppleInterfaceStyle "$style" -AppleLanguages "(en)" &
    local pid=$!
    sleep 6
    screencapture -x "$out/$name-screen.png" || true
    for _ in $(seq 1 30); do
      kill -0 "$pid" 2>/dev/null || break
      sleep 1
    done
    kill "$pid" 2>/dev/null || true
    cp "$containers/$name"*.png "$out/" 2>/dev/null || cp "$HOME/Documents/$name"*.png "$out/" 2>/dev/null || echo "::warning::No snapshot for $name"
  }

  macshot mac-chat Light chat
  macshot mac-new Dark new
fi

ls -la "$out"
