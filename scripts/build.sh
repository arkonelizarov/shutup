#!/bin/bash
# Builds Shutup with Xcode. Needs XcodeGen and Config/Local.xcconfig with your developer team.
# Usage: build.sh [--install] [--unsigned] | build.sh --test | build.sh --release [BUILD_SETTING=VALUE ...]
# --release signs with Developer ID, has Apple notarize the app and writes build/Shutup.dmg
# for people and build/Shutup.zip for updates, both with the same app.
set -euo pipefail
cd "$(dirname "$0")/.."
root=$PWD
mkdir -p build/Shutup.iconset build/tools

# macOS remembers every copy of an app that it sees, and could then open one of these at login instead of the one in
# Applications.
forget_copies() {
	find build/xcode.noindex build/release.noindex -name Shutup.app -type d -prune -print0 2>/dev/null | while IFS= read -r -d '' copy; do
		/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister -u "$root/$copy" >/dev/null 2>&1 || true
	done || true
}
# Bash 3.2 would report success after an unset variable, so the script says itself that it got to its end.
finished=
trap 'code=$?; forget_copies; [[ $code != 0 || -n $finished ]] || code=1; exit $code' EXIT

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
	rm -rf build/release.noindex build/Shutup.zip build/Shutup.dmg
	mkdir -p build/release.noindex
	xcodebuild archive -quiet -project Shutup.xcodeproj -scheme Shutup -configuration Release \
		-destination "generic/platform=macOS" -derivedDataPath build/xcode.noindex -archivePath "$archive" \
		-allowProvisioningUpdates "${@:2}"
	for key in ShutupTeam ShutupUpdateRepository; do
		[[ -n $(/usr/libexec/PlistBuddy -c "Print :$key" "$archive/Products/Applications/Shutup.app/Contents/Info.plist") ]] ||
			{ echo "$key is empty, so this build could never update itself." >&2; exit 1; }
	done
	xcodebuild -exportArchive -archivePath "$archive" -exportOptionsPlist Config/Export/ExportOptions.plist \
		-exportPath build/release.noindex/upload -allowProvisioningUpdates
	echo "Uploaded. Waiting for Apple's check…"
	for _ in $(seq 1 60); do
		if xcodebuild -exportNotarizedApp -archivePath "$archive" -exportPath build/release.noindex/app >/dev/null 2>&1; then
			# Without --norsrc the archive would hold "._" files, and the signature would break after a plain unzip.
			ditto -c -k --norsrc --keepParent build/release.noindex/app/Shutup.app build/Shutup.zip
			unzip -q build/Shutup.zip -d build/release.noindex/unzipped
			codesign --verify --deep --strict build/release.noindex/unzipped/Shutup.app ||
				{ rm build/Shutup.zip; echo "The signature does not survive unzip." >&2; exit 1; }
			# Without these a crash report of this build cannot be read. Every build has its own folder, so none is ever replaced.
			uuid() { xcrun dwarfdump --uuid "$1" | cut -d " " -f 2; }
			binary=$(uuid build/release.noindex/app/Shutup.app/Contents/MacOS/Shutup)
			[[ -n $binary && $(uuid "$archive/dSYMs/Shutup.app.dSYM") == "$binary" ]] ||
				{ rm build/Shutup.zip; echo "The symbols do not belong to this build." >&2; exit 1; }
			number=$(/usr/libexec/PlistBuddy -c "Print :CFBundleVersion" build/release.noindex/app/Shutup.app/Contents/Info.plist)
			mkdir -p "symbols/$number/$binary"
			ditto "$archive/dSYMs/Shutup.app.dSYM" "symbols/$number/$binary/Shutup.app.dSYM"
			echo "Ready: build/Shutup.zip"
			# The image itself is not signed: that needs a Developer ID certificate on this Mac. The app inside is.
			scripts/dmg/dmg.sh build/release.noindex/app/Shutup.app build/Shutup.dmg
			finished=1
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
echo "Built: $app"

if [[ " $* " == *" --install "* ]]; then
	ditto "$app" /Applications/Shutup.app
	echo "Installed: /Applications/Shutup.app"
fi
finished=1
