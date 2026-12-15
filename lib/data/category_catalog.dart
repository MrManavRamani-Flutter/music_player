import 'package:material_ui/material_ui.dart';

class PlaylistCategoryItem {
  final String query;
  final String title;
  final String subtitle;
  final IconData icon;
  final List<Color> gradient;

  const PlaylistCategoryItem({
    required this.query,
    required this.title,
    required this.subtitle,
    required this.icon,
    required this.gradient,
  });
}

class PlaylistSection {
  final String heading;
  final IconData headingIcon;
  final List<PlaylistCategoryItem> items;

  const PlaylistSection({
    required this.heading,
    required this.headingIcon,
    required this.items,
  });
}

class CategoryCatalog {
  static const List<PlaylistCategoryItem> quickPicks = [
    PlaylistCategoryItem(
      query: 'trending',
      title: 'Trending',
      subtitle: 'Hot right now',
      icon: Icons.local_fire_department_rounded,
      gradient: [Color(0xFFFF416C), Color(0xFFFF4B2B)],
    ),
    PlaylistCategoryItem(
      query: 'India Superhits Top 50',
      title: 'Top 50 India',
      subtitle: 'Superhits chart',
      icon: Icons.emoji_events_rounded,
      gradient: [Color(0xFF7F00FF), Color(0xFFE100FF)],
    ),
    PlaylistCategoryItem(
      query: 'Best of Romance Hindi',
      title: 'Romance',
      subtitle: 'Love & chill',
      icon: Icons.favorite_rounded,
      gradient: [Color(0xFFEC008C), Color(0xFFFC6767)],
    ),
    PlaylistCategoryItem(
      query: 'Arijit Singh',
      title: 'Arijit Singh',
      subtitle: 'Top hits',
      icon: Icons.mic_external_on_rounded,
      gradient: [Color(0xFF396AFC), Color(0xFF2948FF)],
    ),
    PlaylistCategoryItem(
      query: 'Non-Stop Party',
      title: 'Party Mix',
      subtitle: 'High energy',
      icon: Icons.nightlife_rounded,
      gradient: [Color(0xFFF7971E), Color(0xFFFFD200)],
    ),
  ];

