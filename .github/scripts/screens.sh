#!/bin/bash
set -euo pipefail

out="$PWD/screens"
mkdir -p "$out"
flags=(-project Akai.xcodeproj -scheme Akai -configuration Debug -clonedSourcePackagesDirPath .spm -derivedDataPath .build COMPILER_INDEX_STORE_ENABLE=NO)

xcodebuild build "${flags[@]}" -destination "generic/platform=macOS" CODE_SIGN_STYLE=Manual "CODE_SIGN_IDENTITY=-" DEVELOPMENT_TEAM= PROVISIONING_PROFILE_SPECIFIER= | xcbeautify --renderer github-actions
app="$PWD/.build/Build/Products/Debug/Akai.app"
containers="$HOME/Library/Containers/dev.kireyeu.akai/Data/Documents"
plutil -extract CFBundleName raw "$app/Contents/Info.plist" | sed 's/^/CFBundleName: /'
plutil -extract CFBundleDisplayName raw "$app/Contents/Info.plist" | sed 's/^/CFBundleDisplayName: /'
for lang in en ru; do
  find "$app/Contents/Resources" -path "*$lang.lproj/InfoPlist.strings" -exec plutil -convert json -o - {} \; | sed "s/^/$lang InfoPlist.strings: /"
done

macshot() {
  local name=$1 screen=$2 size=$3
  rm -f "$containers/$name.window" "$HOME/Documents/$name.window" "$containers/$name.info" "$HOME/Documents/$name.info"
  "$app/Contents/MacOS/Akai" -AkaiDemo "$screen" -AkaiSnapshot "$name" -AkaiClaude off -AkaiWindow "$size" -AppleInterfaceStyle Light -AppleLanguages "(ru)" -AppleLocale ru_RU &
  local pid=$!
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

macshot mac-new-fit new fit
macshot mac-new-min new min
macshot mac-chat-min chat min

ls -la "$out"
