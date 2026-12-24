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

### Issue D: GitHub Actions Android APK (`Gradle 8.12.0 < 9.3.1` & `compileSdk 37`) & iOS IPA Build Failures
- **Root Causes**:
  1. Flutter `3.50.1` rejects Gradle `< 9.3.1` (`Your project's Gradle version (8.12.0) is lower than Flutter's minimum supported version of 9.3.1`) and recommends Gradle `9.5.0` + AGP `9.3.1` + KGP `2.4.20` (`Java 17+`).
  2. `permission_handler_android` (`14.2.1`) requires **`compileSdk = 37`**, whereas `flutter.compileSdkVersion` evaluated to `36`, causing `:app:checkReleaseAarMetadata` to fail on Android release APK builds.
  3. `android/gradle.properties` requested `-Xmx8G -XX:MaxMetaspaceSize=4G`, exceeding the **7 GB** RAM on `ubuntu-latest` runners during R8 release builds.
  4. `android/.gitignore` excluded `gradlew` and `gradle-wrapper.jar`, and `ios/Podfile` left `platform :ios, '15.0'` commented out.
- **Solution**:
  - Set `compileSdk = 37` in `android/app/build.gradle.kts` (verified locally with `flutter build apk --release`: `app-release.apk`, `64.0MB`).
  - Upgraded `gradle-wrapper.properties` to `gradle-9.5.0-bin.zip`, `android/settings.gradle.kts` to AGP `9.3.1` + Kotlin `2.4.20`, and `android/app/build.gradle.kts` to `JavaVersion.VERSION_17` + `JvmTarget.JVM_17`.
  - Updated `android/gradle.properties` to `-Xmx3G -XX:MaxMetaspaceSize=1G -Dfile.encoding=UTF-8` with `builtInKotlin=false` / `newDsl=false`, and tracked `gradlew` + `gradle-wrapper.jar`.
  - Enabled `platform :ios, '15.0'` in `ios/Podfile` and updated `.github/workflows/release.yml` to accept Android SDK licenses cleanly, use Java 21, Flutter `3.50.1`, `GRADLE_OPTS="-Dorg.gradle.daemon=false -Xmx3G"`, and explicit `pod install --repo-update`.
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

### Issue C: `flutter install -d <iphone>` uninstalls the app & wipes downloaded songs
- **Root Cause**: `flutter install` runs an uninstall-then-install flow on iOS (`Uninstalling old version...`), which deletes the app's `Documents/MusicDownloads/` container on every release install.
- **Solution**: Always install updates **in-place** using `xcrun devicectl device install app --device <udid> build/ios/iphoneos/Runner.app` on iOS and `adb -s <id> install -r <apk>` on Android (automated in `./scripts/release_cli.sh`), which preserves all downloaded songs, thumbnails, lyrics, favorites, and settings across updates.

### Issue D: App freezes on iOS `LaunchScreen` (`AVAudioSession NSOSStatusErrorDomain Code=-50`)
- **Root Cause**:
  1. Passing `.allowBluetoothA2DP` or `.allowAirPlay` with `AVAudioSession.Category.playback` throws `NSOSStatusErrorDomain Code=-50` (`paramErr`) on iOS (`.playback` already supports Bluetooth A2DP & AirPlay with `options: []`).
  2. Calling `await session.configure(...)` / `await JustAudioBackground.init(...)` **before `runApp()`** in `main()` caused an unhandled exception / stall before Flutter could render any widget, freezing the app on `LaunchScreen.storyboard`.
- **Solution**:
  1. Keep `main()` strictly synchronous (`WidgetsFlutterBinding.ensureInitialized(); runApp(const FriendMusicApp());`).
  2. Move `JustAudioBackground.init(...)`, `AudioSession.configure(const AudioSessionConfiguration.music())`, `AudioRouteService.init()`, and `LibraryProvider.init()` inside `SplashScreen` wrapped in `try/catch` + `.timeout(Duration(seconds: 2))`.
  3. Use `try session.setCategory(.playback, mode: .default, options: [])` in `ios/Runner/AppDelegate.swift` for auto/Bluetooth mode.

