#!/bin/zsh
set -eu

security_dir="$HOME/Library/org.swift.swiftpm/security"
mkdir -p "$security_dir"
cp "$CI_PRIMARY_REPOSITORY_PATH/ci_scripts/plugins.json" "$security_dir/plugins.json"
cp "$CI_PRIMARY_REPOSITORY_PATH/ci_scripts/macros.json" "$security_dir/macros.json"
