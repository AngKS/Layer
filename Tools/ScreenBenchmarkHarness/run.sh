#!/bin/sh
set -eu
cd "$(dirname "$0")/../.."
R="$(pwd)"
H="$R/Tools/ScreenBenchmarkHarness"
APP="$H/Sources/ScreenBenchmarkHarness/App"

STAGE="$(mktemp -d)"
trap 'rm -rf "$STAGE"' EXIT
cp -p "$R"/Layer/Tree/*.swift "$R"/Layer/A2UI/*.swift "$STAGE/"
cp -p "$R/Layer/Model/Design.swift" "$R/Layer/Model/ShapeKind.swift" "$R/Layer/Model/TurnedRect.swift" "$STAGE/"
find "$R/Layer/Components" -name '*.swift' -exec cp -p {} "$STAGE/" \;
cp -p "$R/Layer/Document/JSONValue.swift" "$STAGE/"
cp -p "$R/Layer/Sketch/PromptOverrides.swift" "$R/Layer/Sketch/ScreenPrompt.swift" \
    "$R/Layer/Sketch/ScreenStream.swift" "$R/Layer/Sketch/A2UIPrompt.swift" "$STAGE/"
cp -p "$R/Layer/Providers/HostedModelClient.swift" "$R/Layer/Providers/HostedProvider.swift" "$STAGE/"
cp -p "$R/Tools/SketchBenchmarkHarness/Stubs.swift" "$R"/Tools/Shared/*.swift "$STAGE/"
mkdir -p "$APP"
rsync -a --delete "$STAGE/" "$APP/"
rm -rf "$STAGE"
trap - EXIT

exec swift run -c release --package-path "$H" ScreenBenchmarkHarness "$@"
