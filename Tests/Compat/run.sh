#!/bin/sh
# Builds the 1.0.0 release from its tag in a temporary folder, adds
# OldClientDecodeTests.swift to its tests and runs it against the fixtures of this
# checkout. Usage: Tests/Compat/run.sh [release tag, default 1.0.0]
set -eu

release="${1:-1.0.0}"
repository_root="$(git rev-parse --show-toplevel)"
work="$(mktemp -d)"
trap 'rm -rf "$work"' EXIT

git -C "$repository_root" archive "$release" | tar -x -C "$work"
cp "$repository_root/Tests/Compat/OldClientDecodeTests.swift" "$work/Tests/FlowWidgetsTests/"

FLOWUI_REPOSITORY_ROOT="$repository_root" \
  swift test --package-path "$work" --filter OldClientDecodeTests
