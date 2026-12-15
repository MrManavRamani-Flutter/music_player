# Friend Music 🎵

A modern Flutter music streaming and offline download application built with Material 3, `just_audio`, and `Provider`. Search songs and artists via the JioSaavn API, stream high-quality audio with a vinyl-inspired player UI, manage playback queues with smart song suggestions, and download tracks for offline listening.

---

## ✨ Features

### 🔍 Search & Discovery
- **Instant Startup Preloading**: Warms up the API on app launch and loads cached default & per-query songs from `shared_preferences` immediately (`0 ms` wait) while refreshing fresh tracks in the background.
- **Fast Chunked Retrieval & Real API Progress**: Uses 1-based pagination with smart Playlist + Suggestions fallback so every category tab loads **10–20+ songs** (even chart/playlist tabs like *India Superhits Top 50* and *Trending Today*), plus infinite scroll and real byte-level HTTP receive progress (`%` / KB received) via `Dio`.
- **Smart Post-Startup & Just-In-Time Permissions**: Startup never blocks on permission prompts — notification permissions are requested gently after `HomeScreen` opens, while Bluetooth/storage permissions are requested only when using those features.
- **Fast Cached API Calls**: Persistent HTTP keep-alive, gzip compression, 15-minute in-memory TTL response caching, and automatic request cancellation (`CancelToken`) on rapid typing.
- **Debounced Live Search & Pagination**: Search songs and artists in real time with a 300 ms debounce, infinite-scroll pagination, and pull-to-refresh support.
- **4-Tab Neon Concert Shell**: Clean bottom-navigation layout (`Discover` • `Playlists` • `Favorites` • `Offline`) with a live-progress floating mini-player dock and header Audio Output pill.
- **Zero-Horizontal-Scroll Playlists Hub (`PlaylistsHubView`)**: 2-column colorful gradient cards organized into *Top Charts*, *Moods & Genres*, and *Star Artists Radio* with instant filter search, plus a compact 5-pick Vibe Bar on `Discover`.

### ❤️ Priority Favorites & Smart Auto-Download
- **Default Top 25 Trending Offline Sync**: Automatically syncs the top 25 trending songs in the background (2 concurrent downloads) with real-time percentage progress so default music plays offline immediately.
- **Listen-Count Priority Favorites (`FavoritesScreen`)**: Automatically tracks how many times each song is played and ranks your most-listened tracks (2+ plays or manually ❤️ favorited) in priority order, with a quick-play strip on the home screen.
- **3-Play Auto-Download**: Automatically downloads any song for offline listening as soon as you play it **3 times** (if not already downloaded), with real per-song download percentage progress.
- **Offline-First Playback**: Automatically plays from the local `.mp3` file when a song is already downloaded, eliminating buffering and saving mobile data.

### 🎧 Audio Player, Background Playback & Output Routing
- **Earbuds / AirPods & Lock-Screen Hardware Controls**: Syncs the full queue directly with `just_audio` (`setAudioSources`) + `just_audio_background`, enabling hardware double/triple-tap **Next / Previous**, Play/Pause, and volume sync directly from AirPods, Bluetooth earbuds, and Lock Screen controls.
- **Smart Phone-Call Pause & Auto-Resume**: Automatically pauses music when an incoming/outgoing call begins (`CXCallObserver` + `AudioSession` interruptions) and resumes automatically once the call ends — **unless** the user manually paused/stopped music before answering.
- **Background & Lock-Screen Playback**: Configured with `just_audio_background`, `audio_session`, and iOS `UIBackgroundModes` (`audio`) + Android foreground `MediaPlayback` service so music continues playing smoothly when the screen turns off.
- **Multi-Option Audio Output & Volume Control**: Lists all connected audio devices (`Phone Speaker`, `AirPods`, `Bluetooth Buds`, `Wired Headphones`) so you can target any specific output device or use Auto routing, plus a live system volume slider.
- **Vinyl Turntable UI**: Animated rotating vinyl disc with album artwork, dynamic blurred backdrop, and an animated tonearm needle synced to playback state.
- **Glassmorphic Track Info Card**: Displays song title, primary artists, and a scrolling marquee with album, singer, language, and release year metadata.
- **Full Playback Controls**: Play/pause, seekable progress bar, previous/next track navigation, shuffle mode (preserving original queue order), and loop modes (`Off`, `Repeat One`, `Repeat All`).
- **Smart Auto-Queue & Suggestions**: Automatically fetches and appends non-duplicate recommended songs (`/songs/{id}/suggestions`) when reaching the end of the queue, with built-in failure backoff.
- **Interactive Queue Bottom Sheet**: View the current playlist, see the active track indicator, and jump to any song in the queue.
- **Persistent Mini-Player**: Quick-access mini-player bar on the home screen with scrolling track info and play/pause toggle.