  static const List<PlaylistSection> sections = [
    PlaylistSection(
      heading: 'Top Charts & Curated Playlists',
      headingIcon: Icons.trending_up_rounded,
      items: [
        PlaylistCategoryItem(
          query: 'trending',
          title: 'Trending Now',
          subtitle: 'Viral hits updated live',
          icon: Icons.local_fire_department_rounded,
          gradient: [Color(0xFFFF416C), Color(0xFFFF4B2B)],
        ),
        PlaylistCategoryItem(
          query: 'India Superhits Top 50',
          title: 'India Superhits Top 50',
          subtitle: 'Top 50 national chart',
          icon: Icons.emoji_events_rounded,
          gradient: [Color(0xFF7F00FF), Color(0xFFE100FF)],
        ),
        PlaylistCategoryItem(
          query: 'Trending Today',
          title: 'Trending Today',
          subtitle: 'Fresh daily movers',
          icon: Icons.bolt_rounded,
          gradient: [Color(0xFF00B4DB), Color(0xFF0083B0)],
        ),
        PlaylistCategoryItem(
          query: 'Best of 90s Hindi',
          title: 'Best of 90s Hindi',
          subtitle: 'Evergreen nostalgia',
          icon: Icons.radio_rounded,
          gradient: [Color(0xFF11998E), Color(0xFF38EF7D)],
        ),
      ],
    ),
    PlaylistSection(
      heading: 'Moods, Vibes & Genres',
      headingIcon: Icons.auto_awesome_rounded,
      items: [
        PlaylistCategoryItem(
          query: 'Best of Romance Hindi',
          title: 'Best of Romance',
          subtitle: 'Heartfelt love melodies',
          icon: Icons.favorite_rounded,
          gradient: [Color(0xFFEC008C), Color(0xFFFC6767)],
        ),
        PlaylistCategoryItem(
          query: 'Non-Stop Party',
          title: 'Non-Stop Party',
          subtitle: 'Dance floor bangers',
          icon: Icons.nightlife_rounded,
          gradient: [Color(0xFFF7971E), Color(0xFFFFD200)],
        ),
        PlaylistCategoryItem(
          query: 'sad songs',
          title: 'Soulful & Sad',
          subtitle: 'Deep acoustic feelings',
          icon: Icons.water_drop_rounded,
          gradient: [Color(0xFF373B44), Color(0xFF4286F4)],
        ),
        PlaylistCategoryItem(
          query: 'workout',
          title: 'Workout Pump',
          subtitle: 'Adrenaline & gym beats',
          icon: Icons.fitness_center_rounded,
          gradient: [Color(0xFFE52D27), Color(0xFFB31217)],
        ),
        PlaylistCategoryItem(
          query: 'Best of Ghazals',
          title: 'Best of Ghazals',
          subtitle: 'Classic poetry & calm',
          icon: Icons.music_note_rounded,
          gradient: [Color(0xFF8E2DE2), Color(0xFF4A00E0)],
        ),
        PlaylistCategoryItem(
          query: 'punjabi',
          title: 'Punjabi Hits',
          subtitle: 'Desi bass & swag',
          icon: Icons.speaker_rounded,
          gradient: [Color(0xFFFF8008), Color(0xFFFFC837)],
        ),
        PlaylistCategoryItem(
          query: 'bollywood',
          title: 'Bollywood Mix',
          subtitle: 'Cinema blockbusters',
          icon: Icons.movie_filter_rounded,
          gradient: [Color(0xFFDA22FF), Color(0xFF9733EE)],
        ),
        PlaylistCategoryItem(
          query: 'english pop',
          title: 'English Pop',
          subtitle: 'Global chart toppers',
          icon: Icons.public_rounded,
          gradient: [Color(0xFF1A2980), Color(0xFF26D0CE)],
        ),
        PlaylistCategoryItem(
          query: 'remix',
          title: 'DJ & Remix',
          subtitle: 'Club & mashup drops',
          icon: Icons.album_rounded,
          gradient: [Color(0xFFFC466B), Color(0xFF3F5EFB)],
        ),
        PlaylistCategoryItem(
          query: 'devotional',
          title: 'Devotional',
          subtitle: 'Peaceful mantras',
          icon: Icons.self_improvement_rounded,
          gradient: [Color(0xFFD66D75), Color(0xFFE29587)],
        ),
        PlaylistCategoryItem(
          query: 'instrumental',
          title: 'Instrumental',
          subtitle: 'Focus & pure melody',
          icon: Icons.piano_rounded,
          gradient: [Color(0xFF134E5E), Color(0xFF71B280)],
        ),
        PlaylistCategoryItem(
          query: 'old songs',
          title: 'Retro Classics',
          subtitle: 'Golden era gems',
          icon: Icons.surround_sound_rounded,
          gradient: [Color(0xFF603813), Color(0xFFB29F94)],
        ),
      ],
    ),
    PlaylistSection(
      heading: 'Star Artists Radio',
      headingIcon: Icons.mic_rounded,
      items: [
        PlaylistCategoryItem(
          query: 'Arijit Singh',
          title: 'Arijit Singh',
          subtitle: 'King of romance',
          icon: Icons.mic_external_on_rounded,
          gradient: [Color(0xFF396AFC), Color(0xFF2948FF)],
        ),
        PlaylistCategoryItem(
          query: 'Shreya Ghoshal',
          title: 'Shreya Ghoshal',
          subtitle: 'Velvet melodies',
          icon: Icons.graphic_eq_rounded,
          gradient: [Color(0xFFC33764), Color(0xFF1D2671)],
        ),
        PlaylistCategoryItem(
          query: 'Kishore Kumar',
          title: 'Kishore Kumar',
          subtitle: 'Timeless legend',
          icon: Icons.headphones_rounded,
          gradient: [Color(0xFFAA076B), Color(0xFF61045F)],
        ),
        PlaylistCategoryItem(
          query: 'Lata Mangeshkar',
          title: 'Lata Mangeshkar',
          subtitle: 'Nightingale classics',
          icon: Icons.queue_music_rounded,
          gradient: [Color(0xFF4568DC), Color(0xFFB06AB3)],
        ),
        PlaylistCategoryItem(
          query: 'Pritam',
          title: 'Pritam',
          subtitle: 'Chartbuster composer',
          icon: Icons.equalizer_rounded,
          gradient: [Color(0xFF0F2027), Color(0xFF2C5364)],
        ),
        PlaylistCategoryItem(
          query: 'Jubin Nautiyal',
          title: 'Jubin Nautiyal',
          subtitle: 'Modern soulful hits',
          icon: Icons.star_rounded,
          gradient: [Color(0xFF642B73), Color(0xFFC6426E)],
        ),
      ],
    ),
  ];
}

