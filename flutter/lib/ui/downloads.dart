import 'package:material_ui/material_ui.dart';

import '../core/app_state.dart';
import '../core/offline.dart';
import '../core/site_links.dart';
import 'site_browser.dart';
import 'theme.dart';
import 'widgets.dart';

/// The download manager: the 1.2 paste-a-link form, songs saving to this device (1.2 Android's
/// download manager) and the Satsuma server's YouTube/SoundCloud jobs, live, with Retry.
class DownloadsScreen extends StatefulWidget {
  const DownloadsScreen({super.key, required this.app});
  final AppState app;

  @override
  State<DownloadsScreen> createState() => _DownloadsScreenState();
}

class _DownloadsScreenState extends State<DownloadsScreen> {
  final _url = TextEditingController();

  String get _link => _url.text.trim();
  bool get _valid => DownloadTarget.of(_link).ok;

  @override
  void initState() {
    super.initState();
    widget.app.downloads?.watch();
  }

  @override
  void dispose() {
    widget.app.downloads?.unwatch();
    _url.dispose();
    super.dispose();
  }

  Future<void> _download() async {
    await showSaveToServer(context, widget.app, _link);
    _url.clear();
    if (mounted) setState(() {});
  }

  Future<void> _retry(Map<String, dynamic> job) async {
    try {
      await widget.app.downloads!.retry(job);
      widget.app.onMessage?.call('Trying ${job['title'] ?? 'the download'} again');
    } catch (e) {
      widget.app.onMessage?.call("Couldn't start download: ${'$e'.replaceFirst('Exception: ', '')}");
    }
  }

  @override
  Widget build(BuildContext context) {
    final jobs = widget.app.downloads;
    final offline = widget.app.offline;
    return ListView(padding: EdgeInsets.only(bottom: phoneUi ? 24 : 32), children: [
      if (!phoneUi) const PageTitle('Downloads'),
      Padding(
        padding: EdgeInsets.symmetric(horizontal: phoneUi ? 16 : 32),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 720),
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Card(
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                  TextField(
                    controller: _url,
                    decoration: InputDecoration(
                      labelText: 'YouTube or SoundCloud link',
                      hintText: 'https://www.youtube.com/watch?v=...',
                      errorText: _link.isNotEmpty && !_valid ? 'Paste a YouTube or SoundCloud link' : null,
                    ),
                    onChanged: (_) => setState(() {}),
                    onSubmitted: (_) => _valid ? _download() : null,
                  ),
                  const SizedBox(height: 12),
                  Align(alignment: Alignment.centerRight, child: FilledButton(onPressed: _valid ? _download : null, child: const Text('Download MP3'))),
                ]),
              ),
            ),
            if (offline != null)
              ListenableBuilder(
                listenable: offline,
                builder: (context, _) => offline.pending.isEmpty && offline.failed.isEmpty
                    ? const SizedBox()
                    : Padding(padding: const EdgeInsets.only(top: 24), child: _DeviceSaves(store: offline)),
              ),
            const SizedBox(height: 24),
            const Text('Satsuma server (YouTube, SoundCloud)', style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600)),
            const SizedBox(height: 4),
            if (jobs == null)
              Text('Downloads need the Satsuma server.', style: mutedText(context, size: 13))
            else
              ListenableBuilder(
                listenable: jobs,
                builder: (context, _) => jobs.problem != null && jobs.jobs.isEmpty
                    ? Text(jobs.problem!, style: mutedText(context, size: 13))
                    : DownloadJobList(jobs: jobs.jobs, onRetry: _retry),
              ),
          ]),
        ),
      ),
    ]);
  }
}

/// The 1.2 "Recent downloads" list: one card per job with a status badge.
class DownloadJobList extends StatelessWidget {
  const DownloadJobList({super.key, required this.jobs, this.limit, this.onRetry});
  final List<Map<String, dynamic>> jobs;
  final int? limit;
  final void Function(Map<String, dynamic> job)? onRetry;

  @override
  Widget build(BuildContext context) {
    if (jobs.isEmpty) {
      return Text('No downloads yet. Songs land in Music/YouTube and show up in your library after the rescan.', style: mutedText(context, size: 13));
    }
    // A retried download replaces the older try of the same link (jobs are newest first).
    final seen = <String>{};
    final latest = [for (final j in jobs) if (seen.add('${j['url']} ${j['mode']}')) j];
    final shown = limit == null ? latest : latest.take(limit!);
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      if (onRetry == null) const Text('Recent downloads', style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600)),
      for (final j in shown) Padding(padding: const EdgeInsets.only(top: 8), child: _JobCard(job: j, onRetry: onRetry)),
    ]);
  }
}

