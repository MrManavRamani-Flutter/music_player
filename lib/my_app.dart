import 'dart:async';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import 'providers/library_provider.dart';
import 'providers/player_provider.dart';
import 'providers/search_provider.dart';
import 'providers/theme_provider.dart';
import 'repositories/music_repository.dart';
import 'screens/splash_screen.dart';

class FriendMusicApp extends StatefulWidget {
  const FriendMusicApp({super.key});

  @override
  State<FriendMusicApp> createState() => _FriendMusicAppState();
}

class _FriendMusicAppState extends State<FriendMusicApp> {
  PlayerProvider? _playerRef;
  late final AppLifecycleListener _lifecycleListener;

  @override
  void initState() {
    super.initState();
    _lifecycleListener = AppLifecycleListener(
      onInactive: _persistPlayback,
      onPause: _persistPlayback,
      onHide: _persistPlayback,
      onDetach: _persistPlayback,
    );
  }

  void _persistPlayback() {
    final p = _playerRef;
    if (p != null) {
      unawaited(p.saveLastPlaybackState());
    }
  }

  @override
  void dispose() {
    _lifecycleListener.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final repo = MusicRepository();

    return MultiProvider(
      providers: [
        ChangeNotifierProvider(create: (_) => ThemeProvider()),
        ChangeNotifierProvider(create: (_) => LibraryProvider()),
        ChangeNotifierProxyProvider<LibraryProvider, SearchProvider>(
          create: (_) => SearchProvider(repo),
          update: (_, library, search) {
            final sp = search ?? SearchProvider(repo);
            sp.onHydrateSong = library.resolveOffline;
            sp.onTrendingLoaded = (songs) {
              library.syncDefaultTrendingOffline(songs);
            };
            sp.onUserSearchStarted = () {
              library.cancelTrendingSync();
            };
            return sp;
          },
        ),
        ChangeNotifierProxyProvider3<
          LibraryProvider,
          ThemeProvider,
          SearchProvider,
          PlayerProvider
        >(
          create: (_) => PlayerProvider(),
          update: (_, library, theme, search, player) {
            final p = player ?? PlayerProvider();
            _playerRef = p;
            p.attachLibrary(library);
            p.preferredQualityToken = theme.audioQuality.matchToken;
            p.updateEarCareSettings(
              earCare: theme.earCareEnabled,
              fadeIn: theme.smoothFadeIn,
              maxCap: theme.earSafeMaxVolume,
            );
            p.updateEqualizerSettings(
              enabled: theme.eqEnabled,
              bandGainsDb: theme.eqBandGainsDb,
              bassBoost: theme.bassBoostStrength,
            );
            library.onSongDeletedEverywhere = (deleted) {
              search.clearOfflineStateForSong(deleted);
              unawaited(p.onOfflineSongDeleted(deleted));
            };
            library.onCatalogUpdated = () {
              search.rehydrateOffline();
              p.syncQueueMetadataFromLibrary();
            };
            return p;
          },
        ),
      ],
      child: Consumer<ThemeProvider>(
        builder: (_, theme, _) => MaterialApp(
          debugShowCheckedModeBanner: false,
          title: 'Friend Music',
          theme: ThemeData(
            useMaterial3: true,
            scaffoldBackgroundColor: theme.scaffoldBackground,
            colorScheme: ColorScheme.fromSeed(
              seedColor: theme.preset.secondary,
              primary: theme.preset.primary,
              secondary: theme.preset.secondary,
              brightness: Brightness.dark,
            ),
            snackBarTheme: SnackBarThemeData(
              behavior: SnackBarBehavior.floating,
              backgroundColor: Color.alphaBlend(
                theme.preset.secondary.withValues(alpha: 0.28),
                theme.amoledBlack
                    ? const Color(0xFF0E0E12)
                    : const Color(0xFF1A0D2E),
              ),
              contentTextStyle: const TextStyle(
                color: Colors.white,
                fontSize: 13,
                fontWeight: FontWeight.w600,
              ),
              actionTextColor: theme.preset.primary,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(14),
                side: BorderSide(
                  color: theme.preset.primary.withValues(alpha: 0.55),
                ),
              ),
            ),
          ),
          home: const SplashScreen(),
        ),
      ),
    );
  }
}
