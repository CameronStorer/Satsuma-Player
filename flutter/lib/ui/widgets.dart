import 'package:material_ui/material_ui.dart';

import '../core/app_state.dart';
import '../core/models.dart';

String fmtTime(Duration d) => '${d.inMinutes}:${(d.inSeconds % 60).toString().padLeft(2, '0')}';

class Cover extends StatelessWidget {
  const Cover(this.app, this.id, {super.key, this.size = 48});
  final AppState app;
  final String? id;
  final double size;

  @override
  Widget build(BuildContext context) {
    final url = app.subsonic?.coverUrl(id, size: (size * 2).round());
    return ClipRRect(
      borderRadius: BorderRadius.circular(size / 12),
      child: SizedBox.square(
        dimension: size,
        child: url == null
            ? const ColoredBox(color: Colors.black26, child: Icon(Icons.music_note))
            : Image.network(url, fit: BoxFit.cover, errorBuilder: (_, _, _) => const Icon(Icons.music_note)),
      ),
    );
  }
}

class SongTile extends StatefulWidget {
  const SongTile({super.key, required this.app, required this.songs, required this.index});
  final AppState app;
  final List<Song> songs;
  final int index;

  @override
  State<SongTile> createState() => _SongTileState();
}

class _SongTileState extends State<SongTile> {
  Future<void> _favorite(Song s) async {
    setState(() => s.starred = !s.starred);
    await widget.app.subsonic!.star(s.id, s.starred);
  }

  Future<void> _rate(Song s, int r) async {
    setState(() => s.rating = r);
    await widget.app.subsonic!.rate(s.id, r);
  }

  Future<void> _addToPlaylist(Song s) async {
    final lists = await widget.app.subsonic!.playlists();
    if (!mounted) return;
    final picked = await showDialog<Playlist>(
      context: context,
      builder: (c) => SimpleDialog(
        title: const Text('Add to playlist'),
        children: [for (final p in lists) SimpleDialogOption(onPressed: () => Navigator.pop(c, p), child: Text(p.name))],
      ),
    );
    if (picked == null) return;
    await widget.app.subsonic!.addToPlaylist(picked.id, [s.id]);
    if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Added to ${picked.name}')));
  }

  @override
  Widget build(BuildContext context) {
    final s = widget.songs[widget.index];
    final engine = widget.app.engine!;
    return ListTile(
      leading: Cover(widget.app, s.coverArt),
      title: Text(s.title, maxLines: 1, overflow: TextOverflow.ellipsis),
      subtitle: Text('${s.artist} - ${s.album}', maxLines: 1, overflow: TextOverflow.ellipsis),
      selected: engine.current?.id == s.id,
      onTap: () => engine.setQueue(widget.songs, widget.index),
      trailing: Row(mainAxisSize: MainAxisSize.min, children: [
        IconButton(
          tooltip: s.starred ? 'Remove from favorites' : 'Add to favorites',
          icon: Icon(s.starred ? Icons.favorite : Icons.favorite_border, color: s.starred ? Colors.orange : null),
          onPressed: () => _favorite(s),
        ),
        PopupMenuButton<String>(
          onSelected: (v) {
            if (v == 'next') engine.playNext(s);
            if (v == 'queue') engine.append([s]);
            if (v == 'playlist') _addToPlaylist(s);
            if (v.startsWith('rate')) _rate(s, int.parse(v.substring(4)));
          },
          itemBuilder: (_) => [
            const PopupMenuItem(value: 'next', child: Text('Play next')),
            const PopupMenuItem(value: 'queue', child: Text('Add to queue')),
            const PopupMenuItem(value: 'playlist', child: Text('Add to playlist...')),
            for (var r = 0; r <= 5; r++)
              PopupMenuItem(value: 'rate$r', child: Text(r == 0 ? 'Clear rating' : 'Rate ${'★' * r}')),
          ],
        ),
      ]),
    );
  }
}

/// 0-5 stars; tap a star to set it, tap the current one to clear.
class Stars extends StatelessWidget {
  const Stars({super.key, required this.rating, this.onRate, this.size = 18});
  final int rating;
  final void Function(int)? onRate;
  final double size;

  @override
  Widget build(BuildContext context) => Row(mainAxisSize: MainAxisSize.min, children: [
        for (var i = 1; i <= 5; i++)
          GestureDetector(
            onTap: onRate == null ? null : () => onRate!(i == rating ? 0 : i),
            child: Icon(i <= rating ? Icons.star : Icons.star_border, size: size, color: i <= rating ? Colors.orange : Colors.grey),
          ),
      ]);
}

class PlayButtons extends StatelessWidget {
  const PlayButtons({super.key, required this.app, required this.songs});
  final AppState app;
  final List<Song> songs;

  @override
  Widget build(BuildContext context) => Row(mainAxisSize: MainAxisSize.min, children: [
        IconButton(
          tooltip: 'Shuffle',
          icon: const Icon(Icons.shuffle),
          onPressed: songs.isEmpty ? null : () => app.engine!.setQueue([...songs]..shuffle(), 0),
        ),
        IconButton.filled(
          tooltip: 'Play',
          icon: const Icon(Icons.play_arrow),
          onPressed: songs.isEmpty ? null : () => app.engine!.setQueue(songs, 0),
        ),
      ]);
}

/// Loads songs once and lists them under a header.
class SongList extends StatefulWidget {
  const SongList({super.key, required this.app, required this.load, required this.header});
  final AppState app;
  final Future<List<Song>> Function() load;
  final Widget Function(List<Song> songs) header;

  @override
  State<SongList> createState() => _SongListState();
}

class _SongListState extends State<SongList> {
  late final Future<List<Song>> _songs = widget.load();

  AppState get app => widget.app;
  Widget Function(List<Song>) get header => widget.header;

  @override
  Widget build(BuildContext context) => FutureBuilder(
        future: _songs,
        builder: (context, snap) {
          if (snap.hasError) return Center(child: Text('${snap.error}'));
          final songs = snap.data;
          if (songs == null) return const Center(child: CircularProgressIndicator());
          return ListView.builder(
            itemCount: songs.length + 1,
            itemBuilder: (context, i) => i == 0 ? header(songs) : SongTile(app: app, songs: songs, index: i - 1),
          );
        },
      );
}

class AlbumCard extends StatelessWidget {
  const AlbumCard({super.key, required this.app, required this.album, required this.onTap});
  final AppState app;
  final Album album;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => InkWell(
        onTap: onTap,
        child: SizedBox(
          width: 140,
          child: Padding(
            padding: const EdgeInsets.all(6),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Cover(app, album.coverArt, size: 128),
              const SizedBox(height: 4),
              Text(album.name, maxLines: 1, overflow: TextOverflow.ellipsis),
              Text(album.artist, maxLines: 1, overflow: TextOverflow.ellipsis, style: Theme.of(context).textTheme.bodySmall),
            ]),
          ),
        ),
      );
}
