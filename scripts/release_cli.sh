#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
DIST_DIR="$ROOT_DIR/dist"

cd "$ROOT_DIR"

print_help() {
  cat <<'EOF'
Friend Music Release & Direct-Install CLI
=========================================
Usage:
  ./scripts/release_cli.sh [command]

Commands:
  ios        Build iOS Release and in-place install on connected iPhone (preserves downloaded songs)
  android    Build Android Release APK (dist/FriendMusic-Android.apk) & in-place install if connected
  ipa        Export sideloadable iOS IPA (dist/FriendMusic-iOS-sideload.ipa) without App Store
  all        Run checks, export APK + IPA to dist/, and in-place install on connected devices
  --help     Show this help message

If run with no arguments, an interactive menu is displayed.
EOF
}

run_checks() {
  echo "🔍 Running flutter analyze & flutter test..."
  flutter pub get
  flutter analyze
  flutter test
}

install_ios_direct() {
  echo "📱 Detecting connected iOS devices..."
  local ios_id
  ios_id=$(flutter devices --machine | python3 -c "
import json, sys
devs = json.load(sys.stdin)
for d in devs:
    if d.get('targetPlatform', '').startswith('ios') and not d.get('emulator', False):
        print(d['id'])
        break
" || true)

  echo "🏗️  Building iOS release..."
  flutter build ios --release

  if [[ -n "$ios_id" ]]; then
    echo "📲 Installing in-place on iPhone ($ios_id) — preserving offline songs & data..."
    if xcrun devicectl device install app --device "$ios_id" build/ios/iphoneos/Runner.app; then
      echo "✅ Updated in-place on iPhone ($ios_id)! Existing downloads preserved."
    else
      echo "⚠️  devicectl failed, falling back to flutter install..."
      flutter install -d "$ios_id"
    fi
  else
    echo "⚠️  No physical iPhone connected via USB/Wi-Fi. Build completed at build/ios/iphoneos/Runner.app."
  fi
}

build_android_release() {
  echo "🤖 Building Android Release APK..."
  export GRADLE_OPTS="${GRADLE_OPTS:--Djava.net.preferIPv4Stack=true -Dorg.gradle.daemon=false -Xmx3G}"
  flutter build apk --release
  mkdir -p "$DIST_DIR"
  cp build/app/outputs/flutter-apk/app-release.apk "$DIST_DIR/FriendMusic-Android.apk"
  echo "✅ Android APK exported to: $DIST_DIR/FriendMusic-Android.apk"

  local android_id
  android_id=$(flutter devices --machine | python3 -c "
import json, sys
devs = json.load(sys.stdin)
for d in devs:
    if d.get('targetPlatform', '').startswith('android'):
        print(d['id'])
        break
" || true)

  local adb_bin=""
  if command -v adb >/dev/null 2>&1; then
    adb_bin="$(command -v adb)"
  elif [[ -n "${ANDROID_HOME:-}" && -x "$ANDROID_HOME/platform-tools/adb" ]]; then
    adb_bin="$ANDROID_HOME/platform-tools/adb"
  elif [[ -x "$HOME/Library/Android/sdk/platform-tools/adb" ]]; then
    adb_bin="$HOME/Library/Android/sdk/platform-tools/adb"
  fi

  if [[ -n "$android_id" ]]; then
    echo "📲 Installing in-place on Android device ($android_id) — preserving offline songs..."
    if [[ -n "$adb_bin" ]]; then
      "$adb_bin" -s "$android_id" install -r "$DIST_DIR/FriendMusic-Android.apk"
      echo "✅ Updated in-place on Android ($android_id)! Existing downloads preserved."
    else
      flutter install -d "$android_id"
    fi
  else
    echo "ℹ️  No Android device connected. Share $DIST_DIR/FriendMusic-Android.apk to install directly."
  fi
}

export_sideload_ipa() {
  echo "📦 Building sideloadable iOS IPA (no App Store required)..."
  flutter build ios --release --no-codesign
  mkdir -p "$DIST_DIR"
  local tmp_payload
  tmp_payload=$(mktemp -d)
  mkdir -p "$tmp_payload/Payload"
  cp -R build/ios/iphoneos/Runner.app "$tmp_payload/Payload/"
  (cd "$tmp_payload" && zip -qr "$DIST_DIR/FriendMusic-iOS-sideload.ipa" Payload)
  rm -rf "$tmp_payload"
  echo "✅ iOS IPA exported to: $DIST_DIR/FriendMusic-iOS-sideload.ipa"
  echo "   Install on any iPhone without App Store using Sideloadly / AltStore / SideStore."
}

CMD="${1:-}"

if [[ "$CMD" == "--help" || "$CMD" == "-h" ]]; then
  print_help
  exit 0
fi

if [[ -z "$CMD" ]]; then
  echo "Friend Music Release CLI"
  echo "1) Direct in-place install on connected iPhone (ios)"
  echo "2) Build & in-place install Android APK (android)"
  echo "3) Export sideloadable iOS .ipa (ipa)"
  echo "4) All (analyze + test + APK + IPA + in-place install)"
  read -r -p "Choose option [1-4]: " choice
  case "$choice" in
    1) CMD="ios" ;;
    2) CMD="android" ;;
    3) CMD="ipa" ;;
    4) CMD="all" ;;
    *) echo "Invalid option"; exit 1 ;;
  esac
fi

case "$CMD" in
  ios)
    run_checks
    install_ios_direct
    ;;
  android)
    run_checks
    build_android_release
    ;;
  ipa)
    run_checks
    export_sideload_ipa
    ;;
  all)
    run_checks
    build_android_release
    export_sideload_ipa
    install_ios_direct
    ;;
  *)
    print_help
    exit 1
    ;;
esac
