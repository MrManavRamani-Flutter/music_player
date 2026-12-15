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
  ios        Build iOS Release and direct-install on connected iPhone
  android    Build Android Release APK (dist/FriendMusic-Android.apk) & install if connected
  ipa        Export sideloadable iOS IPA (dist/FriendMusic-iOS-sideload.ipa) without App Store
  all        Run checks, export APK + IPA to dist/, and direct-install on connected devices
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
    echo "📲 Installing directly on iPhone ($ios_id)..."
    flutter install -d "$ios_id"
    echo "✅ Installed directly on iPhone ($ios_id)!"
  else
    echo "⚠️  No physical iPhone connected via USB/Wi-Fi. Build completed at build/ios/iphoneos/Runner.app."
  fi
}

build_android_release() {
  echo "🤖 Building Android Release APK..."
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

  if [[ -n "$android_id" ]]; then
    echo "📲 Installing APK on Android device ($android_id)..."
    flutter install -d "$android_id"
    echo "✅ Installed on Android ($android_id)!"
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
  echo "1) Direct install Release on connected iPhone (ios)"
  echo "2) Build & install Android Release APK (android)"
  echo "3) Export sideloadable iOS .ipa (ipa)"
  echo "4) All (analyze + test + APK + IPA + direct install)"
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

