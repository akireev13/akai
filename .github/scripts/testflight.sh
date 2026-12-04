#!/bin/bash
set -euo pipefail

platform="$1"
archive="$RUNNER_TEMP/Akai-$platform.xcarchive"
auth=(
  -allowProvisioningUpdates
  -authenticationKeyPath "$ASC_KEY_PATH"
  -authenticationKeyID "$ASC_KEY_ID"
  -authenticationKeyIssuerID "$ASC_ISSUER_ID"
)

if [ "$platform" = iOS ]; then
  signing=(CODE_SIGNING_ALLOWED=NO)
else
  signing=(CODE_SIGN_STYLE=Manual "CODE_SIGN_IDENTITY=-" DEVELOPMENT_TEAM= PROVISIONING_PROFILE_SPECIFIER=)
fi

xcodebuild archive \
  -project Akai.xcodeproj \
  -scheme Akai \
  -configuration Release \
  -destination "generic/platform=$platform" \
  -archivePath "$archive" \
  -clonedSourcePackagesDirPath .spm \
  "${signing[@]}" \
  CURRENT_PROJECT_VERSION="$BUILD_NUMBER" \
  | xcbeautify --renderer github-actions

xcodebuild -exportArchive \
  -archivePath "$archive" \
  -exportOptionsPlist "$RUNNER_TEMP/ExportOptions.plist" \
  -exportPath "$RUNNER_TEMP/export-$platform" \
  "${auth[@]}" \
  | xcbeautify --renderer github-actions

echo "Uploaded $platform build $BUILD_NUMBER"
