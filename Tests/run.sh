#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
mkdir -p .build
work=$(mktemp -d .build/WorkspaceChecks.XXXXXX)
cp -R Sources/MarkdownReviewApp/Mermaid "$work/"
# Compile the checks in the controller's file so they can exercise private views.
sed '/^@main/,$d' Sources/MarkdownReviewApp/MarkdownReviewApp.swift > "$work/Checks.swift"
cat Tests/WorkspaceChecks.swift >> "$work/Checks.swift"
swiftc -parse-as-library -module-cache-path .build/ModuleCache -framework WebKit Sources/MarkdownReviewApp/DocumentClosing.swift Sources/MarkdownReviewApp/DocumentPaths.swift Sources/MarkdownReviewApp/MermaidPreview.swift "$work/Checks.swift" -o "$work/Checks"
"$work/Checks" "$@"

# Exercise the actual single-sidebar UI shipped in the DMG, including Finder launches.
cp Design/Ink/Resources/{湖畔手记.md,kawaguchi.svg} "$work/"
sed '/^@main/,$d' Design/Ink/Preview.swift > "$work/InkChecks.swift"
cat Design/Ink/Screenshots.swift >> "$work/InkChecks.swift"
swiftc -parse-as-library -module-cache-path .build/ModuleCache -framework WebKit \
    Sources/MarkdownReviewApp/DocumentClosing.swift Sources/MarkdownReviewApp/DocumentPaths.swift Sources/MarkdownReviewApp/MermaidPreview.swift \
    "$work/InkChecks.swift" -o "$work/InkChecks"
"$work/InkChecks" "$work"
