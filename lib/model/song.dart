import 'dart:convert';

class Artist {
  final String id;
  final String name;
  final String? role;
  final List<ImageInfo> images;
  final String? url;

  Artist({
    required this.id,
    required this.name,
    this.role,
    this.images = const [],
    this.url,
  });

  factory Artist.fromJson(Map<String, dynamic> j) {
    List<ImageInfo> parseImgs(dynamic raw) {
      if (raw is List) {
        return raw
            .whereType<Map>()
            .map((e) => ImageInfo.fromJson(Map<String, dynamic>.from(e)))
            .toList();
      }
      return <ImageInfo>[];
    }

    return Artist(
      id: j['id']?.toString() ?? '',
      name: j['name']?.toString() ?? '',
      role: j['role']?.toString(),
      images: parseImgs(j['image'] ?? j['images']),
      url: j['url']?.toString(),
    );
  }

  Map<String, dynamic> toJson() => {
    'id': id,
    'name': name,
    'role': role,
    'image': images.map((i) => i.toJson()).toList(),
    'url': url,
  };
}

class ImageInfo {
  final String quality;
  final String url;

  ImageInfo({required this.quality, required this.url});

  factory ImageInfo.fromJson(Map<String, dynamic> j) => ImageInfo(
    quality: j['quality']?.toString() ?? '',
    url: j['url']?.toString() ?? '',
  );

  Map<String, dynamic> toJson() => {'quality': quality, 'url': url};
}

class DownloadUrl {
  final String quality;
  final String url;

  DownloadUrl({required this.quality, required this.url});

  factory DownloadUrl.fromJson(Map<String, dynamic> j) => DownloadUrl(
    quality: j['quality']?.toString() ?? '',
    url: j['url']?.toString() ?? '',
  );

  Map<String, dynamic> toJson() => {'quality': quality, 'url': url};
}

class Song {
  final String id;
  final String name;
  final String? url;
  final String? localPath;
  final String? localImagePath;
  final String? language;
  final int? duration;
  final List<ImageInfo> images;
  final List<DownloadUrl> downloadUrls;
  final List<Artist> primaryArtistsList;
  final List<Artist> allArtistsList;
  final String? primaryArtists;
  final String? singers;
  final String? description;
  final String? albumName;
  final String? albumId;
  final String? albumUrl;
  final String? releaseYear;
  final bool hasLyrics;
  final String? lyricsId;
  final String? lyrics;

  Song({
    required this.id,
    required this.name,
    this.url,
    this.localPath,
    this.localImagePath,
    this.language,
    this.duration,
    this.images = const [],
    this.downloadUrls = const [],
    this.primaryArtistsList = const [],
    this.allArtistsList = const [],
    this.primaryArtists,
    this.singers,
    this.description,
    this.albumName,
    this.albumId,
    this.albumUrl,
    this.releaseYear,
    this.hasLyrics = false,
    this.lyricsId,
    this.lyrics,
  });

  bool get isLocal => localPath != null && localPath!.isNotEmpty;

  factory Song.local({
    required String id,
    required String name,
    required String filePath,
    String? localImagePath,
    String? lyrics,
  }) {
    return Song(
      id: id,
      name: name,
      localPath: filePath,
      localImagePath: localImagePath,
      lyrics: lyrics,
      hasLyrics: lyrics != null && lyrics.isNotEmpty,
      primaryArtists: 'Downloaded Track',
    );
  }

  Song copyWith({
    String? id,
    String? name,
    String? url,
    String? localPath,
    String? localImagePath,
    String? language,
    int? duration,
    List<ImageInfo>? images,
    List<DownloadUrl>? downloadUrls,
    List<Artist>? primaryArtistsList,
    List<Artist>? allArtistsList,
    String? primaryArtists,
    String? singers,
    String? description,
    String? albumName,
    String? albumId,
    String? albumUrl,
    String? releaseYear,
    bool? hasLyrics,
    String? lyricsId,
    String? lyrics,
  }) {
    return Song(
      id: id ?? this.id,
      name: name ?? this.name,
      url: url ?? this.url,
      localPath: localPath ?? this.localPath,
      localImagePath: localImagePath ?? this.localImagePath,
      language: language ?? this.language,
      duration: duration ?? this.duration,
      images: images ?? this.images,
      downloadUrls: downloadUrls ?? this.downloadUrls,
      primaryArtistsList: primaryArtistsList ?? this.primaryArtistsList,
      allArtistsList: allArtistsList ?? this.allArtistsList,
      primaryArtists: primaryArtists ?? this.primaryArtists,
      singers: singers ?? this.singers,
      description: description ?? this.description,
      albumName: albumName ?? this.albumName,
      albumId: albumId ?? this.albumId,
      albumUrl: albumUrl ?? this.albumUrl,
      releaseYear: releaseYear ?? this.releaseYear,
      hasLyrics: hasLyrics ?? this.hasLyrics,
      lyricsId: lyricsId ?? this.lyricsId,
      lyrics: lyrics ?? this.lyrics,
    );
  }

  static List<T> _parseList<T>(
    dynamic raw,
    T Function(Map<String, dynamic>) fromMap,
  ) {
    if (raw is! List) return <T>[];
    final items = <T>[];
    for (final item in raw) {
      if (item is Map) {
        items.add(fromMap(Map<String, dynamic>.from(item)));
      } else if (item is String) {
        try {
          final m = jsonDecode(item);
          if (m is Map<String, dynamic>) items.add(fromMap(m));
        } catch (_) {}
      }
    }
    return items;
  }

