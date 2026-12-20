#!/bin/sh
set -eu
cd "$(dirname "$0")/../.."
R="$(pwd)"
H="$R/Tools/LayerMCP"
APP="$H/Sources/LayerMCPCore/App"

STAGE="$(mktemp -d)"
trap 'rm -rf "$STAGE"' EXIT
cp -p "$R"/Layer/Tree/*.swift "$STAGE/"
find "$R/Layer/Components" -name '*.swift' -exec cp -p {} "$STAGE/" \;
cp -p "$R/Layer/Code/SwiftUICodeGenerator.swift" "$R/Layer/Code/SwiftUICodeGenerator+Leaves.swift" \
    "$R/Layer/Code/SwiftUICodeGenerator+Inference.swift" "$R/Layer/Code/SwiftUICodeGenerator+Design.swift" \
    "$R/Layer/Code/RecipePrinter.swift" "$R/Layer/Code/CodeTokens.swift" "$STAGE/"
cp -p "$R/Layer/Document/JSONValue.swift" "$R/Layer/Document/DesignPackage.swift" "$STAGE/"
cp -p "$R/Layer/Model/Design.swift" "$R/Layer/Model/ShapeKind.swift" "$R/Layer/Model/TurnedRect.swift" \
    "$R/Layer/Model/ElementLayout.swift" "$R/Layer/Model/LayerNode+Look.swift" "$R/Layer/Model/RecipeReading.swift" "$STAGE/"
cp -p "$R/Tools/SketchBenchmarkHarness/Stubs.swift" "$R/Tools/Shared/SystemSymbolStub.swift" \
    "$R/Tools/Shared/SketchConventionsStub.swift" "$R/Tools/Shared/RotationStub.swift" "$STAGE/"
mkdir -p "$APP"
rsync -a --delete "$STAGE/" "$APP/"
rm -rf "$STAGE"
trap - EXIT

if [ "${1:-}" = "test" ]; then
  shift
  exec swift test --package-path "$H" "$@"
fi
exec swift run --package-path "$H" LayerMCP "$@"
