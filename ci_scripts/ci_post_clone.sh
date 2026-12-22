#!/bin/zsh
set -eu

security_dir="$HOME/Library/org.swift.swiftpm/security"
mkdir -p "$security_dir"
cp "$CI_PRIMARY_REPOSITORY_PATH/ci_scripts/plugins.json" "$security_dir/plugins.json"
cp "$CI_PRIMARY_REPOSITORY_PATH/ci_scripts/macros.json" "$security_dir/macros.json"

if [[ -n "${LAYER_FLOW_UPLOAD_TOKEN:-}" ]]; then
    print -r -- "LAYER_FLOW_UPLOAD_TOKEN = $LAYER_FLOW_UPLOAD_TOKEN" > "$CI_PRIMARY_REPOSITORY_PATH/Config/Secrets.xcconfig"
else
    echo "warning: LAYER_FLOW_UPLOAD_TOKEN isn't set for this workflow, so this build can't share prototypes."
fi
