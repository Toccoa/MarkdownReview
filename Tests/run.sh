#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
mkdir -p .build
work=$(mktemp -d .build/WorkspaceChecks.XXXXXX)
# Compile the checks in the controller's file so they can exercise private views.
sed '/^@main/,$d' Sources/MarkdownReviewApp/MarkdownReviewApp.swift > "$work/Checks.swift"
cat Tests/WorkspaceChecks.swift >> "$work/Checks.swift"
swiftc -parse-as-library -module-cache-path .build/ModuleCache -framework WebKit Sources/MarkdownReviewApp/DocumentClosing.swift Sources/MarkdownReviewApp/DocumentPaths.swift "$work/Checks.swift" -o "$work/Checks"
"$work/Checks" "$@"