---

## 5. Search, Category Tabs & Pagination Issues

### Issue A: Category tabs showing 0 or 1 song (e.g., `India Superhits Top 50`, `Trending Today`)
- **Root Cause**: `/api/search/songs` only matches individual song titles—so chart/playlist names like `"India Superhits Top 50"` return `0` songs and `"Trending Today"` returns only `1` song.
- **Solution**: Implemented `MusicRepository.searchSongsRich()` which automatically falls back to `/api/search/playlists` + `/api/playlists?id=...&limit=20` (and `/api/songs/{id}/suggestions` if still < 10 songs), ensuring every tab returns 10–20+ songs.

### Issue B: Pagination returning duplicate songs (`page=0` == `page=1`)
- **Root Cause**: The JioSaavn API uses **1-based pagination** (`page=1`, `page=2`, ...). Passing `page=0` returns the exact same songs as `page=1`, causing follow-up batch requests to deduplicate all results to zero.
- **Solution**: Standardized all `ApiService`, `MusicRepository`, and `SearchProvider` pagination to **1-based indexing** (`page >= 1`), fetching 10 songs on page 1, topping up to 20 songs on page 2, and loading 15 more per page on scroll.

### Issue C: Switching category tabs showed previous tab's songs & Pull-to-Refresh didn't fetch fresh data
- **Root Cause**:
  1. `SearchProvider` kept previous tab's `songs` in memory while loading a non-cached tab, and treated tiny `< 10` song caches as valid.
  2. `ApiService._memoryCache` cached empty `0`-result responses, and `refresh()` did not clear the memory cache or force `useCache: false`.
  3. `RefreshIndicator` wrapped non-scrollable `Center` widgets when empty/errored, disabling pull-to-refresh gestures.
- **Solution**:
  1. Clear `songs = []` immediately when switching to an uncached tab, and ignore stale caches under 10 songs.
  2. Only cache non-empty responses in `ApiService`, and have `refresh()` clear memory cache + pass `forceRefresh: true` (`useCache: false`).
  3. Use `AlwaysScrollableScrollPhysics` on empty/error `ListView` states in `HomeScreen`.

### Issue D: Stopping & resuming auto-download restarted tracks from 0%
- **Root Cause**: Cancelling `Dio.download` deleted the partially downloaded `.mp3` file on `CancelToken.isCancel`, forcing `Resume` to re-download the entire track from byte `0` and wasting mobile data.
- **Solution**: Implemented `.mp3.part` + `.part.meta` streaming with HTTP `Range: bytes=<offset>-` (`206 Partial Content`) in `DownloadService._downloadWithResume`. Stopping keeps partial bytes intact; resuming prioritizes `.part` tracks and continues from their exact saved byte percentage.

