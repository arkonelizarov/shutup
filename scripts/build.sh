#!/bin/bash
# Builds Shutup with Xcode. Needs XcodeGen and Config/Local.xcconfig with your developer team.
# Usage: build.sh [--install] [--unsigned] | build.sh --test | build.sh --release [BUILD_SETTING=VALUE ...]
# --release signs with Developer ID, has Apple notarize the app and writes build/Shutup.zip for any Mac.
set -euo pipefail
cd "$(dirname "$0")/.."
mkdir -p build/Shutup.iconset build/tools

swiftc -swift-version 6 -parse-as-library -o build/tools/icon Sources/Shutup/Logo.swift scripts/icon.swift
build/tools/icon build/Shutup.iconset
iconutil -c icns build/Shutup.iconset -o build/Shutup.icns
xcodegen generate --quiet

if [[ ${1:-} == --test ]]; then
	exec xcodebuild test -quiet -project Shutup.xcodeproj -scheme Tests -destination "platform=macOS,arch=arm64" -derivedDataPath build/xcode.noindex
fi

if [[ ${1:-} == --release ]]; then
	[[ -z $(git status --porcelain) ]] || { echo "Commit your changes first: a release is built from a commit." >&2; exit 1; }
	archive=build/release.noindex/Shutup.xcarchive
	rm -rf build/release.noindex build/Shutup.zip
	mkdir -p build/release.noindex
	xcodebuild archive -quiet -project Shutup.xcodeproj -scheme Shutup -configuration Release \
		-destination "generic/platform=macOS" -derivedDataPath build/xcode.noindex -archivePath "$archive" \
		-allowProvisioningUpdates -allowProvisioningDeviceRegistration "${@:2}"
	for key in ShutupTeam ShutupUpdateRepository; do
		[[ -n $(/usr/libexec/PlistBuddy -c "Print :$key" "$archive/Products/Applications/Shutup.app/Contents/Info.plist") ]] ||
			{ echo "$key is empty, so this build could never update itself." >&2; exit 1; }
	done
	xcodebuild -exportArchive -archivePath "$archive" -exportOptionsPlist Config/Export/ExportOptions.plist \
		-exportPath build/release.noindex/upload -allowProvisioningUpdates
	echo "Uploaded. Waiting for Apple's check…"
	for _ in $(seq 1 60); do
		if xcodebuild -exportNotarizedApp -archivePath "$archive" -exportPath build/release.noindex/app >/dev/null 2>&1; then
			ditto -c -k --keepParent build/release.noindex/app/Shutup.app build/Shutup.zip
			echo "Ready: build/Shutup.zip"
			exit 0
		fi
		sleep 20
	done
	echo "Apple has not approved the app yet. See Xcode → Window → Organizer." >&2
	exit 1
fi

signing=()
[[ " $* " != *" --unsigned "* ]] || signing=(CODE_SIGNING_ALLOWED=NO)
xcodebuild build -quiet -project Shutup.xcodeproj -scheme Shutup -configuration Release \
	-destination "platform=macOS,arch=arm64" -derivedDataPath build/xcode.noindex ${signing[@]+"${signing[@]}"}
app=build/xcode.noindex/Build/Products/Release/Shutup.app
# Keep this working copy out of Spotlight and "Open With".
/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister -u "$PWD/$app" || true
echo "Built: $app"

if [[ " $* " == *" --install "* ]]; then
	ditto "$app" /Applications/Shutup.app
	echo "Installed: /Applications/Shutup.app"
fi
