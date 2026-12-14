#!/bin/bash
set -euo pipefail

platforms=${1:-both}
out="$PWD/screens"
mkdir -p "$out"
flags=(-project Akai.xcodeproj -scheme Akai -configuration Debug -clonedSourcePackagesDirPath .spm -derivedDataPath .build COMPILER_INDEX_STORE_ENABLE=NO)
fake_port=$(python3 -c 'import socket; s = socket.socket(); s.bind(("127.0.0.1", 0)); print(s.getsockname()[1]); s.close()')
hub="http://127.0.0.1:$fake_port"
fake=""

fake_stop() {
  if [ -n "$fake" ] && kill -0 "$fake" 2>/dev/null; then
    kill "$fake" 2>/dev/null || true
    wait "$fake" 2>/dev/null || true
  fi
  fake=""
}

fake_start() {
  fake_stop
  python3 "$PWD/.github/e2e/fake_hub.py" --port "$fake_port" --scenario "$1" --join >> "$out/fake-hub.log" 2>&1 &
  fake=$!
  for _ in $(seq 1 50); do
    curl -sf "$hub/health" >/dev/null && return 0
    sleep 0.2
  done
  echo "::warning::Fake hub did not start on $hub"
}

trap fake_stop EXIT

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

  shot() {
    local name=$1 appearance=$2 screen=$3 claude=$4
    xcrun simctl ui "$device" appearance "$appearance"
    xcrun simctl terminate "$device" dev.kireyeu.akai >/dev/null 2>&1 || true
    xcrun simctl launch "$device" dev.kireyeu.akai -AkaiDemo "$screen" -AkaiClaude "$claude" -AppleLanguages "(ru)" -AppleLocale ru_RU
    sleep 8
    xcrun simctl io "$device" screenshot "$out/$name.png"
    for _ in 1 2 3 4; do
      [ "$(stat -f%z "$out/$name.png")" -gt 80000 ] && break
      sleep 6
      xcrun simctl io "$device" screenshot "$out/$name.png"
    done
  }

  shot iphone-chat light chat on
  shot iphone-new light new on
  shot iphone-sidebar light sidebar on
  shot iphone-chat-dark dark chat on
  shot iphone-sidebar-dark dark sidebar on
  shot iphone-new-dark dark new on
  shot iphone-new-banner light new off
  shot iphone-voice-listening light voice-listening on
  shot iphone-voice-listening-dark dark voice-listening on
  shot iphone-voice-thinking light voice-thinking on
  shot iphone-voice-thinking-dark dark voice-thinking on
  shot iphone-voice-speaking light voice-speaking on
  shot iphone-voice-speaking-dark dark voice-speaking on
  shot iphone-voice-connecting light voice-connecting on
  shot iphone-voice-muted-dark dark voice-muted on
  shot iphone-settings light settings-top on
  shot iphone-settings-dark dark settings-top on
  shot iphone-settings-voice light settings on
  shot iphone-settings-voice-dark dark settings on
  shot iphone-markdown light markdown on
  shot iphone-markdown-top light markdown-top on
  shot iphone-markdown-dark dark markdown on
  shot iphone-connections light connections on
  shot iphone-connections-dark dark connections on
  shot iphone-approval light approval on
  shot iphone-approval-dark dark approval on
  shot iphone-approval-mac light approval-mac on
  shot iphone-approval-mac-dark dark approval-mac on
  shot iphone-limits light limits on
  shot iphone-limits-dark dark limits on
  shot iphone-limits-weekly light limits-weekly on
  shot iphone-limit-card light limit-card on
  shot iphone-limit-card-dark dark limit-card on
  shot iphone-limit-card-weekly light limit-card-weekly on
  browsershot() {
    local name=$1 appearance=$2 url=$3
    xcrun simctl ui "$device" appearance "$appearance"
    xcrun simctl terminate "$device" dev.kireyeu.akai >/dev/null 2>&1 || true
    xcrun simctl launch "$device" dev.kireyeu.akai -AkaiDemo chat -AkaiClaude on -AppleLanguages "(ru)" -AppleLocale ru_RU -AkaiBrowse "$url"
    sleep 18
    xcrun simctl io "$device" screenshot "$out/$name.png"
  }

  browsershot iphone-browser light https://claude.ai/login
  browsershot iphone-browser-dark dark https://claude.ai/login
  cp "$(xcrun simctl get_app_container "$device" dev.kireyeu.akai data)/Documents/speech-voice-report.txt" "$out/ios-speech-voice-report.txt" || echo "::warning::No iOS speech voice report"
  for language in english russian; do
    xcrun simctl terminate "$device" dev.kireyeu.akai >/dev/null 2>&1 || true
    xcrun simctl launch "$device" dev.kireyeu.akai -AkaiDemo settings -AkaiClaude on -AppleLanguages "(ru)" -AppleLocale ru_RU -AkaiLanguage "$language"
    sleep 8
    cp "$(xcrun simctl get_app_container "$device" dev.kireyeu.akai data)/Documents/speech-voice-report.txt" "$out/ios-speech-voice-report-$language.txt" || echo "::warning::No iOS speech voice report for $language"
  done

  runshot() {
    local name=$1 appearance=$2 chat=$3
    shift 3
    fake_start "${scenario:-shots}"
    xcrun simctl ui "$device" appearance "$appearance"
    xcrun simctl terminate "$device" dev.kireyeu.akai >/dev/null 2>&1 || true
    xcrun simctl launch "$device" dev.kireyeu.akai -AkaiHubURL "$hub" -AkaiHubKey screens -AkaiOpenChat "$chat" -AppleLanguages "(ru)" -AppleLocale ru_RU "$@"
    sleep 10
    xcrun simctl io "$device" screenshot "$out/$name.png"
    for _ in 1 2 3 4; do
      [ "$(stat -f%z "$out/$name.png")" -gt 80000 ] && break
      sleep 6
      xcrun simctl io "$device" screenshot "$out/$name.png"
    done
  }

  runshot iphone-runs light ses_work
  runshot iphone-runs-dark dark ses_work
  runshot iphone-runs-sidebar light ses_work -AkaiShowSidebar 1
  runshot iphone-runs-sidebar-dark dark ses_work -AkaiShowSidebar 1
  runshot iphone-runs-ask light ses_ask
  scenario=background runshot iphone-background light ses_build
  scenario=background runshot iphone-background-dark dark ses_build
  scenario=background runshot iphone-background-sidebar light ses_build -AkaiShowSidebar 1
  scenario=background runshot iphone-background-sidebar-dark dark ses_build -AkaiShowSidebar 1
  scenario=background runshot iphone-background-wake light ses_export
  scenario=background runshot iphone-background-wake-dark dark ses_export

  projectshot() {
    local name=$1 appearance=$2
    shift 2
    fake_start projects-shots
    xcrun simctl ui "$device" appearance "$appearance"
    xcrun simctl terminate "$device" dev.kireyeu.akai >/dev/null 2>&1 || true
    xcrun simctl launch "$device" dev.kireyeu.akai -AkaiHubURL "$hub" -AkaiHubKey screens -AppleLanguages "(ru)" -AppleLocale ru_RU "$@"
    sleep 10
    xcrun simctl io "$device" screenshot "$out/$name.png"
    for _ in 1 2 3 4; do
      [ "$(stat -f%z "$out/$name.png")" -gt 80000 ] && break
      sleep 6
      xcrun simctl io "$device" screenshot "$out/$name.png"
    done
  }

  projectshot iphone-projects-sidebar light -AkaiOpenChat ses_prices -AkaiShowSidebar 1 -sidebar.openProjects prj_shop0000000000000000000
  projectshot iphone-projects-sidebar-dark dark -AkaiOpenChat ses_prices -AkaiShowSidebar 1 -sidebar.openProjects prj_shop0000000000000000000
  projectshot iphone-project light -AkaiOpenProject prj_shop0000000000000000000
  projectshot iphone-project-dark dark -AkaiOpenProject prj_shop0000000000000000000
  projectshot iphone-project-chat light -AkaiOpenChat ses_prices
  projectshot iphone-project-chat-dark dark -AkaiOpenChat ses_prices
  build_collapsed=grp_kvm,grp_molokovo,grp_shakhovskaya,grp_tax
  projectshot iphone-project-groups light -AkaiOpenProject prj_build000000000000000000 -project.collapsed.prj_build000000000000000000 "$build_collapsed"
  projectshot iphone-project-groups-dark dark -AkaiOpenProject prj_build000000000000000000 -project.collapsed.prj_build000000000000000000 "$build_collapsed"
  projectshot iphone-project-groups-sidebar light -AkaiOpenProject prj_build000000000000000000 -AkaiShowSidebar 1 -sidebar.openProjects prj_build000000000000000000
  projectshot iphone-project-groups-sidebar-dark dark -AkaiOpenProject prj_build000000000000000000 -AkaiShowSidebar 1 -sidebar.openProjects prj_build000000000000000000
  fake_stop
  xcrun simctl terminate "$device" dev.kireyeu.akai >/dev/null 2>&1 || true
  xcrun simctl shutdown "$device" || true