### Issue E: Full Audit Fixes (Playback, Lyrics, Sync, Storage & UI Stability)
- **Shuffle Desync on New Queue (`PlayerProvider.setQueue`)**: Calling `setQueue` reset `isShuffling = false` in Dart without disabling shuffle on `just_audio`, leaving playback shuffled. **Fix**: Explicitly call `await _player.setShuffleModeEnabled(false)`.
- **Ear Care Gain Override on Audio Ducking & Skips (`PlayerProvider`)**: Ending `AudioInterruptionType.duck` reset volume to `1.0` instead of `_targetPlaybackGain` (`0.78`), and `next()` / `previous()` bypassed `_playWithSoftFade()`. **Fix**: Restored `_targetPlaybackGain` after ducking and routed `next()`/`previous()` through `_playWithSoftFade()`.
- **Hinglish Lyrics Re-Translation Delay & Word Mangle (`LyricsService`)**: Romanized Hindi lyrics from LRCLIB lacked Devanagari, causing `Hinglish` mode to round-trip through Google Translate (`Hindi` → `Hinglish`). **Fix**: Added `_isAlreadyRomanHindi` marker/language detection to preserve native Hinglish lyrics instantaneously.
- **Imprecise Lyric Auto-Scroll Drift (`PlayerScreen` & `SyncedLyricsSheet`)**: Hardcoded `64px` / linear-fraction scroll offsets drifted on multi-line wrapped lyrics. **Fix**: Switched both readers to `GlobalKey` + `Scrollable.ensureVisible(alignment: 0.36)`.
- **Legacy Offline Mismatch & Repeated Lyrics Retries (`DownloadService`)**: Generic legacy filenames like `Trending.mp3` matched unrelated songs during backfill and missing-lyrics tracks retried sequentially every launch. **Fix**: Added `_genericTrackNames` exclusion, session `_attemptedAssetRepairKeys` dedup, and 2-way batched backfill.
- **Android Hardware Volume Sync (`MainActivity.java`)**: Physical volume key presses didn't live-update the Flutter slider on Android. **Fix**: Added a `Settings.System.CONTENT_URI` `ContentObserver` emitting `onVolumeChanged` + Ear Care headphone clamping.
- **SongTile Dynamic Type Overflow, Blank Search Clear & Unbounded Storage**: Fixed `SizedBox(height: 76)` overflow via `ConstrainedBox(minHeight: 74)`, made `SearchProvider.clearSearch()` reload Trending feed, pruned `_songsById` persistence to active favorites/recent/offline tracks, and synced dynamic bottom padding via `ThemeProvider.navCollapsed`.

### Issue F: Play Mix Song-Change Freeze, Inconsistent Startup Speed & Android UI Jank
- **"Play Mix" Locked Next / Previous / Song Switching (`await _player.play()` Deadlock)**:
  - **Root Cause**: In `just_audio` on Android (`AudioPlayer.java`), `play()` completes its Future only when playback finishes, pauses, or stops — NOT when audio begins playing. Awaiting `_playWithSoftFade()` (`await _player.play()`) inside `PlayerProvider.setQueue` and `playAtIndex` left `loading = true` for the entire song, froze `Navigator.push(PlayerScreen)`, and disabled Next/Prev buttons (`if (loading) return` / `provider.loading ? null`). Additionally, when any track hit a 403/404 CDN error, ExoPlayer dropped to `ProcessingState.idle` where `seekTo(index)` silently no-oped, locking track changes until app restart.
  - **Solution**: Stopped awaiting `_player.play()` (`_startPlaybackNonBlocking()`), added monotonic `_playbackRequestId` cancellation guard across async playback calls, added `PlayerProvider.playMix()` (shuffled mix queue with immediate `PlayerScreen` navigation), tuned `playAtIndex` to rebuild `_player.setAudioSources` whenever `_player.processingState == ProcessingState.idle` or lengths mismatch, subscribed to `_player.errorStream` with automatic URL refresh (`getSongById`), lower-bitrate fallback (`160`/`96`), and auto-skip recovery (up to 3 hops). Removed `loading` lockouts on Next/Prev buttons in `PlayerScreen`.
- **Inconsistent Song Startup Latency ("Fast Sometimes, Slow Sometimes")**:
  - **Root Cause**: `AndroidLoadControl` defaulted to `2500ms` playback buffer (`5000ms` rebuffer), `smoothFadeIn` started at `0.08` (8% nearly inaudible), `MainActivity.applyAndroidRoute` unconditionally toggled `AudioManager` modes, and `LibraryProvider.syncDefaultTrendingOffline` ran 2 concurrent MP3 downloads starving playback bandwidth.
  - **Solution**: Tuned `AndroidLoadControl` (`550ms` initial / `1100ms` rebuffer) + `DarwinLoadControl(automaticallyWaitsToMinimizeStalling: false)`, raised soft fade floor to `42%` target over `240ms`, skipped redundant `AudioManager` resets in `auto` mode, and switched trending auto-sync to 1 gentle worker that yields briefly (`pauseTrendingBrieflyForPlayback`) when user starts streaming.
