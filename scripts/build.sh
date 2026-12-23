#!/bin/bash
set -euo pipefail

project_dir="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd -P)"
if [[ "$(uname -s)" != Darwin ]]; then
    echo "Mac Keep Awake requires macOS." >&2
    exit 1
fi

build_dir="$project_dir/build"
app_dir="$build_dir/Mac Keep Awake.app"
target="$(uname -m)-apple-macosx13.0"

mkdir -p "$app_dir/Contents/MacOS"
cp "$project_dir/Resources/Info.plist" "$app_dir/Contents/Info.plist"

/usr/bin/swiftc -O -target "$target" \
    "$project_dir/Sources/Shared.swift" "$project_dir/Sources/Menu.swift" \
    -o "$app_dir/Contents/MacOS/MacKeepAwake"
/usr/bin/swiftc -O -target "$target" \
    "$project_dir/Sources/Shared.swift" "$project_dir/Sources/Helper.swift" \
    -o "$build_dir/KeepAwakeHelper"

/usr/bin/codesign --force --sign - "$app_dir"
/usr/bin/codesign --verify --deep --strict "$app_dir"
echo "Built: $app_dir"
