#!/bin/bash
set -euo pipefail

cd "$(dirname "$0")/.."
SIMULATOR="${LAYER_SIMULATOR:-iPad Pro 11-inch (M5)}"
DERIVED="${LAYER_DERIVED_DATA:-$HOME/Library/Developer/Xcode/DerivedData/Layer-hot-paths}"
CONFIGURATION="${LAYER_CONFIGURATION:-Debug}"

xcodebuild build-for-testing -project Layer.xcodeproj -scheme Layer -testPlan CI \
  -configuration "$CONFIGURATION" \
  -destination "platform=iOS Simulator,name=$SIMULATOR" \
  -derivedDataPath "$DERIVED" \
  -skipPackagePluginValidation \
  -only-testing:LayerTests/HotPathBenchmarkTests

TEST_RUNNER_LAYER_BENCHMARK=1 xcodebuild test-without-building -project Layer.xcodeproj -scheme Layer -testPlan CI \
  -configuration "$CONFIGURATION" \
  -destination "platform=iOS Simulator,name=$SIMULATOR" \
  -derivedDataPath "$DERIVED" \
  -skipPackagePluginValidation \
  -only-testing:LayerTests/HotPathBenchmarkTests \
  -parallel-testing-enabled NO