- **Slow Android Data Loading & Main-Thread UI Jank**:
  - **Root Cause**: `SplashScreen` initialized providers sequentially and woke the API last; `SearchProvider.loadLocalCache()` showed Trending songs under a restored non-trending `last_query`; `SharedPreferences` stored bulky 30-song query caches; `MusicRepository.searchSongsRich` ran up to 5 sequential HTTP requests (`limit: 10` -> playlists -> details -> suggestions -> page 2); and `SongArtwork` / `LibraryProvider` / `DownloadsBody` ran synchronous `File.existsSync()` / `file.length()` on every rebuild while unthrottled download progress rebuilt the entire `IndexedStack`.
  - **Solution**: Parallelized `SplashScreen` boot steps (`warmUp()` first, 450ms floor), moved per-query feeds to `feed_cache_v1` JSON files with 10-min freshness TTL (`CachedFeedResult`) + Quick Picks background pre-warming, fetched 20 tracks + parallel playlist search on Page 1, removed `existsSync()` from `SongArtwork.build()` & `LibraryProvider` lookups, added `cacheWidth`/`memCacheWidth` thumbnail resizing, cached offline file sizes in memory, throttled download progress notifications (`>= 2%` or `>= 140ms`), and avoided same-title download path collisions.

### Issue G: Android 13–15 Release APK `AudioService` `IllegalArgumentException` (Missing Notification/CustomAction Icons)
- **Error**: `java.lang.IllegalArgumentException: You must specify an icon resource id to build a CustomAction` inside `com.ryanheise.audioservice.AudioService` on Android 13+ release builds.
- **Root Cause**: `audio_service` resolves `@drawable/audio_service_*` media control icons at runtime via `getResources().getIdentifier(...)`. Android R8 resource shrinking in release builds removed unreferenced `audio_service_*` PNG drawables, causing `PlaybackStateCompat.CustomAction` and lock-screen/Bluetooth media notifications to fail on Android 13–15.
- **Solution**: Added `android/app/src/main/res/raw/keep.xml` (`tools:keep="@drawable/audio_service_*,@drawable/ic_notification,@mipmap/ic_launcher,@mipmap/launcher_icon"`) to preserve all media control and launcher icons in R8 release builds.

### Issue H: Download CDN `404` / URL Mismatch Corruption, Java Deprecation & Release Keystore Config
- **Download `404` / `.mp3.part` Mismatch**: Single-bitrate download failed on HTTP `404`/`403` CDN links without trying lower bitrates (`160`/`96`) or refreshing via `getSongById`, and resuming partial bytes onto a fallback bitrate URL risked file corruption. **Solution**: Added `Song.audioCandidatesFor(...)`, multi-candidate + `getSongById` download retry in `DownloadService.downloadSongComplete`, and `'url'` verification in `.mp3.part.meta`.
- **Android Java Deprecation Note (`setSpeakerphoneOn`)**: Calling legacy `AudioManager` speakerphone APIs unconditionally on Android 12+ (`API 31+`) produced `javac` deprecation notes. **Solution**: Isolated legacy speaker fallback to `@SuppressWarnings("deprecation") applyLegacyRouteFallback` only when `SDK_INT < Build.VERSION_CODES.S` in `MainActivity.java`.
- **Play Store Release Signing**: Hardcoded debug signing in `android/app/build.gradle.kts` replaced with conditional `android/key.properties` loading (`android/key.properties.example` provided; cleanly falls back to debug signing when `key.properties` is absent so CI/local sideloading never breaks).

### Issue I: Lyrics Lagging Behind Song Playback ("Gana Aage, Lyrics Piche")
- **Root Causes**:
  1. `PlayerScreen._scrollLyricToCenter` & `SyncedLyricsSheet._maybeAutoScroll` marked `_lastScrolledLyricIdx = activeIdx` **before** checking `ctx != null` in `ListView.builder` — so whenever swiping to Lyrics mid-song or seeking forward left the active row offscreen (`ctx == null`), auto-scroll aborted permanently until manual scroll.
  2. `LyricsService.resolveLyricsForSong` stopped early if plain un-timed `song.lyrics` was cached, never upgrading offline tracks to true synced LRC; `/api/search` ignored track duration mismatch; and `parseLines` dropped `[offset:ms]` tags and multi-timestamp lines (`[00:20.00][01:30.00] Chorus`), stretching plain-text Auto-Sync up to `9s/line` on long songs.