class _JobCard extends StatelessWidget {
  const _JobCard({required this.job, this.onRetry});
  final Map<String, dynamic> job;
  final void Function(Map<String, dynamic> job)? onRetry;

  @override
  Widget build(BuildContext context) {
    final status = '${job['status']}';
    final songs = (job['files'] as List?)?.length ?? 0;
    final detail = switch (status) {
      'done' => '$songs ${songs == 1 ? 'song' : 'songs'} saved',
      'failed' => _reason('${job['error'] ?? ''}'),
      _ => job['mode'] == 'playlist' ? 'Playlist · $songs done so far' : 'Single song',
    };
    final (label, color) = switch (status) {
      'done' => ('Done', Colors.green),
      'failed' => ('Failed', Colors.red),
      'running' => ('Downloading', SatsumaColors.primary),
      _ => ('Waiting', Colors.grey),
    };
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(color: SatsumaColors.surface, borderRadius: BorderRadius.circular(5)),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Row(children: [
          Expanded(child: Text('${job['title'] ?? job['set_title'] ?? job['url']}${job['mode'] == 'playlist' ? ' (playlist)' : ''}', maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w500))),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
            decoration: BoxDecoration(color: color.withValues(alpha: 0.15), borderRadius: BorderRadius.circular(10)),
            child: Text(label.toUpperCase(), style: TextStyle(color: color, fontSize: 11, fontWeight: FontWeight.w700)),
          ),
        ]),
        if (status == 'running')
          Padding(
            padding: const EdgeInsets.only(top: 6),
            child: LinearProgressIndicator(value: ((job['progress'] as num?)?.toDouble() ?? 0) / 100, color: SatsumaColors.primary, minHeight: 4),
          ),
        const SizedBox(height: 6),
        Row(children: [
          Expanded(child: Text(detail, maxLines: 2, overflow: TextOverflow.ellipsis, style: mutedText(context, size: 12))),
          if (status == 'failed' && onRetry != null) TextButton(onPressed: () => onRetry!(job), child: const Text('Retry')),
        ]),
      ]),
    );
  }
}

/// Songs saving to this device: the one in progress with its bar, how many wait, and failures.
class _DeviceSaves extends StatelessWidget {
  const _DeviceSaves({required this.store});
  final OfflineStore store;

  @override
  Widget build(BuildContext context) {
    final now = store.pending.isEmpty ? null : store.pending.first;
    final waiting = store.pending.length - 1;
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      const Text('Saving to this device', style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600)),
      if (now != null)
        Container(
          margin: const EdgeInsets.only(top: 8),
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(color: SatsumaColors.surface, borderRadius: BorderRadius.circular(5)),
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Text('${now.title} • ${now.artist}', maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w500)),
            Padding(
              padding: const EdgeInsets.only(top: 6),
              child: LinearProgressIndicator(value: store.progress, color: SatsumaColors.primary, minHeight: 4),
            ),
            const SizedBox(height: 6),
            Row(children: [
              Expanded(
                child: Text(
                  [if (store.progress != null) '${(store.progress! * 100).round()}%', if (waiting > 0) '$waiting more waiting'].join(' • '),
                  style: mutedText(context, size: 12),
                ),
              ),
              if (waiting > 0) TextButton(onPressed: store.cancelPending, child: const Text('Cancel waiting')),
            ]),
          ]),
        ),
      if (store.failed.isNotEmpty)
        Container(
          margin: const EdgeInsets.only(top: 8),
          padding: const EdgeInsets.fromLTRB(12, 4, 4, 4),
          decoration: BoxDecoration(color: SatsumaColors.surface, borderRadius: BorderRadius.circular(5)),
          child: Row(children: [
            Expanded(
              child: Text("${store.failed.length} ${store.failed.length == 1 ? "song couldn't" : "songs couldn't"} be saved", style: mutedText(context, size: 13)),
            ),
            TextButton(onPressed: store.retryFailed, child: const Text('Retry')),
          ]),
        ),
    ]);
  }
}

/// yt-dlp's error, without its prefix and "please report this issue" boilerplate.
String _reason(String error) {
  final line = error.trim().split('\n').firstWhere((l) => l.contains('ERROR'), orElse: () => error.trim().split('\n').last);
  return line.replaceFirst(RegExp(r'^.*?ERROR:\s*'), '').split('; please report').first.split(' (caused by').first.ifEmpty('Something went wrong');
}

extension on String {
  String ifEmpty(String other) => isEmpty ? other : this;
}
