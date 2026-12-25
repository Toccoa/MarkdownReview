#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."

version=${1:-$(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' Packaging/Info.plist)}
if [[ $# -gt 1 || ! $version =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]]; then
    echo "用法: ./scripts/release.sh [1.0.0]" >&2
    exit 2
fi

# Isolate the packaging dependencies from system Python.
python=.venv/bin/python
if [[ ! -x $python ]]; then
    python3 -m venv .venv
fi
if ! "$python" -c 'from importlib.metadata import version
from pathlib import Path
for line in Path("Packaging/requirements.txt").read_text().splitlines():
    name, pinned = line.split("==")
    if version(name) != pinned: raise SystemExit(1)' 2>/dev/null; then
    "$python" -m pip install --disable-pip-version-check -r Packaging/requirements.txt
fi

arch=${MOYE_ARCH:-$(uname -m)}
case "$arch" in
    arm64|x86_64) ;;
    *) echo "不支持的架构 $arch" >&2; exit 2 ;;
esac
echo "1/3  编译墨页 $version ($arch)"
mkdir -p dist .build
work=$(mktemp -d "$PWD/.build/MoyeRelease.XXXXXX")
trap 'rm -rf -- "$work"' EXIT
app="$work/墨页.app"
contents="$app/Contents"
mkdir -p "$contents/MacOS" "$contents/Resources" "$work/AppIcon.iconset"
minimum=$(/usr/libexec/PlistBuddy -c 'Print :LSMinimumSystemVersion' Packaging/Info.plist)
bin="$contents/MacOS/MarkdownReview"
swiftc -O -parse-as-library -module-cache-path .build/ModuleCache \
    -target "$arch-apple-macosx$minimum" -framework WebKit \
    Sources/MarkdownReviewApp/DocumentClosing.swift Sources/MarkdownReviewApp/DocumentPaths.swift Sources/MarkdownReviewApp/MermaidPreview.swift \
    Design/Ink/Preview.swift -o "$bin"
if [[ $(lipo -archs "$bin") != "$arch" ]]; then
    echo "编译产物与目标架构 $arch 不符" >&2
    exit 1
fi
cp Design/Ink/Resources/{湖畔手记.md,kawaguchi.svg} "$contents/Resources/"
cp -R Sources/MarkdownReviewApp/Mermaid "$contents/Resources/"
cp Packaging/Info.plist "$contents/"
plutil -replace CFBundleShortVersionString -string "$version" "$contents/Info.plist"
plutil -lint "$contents/Info.plist"

echo "2/3  生成图标与安装背景"
swift -module-cache-path .build/ModuleCache Design/Ink/Icon.swift "$work/AppIcon.iconset"
iconutil -c icns "$work/AppIcon.iconset" -o "$contents/Resources/AppIcon.icns"
swift -module-cache-path .build/ModuleCache Packaging/Background.swift "$work"
codesign --force --sign - "$app"
codesign --verify --strict "$app"

echo "3/3  制作并校验 DMG"
name="Moye-$version-$arch.dmg"
"$python" -m dmgbuild -s Packaging/dmg.py -D "app=$app" -D "arch=$arch" -D "background=$work/Lake.png" \
    "墨页" "$work/$name"
hdiutil verify "$work/$name" -quiet
mv -f "$work/$name" "dist/$name"
echo "已生成 $PWD/dist/${name}（本地临时签名，未公证）"
