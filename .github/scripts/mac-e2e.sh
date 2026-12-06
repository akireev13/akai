#!/bin/bash
set -euo pipefail

out="$PWD/e2e"
mkdir -p "$out"
export AKAI_E2E_SERVER=${AKAI_E2E_SERVER:-https://ai.kireyeu.dev}
export AKAI_E2E_FOLDER="$HOME/AkaiE2E"
export AKAI_E2E_REPORT="$out/report.json"
export AKAI_E2E_CHAT="Mac E2E ${GITHUB_RUN_ID:-local}-${GITHUB_RUN_ATTEMPT:-1}"
if [ -z "${AKAI_E2E_KEY:-}" ]; then
  echo "::error::AKAI_E2E_KEY is not set"
  exit 1
fi

flags=(-project Akai.xcodeproj -scheme Akai -configuration Debug -clonedSourcePackagesDirPath .spm -derivedDataPath .build COMPILER_INDEX_STORE_ENABLE=NO)
xcodebuild build "${flags[@]}" -destination "generic/platform=macOS" CODE_SIGN_STYLE=Manual "CODE_SIGN_IDENTITY=-" DEVELOPMENT_TEAM= PROVISIONING_PROFILE_SPECIFIER= CODE_SIGN_ENTITLEMENTS=.github/e2e/Akai-e2e.entitlements | xcbeautify --renderer github-actions
app="$PWD/.build/Build/Products/Debug/Akai.app"
codesign -d --entitlements - "$app" > "$out/entitlements.txt" 2>&1 || true

rm -rf "$AKAI_E2E_FOLDER" "$out/report.json"
mkdir -p "$AKAI_E2E_FOLDER/docs"
printf 'hello from the CI Mac\n' > "$AKAI_E2E_FOLDER/hello.txt"
ln -s /etc "$AKAI_E2E_FOLDER/outside"

scripts="$HOME/Library/Application Scripts/dev.kireyeu.akai"
mkdir -p "$scripts"
python3 - "$scripts/akai-run.zsh" <<'PY'
import sys
source = open("Akai/Services/MacAccess/MacHelper.swift").read()
start = source.index('static let script = """\n') + len('static let script = """\n')
end = source.index('    """', start)
lines = [line[4:] if line.startswith("    ") else line for line in source[start:end].split("\n")]
with open(sys.argv[1], "w") as handle:
    handle.write("\n".join(lines[:-1]))
PY
chmod 755 "$scripts/akai-run.zsh"

pid=""
launch() {
  local full=$1 name=$2 send=${3:-}
  local extra=()
  [ -n "$send" ] && extra=(-AkaiE2ESend "$send")
  "$app/Contents/MacOS/Akai" -AkaiE2EServer "$AKAI_E2E_SERVER" -AkaiE2EKey "$AKAI_E2E_KEY" -AkaiE2EFolder "$AKAI_E2E_FOLDER" -AkaiE2EFull "$full" ${extra[@]+"${extra[@]}"} > "$out/app-$name.log" 2>&1 &
  pid=$!
}
quit() {
  [ -n "$pid" ] && kill "$pid" 2>/dev/null || true
  sleep 2
  pid=""
}
cleanup() {
  quit
  python3 .github/e2e/mac_e2e.py forget || true
}
trap cleanup EXIT

status=0
launch NO sandbox "$AKAI_E2E_CHAT"
python3 .github/e2e/mac_e2e.py sandbox || status=1
screencapture -x "$out/screen-sandbox.png" || true
quit

launch YES full
python3 .github/e2e/mac_e2e.py full || status=1
screencapture -x "$out/screen-full.png" || true
quit

ls -la "$AKAI_E2E_FOLDER" "$AKAI_E2E_FOLDER/docs" > "$out/folder.txt" 2>&1 || true
exit $status
