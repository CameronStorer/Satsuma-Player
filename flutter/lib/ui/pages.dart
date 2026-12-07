import 'package:material_ui/material_ui.dart';

import '../core/app_state.dart';
import '../core/models.dart';
import 'widgets.dart';

// Filler UI: plain lists over the core. The real design comes later.

class LoginPage extends StatefulWidget {
  const LoginPage({super.key, required this.app});
  final AppState app;
  @override
  State<LoginPage> createState() => _LoginPageState();
}

class _LoginPageState extends State<LoginPage> {
  final _server = TextEditingController(text: 'https://');
  final _user = TextEditingController();
  final _pass = TextEditingController();
  String? _error;
  bool _busy = false;

  Future<void> _go() async {
    setState(() => _busy = true);
    try {
      await widget.app.login(_server.text, _user.text, _pass.text);
    } catch (e) {
      setState(() => _error = '$e');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        body: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 400),
            child: ListView(shrinkWrap: true, padding: const EdgeInsets.all(24), children: [
              Center(child: Image.asset('assets/icon.png', width: 96, height: 96)),
              const SizedBox(height: 8),
              Text('Satsuma Player', textAlign: TextAlign.center, style: Theme.of(context).textTheme.headlineMedium),
              const SizedBox(height: 16),
              TextField(controller: _server, decoration: const InputDecoration(labelText: 'Navidrome address')),
              TextField(controller: _user, decoration: const InputDecoration(labelText: 'Username')),
              TextField(controller: _pass, obscureText: true, decoration: const InputDecoration(labelText: 'Password'), onSubmitted: (_) => _go()),
              if (_error != null) Padding(padding: const EdgeInsets.only(top: 8), child: Text(_error!, style: const TextStyle(color: Colors.red))),
              const SizedBox(height: 16),
              FilledButton(onPressed: _busy ? null : _go, child: Text(_busy ? 'Signing in...' : 'Sign in')),
            ]),
          ),
        ),
      );
}

class HomePage extends StatefulWidget {
  const HomePage({super.key, required this.app});
  final AppState app;
  @override
  State<HomePage> createState() => _HomePageState();
}

class _HomePageState extends State<HomePage> {
  late Future<List<Mix>> _mixes;
  late Future<List<Album>> _recent;
  late Future<List<Album>> _newest;
  late Future<List<Album>> _frequent;

  @override
  void initState() {
    super.initState();
    _load();
  }

  void _load() {
    final s = widget.app.subsonic!;
    _mixes = widget.app.hub!.mixes();
    _recent = s.albums('recent');
    _newest = s.albums('newest');
    _frequent = s.albums('frequent');
  }

  Widget _albums(String title, Future<List<Album>> f) => FutureBuilder(
        future: f,
        builder: (context, snap) {
          final items = snap.data ?? const <Album>[];
          if (items.isEmpty) return const SizedBox.shrink();
          return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Padding(padding: const EdgeInsets.fromLTRB(16, 16, 16, 4), child: Text(title, style: Theme.of(context).textTheme.titleLarge)),
            SizedBox(
              height: 190,
              child: ListView(scrollDirection: Axis.horizontal, children: [
                for (final a in items)
                  AlbumCard(app: widget.app, album: a, onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => AlbumPage(app: widget.app, album: a)))),
              ]),
            ),
          ]);
        },
      );

  @override
  Widget build(BuildContext context) => RefreshIndicator(
        onRefresh: () async => setState(_load),
        child: ListView(children: [
          FutureBuilder(
            future: _mixes,
            builder: (context, snap) {
              final mixes = snap.data ?? const <Mix>[];
              if (mixes.isEmpty) return const SizedBox.shrink();
              return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Padding(padding: const EdgeInsets.fromLTRB(16, 16, 16, 4), child: Text('Made for you', style: Theme.of(context).textTheme.titleLarge)),
                for (final m in mixes)
                  ListTile(
                    leading: Cover(widget.app, m.songs.first.coverArt),
                    title: Text(m.title),
                    subtitle: Text(m.description, maxLines: 1, overflow: TextOverflow.ellipsis),
                    onTap: () => widget.app.engine!.setQueue(m.songs, 0),
                  ),
              ]);
            },
          ),
          ListTile(
            leading: const Icon(Icons.shuffle),
            title: const Text('Shuffle my library'),
            onTap: () async => widget.app.engine!.setQueue(await widget.app.subsonic!.random(size: 100), 0),
          ),
          _albums('Recently played', _recent),
          _albums('Most played', _frequent),
          _albums('Recently added', _newest),
        ]),
      );
}

