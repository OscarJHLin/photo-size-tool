#!/bin/bash
set -euo pipefail
if [ "$#" -ne 1 ]; then echo "Usage: bash desktop/macos/package.sh <output.zip>" >&2; exit 2; fi
root="$(cd "$(dirname "$0")/../.." && pwd)"
output="$1"
case "$output" in /*) ;; *) output="$PWD/$output" ;; esac
if [ -e "$output" ]; then echo "Output already exists: $output" >&2; exit 1; fi
work="$(mktemp -d "${TMPDIR:-/tmp}/photo-macos.XXXXXXXX")"
trap 'rm -rf "$work"' EXIT
app="$work/照片压缩.app"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources"
cp "$root/index.html" "$app/Contents/Resources/index.html"
for arch in arm64 x86_64; do
  xcrun swiftc -module-cache-path "$work/cache" -target "$arch-apple-macosx12.0" -O "$root/desktop/macos/main.swift" -o "$work/$arch" -framework AppKit -framework WebKit
done
xcrun lipo -create "$work/arm64" "$work/x86_64" -output "$app/Contents/MacOS/PhotoSizeTool"
cat > "$app/Contents/Info.plist" <<'EOF'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>CFBundleExecutable</key><string>PhotoSizeTool</string>
<key>CFBundleIdentifier</key><string>com.photosizetool.desktop</string>
<key>CFBundleName</key><string>照片压缩</string>
<key>CFBundleDisplayName</key><string>照片压缩</string>
<key>CFBundlePackageType</key><string>APPL</string>
<key>CFBundleShortVersionString</key><string>1.0.1</string>
<key>CFBundleVersion</key><string>2</string>
<key>LSMinimumSystemVersion</key><string>12.0</string>
<key>NSHighResolutionCapable</key><true/>
</dict></plist>
EOF
codesign --force --sign "${MACOS_SIGNING_IDENTITY:--}" "$app"
codesign --verify --strict "$app"
ditto -c -k --sequesterRsrc --keepParent "$app" "$output"
echo "Created $output"
