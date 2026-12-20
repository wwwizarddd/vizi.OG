#!/bin/bash
# Build a static archive for the selected iPhone destination. Xcode supplies
# PLATFORM_NAME, ARCHS and BUILT_PRODUCTS_DIR to the pre-compile build phase.
set -euo pipefail
cd "$(dirname "$0")/.."
export PATH="${CARGO_HOME:-$HOME/.cargo}/bin:/opt/homebrew/bin:/usr/local/bin:$PATH"
if ! command -v cargo >/dev/null; then
    echo "error: Install Rust with rustup before building vizi.OG." >&2
    exit 1
fi
platform="${PLATFORM_NAME:-iphonesimulator}"
products="${BUILT_PRODUCTS_DIR:-$PWD/.build/$platform}"
target_dir="$PWD/.build/EngineTargets"
mkdir -p "$products" "$target_dir"
export SDKROOT="$(xcrun --sdk "$platform" --show-sdk-path)"
export IPHONEOS_DEPLOYMENT_TARGET="${IPHONEOS_DEPLOYMENT_TARGET:-17.0}"
# Keep the local Cargo cache path and user name out of the distributed app.
if [[ -z "${CARGO_ENCODED_RUSTFLAGS:-}" && -z "${RUSTFLAGS:-}" ]]; then
    export CARGO_ENCODED_RUSTFLAGS="--remap-path-prefix=$HOME=~"
fi
# ring's C and assembly objects are compiled separately by Clang.
if [[ "$HOME" != *[[:space:]]* ]]; then
    export CFLAGS="${CFLAGS:-} -ffile-prefix-map=$HOME=~"
fi

archives=()
for arch in ${ARCHS:-$(uname -m)}; do
    case "$platform-$arch" in
        iphoneos-arm64)         target=aarch64-apple-ios ;;
        iphonesimulator-arm64)  target=aarch64-apple-ios-sim ;;
        iphonesimulator-x86_64) target=x86_64-apple-ios ;;
        *) echo "error: Unsupported iOS target $platform-$arch" >&2; exit 1 ;;
    esac
    cargo build --manifest-path Engine/Cargo.toml --locked --lib --release \
        --target-dir "$target_dir" --target "$target"
    archives+=("$target_dir/$target/release/libsmartcast.a")
done
if [[ ${#archives[@]} == 1 ]]; then
    cp "${archives[0]}" "$products/libsmartcast.a"
else
    xcrun lipo -create "${archives[@]}" -output "$products/libsmartcast.a"
fi