fi

if [ "$platforms" = ios ]; then
  ls -la "$out"
  exit 0
fi

xcodebuild build "${flags[@]}" -destination "generic/platform=macOS" CODE_SIGN_STYLE=Manual "CODE_SIGN_IDENTITY=-" DEVELOPMENT_TEAM= PROVISIONING_PROFILE_SPECIFIER= | xcbeautify --renderer github-actions
app="$PWD/.build/Build/Products/Debug/Akai.app"
containers="$HOME/Library/Containers/dev.kireyeu.akai/Data/Documents"
plutil -extract CFBundleName raw "$app/Contents/Info.plist" | sed 's/^/CFBundleName: /'
plutil -extract CFBundleDisplayName raw "$app/Contents/Info.plist" | sed 's/^/CFBundleDisplayName: /'
for lang in en ru; do
  find "$app/Contents/Resources" -path "*$lang.lproj/InfoPlist.strings" -exec plutil -convert json -o - {} \; | sed "s/^/$lang InfoPlist.strings: /"
done

macshot() {
  local name=$1 screen=$2 size=$3 style=${4:-Light} claude=${5:-off}
  rm -f "$containers/$name.window" "$HOME/Documents/$name.window" "$containers/$name.info" "$HOME/Documents/$name.info"
  "$app/Contents/MacOS/Akai" -AkaiDemo "$screen" -AkaiSnapshot "$name" -AkaiClaude "$claude" -AkaiWindow "$size" -AppleInterfaceStyle "$style" -AppleLanguages "(ru)" -AppleLocale ru_RU &
  capture "$name" $!
}