### ⬇️ Offline Downloads & Permanent Catalog
- **Permanent Offline Storage (Audio + Thumbnail + Lyrics)**: Downloads `.mp3` tracks, cover thumbnails (`thumbs/*.jpg`), and song lyrics together into permanent app storage (`MusicDownloads/offline_catalog_v1.json`) — data stays until the user explicitly deletes it.
- **Smart Deduplication & API Load Reduction**: Downloaded songs automatically replace/hydrate matching API results across Search, Favorites, Player, and Lock Screen artwork — never re-downloading existing tracks or making redundant `getSongById` calls.
- **Downloads Manager (`DownloadScreen`)**:
  - Displays permanent cover thumbnails, artist info, file sizes, and saved **Lyrics** viewer.
  - Play downloaded tracks offline directly in the full player with artwork and lyrics, or share/delete them cleanly.

### 🌐 Networking & Architecture
- **Structured `Result<T>` Pattern**: Type-safe success/error handling across `ApiService` and `MusicRepository`.
- **Resilient API Client**: Configurable timeouts, automatic retries with exponential backoff, structured request/response logging, and connectivity awareness.
- **Clean State Management**: Separation of concerns with `SearchProvider` and `PlayerProvider` using `provider`.

---

## 🛠️ Tech Stack

| Layer | Technology |
| :--- | :--- |
| **Framework** | Flutter (`3.50.x`) & Dart (`3.14.x`) |
| **State Management** | `provider` |
| **Audio Playback** | `just_audio` |
| **Networking** | `dio` |
| **Image Caching** | `cached_network_image` |
| **Local Storage** | `shared_preferences`, `path_provider` |
| **Permissions & Sharing** | `permission_handler`, `share_plus` |
| **UI Enhancements** | `marquee`, `connectivity_plus` |

---

## 📁 Project Structure

```text
lib/
├── main.dart                     # App entry point
├── my_app.dart                   # MaterialApp, ThemeData, and MultiProvider setup
├── core/
│   ├── api_service.dart          # HTTP client, retries, logging, and API endpoints
│   ├── download_service.dart     # Offline MP3 downloader & permission handling
│   └── result.dart               # Generic Result<T> wrapper for success/error states
├── model/
│   └── song.dart                 # Song, Artist, ImageInfo, DownloadUrl models
├── providers/
│   ├── player_provider.dart      # AudioPlayer lifecycle, queue, shuffle, loop, suggestions
│   └── search_provider.dart      # Debounced search state & error handling
├── repositories/
│   └── music_repository.dart     # Maps API responses to Song models & caches queries
├── screens/
│   ├── home_screen.dart          # Search bar, category chips, song list, mini-player
│   ├── player_screen.dart        # Full-screen vinyl player, controls, queue bottom sheet
│   └── download_screen.dart      # Offline downloads list, playback, and sharing
└── widgets/
    ├── category_chips.dart       # Horizontal scrollable category chips
    └── song_tile.dart            # Song card with artwork, artist info, play & download actions
```

---

## 🚀 Getting Started

### Prerequisites
- Flutter SDK `>= 3.50.0`
- Dart SDK `>= 3.14.0`
- Android Studio / Xcode for mobile builds

### Installation
```bash
# 1. Install dependencies
flutter pub get

# 2. Run static analysis
flutter analyze

# 3. Run tests
flutter test

# 4. Run the app
flutter run
```

---

## 📦 Direct Release & Install (Without App Store / Play Store)

### Local Release CLI (`scripts/release_cli.sh`)
```bash
# Direct install release build on connected iPhone (USB/Wi-Fi)
./scripts/release_cli.sh ios

# Build Android Release APK (dist/FriendMusic-Android.apk) & install if connected
./scripts/release_cli.sh android

# Export sideloadable iOS IPA (dist/FriendMusic-iOS-sideload.ipa) for AltStore / Sideloadly
./scripts/release_cli.sh ipa

# Run checks, export both APK & IPA, and install on connected devices
./scripts/release_cli.sh all
```

### GitHub Actions Automated Releases (`.github/workflows/release.yml`)
- Automatically builds **Android Release APK** (`FriendMusic-Android.apk`) and **iOS Release IPA** (`FriendMusic-iOS-sideload.ipa`) on every push to `main`, `v*` tag, or manual workflow trigger, and publishes them directly to **GitHub Releases**.
- **How to install iOS without App Store**:
  1. **Direct from Mac**: Run `./scripts/release_cli.sh ios` with your iPhone connected.
  2. **Via IPA Sideloading**: Download `FriendMusic-iOS-sideload.ipa` from GitHub Releases and install on your iPhone using **Sideloadly**, **AltStore**, or **SideStore** (free Apple ID works—no paid Apple Developer account required).

## 🛠️ Troubleshooting & Known Fixes
- See [TROUBLESHOOTING.md](TROUBLESHOOTING.md) for a complete log of all resolved GitHub Actions, Flutter/Dart, iOS/Android permissions, and signing issues.
