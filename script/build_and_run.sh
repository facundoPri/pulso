#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
mode=${1:-run}
app="$PWD/dist/Pulso.app"
exe="$app/Contents/MacOS/Pulso"
case "$mode" in
  --build-only|--release) ;;
  --verify|--preview|--debug|--logs|--telemetry|run)
    if pgrep -x Pulso >/dev/null; then
      /usr/bin/osascript -e 'tell application id "app.facundopri.pulso" to quit' >/dev/null
      sleep 1
      if pgrep -x Pulso >/dev/null; then echo "Cerrá Pulso para continuar"; exit 1; fi
    fi ;;
  *) echo "Usá --build-only, --release, --preview, --verify, --logs o --debug"; exit 2 ;;
esac
scratch="${PULSO_BUILD_DIR:-$PWD/.build}"
flags=(--scratch-path "$scratch" -c release)
if [[ "$mode" == --release ]]; then
  flags+=(--arch arm64 --arch x86_64)
fi
swift build "${flags[@]}" --jobs 2 --product Pulso
bin="$(swift build "${flags[@]}" --show-bin-path)"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources"
cp "$bin/Pulso" "$exe"
cp Resources/Info.plist "$app/Contents/Info.plist"
if [[ ! -e Resources/Pulso.icns || script/icon.swift -nt Resources/Pulso.icns ]]; then
  mkdir -p "$scratch/Pulso.iconset"
  swift script/icon.swift "$scratch/Pulso.iconset"
  iconutil -c icns "$scratch/Pulso.iconset" -o Resources/Pulso.icns
fi
cp Resources/Pulso.icns "$app/Contents/Resources/"
codesign --force --options runtime --sign - "$app"
codesign --verify --strict "$app"
case "$mode" in
  --build-only) exit 0 ;;
  --release)
    lipo -verify_arch arm64 "$exe"
    lipo -verify_arch x86_64 "$exe"
    version="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' "$app/Contents/Info.plist")"
    archive="Pulso-$version-macOS.zip"
    ditto -c -k --norsrc --noextattr --noqtn --keepParent "$app" "dist/$archive"
    (cd dist && shasum -a 256 "$archive" > "$archive.sha256")
    echo "dist/$archive"
    exit 0 ;;
  --debug) exec lldb "$exe" ;;
  --preview) /usr/bin/open -n "$app" --args --preview ;;
  --verify|--logs|--telemetry|run) /usr/bin/open -g -n "$app" ;;
esac
case "$mode" in
  --logs|--telemetry) /usr/bin/log stream --info --predicate 'process == "Pulso"' ;;
  --verify|--preview) sleep 2; pgrep -x Pulso ;;
esac
