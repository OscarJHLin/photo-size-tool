#!/usr/bin/env bash
set -euo pipefail

if [[ $# -ne 1 ]]; then
  echo "Usage: bash android/package.sh <output.apk>" >&2
  exit 2
fi
root=$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)
sdk=${ANDROID_HOME:-${ANDROID_SDK_ROOT:-$HOME/Library/Android/sdk}}
if [[ ! -d "$sdk" && -d "$HOME/Android/Sdk" ]]; then sdk="$HOME/Android/Sdk"; fi
build_tools="$sdk/build-tools/35.0.0"
platform="$sdk/platforms/android-35/android.jar"
if [[ -n "${JAVA_HOME:-}" ]]; then
  javac="$JAVA_HOME/bin/javac"
  export PATH="$JAVA_HOME/bin:$PATH"
else
  javac=javac
fi
for tool in aapt2 d8 zipalign apksigner; do
  [[ -x "$build_tools/$tool" ]] || { echo "Missing SDK tool: $build_tools/$tool" >&2; exit 1; }
done
[[ -f "$platform" ]] || { echo "Missing Android API 35 platform: $platform" >&2; exit 1; }
[[ -f "$root/index.html" ]] || { echo "Missing $root/index.html" >&2; exit 1; }
output=$1
case "$output" in /*) ;; *) output="$PWD/$output" ;; esac
mkdir -p "$(dirname "$output")"
tmp=$(mktemp -d "${TMPDIR:-/tmp}/photo-size-android.XXXXXX")
trap 'rm -rf "$tmp"' EXIT
mkdir -p "$tmp/assets" "$tmp/classes" "$tmp/dex" "$tmp/res"
cp "$root/index.html" "$tmp/assets/index.html"
# aapt2 and zip retain source timestamps; fix them for stable unsigned builds.
touch -t 200001010000 "$tmp/assets/index.html"
"$build_tools/aapt2" compile --dir "$root/android/res" -o "$tmp/res.zip"
"$build_tools/aapt2" link -o "$tmp/base.apk" --manifest "$root/android/AndroidManifest.xml" \
  -I "$platform" -A "$tmp/assets" --min-sdk-version 26 --target-sdk-version 35 "$tmp/res.zip"
"$javac" -encoding UTF-8 --release 8 -classpath "$platform" -d "$tmp/classes" \
  "$root/android/src/io/github/oscarjhlin/photosizetool/MainActivity.java"
"$build_tools/d8" --min-api 26 --lib "$platform" --output "$tmp/dex" \
  $(find "$tmp/classes" -name '*.class' -print | LC_ALL=C sort)
touch -t 200001010000 "$tmp/dex/classes.dex"
(cd "$tmp/dex" && zip -X -q "$tmp/base.apk" classes.dex)
"$build_tools/zipalign" -f 4 "$tmp/base.apk" "$tmp/aligned.apk"
if [[ -n "${ANDROID_KEYSTORE:-}${ANDROID_KEYSTORE_PASSWORD:-}${ANDROID_KEY_ALIAS:-}" ]]; then
  : "${ANDROID_KEYSTORE:?Set ANDROID_KEYSTORE}"
  : "${ANDROID_KEYSTORE_PASSWORD:?Set ANDROID_KEYSTORE_PASSWORD}"
  : "${ANDROID_KEY_ALIAS:?Set ANDROID_KEY_ALIAS}"
  export ANDROID_KEYSTORE_PASSWORD
  key_password=${ANDROID_KEY_PASSWORD:-$ANDROID_KEYSTORE_PASSWORD}
  export key_password
  "$build_tools/apksigner" sign --ks "$ANDROID_KEYSTORE" --ks-key-alias "$ANDROID_KEY_ALIAS" \
    --ks-pass env:ANDROID_KEYSTORE_PASSWORD --key-pass env:key_password --out "$output" "$tmp/aligned.apk"
  echo "Signed APK: $output"
else
  cp "$tmp/aligned.apk" "$output"
  echo "Unsigned APK (sign before installation): $output"
fi
