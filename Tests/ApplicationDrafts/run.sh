#!/bin/sh
set -eu
cd "$(dirname "$0")/../.."
check_dir=$(mktemp -d /tmp/ufuq-draft-checks.XXXXXX)
trap 'rm -rf "$check_dir"' EXIT
swiftc -emit-library -emit-module -module-name UfuqModels Sources/UfuqModels/*.swift \
    -emit-module-path "$check_dir/UfuqModels.swiftmodule" -o "$check_dir/libUfuqModels.dylib"
swiftc -I "$check_dir" -L "$check_dir" -lUfuqModels -Xlinker -rpath -Xlinker "$check_dir" \
    Ufuq/Features/Applications/DemoApplications.swift Tests/ApplicationDrafts/Checks.swift \
    -o "$check_dir/checks"
"$check_dir/checks"