class AlbumPage extends StatelessWidget {
  const AlbumPage({super.key, required this.app, required this.album});
  final AppState app;
  final Album album;

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: Text(album.name)),
        body: FutureBuilder(
          future: app.subsonic!.albumSongs(album.id),
          builder: (context, snap) {
            if (snap.hasError) return Center(child: Text('${snap.error}'));
            final songs = snap.data;
            if (songs == null) return const Center(child: CircularProgressIndicator());
            return ListView(children: [
              ListTile(
                leading: Cover(app, album.coverArt, size: 96),
                title: Text(album.name),
                subtitle: Text([album.artist, if (album.year != null) '${album.year}'].join(' - ')),
                trailing: IconButton.filled(icon: const Icon(Icons.play_arrow), onPressed: () => app.engine!.setQueue(songs, 0)),
              ),
              for (var i = 0; i < songs.length; i++) SongTile(app: app, songs: songs, index: i),
            ]);
          },
        ),
      );
}

class SearchPage extends StatefulWidget {
  const SearchPage({super.key, required this.app});
  final AppState app;
  @override
  State<SearchPage> createState() => _SearchPageState();
}

class _SearchPageState extends State<SearchPage> {
  Future<({List<Album> albums, List<Song> songs})>? _result;

  @override
  Widget build(BuildContext context) => Column(children: [
        Padding(
          padding: const EdgeInsets.all(12),
          child: TextField(
            decoration: const InputDecoration(prefixIcon: Icon(Icons.search), hintText: 'Songs, albums, artists'),
            onSubmitted: (q) => setState(() => _result = q.trim().isEmpty ? null : widget.app.subsonic!.search(q.trim())),
          ),
        ),
        Expanded(
          child: FutureBuilder(
            future: _result,
            builder: (context, snap) {
              final r = snap.data;
              if (r == null) return const SizedBox.shrink();
              return ListView(children: [
                for (final a in r.albums)
                  ListTile(
                    leading: Cover(widget.app, a.coverArt),
                    title: Text(a.name),
                    subtitle: Text('Album - ${a.artist}'),
                    onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => AlbumPage(app: widget.app, album: a))),
                  ),
                for (var i = 0; i < r.songs.length; i++) SongTile(app: widget.app, songs: r.songs, index: i),
              ]);
            },
          ),
        ),
      ]);
}

class SettingsPage extends StatelessWidget {
  const SettingsPage({super.key, required this.app});
  final AppState app;

  Future<void> _editHub(BuildContext context) async {
    final url = TextEditingController(text: app.hubUrl);
    final token = TextEditingController(text: app.hubToken);
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: const Text('Satsuma server'),
        content: Column(mainAxisSize: MainAxisSize.min, children: [
          TextField(controller: url, decoration: const InputDecoration(labelText: 'Address', hintText: 'Empty: <music server>/finsuma')),
          TextField(controller: token, decoration: const InputDecoration(labelText: 'Token (optional)')),
        ]),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Cancel')),
          FilledButton(onPressed: () => Navigator.pop(c, true), child: const Text('Save')),
        ],
      ),
    );
    if (ok == true) await app.setHub(url.text, token.text);
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
        listenable: app,
        builder: (context, _) => ListView(children: [
          SwitchListTile(
            title: const Text('Auto DJ'),
            subtitle: const Text('Keeps the music going with similar songs'),
            value: app.autoDj,
            onChanged: (v) => app.setAutoDj(v),
          ),
          SwitchListTile(
            title: const Text('Smooth transitions'),
            subtitle: const Text('Fades between Auto DJ songs'),
            value: app.smoothTransitions,
            onChanged: (v) => app.setSmooth(v),
          ),
          SwitchListTile(
            title: const Text('Your devices'),
            subtitle: const Text('Music follows you: the last device you play on has it'),
            value: app.liveSync,
            onChanged: (v) => app.setLiveSync(v),
          ),
          ListTile(
            title: const Text('Satsuma server'),
            subtitle: Text(app.hubUrl.isEmpty ? 'Same address as the music server' : app.hubUrl),
            onTap: () => _editHub(context),
          ),
          ListTile(
            title: const Text('Signed in'),
            subtitle: Text('${app.subsonic?.user} at ${app.subsonic?.server}\nThis device: ${app.deviceName}'),
            isThreeLine: true,
          ),
          ListTile(leading: const Icon(Icons.logout), title: const Text('Sign out'), onTap: app.logout),
        ]),
      );
}
