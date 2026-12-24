import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../data/category_catalog.dart';
import '../model/custom_playlist.dart';
import '../providers/library_provider.dart';
import '../providers/theme_provider.dart';
import '../screens/custom_playlist_screen.dart';
import 'song_actions_sheet.dart';
import 'song_artwork.dart';

class PlaylistsHubView extends StatefulWidget {
  final String activeQuery;
  final void Function(String query) onSelectPlaylist;

  const PlaylistsHubView({
    required this.activeQuery,
    required this.onSelectPlaylist,
    super.key,
  });

  @override
  State<PlaylistsHubView> createState() => _PlaylistsHubViewState();
}

class _PlaylistsHubViewState extends State<PlaylistsHubView> {
  String _filter = '';

  static const List<List<Color>> _customGradients = [
    [Color(0xFFFF2E93), Color(0xFF7C4DFF)],
    [Color(0xFF00E5FF), Color(0xFF2979FF)],
    [Color(0xFFFF6D00), Color(0xFFFFD600)],
    [Color(0xFF00E676), Color(0xFF00BFA5)],
    [Color(0xFFDA22FF), Color(0xFF9733EE)],
    [Color(0xFFEC008C), Color(0xFFFC6767)],
  ];

  @override
  Widget build(BuildContext context) {
    final normalizedFilter = _filter.trim().toLowerCase();
    final activeLower = widget.activeQuery.trim().toLowerCase();
    final size = MediaQuery.sizeOf(context);
    final isLandscape = size.width > size.height;
    final theme = context.watch<ThemeProvider>();
    final library = context.watch<LibraryProvider>();
    final navCollapsed = theme.navCollapsed;
    final cols = size.width >= 900 ? 4 : (isLandscape ? 3 : 2);
    final bottomPad = isLandscape ? 82.0 : (navCollapsed ? 92.0 : 168.0);

    final filteredCustom = normalizedFilter.isEmpty
        ? library.customPlaylists
        : library.customPlaylists
              .where((p) => p.name.toLowerCase().contains(normalizedFilter))
              .toList();

    return ListView(
      padding: EdgeInsets.fromLTRB(16, 8, 16, bottomPad),
      children: [
        // Filter playlists without horizontal scrolling
        TextField(
          onChanged: (v) => setState(() => _filter = v),
          style: const TextStyle(color: Colors.white),
          decoration: InputDecoration(
            hintText: 'Filter playlists, artists, moods...',
            hintStyle: const TextStyle(color: Colors.white54, fontSize: 13.5),
            prefixIcon: const Icon(
              Icons.tune_rounded,
              color: Colors.purpleAccent,
              size: 20,
            ),
            filled: true,
            fillColor: Colors.white.withValues(alpha: 0.07),
            contentPadding: const EdgeInsets.symmetric(vertical: 10),
            border: OutlineInputBorder(
              borderRadius: BorderRadius.circular(14),
              borderSide: BorderSide.none,
            ),
          ),
        ),
        const SizedBox(height: 16),

        // Custom User Playlists Section
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            const Row(
              children: [
                Icon(
                  Icons.library_music_rounded,
                  size: 18,
                  color: Colors.amberAccent,
                ),
                SizedBox(width: 8),
                Text(
                  'My Custom Playlists',
                  style: TextStyle(
                    fontSize: 15.5,
                    fontWeight: FontWeight.bold,
                    color: Colors.white,
                    letterSpacing: 0.2,
                  ),
                ),
              ],
            ),
            FilledButton.tonalIcon(
              style: FilledButton.styleFrom(
                padding: const EdgeInsets.symmetric(
                  horizontal: 10,
                  vertical: 4,
                ),
                minimumSize: const Size(0, 30),
                tapTargetSize: MaterialTapTargetSize.shrinkWrap,
              ),
              onPressed: () => showCreatePlaylistDialog(context),
              icon: const Icon(Icons.add_rounded, size: 16),
              label: const Text('New Playlist', style: TextStyle(fontSize: 11.5)),
            ),
          ],
        ),
        const SizedBox(height: 10),
        if (library.customPlaylists.isEmpty)
          InkWell(
            onTap: () => showCreatePlaylistDialog(context),
            borderRadius: BorderRadius.circular(16),
            child: Container(
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  colors: [
                    theme.preset.secondary.withValues(alpha: 0.22),
                    Colors.white.withValues(alpha: 0.04),
                  ],
                ),
                borderRadius: BorderRadius.circular(16),
                border: Border.all(
                  color: theme.preset.primary.withValues(alpha: 0.35),
                ),
              ),
              child: Row(
                children: [
                  Container(
                    width: 44,
                    height: 44,
                    decoration: BoxDecoration(
                      color: theme.preset.primary.withValues(alpha: 0.22),
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: Icon(
                      Icons.add_rounded,
                      color: theme.preset.primary,
                      size: 24,
                    ),
                  ),
                  const SizedBox(width: 12),
                  const Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Create Your Own Mix',
                          style: TextStyle(
                            fontSize: 14,
                            fontWeight: FontWeight.bold,
                            color: Colors.white,
                          ),
                        ),
                        SizedBox(height: 2),
                        Text(
                          'Build custom playlists from Discover, Favorites, or Offline Vault',
                          style: TextStyle(fontSize: 11.5, color: Colors.white60),
                        ),
                      ],
                    ),
                  ),
                  const Icon(Icons.chevron_right_rounded, color: Colors.white54),
                ],
              ),
            ),
          )
        else if (filteredCustom.isNotEmpty)
          GridView.builder(
            shrinkWrap: true,
            physics: const NeverScrollableScrollPhysics(),
            itemCount: filteredCustom.length,
            gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
              crossAxisCount: cols,
              mainAxisSpacing: 10,
              crossAxisSpacing: 10,
              childAspectRatio: isLandscape ? 2.2 : 2.05,
            ),
            itemBuilder: (ctx, idx) {
              final pl = filteredCustom[idx];
              final colors =
                  _customGradients[pl.colorIndex % _customGradients.length];
              return _CustomPlaylistCard(
                playlist: pl,
                gradient: colors,
                onTap: () => Navigator.of(context).push(
                  MaterialPageRoute(
                    builder: (_) => CustomPlaylistScreen(playlistId: pl.id),
                  ),
                ),
              );
            },
          ),
        const SizedBox(height: 20),

        ...CategoryCatalog.sections.map((section) {
          final filteredItems = normalizedFilter.isEmpty
              ? section.items
              : section.items
                    .where(
                      (item) =>
                          item.title.toLowerCase().contains(normalizedFilter) ||
                          item.subtitle.toLowerCase().contains(normalizedFilter) ||
                          item.query.toLowerCase().contains(normalizedFilter),
                    )
                    .toList();

          if (filteredItems.isEmpty) return const SizedBox.shrink();

          return Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Icon(
                    section.headingIcon,
                    size: 18,
                    color: Colors.amberAccent,
                  ),
                  const SizedBox(width: 8),
                  Text(
                    section.heading,
                    style: const TextStyle(
                      fontSize: 15.5,
                      fontWeight: FontWeight.bold,
                      color: Colors.white,
                      letterSpacing: 0.2,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              GridView.builder(
                shrinkWrap: true,
                physics: const NeverScrollableScrollPhysics(),
                itemCount: filteredItems.length,
                gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                  crossAxisCount: cols,
                  mainAxisSpacing: 10,
                  crossAxisSpacing: 10,
                  childAspectRatio: isLandscape ? 2.2 : 2.05,
                ),
                itemBuilder: (ctx, idx) {
                  final item = filteredItems[idx];
                  final isSelected =
                      activeLower == item.query.trim().toLowerCase();

                  return _PlaylistCard(
                    item: item,
                    isSelected: isSelected,
                    onTap: () => widget.onSelectPlaylist(item.query),
                  );
                },
              ),
              const SizedBox(height: 20),
            ],
          );
        }),
      ],
    );
  }
}

