#!/bin/sh
set -eu
cd "$(dirname "$0")/../.."
check_dir=$(mktemp -d /tmp/ufuq-cv-checks.XXXXXX)
trap 'rm -rf "$check_dir"' EXIT
swiftc -parse-as-library Ufuq/Services/Firebase/CVFile.swift Tests/CVUploads/Checks.swift -o "$check_dir/checks"
"$check_dir/checks"
