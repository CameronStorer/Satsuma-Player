// Library items as the Subsonic API returns them, kept to the fields the app uses.

/// Cover art ids of songs and albums tagged explicit (OpenSubsonic explicitStatus), for 1.2's
/// "Blur explicit images".
final explicitCovers = <String>{};

void _explicit(Map<String, dynamic> j) {
  if (j['explicitStatus'] == 'explicit' && j['coverArt'] is String) explicitCovers.add(j['coverArt'] as String);
}

class Song {
  Song({
    required this.id,
    required this.title,
    this.artist = '',
    this.artistId,
    this.album = '',
    this.albumId,
    this.coverArt,
    this.duration = 0,
    this.genre,
    this.starred = false,
    this.rating = 0,
    this.year,
    this.track,
    this.size = 0,
    this.playCount = 0,
    this.created = '',
    this.bitRate = 0,
    this.suffix = '',
    this.url,
  });

  /// An internet radio station plays this stream instead of a library file (never scrobbled).
  final String? url;

  /// kbps and file type ("flac"), for the phone player's quality line.
  final int bitRate;
  final String suffix;

  /// When it was added to the library (ISO time, sorts as text).
  final String created;

  final int? year;
  final int? track;

  /// File size in bytes and how often you played it (Navidrome sends both).
  final int size;
  final int playCount;

  final String id;
  final String title;
  bool starred;
  int rating;
  final String artist;
  final String? artistId;
  final String album;
  final String? albumId;
  final String? coverArt;

  /// Seconds.
  final int duration;
  final String? genre;

  factory Song.fromJson(Map<String, dynamic> j) {
    _explicit(j);
    return Song._fromJson(j);
  }

  factory Song._fromJson(Map<String, dynamic> j) => Song(
        id: '${j['id']}',
        title: (j['title'] ?? j['name'] ?? '') as String,
        artist: (j['artist'] ?? '') as String,
        artistId: j['artistId'] as String?,
        album: (j['album'] ?? '') as String,
        albumId: j['albumId'] as String?,
        coverArt: j['coverArt'] as String?,
        duration: (j['duration'] as num?)?.toInt() ?? 0,
        genre: j['genre'] as String?,
        starred: j['starred'] != null,
        rating: (j['userRating'] as num?)?.toInt() ?? 0,
        year: (j['year'] as num?)?.toInt(),
        track: (j['track'] as num?)?.toInt(),
        size: (j['size'] as num?)?.toInt() ?? 0,
        playCount: (j['playCount'] as num?)?.toInt() ?? 0,
        created: (j['created'] ?? '') as String,
        bitRate: (j['bitRate'] as num?)?.toInt() ?? 0,
        suffix: (j['suffix'] ?? '') as String,
      );

  /// The shape the Satsuma server hub stores (server/yt-download/hub.py SONG_FIELDS).
  Map<String, dynamic> toHub() => {
        'id': id,
        'title': title,
        'artist': artist,
        if (artistId != null) 'artistId': artistId,
        'album': album,
        if (albumId != null) 'albumId': albumId,
        if (coverArt != null) 'coverArt': coverArt,
        'duration': duration,
      };

  /// Everything [Song.fromJson] reads back, for the offline index.
  Map<String, dynamic> toJson() => {
        ...toHub(),
        if (genre != null) 'genre': genre,
        if (year != null) 'year': year,
        if (track != null) 'track': track,
        if (starred) 'starred': true,
        if (rating > 0) 'userRating': rating,
        if (size > 0) 'size': size,
        if (playCount > 0) 'playCount': playCount,
        if (created.isNotEmpty) 'created': created,
        if (bitRate > 0) 'bitRate': bitRate,
        if (suffix.isNotEmpty) 'suffix': suffix,
      };
}

class Album {
  Album({
    required this.id,
    required this.name,
    this.artist = '',
    this.coverArt,
    this.year,
    this.artistId,
    this.genre,
    this.songCount = 0,
    this.duration = 0,
    this.starred = false,
    this.playCount = 0,
    this.rating = 0,
    this.compilation = false,
    this.releaseType = 'Album',
  });

  /// The first OpenSubsonic release type ('Album', 'EP', 'Single', ...).
  final String releaseType;

  final int playCount;
  int rating;
  final bool compilation;
  final String id;
  final String name;
  final String artist;
  final String? coverArt;
  final int? year;
  final String? artistId;
  final String? genre;
  final int songCount;
  final int duration;
  bool starred;

  factory Album.fromJson(Map<String, dynamic> j) {
    _explicit(j);
    return Album._fromJson(j);
  }

  factory Album._fromJson(Map<String, dynamic> j) => Album(
        id: '${j['id']}',
        name: (j['name'] ?? j['title'] ?? '') as String,
        artist: (j['artist'] ?? '') as String,
        coverArt: j['coverArt'] as String?,
        year: (j['year'] as num?)?.toInt(),
        artistId: j['artistId'] as String?,
        genre: j['genre'] as String?,
        songCount: (j['songCount'] as num?)?.toInt() ?? 0,
        duration: (j['duration'] as num?)?.toInt() ?? 0,
        starred: j['starred'] != null,
        playCount: (j['playCount'] as num?)?.toInt() ?? 0,
        rating: (j['userRating'] as num?)?.toInt() ?? 0,
        compilation: j['isCompilation'] == true,
        releaseType: (j['releaseTypes'] as List?)?.whereType<String>().firstOrNull ?? 'Album',
      );

