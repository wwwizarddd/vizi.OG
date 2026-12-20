#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
mkdir -p .build
export MACOSX_DEPLOYMENT_TARGET=14.0
swiftc -swift-version 5 -parse-as-library Sources/{Audio,Engine,Discovery,Controller}.swift Tests/ModelTests.swift -o .build/model-tests
.build/model-tests
cargo test --release --locked --manifest-path Engine/Cargo.toml
test_dir="$(mktemp -d "$PWD/.build/controller.XXXXXXXX")"
trap 'rm -rf "$test_dir"' EXIT
swiftc -swift-version 5 -parse-as-library Sources/{Audio,Engine,Discovery,Controller}.swift Tests/ControllerFlow.swift -o "$test_dir/flow"
cp "$test_dir/flow" "$test_dir/smartcast"
"$test_dir/flow"

# Keep the state-machine assertions in the same Swift file as the private sheet.
cat Sources/Connection.swift Tests/ConnectionFlow.swift > "$test_dir/ConnectionTests.swift"
swiftc -swift-version 5 -parse-as-library -D CONNECTION_TESTS "$test_dir/ConnectionTests.swift" -o "$test_dir/check-connection"
"$test_dir/check-connection"