macshot_hub() {
  local name=$1 chat=$2 style=${3:-Light}
  fake_start "${scenario:-shots}"
  rm -f "$containers/$name.window" "$HOME/Documents/$name.window" "$containers/$name.info" "$HOME/Documents/$name.info"
  "$app/Contents/MacOS/Akai" -AkaiHubURL "$hub" -AkaiHubKey screens -AkaiOpenChat "$chat" -AkaiSnapshot "$name" -AkaiWindow fit -AppleInterfaceStyle "$style" -AppleLanguages "(ru)" -AppleLocale ru_RU &
  capture "$name" $!
}

macshot_project() {
  local name=$1 style=$2
  shift 2
  fake_start projects-shots
  rm -f "$containers/$name.window" "$HOME/Documents/$name.window" "$containers/$name.info" "$HOME/Documents/$name.info"
  "$app/Contents/MacOS/Akai" -AkaiHubURL "$hub" -AkaiHubKey screens -AkaiSnapshot "$name" -AkaiWindow fit -AppleInterfaceStyle "$style" -AppleLanguages "(ru)" -AppleLocale ru_RU "$@" &
  capture "$name" $!
}


macshot_browser() {
  local name=$1 style=$2 url=$3
  rm -f "$containers/$name.window" "$HOME/Documents/$name.window" "$containers/$name.info" "$HOME/Documents/$name.info"
  "$app/Contents/MacOS/Akai" -AkaiDemo chat -AkaiClaude on -AkaiSnapshot "$name" -AkaiWindow fit -AkaiBrowse "$url" -AppleInterfaceStyle "$style" -AppleLanguages "(ru)" -AppleLocale ru_RU &
  capture "$name" $!
}

capture() {
  local name=$1 pid=$2
  local wid=""
  for _ in $(seq 1 30); do
    sleep 1
    wid=$(cat "$containers/$name.window" 2>/dev/null || cat "$HOME/Documents/$name.window" 2>/dev/null || true)
    [ -n "$wid" ] && break
  done
  sleep 1
  cat "$containers/$name.info" 2>/dev/null || cat "$HOME/Documents/$name.info" 2>/dev/null || true
  cp "$containers/$name.info" "$out/" 2>/dev/null || cp "$HOME/Documents/$name.info" "$out/" 2>/dev/null || true
  if [ -n "$wid" ]; then
    screencapture -x -o -l"$wid" "$out/$name.png" || screencapture -x "$out/$name.png"
  else
    echo "::warning::No window for $name"
  fi
  screencapture -x "$out/$name-screen.png" || true
  kill "$pid" 2>/dev/null || true
  sleep 1
}

