import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../core/app_state.dart';
import 'theme.dart';
import 'widgets.dart';

/// Paste a YouTube or SoundCloud link and the Satsuma server downloads it as tagged MP3s into
/// the music library (the 1.2 download form and job list).
class DownloadsScreen extends StatefulWidget {
  const DownloadsScreen({super.key, required this.app});
  final AppState app;

  @override
  State<DownloadsScreen> createState() => _DownloadsScreenState();
}

class _DownloadsScreenState extends State<DownloadsScreen> {
  final _url = TextEditingController();
  String _mode = 'single';
  bool _busy = false;
  String? _error;
  List<Map<String, dynamic>> _jobs = const [];
  Timer? _poll;
  final _seenDone = <String>{};

  static final _supported = RegExp(r'^https://([a-z0-9-]+\.)*(youtube\.com|youtu\.be|soundcloud\.com)/', caseSensitive: false);

  String get _link => _url.text.trim();
  bool get _valid => _supported.hasMatch(_link);

  /// Links that point at a list as well as (or instead of) one song.
  bool get _hasList => _link.contains('list=') || _link.contains('/sets/') || _link.contains('/playlist');

  @override
  void initState() {
    super.initState();
    _refresh();
    _poll = Timer.periodic(const Duration(seconds: 2), (_) => _refresh());
  }

  @override
  void dispose() {
    _poll?.cancel();
    _url.dispose();
    super.dispose();
  }

  Future<void> _refresh() async {
    try {
      final jobs = await widget.app.hub!.jobs();
      if (!mounted) return;
      // A finished download is in the library once Navidrome has scanned it.
      final done = jobs.where((j) => j['status'] == 'done').map((j) => '${j['id']}');
      if (_jobs.isNotEmpty && done.any((id) => !_seenDone.contains(id))) widget.app.libraryChanged();
      _seenDone.addAll(done);
      setState(() => _jobs = jobs);
    } catch (_) {}
  }

  Future<void> _download() async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await widget.app.hub!.download(_link, _hasList ? _mode : (_link.contains('/playlist') ? 'playlist' : 'single'));
      _url.clear();
      _mode = 'single';
      await _refresh();
    } catch (e) {
      _error = "Couldn't start the download: ${'$e'.replaceFirst('Exception: ', '')}";
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => ListView(children: [
        const PageTitle('Downloads'),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 32),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text('Paste a YouTube or SoundCloud link. Your Satsuma server saves it to your library as MP3.', style: mutedText(context, size: 14)),
            const SizedBox(height: 16),
            TextField(
              controller: _url,
              decoration: InputDecoration(
                hintText: 'https://www.youtube.com/watch?v=...',
                errorText: _link.isNotEmpty && !_valid ? 'Paste a YouTube or SoundCloud link' : null,
              ),
              onChanged: (_) => setState(() => _mode = _link.contains('/playlist') ? 'playlist' : 'single'),
              onSubmitted: (_) => _valid && !_busy ? _download() : null,
            ),
            if (_valid && _hasList) ...[
              const SizedBox(height: 12),
              Text('This link is part of a playlist. What should be downloaded?', style: mutedText(context, size: 13)),
              const SizedBox(height: 8),
              SegmentedButton<String>(
                segments: const [
                  ButtonSegment(value: 'single', label: Text('Just this song')),
                  ButtonSegment(value: 'playlist', label: Text('Whole playlist')),
                ],
                selected: {_mode},
                onSelectionChanged: (s) => setState(() => _mode = s.first),
              ),
            ],
            const SizedBox(height: 12),
            Row(children: [
              if (_error != null) Expanded(child: Text(_error!, style: TextStyle(color: Theme.of(context).colorScheme.error))) else const Spacer(),
              FilledButton(onPressed: _valid && !_busy ? _download : null, child: Text(_busy ? 'Starting...' : 'Download MP3')),
            ]),
            const SizedBox(height: 24),
            if (_jobs.isNotEmpty) const Text('Recent downloads', style: TextStyle(fontSize: 18, fontWeight: FontWeight.w700)),
          ]),
        ),
        for (final j in _jobs) _JobTile(job: j),
      ]);
}

class _JobTile extends StatelessWidget {
  const _JobTile({required this.job});
  final Map<String, dynamic> job;

  @override
  Widget build(BuildContext context) {
    final status = '${job['status']}';
    final progress = (job['progress'] as num?)?.toDouble() ?? 0;
    final files = (job['files'] as List?)?.length ?? 0;
    final detail = switch (status) {
      'queued' => 'Waiting',
      'running' => 'Downloading ${progress.round()}%',
      'done' => files > 1 ? '$files songs added' : 'Added to your library',
      _ => 'Failed: ${job['error'] ?? 'unknown error'}',
    };
    return ListTile(
      contentPadding: const EdgeInsets.symmetric(horizontal: 32),
      leading: Icon(switch (status) {
        'done' => Icons.check_circle_outline,
        'failed' => Icons.error_outline,
        _ => Icons.downloading,
      }, color: status == 'done' ? SatsumaColors.primary : null),
      title: Text('${job['title'] ?? job['url']}', maxLines: 1, overflow: TextOverflow.ellipsis),
      subtitle: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text(detail, style: mutedText(context, size: 12.5)),
        if (status == 'running') Padding(padding: const EdgeInsets.only(top: 6), child: LinearProgressIndicator(value: progress / 100)),
      ]),
    );
  }
}
