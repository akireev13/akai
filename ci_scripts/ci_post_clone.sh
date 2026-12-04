#!/bin/sh
set -e
defaults write com.apple.dt.Xcode IDEPackageOnlyUseVersionsFromResolvedFile -bool NO
defaults write com.apple.dt.Xcode IDEDisableAutomaticPackageResolution -bool NO
cd "$CI_PRIMARY_REPOSITORY_PATH"
xcodebuild -resolvePackageDependencies -project Akai.xcodeproj -scheme Akai