  /// Everything [Album.fromJson] reads back, for the saved library list.
  Map<String, dynamic> toJson() => {
        'id': id,
        'name': name,
        'artist': artist,
        if (coverArt != null) 'coverArt': coverArt,
        if (year != null) 'year': year,
        if (artistId != null) 'artistId': artistId,
        if (genre != null) 'genre': genre,
        'songCount': songCount,
        'duration': duration,
        if (starred) 'starred': true,
        if (playCount > 0) 'playCount': playCount,
        if (rating > 0) 'userRating': rating,
        if (compilation) 'isCompilation': true,
        'releaseTypes': [releaseType],
      };
}

/// A daily mix from the hub: songs come as hub song objects.
class Mix {
  Mix({required this.id, required this.title, required this.description, required this.songs});

  final String id;
  final String title;
  final String description;
  final List<Song> songs;

  factory Mix.fromJson(Map<String, dynamic> j) => Mix(
        id: '${j['id']}',
        title: (j['title'] ?? '') as String,
        description: (j['description'] ?? '') as String,
        songs: [for (final s in (j['songs'] as List? ?? const [])) Song.fromJson(s as Map<String, dynamic>)],
      );
}

/// Another device's session, as the hub reports it.
class HubDevice {
  HubDevice({
    required this.id,
    required this.name,
    required this.playing,
    required this.online,
    required this.position,
    required this.updated,
    required this.index,
    required this.queue,
    this.song,
    this.started,
  });

  final String id;
  final String name;
  final bool playing;
  final bool online;
  final double position;
  final double updated;
  final int index;
  final List<String> queue;
  final Song? song;
  final double? started;

  factory HubDevice.fromJson(Map<String, dynamic> j) => HubDevice(
        id: '${j['id']}',
        name: (j['name'] ?? 'Another device') as String,
        playing: j['playing'] == true,
        online: j['online'] == true,
        position: (j['position'] as num?)?.toDouble() ?? 0,
        updated: (j['updated'] as num?)?.toDouble() ?? 0,
        index: (j['index'] as num?)?.toInt() ?? 0,
        queue: [for (final q in (j['queue'] as List? ?? const [])) '$q'],
        song: j['song'] is Map ? Song.fromJson(j['song'] as Map<String, dynamic>) : null,
        started: (j['started'] as num?)?.toDouble(),
      );

  /// Where this device is in its song at server time [now], in seconds.
  double positionAt(double now) => position + (playing ? (now - updated).clamp(0, double.infinity) : 0);
}

class Artist {
  Artist({required this.id, required this.name, this.coverArt, this.albumCount = 0});

  final String id;
  final String name;
  final String? coverArt;
  final int albumCount;

  factory Artist.fromJson(Map<String, dynamic> j) => Artist(
        id: '${j['id']}',
        name: (j['name'] ?? '') as String,
        coverArt: j['coverArt'] as String?,
        albumCount: (j['albumCount'] as num?)?.toInt() ?? 0,
      );
}

class Playlist {
  Playlist({required this.id, required this.name, this.coverArt, this.songCount = 0, this.duration = 0, this.owner = ''});

  final String id;
  final String name;
  final String? coverArt;
  final int songCount;
  final int duration;
  final String owner;

  /// Satsuma-only, kept on the Satsuma server (Navidrome can't store them for playlists).
  int rating = 0;
  bool pinned = false;

  /// A generated cover the app draws: {"angle", "colors": [3 x "#rrggbb"], "letters"}. Null: the server's cover.
  Map<String, dynamic>? cover;

  /// The song order picked on this playlist's page (a [songSorts] id, ascending). Null: playlist order.
  (String, bool)? sort;

  /// A Navidrome smart playlist (its songs come from rules).
  bool smart = false;

  factory Playlist.fromJson(Map<String, dynamic> j) => Playlist(
        id: '${j['id']}',
        name: (j['name'] ?? '') as String,
        coverArt: j['coverArt'] as String?,
        songCount: (j['songCount'] as num?)?.toInt() ?? 0,
        duration: (j['duration'] as num?)?.toInt() ?? 0,
        owner: (j['owner'] ?? '') as String,
      );
}

/// An internet radio station saved on the server (getInternetRadioStations).
class RadioStation {
  RadioStation({required this.id, required this.name, required this.streamUrl, this.homePageUrl});
  final String id;
  final String name;
  final String streamUrl;
  final String? homePageUrl;

  factory RadioStation.fromJson(Map<String, dynamic> j) => RadioStation(
        id: '${j['id']}',
        name: (j['name'] ?? '') as String,
        streamUrl: (j['streamUrl'] ?? '') as String,
        homePageUrl: j['homePageUrl'] as String?,
      );

  /// The station as a queue item.
  Song get song => Song(id: 'radio:$id', title: name, artist: 'Internet radio', url: streamUrl);
}
