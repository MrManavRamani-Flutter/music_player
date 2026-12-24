import '../model/song.dart';

class CustomPlaylist {
  final String id;
  String name;
  List<Song> songs;
  int colorIndex;
  final DateTime createdAt;

  CustomPlaylist({
    required this.id,
    required this.name,
    List<Song>? songs,
    this.colorIndex = 0,
    DateTime? createdAt,
  }) : songs = songs ?? [],
       createdAt = createdAt ?? DateTime.now();

  int get totalDurationSeconds =>
      songs.fold<int>(0, (sum, s) => sum + (s.duration ?? 210));

  factory CustomPlaylist.fromJson(Map<String, dynamic> j) {
    final rawSongs = j['songs'] as List? ?? const [];
    final parsed = rawSongs
        .whereType<Map>()
        .map((m) => Song.fromJson(Map<String, dynamic>.from(m)))
        .toList();
    final ms = j['createdAt'] as int?;
    return CustomPlaylist(
      id: j['id']?.toString() ?? '',
      name: j['name']?.toString() ?? 'Untitled Mix',
      songs: parsed,
      colorIndex: (j['colorIndex'] as int?) ?? 0,
      createdAt: ms != null
          ? DateTime.fromMillisecondsSinceEpoch(ms)
          : DateTime.now(),
    );
  }

  Map<String, dynamic> toJson() => {
    'id': id,
    'name': name,
    'colorIndex': colorIndex,
    'createdAt': createdAt.millisecondsSinceEpoch,
    'songs': songs.map((s) => s.toJson()).toList(),
  };
}

