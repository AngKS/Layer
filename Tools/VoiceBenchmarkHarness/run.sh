#!/bin/sh
set -eu
cd "$(dirname "$0")/../.."
REPO_ROOT="$(pwd)"
BIN="$REPO_ROOT/build/VoiceBenchmarkHarness"
mkdir -p "$(dirname "$BIN")"

swiftc \
    -parse-as-library \
    -target arm64-apple-macos27.0 \
    -O \
    "$REPO_ROOT/Layer/Voice/VoiceTools.swift" \
    "$REPO_ROOT/Layer/Voice/VoiceRules.swift" \
    "$REPO_ROOT/Layer/Voice/CanvasPicture.swift" \
    "$REPO_ROOT/Tools/Shared/RotationStub.swift" \
    "$REPO_ROOT/Tools/VoiceBenchmarkHarness/Harness.swift" \
    -o "$BIN"

exec "$BIN" "$@"