- **Solution**:
  - Added offscreen `ScrollController` jump fallback before centering with `Scrollable.ensureVisible` (`220ms`) and reset scroll lock on page swipe.
  - Upgraded `LyricsService` to preserve LRC upgrades over cached plain text, score LRCLIB search results by closest `duration` (`<= 18s`), parse `[offset:ms]` + multi-timestamp choruses chronologically, pace plain Auto-Sync realistically by word count (`1.8s–4.8s/line`) with `+150ms` visual lead, and added persistent per-song `-0.5s` / `+0.5s` Live Sync nudge controls in `PlayerScreen` & `SyncedLyricsSheet`.

---

## 6. Features Added vs. Removed / Replaced

### Active & Added Features
- Musical animated `SplashScreen` with parallelized 3-step startup (`0% → 100%`) + early API warmup and non-blocking `HomeScreen` background sync.
- 4-tab Neon Concert Shell (`Discover`, `Playlists`, `Favorites`, `Offline`), 2-column `PlaylistsHubView`, and `SettingsScreen` with 4 live **Concert Theme Presets**, **AMOLED Pure Black** mode, **Audio Quality** (`320`/`160`/`96 kbps`), and storage/cache management.
- Separate **Downloading (Active Queue)** and **Downloaded (Completed)** lists in Offline Vault, plus persistent **Stop / Resume Auto-Download** toggles.
- Fast 1-based progressive `SearchProvider` (single-roundtrip 20-song fetch + parallel Playlist/Suggestions enrichment + Quick Picks pre-warming + file-backed 10-min TTL feed cache).
- **Resilient Queue & True Shuffled Play Mix (`PlayerProvider.playMix`)**: Instant UI navigation, non-blocking playback startup, fast `AndroidLoadControl` (`550ms` start buffer), monotonic request cancellation, `idle` recovery, and automatic expired-URL refresh / quality fallback / skip recovery.
- **5-Band Studio Equalizer & Deep Bass Boost (`EqualizerSheet`)**: Hardware Android `Equalizer` + `BassBoost` DSP with 6 curated presets (*Flat*, *Bass Boost*, *Concert Stage*, *Vocal Clear*, *Late Night Soft*, *Pop / EDM*) + persistent custom bands and Ear Care safety ceiling.
- **Resume Last Song State (`last_playback_v1.json`)**: Saves active queue, track index, and timestamp on track switch, periodic playback ticks, and app lifecycle backgrounding so users can resume right where they left off.
- **Custom User Playlists Builder (`CustomPlaylistScreen` & `LibraryProvider`)**: Create, rename, delete, drag-reorder, and build personal playlists from Discover, Favorites, or Offline Vault.
- **Dynamic Album-Art Adaptive Colors (`PaletteService`)**: Fast zero-dependency 24x24 pixel palette extraction tinting `PlayerScreen` & `MiniPlayer` smoothly per track.
- Real byte-level API & download progress percentages (`ApiProgress` + `DownloadService`).
- Permanent offline storage (`Documents/MusicDownloads/`: `.mp3` + `thumbs/*.jpg` + `lyrics` + `offline_catalog_v1.json`) with zero re-downloads and offline hydration across UI.
- Priority Favorites (`FavoritesScreen` + Home top strip) & 3-play auto-download.
- Top 25 trending background offline sync (auto-pauses on custom user search and resumes cleanly).
- Hardware AirPods / Buds Next, Previous, Volume sync (`setAudioSources` + `MPVolumeView` / `AudioManager`), multi-device Audio Output selector, background lock-screen playback, and smart CallKit / AudioFocus call auto-pause & auto-resume.
- **Auto-Fetched Original Synced Karaoke Lyrics (`LyricsService` via `LRCLIB` + JioSaavn)**: Displays authentic original lyrics cleanly with real-time neon fill (`ShaderMask`), automatic synthetic beat timings (`AUTO SYNC`) for plain-text lyrics without timestamps, `GlobalKey` auto-scroll centering, tap-to-seek, and 1-tap **Copy Lyrics**.
- **Ear Care & Soft Sound Mode**: Soft gain profile (`0.78`), smooth `240ms` soft fade-in on play/resume, automatic Bluetooth/wired headphone safe volume cap (`45%–100%` in Settings), and Android hardware EQ high-frequency softening (`>= 3.5 kHz` at `-4 dB`).
- **Responsive Landscape UI & Auto-Hide Side Nav Pill**: 3-column full-height rotated layout (`Left Header Rail | Middle Content | Right Nav Rail`) in `HomeScreen`, 2-column Lyrics & Player Studios in `PlayerScreen`, automatic scroll-triggered collapse of Nav into a tappable right-edge Side Floating Pill, dynamic tab bottom padding via `ThemeProvider.navCollapsed`, `SmartMarqueeText`, and batched `DownloadService.repairMissingOfflineAssets` thumbnail/metadata backfill.
- **Smart Sleep Timer & Playback Speed (`SleepSpeedSheet`)**: Countdown timers (`10m`–`60m` or `End of Track`) with 3-second fade-out before pausing + `0.75x`–`1.5x` speed control.
- **Drag-and-Drop Queue Reordering & Long-Press Song Actions**: `ReorderableListView` queue sheet (`PlayerProvider.moveQueueItem`), `Play Next` (`enqueueNext`), and `SongActionsSheet`.
- **Recently Played History & Listening Insights**: Persisted 25-track `recentlyPlayed` FIFO + `totalPlaysCount` / `totalMinutesListened` strip inside `FavoritesBody`.
- **Theme-Matched 1-Second SnackBars (`showAppSnackBar`)**: Auto-dismiss notifications clearing queued toasts immediately.
- Post-startup & just-in-time `PermissionService`.
- Local CLI (`scripts/release_cli.sh`) & GitHub Actions workflow (`.github/workflows/release.yml`).

