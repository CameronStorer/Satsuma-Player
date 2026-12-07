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

class SongTile extends StatelessWidget {
  const SongTile({super.key, required this.app, required this.songs, required this.index});
  final AppState app;
  final List<Song> songs;
  final int index;

  @override
  Widget build(BuildContext context) {
    final s = songs[index];
    final engine = app.engine!;
    return ListTile(
      leading: Cover(app, s.coverArt),
      title: Text(s.title, maxLines: 1, overflow: TextOverflow.ellipsis),
      subtitle: Text('${s.artist} - ${s.album}', maxLines: 1, overflow: TextOverflow.ellipsis),
      selected: engine.current?.id == s.id,
      onTap: () => engine.setQueue(songs, index),
      trailing: PopupMenuButton<String>(
        onSelected: (v) {
          if (v == 'next') engine.playNext(s);
          if (v == 'queue') engine.append([s]);
        },
        itemBuilder: (_) => const [
          PopupMenuItem(value: 'next', child: Text('Play next')),
          PopupMenuItem(value: 'queue', child: Text('Add to queue')),
        ],
      ),
    );
  }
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
