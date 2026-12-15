# Troubleshooting & Resolved Issues Log

This document records every technical issue encountered in this repository along with its root cause and verified solution, so future updates never hit the same blockers.

---

## 1. GitHub Actions Workflow Errors (`.github/workflows/release.yml`)

### Issue A: `Unrecognized named-value: 'secrets'` in step `if:`
- **Error**:
  ```text
  Invalid workflow file: .github/workflows/release.yml
  Unrecognized named-value: 'secrets'. Located at position 1 within expression: secrets.IOS_P12_BASE64 != ''
  ```
- **Root Cause**: GitHub Actions does **not** allow referencing the `secrets` context directly inside a step-level `if:` condition.
- **Solution**:
  - Either omit optional undefined secrets when building a sideloadable `.ipa` (`flutter build ios --release --no-codesign`), **or** pass secrets via `env:` and check them inside bash (`if [[ -n "${IOS_P12_BASE64:-}" ]]; then ... fi`) instead of `if:`.

### Issue B: `The expression is not closed. An unescaped ${{ sequence was found...`
- **Error**:
  ```text
  The expression is not closed. An unescaped ${{ sequence was found, but the closing }} sequence was not found.
  ```
- **Root Cause**: In an unquoted YAML value like:
  `name: Friend Music ${{ ... format('v1.0.0 (Build #{0})', github.run_number) }}`
  the space followed by `#` (` #`) is parsed by YAML as an **inline comment**, truncating the rest of the expression before `}}`.
- **Solution**:
  - Always wrap GitHub Actions expressions in quotes (`"..."`) **and** avoid unquoted ` #` inside expressions (use `Build {0}` instead of `Build #{0}`).
  - Verify YAML parsing locally before pushing:
    ```bash
    ruby -ryaml -e "p YAML.load_file('.github/workflows/release.yml')"
    ```

### Issue C: `Context access might be invalid: IOS_P12_BASE64` (Warning)
- **Root Cause**: The GitHub Actions IDE linter warns whenever `secrets.*` is referenced in a workflow for secrets that are not configured in GitHub Repository Settings.
- **Solution**: Keep the default workflow secret-free for sideloadable `.ipa` builds (`flutter build ios --release --no-codesign`). If paid Ad-Hoc signing is added later, first create `IOS_P12_BASE64`, `IOS_P12_PASSWORD`, `IOS_PROVISION_PROFILE_BASE64`, and `APPLE_TEAM_ID` in **GitHub → Settings → Secrets and variables → Actions**.

---

## 2. Git Push `403 Permission Denied`

### Issue: `remote: Permission to MrManavRamani-Flutter/music_player.git denied to <other_user>`
- **Root Cause**: macOS Keychain / Git credential helper is cached with a different GitHub username than the repository owner (`MrManavRamani-Flutter`).
- **Solution**:
  - Re-authenticate GitHub credentials for `MrManavRamani-Flutter` (`gh auth login` or update macOS Keychain `github.com` entry), or push from an IDE / GitHub Desktop signed in as `MrManavRamani-Flutter`.

---

## 3. Flutter 3.50 / Dart 3.14 Migration Issues

### Issue A: `'package:flutter/material.dart' is deprecated`
- **Root Cause**: Flutter `3.47+` / `3.50.1` separated Material into `package:material_ui/material_ui.dart`.
- **Solution**: Add `material_ui: ^1.14.0` to `pubspec.yaml` and replace `import 'package:flutter/material.dart';` with `import 'package:material_ui/material_ui.dart';`.

### Issue B: `DioExceptionType.transformTimeout` non-exhaustive switch
- **Root Cause**: `dio 5.11.x` added `DioExceptionType.transformTimeout`.
- **Solution**: Include `case DioExceptionType.transformTimeout:` alongside other timeout cases in `lib/core/api_service.dart`.

### Issue C: `Connectivity().checkConnectivity()` return type change
- **Root Cause**: `connectivity_plus` v6+/v7+ returns `Future<List<ConnectivityResult>>` instead of `Future<ConnectivityResult>`.
- **Solution**: Check `results.isNotEmpty && !results.contains(ConnectivityResult.none)`.

### Issue D: `withOpacity` deprecation warnings
- **Solution**: Replace `.withOpacity(x)` with `.withValues(alpha: x)`.

---

## 4. iOS & Android Audio / Background / Storage Issues

### Issue A: Music stops when iPhone screen locks or goes to background
- **Root Cause**: Missing `UIBackgroundModes` (`audio`) in `ios/Runner/Info.plist` and missing `just_audio_background` + `AudioSession` `.playback` configuration.
- **Solution**:
  1. Add `<key>UIBackgroundModes</key><array><string>audio</string></array>` in `ios/Runner/Info.plist`.
  2. Initialize `JustAudioBackground.init(...)` and configure `AudioSession.instance` for `AVAudioSessionCategory.playback` with `allowAirPlay | allowBluetoothA2dp` in `lib/main.dart`.
  3. Pass `MediaItem` tags to `AudioSource.uri(..., tag: ...)` / `AudioSource.file(..., tag: ...)` in `lib/providers/player_provider.dart`.
  4. On Android, extend `AudioServiceActivity` in `MainActivity.java` and declare `AudioService` (`foregroundServiceType="mediaPlayback"`) + `MediaButtonReceiver` in `AndroidManifest.xml`.

### Issue B: Android 13+ storage download blocked by `Permission.storage`
- **Root Cause**: `Permission.storage` is always denied on Android 13+ (API 33+), even though app-specific external storage (`getExternalStorageDirectory()`) requires **no runtime storage permission**.
- **Solution**: Save downloads to app-specific `MusicDownloads` via `getExternalStorageDirectory()` / `getApplicationDocumentsDirectory()` without blocking on `Permission.storage`.

### Issue C: `flutter install -d <iphone>` fails if `.app` not built yet
- **Root Cause**: `flutter install` requires `build/ios/iphoneos/Runner.app` to exist first.
- **Solution**: Always run `flutter build ios --release` before `flutter install -d <device_id>` (automated inside `./scripts/release_cli.sh ios`).

### Issue D: App freezes on iOS `LaunchScreen` (`AVAudioSession NSOSStatusErrorDomain Code=-50`)
- **Root Cause**:
  1. Passing `.allowBluetoothA2DP` or `.allowAirPlay` with `AVAudioSession.Category.playback` throws `NSOSStatusErrorDomain Code=-50` (`paramErr`) on iOS (`.playback` already supports Bluetooth A2DP & AirPlay with `options: []`).
  2. Calling `await session.configure(...)` / `await JustAudioBackground.init(...)` **before `runApp()`** in `main()` caused an unhandled exception / stall before Flutter could render any widget, freezing the app on `LaunchScreen.storyboard`.
- **Solution**:
  1. Keep `main()` strictly synchronous (`WidgetsFlutterBinding.ensureInitialized(); runApp(const FriendMusicApp());`).
  2. Move `JustAudioBackground.init(...)`, `AudioSession.configure(const AudioSessionConfiguration.music())`, `AudioRouteService.init()`, and `LibraryProvider.init()` inside `SplashScreen` wrapped in `try/catch` + `.timeout(Duration(seconds: 2))`.
  3. Use `try session.setCategory(.playback, mode: .default, options: [])` in `ios/Runner/AppDelegate.swift` for auto/Bluetooth mode.
