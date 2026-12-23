#!/bin/bash
set -euo pipefail

project_dir="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd -P)"
mkdir -p "$project_dir/build"
/usr/bin/swiftc "$project_dir/Sources/Shared.swift" "$project_dir/Tests/DecisionChecks.swift" \
    -o "$project_dir/build/DecisionChecks"
"$project_dir/build/DecisionChecks"
