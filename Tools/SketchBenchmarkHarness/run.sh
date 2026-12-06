#!/bin/bash
set -eu
cd "$(dirname "$0")/../.."
REPO_ROOT="$(pwd)"
BIN="/tmp/SketchBenchmarkHarness"

COMPONENTS=()
while IFS= read -r file; do COMPONENTS+=("$file"); done < <(find "$REPO_ROOT/Layer/Components" -name '*.swift' | sort)

swiftc \
    -D DEBUG \
    -parse-as-library \
    -target arm64-apple-macos27.0 \
    -O \
    "$REPO_ROOT/Layer/Model/Design.swift" \
    "$REPO_ROOT/Layer/Model/ShapeKind.swift" \
    "${COMPONENTS[@]}" \
    "$REPO_ROOT"/Layer/Tree/*.swift \
    "$REPO_ROOT/Layer/Document/JSONValue.swift" \
    "$REPO_ROOT/Layer/Debug/SketchSamples.swift" \
    "$REPO_ROOT/Layer/Debug/SketchBenchmark.swift" \
    "$REPO_ROOT/Layer/Debug/StructureBenchmark.swift" \
    "$REPO_ROOT/Layer/Model/ElementLayout.swift" \
    "$REPO_ROOT/Layer/Sketch/SketchedNode.swift" \
    "$REPO_ROOT/Layer/Sketch/PromptOverrides.swift" \
    "$REPO_ROOT/Layer/Sketch/SketchAnalyzer.swift" \
    "$REPO_ROOT/Layer/Sketch/SketchInterpreter.swift" \
    "$REPO_ROOT/Layer/Sketch/GlyphMatcher.swift" \
    "$REPO_ROOT/Layer/Sketch/HandwritingRecognizer.swift" \
    "$REPO_ROOT/Layer/Sketch/ComponentRule.swift" \
    "$REPO_ROOT/Layer/Sketch/SketchReadingLog.swift" \
    "$REPO_ROOT/Layer/Sketch/RuleInterpreter.swift" \
    "$REPO_ROOT/Layer/Sketch/SketchEngine.swift" \
    "$REPO_ROOT/Layer/Sketch/AppleIntelligenceInterpreter.swift" \
    "$REPO_ROOT/Tools/SketchBenchmarkHarness/Stubs.swift" \
    "$REPO_ROOT/Layer/Model/TurnedRect.swift" \
    "$REPO_ROOT/Tools/Shared/RotationStub.swift" \
    "$REPO_ROOT/Tools/SketchBenchmarkHarness/Generate.swift" \
    "$REPO_ROOT/Tools/SketchBenchmarkHarness/Harness.swift" \
    -o "$BIN"

exec "$BIN" "$@"
