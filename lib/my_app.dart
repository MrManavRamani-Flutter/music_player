import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import 'providers/library_provider.dart';
import 'providers/player_provider.dart';
import 'providers/search_provider.dart';
import 'repositories/music_repository.dart';
import 'screens/splash_screen.dart';

class FriendMusicApp extends StatelessWidget {
  const FriendMusicApp({super.key});

  @override
  Widget build(BuildContext context) {
    final repo = MusicRepository();

    return MultiProvider(
      providers: [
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
        ChangeNotifierProxyProvider<LibraryProvider, PlayerProvider>(
          create: (_) => PlayerProvider(),
          update: (_, library, player) =>
              (player ?? PlayerProvider())..attachLibrary(library),
        ),
      ],
      child: MaterialApp(
        debugShowCheckedModeBanner: false,
        title: 'Friend Music',
        theme: ThemeData(
          useMaterial3: true,
          colorScheme: ColorScheme.fromSeed(
            seedColor: Colors.deepPurple,
            brightness: Brightness.dark,
          ),
          snackBarTheme: const SnackBarThemeData(
            behavior: SnackBarBehavior.floating,
          ),
        ),
        home: const SplashScreen(),
      ),
    );
  }
}