macshot mac-chat chat fit Light on
macshot mac-chat-dark chat fit Dark on
macshot mac-new new fit Dark on
macshot mac-new-min new min Light off
macshot mac-chat-min chat min Light off
macshot mac-voice-speaking voice-speaking fit Light on
macshot mac-voice-listening-min voice-listening min Dark on
macshot mac-settings settings-top fit Light on
macshot mac-settings-dark settings-top fit Dark on
macshot mac-settings-voice settings fit Light on
macshot mac-settings-voice-dark settings fit Dark on
macshot mac-markdown markdown fit Light on
macshot mac-markdown-top markdown-top fit Light on
macshot mac-markdown-dark markdown fit Dark on
macshot mac-connections connections fit Light on
macshot mac-connections-dark connections fit Dark on
macshot mac-approval approval fit Light on
macshot mac-approval-dark approval fit Dark on
macshot mac-folder-draft folder-draft fit Light on
macshot mac-folder-draft-dark folder-draft fit Dark on
macshot mac-approval-mac approval-mac fit Light on
macshot mac-approval-mac-dark approval-mac fit Dark on
macshot mac-limits-popover limits-popover fit Light on
macshot mac-limits-popover-dark limits-popover fit Dark on
macshot mac-limits-popover-weekly limits-popover-weekly fit Light on
macshot mac-limits limits fit Light on
macshot mac-limit-card limit-card fit Light on
macshot mac-limit-card-dark limit-card fit Dark on
macshot mac-access mac-access fit Light on
macshot mac-access-dark mac-access fit Dark on
macshot mac-access-commands mac-access-commands fit Light on
macshot mac-access-bottom mac-access-bottom fit Light on
macshot mac-access-bottom-dark mac-access-bottom fit Dark on
macshot_browser mac-browser Light https://claude.ai/login
macshot_browser mac-browser-dark Dark https://claude.ai/login

macmenu() {
  local name=$1 style=$2
  rm -f "$containers/$name.window" "$HOME/Documents/$name.window" "$containers/$name.info" "$HOME/Documents/$name.info"
  "$app/Contents/MacOS/Akai" -AkaiDemo new -AkaiEffort max -AkaiSnapshot "$name" -AkaiClaude on -AkaiWindow fit -AppleInterfaceStyle "$style" -AppleLanguages "(ru)" -AppleLocale ru_RU &
  local pid=$!
  for _ in $(seq 1 30); do
    sleep 1
    if [ -s "$containers/$name.window" ] || [ -s "$HOME/Documents/$name.window" ]; then
      break
    fi
  done
  sleep 1
  osascript "$PWD/.github/scripts/mac-menu.applescript" open "$pid" "Модель" >> "$out/mac-menu.log" 2>&1 || echo "::warning::No model menu for $name"
  sleep 2
  screencapture -x "$out/$name.png" || true
  osascript "$PWD/.github/scripts/mac-menu.applescript" keys "$pid" 4 >> "$out/mac-menu.log" 2>&1 || echo "::warning::No effort menu for $name"
  sleep 2
  screencapture -x "$out/$name-effort.png" || true
  kill "$pid" 2>/dev/null || true
  sleep 1
}

macmenu mac-model-menu Light
macmenu mac-model-menu-dark Dark
cp "$containers/speech-voice-report.txt" "$out/mac-speech-voice-report.txt" 2>/dev/null || cp "$HOME/Documents/speech-voice-report.txt" "$out/mac-speech-voice-report.txt" 2>/dev/null || echo "::warning::No Mac speech voice report"
for language in english russian; do
  "$app/Contents/MacOS/Akai" -AkaiDemo settings -AkaiClaude on -AppleLanguages "(ru)" -AppleLocale ru_RU -AkaiLanguage "$language" &
  pid=$!
  sleep 10
  cp "$containers/speech-voice-report.txt" "$out/mac-speech-voice-report-$language.txt" 2>/dev/null || cp "$HOME/Documents/speech-voice-report.txt" "$out/mac-speech-voice-report-$language.txt" 2>/dev/null || echo "::warning::No Mac speech voice report for $language"
  kill "$pid" 2>/dev/null || true
  sleep 1
done

macshot_hub mac-runs ses_work Light
macshot_hub mac-runs-dark ses_work Dark
scenario=background macshot_hub mac-background ses_build Light
scenario=background macshot_hub mac-background-dark ses_build Dark
scenario=background macshot_hub mac-background-wake ses_export Light
scenario=background macshot_hub mac-background-wake-dark ses_export Dark
macshot_project mac-project Light -AkaiOpenProject prj_shop0000000000000000000
macshot_project mac-project-dark Dark -AkaiOpenProject prj_shop0000000000000000000
macshot_project mac-project-chat Light -AkaiOpenChat ses_prices -sidebar.openProjects prj_shop0000000000000000000
macshot_project mac-project-chat-dark Dark -AkaiOpenChat ses_prices -sidebar.openProjects prj_shop0000000000000000000
mac_collapsed=grp_tetris,grp_seasons,grp_tax,grp_kvm,grp_molokovo
macshot_project mac-project-groups Light -AkaiOpenProject prj_build000000000000000000 -project.collapsed.prj_build000000000000000000 "$mac_collapsed" -sidebar.openProjects prj_build000000000000000000
macshot_project mac-project-groups-dark Dark -AkaiOpenProject prj_build000000000000000000 -project.collapsed.prj_build000000000000000000 "$mac_collapsed" -sidebar.openProjects prj_build000000000000000000
fake_stop

ls -la "$out"
