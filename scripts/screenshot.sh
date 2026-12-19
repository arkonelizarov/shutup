#!/bin/bash
# Draws the window off screen with made-up data: screenshot.sh OUTPUT.png [off] [empty] [dark] [message] [kept] [damaged] [image] [move] [row] [chosen] [list]
set -euo pipefail
cd "$(dirname "$0")/.."
tools=build/screenshot.noindex
mkdir -p "$tools"
swiftc -swift-version 6 -parse-as-library -emit-library -static -emit-module -module-name ShutupCore \
	-emit-module-path "$tools/ShutupCore.swiftmodule" -o "$tools/libShutupCore.a" Sources/ShutupCore/*.swift
swiftc -swift-version 6 -I "$tools" -L "$tools" -lShutupCore -o "$tools/screenshot" \
	Sources/Shutup/{PanelView,FooterIcons,AppList,SearchField}.swift scripts/screenshot/*.swift
exec "$tools/screenshot" "$@"