class _CustomPlaylistCard extends StatelessWidget {
  final CustomPlaylist playlist;
  final List<Color> gradient;
  final VoidCallback onTap;

  const _CustomPlaylistCard({
    required this.playlist,
    required this.gradient,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final firstSong = playlist.songs.isNotEmpty ? playlist.songs.first : null;
    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(16),
        child: Ink(
          decoration: BoxDecoration(
            gradient: LinearGradient(
              colors: [
                gradient[0].withValues(alpha: 0.72),
                gradient[1].withValues(alpha: 0.56),
              ],
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
            ),
            borderRadius: BorderRadius.circular(16),
            border: Border.all(
              color: Colors.white.withValues(alpha: 0.16),
            ),
          ),
          child: Padding(
            padding: const EdgeInsets.all(10),
            child: Row(
              children: [
                if (firstSong != null)
                  ClipRRect(
                    borderRadius: BorderRadius.circular(10),
                    child: SongArtwork(song: firstSong, width: 42, height: 42),
                  )
                else
                  Container(
                    width: 42,
                    height: 42,
                    decoration: BoxDecoration(
                      color: Colors.white.withValues(alpha: 0.16),
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: const Icon(
                      Icons.queue_music_rounded,
                      color: Colors.white,
                      size: 20,
                    ),
                  ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Text(
                        playlist.name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontSize: 13.5,
                          fontWeight: FontWeight.bold,
                          color: Colors.white,
                        ),
                      ),
                      const SizedBox(height: 3),
                      Text(
                        '${playlist.songs.length} tracks',
                        style: TextStyle(
                          fontSize: 11,
                          color: Colors.white.withValues(alpha: 0.85),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _PlaylistCard extends StatelessWidget {
  final PlaylistCategoryItem item;
  final bool isSelected;
  final VoidCallback onTap;

  const _PlaylistCard({
    required this.item,
    required this.isSelected,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(16),
        child: Ink(
          decoration: BoxDecoration(
            gradient: LinearGradient(
              colors: [
                item.gradient[0].withValues(alpha: isSelected ? 0.95 : 0.72),
                item.gradient[1].withValues(alpha: isSelected ? 0.95 : 0.55),
              ],
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
            ),
            borderRadius: BorderRadius.circular(16),
            border: Border.all(
              color: isSelected
                  ? Colors.amberAccent
                  : Colors.white.withValues(alpha: 0.14),
              width: isSelected ? 1.8 : 1.0,
            ),
            boxShadow: isSelected
                ? [
                    BoxShadow(
                      color: item.gradient[0].withValues(alpha: 0.45),
                      blurRadius: 14,
                      offset: const Offset(0, 4),
                    ),
                  ]
                : null,
          ),
          child: Stack(
            children: [
              Positioned(
                right: -10,
                bottom: -10,
                child: Icon(
                  item.icon,
                  size: 54,
                  color: Colors.white.withValues(alpha: 0.16),
                ),
              ),
              Padding(
                padding: const EdgeInsets.all(12),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Row(
                      children: [
                        Icon(item.icon, size: 18, color: Colors.white),
                        const SizedBox(width: 6),
                        Expanded(
                          child: Text(
                            item.title,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              fontSize: 13.5,
                              fontWeight: FontWeight.bold,
                              color: Colors.white,
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 4),
                    Text(
                      item.subtitle,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 11,
                        color: Colors.white.withValues(alpha: 0.85),
                      ),
                    ),
                  ],
                ),
              ),
              if (isSelected)
                const Positioned(
                  top: 6,
                  right: 6,
                  child: Icon(
                    Icons.equalizer_rounded,
                    size: 16,
                    color: Colors.amberAccent,
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}