### Removed / Replaced Items
- **Removed dependencies (`http`, `flutter_spinkit`, `intl`, `uuid`, `translator`)**: Replaced `http` with `dio`, and removed `translator` plus **Hinglish / Hindi / English** lyric translation & language-chip switching so only authentic **Original** lyrics display without translation latency, word mangling, or extra UI clutter.
  - Replaced translation step with **Auto-Timing Generation** (`isEstimated`) for plain original lyrics + 1-tap Copy Lyrics.
- **Replaced deprecated APIs**:
  - `package:flutter/material.dart` → `package:material_ui/material_ui.dart`
  - `.withOpacity(...)` → `.withValues(alpha: ...)`
  - `Share.shareXFiles(...)` → `SharePlus.instance.share(ShareParams(...))`
  - Single-track `setAudioSource(...)` → Full-queue `setAudioSources(...)` (to enable hardware Buds/Lock-Screen Next & Previous).
  - 0-based `page=0` pagination → 1-based `page=1` pagination.
  - Pre-`runApp()` async awaits in `main()` → Non-blocking initialization inside `SplashScreen`.
  - Temporary/single-file download checks → Permanent `offline_catalog_v1.json` with ID & name deduplication.
  - Legacy commented-out duplicate code blocks in `song.dart`, `api_service.dart`, `home_screen.dart`, and `player_screen.dart` removed.
  - Endless 50-item horizontal `CategoryChips` strip (`lib/widgets/category_chips.dart`) removed and replaced with a compact Vibe Bar + `PlaylistsHubView` grid (`lib/widgets/playlists_hub_view.dart`) to eliminate horizontal scrolling.
  - Fixed pixel/fraction lyric auto-scroll estimators removed in favor of exact `GlobalKey` + `Scrollable.ensureVisible` centering (prevents long-line drift on wrapped lines).
  - Unbounded `SharedPreferences` serialization of 1-play songs removed and replaced with pruned persistence (favorites + 2+ plays + recent 25 + offline catalog) so startup stays fast.
  - Blank-screen clear on search removed; `clearSearch()` reloads the default Trending feed automatically.
