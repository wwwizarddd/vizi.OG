#!/bin/bash
# Double-click this file on a Mac with Xcode, an iOS runtime and Rust.
set -euo pipefail
cd "$(dirname "$0")"
mkdir -p .build
echo "Opening vizi.OG in the iPhone simulator…"
phone="$(xcrun simctl list devices available -j | python3 -c '
import json,sys
devices=json.load(sys.stdin)["devices"]
print(next((item["udid"] for key in reversed(list(devices)) if ".iOS-" in key for item in devices[key]
            if item["name"]=="vizi.OG 17"),""))
')"
if [[ -z "$phone" ]]; then
    phone="$(xcrun simctl create 'vizi.OG 17' com.apple.CoreSimulator.SimDeviceType.iPhone-17)"
fi
xcrun simctl bootstatus "$phone" -b
open -a Simulator --args -CurrentDeviceUDID "$phone"
if ! xcodebuild -project vizi.OG.xcodeproj -scheme vizi.OG \
        -destination "platform=iOS Simulator,id=$phone" -derivedDataPath "$PWD/.build/Xcode" \
        build > .build/preview.log 2>&1; then
    grep 'error:' .build/preview.log | tail -15
    echo "Check .build/preview.log for the build report."
    exit 1
fi
xcrun simctl install "$phone" .build/Xcode/Build/Products/Debug-iphonesimulator/vizi.OG.app
xcrun simctl launch --terminate-running-process "$phone" com.wwwizarddd.viziog --preview --cinema
echo "Preview is running in Simulator. No soundbar is required."
