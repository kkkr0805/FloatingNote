#!/bin/bash
set -eu
cd "$(dirname "$0")"
mkdir -p .build/modules
flags=(-swift-version 5 -module-cache-path "$PWD/.build/modules" -target "$(uname -m)-apple-macos14.0")
swiftc "${flags[@]}" -typecheck Shared/*.swift Sources/*.swift
swiftc "${flags[@]}" -typecheck Shared/*.swift CLI/*.swift
swiftc "${flags[@]}" -DTESTING Shared/*.swift CLI/*.swift -o .build/TestCLI
python3 Tests/mcp_test.py .build/TestCLI mcp
sources=(Shared/*.swift)
for file in Sources/*.swift; do
    if [[ "$file" != Sources/main.swift ]]; then sources+=("$file"); fi
done
for suite in Archive Editor; do
    swiftc "${flags[@]}" "${sources[@]}" Tests/"$suite"/main.swift -o .build/"$suite"
    .build/"$suite"
done
