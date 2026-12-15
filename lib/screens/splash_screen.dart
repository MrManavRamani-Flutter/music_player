import 'dart:async';
import 'dart:math' as math;
import 'package:audio_session/audio_session.dart';
import 'package:just_audio_background/just_audio_background.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../core/api_service.dart';
import '../core/audio_route_service.dart';
import '../providers/library_provider.dart';
import '../providers/search_provider.dart';
import '../providers/theme_provider.dart';
import 'home_screen.dart';

class SplashScreen extends StatefulWidget {
  const SplashScreen({super.key});

  @override
  State<SplashScreen> createState() => _SplashScreenState();
}

class _SplashScreenState extends State<SplashScreen>
    with TickerProviderStateMixin {
  static bool _backgroundAudioInitialized = false;

  late final AnimationController _introController;
  late final AnimationController _waveController;
  late final Animation<double> _scaleAnim;
  late final Animation<double> _fadeAnim;

  double _progress = 0.08;
  int _stepIndex = 1;
  static const int _totalSteps = 4;
  String _statusText = 'Starting Friend Music...';

  @override
  void initState() {
    super.initState();
    _introController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 650),
    );
    _waveController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1100),
    )..repeat();

    _scaleAnim = CurvedAnimation(
      parent: _introController,
      curve: Curves.easeOutBack,
    );
    _fadeAnim = CurvedAnimation(
      parent: _introController,
      curve: Curves.easeIn,
    );
    _introController.forward();

    WidgetsBinding.instance.addPostFrameCallback((_) => _runStartupSteps());
  }

  void _updateStep(int step, double progress, String status) {
    if (!mounted) return;
    setState(() {
      _stepIndex = step;
      _progress = progress.clamp(0.0, 1.0);
      _statusText = status;
    });
  }

  Future<void> _initBackgroundAudioSafely() async {
    if (!_backgroundAudioInitialized) {
      _backgroundAudioInitialized = true;
      try {
        await JustAudioBackground.init(
          androidNotificationChannelId:
              'com.example.music_player.channel.audio',
          androidNotificationChannelName: 'Friend Music Playback',
          androidNotificationOngoing: true,
        ).timeout(const Duration(seconds: 2));
      } catch (e) {
        debugPrint('JustAudioBackground init skipped/error: $e');
      }
    }

    try {
      final session = await AudioSession.instance;
      await session
          .configure(const AudioSessionConfiguration.music())
          .timeout(const Duration(seconds: 2));
    } catch (e) {
      debugPrint('AudioSession configure error: $e');
    }
  }

  Future<void> _runStartupSteps() async {
    final stopwatch = Stopwatch()..start();

    // Step 1: Theme & background audio engine
    _updateStep(1, 0.25, 'Initializing theme & audio engine...');
    try {
      await context.read<ThemeProvider>().init().timeout(
        const Duration(seconds: 2),
      );
    } catch (_) {}
    await _initBackgroundAudioSafely();
    if (!mounted) return;

    // Step 2: Audio & Bluetooth routing setup
    _updateStep(2, 0.50, 'Setting up Bluetooth & audio output...');
    try {
      await AudioRouteService.instance
          .init()
          .timeout(const Duration(seconds: 2));
    } catch (e) {
      debugPrint('AudioRouteService init error: $e');
    }
    if (!mounted) return;

    // Step 3: Load offline downloads, play counts & priority favorites
    _updateStep(3, 0.75, 'Loading offline songs & favorites...');
    try {
      await context
          .read<LibraryProvider>()
          .init()
          .timeout(const Duration(seconds: 4));
    } catch (e) {
      debugPrint('LibraryProvider init error: $e');
    }
    if (!mounted) return;

    // Step 4: Load cached songs from SharedPreferences + ping backend warmup (non-blocking)
    _updateStep(4, 1.0, 'Preparing your music feed...');
    ApiService.instance.warmUp();
    try {
      await context
          .read<SearchProvider>()
          .loadLocalCache()
          .timeout(const Duration(seconds: 2));
    } catch (e) {
      debugPrint('SearchProvider cache error: $e');
    }
    if (!mounted) return;

    // Keep splash visible briefly (1s total minimum) so progress 100% is clear
    const minVisible = Duration(milliseconds: 950);
    final elapsed = stopwatch.elapsed;
    if (elapsed < minVisible) {
      await Future<void>.delayed(minVisible - elapsed);
    }

    if (!mounted) return;
    Navigator.of(context).pushReplacement(
      PageRouteBuilder(
        transitionDuration: const Duration(milliseconds: 350),
        pageBuilder: (_, _, _) => const HomeScreen(),
        transitionsBuilder: (_, anim, _, child) =>
            FadeTransition(opacity: anim, child: child),
      ),
    );
  }

  @override
  void dispose() {
    _introController.dispose();
    _waveController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: Container(
        width: double.infinity,
        height: double.infinity,
        decoration: const BoxDecoration(
          gradient: LinearGradient(
            colors: [Color(0xFF3E1263), Color(0xFF160424), Color(0xFF0A0212)],
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
          ),
        ),
        child: SafeArea(
          child: FadeTransition(
            opacity: _fadeAnim,
            child: LayoutBuilder(
              builder: (context, constraints) => SingleChildScrollView(
                padding: const EdgeInsets.symmetric(
                  horizontal: 28,
                  vertical: 24,
                ),
                child: ConstrainedBox(
                  constraints: BoxConstraints(
                    minHeight: math.max(0, constraints.maxHeight - 48),
                  ),
                  child: IntrinsicHeight(
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        const Spacer(flex: 2),

                        AnimatedBuilder(
                          animation: _waveController,
                          builder: (context, child) {
                            final pulse =
                                0.5 +
                                0.5 * math.sin(_waveController.value * 2 * math.pi);
                            return Container(
                              padding: const EdgeInsets.all(14),
                              decoration: BoxDecoration(
                                shape: BoxShape.circle,
                                boxShadow: [
                                  BoxShadow(
                                    color: Colors.purpleAccent.withValues(
                                      alpha: 0.18 + pulse * 0.22,
                                    ),
                                    blurRadius: 36 + pulse * 14,
                                    spreadRadius: 4 + pulse * 4,
                                  ),
                                ],
                                border: Border.all(
                                  color: Colors.purpleAccent.withValues(
                                    alpha: 0.25 + pulse * 0.35,
                                  ),
                                  width: 1.5,
                                ),
                              ),
                              child: child,
                            );
                          },
                          child: ScaleTransition(
                            scale: _scaleAnim,
                            child: Container(
                              width: 118,
                              height: 118,
                              decoration: BoxDecoration(
                                borderRadius: BorderRadius.circular(30),
                              ),
                              child: ClipRRect(
                                borderRadius: BorderRadius.circular(30),
                                child: Image.asset(
                                  'assets/icon/app_icon.png',
                                  fit: BoxFit.cover,
                                ),
                              ),
                            ),
                          ),
                        ),

                        const SizedBox(height: 24),

                        const Text(
                          'Friend Music',
                          style: TextStyle(
                            fontSize: 28,
                            fontWeight: FontWeight.bold,
                            letterSpacing: 0.6,
                            color: Colors.white,
                          ),
                        ),
                        const SizedBox(height: 6),
                        const Text(
                          'Stream • Favorite • Listen Offline',
                          style: TextStyle(
                            fontSize: 13,
                            color: Colors.white60,
                            letterSpacing: 0.4,
                          ),
                        ),

                        const SizedBox(height: 28),

                        _MusicalWaveBars(controller: _waveController),

                        const Spacer(flex: 2),

                        TweenAnimationBuilder<double>(
                          tween: Tween<double>(begin: 0.0, end: _progress),
                          duration: const Duration(milliseconds: 260),
                          curve: Curves.easeOutCubic,
                          builder: (context, animatedValue, _) {
                            final pct = (animatedValue * 100).round();
                            return Container(
                              padding: const EdgeInsets.all(16),
                              decoration: BoxDecoration(
                                color: Colors.white.withValues(alpha: 0.06),
                                borderRadius: BorderRadius.circular(16),
                                border: Border.all(
                                  color: Colors.white.withValues(alpha: 0.1),
                                ),
                              ),
                              child: Column(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Row(
                                    mainAxisAlignment:
                                        MainAxisAlignment.spaceBetween,
                                    children: [
                                      Expanded(
                                        child: Text(
                                          _statusText,
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: const TextStyle(
                                            fontSize: 12.5,
                                            color: Colors.white,
                                            fontWeight: FontWeight.w500,
                                          ),
                                        ),
                                      ),
                                      const SizedBox(width: 8),
                                      Text(
                                        '$pct%',
                                        style: const TextStyle(
                                          fontSize: 14,
                                          fontWeight: FontWeight.bold,
                                          color: Colors.amberAccent,
                                        ),
                                      ),
                                    ],
                                  ),
                                  const SizedBox(height: 10),
                                  ClipRRect(
                                    borderRadius: BorderRadius.circular(6),
                                    child: LinearProgressIndicator(
                                      value: animatedValue,
                                      minHeight: 6,
                                      color: Colors.purpleAccent,
                                      backgroundColor: Colors.white12,
                                    ),
                                  ),
                                  const SizedBox(height: 6),
                                  Align(
                                    alignment: Alignment.centerLeft,
                                    child: Text(
                                      'Step $_stepIndex of $_totalSteps • Opening in ~1–2s',
                                      style: const TextStyle(
                                        fontSize: 11,
                                        color: Colors.white54,
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            );
                          },
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _MusicalWaveBars extends StatelessWidget {
  final AnimationController controller;

  const _MusicalWaveBars({required this.controller});

  static const int _barCount = 9;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: 36,
      child: AnimatedBuilder(
        animation: controller,
        builder: (context, _) {
          return Row(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.center,
            children: List.generate(_barCount, (i) {
              final phase = controller.value * 2 * math.pi + (i * 0.65);
              final factor = 0.28 + 0.72 * ((math.sin(phase) + 1) / 2);
              final height = 10.0 + 24.0 * factor;
              return Container(
                width: 4.5,
                height: height,
                margin: const EdgeInsets.symmetric(horizontal: 3),
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(4),
                  gradient: const LinearGradient(
                    colors: [Colors.purpleAccent, Colors.amberAccent],
                    begin: Alignment.bottomCenter,
                    end: Alignment.topCenter,
                  ),
                ),
              );
            }),
          );
        },
      ),
    );
  }
}
