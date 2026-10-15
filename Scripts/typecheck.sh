#!/bin/sh
# Type-checks the kit's sources on their own, against the reference host contract in HostStubs/,
# with the app targets' concurrency settings (Swift 6, complete checking, default MainActor
# isolation, approachable concurrency). Files that import a third-party package are left out here;
# they are checked by each app's build.
set -eu
cd "$(dirname "$0")/.."
list=$(mktemp)
trap 'rm -f "$list"' EXIT
find Sources HostStubs Scripts/TypecheckStubs -name '*.swift' | while read -r file; do
    if ! grep -q -E '^import (Clarity|FloatingPanel|GoogleSignIn|RevenueCat)$' "$file"; then
        echo "$file"
    fi
done > "$list"
xcrun -sdk iphonesimulator swiftc -typecheck \
    -target arm64-apple-ios16.4-simulator \
    -swift-version 6 -strict-concurrency=complete \
    -default-isolation MainActor \
    -enable-upcoming-feature NonisolatedNonsendingByDefault \
    -enable-upcoming-feature InferIsolatedConformances \
    -warnings-as-errors -D DEBUG \
    @"$list"
echo "platform-ios-kit: type-check passed ($(wc -l < "$list" | tr -d ' ') files)"
