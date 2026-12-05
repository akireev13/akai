#!/bin/bash
set -euo pipefail

out="$PWD/language"
mkdir -p "$out"
flags=(-project Akai.xcodeproj -scheme Akai -configuration Debug -clonedSourcePackagesDirPath .spm -derivedDataPath .build COMPILER_INDEX_STORE_ENABLE=NO)
bundle=dev.kireyeu.akai

xcodebuild build "${flags[@]}" -destination "generic/platform=iOS Simulator" CODE_SIGNING_ALLOWED=NO | xcbeautify --renderer github-actions
ios_app=.build/Build/Products/Debug-iphonesimulator/Akai.app
find "$ios_app" -maxdepth 2 -path '*.lproj*' | sort | sed 's/^/ios resource: /'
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
xcrun simctl install "$device" "$ios_app"
xcrun simctl status_bar "$device" override --time 9:41 --dataNetwork wifi --wifiMode active --wifiBars 3 --cellularMode active --cellularBars 4 --batteryState charged --batteryLevel 100 || true
xcrun simctl ui "$device" appearance light
xcrun simctl launch "$device" $bundle -AkaiDemo new
sleep 25

container=$(xcrun simctl get_app_container "$device" $bundle data)
report="$container/Documents/language-report.txt"
mkdir -p "$out/logs"

count() {
  local file
  for file in "$@"; do
    if [ -f "$file" ]; then
      awk -v key="== $kind" 'index($0, key) == 1 { n++ } END { print n + 0 }' "$file"
      return
    fi
  done
  echo 0
}

waitfor() {
  local before=$1
  shift
  for _ in $(seq 1 80); do
    [ "$(count "$@")" -gt "$before" ] && return 0
    sleep 0.5
  done
  echo "::warning::no '$kind' event"
}

live() {
  local name=$1 screen=$2 system=$3 region=$4 target=$5
  xcrun simctl terminate "$device" $bundle >/dev/null 2>&1 || true
  kind=start; local starts; starts=$(count "$report")
  kind=select; local selects; selects=$(count "$report")
  xcrun simctl launch --stdout="$out/logs/$name.log" --stderr="$out/logs/$name.log" "$device" $bundle -AkaiDemo "$screen" -AkaiClaude on -AppleLanguages "($system)" -AppleLocale "$region" \
    -AkaiLanguage system -AkaiLanguageSwitch "$target" -AkaiLanguageSwitchAfter 14 -AkaiLanguageReport YES
  kind=start; waitfor "$starts" "$report"
  sleep 6
  xcrun simctl io "$device" screenshot "$out/iphone-$name-before.png"
  kind=select; waitfor "$selects" "$report"
  sleep 3
  xcrun simctl io "$device" screenshot "$out/iphone-$name-after.png"
}

live chat chat ru ru_RU english
live sidebar sidebar ru ru_RU english
live new new ru ru_RU english
live voice voice-speaking ru ru_RU english
live voice-muted voice-muted ru ru_RU english
live settings settings ru ru_RU english
live chat-en chat en en_US russian
live settings-en settings en en_US russian
live sidebar-en sidebar en en_US russian

for forced in russian english; do
  xcrun simctl terminate "$device" $bundle >/dev/null 2>&1 || true
  rm -f "$container/Documents/speech-voice-report.txt"
  system=en
  [ "$forced" = english ] && system=ru
  xcrun simctl launch "$device" $bundle -AkaiDemo settings -AkaiClaude on -AppleLanguages "($system)" -AkaiLanguage "$forced" -AkaiLanguageReport YES
  sleep 10
  cp "$container/Documents/speech-voice-report.txt" "$out/ios-speech-$forced.txt" || echo "::warning::no speech report for $forced"
  grep -E 'ui language|sample' "$out/ios-speech-$forced.txt" | head -4 || true
done

xcrun simctl terminate "$device" $bundle >/dev/null 2>&1 || true
xcrun simctl launch "$device" $bundle -AkaiDemo sidebar -AkaiClaude on -AppleLanguages "(en)" -AppleLocale en_US -AkaiLanguageReport YES
sleep 8
xcrun simctl io "$device" screenshot "$out/iphone-relaunch-keeps-russian.png"

cp "$report" "$out/ios-report.txt" 2>/dev/null || echo "::warning::no iOS report"
plutil -convert json -o - "$container/Library/Preferences/$bundle.plist" 2>/dev/null | python3 -c 'import json,sys; d=json.load(sys.stdin); print({k: d.get(k) for k in ("appLanguage", "appLanguageWritten", "AppleLanguages")})' || true
xcrun simctl shutdown "$device" || true

xcodebuild build "${flags[@]}" -destination "generic/platform=macOS" CODE_SIGN_STYLE=Manual "CODE_SIGN_IDENTITY=-" DEVELOPMENT_TEAM= PROVISIONING_PROFILE_SPECIFIER= | xcbeautify --renderer github-actions
app="$PWD/.build/Build/Products/Debug/Akai.app"
find "$app/Contents/Resources" -maxdepth 2 -path '*.lproj*' | sort | sed 's/^/mac resource: /'
containers="$HOME/Library/Containers/$bundle/Data/Documents"

mreports=("$containers/language-report.txt" "$HOME/Documents/language-report.txt")

maclive() {
  local name=$1 screen=$2 system=$3 region=$4 target=$5
  rm -f "$containers/$name.window" "$HOME/Documents/$name.window"
  kind=select; local selects; selects=$(count "${mreports[@]}")
  "$app/Contents/MacOS/Akai" -AkaiDemo "$screen" -AkaiSnapshot "$name" -AkaiClaude on -AkaiWindow fit -AppleInterfaceStyle Light \
    -AppleLanguages "($system)" -AppleLocale "$region" -AkaiLanguage system -AkaiLanguageSwitch "$target" -AkaiLanguageSwitchAfter 14 -AkaiLanguageReport YES > "$out/logs/$name.log" 2>&1 &
  local pid=$!
  local wid=""
  for _ in $(seq 1 30); do
    sleep 1
    wid=$(cat "$containers/$name.window" 2>/dev/null || cat "$HOME/Documents/$name.window" 2>/dev/null || true)
    [ -n "$wid" ] && break
  done
  sleep 1
  if [ -n "$wid" ]; then
    screencapture -x -o -l"$wid" "$out/$name-before.png" || true
  else
    echo "::warning::No window for $name"
  fi
  kind=select; waitfor "$selects" "${mreports[@]}"
  sleep 3
  if [ -n "$wid" ]; then
    screencapture -x -o -l"$wid" "$out/$name-after.png" || true
  fi
  screencapture -x "$out/$name-screen-after.png" || true
  kill "$pid" 2>/dev/null || true
  sleep 1
}

maclive mac-chat chat ru ru_RU english
maclive mac-new new ru ru_RU english
maclive mac-voice voice-speaking ru ru_RU english
maclive mac-settings settings ru ru_RU english
maclive mac-chat-en chat en en_US russian
maclive mac-settings-en settings en en_US russian

cp "$containers/language-report.txt" "$out/mac-report.txt" 2>/dev/null || cp "$HOME/Documents/language-report.txt" "$out/mac-report.txt" 2>/dev/null || echo "::warning::no Mac report"
ls -la "$out"
