import 'package:material_ui/material_ui.dart';

import '../core/app_state.dart';
import '../core/site_links.dart';
import 'site_browser.dart';
import 'theme.dart';
import 'widgets.dart';

/// The 1.2 paste-a-link form and download list, for when the site itself isn't open.
/// Download goes through the same "Save to your music server" popup as the site pages.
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

  @override
  Widget build(BuildContext context) {
    final jobs = widget.app.downloads;
    return ListView(children: [
      const PageTitle('Downloads'),
      Padding(
        padding: const EdgeInsets.symmetric(horizontal: 32),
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
            const SizedBox(height: 24),
            if (jobs == null)
              Text('Downloads need the Satsuma server.', style: mutedText(context, size: 13))
            else
              ListenableBuilder(listenable: jobs, builder: (context, _) => DownloadJobList(jobs: jobs.jobs)),
          ]),
        ),
      ),
    ]);
  }
}

/// The 1.2 "Recent downloads" list: one card per job with a status badge.
class DownloadJobList extends StatelessWidget {
  const DownloadJobList({super.key, required this.jobs, this.limit});
  final List<Map<String, dynamic>> jobs;
  final int? limit;

  @override
  Widget build(BuildContext context) {
    if (jobs.isEmpty) {
      return Text('No downloads yet. Songs land in Music/YouTube and show up in your library after the rescan.', style: mutedText(context, size: 13));
    }
    final shown = limit == null ? jobs : jobs.take(limit!);
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      const Text('Recent downloads', style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600)),
      for (final j in shown) Padding(padding: const EdgeInsets.only(top: 8), child: _JobCard(job: j)),
    ]);
  }
}

class _JobCard extends StatelessWidget {
  const _JobCard({required this.job});
  final Map<String, dynamic> job;

  @override
  Widget build(BuildContext context) {
    final status = '${job['status']}';
    final songs = (job['files'] as List?)?.length ?? 0;
    final detail = switch (status) {
      'done' => '$songs ${songs == 1 ? 'song' : 'songs'} saved',
      'failed' => '${job['error'] ?? ''}'.trim().split('\n').last.ifEmpty('Something went wrong'),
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
          Expanded(child: Text('${job['title'] ?? job['url']}', maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w500))),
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
        Text(detail, maxLines: 2, style: mutedText(context, size: 12)),
      ]),
    );
  }
}

extension on String {
  String ifEmpty(String other) => isEmpty ? other : this;
}
