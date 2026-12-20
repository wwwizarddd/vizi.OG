#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
app="${VIZIOG_OUTPUT:-vizi.OG.app}"
resources="$app/Contents/Resources"
mac="$app/Contents/MacOS"
mkdir -p "$resources" "$mac" .build/AppIcon.iconset
export MACOSX_DEPLOYMENT_TARGET=14.0
# Rust can embed absolute dependency paths in error messages even after stripping.
# Set a privacy-friendly default while respecting explicit compiler overrides.
if [[ -z "${CARGO_ENCODED_RUSTFLAGS:-}" && -z "${RUSTFLAGS:-}" ]]; then
    export CARGO_ENCODED_RUSTFLAGS="--remap-path-prefix=$HOME=~"
fi
cargo build --release --locked --manifest-path Engine/Cargo.toml --target-dir "$PWD/Engine/target"
cp Engine/target/release/smartcast "$mac/smartcast"
cp Resources/Info.plist "$app/Contents/Info.plist"
cp Resources/Room.png "$resources/"
if [[ Tools/Icon.swift -nt "$resources/AppIcon.icns" ]]; then
    swift Tools/Icon.swift .build/AppIcon.iconset
    iconutil --convert icns .build/AppIcon.iconset --output "$resources/AppIcon.icns"
fi
swiftc -swift-version 5 -parse-as-library -module-name ViziOG -target "$(uname -m)-apple-macos14.0" Sources/*.swift -o ".build/vizi.OG"
cp ".build/vizi.OG" "$mac/vizi.OG"
codesign --force --sign - "$mac/smartcast"
codesign --force --sign - "$app"
codesign --verify --deep --strict "$app"
echo "Built $app"