  static int? _extractDuration(dynamic raw) {
    if (raw == null) return null;
    if (raw is int) return raw;
    if (raw is double) return raw.toInt();
    if (raw is String) return int.tryParse(raw);
    if (raw is Map) {
      for (final v in raw.values) {
        if (v is int) return v;
        if (v is String) {
          final p = int.tryParse(v);
          if (p != null) return p;
        }
      }
    }
    return null;
  }

  factory Song.fromJson(Map<String, dynamic> j) {
    final album = j['album'];
    final artistsRoot = j['artists'];

    final primaryList = <Artist>[];
    final allList = <Artist>[];

    if (artistsRoot is Map) {
      if (artistsRoot['primary'] is List) {
        primaryList.addAll(
          (artistsRoot['primary'] as List).whereType<Map>().map(
            (e) => Artist.fromJson(Map<String, dynamic>.from(e)),
          ),
        );
      }
      if (artistsRoot['all'] is List) {
        allList.addAll(
          (artistsRoot['all'] as List).whereType<Map>().map(
            (e) => Artist.fromJson(Map<String, dynamic>.from(e)),
          ),
        );
      }
    }

    final primaryNames = primaryList
        .map((a) => a.name)
        .where((s) => s.isNotEmpty)
        .toList();
    final singerNames = allList
        .where((a) => (a.role ?? '').toLowerCase().contains('singer'))
        .map((a) => a.name)
        .toSet()
        .toList();

    final images = _parseList<ImageInfo>(
      j['image'] ?? j['images'],
      ImageInfo.fromJson,
    );
    final downloadUrls = _parseList<DownloadUrl>(
      j['downloadUrl'] ?? j['downloadUrls'],
      DownloadUrl.fromJson,
    );

    final lyricsVal = j['lyrics']?.toString();
    final hasLyricsVal =
        j['hasLyrics'] == true ||
        j['hasLyrics']?.toString() == 'true' ||
        (lyricsVal != null && lyricsVal.isNotEmpty);

    return Song(
      id: j['id']?.toString() ?? '',
      name: (j['name'] ?? j['title'])?.toString() ?? 'Unknown',
      url: j['url']?.toString(),
      localPath: j['localPath']?.toString(),
      localImagePath: j['localImagePath']?.toString(),
      language: j['language']?.toString(),
      duration: _extractDuration(j['duration'] ?? j['length'] ?? j['time']),
      images: images,
      downloadUrls: downloadUrls,
      primaryArtistsList: primaryList,
      allArtistsList: allList,
      primaryArtists: primaryNames.isNotEmpty
          ? primaryNames.join(', ')
          : j['primaryArtists']?.toString(),
      singers: singerNames.isNotEmpty
          ? singerNames.join(', ')
          : j['singers']?.toString(),
      description: j['description']?.toString(),
      albumName: album is Map
          ? (album['name']?.toString() ?? album['title']?.toString())
          : (album is String ? album : j['albumName']?.toString()),
      albumId: album is Map
          ? album['id']?.toString()
          : j['albumId']?.toString(),
      albumUrl: album is Map
          ? album['url']?.toString()
          : j['albumUrl']?.toString(),
      releaseYear: j['year']?.toString() ?? j['releaseDate']?.toString(),
      hasLyrics: hasLyricsVal,
      lyricsId: j['lyricsId']?.toString(),
      lyrics: lyricsVal,
    );
  }

  String? get bestImage {
    if (images.isEmpty) return null;
    final by500 = images.firstWhere(
      (i) => i.quality.contains('500'),
      orElse: () => images.last,
    );
    return by500.url.isNotEmpty ? by500.url : null;
  }

  String? get bestAudio => bestAudioFor('320');

  String? bestAudioFor(String qualityToken) {
    if (downloadUrls.isEmpty) return null;
    final preferred = downloadUrls.firstWhere(
      (d) => d.quality.contains(qualityToken),
      orElse: () => downloadUrls.last,
    );
    return preferred.url.isNotEmpty ? preferred.url : null;
  }

  /// Ordered unique audio URLs: preferred quality first, then descending fallback bitrates.
  List<String> audioCandidatesFor({String preferredQuality = '320'}) {
    final out = <String>[];
    void addIfValid(String? u) {
      if (u != null && u.trim().isNotEmpty && !out.contains(u.trim())) {
        out.add(u.trim());
      }
    }

    addIfValid(bestAudioFor(preferredQuality));
    for (final d in downloadUrls.reversed) {
      addIfValid(d.url);
    }
    addIfValid(url);
    return out;
  }

  Map<String, dynamic> toJson() => {
    'id': id,
    'name': name,
    'url': url,
    'localPath': localPath,
    'localImagePath': localImagePath,
    'language': language,
    'duration': duration,
    'image': images.map((i) => i.toJson()).toList(),
    'downloadUrl': downloadUrls.map((d) => d.toJson()).toList(),
    'primaryArtists': primaryArtists,
    'singers': singers,
    'description': description,
    'albumName': albumName,
    'albumId': albumId,
    'albumUrl': albumUrl,
    'releaseYear': releaseYear,
    'hasLyrics': hasLyrics,
    'lyricsId': lyricsId,
    'lyrics': lyrics,
  };

  @override
  String toString() =>
      'Song(id: $id, name: $name, album: $albumName, artists: $primaryArtists)';
}
