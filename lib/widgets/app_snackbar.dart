import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../providers/theme_provider.dart';

/// Displays a sleek theme-matched floating snackbar with a crisp 1-second delay,
/// clearing any previously queued snackbars so notifications never pile up.
void showAppSnackBar(
  BuildContext context,
  String message, {
  SnackBarAction? action,
  IconData icon = Icons.music_note_rounded,
  Duration duration = const Duration(seconds: 1),
}) {
  if (!context.mounted) return;
  final theme = context.read<ThemeProvider>();
  final bg = Color.alphaBlend(
    theme.preset.secondary.withValues(alpha: 0.28),
    theme.amoledBlack ? const Color(0xFF0E0E12) : const Color(0xFF1A0D2E),
  );

  final messenger = ScaffoldMessenger.of(context);
  messenger.clearSnackBars();
  messenger.showSnackBar(
    SnackBar(
      duration: duration,
      behavior: SnackBarBehavior.floating,
      dismissDirection: DismissDirection.horizontal,
      margin: const EdgeInsets.fromLTRB(16, 0, 16, 14),
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      backgroundColor: bg,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(14),
        side: BorderSide(
          color: theme.preset.primary.withValues(alpha: 0.55),
          width: 1.1,
        ),
      ),
      content: Row(
        children: [
          Icon(icon, size: 17, color: theme.preset.primary),
          const SizedBox(width: 9),
          Expanded(
            child: Text(
              message,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                color: Colors.white,
                fontSize: 13,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
        ],
      ),
      action: action,
    ),
  );
}

