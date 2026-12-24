<div align="center">

# 🎵 Friend Music

**A Next-Gen Flutter Music Streaming, Offline Vault & Hardware-Ready Audio Player**

![Flutter](https://img.shields.io/badge/Flutter-3.50.1-02569B?style=for-the-badge&logo=flutter&logoColor=white)
![Dart](https://img.shields.io/badge/Dart-3.14.0-0175C2?style=for-the-badge&logo=dart&logoColor=white)
![Platform](https://img.shields.io/badge/Platform-iOS%20%7C%20Android-7C4DFF?style=for-the-badge)
![UI](https://img.shields.io/badge/Theme-Neon%20Concert%20%7C%20AMOLED-FF2E93?style=for-the-badge)

*Stream instantly, sync offline with cover art & lyrics, control from AirPods/Earbuds, and customize live concert themes.*

</div>

---

## ✨ Key Highlights

| Pillar | What You Get |
| :--- | :--- |
| 🎨 **Neon Concert Glass UI** | Slim frosted-glass AppBar, **3-column full-height Rotated Layout** (*Left Header Rail \| Middle Data \| Right Nav Rail*), **auto-hide Bottom Nav → Side Floating Pill** on scroll, theme-matched **1s SnackBars**, and `NeonPulseLoader` |
| 🎭 **Live Themes & Dynamic Art** | **4 Concert Presets** (*Obsidian Neon*, *Cyber Ocean*, *Solar Flare*, *Emerald Pulse*), **Dynamic Album-Art Colors**, **AMOLED Pure Black** mode, and audio quality selector |
| ⚡ **Fast Smart Discovery** | Single-roundtrip 20-song fetches with **parallel Playlist fallback**, file-backed TTL disk cache + Quick Picks pre-warming, **Custom Playlists Builder**, and real byte-level `%` progress |
| ⬇️ **Permanent Offline Vault** | Separate **Downloading (Active Queue)** and **Downloaded (Completed)** lists, **Stop / Resume** auto-download anytime, zero-jank cached file metadata, and permanent `.mp3` + cover art + lyrics storage |
| 🎧 **Pro Audio, EQ & Resume** | **5-Band Studio Equalizer & Deep Bass Boost**, **Resume Last Song** (auto-restores queue & timestamp), **AirPods/Buds** controls, `550ms` fast buffer, **Play Mix**, and **smart call auto-pause/resume** |

---

## 🚀 Feature Breakdown

### 1. Musical Splash & Instant Launch
- **Animated Equalizer Splash (`SplashScreen`)**: Bouncing 9-bar musical wave animation with 3 parallelized startup steps (`0% → 100%`) + immediate API warm-up completing in ~0.5 seconds.
- **Non-Blocking Home Sync**: Splash screen never waits on remote APIs; `HomeScreen` loads cached tracks immediately (`0 ms` via file-backed TTL cache) and refreshes silently only when stale.
- **Post-Startup & Just-In-Time Permissions**: Startup never blocks on permission dialogs—notification permission is asked once after `HomeScreen` opens, while Bluetooth & download permissions are requested only when using those features.

### 2. Discovery, Search & Zero-Scroll Playlists
- **2-Column Playlists Hub (`PlaylistsHubView`)**: Organized into *Top Charts & Curated Playlists*, *Moods, Vibes & Genres*, and *Star Artists Radio* with instant text filtering.
- **Smart Playlist Fallback (`MusicRepository.searchSongsRich`)**: Chart/playlist queries (like *India Superhits Top 50* or *Trending Today*) automatically resolve via `/search/playlists` + `/playlists` so every tab loads **10–20+ tracks**.
- **Real API Progress (`ApiProgress`)**: Byte-level `Dio` receive progress (`%` / KB received), 300 ms debounced search, `CancelToken` race-condition protection, and pull-to-refresh cache bypass.

### 3. Offline Vault, Auto-Sync & Hydration
- **Separate Queues (`DownloadsBody`)**:
  - **Downloading (`Active`)**: Track-by-track progress bar, `%` readout, queued status, and individual cancel buttons.
  - **Downloaded (`Completed`)**: Local cover art (`Image.file`), saved **Lyrics** viewer, file sizes, Play Offline, Share, and Delete.
- **Permanent Storage & Update-Safe Installs**: Audio, cover art, and lyrics live in permanent `MusicDownloads/` storage, and `release_cli.sh` uses in-place `devicectl` / `adb install -r` upgrades so installing a new release **never wipes existing downloads**. Deleting a track from Offline Vault cleanly removes it from Disk, Catalog, Queue, Favorites, and Search state.
- **Byte-Resumable Stop & Resume (`Range: bytes=...`)**: Downloads stream into `.mp3.part` files; pausing/stopping auto-download preserves downloaded bytes on disk so resuming continues from the exact saved percentage (e.g. `64% → 100%`) without wasting mobile data.
- **Zero Re-Downloads, Backfill & Hydration**: Downloaded songs automatically hydrate matching search/favorite/queue results (`localPath`, `localImagePath`, `lyrics`). `DownloadService.repairMissingOfflineAssets` automatically backfills missing cover thumbnails (`thumbs/*.jpg` across fallback resolutions) and metadata for legacy `.mp3` files.
- **Priority Favorites (`FavoritesScreen`)**: Tracks played `2+` times or ❤️ starred are ranked by listen count; songs played `3+` times auto-download with cover art & lyrics.

### 4. Pro Audio Player, Auto Synced Lyrics, Ear Care & Call Handling
- **Full-Queue Hardware Controls & Drag Reorder**: `just_audio` `setAudioSources` + `just_audio_background` enables AirPods/Earbuds **Next / Previous**, Lock-Screen artwork, real-time two-way **System Volume Sync** (`MPVolumeView` on iOS + `ContentObserver` on Android), plus **Drag-and-Drop Queue Reordering**, **Play Next**, and long-press **Song Actions**.
- **Sleep Timer & Playback Speed (`SleepSpeedSheet`)**: Set countdown sleep timers (`10m`–`60m` or *End of Track*) with a **smooth 3s volume fade-out** before pausing, and tune playback speed (`0.75x` – `1.5x`).
- **5-Band Studio Equalizer & Deep Bass Boost (`EqualizerSheet`)**: Customize 5 frequency bands (`60 Hz – 14 kHz`) and Bass Boost (`0%–100%`) with 6 presets (*Flat*, *Bass Boost*, *Concert Stage*, *Vocal Clear*, *Late Night Soft*, *Pop / EDM*) backed by Android hardware DSP + Ear Care high-frequency protection.
- **Dynamic Album-Art Adaptive Colors (`PaletteService`)**: Extracts dominant & vibrant accent colors from each track's cover to smoothly tint the **PlayerScreen** backdrop, vinyl halo, progress bar, karaoke lyrics fill, and **MiniPlayer**.
- **Resume Last Song & Custom Playlists Builder**: Persists active queue + exact playback second across restarts (cold-restoring cleanly in paused-ready state), and lets users create, rename, reorder, and mix custom playlists (`CustomPlaylistScreen` + `PlaylistsHubView`).
- **Recently Played & Listening Insights**: Tracks your **Recently Played** jump-back-in strip plus live play count, listening minutes, and offline vault stats inside `FavoritesBody`.
- **Instagram-Style Swipeable Live Original Karaoke Lyrics (`PlayerScreen` & `SyncedLyricsSheet`)**: Swipe Right → Left directly inside `PlayerScreen` to view original synced LRC lyrics (`LRCLIB` + JioSaavn fallback). If a track only has plain lyrics without timestamps, `LyricsService.parseLines` automatically generates smooth beat timings (`AUTO SYNC`) so neon gradient word fill (`ShaderMask`), `GlobalKey` centered auto-scroll, tap-to-seek, and 1-tap **Copy Lyrics** work on every song.
- **Ear Care & Soft Sound Mode**: Protects hearing during extended headphone/earbud sessions with a gentle warm gain curve (`0.78`), **840ms smooth soft fade-in** on play/resume, automatic headphone **safe max volume cap** (`70%` default, adjustable `45%–100%` in Settings), and an Android hardware `Equalizer` softening harsh `>= 3.5 kHz` highs by `-4 dB`.
- **Multi-Device Audio Output Picker (`AudioOutputSheet`)**: Lists all connected devices (*Phone Speaker*, *AirPods*, *Bluetooth Buds*, *Wired Headphones*, *iOS AirPlay Picker*) so you can route playback to a specific device or use Auto mode.
- **Smart Call Handling**: Uses iOS CallKit (`CXCallObserver`) + `AudioSession` interruptions to **auto-pause** on incoming/outgoing calls and **auto-resume** when the call ends—staying paused if you manually stopped music before answering.

---

## 🏗️ Architecture

```mermaid
flowchart LR
    UI["Screens & Widgets\n(Home • Playlists • Player • Settings)"] --> Providers["State Providers\n(Search • Player • Library • Theme)"]
    Providers --> Repo["MusicRepository\n(Rich Search + Disk Cache)"]
    Providers --> Services["Core Services\n(Download • AudioRoute • Permissions)"]
    Repo --> Api["ApiService (Dio)\n(Progress + Retry + TTL Cache)"]
    Services --> Native["iOS AVAudioSession / CallKit\nAndroid AudioManager / MediaService"]
    Services --> Disk["Permanent Storage\n(MusicDownloads/ + thumbs/ + catalog JSON)"]
```

---

## 📁 Project Structure

```text
lib/
├── main.dart                         # Synchronous app entry point
├── my_app.dart                       # MultiProvider & dynamic ThemeData setup
├── core/
│   ├── api_service.dart              # Dio client, 1-based endpoints, retries & ApiProgress
│   ├── audio_route_service.dart      # Multi-device output, volume sync & call stream
│   ├── download_service.dart         # Permanent .mp3 + thumb + lyrics catalog manager
│   ├── lyrics_service.dart           # Auto LRCLIB original lyrics & synthetic beat timing
│   ├── permission_service.dart       # Post-startup & just-in-time permissions
│   └── result.dart                   # Type-safe Result<T> wrapper
├── data/
│   └── category_catalog.dart         # Curated Charts, Moods & Star Artists catalog
├── model/
│   └── song.dart                     # Song, Artist, ImageInfo, DownloadUrl & quality helpers
├── providers/
│   ├── library_provider.dart         # Favorites, play counts, active/completed downloads & sync
│   ├── player_provider.dart          # Full-queue playback, Buds Next/Prev & call auto-resume
│   ├── search_provider.dart          # 1-based progressive search, cache & refresh
│   └── theme_provider.dart           # Live concert presets, AMOLED mode & audio quality
├── repositories/
│   └── music_repository.dart         # Rich search + playlist fallback + per-query disk cache
├── screens/
│   ├── splash_screen.dart            # Musical wave splash with 4-step real % progress
│   ├── home_screen.dart              # 4-tab Neon Concert shell & live mini-player dock
│   ├── player_screen.dart            # Vinyl turntable, neon glow, lyrics, queue & volume
│   ├── favorites_screen.dart         # Priority most-played tracks view
│   ├── download_screen.dart          # Separate Downloading vs Downloaded offline vault
│   └── settings_screen.dart          # Themes, AMOLED toggle, auto-download & cache settings
└── widgets/
    ├── audio_output_sheet.dart       # Multi-device output switcher & volume slider
    ├── neon_pulse_loader.dart        # Custom waveform Neon Pulse loading animation
    ├── playlists_hub_view.dart       # 2-column portrait / 3-column landscape playlists grid
    ├── sleep_speed_sheet.dart      # Smart fade-out Sleep Timer & Playback Speed tuner
    ├── smart_marquee_text.dart       # Single-line static text + marquee only on overflow
    ├── song_actions_sheet.dart       # Long-press Play Next / Queue / Lyrics / Offline actions
    ├── song_artwork.dart             # Offline-first local thumbnail / CachedNetworkImage
    ├── song_tile.dart                # Numbered neon track card with progress & actions
    └── synced_lyrics_sheet.dart      # Live karaoke LRC viewer (Original + Auto Sync + Copy)
```

---

## 🛠️ Setup, CLI & Automated Releases

### Local Development
```bash
flutter pub get
flutter analyze
flutter test
flutter run
```

### Direct Release & Device Install CLI (`scripts/release_cli.sh`)
```bash
./scripts/release_cli.sh ios       # Build iOS Release & direct-install on connected iPhone
./scripts/release_cli.sh android   # Build dist/FriendMusic-Android.apk & install if connected
./scripts/release_cli.sh ipa       # Export sideloadable dist/FriendMusic-iOS-sideload.ipa
./scripts/release_cli.sh all       # Run checks, export APK + IPA, and install on devices
```

### GitHub Actions CI/CD (`.github/workflows/release.yml`)
- Automatically runs `flutter analyze`, `flutter test`, builds **`FriendMusic-Android.apk`** and **`FriendMusic-iOS-sideload.ipa`**, and publishes them to **GitHub Releases** on push to `main`, `v*` tags, or manual trigger.
- Install `.ipa` on any iPhone without App Store via **Sideloadly**, **AltStore**, or **SideStore** (free Apple ID supported).

---

## 📖 Documentation
- **[TROUBLESHOOTING.md](TROUBLESHOOTING.md)** — Complete log of all resolved GitHub Actions, Flutter/Dart, iOS/Android audio, pagination, and build issues, plus added vs. removed items.
