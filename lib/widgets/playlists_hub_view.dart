import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../data/category_catalog.dart';
import '../providers/theme_provider.dart';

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

  @override
  Widget build(BuildContext context) {
    final normalizedFilter = _filter.trim().toLowerCase();
    final activeLower = widget.activeQuery.trim().toLowerCase();
    final size = MediaQuery.sizeOf(context);
    final isLandscape = size.width > size.height;
    final navCollapsed = context.watch<ThemeProvider>().navCollapsed;
    final cols = size.width >= 900 ? 4 : (isLandscape ? 3 : 2);
    final bottomPad = isLandscape ? 82.0 : (navCollapsed ? 92.0 : 168.0);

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

